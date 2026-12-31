import 'package:flutter/material.dart';

import '../../data/group_data_repository.dart';
import '../../domain/models/expense.dart';
import '../../domain/money.dart';
import '../category_icon.dart';
import '../format.dart';
import '../theme.dart';

/// Tarjeta azul con el total de [expenses] y cuántos son.
class ExpensesTotalCard extends StatelessWidget {
  const ExpensesTotalCard({
    super.key,
    required this.label,
    required this.expenses,
  });

  final String label;
  final List<Expense> expenses;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = expenses.fold(0, (sum, e) => sum + e.amountCents);
    return HighlightCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.onInk.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            formatCents(total),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: AppColors.onInk,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              expenses.length == 1 ? '1 gasto' : '${expenses.length} gastos',
              style: theme.textTheme.labelMedium?.copyWith(
                color: AppColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Título "Movimientos" y la tarjeta con una fila por gasto, en el orden de
/// [expenses].
class ExpenseMovements extends StatelessWidget {
  const ExpenseMovements({
    super.key,
    required this.data,
    required this.expenses,
    required this.showPayer,
    required this.onTapExpense,
  });

  final GroupData data;
  final List<Expense> expenses;

  /// `false` en los grupos personales, donde siempre paga uno mismo.
  final bool showPayer;
  final void Function(Expense) onTapExpense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text('Movimientos', style: theme.textTheme.titleMedium),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final e in expenses)
                  ListTile(
                    leading: CategoryAvatar(
                      categoryName: data.categoryName(e.categoryId),
                    ),
                    title: Text(
                      e.description.isEmpty
                          ? data.categoryName(e.categoryId)
                          : e.description,
                    ),
                    subtitle: Text(
                      [
                        if (showPayer) 'Pagó ${data.memberName(e.paidBy)}',
                        formatDate(e.date),
                      ].join(' · '),
                    ),
                    trailing: Text(
                      formatCents(e.amountCents),
                      style: theme.textTheme.titleSmall,
                    ),
                    onTap: () => onTapExpense(e),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
