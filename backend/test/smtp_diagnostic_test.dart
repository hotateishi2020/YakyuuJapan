import 'dart:async';
import 'dart:io';
import 'package:mailer/mailer.dart';
import 'package:test/test.dart';
import '../app/SmtpDiagnostic.dart';
import '../app/OutboundMail.dart';

void main() {
  test('normal API startup never runs the SMTP diagnostic', () async {
    expect(
        await runSmtpDiagnosticIfRequested(
            environment: {},
            check: () async => throw StateError('must not run')),
        isFalse);
  });
  test(
      'diagnostic connects only, reports success and returns before API startup',
      () async {
    var checks = 0;
    int? status;
    final logs = <String>[];
    expect(
        await runSmtpDiagnosticIfRequested(
            environment: {'KOKO_SMTP_CHECK_ONLY': '1'},
            check: () async {
              checks++;
            },
            logger: logs.add,
            status: (value) => status = value),
        isTrue);
    expect(checks, 1);
    expect(status, 0);
    expect(logs.single, contains('メール送信は行っていません'));
  });
  test(
      'diagnostic categorizes failures without exposing credentials or SMTP responses',
      () async {
    for (final error in [
      const MailConfigurationException(),
      SmtpClientAuthenticationException('PRIVATE_PASSWORD_SENTINEL'),
      const SocketException('PRIVATE_PASSWORD_SENTINEL'),
      const HandshakeException('PRIVATE_PASSWORD_SENTINEL'),
      TimeoutException('PRIVATE_PASSWORD_SENTINEL')
    ]) {
      final logs = <String>[];
      int? status;
      expect(
          await runSmtpDiagnosticIfRequested(
              environment: {'KOKO_SMTP_CHECK_ONLY': '1'},
              check: () async => throw error,
              logger: logs.add,
              status: (value) => status = value),
          isTrue);
      expect(status, 1);
      expect(logs.single, isNot(contains('PRIVATE_PASSWORD_SENTINEL')));
    }
  });
}
