import 'dart:async';
import 'dart:io';
import 'package:mailer/mailer.dart';
import 'OutboundMail.dart';

/// Log categories rather than raw SMTP responses, which can contain private data.
String mailFailureReason(Object error) {
  if (error is MailConfigurationException) return 'SMTP設定不足（SMTP_USER / SMTP_PASSWORD または _FILE 設定を確認）';
  if (error is SmtpClientAuthenticationException) {
    return 'SMTP認証失敗（アカウント・パスワード・外部メール利用設定を確認）';
  }
  if (error is SocketException) return 'SMTPの名前解決またはネットワーク接続失敗';
  if (error is HandshakeException || error is SmtpUnsecureException) return 'SMTPのTLS接続失敗';
  if (error is TimeoutException) return 'SMTP通信タイムアウト';
  if (error is SmtpMessageValidationException) return '送信元または宛先メールアドレスの形式が不正';
  if (error is SmtpNoGreetingException) return 'SMTPサーバーから初期応答がありません';
  if (error is SmtpClientCommunicationException) return 'SMTPサーバーが要求を拒否';
  return 'メール送信失敗（${error.runtimeType}）';
}

Future<void> notifyProgramError(Object error, {
  String? apiPath,
  Future<void> Function(Object)? sender,
  void Function(String)? logger,
}) async {
  final log = logger ?? stderr.writeln;
  final context = apiPath == null ? '' : ' api=$apiPath';
  try {
    await (sender ?? sendProgramErrorMail)(error);
    log('エラーメール: SMTP受付成功$context');
  } catch (failure) {
    // Keep serving the original API error, but never discard delivery failures.
    log('エラーメール送信失敗$context: ${mailFailureReason(failure)}');
  }
}
