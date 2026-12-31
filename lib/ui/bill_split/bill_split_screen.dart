import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/bill_draft_store.dart';
import '../../domain/bill_split.dart';
import '../../domain/models/bill.dart';
import '../../domain/money.dart';
import '../dialogs.dart';
import '../theme.dart';
import 'bill_amount_dialog.dart';
import 'bill_assign_sheet.dart';
import 'bill_item_sheet.dart';
import 'bill_result_tab.dart';

/// Divide una cuenta según lo que consumió cada uno. No tiene relación con los
/// grupos: no crea gastos ni cambia saldos. Lo cargado queda guardado en el
/// teléfono hasta empezar de nuevo.
class BillSplitScreen extends StatefulWidget {
  const BillSplitScreen({super.key, required this.store, required this.userId});

  final BillDraftStore store;
  final String userId;

  @override
  State<BillSplitScreen> createState() => _BillSplitScreenState();
}

class _BillSplitScreenState extends State<BillSplitScreen> {
  /// `null` mientras carga el borrador.
  Bill? _loaded;

  Bill get _bill => _loaded!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bill = await widget.store.load(widget.userId);
    if (mounted) setState(() => _loaded = bill);
  }

  Future<void> _update(Bill bill) async {
    setState(() => _loaded = bill);
    try {
      await widget.store.save(widget.userId, bill);
    } catch (_) {
      _showMessage(
        'No se pudo guardar en el teléfono. Si cerrás la app, se '
        'pierde lo último que cargaste.',
      );
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _restart() async {
    final ok = await confirm(
      context,
      title: '¿Empezar de nuevo?',
      message: 'Se borran los ítems y las personas de esta cuenta.',
      action: 'Borrar todo',
    );
    if (ok && mounted) await _update(const Bill());
  }

  // Personas

  Future<void> _addPeople() async {
    final text = await showTextPrompt(
      context,
      title: 'Agregar personas',
      label: 'Nombres, separados por coma',
      hint: 'Ej: Ana, Beto, Caro',
      action: 'Agregar',
    );
    if (text == null || !mounted) return;
    var bill = _bill;
    final repeated = <String>[];
    for (final name in text.split(',').map((n) => n.trim())) {
      if (name.isEmpty) continue;
      if (bill.hasPersonNamed(name)) {
        repeated.add(name);
      } else {
        bill = bill.addPerson(name);
      }
    }
    await _update(bill);
    if (repeated.isNotEmpty) {
      _showMessage(
        'Ya estaba: ${repeated.join(', ')}. Usá un nombre distinto '
        'para cada persona.',
      );
    }
  }

  Future<void> _renamePerson(BillPerson person) async {
    final name = await showTextPrompt(
      context,
      title: 'Cambiar nombre',
      label: 'Nombre',
      action: 'Guardar',
      initialValue: person.name,
    );
    if (name == null || !mounted) return;
    if (_bill.hasPersonNamed(name, exceptId: person.id)) {
      _showMessage('Ya hay alguien que se llama $name.');
      return;
    }
    await _update(_bill.renamePerson(person.id, name));
  }

  Future<void> _removePerson(BillPerson person) async {
    if (_bill.items.any((i) => i.shares.containsKey(person.id))) {
      final ok = await confirm(
        context,
        title: '¿Quitar a ${person.name}?',
        message:
            'Lo que tenía asignado se reparte entre los demás de cada ítem. '
            'Si no había nadie más, queda sin asignar.',
        action: 'Quitar',
      );
      if (!ok || !mounted) return;
    }
    await _update(_bill.removePerson(person.id));
  }

  // Ítems

  Future<void> _showSheet(Widget sheet) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => sheet,
  );

  Future<void> _addItems() => _showSheet(
    BillItemSheet(
      onSave: (data) => _update(
        _bill.addItem(
          BillItem(
            id: _bill.nextId,
            name: data.name,
            quantity: data.quantity,
            unitCents: data.unitCents,
          ),
        ),
      ),
    ),
  );

  Future<void> _openItem(BillItem item) async {
    final action = await showModalBottomSheet<BillItemAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => BillAssignSheet(
        item: item,
        people: _bill.people,
        onChanged: (shares) =>
            _update(_bill.updateItem(item.withShares(shares))),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case BillItemAction.edit:
        // Con lo que se haya asignado recién.
        await _editItem(_bill.items.firstWhere((i) => i.id == item.id));
      case BillItemAction.delete:
        final ok = await confirm(
          context,
          title: '¿Borrar ${item.name}?',
          message: 'Se quita de la cuenta.',
          action: 'Borrar',
        );
        if (ok && mounted) await _update(_bill.removeItem(item.id));
      case null:
    }
  }

  Future<void> _editItem(BillItem item) => _showSheet(
    BillItemSheet(
      initial: (
        name: item.name,
        quantity: item.quantity,
        unitCents: item.unitCents,
      ),
      onSave: (data) => _update(
        _bill.updateItem(
          BillItem(
            id: item.id,
            name: data.name,
            quantity: data.quantity,
            unitCents: data.unitCents,
            shares: item.shares,
          ),
        ),
      ),
    ),
  );

  // Cubierto, descuento, propina y total del ticket

  Future<void> _editCover() async {
    final result = await showAmountDialog(
      context,
      title: 'Cubierto',
      help: 'Lo que cobran por cada persona.',
      initialCents: _bill.coverCents == 0 ? null : _bill.coverCents,
    );
    if (result != null && mounted) {
      await _update(_bill.withCover(result.value ?? 0));
    }
  }

  Future<void> _editDiscount() async {
    final itemsCents = splitBill(_bill).itemsCents;
    final result = await showAdjustmentDialog(
      context,
      title: 'Descuento',
      help: 'Se reparte según lo que consumió cada uno.',
      initial: _bill.discount,
      // Si todavía no hay ítems no se puede controlar.
      maxCents: itemsCents == 0 ? null : itemsCents,
    );
    if (result != null && mounted) {
      await _update(_bill.withDiscount(result.value));
    }
  }

  Future<void> _editTip() async {
    final result = await showAdjustmentDialog(
      context,
      title: 'Propina',
      help:
          'Sobre la cuenta con descuento y cubierto. Se divide en partes '
          'iguales entre todos.',
      initial: _bill.tip,
    );
    if (result != null && mounted) await _update(_bill.withTip(result.value));
  }

  Future<void> _editTicketTotal() async {
    final result = await showAmountDialog(
      context,
      title: 'Total del ticket',
      help:
          'El que figura impreso, sin propina. Sirve para controlar que no '
          'falte nada.',
      initialCents: _bill.ticketTotalCents,
    );
    if (result != null && mounted) {
      await _update(_bill.withTicketTotal(result.value));
    }
  }

  /// Aviso si lo cargado no coincide con el total del ticket.
  String? _ticketWarning(BillSplit split) {
    final expected = _bill.ticketTotalCents;
    if (expected == null || split.itemsCents == 0) return null;
    final difference = expected - split.billCents;
    if (difference == 0) return null;
    return difference > 0
        ? 'Faltan ${formatCents(difference)} para llegar al total del ticket.'
        : 'Hay ${formatCents(-difference)} de más con respecto al total del '
              'ticket.';
  }

  Future<void> _copy(BillSplit split) async {
    await Clipboard.setData(ClipboardData(text: billSummaryText(split)));
    _showMessage('Resumen copiado. Ya lo podés pegar en un mensaje.');
  }

  @override
  Widget build(BuildContext context) {
    final bill = _loaded;
    if (bill == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dividir cuenta')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final split = splitBill(bill);
    final warning = _ticketWarning(split);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dividir cuenta'),
          actions: [
            IconButton(
              tooltip: 'Empezar de nuevo',
              icon: const Icon(Icons.restart_alt),
              onPressed: bill.isEmpty ? null : _restart,
            ),
            const SizedBox(width: 12),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const TabBar(
                  tabs: [
                    Tab(text: 'Cuenta', height: 44),
                    Tab(text: 'Cada uno paga', height: 44),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: TabBarView(
          children: [
            _billTab(bill, split, warning),
            BillResultTab(
              split: split,
              ticketWarning: warning,
              onCopy: () => _copy(split),
            ),
          ],
        ),
      ),
    );
  }

  Widget _billTab(Bill bill, BillSplit split, String? warning) {
    final theme = Theme.of(context);
    final alert = theme.textTheme.bodySmall?.copyWith(color: AppColors.red);
    final discount = bill.discount;
    final tip = bill.tip;
    final ticketTotal = bill.ticketTotalCents;
    // Un monto fijo que quedó grande al borrar ítems: se descuenta lo posible.
    final discountTooBig =
        discount != null &&
        split.itemsCents > 0 &&
        discount.amountOn(split.itemsCents) > split.itemsCents;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        TitledCard(
          title: 'Personas',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final p in bill.people)
                      InputChip(
                        label: Text(p.name),
                        tooltip: 'Cambiar nombre',
                        onPressed: () => _renamePerson(p),
                        onDeleted: () => _removePerson(p),
                        deleteButtonTooltipMessage: 'Quitar a ${p.name}',
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add),
                      label: const Text('Agregar'),
                      onPressed: _addPeople,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        TitledCard(
          title: 'Ítems',
          children: [
            for (final item in bill.items)
              ListTile(
                title: Text(billItemTitle(item)),
                subtitle: item.isAssigned
                    ? Text(_assignedTo(bill, item))
                    : Text('Sin asignar', style: alert),
                trailing: Text(
                  formatCents(item.totalCents),
                  style: theme.textTheme.titleSmall,
                ),
                onTap: () => _openItem(item),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Agregar ítems'),
              onTap: _addItems,
            ),
            if (split.unassignedItems.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    'Falta asignar '
                    '${formatCents(split.unassignedItems.fold(0, (s, i) => s + i.totalCents))}'
                    '. Tocá cada ítem para marcar quién lo consumió.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
          ],
        ),
        TitledCard(
          title: 'Extras (opcional)',
          children: [
            _extra(
              title: 'Cubierto por persona',
              value: bill.coverCents == 0 ? null : formatCents(bill.coverCents),
              onTap: _editCover,
            ),
            _extra(
              title: 'Descuento',
              value: discount == null ? null : formatAdjustment(discount),
              warning: discountTooBig
                  ? 'Supera los ítems: se descuentan '
                        '${formatCents(split.discountCents)}.'
                  : null,
              onTap: _editDiscount,
            ),
            _extra(
              title: 'Propina',
              value: tip == null ? null : formatAdjustment(tip),
              onTap: _editTip,
            ),
            _extra(
              title: 'Total del ticket, para controlar',
              value: ticketTotal == null ? null : formatCents(ticketTotal),
              warning: warning,
              onTap: _editTicketTotal,
            ),
          ],
        ),
      ],
    );
  }

  Widget _extra({
    required String title,
    required String? value,
    required VoidCallback onTap,
    String? warning,
  }) {
    final text = Theme.of(context).textTheme;
    return ListTile(
      title: Text(title),
      subtitle: warning == null
          ? null
          : Text(
              warning,
              style: text.bodySmall?.copyWith(color: AppColors.red),
            ),
      trailing: value == null
          ? const Icon(Icons.add)
          : Text(value, style: text.titleSmall),
      onTap: onTap,
    );
  }

  /// "Ana (2), Beto": con las partes si no son todas iguales.
  String _assignedTo(Bill bill, BillItem item) {
    final even = item.shares.values.toSet().length == 1;
    final names = [
      for (final p in bill.people)
        if (item.shares[p.id] case final parts?)
          even ? p.name : '${p.name} ($parts)',
    ].join(', ');
    return item.mayMissSomeone ? '$names · ¿falta alguien?' : names;
  }
}
