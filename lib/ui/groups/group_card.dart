import 'package:flutter/material.dart';

import '../../data/group_data_repository.dart';
import '../../data/loans_repository.dart';
import '../../domain/balance.dart';
import '../../domain/loans.dart';
import '../../domain/models/group.dart';
import '../../domain/money.dart';
import '../../domain/summary.dart';
import '../format.dart';
import '../theme.dart';

/// Un grupo en la pantalla inicial: el dato que importa según su tipo y un
/// botón para cargar algo sin entrar.
class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.group,
    required this.data,
    required this.loans,
    required this.failed,
    required this.currentUserId,
    required this.onTap,
    required this.onAdd,
  });

  final Group group;

  /// Los datos del grupo, o `null` si no cargaron o es de préstamos.
  final GroupData? data;

  /// Los préstamos, o `null` si no cargaron o es de otro tipo.
  final LoansData? loans;

  /// Si falló la última carga de sus datos.
  final bool failed;
  final String? currentUserId;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final isLoans = group.kind == GroupKind.loans;
    final loaded = data != null || loans != null;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
        leading: KindAvatar(kind: group.kind),
        title: Text(group.name),
        subtitle: Text.rich(TextSpan(children: _summary(context))),
        trailing: IconButton(
          tooltip: isLoans
              ? 'Agregar préstamo en ${group.name}'
              : 'Agregar gasto en ${group.name}',
          style: IconButton.styleFrom(
            backgroundColor: AppColors.accentTint,
            minimumSize: const Size.square(48),
          ),
          icon: const Icon(Icons.add),
          // El formulario necesita las categorías, miembros o personas.
          onPressed: loaded ? onAdd : null,
        ),
        onTap: onTap,
      ),
    );
  }

  List<InlineSpan> _summary(BuildContext context) {
    final data = this.data;
    final loans = this.loans;
    if (loans != null) return _loansSummary(context, loans);
    if (data != null) {
      return group.isPersonal
          ? _monthSummary(context, data)
          : _balanceSummary(context, data);
    }
    return [TextSpan(text: failed ? 'No se pudo cargar el resumen' : '…')];
  }

  /// Lo gastado en el mes en curso.
  List<InlineSpan> _monthSummary(BuildContext context, GroupData data) {
    final month = monthOf(DateTime.now());
    final total = expensesInMonth(
      data.expenses,
      month,
    ).fold(0, (sum, e) => sum + e.amountCents);
    if (total == 0) {
      return [TextSpan(text: 'Sin gastos en ${monthName(month)}')];
    }
    return [
      _amount(context, total, AppColors.ink),
      TextSpan(text: ' en ${monthName(month)}'),
    ];
  }

  /// El saldo propio, de todo el historial como en la pestaña Saldo.
  List<InlineSpan> _balanceSummary(BuildContext context, GroupData data) {
    if (data.members.length < 2) {
      return const [TextSpan(text: 'Invitá a alguien para repartir')];
    }
    if (data.expenses.isEmpty && data.settlements.isEmpty) {
      return const [TextSpan(text: 'Todavía no hay gastos')];
    }
    final balance =
        netBalances(
          memberIds: data.memberIds,
          expenses: data.expenses,
          settlements: data.settlements,
          leftOn: data.leftOn,
        )[currentUserId] ??
        0;
    if (balance == 0) return const [TextSpan(text: 'Estás a mano')];
    return balance > 0 ? _owed(context, balance) : _owes(context, -balance);
  }

  List<InlineSpan> _loansSummary(BuildContext context, LoansData data) {
    final owed = pendingTotal(data.loans, lent: true);
    final owes = pendingTotal(data.loans, lent: false);
    if (owed == 0 && owes == 0) {
      return [
        TextSpan(
          text: data.loans.isEmpty
              ? 'Todavía no hay préstamos'
              : 'Nada pendiente',
        ),
      ];
    }
    return [
      if (owed > 0) ..._owed(context, owed),
      if (owed > 0 && owes > 0) const TextSpan(text: '\n'),
      if (owes > 0) ..._owes(context, owes),
    ];
  }

  List<InlineSpan> _owed(BuildContext context, int cents) => [
    const TextSpan(text: 'Te deben '),
    _amount(context, cents, AppColors.positive),
  ];

  List<InlineSpan> _owes(BuildContext context, int cents) => [
    const TextSpan(text: 'Debés '),
    _amount(context, cents, AppColors.red),
  ];

  TextSpan _amount(BuildContext context, int cents, Color color) => TextSpan(
    text: formatCents(cents),
    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
  );
}

/// Ícono de cada tipo, con uno de los colores del logo para distinguirlos.
class KindAvatar extends StatelessWidget {
  const KindAvatar({super.key, required this.kind});

  final GroupKind kind;

  @override
  Widget build(BuildContext context) {
    final (icon, background, foreground) = switch (kind) {
      GroupKind.shared => (
        Icons.group_outlined,
        AppColors.accent,
        AppColors.ink,
      ),
      GroupKind.personal => (
        Icons.person_outline,
        AppColors.ink,
        AppColors.onInk,
      ),
      GroupKind.loans => (
        Icons.handshake_outlined,
        AppColors.coral,
        AppColors.ink,
      ),
    };
    return CircleAvatar(
      radius: 22,
      backgroundColor: background,
      foregroundColor: foreground,
      child: Icon(icon),
    );
  }
}
