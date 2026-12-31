/// Tipo de grupo. Los nombres son los valores de `groups.kind` en la base.
enum GroupKind {
  /// Gastos repartidos entre los miembros, con saldo e invitaciones.
  shared,

  /// Una sola persona que anota sus propios gastos.
  personal,

  /// Plata prestada a otras personas o que le prestaron al usuario.
  loans,
}

class Group {
  const Group({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.kind,
  });

  final String id;
  final String name;

  /// Código de 6 caracteres para que otros se sumen al grupo.
  final String inviteCode;

  final GroupKind kind;

  bool get isPersonal => kind == GroupKind.personal;
}
