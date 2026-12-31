import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models/bill.dart';

/// Guarda en el teléfono la cuenta que se está dividiendo, una por usuario.
/// No pasa por Supabase.
class BillDraftStore {
  final _prefs = SharedPreferencesAsync();

  /// El último guardado o borrado: se hacen de a uno, para que uno viejo no
  /// pise a uno nuevo.
  Future<void> _last = Future.value();

  static String _key(String userId) => 'bill_draft_v1_$userId';

  /// La cuenta guardada, o una vacía si no hay o no se puede leer.
  Future<Bill> load(String userId) async {
    try {
      final text = await _prefs.getString(_key(userId));
      if (text == null) return const Bill();
      return _fromJson(jsonDecode(text) as Map<String, dynamic>);
    } catch (_) {
      return const Bill();
    }
  }

  Future<void> save(String userId, Bill bill) =>
      _enqueue(() => _prefs.setString(_key(userId), jsonEncode(_toJson(bill))));

  Future<void> clear(String userId) =>
      _enqueue(() => _prefs.remove(_key(userId)));

  Future<void> _enqueue(Future<void> Function() action) {
    final result = _last.then((_) => action());
    // Si uno falla, los siguientes se hacen igual.
    _last = result.catchError((_) {});
    return result;
  }

  static Map<String, dynamic> _toJson(Bill bill) => {
    'people': [
      for (final p in bill.people) {'id': p.id, 'name': p.name},
    ],
    'items': [
      for (final i in bill.items)
        {
          'id': i.id,
          'name': i.name,
          'quantity': i.quantity,
          'unit_cents': i.unitCents,
          // JSON solo admite textos como clave.
          'shares': {for (final s in i.shares.entries) '${s.key}': s.value},
        },
    ],
    'cover_cents': bill.coverCents,
    'discount': _adjustmentToJson(bill.discount),
    'tip': _adjustmentToJson(bill.tip),
    'ticket_total_cents': bill.ticketTotalCents,
  };

  static Bill _fromJson(Map<String, dynamic> json) => Bill(
    people: [
      for (final p in json['people'] as List)
        BillPerson(id: p['id'] as int, name: p['name'] as String),
    ],
    items: [
      for (final i in json['items'] as List)
        BillItem(
          id: i['id'] as int,
          name: i['name'] as String,
          quantity: i['quantity'] as int,
          unitCents: i['unit_cents'] as int,
          shares: {
            for (final s in (i['shares'] as Map<String, dynamic>).entries)
              int.parse(s.key): s.value as int,
          },
        ),
    ],
    coverCents: json['cover_cents'] as int,
    discount: _adjustmentFromJson(json['discount']),
    tip: _adjustmentFromJson(json['tip']),
    ticketTotalCents: json['ticket_total_cents'] as int?,
  );

  static Map<String, dynamic>? _adjustmentToJson(BillAdjustment? a) =>
      a == null ? null : {'percent': a.isPercent, 'value': a.value};

  static BillAdjustment? _adjustmentFromJson(dynamic json) {
    if (json == null) return null;
    final value = json['value'] as int;
    return json['percent'] as bool
        ? BillAdjustment.percent(value)
        : BillAdjustment.fixed(value);
  }
}
