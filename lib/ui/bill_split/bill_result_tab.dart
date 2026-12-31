import 'package:flutter/material.dart';

import '../../domain/bill_split.dart';
import '../../domain/models/bill.dart';
import '../../domain/money.dart';
import '../theme.dart';

/// "Milanesa ×2", o solo el nombre si es uno.
String billItemTitle(BillItem item) =>
    item.quantity == 1 ? item.name : '${item.name} ×${item.quantity}';

/// Cuánto paga cada uno, con el detalle al tocarlo.
class BillResultTab extends StatelessWidget {
  const BillResultTab({
    super.key,
    required this.split,
    required this.ticketWarning,
    required this.onCopy,
  });

  final BillSplit split;

  /// Aviso de que lo cargado no coincide con el ticket, si pasa.
  final String? ticketWarning;
  final VoidCallback onCopy;

  /// Qué falta para que los montos sean definitivos, o `null` si nada.
  String? get _missing {
    if (split.itemsCents == 0) return 'Cargá los ítems del ticket.';
    if (split.people.isEmpty) return 'Agregá a las personas.';
    if (split.unassignedItems.isEmpty) return null;
    final names = split.unassignedItems.map(billItemTitle).join(', ');
    return 'Falta asignar: $names. Son '
        '${formatCents(split.unassignedCents)} de la cuenta, y hasta '
        'entonces estos montos no son definitivos.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = _missing;
    final onInkMuted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.onInk.withValues(alpha: 0.7),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        HighlightCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Total de la cuenta', style: onInkMuted),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatCents(split.totalCents),
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: AppColors.onInk,
                  ),
                ),
              ),
              if (split.tipCents > 0) ...[
                const SizedBox(height: 8),
                Text(
                  'Con ${formatCents(split.tipCents)} de propina',
                  style: onInkMuted,
                ),
              ],
            ],
          ),
        ),
        for (final notice in [?missing, ?ticketWarning]) _Notice(text: notice),
        if (split.people.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final p in split.people)
            _PersonCard(share: p, isFinal: split.isFinal),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: split.isFinal ? onCopy : null,
            icon: const Icon(Icons.copy),
            label: const Text('Copiar resumen'),
          ),
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.share, required this.isFinal});

  final PersonShare share;
  final bool isFinal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        // Sin las líneas que agrega al abrirse.
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Text(share.person.name),
        subtitle: isFinal ? null : const Text('Hasta ahora'),
        // Reemplaza la flecha: el monto es lo que importa.
        trailing: Text(
          formatCents(share.totalCents),
          style: theme.textTheme.titleMedium?.copyWith(
            color: isFinal ? AppColors.ink : AppColors.textMuted,
          ),
        ),
        children: [
          if (share.items.isEmpty) const _Line('Sin ítems asignados', null),
          for (final (:item, :cents) in share.items)
            _Line(_itemLabel(item), formatCents(cents)),
          if (share.discountCents > 0)
            _Line('Descuento', formatCents(-share.discountCents)),
          if (share.coverCents > 0)
            _Line('Cubierto', formatCents(share.coverCents)),
          if (share.tipCents > 0) _Line('Propina', formatCents(share.tipCents)),
        ],
      ),
    );
  }

  /// Aclara si el ítem fue compartido, para que se entienda el monto.
  String _itemLabel(BillItem item) {
    final title = billItemTitle(item);
    if (item.shares.length == 1) return title;
    final total = item.shares.values.fold(0, (a, b) => a + b);
    final own = item.shares[share.person.id]!;
    return '$title ($own de $total partes)';
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.amount);

  final String label;
  final String? amount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        if (amount != null) ...[const SizedBox(width: 12), Text(amount!)],
      ],
    ),
  );
}
