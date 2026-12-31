import 'package:flutter/material.dart';

import '../../data/loans_repository.dart';
import '../../domain/models/loan.dart';
import '../../domain/money.dart';
import '../dialogs.dart';
import '../format.dart';
import '../theme.dart';
import 'loan_actions.dart';

/// Un préstamo: cuánto falta y sus devoluciones.
class LoanScreen extends StatelessWidget {
  const LoanScreen({super.key, required this.session, required this.loanId});

  final LoansSession session;
  final String loanId;

  Future<void> _delete(BuildContext context, Loan loan) async {
    final yes = await confirm(
      context,
      title: '¿Borrar este préstamo?',
      message: loan.repayments.isEmpty
          ? 'No se puede deshacer.'
          : 'También se borran sus devoluciones '
                '(${formatCents(loan.repaidCents)}). No se puede deshacer.',
      action: 'Borrar',
    );
    if (!yes || !context.mounted) return;
    final navigator = Navigator.of(context);
    final deleted = await session.run(
      context,
      () => session.repository.deleteLoan(loan.id),
    );
    if (deleted && context.mounted) navigator.pop();
  }

  Future<void> _deleteRepayment(BuildContext context, LoanRepayment r) async {
    final yes = await confirm(
      context,
      title: '¿Borrar esta devolución?',
      message:
          'Los ${formatCents(r.amountCents)} vuelven a figurar como '
          'pendientes.',
      action: 'Borrar',
    );
    if (!yes || !context.mounted) return;
    await session.run(context, () => session.repository.deleteRepayment(r.id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<LoansData?>(
      valueListenable: session.data,
      builder: (context, data, _) {
        final loan = data?.loan(loanId);
        // Recién borrado: queda vacía mientras se cierra.
        if (loan == null) return Scaffold(appBar: AppBar());
        final name = data!.person(loan.personId)?.name ?? '';
        return Scaffold(
          appBar: AppBar(
            title: Text(loanTitle(loan)),
            actions: [
              IconButton(
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => session.openForm(context, loan: loan),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Borrar',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(context, loan),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: session.reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                HighlightCard(
                  dark: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loan.isSettled
                            ? 'Saldado'
                            : loan.lent
                            ? '$name te debe'
                            : 'Le debés a $name',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatCents(
                          loan.isSettled ? loan.amountCents : loan.pendingCents,
                        ),
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${loan.lent ? 'Le prestaste' : 'Te prestó'} '
                        '${formatCents(loan.amountCents)} el '
                        '${formatDate(loan.date)}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                if (!loan.isSettled) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () =>
                        session.repay(context, personName: name, loans: [loan]),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Registrar devolución'),
                  ),
                ],
                if (loan.repayments.isNotEmpty)
                  LoanSection(
                    title: 'Devoluciones',
                    children: [
                      for (final r in loan.repayments)
                        ListTile(
                          title: Text(formatCents(r.amountCents)),
                          subtitle: Text(formatDate(r.date)),
                          trailing: IconButton(
                            tooltip: 'Borrar devolución',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _deleteRepayment(context, r),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
