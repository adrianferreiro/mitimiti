/// Alguien que participa de una cuenta. No tiene cuenta en la app: es solo un
/// nombre. El [id] es propio de la cuenta, para poder cambiar el nombre.
class BillPerson {
  const BillPerson({required this.id, required this.name});

  final int id;
  final String name;
}

/// Un renglón del ticket.
class BillItem {
  BillItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitCents,
    this.shares = const {},
  }) {
    if (quantity <= 0) {
      throw ArgumentError.value(quantity, 'quantity', 'debe ser > 0');
    }
    if (unitCents <= 0) {
      throw ArgumentError.value(unitCents, 'unitCents', 'debe ser > 0');
    }
    if (shares.values.any((s) => s <= 0)) {
      throw ArgumentError.value(shares, 'shares', 'deben ser > 0');
    }
  }

  final int id;
  final String name;
  final int quantity;

  /// Precio de cada unidad, en centavos de ARS.
  final int unitCents;

  /// Cuántas partes le tocan a cada persona, por id. Quien no consumió no
  /// figura; vacío es sin asignar.
  final Map<int, int> shares;

  int get totalCents => quantity * unitCents;

  bool get isAssigned => shares.isNotEmpty;

  /// Se marcaron menos partes que unidades (3 cervezas, 2 partes): puede ser
  /// que falte alguien.
  bool get mayMissSomeone =>
      isAssigned && shares.values.fold(0, (sum, s) => sum + s) < quantity;

  BillItem withShares(Map<int, int> shares) => BillItem(
    id: id,
    name: name,
    quantity: quantity,
    unitCents: unitCents,
    shares: shares,
  );
}

/// Descuento o propina: un porcentaje o un monto fijo.
class BillAdjustment {
  BillAdjustment.percent(int basisPoints) : this._(basisPoints, true);

  BillAdjustment.fixed(int cents) : this._(cents, false);

  BillAdjustment._(this.value, this.isPercent) {
    if (value <= 0 || (isPercent && value > maxPercent)) {
      throw ArgumentError.value(value, 'value', 'fuera de rango');
    }
  }

  /// 100%, en centésimas de punto.
  static const maxPercent = 10000;

  /// Centésimas de punto porcentual (10,5% = 1050) si es [isPercent]; si no,
  /// centavos de ARS.
  final int value;
  final bool isPercent;

  /// El monto que representa sobre [baseCents], redondeado al centavo.
  int amountOn(int baseCents) =>
      isPercent ? (baseCents * value + maxPercent ~/ 2) ~/ maxPercent : value;
}

/// Una cuenta a dividir según lo que consumió cada uno.
class Bill {
  const Bill({
    this.people = const [],
    this.items = const [],
    this.coverCents = 0,
    this.discount,
    this.tip,
    this.ticketTotalCents,
  });

  final List<BillPerson> people;
  final List<BillItem> items;

  /// Cubierto por persona, en centavos. 0 si no se cobra.
  final int coverCents;

  /// Sobre los ítems.
  final BillAdjustment? discount;

  /// Sobre la cuenta ya con descuento y cubierto.
  final BillAdjustment? tip;

  /// El total impreso en el ticket (sin propina), para controlar la carga.
  final int? ticketTotalCents;

  bool get isEmpty =>
      people.isEmpty &&
      items.isEmpty &&
      coverCents == 0 &&
      discount == null &&
      tip == null &&
      ticketTotalCents == null;

  /// Un id que no usa ninguna persona ni ítem.
  int get nextId {
    var max = 0;
    for (final p in people) {
      if (p.id > max) max = p.id;
    }
    for (final i in items) {
      if (i.id > max) max = i.id;
    }
    return max + 1;
  }

  /// Si ya hay alguien con ese nombre, sin distinguir mayúsculas. [exceptId]
  /// es a quien se está renombrando.
  bool hasPersonNamed(String name, {int? exceptId}) => people.any(
    (p) =>
        p.id != exceptId &&
        p.name.trim().toLowerCase() == name.trim().toLowerCase(),
  );

  Bill copyWith({List<BillPerson>? people, List<BillItem>? items}) => Bill(
    people: people ?? this.people,
    items: items ?? this.items,
    coverCents: coverCents,
    discount: discount,
    tip: tip,
    ticketTotalCents: ticketTotalCents,
  );

  // Métodos aparte de `copyWith` porque estos valores se pueden quitar.

  Bill withCover(int cents) => Bill(
    people: people,
    items: items,
    coverCents: cents,
    discount: discount,
    tip: tip,
    ticketTotalCents: ticketTotalCents,
  );

  Bill withDiscount(BillAdjustment? discount) => Bill(
    people: people,
    items: items,
    coverCents: coverCents,
    discount: discount,
    tip: tip,
    ticketTotalCents: ticketTotalCents,
  );

  Bill withTip(BillAdjustment? tip) => Bill(
    people: people,
    items: items,
    coverCents: coverCents,
    discount: discount,
    tip: tip,
    ticketTotalCents: ticketTotalCents,
  );

  Bill withTicketTotal(int? cents) => Bill(
    people: people,
    items: items,
    coverCents: coverCents,
    discount: discount,
    tip: tip,
    ticketTotalCents: cents,
  );

  Bill addPerson(String name) => copyWith(
    people: [
      ...people,
      BillPerson(id: nextId, name: name),
    ],
  );

  Bill renamePerson(int id, String name) => copyWith(
    people: [
      for (final p in people) p.id == id ? BillPerson(id: id, name: name) : p,
    ],
  );

  /// Lo que tenía asignado queda para los demás de cada ítem, o sin asignar
  /// si era la única persona.
  Bill removePerson(int id) => copyWith(
    people: [
      for (final p in people)
        if (p.id != id) p,
    ],
    items: [
      for (final i in items)
        i.shares.containsKey(id) ? i.withShares({...i.shares}..remove(id)) : i,
    ],
  );

  Bill addItem(BillItem item) => copyWith(items: [...items, item]);

  /// Reemplaza el ítem que tiene el mismo id.
  Bill updateItem(BillItem item) =>
      copyWith(items: [for (final i in items) i.id == item.id ? item : i]);

  Bill removeItem(int id) => copyWith(
    items: [
      for (final i in items)
        if (i.id != id) i,
    ],
  );
}
