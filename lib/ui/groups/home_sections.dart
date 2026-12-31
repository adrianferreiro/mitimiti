import 'package:flutter/material.dart';

import '../../domain/models/expense.dart';
import '../../domain/models/group.dart';
import '../../domain/money.dart';
import '../category_icon.dart';
import '../format.dart';
import '../loans/loan_actions.dart';
import '../theme.dart';
import 'group_card.dart';

/// Tarjeta principal: lo que le deben al usuario y lo que debe, sumando
/// grupos y préstamos. Si solo lleva gastos propios, lo gastado en el mes.
class HomeTotalCard extends StatelessWidget {
  const HomeTotalCard({super.key, required this.items});

  final List<HomeGroup> items;

  @override
  Widget build(BuildContext context) {
    final withDebts = [
      for (final i in items)
        if (!i.group.isPersonal) i,
    ];
    final counted = withDebts.isEmpty ? items : withDebts;
    final pending = counted.where((i) => !i.isLoaded);
    // Un total a medio cargar confunde: se espera a tener todo, salvo lo que
    // falló.
    if (pending.any((i) => !i.failed)) {
      return const _TotalLayout(label: 'Cargando…', amount: '—');
    }
    final warning = pending.isEmpty
        ? null
        : 'Sin contar ${pending.map((i) => i.group.name).join(', ')}, que no '
              'se pudo cargar.';

    if (withDebts.isEmpty) {
      final total = items.fold(0, (sum, i) => sum + i.monthTotal);
      return _TotalLayout(
        label: 'Gastaste en ${monthName(DateTime.now())}',
        amount: formatCents(total),
        detail: warning,
      );
    }

    var owed = 0;
    var owes = 0;
    for (final i in withDebts) {
      final debts = i.debts;
      owed += debts.owed;
      owes += debts.owes;
    }
    if (owed == 0 && owes == 0) {
      return _TotalLayout(
        label: 'No debés ni te deben',
        amount: 'Estás al día',
        detail: warning,
      );
    }
    final details = [
      if (owed > 0 && owes > 0) 'Debés ${formatCents(owes)}',
      ?warning,
    ];
    return _TotalLayout(
      label: owed > 0 ? 'Te deben' : 'Debés',
      amount: formatCents(owed > 0 ? owed : owes),
      detail: details.isEmpty ? null : details.join('\n'),
    );
  }
}

class _TotalLayout extends StatelessWidget {
  const _TotalLayout({required this.label, required this.amount, this.detail});

  final String label;
  final String amount;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.onInk.withValues(alpha: 0.7),
    );
    return HighlightCard(
      padding: const EdgeInsets.all(24),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: muted),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount,
                style: theme.textTheme.displaySmall?.copyWith(
                  color: AppColors.onInk,
                ),
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 8),
              Text(detail!, style: muted),
            ],
          ],
        ),
      ),
    );
  }
}

/// Botón redondo con su texto debajo.
class QuickAction extends StatelessWidget {
  const QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.ink,
              child: Icon(icon),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Las acciones en una fila, o de a dos si no entran (pantalla angosta o letra
/// grande).
class QuickActions extends StatelessWidget {
  const QuickActions({super.key, required this.actions});

  final List<QuickAction> actions;

  /// Lo que necesita la palabra más larga con la letra normal.
  static const _minWidth = 70.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final needed = MediaQuery.textScalerOf(context).scale(_minWidth);
      final perRow = constraints.maxWidth / actions.length >= needed
          ? actions.length
          : 2;
      return Column(
        children: [
          for (var i = 0; i < actions.length; i += perRow)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final a in actions.skip(i).take(perRow))
                  Expanded(child: a),
              ],
            ),
        ],
      );
    },
  );
}

/// Las tarjetas de a dos por fila; si son impares, la última va a lo ancho.
class GroupGrid extends StatelessWidget {
  const GroupGrid({super.key, required this.items, required this.onTap});

  final List<HomeGroup> items;
  final void Function(Group) onTap;

  @override
  Widget build(BuildContext context) {
    Widget card(HomeGroup i) => GroupCard(item: i, onTap: () => onTap(i.group));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
            child: i + 1 == items.length
                ? card(items[i])
                // Las dos tarjetas de la fila con la misma altura.
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: card(items[i])),
                        const SizedBox(width: 12),
                        Expanded(child: card(items[i + 1])),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }
}

/// Los últimos gastos y préstamos de todos los grupos juntos.
class RecentMovements extends StatelessWidget {
  const RecentMovements({
    super.key,
    required this.items,
    required this.onTapExpense,
    required this.onTapGroup,
  });

  final List<HomeGroup> items;
  final void Function(HomeGroup, Expense) onTapExpense;
  final void Function(Group) onTapGroup;

  static const _count = 5;

  List<_Movement> _recent() {
    final now = DateTime.now();
    final movements = <_Movement>[
      for (final i in items) ...[
        for (final e
            in (i.data?.expenses ?? const <Expense>[])
                // Los cargados con fecha futura todavía no pasaron.
                .where((e) => !e.date.isAfter(now))
                .take(_count))
          (
            date: e.date,
            avatar: CategoryAvatar(
              categoryName: i.data!.categoryName(e.categoryId),
            ),
            title: e.description.isEmpty
                ? i.data!.categoryName(e.categoryId)
                : e.description,
            group: i.group.name,
            cents: e.amountCents,
            onTap: () => onTapExpense(i, e),
          ),
        if (i.loans case final loans?)
          for (final l in loans.loans.take(_count))
            (
              date: l.date,
              avatar: const KindAvatar(kind: GroupKind.loans),
              title: loanTitle(l),
              group:
                  '${l.lent ? 'Le prestaste a' : 'Te prestó'} '
                  '${loans.person(l.personId)?.name ?? ''}',
              cents: l.amountCents,
              onTap: () => onTapGroup(i.group),
            ),
      ],
    ];
    // `sort` no garantiza conservar el orden de los empates: se desempata por
    // la posición, que ya viene con lo último cargado primero.
    final indexed = movements.indexed.toList()
      ..sort((a, b) {
        final byDate = b.$2.date.compareTo(a.$2.date);
        return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
      });
    return [for (final (_, m) in indexed.take(_count)) m];
  }

  @override
  Widget build(BuildContext context) {
    final movements = _recent();
    if (movements.isEmpty) return const SizedBox.shrink();
    return TitledCard(
      title: 'Últimos movimientos',
      children: [
        for (final m in movements)
          ListTile(
            leading: m.avatar,
            title: Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${m.group} · ${relativeDate(m.date)}'),
            trailing: Text(
              formatCents(m.cents),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            onTap: m.onTap,
          ),
      ],
    );
  }
}

typedef _Movement = ({
  DateTime date,
  Widget avatar,
  String title,
  String group,
  int cents,
  VoidCallback onTap,
});
