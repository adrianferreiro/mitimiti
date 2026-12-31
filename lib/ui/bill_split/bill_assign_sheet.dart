import 'package:flutter/material.dart';

import '../../domain/bill_split.dart';
import '../../domain/models/bill.dart';
import '../../domain/money.dart';
import '../theme.dart';

/// Lo que se puede pedir desde la hoja, además de asignar.
enum BillItemAction { edit, delete }

/// Hoja para marcar quiénes consumieron un ítem y cuántas partes cada uno.
/// Cada cambio se avisa enseguida con [onChanged].
class BillAssignSheet extends StatefulWidget {
  const BillAssignSheet({
    super.key,
    required this.item,
    required this.people,
    required this.onChanged,
  });

  final BillItem item;
  final List<BillPerson> people;
  final ValueChanged<Map<int, int>> onChanged;

  @override
  State<BillAssignSheet> createState() => _BillAssignSheetState();
}

class _BillAssignSheetState extends State<BillAssignSheet> {
  late BillItem _item = widget.item;

  void _update(Map<int, int> shares) {
    setState(() => _item = _item.withShares(shares));
    widget.onChanged(shares);
  }

  /// 0 partes es desmarcar.
  void _setParts(int personId, int parts) {
    final shares = {..._item.shares};
    if (parts > 0) {
      shares[personId] = parts;
    } else {
      shares.remove(personId);
    }
    _update(shares);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.textMuted,
    );
    final people = widget.people;
    final shares = _item.shares;
    final everyone = shares.length == people.length;
    final marked = [
      for (final p in people)
        if (shares.containsKey(p.id)) p.id,
    ];
    final amounts = marked.isEmpty
        ? const <int, int>{}
        : Map.fromIterables(
            marked,
            splitProportionally(_item.totalCents, [
              for (final id in marked) shares[id]!,
            ]),
          );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_item.name, style: theme.textTheme.titleLarge),
                      Text(
                        _item.quantity == 1
                            ? formatCents(_item.totalCents)
                            : '${_item.quantity} × '
                                  '${formatCents(_item.unitCents)} = '
                                  '${formatCents(_item.totalCents)}',
                        style: muted,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Editar ítem',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () =>
                      Navigator.of(context).pop(BillItemAction.edit),
                ),
                IconButton(
                  tooltip: 'Borrar ítem',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () =>
                      Navigator.of(context).pop(BillItemAction.delete),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (people.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Agregá primero a las personas para marcar quién lo '
                  'consumió.',
                  style: muted,
                ),
              )
            else ...[
              Row(
                children: [
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '¿Quiénes lo consumieron?',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _update(
                      everyone
                          ? const {}
                          : {for (final p in people) p.id: shares[p.id] ?? 1},
                    ),
                    child: Text(everyone ? 'Ninguno' : 'Todos'),
                  ),
                ],
              ),
              for (final p in people)
                _PersonRow(
                  name: p.name,
                  parts: shares[p.id] ?? 0,
                  cents: amounts[p.id],
                  onChanged: (parts) => _setParts(p.id, parts),
                ),
              if (_item.mayMissSomeone)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Son ${_item.quantity} y marcaste '
                    '${shares.values.fold(0, (a, b) => a + b)}. Si no falta '
                    'nadie, se reparte el total entre los marcados.',
                    style: muted,
                  ),
                ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Listo'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.name,
    required this.parts,
    required this.cents,
    required this.onChanged,
  });

  final String name;

  /// 0 si no lo consumió.
  final int parts;
  final int? cents;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: CheckboxListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          controlAffinity: ListTileControlAffinity.leading,
          value: parts > 0,
          onChanged: (checked) => onChanged(checked == true ? 1 : 0),
          title: Text(name),
          subtitle: cents == null ? null : Text(formatCents(cents!)),
        ),
      ),
      if (parts > 0) ...[
        IconButton(
          tooltip: 'Una parte menos para $name',
          icon: const Icon(Icons.remove),
          onPressed: parts > 1 ? () => onChanged(parts - 1) : null,
        ),
        Semantics(
          label: parts == 1 ? '1 parte' : '$parts partes',
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 24),
            child: Text(
              '$parts',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Una parte más para $name',
          icon: const Icon(Icons.add),
          onPressed: parts < 99 ? () => onChanged(parts + 1) : null,
        ),
      ],
    ],
  );
}
