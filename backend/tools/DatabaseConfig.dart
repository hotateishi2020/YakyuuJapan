import 'dart:io';
import 'package:postgres/postgres.dart';

/// Deployment settings are external; never fall back to retired cloud credentials.
class DatabaseConfig {
  DatabaseConfig(this.endpoint, this.settings, {this.tunnel});
  final DatabaseTunnel? tunnel;
  final Endpoint endpoint;
  final ConnectionSettings settings;

  static DatabaseConfig load({Map<String,String>? environment, Map<String,String> defaults = const {}, String? directory}) {
    final env = environment ?? Platform.environment;
    final root = directory ?? Directory.current.path;
    final explicit = env['DB_CONFIG_FILE'];
    final candidates = explicit != null
        ? [File(explicit.startsWith('/') ? explicit : '$root/$explicit')]
        : [File('$root/.env.local'), File('$root/backend/.env.local')];
    final values = <String,String>{...defaults};
    for (final file in candidates) {
      if (!file.existsSync()) {
        if (explicit != null) throw StateError('DB_CONFIG_FILEが見つかりません。');
        continue;
      }
      var lineNumber = 0;
      for (var line in file.readAsLinesSync()) {
        lineNumber++;
        line = line.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        if (line.startsWith('export ')) line = line.substring(7).trimLeft();
        final separator = line.indexOf('=');
        if (separator <= 0) throw FormatException('DB設定ファイルの${lineNumber}行目を確認してください。');
        final key = line.substring(0,separator).trim();
        var value = line.substring(separator+1).trim();
        if (!RegExp(r'^[A-Z][A-Z0-9_]*$').hasMatch(key)) throw FormatException('DB設定ファイルの${lineNumber}行目のキーが不正です。');
        if (value.length >= 2 && ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) value = value.substring(1,value.length-1);
        values[key] = value;
      }
      break;
    }
    values.addAll(env);
    Uri? url;
    if ((values['DATABASE_URL'] ?? '').isNotEmpty) {
      try { url = Uri.parse(values['DATABASE_URL']!); }
      catch (_) { throw const FormatException('DATABASE_URLの形式が不正です。'); }
      if (!['postgres','postgresql'].contains(url.scheme) || url.host.isEmpty ||
          url.pathSegments.length != 1 || url.pathSegments.single.isEmpty || url.fragment.isNotEmpty) {
        throw const FormatException('DATABASE_URLにはPostgreSQLの接続URLを指定してください。');
      }
    }
    String? configured(String pg, String db) => values[pg] ?? values[db];
    final host = url?.host ?? configured('PGHOST','DB_HOST');
    final database = url?.pathSegments.single ?? configured('PGDATABASE','DB_NAME');
    final userInfo = url?.userInfo ?? '';
    final colon = userInfo.indexOf(':');
    String? username = url == null ? configured('PGUSER','DB_USER') :
        Uri.decodeComponent(colon < 0 ? userInfo : userInfo.substring(0,colon));
    String? password = url == null ? configured('PGPASSWORD','DB_PASSWORD') :
        colon < 0 ? null : Uri.decodeComponent(userInfo.substring(colon+1));
    final passwordFile = configured('PGPASSWORD_FILE','DB_PASSWORD_FILE');
    if (passwordFile != null && url == null &&
        !env.containsKey('PGPASSWORD') && !env.containsKey('DB_PASSWORD')) {
      final file = File(passwordFile.startsWith('/') ? passwordFile : '$root/$passwordFile');
      if (!file.existsSync()) throw StateError('DBパスワードファイルが見つかりません。');
      password = file.readAsStringSync().replaceFirst(RegExp(r'[\r\n]+$'), '');
    }
    if (host == null || host.isEmpty || database == null || database.isEmpty || username == null || username.isEmpty) {
      throw StateError('DB接続先が未設定です。backend/.env.local または環境変数にPGHOST・PGDATABASE・PGUSER・PGPASSWORD_FILE（またはDATABASE_URL）を設定してください。');
    }
    if (host.toLowerCase().endsWith('.neon.tech')) {
      throw StateError('旧NeonのDB接続設定が残っています。UbuntuのPostgreSQL接続設定へ変更してください。');
    }
    final rawPort = url?.hasPort == true ? '${url!.port}' : configured('PGPORT','DB_PORT') ?? '5432';
    final port = int.tryParse(rawPort);
    if (port == null || port < 1 || port > 65535) throw const FormatException('DBポート番号が不正です。');
    final mode = url?.queryParameters['sslmode'] ?? values['PGSSLMODE'] ?? values['DB_SSLMODE'] ?? 'require';
    final ssl = switch (mode) {
      'disable' => SslMode.disable,
      'require' => SslMode.require,
      'verify-full' => SslMode.verifyFull,
      _ => throw const FormatException('PGSSLMODEはdisable・require・verify-fullのいずれかを指定してください。'),
    };
    DatabaseTunnel? tunnel;
    final target = values['DB_SSH_TARGET'];
    if (target != null && target.isNotEmpty) {
      final remoteHost = values['DB_SSH_REMOTE_HOST'];
      final remotePort = int.tryParse(values['DB_SSH_REMOTE_PORT'] ?? '5432');
      if (!['127.0.0.1', 'localhost'].contains(host) ||
          !RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*@[a-zA-Z0-9][a-zA-Z0-9.-]*$').hasMatch(target) ||
          remoteHost == null || !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.-]*$').hasMatch(remoteHost) ||
          remotePort == null || remotePort < 1 || remotePort > 65535) {
        throw const FormatException('DB用SSH転送はローカル接続先と有効なDB_SSH_TARGET・DB_SSH_REMOTE_HOST・DB_SSH_REMOTE_PORTを指定してください。');
      }
      tunnel = DatabaseTunnel(target, remoteHost, remotePort);
    }
    final connectSeconds = int.tryParse(url?.queryParameters['connect_timeout'] ??
      values['PGCONNECT_TIMEOUT'] ?? values['DB_CONNECT_TIMEOUT_SECONDS'] ??
      (tunnel == null ? '8' : '30'));
    if (connectSeconds == null || connectSeconds < 1 || connectSeconds > 120) {
      throw const FormatException('DB接続タイムアウトは1〜120秒で指定してください。');
    }
    return DatabaseConfig(Endpoint(host: host, port: port, database: database,
      username: username, password: password), ConnectionSettings(sslMode: ssl,
      queryMode: QueryMode.extended, connectTimeout: Duration(seconds: connectSeconds)), tunnel: tunnel);
  }
}

class DatabaseTunnel {
  const DatabaseTunnel(this.target, this.remoteHost, this.remotePort);
  final String target;
  final String remoteHost;
  final int remotePort;
}
