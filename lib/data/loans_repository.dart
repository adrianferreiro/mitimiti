import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/loans.dart';
import '../domain/models/loan.dart';
import 'app_exception.dart';

/// Personas y préstamos de un grupo de tipo `loans`, cargados de una vez.
class LoansData {
  const LoansData({required this.people, required this.loans});

  /// Por nombre.
  final List<LoanPerson> people;

  /// Más recientes primero.
  final List<Loan> loans;

  LoanPerson? person(String personId) {
    for (final p in people) {
      if (p.id == personId) return p;
    }
    return null;
  }

  Loan? loan(String loanId) {
    for (final l in loans) {
      if (l.id == loanId) return l;
    }
    return null;
  }

  List<Loan> loansOf(String personId) => [
    for (final l in loans)
      if (l.personId == personId) l,
  ];
}

class LoansRepository {
  LoansRepository(this._db);

  final SupabaseClient _db;

  Future<LoansData> load(String groupId) => _guard(() async {
    final results = await Future.wait([
      _db
          .from('loan_people')
          .select('id, name')
          .eq('group_id', groupId)
          .order('name', ascending: true),
      _db
          .from('loans')
          .select(
            'id, person_id, lent, amount_cents, note, loaned_on, '
            'loan_repayments(id, amount_cents, repaid_on)',
          )
          .eq('group_id', groupId)
          .order('loaned_on', ascending: false)
          .order('created_at', ascending: false)
          .order('repaid_on', referencedTable: 'loan_repayments')
          .order('created_at', referencedTable: 'loan_repayments'),
    ]);
    return LoansData(
      people: results[0].map(_personFromRow).toList(),
      loans: results[1].map(_loanFromRow).toList(),
    );
  });

  /// Devuelve el id de la persona con ese nombre; si no existe, la crea.
  Future<String> ensurePerson(String groupId, String name) => _guard(() async {
    final row = await _db
        .from('loan_people')
        .upsert({
          'group_id': groupId,
          'name': name,
        }, onConflict: 'group_id,name')
        .select('id')
        .single();
    return row['id'] as String;
  });

  Future<void> renamePerson(String personId, String name) => _guard(
    () => _db.from('loan_people').update({'name': name}).eq('id', personId),
    onDuplicate: 'Ya hay una persona con ese nombre.',
  );

  /// La base no deja borrar a alguien con préstamos (FK).
  Future<void> deletePerson(String personId) => _guard(
    () => _db.from('loan_people').delete().eq('id', personId),
    onForeignKey: 'No se puede borrar: tiene préstamos cargados.',
  );

  Future<void> addLoan({
    required String groupId,
    required String personId,
    required bool lent,
    required int amountCents,
    required String note,
    required DateTime date,
  }) => _guard(
    () => _db.from('loans').insert({
      'group_id': groupId,
      'person_id': personId,
      'lent': lent,
      'amount_cents': amountCents,
      'note': note,
      'loaned_on': _date(date),
    }),
  );

  Future<void> updateLoan({
    required String loanId,
    required String personId,
    required bool lent,
    required int amountCents,
    required String note,
    required DateTime date,
  }) => _guard(
    () => _db
        .from('loans')
        .update({
          'person_id': personId,
          'lent': lent,
          'amount_cents': amountCents,
          'note': note,
          'loaned_on': _date(date),
        })
        .eq('id', loanId),
  );

  /// Borra también sus devoluciones.
  Future<void> deleteLoan(String loanId) =>
      _guard(() => _db.from('loans').delete().eq('id', loanId));

  /// Registra una devolución repartida entre uno o más préstamos. Va en un
  /// solo insert: se guardan todas las partes o ninguna.
  Future<void> addRepayments({
    required String groupId,
    required List<LoanAllocation> allocations,
    required DateTime date,
  }) => _guard(
    () => _db.from('loan_repayments').insert([
      for (final a in allocations)
        {
          'group_id': groupId,
          'loan_id': a.loan.id,
          'amount_cents': a.amountCents,
          'repaid_on': _date(date),
        },
    ]),
  );

  Future<void> deleteRepayment(String repaymentId) =>
      _guard(() => _db.from('loan_repayments').delete().eq('id', repaymentId));

  /// `date` de Postgres: "YYYY-MM-DD", sin hora ni zona.
  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static LoanPerson _personFromRow(Map<String, dynamic> row) =>
      LoanPerson(id: row['id'] as String, name: row['name'] as String);

  static Loan _loanFromRow(Map<String, dynamic> row) => Loan(
    id: row['id'] as String,
    personId: row['person_id'] as String,
    lent: row['lent'] as bool,
    amountCents: row['amount_cents'] as int,
    note: row['note'] as String,
    date: DateTime.parse(row['loaned_on'] as String),
    repayments: [
      for (final r
          in (row['loan_repayments'] as List).cast<Map<String, dynamic>>())
        LoanRepayment(
          id: r['id'] as String,
          amountCents: r['amount_cents'] as int,
          date: DateTime.parse(r['repaid_on'] as String),
        ),
    ],
  );

  /// Traduce errores de Postgres. Los `raise exception` de los triggers
  /// (P0001) ya traen un mensaje para el usuario.
  Future<T> _guard<T>(
    Future<T> Function() action, {
    String? onDuplicate,
    String? onForeignKey,
  }) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw AppException(switch (e.code) {
        '23505' when onDuplicate != null => onDuplicate,
        '23503' when onForeignKey != null => onForeignKey,
        'P0001' => e.message,
        _ => 'No se pudo completar la operación: ${e.message}',
      });
    }
  }
}
