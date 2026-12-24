import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import '../app/Auth.dart';

Result result(List<Map<String, Object?>> rows) {
  final names = rows.isEmpty ? <String>[] : rows.first.keys.toList();
  final schema = ResultSchema([for (final name in names)
    ResultSchemaColumn(typeOid: 25, type: Type.text, columnName: name)]);
  return Result(schema: schema, affectedRows: rows.length, rows: [
    for (final row in rows) ResultRow(schema: schema, values: [for (final name in names) row[name]]),
  ]);
}

class MigratedConnection implements Connection {
  final flags = <int, bool>{1: false, 2: false, 3: true};
  int administratorUpdates = 0;
  final queries = <String>[];
  @override
  Future<Result> execute(Object query, {Object? parameters, bool ignoreRows = false,
    QueryMode? queryMode, Duration? timeout}) async {
    final sql = '$query';
    queries.add(sql);
    if (sql.contains('information_schema.columns')) return result([{'ready': true}]);
    if (sql.startsWith('UPDATE m_user SET flg_admin = TRUE WHERE id = 1')) {
      flags[1] = true; administratorUpdates++;
      return result([]);
    }
    final values = parameters as List? ?? [];
    if (sql.contains('FROM t_user_session s')) {
      final id = const {'admin-token':1, 'user-token':2, 'flagged-admin-token':3}[values.first];
      return result([if (id != null) {'id_user':id}]);
    }
    if (sql.contains('SELECT COALESCE(flg_admin')) return result([{'flg_admin':flags[values.first]}]);
    throw StateError('Unexpected authorization query');
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('Unexpected DB operation');
}

void main() {
  test('移行済みスキーマでもID1の管理者設定を復元し、一般ユーザーや期限切れ認証は拒否する', () async {
    final conn = MigratedConnection();
    Request request(String token) => Request('GET', Uri.parse('https://example.test/admin/logs'),
      headers: {'authorization':'Bearer $token'});
    expect(await Auth.adminUserId(conn, request('admin-token')), 1);
    expect(conn.administratorUpdates, 1);
    expect(conn.queries.where((sql) => sql.startsWith('ALTER TABLE')), isEmpty);
    expect(await Auth.adminUserId(conn, request('user-token')), isNull);
    expect(conn.flags[2], false);
    expect(await Auth.adminUserId(conn, request('flagged-admin-token')), 3);
    expect(await Auth.adminUserId(conn, request('expired-token')), isNull);
    final before = conn.queries.length;
    expect(await Auth.adminUserId(conn, Request('GET', Uri.parse('https://example.test/admin/logs'))), isNull);
    expect(conn.queries.length, before);
    expect(conn.administratorUpdates, 1);
  });
}
