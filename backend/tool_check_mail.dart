import 'dart:io';
import 'app/OutboundMail.dart';
import 'app/program_error_notification.dart';

Future<void> main() async {
  try {
    await checkOutboundMailConfiguration();
    stdout.writeln('Yahoo SMTP: TLS接続・認証成功（メール送信は行っていません）');
  } catch (error) {
    stderr.writeln(mailFailureReason(error));
    exitCode = 1;
  }
}
