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

/// Un grupo con los datos que necesita la pantalla inicial. Tiene [data] o
/// [loans] según su tipo; los dos son `null` mientras no cargaron.
class HomeGroup {
  const HomeGroup({
    required this.group,
    required this.currentUserId,
    this.data,
    this.loans,
    this.failed = false,
  });

  final Group group;
  final String? currentUserId;
  final GroupData? data;
  final LoansData? loans;

  /// Si falló la última carga.
  final bool failed;

  bool get isLoaded => data != null || loans != null;

  /// Lo que le deben al usuario y lo que debe, en centavos. En los personales
  /// no hay deudas.
  ({int owed, int owes}) get debts {
    final loans = this.loans;
    if (loans != null) {
      return (
        owed: pendingTotal(loans.loans, lent: true),
        owes: pendingTotal(loans.loans, lent: false),
      );
    }
    final data = this.data;
    if (data == null || group.isPersonal || data.members.isEmpty) {
      return (owed: 0, owes: 0);
    }
    final balance =
        netBalances(
          memberIds: data.memberIds,
          expenses: data.expenses,
          settlements: data.settlements,
          leftOn: data.leftOn,
        )[currentUserId] ??
        0;
    return balance > 0 ? (owed: balance, owes: 0) : (owed: 0, owes: -balance);
  }

  /// Lo gastado en el mes en curso, en centavos.
  int get monthTotal => expensesInMonth(
    data?.expenses ?? const [],
    monthOf(DateTime.now()),
  ).fold(0, (sum, e) => sum + e.amountCents);
}

/// Tarjeta de un grupo: el monto que importa según su tipo como protagonista.
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.item, required this.onTap});

  final HomeGroup item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = _summary();
    final cents = summary.cents;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  KindAvatar(kind: item.group.kind, radius: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (cents != null)
                // Achica los montos largos en vez de cortarlos.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatCents(cents),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: summary.color,
                    ),
                  ),
                ),
              Text(
                summary.caption,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ({int? cents, Color color, String caption}) _summary() {
    ({int? cents, Color color, String caption}) only(String caption) =>
        (cents: null, color: AppColors.ink, caption: caption);

    if (!item.isLoaded) {
      return only(item.failed ? 'No se pudo cargar' : 'Cargando…');
    }
    if (item.group.isPersonal) {
      final month = monthName(DateTime.now());
      final total = item.monthTotal;
      return total == 0
          ? only('Sin gastos en $month')
          : (cents: total, color: AppColors.ink, caption: 'en $month');
    }

    final (:owed, :owes) = item.debts;
    if (owed > 0) {
      return (
        cents: owed,
        color: AppColors.positive,
        caption: owes > 0
            ? 'te deben · debés ${formatCents(owes)}'
            : 'te deben',
      );
    }
    if (owes > 0) return (cents: owes, color: AppColors.red, caption: 'debés');

    final data = item.data;
    if (data == null) {
      return only(
        item.loans!.loans.isEmpty ? 'Sin préstamos todavía' : 'Nada pendiente',
      );
    }
    if (data.members.length < 2) return only('Invitá a alguien para repartir');
    return only(data.expenses.isEmpty ? 'Sin gastos todavía' : 'Estás a mano');
  }
}

/// Ícono de cada tipo, con uno de los colores del logo para distinguirlos.
class KindAvatar extends StatelessWidget {
  const KindAvatar({super.key, required this.kind, this.radius = 22});

  final GroupKind kind;
  final double radius;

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
      radius: radius,
      backgroundColor: background,
      foregroundColor: foreground,
      child: Icon(icon, size: radius),
    );
  }
}
