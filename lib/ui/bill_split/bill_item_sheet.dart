import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/money.dart';
import '../theme.dart';

/// Lo que se carga de un ítem, sin a quién le toca.
typedef BillItemData = ({String name, int quantity, int unitCents});

/// Hoja para cargar ítems uno atrás del otro, o editar uno ([initial]).
/// Avisa cada ítem con [onSave].
class BillItemSheet extends StatefulWidget {
  const BillItemSheet({super.key, required this.onSave, this.initial});

  final ValueChanged<BillItemData> onSave;
  final BillItemData? initial;

  @override
  State<BillItemSheet> createState() => _BillItemSheetState();
}

class _BillItemSheetState extends State<BillItemSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _quantity = TextEditingController(
    text: '${widget.initial?.quantity ?? 1}',
  );
  late final _price = TextEditingController(
    text: widget.initial == null
        ? ''
        : formatCents(widget.initial!.unitCents).replaceFirst(r'$', ''),
  );
  final _nameFocus = FocusNode();

  /// $100.000.000: deja lejos el límite de los `int` al multiplicar.
  static const _maxUnitCents = 10000000000;

  /// El último agregado, para confirmar que quedó.
  String? _added;

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _price.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  int? get _totalCents {
    final quantity = int.tryParse(_quantity.text);
    final price = parseCents(_price.text);
    return quantity == null || price == null ? null : quantity * price;
  }

  /// Guarda lo cargado si es válido. Devuelve si lo hizo.
  bool _save() {
    if (!_formKey.currentState!.validate()) return false;
    widget.onSave((
      name: _name.text.trim(),
      quantity: int.parse(_quantity.text),
      unitCents: parseCents(_price.text)!,
    ));
    return true;
  }

  void _submit() {
    final summary = '${_name.text.trim()} · ${formatCents(_totalCents ?? 0)}';
    if (!_save()) return;
    if (_editing) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _added = summary;
      _name.clear();
      _quantity.text = '1';
      _price.clear();
    });
    _nameFocus.requestFocus();
  }

  /// Cierra. Si quedó un ítem a medio cargar, primero hay que completarlo.
  void _done() {
    final empty = _name.text.trim().isEmpty && _price.text.trim().isEmpty;
    if (empty || _save()) Navigator.of(context).pop();
  }

  /// Botón que deja la cantidad en [quantity]; desactivado si no es válida.
  Widget _stepButton({
    required String tooltip,
    required IconData icon,
    required int quantity,
  }) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon),
    style: IconButton.styleFrom(
      backgroundColor: AppColors.accentTint,
      disabledBackgroundColor: AppColors.background,
      minimumSize: const Size.square(48),
    ),
    onPressed: quantity < 1 || quantity > 999
        ? null
        : () => setState(() => _quantity.text = '$quantity'),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _totalCents;
    // Vacío cuenta como 0: "+" lo deja en 1.
    final quantity = int.tryParse(_quantity.text) ?? 0;
    // La hoja es blanca: los campos usan el fondo de la app para verse.
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          fillColor: theme.scaffoldBackgroundColor,
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _editing ? 'Editar ítem' : 'Agregar ítems',
                  style: theme.textTheme.titleLarge,
                ),
                if (_added != null) ...[
                  const SizedBox(height: 4),
                  Semantics(liveRegion: true, child: Text('Agregado: $_added')),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  focusNode: _nameFocus,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: '¿Qué es?',
                    hintText: 'Ej: Milanesa',
                  ),
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Ingresá un nombre' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _quantity,
                        decoration: const InputDecoration(
                          labelText: 'Cantidad',
                        ),
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(3),
                        ],
                        // Al entrar queda seleccionado, para pisar el 1.
                        onTap: () => _quantity.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _quantity.text.length,
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (v) => (int.tryParse(v ?? '') ?? 0) <= 0
                            ? 'Mínimo 1'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    _stepButton(
                      tooltip: 'Uno menos',
                      icon: Icons.remove,
                      quantity: quantity - 1,
                    ),
                    const SizedBox(width: 8),
                    _stepButton(
                      tooltip: 'Uno más',
                      icon: Icons.add,
                      quantity: quantity + 1,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _price,
                  decoration: const InputDecoration(
                    labelText: 'Precio por unidad',
                    prefixText: r'$ ',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [LengthLimitingTextInputFormatter(14)],
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final cents = parseCents(v ?? '');
                    if (cents == null) return 'Ingresá un monto válido';
                    if (cents <= 0) return 'El monto tiene que ser mayor a 0';
                    return cents > _maxUnitCents ? 'Es demasiado alto' : null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                Text(
                  'Total del ítem: ${total == null ? '—' : formatCents(total)}',
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _submit,
                  child: Text(_editing ? 'Guardar cambios' : 'Agregar'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _editing
                      ? () => Navigator.of(context).pop()
                      : _done,
                  child: Text(_editing ? 'Cancelar' : 'Listo'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
