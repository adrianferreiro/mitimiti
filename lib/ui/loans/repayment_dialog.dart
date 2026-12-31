import 'package:flutter/material.dart';

import '../../domain/loans.dart';
import '../../domain/models/loan.dart';
import '../../domain/money.dart';
import 'loan_actions.dart';

/// Lo que devuelve [RepaymentDialog].
typedef Repayment = ({List<LoanAllocation> allocations, DateTime date});

/// Registra una devolución, total o parcial. Con varios préstamos la reparte
/// empezando por los más viejos y muestra cómo queda antes de guardar.
class RepaymentDialog extends StatefulWidget {
  const RepaymentDialog({
    super.key,
    required this.personName,
    required this.loans,
  });

  final String personName;

  /// Pendientes, en el mismo sentido y con los más recientes primero.
  final List<Loan> loans;

  @override
  State<RepaymentDialog> createState() => _RepaymentDialogState();
}

class _RepaymentDialogState extends State<RepaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  var _partial = false;
  var _date = today();

  late final bool _lent = widget.loans.first.lent;
  late final int _total = pendingTotal(widget.loans, lent: _lent);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// Cómo se reparte lo elegido, o `null` si el monto todavía no es válido.
  List<LoanAllocation>? get _allocations {
    final cents = _partial ? parseCents(_amount.text) : _total;
    if (cents == null || cents <= 0 || cents > _total) return null;
    return allocateRepayment(widget.loans, cents);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context)
        .pop<Repayment>((allocations: _allocations!, date: _date));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allocations = _allocations;
    return AlertDialog(
      title: const Text('Registrar devolución'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _lent
                    ? '${widget.personName} te debe'
                    : 'Le debés a ${widget.personName}',
              ),
              const SizedBox(height: 4),
              Text(formatCents(_total), style: theme.textTheme.headlineSmall),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Todo')),
                  ButtonSegment(value: true, label: Text('Una parte')),
                ],
                selected: {_partial},
                onSelectionChanged: (s) => setState(() => _partial = s.first),
              ),
              if (_partial) ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _amount,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Monto devuelto',
                    prefixText: r'$ ',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (v) {
                    final cents = parseCents(v ?? '');
                    if (cents == null) return 'Ingresá un monto válido';
                    if (cents <= 0) return 'El monto tiene que ser mayor a 0';
                    if (cents > _total) {
                      return 'No puede ser mayor a ${formatCents(_total)}';
                    }
                    return null;
                  },
                  // Actualiza cómo se reparte.
                  onChanged: (_) => setState(() {}),
                  onFieldSubmitted: (_) => _submit(),
                ),
              ],
              if (widget.loans.length > 1 && allocations != null) ...[
                const SizedBox(height: 16),
                Text('Se aplica a', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                for (final a in allocations)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      a.amountCents == a.loan.pendingCents
                          ? '${loanTitle(a.loan)}: '
                                '${formatCents(a.amountCents)} (saldado)'
                          : '${loanTitle(a.loan)}: '
                                '${formatCents(a.amountCents)} (faltan '
                                '${formatCents(a.loan.pendingCents - a.amountCents)})',
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              DateField(
                date: _date,
                onChanged: (d) => setState(() => _date = d),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Registrar')),
      ],
    );
  }
}
