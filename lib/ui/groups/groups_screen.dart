import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_exception.dart';
import '../../data/auth_repository.dart';
import '../../data/bill_draft_store.dart';
import '../../data/group_data_repository.dart';
import '../../data/groups_repository.dart';
import '../../data/loans_repository.dart';
import '../../data/profile_repository.dart';
import '../../data/push_notifications.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/group.dart';
import '../account/account_screen.dart';
import '../bill_split/bill_split_screen.dart';
import '../dialogs.dart';
import '../expenses/expense_form_screen.dart';
import '../loans/loan_form_screen.dart';
import '../loans/loans_screen.dart';
import '../theme.dart';
import 'group_card.dart';
import 'group_screen.dart';
import 'home_sections.dart';

/// Pantalla inicial: total de deudas, acciones rápidas, los grupos del usuario
/// y sus últimos movimientos.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({
    super.key,
    required this.auth,
    required this.groups,
    required this.groupData,
    required this.loans,
    required this.profile,
    required this.push,
    required this.billDrafts,
  });

  final AuthRepository auth;
  final GroupsRepository groups;
  final GroupDataRepository groupData;
  final LoansRepository loans;
  final ProfileRepository profile;
  final PushNotifications push;
  final BillDraftStore billDrafts;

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

  String _firstName = '';

  /// Grupos cuya última carga falló.
  final _failed = <String>{};

  /// Número de la última recarga: lo que llegue de las anteriores se ignora.
  int _lastLoad = 0;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadName();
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
      _showMessage(
        _failed.contains(group.id)
            ? 'No se pudo cargar ${group.name}. Deslizá hacia abajo para '
                  'reintentar.'
            : 'Todavía está cargando. Probá de nuevo en unos segundos.',
      );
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

  /// Elige qué crear, o unirse a un grupo con un código.
  Future<void> _new() async {
    final choice = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _Sheet(
        title: '¿Qué querés agregar?',
        children: [
          for (final option in _options)
            ListTile(
              leading: KindAvatar(kind: option.kind),
              title: Text(option.title),
              subtitle: Text(option.description),
              onTap: () =>
                  Navigator.of(context).pop(() => _createGroup(option)),
            ),
          ListTile(
            leading: const CircleAvatar(
              radius: 22,
              backgroundColor: AppColors.accentTint,
              foregroundColor: AppColors.ink,
              child: Icon(Icons.login),
            ),
            title: const Text('Unirme con un código'),
            subtitle: const Text('Sumarte al grupo de otra persona.'),
            onTap: () => Navigator.of(context).pop(_joinGroup),
          ),
        ],
      ),
    );
    if (mounted) choice?.call();
  }

  Future<void> _createGroup(_Option option) async {
    final name = await showTextPrompt(
      context,
      title: option.title,
      label: 'Nombre',
      hint: option.hint,
      action: 'Crear',
    );
    if (name == null) return;
    await _runAndOpen(() => widget.groups.createGroup(name, option.kind));
  }

  /// Acción rápida: carga un gasto o un préstamo. Si hay más de un lugar
  /// posible pregunta en cuál; si no hay ninguno, ofrece crearlo.
  Future<void> _quickAdd({required bool loan}) async {
    final targets = [
      for (final g in _lastGroups ?? const <Group>[])
        if ((g.kind == GroupKind.loans) == loan) g,
    ];
    if (targets.isEmpty) return _new();
    var target = targets.first;
    if (targets.length > 1) {
      final chosen = await showModalBottomSheet<Group>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => _Sheet(
          title: loan ? '¿Dónde va el préstamo?' : '¿Dónde va el gasto?',
          children: [
            for (final g in targets)
              ListTile(
                leading: KindAvatar(kind: g.kind),
                title: Text(g.name),
                onTap: () => Navigator.of(context).pop(g),
              ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      target = chosen;
    }
    await _add(target);
  }

  Future<void> _editExpense(HomeGroup item, Expense expense) async {
    final userId = widget.auth.currentUserId;
    if (userId == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen(
          repository: widget.groupData,
          groupId: item.group.id,
          data: item.data!,
          personal: item.group.isPersonal,
          currentUserId: userId,
          expense: expense,
        ),
      ),
    );
    if (changed == true && mounted) await _reload();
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

  /// No depende de los grupos: no hace falta recargar al volver.
  void _openBillSplit() {
    final userId = widget.auth.currentUserId;
    if (userId == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            BillSplitScreen(store: widget.billDrafts, userId: userId),
      ),
    );
  }

  Future<void> _openAccount() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AccountScreen(auth: widget.auth, profile: widget.profile),
      ),
    );
    if (mounted) _loadName();
  }

  /// El nombre para el saludo. Si falla, queda el título de siempre.
  Future<void> _loadName() async {
    try {
      final name = (await widget.profile.myDisplayName()).trim();
      if (mounted) setState(() => _firstName = name.split(' ').first);
    } catch (_) {}
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(_firstName.isEmpty ? 'Mitimiti' : 'Hola, $_firstName'),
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
              onSplitBill: _openBillSplit,
            );
          }
          final items = [
            for (final g in groups)
              HomeGroup(
                group: g,
                currentUserId: widget.auth.currentUserId,
                data: _groupData[g.id],
                loans: _loansData[g.id],
                failed: _failed.contains(g.id),
              ),
          ];
          if (items.isEmpty) {
            return _Message(
              text:
                  'Todavía no tenés nada.\n'
                  'Anotá tus gastos, repartilos con otros o llevá la cuenta '
                  'de tus préstamos.',
              actionLabel: 'Empezar',
              onAction: _new,
              onSplitBill: _openBillSplit,
            );
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                HomeTotalCard(items: items),
                const SizedBox(height: 16),
                QuickActions(
                  actions: [
                    QuickAction(
                      icon: Icons.add,
                      label: 'Gasto',
                      onTap: () => _quickAdd(loan: false),
                    ),
                    QuickAction(
                      icon: Icons.handshake_outlined,
                      label: 'Préstamo',
                      onTap: () => _quickAdd(loan: true),
                    ),
                    QuickAction(
                      icon: Icons.receipt_long_outlined,
                      label: 'Dividir cuenta',
                      onTap: _openBillSplit,
                    ),
                    QuickAction(
                      icon: Icons.dashboard_customize_outlined,
                      label: 'Nuevo',
                      onTap: _new,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    'Tus espacios',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                GroupGrid(items: items, onTap: _open),
                RecentMovements(
                  items: items,
                  onTapExpense: _editExpense,
                  onTapGroup: _open,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

typedef _Option = ({
  GroupKind kind,
  String title,
  String description,
  String hint,
});

/// Lo que se puede crear, en el orden en que se ofrece.
const List<_Option> _options = [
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

/// Hoja de opciones que sube desde abajo.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          ...children,
        ],
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    required this.actionLabel,
    required this.onAction,
    required this.onSplitBill,
  });

  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  /// Dividir una cuenta funciona sin grupos y sin conexión.
  final VoidCallback onSplitBill;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onSplitBill,
              child: const Text('Dividir una cuenta'),
            ),
          ],
        ),
      ),
    );
  }
}
