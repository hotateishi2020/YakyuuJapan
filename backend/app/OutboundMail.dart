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
    String Function(String path)? readSecret}) {
  final env = environment ?? Platform.environment;
  String credential(String name, String fileName) {
    final value = env[name];
    if (value != null && value.isNotEmpty) return value;
    final path = env[fileName];
    if (path == null || path.isEmpty) throw const MailConfigurationException();
    try {
      final secret = (readSecret ?? (p) => File(p).readAsStringSync())(path)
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
