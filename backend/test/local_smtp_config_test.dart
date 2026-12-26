import 'dart:io';
import 'package:test/test.dart';
import '../app/OutboundMail.dart';

void main() {
  late Directory root;
  setUp(() async { root=await Directory.systemTemp.createTemp('smtp-config-'); });
  tearDown(() async { await root.delete(recursive:true); });
  Future<void> settings(String relative) async {
    final folder=Directory('${root.path}/$relative');
    await folder.create(recursive:true);
    await File('${folder.path}/user').writeAsString('test@example.com\n');
    await File('${folder.path}/password').writeAsString('private-test-value\n');
    await File('${folder.path}/.env.local').writeAsString('PGHOST=untouched\nSMTP_USER_FILE=user\nSMTP_PASSWORD_FILE=password\n');
  }
  test('backendから起動して相対secretパスを読み込む', () async {
    await settings('.');
    final smtp=outboundSmtpServer(environment:{},directory:root.path);
    expect(smtp.username,'test@example.com');
    expect(smtp.password,'private-test-value');
    expect(smtp.host,'smtp.mail.yahoo.co.jp');
    expect(smtp.port,465);
    expect(smtp.ssl,true);
  });
  test('ワークスペースルートから起動してもbackend設定を読み込む', () async {
    await settings('backend');
    final smtp=outboundSmtpServer(environment:{},directory:root.path);
    expect(smtp.username,'test@example.com');
  });
  test('プロセスの設定がローカル設定に優先する', () async {
    await settings('.');
    final smtp=outboundSmtpServer(environment:{'SMTP_USER':'override@example.com','SMTP_PASSWORD':'override'},directory:root.path);
    expect(smtp.username,'override@example.com');
    expect(smtp.password,'override');
  });
  test('明示設定と引用符に対応し秘密ファイル欠落は安全な例外になる', () async {
    await settings('custom');
    await File('${root.path}/custom/mail.env').writeAsString('export SMTP_USER_FILE="user"\nSMTP_PASSWORD_FILE=\'password\'\n');
    final env={'SMTP_CONFIG_FILE':'custom/mail.env'};
    expect(outboundSmtpServer(environment:env,directory:root.path).username,'test@example.com');
    await File('${root.path}/custom/password').delete();
    expect(()=>outboundSmtpServer(environment:env,directory:root.path),throwsA(isA<MailConfigurationException>()));
  });
}
