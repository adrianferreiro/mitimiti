import 'package:flutter/material.dart';

import '../../data/loans_repository.dart';
import '../../domain/loans.dart';
import '../../domain/models/loan.dart';
import '../../domain/money.dart';
import '../dialogs.dart';
import '../format.dart';
import '../theme.dart';
import 'loan_actions.dart';
import 'loan_screen.dart';

/// Los préstamos con una persona. Si hay en los dos sentidos se muestran por
/// separado, sin compensarlos.
class PersonLoansScreen extends StatelessWidget {
  const PersonLoansScreen({
    super.key,
    required this.session,
    required this.personId,
  });

  final LoansSession session;
  final String personId;

  Future<void> _rename(BuildContext context, LoanPerson person) async {
    final name = await showTextPrompt(
      context,
      title: 'Renombrar',
      label: 'Nombre',
      action: 'Guardar',
      initialValue: person.name,
    );
    if (name == null || name == person.name || !context.mounted) return;
    await session.run(
      context,
      () => session.repository.renamePerson(person.id, name),
    );
  }

  Future<void> _delete(BuildContext context, LoanPerson person) async {
    final yes = await confirm(
      context,
      title: '¿Borrar a ${person.name}?',
      message: 'No tiene préstamos cargados.',
      action: 'Borrar',
    );
    if (!yes || !context.mounted) return;
    final navigator = Navigator.of(context);
    final deleted = await session.run(
      context,
      () => session.repository.deletePerson(person.id),
    );
    if (deleted && context.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LoansData?>(
      valueListenable: session.data,
      builder: (context, data, _) {
        final person = data?.person(personId);
        // Recién borrada: queda vacía mientras se cierra.
        if (person == null) return Scaffold(appBar: AppBar());
        final loans = data!.loansOf(personId);
        final pending = [
          for (final l in loans)
            if (!l.isSettled) l,
        ];
        final settled = [
          for (final l in loans)
            if (l.isSettled) l,
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text(person.name),
            actions: [
              IconButton(
                tooltip: 'Renombrar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _rename(context, person),
              ),
              if (loans.isEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Borrar',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, person),
                ),
              ],
              const SizedBox(width: 12),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => session.openForm(context, personId: personId),
            icon: const Icon(Icons.add),
            label: const Text('Préstamo'),
          ),
          body: RefreshIndicator(
            onRefresh: session.reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                for (final lent in const [true, false])
                  if (pendingTotal(loans, lent: lent) > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PendingCard(
                        session: session,
                        name: person.name,
                        loans: pendingLoans(loans, lent: lent),
                      ),
                    ),
                if (pending.isEmpty)
                  HighlightCard(
                    dark: false,
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle, size: 28),
                        const SizedBox(width: 12),
                        Text(
                          'No hay nada pendiente',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                if (pending.isNotEmpty)
                  LoanSection(
                    title: 'Pendientes',
                    children: [
                      for (final l in pending)
                        _LoanTile(session: session, loan: l),
                    ],
                  ),
                if (settled.isNotEmpty)
                  LoanSection(
                    title: 'Saldados',
                    children: [
                      for (final l in settled)
                        _LoanTile(session: session, loan: l),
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

/// Lo que falta en un sentido, con el botón para registrar una devolución.
class _PendingCard extends StatelessWidget {
  const _PendingCard({
    required this.session,
    required this.name,
    required this.loans,
  });

  final LoansSession session;
  final String name;
  final List<Loan> loans;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lent = loans.first.lent;
    return HighlightCard(
      dark: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lent ? '$name te debe' : 'Le debés a $name',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  formatCents(pendingTotal(loans, lent: lent)),
                  style: theme.textTheme.headlineMedium,
                ),
              ),
              FilledButton(
                onPressed: () =>
                    session.repay(context, personName: name, loans: loans),
                child: const Text('Saldar'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LoanTile extends StatelessWidget {
  const _LoanTile({required this.session, required this.loan});

  final LoansSession session;
  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final partial = !loan.isSettled && loan.repayments.isNotEmpty;
    return ListTile(
      title: Text(loanTitle(loan)),
      subtitle: Text(
        '${loan.lent ? 'Le prestaste' : 'Te prestó'} · '
        '${formatDate(loan.date)}',
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatCents(loan.isSettled ? loan.amountCents : loan.pendingCents),
            style: theme.textTheme.titleSmall?.copyWith(
              color: loan.isSettled
                  ? AppColors.textMuted
                  : loan.lent
                  ? AppColors.positive
                  : AppColors.red,
            ),
          ),
          if (partial)
            Text(
              'de ${formatCents(loan.amountCents)}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LoanScreen(session: session, loanId: loan.id),
        ),
      ),
    );
  }
}
