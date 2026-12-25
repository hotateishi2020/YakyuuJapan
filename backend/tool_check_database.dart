import 'dart:io';
import 'package:postgres/postgres.dart';
import 'tools/DatabaseConfig.dart';
import 'tools/LocalDbTunnel.dart';

/// Read-only connection check; no application jobs, migrations, or mail.
Future<void> main() async {
  Connection? connection;
  try {
    final config = DatabaseConfig.load();
    await LocalDbTunnel.ensure(config);
    connection = await Connection.open(config.endpoint, settings: config.settings);
    final result = await connection.execute('SELECT 1');
    if (result.single[0] != 1) throw StateError('Unexpected DB response');
    print('DB接続確認: 成功');
  } catch (error) {
    stderr.writeln('DB接続確認: 失敗。ローカルDB設定とSSH転送を確認してください。認証情報は表示しません。');
    if (error is StateError) stderr.writeln(error.message);
    exitCode = 1;
  } finally {
    await connection?.close();
  }
}
