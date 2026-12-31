import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/group_data_repository.dart';
import '../../domain/models/expense.dart';
import '../../domain/summary.dart';
import '../format.dart';
import 'expense_list.dart';

/// Gastos de una categoría en el período elegido en el Resumen.
class CategoryExpensesScreen extends StatelessWidget {
  const CategoryExpensesScreen({
    super.key,
    required this.data,
    required this.personal,
    required this.categoryId,
    required this.month,
    required this.onRefresh,
    required this.onTapExpense,
  });

  /// Los datos del grupo, que `GroupScreen` actualiza en cada recarga.
  final ValueListenable<GroupData> data;

  /// Si es un grupo personal: no muestra quién pagó.
  final bool personal;
  final String categoryId;

  /// `null` = todos los meses.
  final DateTime? month;
  final Future<void> Function() onRefresh;
  final void Function(GroupData, Expense) onTapExpense;

  @override
  Widget build(BuildContext context) {
    final month = this.month;
    return ValueListenableBuilder<GroupData>(
      valueListenable: data,
      builder: (context, data, _) {
        final expenses = expensesInCategory(
          expensesInMonth(data.expenses, month),
          categoryId,
        );
        return Scaffold(
          appBar: AppBar(title: Text(data.categoryName(categoryId))),
          body: RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                ExpensesTotalCard(
                  label: month == null ? 'Todos los meses' : formatMonth(month),
                  expenses: expenses,
                ),
                const SizedBox(height: 20),
                if (expenses.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'No quedan gastos de esta categoría en este período.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ExpenseMovements(
                    data: data,
                    expenses: expenses,
                    showPayer: !personal,
                    onTapExpense: (e) => onTapExpense(data, e),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
