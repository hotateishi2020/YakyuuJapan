import 'dart:async';
import 'dart:io';
import 'DatabaseConfig.dart';

/// Opt-in local development only. Detached SSH survives terminal/debug restarts.
class LocalDbTunnel {
  static final _pending = <String, Future<void>>{};

  static Future<void> ensure(DatabaseConfig config, {
    Future<bool> Function()? probe,
    Future<int> Function(List<String>)? start,
    Future<void> Function()? repair,
  }) async {
    final tunnel = config.tunnel;
    if (tunnel == null) return;
    final key = '${config.endpoint.host}:${config.endpoint.port}';
    final existing = _pending[key];
    if (existing != null) return existing;
    final work = probe == null && start == null && repair == null
      ? _withLock(config) : _ensure(config, probe, start, repair);
    _pending[key] = work;
    try { await work; } finally { if (identical(_pending[key],work)) _pending.remove(key); }
  }

  static Future<void> _withLock(DatabaseConfig config) async {
    final directory = Directory('.dart_tool/db-tunnels');
    await directory.create(recursive:true);
    final file = await File('${directory.path}/${config.endpoint.port}.lock').open(mode:FileMode.append);
    try {
      // F5, a terminal run and connection checks may use different Dart processes.
      // A process-local Future alone cannot protect tunnel replacement.
      await file.lock(FileLock.blockingExclusive);
      await _ensure(config,null,null,null);
    } finally { await file.close(); }
  }

  static Future<({int code, String? reason})> _startSsh(List<String> arguments) async {
    final directory = await Directory.systemTemp.createTemp('koko-ssh-start-');
    final errorFile = File('${directory.path}/stderr');
    try {
      final result = await Process.run('/bin/sh', [
        '-c', r'exec ssh "$@" >/dev/null 2>"$KOKO_SSH_ERROR_FILE"',
        'koko-db-ssh', ...arguments,
      ], environment:{'KOKO_SSH_ERROR_FILE':errorFile.path})
          .timeout(const Duration(seconds:25));
      final error = await errorFile.exists() ? await errorFile.readAsString() : '';
      final reason = error.contains('Permission denied') ? 'SSH鍵の認証に失敗しました。ssh-addの登録を確認してください。'
        : error.contains('Host key verification failed') ? 'SSHホスト鍵の確認に失敗しました。通常のssh接続で接続先を確認してください。'
        : error.contains('Address already in use') ? 'DB転送用ポートが別のプロセスに使われています。'
        : error.contains('timed out') || error.contains('No route to host') ? 'UbuntuへのSSH通信がタイムアウトしました。ネットワーク接続を確認してください。'
        : result.exitCode != 0 ? 'SSHが終了コード${result.exitCode}で終了しました。' : null;
      return (code:result.exitCode,reason:reason);
    } finally { await directory.delete(recursive:true); }
  }

  static Future<bool> _listening(String host, int port) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host,port,timeout:const Duration(seconds:1));
      // TCP accept alone can succeed on a stalled SSH forward. PostgreSQL must
      // answer SSLRequest with N (no TLS) or S (TLS supported), without login.
      socket.add(const [0,0,0,8,4,210,22,47]);
      await socket.flush();
      final response = await socket.first.timeout(const Duration(seconds:8));
      return response.isNotEmpty && (response.first == 78 || response.first == 83);
    } on SocketException { return false; }
      on TimeoutException { return false; }
      on StateError { return false; }
      finally { socket?.destroy(); }
  }

  static Future<void> _repairMatchingTunnel(DatabaseConfig config) async {
    final tunnel = config.tunnel!;
    final forward = '127.0.0.1:${config.endpoint.port}:${tunnel.remoteHost}:${tunnel.remotePort}';
    try {
      final found = await Process.run('lsof', ['-t','-n','-P',
        '-iTCP:${config.endpoint.port}','-sTCP:LISTEN']);
      for (final value in '${found.stdout}'.split(RegExp(r'\s+')).toSet()) {
        final pid = int.tryParse(value);
        if (pid == null) continue;
        final command = await Process.run('ps',['-p','$pid','-o','command=']);
        final owner = await Process.run('ps',['-p','$pid','-o','user=']);
        final words = '${command.stdout}'.trim().split(RegExp(r'\s+'));
        // Never stop a database, another user's tunnel, or a different forward.
        if (words.isEmpty || words.first.split('/').last != 'ssh' ||
            !words.contains(forward) || words.last != tunnel.target ||
            words.where((word) => word == '-L').length != 1 ||
            words.any((word) => word == '-R' || word == '-D') ||
            '${owner.stdout}'.trim() != Platform.environment['USER']) continue;
        Process.killPid(pid,ProcessSignal.sigterm);
        for (var i=0;i<10;i++) {
          final alive = await Process.run('ps',['-p','$pid','-o','pid=']);
          if ('${alive.stdout}'.trim().isEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds:100));
        }
      }
    } catch (_) {
      // Unknown listeners are left untouched; the subsequent health check fails.
    }
  }

  static Future<void> _ensure(DatabaseConfig config,
      Future<bool> Function()? probe, Future<int> Function(List<String>)? start,
      Future<void> Function()? repair) async {
    final listening = probe ?? () => _listening(config.endpoint.host,config.endpoint.port);
    if (await listening()) return;
    if (repair != null) {
      await repair();
    } else if (probe == null && start == null) {
      await _repairMatchingTunnel(config);
    }
    final tunnel = config.tunnel!;
    final arguments = ['-f', '-N', '-C', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15',
      '-o', 'ConnectionAttempts=1', '-o', 'ExitOnForwardFailure=yes',
      '-o', 'ServerAliveInterval=30', '-o', 'ServerAliveCountMax=3',
      '-L', '127.0.0.1:${config.endpoint.port}:${tunnel.remoteHost}:${tunnel.remotePort}',
      tunnel.target];
    String? reason;
    var result = -1;
    for (var attempt=0; attempt<3; attempt++) {
      try {
        if (start != null) { result = await start(arguments); }
        else {
          final started = await _startSsh(arguments);
          result = started.code; reason = started.reason;
        }
      } catch (_) { reason = 'SSH接続の開始がタイムアウトしました。'; }
      // Readiness can lag behind ssh -f returning, or another process may win.
      if (await listening()) return;
      if (attempt<2) await Future<void>.delayed(Duration(seconds:attempt+1));
    }
    throw StateError(result == 0
      ? 'DB用SSH転送からPostgreSQLの応答がありません。DBコンテナのIPと稼働状態を確認してください。'
      : 'DB用SSH転送に失敗しました。${reason ?? "SSH接続を確認してください。"}');
  }
}
