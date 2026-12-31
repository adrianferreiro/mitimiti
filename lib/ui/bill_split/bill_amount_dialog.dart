import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/models/bill.dart';
import '../../domain/money.dart';

/// Lo que devuelven los diálogos de este archivo: el valor nuevo, o `null`
/// adentro si se quitó. Si se canceló, el diálogo entero devuelve `null`.
typedef Edited<T> = ({T? value});

/// "10%" o "10,5%".
String formatPercent(int basisPoints) =>
    '${formatCents(basisPoints).replaceFirst(r'$', '')}%';

/// "10%" o "$1.500".
String formatAdjustment(BillAdjustment a) =>
    a.isPercent ? formatPercent(a.value) : formatCents(a.value);

/// Pide un monto fijo.
Future<Edited<int>?> showAmountDialog(
  BuildContext context, {
  required String title,
  required String help,
  int? initialCents,
}) async {
  final result = await showDialog<Edited<BillAdjustment>>(
    context: context,
    builder: (_) => _AdjustmentDialog(
      title: title,
      help: help,
      initial: initialCents == null ? null : BillAdjustment.fixed(initialCents),
      allowPercent: false,
    ),
  );
  return result == null ? null : (value: result.value?.value);
}

/// Pide un porcentaje o un monto fijo. El monto no puede superar [maxCents].
Future<Edited<BillAdjustment>?> showAdjustmentDialog(
  BuildContext context, {
  required String title,
  required String help,
  BillAdjustment? initial,
  int? maxCents,
}) => showDialog<Edited<BillAdjustment>>(
  context: context,
  builder: (_) => _AdjustmentDialog(
    title: title,
    help: help,
    initial: initial,
    allowPercent: true,
    maxCents: maxCents,
  ),
);

class _AdjustmentDialog extends StatefulWidget {
  const _AdjustmentDialog({
    required this.title,
    required this.help,
    required this.initial,
    required this.allowPercent,
    this.maxCents,
  });

  final String title;
  final String help;
  final BillAdjustment? initial;
  final bool allowPercent;
  final int? maxCents;

  @override
  State<_AdjustmentDialog> createState() => _AdjustmentDialogState();
}

class _AdjustmentDialogState extends State<_AdjustmentDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _value = TextEditingController(
    text: widget.initial == null
        ? ''
        : formatCents(widget.initial!.value).replaceFirst(r'$', ''),
  );
  late bool _percent = widget.initial?.isPercent ?? widget.allowPercent;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    // Un porcentaje con dos decimales se lee igual que un monto: 10,5 → 1050.
    final value = parseCents(_value.text)!;
    Navigator.of(context).pop<Edited<BillAdjustment>>((
      value: _percent
          ? BillAdjustment.percent(value)
          : BillAdjustment.fixed(value),
    ));
  }

  String? _validate(String? text) {
    final value = parseCents(text ?? '');
    if (value == null) {
      return _percent ? 'Ingresá un porcentaje' : 'Ingresá un monto válido';
    }
    if (value <= 0) return 'Tiene que ser mayor a 0';
    if (_percent) {
      return value > BillAdjustment.maxPercent
          ? 'No puede ser mayor a 100%'
          : null;
    }
    final max = widget.maxCents;
    return max != null && value > max
        ? 'No puede ser mayor a ${formatCents(max)}'
        : null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.help),
            const SizedBox(height: 16),
            if (widget.allowPercent) ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Porcentaje')),
                  ButtonSegment(value: false, label: Text('Monto')),
                ],
                selected: {_percent},
                onSelectionChanged: (s) => setState(() => _percent = s.first),
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _value,
              autofocus: true,
              decoration: InputDecoration(
                labelText: _percent ? 'Porcentaje' : 'Monto',
                prefixText: _percent ? null : r'$ ',
                suffixText: _percent ? '%' : null,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [LengthLimitingTextInputFormatter(14)],
              validator: _validate,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.initial != null)
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop<Edited<BillAdjustment>>((value: null)),
          child: const Text('Quitar'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Guardar')),
    ],
  );
}
