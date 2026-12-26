import 'dart:io';
import 'OutboundMail.dart';
import 'program_error_notification.dart';

/// Runs inside the deployed API image, before DB, HTTP, or background workers.
/// Connects/authenticates only: no recipient or message is sent.
Future<bool> runSmtpDiagnosticIfRequested({
  Map<String, String>? environment,
  Future<void> Function()? check,
  void Function(String)? logger,
  void Function(int)? status,
}) async {
  if ((environment ?? Platform.environment)['KOKO_SMTP_CHECK_ONLY'] != '1')
    return false;
  final setStatus = status ?? (value) => exitCode = value;
  try {
    await (check ?? checkOutboundMailConfiguration)();
    (logger ?? stdout.writeln)('SMTP診断: TLS接続・認証成功（メール送信は行っていません）');
    setStatus(0);
  } catch (error) {
    (logger ?? stderr.writeln)('SMTP診断: ${mailFailureReason(error)}');
    setStatus(1);
  }
  return true;
}
