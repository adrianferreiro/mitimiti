/// Alguien a quien el usuario le prestó o que le prestó. No tiene cuenta en
/// la app: es solo un nombre.
class LoanPerson {
  const LoanPerson({required this.id, required this.name});

  final String id;
  final String name;
}

/// Devolución total o parcial de un préstamo.
class LoanRepayment {
  LoanRepayment({
    required this.id,
    required this.amountCents,
    required this.date,
  }) {
    if (amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'debe ser > 0');
    }
  }

  final String id;

  /// Monto en centavos de ARS.
  final int amountCents;

  final DateTime date;
}

/// Plata prestada a [personId], o que esa persona le prestó al usuario.
class Loan {
  Loan({
    required this.id,
    required this.personId,
    required this.lent,
    required this.amountCents,
    required this.date,
    this.note = '',
    this.repayments = const [],
  }) {
    if (amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'debe ser > 0');
    }
  }

  final String id;
  final String personId;

  /// `true`: el usuario prestó. `false`: le prestaron.
  final bool lent;

  /// Monto original en centavos de ARS.
  final int amountCents;

  final DateTime date;

  /// Para qué fue. Puede estar vacío.
  final String note;

  /// Más recientes primero.
  final List<LoanRepayment> repayments;

  int get repaidCents => repayments.fold(0, (sum, r) => sum + r.amountCents);

  /// Lo que falta devolver.
  int get pendingCents => amountCents - repaidCents;

  bool get isSettled => pendingCents <= 0;
}
