import 'package:flutter/material.dart';

import '../../data/app_exception.dart';
import '../../data/auth_repository.dart';
import '../../data/groups_repository.dart';
import '../../data/loans_repository.dart';
import '../../data/profile_repository.dart';
import '../../domain/loans.dart';
import '../../domain/models/group.dart';
import '../../domain/models/loan.dart';
import '../../domain/money.dart';
import '../account/account_screen.dart';
import '../dialogs.dart';
import '../theme.dart';
import 'loan_actions.dart';
import 'person_loans_screen.dart';

/// Préstamos: cuánto le deben al usuario, cuánto debe y con quién.
class LoansScreen extends StatefulWidget {
  const LoansScreen({
    super.key,
    required this.group,
    required this.repository,
    required this.groups,
    required this.auth,
    required this.profile,
  });

  final Group group;
  final LoansRepository repository;
  final GroupsRepository groups;
  final AuthRepository auth;
  final ProfileRepository profile;

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  /// Copia local para reflejar un renombre sin volver a la lista.
  late Group _group = widget.group;

  final _data = ValueNotifier<LoansData?>(null);
  late final _session = LoansSession(
    groupId: widget.group.id,
    repository: widget.repository,
    data: _data,
    reload: _reload,
  );
  late final AppLifecycleListener _lifecycle;

  /// La primera carga falló y no hay nada para mostrar.
  bool _failed = false;

  /// Número de la última recarga: las anteriores que lleguen tarde se ignoran.
  int _lastLoad = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _reload);
    _reload();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _data.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final load = ++_lastLoad;
    try {
      final data = await widget.repository.load(widget.group.id);
      if (mounted && load == _lastLoad) _data.value = data;
    } catch (_) {
      if (!mounted || load != _lastLoad) return;
      if (_data.value == null) {
        setState(() => _failed = true);
      } else {
        _show('No se pudo actualizar. Mostrando lo último cargado.');
      }
    }
  }

  void _retry() {
    setState(() => _failed = false);
    _reload();
  }

  Future<void> _rename() async {
    final name = await showTextPrompt(
      context,
      title: 'Renombrar',
      label: 'Nombre',
      action: 'Guardar',
      initialValue: _group.name,
    );
    if (name == null || name == _group.name) return;
    try {
      final updated = await widget.groups.renameGroup(_group.id, name);
      if (mounted) setState(() => _group = updated);
    } on AppException catch (e) {
      _show(e.message);
    } catch (_) {
      _show('No se pudo conectar. Revisá tu conexión a internet.');
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openAccount() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AccountScreen(auth: widget.auth, profile: widget.profile),
    ),
  );

  void _openPerson(LoanPerson person) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PersonLoansScreen(session: _session, personId: person.id),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LoansData?>(
      valueListenable: _data,
      builder: (context, data, _) => Scaffold(
        appBar: AppBar(
          title: Text(_group.name),
          actions: [
            PopupMenuButton<VoidCallback>(
              tooltip: 'Más opciones',
              icon: const Icon(Icons.more_horiz),
              position: PopupMenuPosition.under,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _rename,
                  child: const ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Renombrar'),
                  ),
                ),
                PopupMenuItem(
                  value: _openAccount,
                  child: const ListTile(
                    leading: Icon(Icons.person_outline),
                    title: Text('Mi cuenta'),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
          ],
        ),
        floatingActionButton: data == null
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _session.openForm(context),
                icon: const Icon(Icons.add),
                label: const Text('Préstamo'),
              ),
        body: data != null
            ? _body(context, data)
            : Center(
                child: _failed
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('No se pudieron cargar los préstamos.'),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            onPressed: _retry,
                            child: const Text('Reintentar'),
                          ),
                        ],
                      )
                    : const CircularProgressIndicator(),
              ),
      ),
    );
  }

  Widget _body(BuildContext context, LoansData data) {
    final pending = <LoanPerson>[];
    final settled = <LoanPerson>[];
    for (final p in data.people) {
      final hasPending = data.loansOf(p.id).any((l) => !l.isSettled);
      (hasPending ? pending : settled).add(p);
    }
    Widget tile(LoanPerson p) => ListTile(
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: memberColor(isMe: false),
        foregroundColor: AppColors.ink,
        child: Text(
          p.name.characters.first.toUpperCase(),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      title: Text(p.name),
      trailing: PendingLabel(loans: data.loansOf(p.id)),
      onTap: () => _openPerson(p),
    );

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          HighlightCard(
            child: Row(
              children: [
                _Total(
                  label: 'Te deben',
                  cents: pendingTotal(data.loans, lent: true),
                ),
                const SizedBox(width: 16),
                _Total(
                  label: 'Debés',
                  cents: pendingTotal(data.loans, lent: false),
                ),
              ],
            ),
          ),
          if (data.people.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'Todavía no anotaste préstamos.\n'
                'Tocá "Préstamo" para cargar el primero.',
                textAlign: TextAlign.center,
              ),
            ),
          if (pending.isNotEmpty)
            LoanSection(
              title: 'Pendientes',
              children: [for (final p in pending) tile(p)],
            ),
          if (settled.isNotEmpty)
            LoanSection(
              title: 'Al día',
              children: [for (final p in settled) tile(p)],
            ),
        ],
      ),
    );
  }
}

/// "Te deben" o "Debés" con su monto, en la tarjeta de arriba.
class _Total extends StatelessWidget {
  const _Total({required this.label, required this.cents});

  final String label;
  final int cents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.onInk.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          // Achica los montos largos en vez de cortarlos.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatCents(cents),
              style: theme.textTheme.headlineSmall?.copyWith(
                color: AppColors.onInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
