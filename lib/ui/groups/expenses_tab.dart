import 'package:flutter/material.dart';

import '../../data/group_data_repository.dart';
import '../../domain/models/expense.dart';
import '../../domain/summary.dart';
import '../format.dart';
import 'expense_list.dart';
import 'month_selector.dart';

/// Gastos del grupo en el mes elegido, más recientes primero.
class ExpensesTab extends StatelessWidget {
  const ExpensesTab({
    super.key,
    required this.data,
    required this.personal,
    required this.month,
    required this.onMonthChanged,
    required this.onRefresh,
    required this.onTapExpense,
  });

  final GroupData data;

  /// Si es un grupo personal: no muestra quién pagó.
  final bool personal;

  /// `null` = todos los meses.
  final DateTime? month;
  final void Function(DateTime?) onMonthChanged;
  final Future<void> Function() onRefresh;
  final void Function(Expense) onTapExpense;

  @override
  Widget build(BuildContext context) {
    final expenses = expensesInMonth(data.expenses, month);

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        // Deja lugar para que el botón flotante no tape el último gasto.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          MonthSelector(month: month, onChanged: onMonthChanged),
          const SizedBox(height: 12),
          if (expenses.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                data.expenses.isEmpty
                    ? 'Todavía no hay gastos.\nTocá "Gasto" para cargar el primero.'
                    : 'No hay gastos en ${formatMonth(month!).toLowerCase()}.',
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            ExpensesTotalCard(label: 'Total gastado', expenses: expenses),
            const SizedBox(height: 20),
            ExpenseMovements(
              data: data,
              expenses: expenses,
              showPayer: !personal,
              onTapExpense: onTapExpense,
            ),
          ],
        ],
      ),
    );
  }
}
