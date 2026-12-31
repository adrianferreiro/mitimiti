import 'package:flutter/material.dart';

import '../../data/app_exception.dart';
import '../../data/loans_repository.dart';
import '../../domain/loans.dart';
import '../../domain/models/loan.dart';
import '../../domain/money.dart';
import '../format.dart';
import '../theme.dart';
import 'loan_form_screen.dart';
import 'repayment_dialog.dart';

/// Lo que comparten las pantallas de préstamos: los datos al día y las
/// acciones que los cambian. La dueña es `LoansScreen`.
class LoansSession {
  LoansSession({
    required this.groupId,
    required this.repository,
    required this.data,
    required this.reload,
  });

  final String groupId;
  final LoansRepository repository;

  /// Se actualiza en cada recarga. `null` hasta la primera carga.
  final ValueNotifier<LoansData?> data;

  /// Vuelve a cargar todo. Si falla, avisa y deja los datos anteriores.
  final Future<void> Function() reload;

  /// Corre [action], recarga y devuelve si salió bien. Si falla, muestra el
  /// error.
  Future<bool> run(BuildContext context, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } on AppException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return false;
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se pudo conectar. Revisá tu conexión a internet.'),
        ),
      );
      return false;
    }
    await reload();
    return true;
  }

  /// Carga un préstamo nuevo o edita [loan].
  Future<void> openForm(
    BuildContext context, {
    String? personId,
    Loan? loan,
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LoanFormScreen(
          groupId: groupId,
          repository: repository,
          people: data.value?.people ?? const [],
          personId: personId,
          loan: loan,
        ),
      ),
    );
    if (changed == true) await reload();
  }

  /// Registra una devolución de [loans], todos pendientes, de la misma
  /// persona y en el mismo sentido.
  Future<void> repay(
    BuildContext context, {
    required String personName,
    required List<Loan> loans,
  }) async {
    final repayment = await showDialog<Repayment>(
      context: context,
      builder: (_) => RepaymentDialog(personName: personName, loans: loans),
    );
    if (repayment == null || !context.mounted) return;
    await run(
      context,
      () => repository.addRepayments(
        groupId: groupId,
        allocations: repayment.allocations,
        date: repayment.date,
      ),
    );
  }
}

/// Para qué fue el préstamo, o "Préstamo" si no se anotó.
String loanTitle(Loan loan) => loan.note.isEmpty ? 'Préstamo' : loan.note;

/// "Te debe" / "Le debés", con el monto que falta en su color.
class PendingLabel extends StatelessWidget {
  const PendingLabel({super.key, required this.loans});

  final List<Loan> loans;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget line(String label, int cents, Color color) => Text.rich(
      TextSpan(
        text: '$label ',
        style: theme.textTheme.bodySmall,
        children: [
          TextSpan(
            text: formatCents(cents),
            style: theme.textTheme.titleSmall?.copyWith(color: color),
          ),
        ],
      ),
    );
    final owed = pendingTotal(loans, lent: true);
    final owes = pendingTotal(loans, lent: false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (owed > 0) line('te debe', owed, AppColors.positive),
        if (owes > 0) line('le debés', owes, AppColors.red),
        if (owed == 0 && owes == 0) const Text('al día'),
      ],
    );
  }
}

/// Título de sección y una tarjeta con [children].
class LoanSection extends StatelessWidget {
  const LoanSection({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: children),
          ),
        ),
      ],
    ),
  );
}

/// Campo que muestra una fecha y abre el selector al tocarlo.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.date, required this.onChanged});

  final DateTime date;
  final void Function(DateTime) onChanged;

  Future<void> _pick(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => _pick(context),
    borderRadius: BorderRadius.circular(4),
    child: InputDecorator(
      decoration: const InputDecoration(
        labelText: 'Fecha',
        suffixIcon: Icon(Icons.calendar_today),
      ),
      child: Text(formatDate(date)),
    ),
  );
}

/// Hoy, sin hora.
DateTime today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}
