import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models/group.dart';
import 'app_exception.dart';

class GroupsRepository {
  GroupsRepository(this._db);

  final SupabaseClient _db;

  static const _columns = 'id, name, invite_code, kind';

  /// Grupos del usuario actual (RLS filtra los ajenos). Los de un tipo que
  /// esta versión no conoce se omiten, para que la lista cargue igual.
  Future<List<Group>> myGroups() => _guard(() async {
    final rows = await _db.from('groups').select(_columns).order('created_at');
    final known = GroupKind.values.asNameMap();
    return rows
        .where((row) => known.containsKey(row['kind']))
        .map(_fromRow)
        .toList();
  });

  Future<Group> createGroup(String name, GroupKind kind) => _guard(() async {
    final row = await _db.rpc<Map<String, dynamic>>(
      'create_group',
      params: {'group_name': name, 'group_kind': kind.name},
    );
    return _fromRow(row);
  });

  Future<Group> joinGroup(String code) => _guard(() async {
    final row = await _db.rpc<Map<String, dynamic>>(
      'join_group',
      params: {'code': code},
    );
    return _fromRow(row);
  });

  Future<Group> renameGroup(String groupId, String name) =>
      _update(groupId, {'name': name});

  /// Pasa el grupo a personal. La base solo lo permite si tiene un único
  /// miembro, y después no deja volver a compartirlo.
  Future<Group> makePersonal(String groupId) =>
      _update(groupId, {'kind': GroupKind.personal.name});

  Future<Group> _update(String groupId, Map<String, dynamic> values) =>
      _guard(() async {
        final row = await _db
            .from('groups')
            .update(values)
            .eq('id', groupId)
            .select(_columns)
            .single();
        return _fromRow(row);
      });

  /// Saca al usuario actual del grupo. La base lo impide si tiene gastos o
  /// pagos registrados en el grupo (las FKs apuntan a su membresía): salir
  /// dejaría mal el saldo de los demás.
  Future<void> leaveGroup(String groupId) => _guard(() async {
    final userId = _db.auth.currentUser?.id;
    if (userId == null) throw const AppException('No hay sesión iniciada.');
    try {
      await _db
          .from('group_members')
          .delete()
          .eq('group_id', groupId)
          .eq('user_id', userId);
    } on PostgrestException catch (e) {
      if (e.code == '23503') {
        throw const AppException(
          'No podés salir: tenés gastos o pagos registrados en este grupo.',
        );
      }
      rethrow;
    }
  });

  static Group _fromRow(Map<String, dynamic> row) => Group(
    id: row['id'] as String,
    name: row['name'] as String,
    inviteCode: row['invite_code'] as String,
    kind: GroupKind.values.byName(row['kind'] as String),
  );

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      // Las RPCs lanzan mensajes ya pensados para el usuario
      // ("Código de invitación inválido").
      throw AppException(e.message);
    }
  }
}
