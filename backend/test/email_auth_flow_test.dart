import 'dart:convert';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import '../app/Auth.dart';
import '../app/AuthEmailCode.dart';
import '../tools/Postgres.dart';

Result result(List<Map<String, Object?>> rows) {
  final keys = rows.isEmpty ? <String>[] : rows.first.keys.toList();
  final schema = ResultSchema([
    for (final k in keys)
      ResultSchemaColumn(typeOid: 25, type: Type.text, columnName: k)
  ]);
  return Result(schema: schema, affectedRows: rows.length, rows: [
    for (final r in rows)
      ResultRow(schema: schema, values: [for (final k in keys) r[k]])
  ]);
}

class AuthDb implements Connection, TxSession {
  bool open = true;
  final codes = <String, Map<String, Object?>>{};
  final users = <int, Map<String, Object?>>{};
  final sessions = <String, int>{};
  final sql = <String>[];
  @override
  bool get isOpen => open;
  @override
  Future<void> close({bool force = false}) async {
    open = false;
  }

  @override
  Future<T> runTx<T>(Future<T> Function(TxSession) action,
          {TransactionSettings? settings}) async =>
      action(this);
  @override
  Future<Result> execute(Object query,
      {Object? parameters,
      bool ignoreRows = false,
      QueryMode? queryMode,
      Duration? timeout}) async {
    final q = '$query';
    sql.add(q);
    final p = parameters as List? ?? [];
    if (q == 'SELECT 1')
      return result([
        {'one': 1}
      ]);
    if (q.contains('information_schema.columns'))
      return result([
        {'ready': true}
      ]);
    if (q.startsWith('ALTER TABLE') ||
        q.startsWith('UPDATE m_user SET flg_admin') ||
        q.contains('pg_advisory_xact_lock')) return result([]);
    if (q.contains('INSERT INTO t_auth_code')) {
      final key = '${p[0]}|${p[1]}', old = codes['${p[0]}|${p[1]}'];
      if (old != null &&
          DateTime.now().difference(old['sent_at'] as DateTime).inSeconds < 60)
        return result([]);
      codes[key] = {
        'code': p[2],
        'payload': p[3],
        'attempts': 0,
        'expire_at': DateTime.now().toUtc().add(const Duration(minutes: 15)),
        'sent_at': DateTime.now()
      };
      return result([
        {'code': p[2]}
      ]);
    }
    if (q.startsWith('SELECT code,payload'))
      return result(
          [if (codes['${p[0]}|${p[1]}'] != null) codes['${p[0]}|${p[1]}']!]);
    if (q.startsWith('UPDATE t_auth_code')) {
      final r = codes['${p[0]}|${p[1]}']!;
      r['attempts'] = (r['attempts'] as int) + 1;
      return result([]);
    }
    if (q.startsWith('DELETE FROM t_auth_code')) {
      final k = '${p[0]}|${p[1]}';
      if (p.length == 2 || codes[k]?['code'] == p[2]) codes.remove(k);
      return result([]);
    }
    if (q.contains('FROM t_user_session s'))
      return result([
        if (sessions[p.first] != null) {'id_user': sessions[p.first]}
      ]);
    if (q.startsWith('SELECT password')) {
      final u = users[p[0]];
      return result([
        if (u != null)
          {
            'password': u['password'],
            if (q.contains('mailaddress')) 'mailaddress': u['mailaddress']
          }
      ]);
    }
    if (q.contains('SELECT id FROM m_user')) {
      return result([
        for (final u in users.values)
          if (q.contains('name_handle') && p.length == 1
              ? u['name_handle'] == p[0]
              : u['mailaddress'] == p[0] ||
                  p.length > 1 && u['name_handle'] == p[1])
            {'id': u['id']}
      ]);
    }
    if (q.contains('INSERT INTO m_user')) {
      final id = users.length + 1;
      users[id] = {
        'id': id,
        'name_last': p[0],
        'name_handle': p[1],
        'mailaddress': p[2],
        'password': p[3],
        'code_color': p[4]
      };
      return result([
        {'id': id}
      ]);
    }
    if (q.startsWith('UPDATE m_user SET password')) {
      users[p[1]]!['password'] = p[0];
      return result([]);
    }
    if (q.startsWith('DELETE FROM t_user_session')) {
      sessions.removeWhere((k, v) => v == p[0] && k != p[1]);
      return result([]);
    }
    if (q.contains('FROM m_user u') && q.contains('WHERE u.id'))
      return result([if (users[p[0]] != null) users[p[0]]!]);
    if (q.contains('INSERT INTO t_user_session')) {
      sessions[p[0]] = p[1];
      return result([]);
    }
    throw StateError('Unexpected test SQL');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected test DB operation');
}

void main() {
  late AuthDb db;
  late List<String> deliveries;
  late String code;
  final sender = AuthEmailCode.sender;
  final originalLogger = AuthEmailCode.logger;
  final deliveryLogs=<String>[];
  setUp(() async {
    deliveryLogs.clear();
    AuthEmailCode.logger=deliveryLogs.add;
    db = AuthDb();
    deliveries = [];
    code = '';
    await Postgres.resetPoolForTest(open: () async => db);
    AuthEmailCode.sender =
        ({required to, required subject, required text}) async {
      deliveries.add(to);
      code = RegExp(r'認証コード: (\d{6})').firstMatch(text)![1]!;
    };
  });
  tearDown(() async {
    await Postgres.resetPoolForTest();
    AuthEmailCode.sender = sender;
    AuthEmailCode.logger=originalLogger;
  });
  Request register([String otp = '']) =>
      Request('POST', Uri.parse('http://example.test/auth/register'),
          body: jsonEncode({
            'mailaddress': 'new@example.test',
            'name_handle': 'newuser',
            'password': 'newpassword',
            'code': otp
          }));
  Request password(
          [String otp = '',
          String next = 'nextpassword',
          String token = 'valid-token']) =>
      Request('POST', Uri.parse('http://example.test/auth/change-password'),
          headers: {'authorization': 'Bearer $token'},
          body: jsonEncode({
            'current_password': 'oldpassword',
            'new_password': next,
            'code': otp
          }));
  void existingUser() {
    db.users[1] = {
      'id': 1,
      'mailaddress': 'owner@example.test',
      'password': 'sha256:salt:${Auth.hashPassword('oldpassword', 'salt')}'
    };
    db.sessions.addAll({'valid-token': 1, 'another-token': 1});
  }

  test('registration creates no account until the emailed code is confirmed',
      () async {
    final response = await Auth.register(register());
    expect(response.statusCode, 200);
    expect(jsonDecode(await response.readAsString())['need_code'], true);
    expect(db.users, isEmpty);
    expect(deliveries, ['new@example.test']);
    expect('${db.codes.values.single['code']}', isNot(code));
    expect((await Auth.register(register(code))).statusCode, 200);
    expect(db.users, hasLength(1));
    expect(db.codes, isEmpty);
    expect((await Auth.register(register(code))).statusCode, 409);
  });
  test('wrong, expired and replayed codes never complete registration',
      () async {
    await Auth.register(register());
    final wrong = code == '000000' ? '111111' : '000000';
    for (var i = 0; i < 5; i++) {
      expect((await Auth.register(register(wrong))).statusCode, 400);
    }
    expect((await Auth.register(register(code))).statusCode, 400);
    expect(db.users, isEmpty);
    db.codes.values.single['attempts'] = 0;
    db.codes.values.single['expire_at'] = DateTime.utc(2000);
    expect((await Auth.register(register(code))).statusCode, 400);
    expect(db.users, isEmpty);
  });
  test('failed mail delivery cannot register an account', () async {
    AuthEmailCode.sender = (
            {required to, required subject, required text}) async =>
        throw StateError('test SMTP failure');
    expect((await Auth.register(register())).statusCode, 503);
    expect(deliveryLogs.single,contains('認証メール送信失敗 purpose=register'));
    expect(deliveryLogs.single,isNot(contains('test SMTP failure')));
    expect(db.codes, isEmpty);
    expect(db.users, isEmpty);
  });
  test('resending is rate limited and invalidates the previous challenge',
      () async {
    await Auth.register(register());
    final old = code;
    expect((await Auth.register(register())).statusCode, 429);
    expect(deliveries, hasLength(1));
    db.codes.values.single['sent_at'] = DateTime.utc(2000);
    await Auth.register(register());
    expect(deliveries, hasLength(2));
    if (old != code)
      expect((await Auth.register(register(old))).statusCode, 400);
    expect((await Auth.register(register(code))).statusCode, 200);
  });
  test(
      'password stays unchanged until code confirmation, then other sessions expire',
      () async {
    existingUser();
    final old = db.users[1]!['password'];
    expect((await Auth.changePassword(password())).statusCode, 200);
    expect(deliveries, ['owner@example.test']);
    expect(deliveryLogs.single, contains('SMTP受付成功 purpose=password'));
    expect(deliveryLogs.single, isNot(contains(code)));
    expect(deliveryLogs.single, isNot(contains('owner@example.test')));
    expect(db.users[1]!['password'], old);
    expect((await Auth.changePassword(password(code))).statusCode, 200);
    expect(db.users[1]!['password'], isNot(old));
    expect(db.sessions.keys, ['valid-token']);
    expect((await Auth.changePassword(password(code))).statusCode, 400);
  });
  test('code cannot confirm a different password or a different session',
      () async {
    existingUser();
    final old = db.users[1]!['password'];
    await Auth.changePassword(password());
    expect(
        (await Auth.changePassword(password(code, 'differentpassword')))
            .statusCode,
        400);
    expect(
        (await Auth.changePassword(
                password(code, 'nextpassword', 'another-token')))
            .statusCode,
        400);
    expect(db.users[1]!['password'], old);
  });
  test('password mail failure cannot change credentials', () async {
    existingUser();
    final old = db.users[1]!['password'];
    AuthEmailCode.sender = (
            {required to, required subject, required text}) async =>
        throw StateError('test SMTP failure');
    expect((await Auth.changePassword(password())).statusCode, 503);
    expect(db.users[1]!['password'], old);
    expect(db.codes, isEmpty);
  });
  test('wrong current password cannot request an email code', () async {
    existingUser();
    final request = Request(
        'POST', Uri.parse('http://example.test/auth/change-password'),
        headers: {'authorization': 'Bearer valid-token'},
        body: jsonEncode(
            {'current_password': 'wrong', 'new_password': 'nextpassword'}));
    expect((await Auth.changePassword(request)).statusCode, 401);
    expect(deliveries, isEmpty);
    expect(db.codes, isEmpty);
  });
  test('registration code is bound to the original password', () async {
    await Auth.register(register());
    final changed =
        Request('POST', Uri.parse('http://example.test/auth/register'),
            body: jsonEncode({
              'mailaddress': 'new@example.test',
              'name_handle': 'newuser',
              'password': 'different',
              'code': code
            }));
    expect((await Auth.register(changed)).statusCode, 400);
    expect(db.users, isEmpty);
  });
}
