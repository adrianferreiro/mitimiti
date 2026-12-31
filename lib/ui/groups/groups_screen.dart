import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_exception.dart';
import '../../data/auth_repository.dart';
import '../../data/group_data_repository.dart';
import '../../data/groups_repository.dart';
import '../../data/loans_repository.dart';
import '../../data/profile_repository.dart';
import '../../data/push_notifications.dart';
import '../../domain/models/group.dart';
import '../account/account_screen.dart';
import '../dialogs.dart';
import '../expenses/expense_form_screen.dart';
import '../loans/loan_form_screen.dart';
import '../loans/loans_screen.dart';
import 'group_card.dart';
import 'group_screen.dart';

/// Lista de grupos del usuario, con opciones para crear uno o unirse con un
/// código de invitación.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({
    super.key,
    required this.auth,
    required this.groups,
    required this.groupData,
    required this.loans,
    required this.profile,
    required this.push,
  });

  final AuthRepository auth;
  final GroupsRepository groups;
  final GroupDataRepository groupData;
  final LoansRepository loans;
  final ProfileRepository profile;
  final PushNotifications push;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  late Future<List<Group>> _myGroups;
  late final StreamSubscription<String> _pushTaps;
  late final AppLifecycleListener _lifecycle;

  /// La última lista que cargó bien, para no vaciar la pantalla al recargar.
  List<Group>? _lastGroups;

  /// Los datos de cada grupo por id, para el resumen de su tarjeta. Llegan
  /// después de la lista. Si una recarga falla, quedan los anteriores.
  final _groupData = <String, GroupData>{};
  final _loansData = <String, LoansData>{};

  /// Grupos cuya última carga falló.
  final _failed = <String>{};

  /// Número de la última recarga: lo que llegue de las anteriores se ignora.
  int _lastLoad = 0;

  @override
  void initState() {
    super.initState();
    _reload();
    _openInitialGroup();
    _pushTaps = widget.push.openedGroupIds.listen(_openFromPush);
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _pushTaps.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Si la app se abrió tocando una notificación, abre ese grupo. Si no, y
  /// hay un solo grupo (caso típico: la pareja), lo abre directo; volviendo
  /// atrás queda la lista para crear o unirse a otro.
  Future<void> _openInitialGroup() async {
    final pushGroupId = await widget.push.takeInitialGroupId();
    try {
      final groups = await _myGroups;
      if (!mounted) return;
      final fromPush = groups.where((g) => g.id == pushGroupId);
      if (fromPush.isNotEmpty) {
        _open(fromPush.first);
      } else if (groups.length == 1) {
        _open(groups.single);
      }
    } catch (_) {}
  }

  /// Notificación tocada con la app en segundo plano: vuelve a la lista y
  /// abre ese grupo (si ya estaba abierto, se reabre con los datos al día).
  Future<void> _openFromPush(String groupId) async {
    _reload();
    try {
      final groups = await _myGroups;
      final matches = groups.where((g) => g.id == groupId);
      if (!mounted || matches.isEmpty) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _open(matches.first);
    } catch (_) {}
  }

  /// Con otra pantalla encima no hace falta: al volver de ella se recarga.
  void _onResume() {
    if (ModalRoute.of(context)?.isCurrent ?? false) _reload();
  }

  /// Recarga la lista y después los datos de cada grupo. No lanza errores.
  Future<void> _reload() async {
    final load = ++_lastLoad;
    final future = widget.groups.myGroups();
    // Bloque con llaves: setState no acepta un callback que devuelva Future.
    setState(() {
      _myGroups = future;
    });
    try {
      final groups = await future;
      if (!mounted || load != _lastLoad) return;
      setState(() => _lastGroups = groups);
      await Future.wait([for (final g in groups) _loadData(g, load)]);
    } catch (_) {
      if (load == _lastLoad && _lastGroups != null) {
        _showMessage('No se pudo actualizar. Mostrando lo último cargado.');
      }
    }
  }

  /// Si falla, solo esa tarjeta queda sin resumen.
  Future<void> _loadData(Group group, int load) async {
    try {
      if (group.kind == GroupKind.loans) {
        final data = await widget.loans.load(group.id);
        if (!mounted || load != _lastLoad) return;
        setState(() => _loansData[group.id] = data);
      } else {
        final data = await widget.groupData.load(group.id);
        if (!mounted || load != _lastLoad) return;
        setState(() => _groupData[group.id] = data);
      }
      _failed.remove(group.id);
    } catch (_) {
      if (!mounted || load != _lastLoad) return;
      setState(() => _failed.add(group.id));
    }
  }

  /// Abre el gasto o préstamo nuevo de [group] sin entrar.
  Future<void> _add(Group group) async {
    final userId = widget.auth.currentUserId;
    if (userId == null) return;
    final loans = _loansData[group.id];
    final data = _groupData[group.id];
    final Widget form;
    if (loans != null) {
      form = LoanFormScreen(
        groupId: group.id,
        repository: widget.loans,
        people: loans.people,
      );
    } else if (data != null) {
      form = ExpenseFormScreen(
        repository: widget.groupData,
        groupId: group.id,
        data: data,
        personal: group.isPersonal,
        currentUserId: userId,
      );
    } else {
      return;
    }
    final added = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => form));
    if (added != true || !mounted) return;
    // El dato de la tarjeta puede no cambiar (p. ej. un gasto de otro mes).
    _showMessage(
      loans != null
          ? 'Préstamo agregado en ${group.name}.'
          : 'Gasto agregado en ${group.name}.',
    );
    await _reload();
  }

  Future<void> _createGroup() async {
    final group = await showDialog<_NewGroup>(
      context: context,
      builder: (_) => const _NewGroupDialog(),
    );
    if (group == null) return;
    await _runAndOpen(() => widget.groups.createGroup(group.name, group.kind));
  }

  Future<void> _joinGroup() async {
    final code = await showTextPrompt(
      context,
      title: 'Unirme a un grupo',
      label: 'Código de invitación',
      hint: 'Ej: A1B2C3',
      action: 'Unirme',
      uppercase: true,
    );
    if (code == null) return;
    await _runAndOpen(() => widget.groups.joinGroup(code));
  }

  Future<void> _runAndOpen(Future<Group> Function() action) async {
    try {
      final group = await action();
      _reload();
      if (mounted) _open(group);
    } on AppException catch (e) {
      _showMessage(e.message);
    } catch (_) {
      _showMessage('No se pudo conectar. Revisá tu conexión a internet.');
    }
  }

  Future<void> _open(Group group) async {
    final userId = widget.auth.currentUserId;
    if (userId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => group.kind == GroupKind.loans
            ? LoansScreen(
                group: group,
                repository: widget.loans,
                groups: widget.groups,
                auth: widget.auth,
                profile: widget.profile,
              )
            : GroupScreen(
                group: group,
                repository: widget.groupData,
                groups: widget.groups,
                auth: widget.auth,
                profile: widget.profile,
                currentUserId: userId,
              ),
      ),
    );
    // Al volver: el grupo pudo cambiar de nombre o el usuario pudo salir.
    if (mounted) _reload();
  }

  void _openAccount() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AccountScreen(auth: widget.auth, profile: widget.profile),
    ),
  );

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mitimiti'),
        actions: [
          IconButton(
            tooltip: 'Mi cuenta',
            icon: const Icon(Icons.person_outline),
            onPressed: _openAccount,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: FutureBuilder<List<Group>>(
        future: _myGroups,
        builder: (context, snapshot) {
          final groups = _lastGroups;
          if (groups == null) {
            // Al reintentar, el error anterior sigue ahí hasta que termine.
            if (!snapshot.hasError ||
                snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            return _Message(
              text: 'No se pudieron cargar tus datos.',
              actionLabel: 'Reintentar',
              onAction: _reload,
            );
          }
          if (groups.isEmpty) {
            return const _Message(
              text:
                  'Todavía no tenés nada.\n'
                  'Creá algo para anotar tus gastos, repartirlos con otros o '
                  'llevar tus préstamos, o unite con un código.',
            );
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final group in groups)
                  GroupCard(
                    group: group,
                    data: _groupData[group.id],
                    loans: _loansData[group.id],
                    failed: _failed.contains(group.id),
                    currentUserId: widget.auth.currentUserId,
                    onTap: () => _open(group),
                    onAdd: () => _add(group),
                  ),
              ],
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _joinGroup,
                  icon: const Icon(Icons.login),
                  label: const Text('Unirme'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _createGroup,
                  icon: const Icon(Icons.add),
                  label: const Text('Crear'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo que se puede crear, en el orden en que se ofrece.
const _options = [
  (
    kind: GroupKind.shared,
    title: 'En grupo',
    description: 'Repartir gastos con otras personas.',
    hint: 'Ej: Depto',
  ),
  (
    kind: GroupKind.personal,
    title: 'Solo para mí',
    description: 'Anotar tus propios gastos.',
    hint: 'Ej: Mis gastos',
  ),
  (
    kind: GroupKind.loans,
    title: 'Préstamos',
    description: 'Quién te debe y a quién le debés. Solo lo ves vos.',
    hint: 'Ej: Préstamos',
  ),
];

/// Lo que devuelve [_NewGroupDialog].
typedef _NewGroup = ({String name, GroupKind kind});

/// Pide el nombre y el tipo del grupo nuevo.
class _NewGroupDialog extends StatefulWidget {
  const _NewGroupDialog();

  @override
  State<_NewGroupDialog> createState() => _NewGroupDialogState();
}

class _NewGroupDialogState extends State<_NewGroupDialog> {
  final _name = TextEditingController();
  var _kind = GroupKind.shared;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop<_NewGroup>((name: name, kind: _kind));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('¿Para qué es?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final option in _options)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: KindAvatar(kind: option.kind),
                title: Text(option.title),
                subtitle: Text(option.description),
                trailing: Icon(
                  option.kind == _kind
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                selected: option.kind == _kind,
                onTap: () => setState(() => _kind = option.kind),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nombre',
                hintText: _options.firstWhere((o) => o.kind == _kind).hint,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Crear')),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
