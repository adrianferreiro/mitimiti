import 'package:flutter/material.dart';

import '../../data/app_exception.dart';
import '../../data/loans_repository.dart';
import '../../domain/models/loan.dart';
import '../../domain/money.dart';
import 'loan_actions.dart';

/// Alta o edición de un préstamo. Hace `pop(true)` si guardó.
class LoanFormScreen extends StatefulWidget {
  const LoanFormScreen({
    super.key,
    required this.groupId,
    required this.repository,
    required this.people,
    this.personId,
    this.loan,
  });

  final String groupId;
  final LoansRepository repository;
  final List<LoanPerson> people;

  /// Persona ya elegida, si se entra desde la suya.
  final String? personId;

  /// El préstamo a editar, o `null` para cargar uno nuevo.
  final Loan? loan;

  @override
  State<LoanFormScreen> createState() => _LoanFormScreenState();
}

/// Opción "Nueva persona" del selector (los ids reales nunca son vacíos).
const _newPerson = '';

class _LoanFormScreenState extends State<LoanFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  late final _amount = TextEditingController(
    text: widget.loan == null
        ? ''
        : formatCents(widget.loan!.amountCents).replaceFirst(r'$', ''),
  );
  late final _note = TextEditingController(text: widget.loan?.note ?? '');
  late bool _lent = widget.loan?.lent ?? true;
  late DateTime _date = widget.loan?.date ?? today();
  late String? _personId =
      widget.loan?.personId ??
      widget.personId ??
      (widget.people.isEmpty ? _newPerson : null);

  bool _busy = false;

  bool get _editing => widget.loan != null;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  /// La persona elegida. Si se escribió el nombre de una que ya existe (aunque
  /// cambien las mayúsculas), usa esa en vez de duplicarla.
  Future<String> _resolvePerson() async {
    if (_personId != _newPerson) return _personId!;
    final name = _name.text.trim();
    for (final p in widget.people) {
      if (p.name.toLowerCase() == name.toLowerCase()) return p.id;
    }
    return widget.repository.ensurePerson(widget.groupId, name);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final amountCents = parseCents(_amount.text)!;
    final note = _note.text.trim();
    try {
      final personId = await _resolvePerson();
      if (_editing) {
        await widget.repository.updateLoan(
          loanId: widget.loan!.id,
          personId: personId,
          lent: _lent,
          amountCents: amountCents,
          note: note,
          date: _date,
        );
      } else {
        await widget.repository.addLoan(
          groupId: widget.groupId,
          personId: personId,
          lent: _lent,
          amountCents: amountCents,
          note: note,
          date: _date,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError('No se pudo conectar. Revisá tu conexión a internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final repaid = widget.loan?.repaidCents ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Editar préstamo' : 'Nuevo préstamo'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Presté')),
                ButtonSegment(value: false, label: Text('Me prestaron')),
              ],
              selected: {_lent},
              onSelectionChanged: (s) => setState(() => _lent = s.first),
            ),
            const SizedBox(height: 16),
            if (widget.people.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                initialValue: _personId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _lent ? '¿A quién?' : '¿Quién te prestó?',
                ),
                items: [
                  for (final p in widget.people)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                  const DropdownMenuItem(
                    value: _newPerson,
                    child: Text('Nueva persona…'),
                  ),
                ],
                onChanged: (v) => setState(() => _personId = v),
                validator: (v) => v == null ? 'Elegí una persona' : null,
              ),
              const SizedBox(height: 16),
            ],
            if (_personId == _newPerson) ...[
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Nombre de la persona',
                  hintText: 'Ej: Juan',
                ),
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Ingresá un nombre' : null,
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _amount,
              decoration: const InputDecoration(
                labelText: 'Monto',
                prefixText: r'$ ',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) {
                final cents = parseCents(v ?? '');
                if (cents == null) return 'Ingresá un monto válido';
                if (cents <= 0) return 'El monto tiene que ser mayor a 0';
                if (cents < repaid) {
                  return 'Ya se devolvieron ${formatCents(repaid)}: no puede '
                      'ser menor';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: '¿Para qué? (opcional)',
                hintText: 'Ej: fútbol',
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            DateField(date: _date, onChanged: (d) => setState(() => _date = d)),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_editing ? 'Guardar cambios' : 'Agregar préstamo'),
            ),
          ],
        ),
      ),
    );
  }
}
