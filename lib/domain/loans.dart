import 'models/loan.dart';

/// Cuánto de una devolución se aplica a un préstamo.
typedef LoanAllocation = ({Loan loan, int amountCents});

/// Préstamos sin terminar de devolver en un sentido: los que hizo el usuario
/// ([lent] `true`) o los que le hicieron. Mantiene el orden.
List<Loan> pendingLoans(List<Loan> loans, {required bool lent}) => [
  for (final l in loans)
    if (l.lent == lent && !l.isSettled) l,
];

/// Total que falta devolver en un sentido, en centavos.
int pendingTotal(List<Loan> loans, {required bool lent}) =>
    pendingLoans(loans, lent: lent).fold(0, (sum, l) => sum + l.pendingCents);

/// Reparte una devolución de [amountCents] entre [loans], empezando por los
/// más viejos. [loans] viene con los más recientes primero, como los carga el
/// repositorio.
///
/// Lanza [ArgumentError] si el monto no es mayor a 0 o supera lo que falta.
List<LoanAllocation> allocateRepayment(List<Loan> loans, int amountCents) {
  if (amountCents <= 0) {
    throw ArgumentError.value(amountCents, 'amountCents', 'debe ser > 0');
  }
  final allocations = <LoanAllocation>[];
  var left = amountCents;
  for (final loan in loans.reversed) {
    if (left == 0) break;
    if (loan.isSettled) continue;
    final part = left < loan.pendingCents ? left : loan.pendingCents;
    allocations.add((loan: loan, amountCents: part));
    left -= part;
  }
  if (left > 0) {
    throw ArgumentError.value(amountCents, 'amountCents', 'supera la deuda');
  }
  return allocations;
}
