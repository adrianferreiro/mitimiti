import 'models/bill.dart';
import 'money.dart';

/// Reparte [totalCents] en proporción a [weights] sin perder centavos: cada
/// uno recibe la parte entera, y los que sobran van de a uno a quienes tengan
/// el mayor resto (a igual resto, al que está primero).
///
/// Si todos los pesos son 0 reparte en partes iguales. Lanza [ArgumentError]
/// si no hay entre quiénes repartir o algún valor es negativo.
List<int> splitProportionally(int totalCents, List<int> weights) {
  if (weights.isEmpty) {
    throw ArgumentError.value(weights, 'weights', 'no puede estar vacío');
  }
  if (totalCents < 0 || weights.any((w) => w < 0)) {
    throw ArgumentError('No se puede repartir con valores negativos');
  }
  final sum = weights.fold(0, (a, b) => a + b);
  if (sum == 0) {
    return splitProportionally(totalCents, [for (final _ in weights) 1]);
  }
  // BigInt: el producto de dos montos grandes no entra en un int.
  final total = BigInt.from(totalCents);
  final divisor = BigInt.from(sum);
  final parts = <int>[];
  final remainders = <BigInt>[];
  for (final w in weights) {
    final product = total * BigInt.from(w);
    parts.add((product ~/ divisor).toInt());
    remainders.add(product.remainder(divisor));
  }
  final left = totalCents - parts.fold<int>(0, (a, b) => a + b);
  final order = [for (var i = 0; i < weights.length; i++) i]
    ..sort((a, b) {
      final byRemainder = remainders[b].compareTo(remainders[a]);
      return byRemainder != 0 ? byRemainder : a.compareTo(b);
    });
  for (final i in order.take(left)) {
    parts[i]++;
  }
  return parts;
}

/// Lo que paga una persona y cómo se llega a ese monto, en centavos.
class PersonShare {
  const PersonShare({
    required this.person,
    required this.items,
    required this.discountCents,
    required this.coverCents,
    required this.tipCents,
  });

  final BillPerson person;

  /// Su parte de cada ítem que consumió.
  final List<({BillItem item, int cents})> items;

  /// Lo que se le descuenta (positivo).
  final int discountCents;
  final int coverCents;
  final int tipCents;

  int get totalCents =>
      items.fold(0, (sum, i) => sum + i.cents) -
      discountCents +
      coverCents +
      tipCents;
}

/// Una cuenta ya dividida. `suma de people + unassignedCents == totalCents`.
class BillSplit {
  const BillSplit({
    required this.people,
    required this.itemsCents,
    required this.discountCents,
    required this.coverCents,
    required this.tipCents,
    required this.unassignedItems,
    required this.unassignedCents,
  });

  final List<PersonShare> people;
  final int itemsCents;

  /// Lo que se descuenta (positivo). Nunca más que [itemsCents].
  final int discountCents;

  /// El cubierto de todas las personas.
  final int coverCents;
  final int tipCents;

  final List<BillItem> unassignedItems;

  /// Lo que todavía no paga nadie: los ítems sin asignar, con su parte del
  /// descuento (y la propina, si no hay personas).
  final int unassignedCents;

  /// La cuenta sin propina, comparable con el total del ticket.
  int get billCents => itemsCents - discountCents + coverCents;

  int get totalCents => billCents + tipCents;

  /// Si ya se puede cobrar: hay ítems y personas, y nada sin asignar.
  bool get isFinal =>
      itemsCents > 0 && people.isNotEmpty && unassignedItems.isEmpty;
}

/// Calcula cuánto paga cada persona de [bill].
///
/// El descuento se reparte según lo que consumió cada uno; la propina, en
/// partes iguales entre todas las personas. Lo que falta asignar participa del
/// descuento como si fuera una persona más, para no cargárselo a nadie.
BillSplit splitBill(Bill bill) {
  final people = bill.people;
  final unassigned = [
    for (final i in bill.items)
      if (!i.isAssigned) i,
  ];
  final unassignedItemsCents = unassigned.fold(0, (s, i) => s + i.totalCents);
  final itemsCents = bill.items.fold(0, (s, i) => s + i.totalCents);

  final lines = {
    for (final p in people) p.id: <({BillItem item, int cents})>[],
  };
  for (final item in bill.items) {
    if (!item.isAssigned) continue;
    // En el orden de las personas, para que los centavos no dependan del
    // orden en que se marcaron.
    final eaters = [
      for (final p in people)
        if (item.shares.containsKey(p.id)) p.id,
    ];
    final parts = splitProportionally(item.totalCents, [
      for (final id in eaters) item.shares[id]!,
    ]);
    for (final (i, id) in eaters.indexed) {
      lines[id]!.add((item: item, cents: parts[i]));
    }
  }

  // El último lugar es el de lo que falta asignar, si hay.
  final hasRest = unassigned.isNotEmpty;
  final consumed = [
    for (final p in people) lines[p.id]!.fold(0, (s, l) => s + l.cents),
    if (hasRest) unassignedItemsCents,
  ];

  final wanted = bill.discount?.amountOn(itemsCents) ?? 0;
  final discountCents = wanted > itemsCents ? itemsCents : wanted;
  final discounts = consumed.isEmpty
      ? const <int>[]
      : splitProportionally(discountCents, consumed);

  final coverCents = bill.coverCents * people.length;
  final beforeTip = [
    for (final (i, cents) in consumed.indexed)
      cents - discounts[i] + (i < people.length ? bill.coverCents : 0),
  ];
  // Sin nadie ni nada cargado no hay sobre qué dejar propina.
  final tipCents = itemsCents == 0
      ? 0
      : bill.tip?.amountOn(itemsCents - discountCents + coverCents) ?? 0;
  final tips = beforeTip.isEmpty
      ? const <int>[]
      : splitProportionally(tipCents, [
          // En partes iguales: el servicio fue el mismo para todos. Lo sin
          // asignar solo la lleva si todavía no hay personas.
          for (var i = 0; i < beforeTip.length; i++) i < people.length ? 1 : 0,
        ]);

  return BillSplit(
    people: [
      for (final (i, p) in people.indexed)
        PersonShare(
          person: p,
          items: lines[p.id]!,
          discountCents: discounts[i],
          coverCents: bill.coverCents,
          tipCents: tips[i],
        ),
    ],
    itemsCents: itemsCents,
    discountCents: discountCents,
    coverCents: coverCents,
    tipCents: tipCents,
    unassignedItems: unassigned,
    unassignedCents: hasRest ? beforeTip.last + tips.last : 0,
  );
}

/// El resultado como texto, para mandarlo por mensaje.
String billSummaryText(BillSplit split) => [
  'Total de la cuenta: ${formatCents(split.totalCents)}',
  if (split.tipCents > 0) '(con ${formatCents(split.tipCents)} de propina)',
  '',
  for (final p in split.people)
    '• ${p.person.name}: ${formatCents(p.totalCents)}',
].join('\n');
