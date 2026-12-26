import 'dart:async';
import 'dart:io';
import 'package:mailer/mailer.dart';
import 'package:test/test.dart';
import '../app/program_error_notification.dart';
import '../app/OutboundMail.dart';

void main() {
  test('元の例外を送信しSMTP受付成功を記録する（到着したとは記録しない）', () async {
    final error = StateError('API failed');
    final logs = <String>[];
    var calls = 0;
    await notifyProgramError(error, apiPath: '/fetchGamesNPB', logger: logs.add,
      sender: (actual) async { calls++; expect(actual, same(error)); });
    expect(calls, 1);
    expect(logs.single, contains('SMTP受付成功'));
    expect(logs.single, contains('/fetchGamesNPB'));
  });
  test('通知失敗でAPI処理を壊さず、認証情報を記録せず原因を残す', () async {
    for (final failure in <Object>[
      SmtpClientAuthenticationException('private-password-sentinel'),
      const SocketException('private-password-sentinel'),
      TimeoutException('private-password-sentinel'),
      StateError('private-password-sentinel'),
    ]) {
      final logs = <String>[];
      await notifyProgramError(StateError('original error'), logger: logs.add,
        sender: (_) async => throw failure);
      expect(logs.single, contains('エラーメール送信失敗'));
      expect(logs.single, isNot(contains('private-password-sentinel')));
    }
  });
  test('SMTP認証・接続・TLS・時間切れを判別できる', () {
    expect(mailFailureReason(SmtpClientAuthenticationException('failure')), contains('認証失敗'));
    expect(mailFailureReason(const SocketException('failure')), contains('名前解決'));
    expect(mailFailureReason(const HandshakeException('failure')), contains('TLS'));
    expect(mailFailureReason(TimeoutException('failure')), contains('タイムアウト'));
    expect(mailFailureReason(SmtpMessageValidationException('private-response', [])), contains('メールアドレスの形式'));
    expect(mailFailureReason(SmtpNoGreetingException('private-response')), contains('初期応答'));
  });
  test('SMTP資格情報を環境変数から取得しYahoo SSLと通知先の構成を維持する', () {
    final server = outboundSmtpServer(environment: {
      'SMTP_USER':'sender@example.test', 'SMTP_PASSWORD':'test-secret',
    });
    expect(server.host, 'smtp.mail.yahoo.co.jp');
    expect(server.port, 465);
    expect(server.ssl, isTrue);
    expect(server.username, 'sender@example.test');
    expect(server.password, 'test-secret');
  });
  test('Docker secretを読み込み、未設定なら通信前に明示的に失敗する', () {
    final server = outboundSmtpServer(environment: {
      'SMTP_USER_FILE':'/run/secrets/mail-user', 'SMTP_PASSWORD_FILE':'/run/secrets/mail-password',
    }, readSecret: (path) => path.endsWith('mail-user') ? 'sender@example.test\n' : 'test-secret\n');
    expect(server.username, 'sender@example.test');
    expect(server.password, 'test-secret');
    expect(() => outboundSmtpServer(environment: {}), throwsA(isA<MailConfigurationException>()));
    expect(mailFailureReason(const MailConfigurationException()), contains('SMTP設定不足'));
  });
  test('実ファイルのSMTP_USER_FILEとSMTP_PASSWORD_FILEを読み込む', () {
    final directory=Directory.systemTemp.createTempSync('smtp-file-config-');
    try {
      final user=File('${directory.path}/user')..writeAsStringSync('sender@example.test\n');
      final password=File('${directory.path}/password')..writeAsStringSync('test-only-secret\n');
      final server=outboundSmtpServer(environment:{
        'SMTP_USER_FILE':user.path,'SMTP_PASSWORD_FILE':password.path,
      });
      expect(server.username,'sender@example.test');
      expect(server.password,'test-only-secret');
    } finally {directory.deleteSync(recursive:true);}
  });

}
