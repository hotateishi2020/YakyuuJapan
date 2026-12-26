import 'dart:io';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

const _errorInbox = 'hotateishi2018@gmail.com';

class MailConfigurationException implements Exception {
  const MailConfigurationException();
  @override
  String toString() => 'SMTP_USER / SMTP_PASSWORD または対応する _FILE 設定を確認してください';
}

SmtpServer outboundSmtpServer({Map<String, String>? environment,
    String Function(String path)? readSecret, String? directory}) {
  final process = environment ?? Platform.environment;
  final env = <String, String>{};
  String? configDirectory;
  // Explicit maps are complete configurations (also useful for isolated tests).
  if (environment == null || directory != null) {
    final root = directory ?? Directory.current.path;
    final explicit = process['SMTP_CONFIG_FILE'];
    final candidates = explicit == null
        ? [File('$root/.env.local'), File('$root/backend/.env.local')]
        : [File(explicit.startsWith('/') ? explicit : '$root/$explicit')];
    for (final file in candidates) {
      if (!file.existsSync()) {
        if (explicit != null) throw const MailConfigurationException();
        continue;
      }
      configDirectory = file.absolute.parent.path;
      try {
        for (var line in file.readAsLinesSync()) {
          line = line.trim();
          if (line.startsWith('export ')) line = line.substring(7).trimLeft();
          final separator = line.indexOf('=');
          if (separator < 0 || line.startsWith('#')) continue;
          final key = line.substring(0, separator).trim();
          if (!const ['SMTP_USER', 'SMTP_PASSWORD', 'SMTP_USER_FILE',
              'SMTP_PASSWORD_FILE'].contains(key)) continue;
          var value = line.substring(separator + 1).trim();
          if (value.length >= 2 && ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
            value = value.substring(1, value.length - 1);
          }
          env[key] = value;
        }
      } on FileSystemException {
        throw const MailConfigurationException();
      }
      break;
    }
  }
  env.addAll(process);
  String credential(String name, String fileName) {
    final value = process.containsKey(fileName) && !process.containsKey(name)
        ? null : env[name];
    if (value != null && value.isNotEmpty) return value;
    final path = env[fileName];
    if (path == null || path.isEmpty) throw const MailConfigurationException();
    try {
      final resolved = !process.containsKey(fileName) && configDirectory != null &&
          !path.startsWith('/') ? '$configDirectory/$path' : path;
      final secret = (readSecret ?? (p) => File(p).readAsStringSync())(resolved)
          .replaceFirst(RegExp(r'[\r\n]+$'), '');
      if (secret.isEmpty) throw const MailConfigurationException();
      return secret;
    } on FileSystemException {
      throw const MailConfigurationException();
    }
  }
  return SmtpServer(
    'smtp.mail.yahoo.co.jp',
    port: 465,
    ssl: true,
    username: credential('SMTP_USER', 'SMTP_USER_FILE').trim(),
    password: credential('SMTP_PASSWORD', 'SMTP_PASSWORD_FILE'),
  );
}

/// Connect and authenticate only. No message or recipient is transmitted.
Future<void> checkOutboundMailConfiguration() => checkCredentials(
  outboundSmtpServer(), timeout: const Duration(seconds: 20));

Future<void> sendOutboundMail({
  required String to,
  required String subject,
  required String text,
}) async {
  final smtpServer = outboundSmtpServer();
  final message = Message()
    ..from = Address(smtpServer.username!, 'YakyuuJapan')
    ..recipients.add(to)
    ..subject = subject
    ..text = text;
  await send(message, smtpServer, timeout: const Duration(seconds: 20));
}

Future<void> sendProgramErrorMail(Object error) {
  return sendOutboundMail(
    to: _errorInbox,
    subject: 'プログラム上でエラーが発生しました',
    text: error.toString(),
  );
}

/// 試合読み込みが成功したときの所要時間。宛先はエラー通知と同じ。
Future<void> sendFetchDurationMail({
  required String label,
  required Duration elapsed,
  required String result,
}) {
  final seconds = (elapsed.inMilliseconds / 1000).toStringAsFixed(1);
  return sendOutboundMail(
    to: _errorInbox,
    subject: '試合読み込み成功 ($label)',
    text: '$label の試合読み込みが成功しました。\n所要時間: $seconds 秒\n結果: $result',
  );
}
