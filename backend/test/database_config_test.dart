import 'dart:io';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import '../tools/DatabaseConfig.dart';

void main() {
  late Directory directory;
  setUp(() { directory = Directory.systemTemp.createTempSync('koko-db-config-'); });
  tearDown(() { directory.deleteSync(recursive: true); });
  Map<String,String> settings() => {'PGHOST':'127.0.0.1','PGPORT':'15432',
    'PGDATABASE':'baseball','PGUSER':'app','PGSSLMODE':'disable'};
  DatabaseConfig read(Map<String,String> env) => DatabaseConfig.load(environment:env,directory:directory.path);
  test('no database config never falls back to retired cloud', () {
    expect(() => read({}),throwsA(isA<StateError>().having((e)=>e.message,'message',contains('未設定'))));
  });
  test('environment supports SSH forwarding and explicit SSL mode', () {
    final config=read({...settings(),'PGPASSWORD':'secret'});
    expect(config.endpoint.host,'127.0.0.1');expect(config.endpoint.port,15432);
    expect(config.endpoint.database,'baseball');expect(config.endpoint.username,'app');
    expect(config.endpoint.password,'secret');expect(config.settings.sslMode,SslMode.disable);
  });
  test('Docker secret is read without embedding it in source', () {
    File('${directory.path}/password').writeAsStringSync('secret\n');
    final config=read({...settings(),'PGPASSWORD_FILE':'password'});
    expect(config.endpoint.password,'secret');
  });
  test('local settings work with dart run and environment overrides file', () {
    File('${directory.path}/.env.local').writeAsStringSync(
      '# local\nPGHOST=127.0.0.1\nPGDATABASE=baseball\nPGUSER=app\nPGPASSWORD="literal\$password#value"\nPGSSLMODE=disable\n');
    final config=read({'PGPORT':'15433'});
    expect(config.endpoint.port,15433);expect(config.endpoint.password,'literal\$password#value');
  });
  test('repository root locates backend local settings', () {
    Directory('${directory.path}/backend').createSync();
    File('${directory.path}/backend/.env.local').writeAsStringSync('PGHOST=db\nPGDATABASE=baseball\nPGUSER=app\n');
    expect(read({}).endpoint.host,'db');
    expect(read({}).settings.sslMode,SslMode.require);
  });
  test('PostgreSQL URL supports encoded user password and SSL setting', () {
    final config=read({'DATABASE_URL':'postgresql://app:p%40ss%3Aword@localhost:15432/baseball?sslmode=disable'});
    expect(config.endpoint.password,'p@ss:word');expect(config.endpoint.port,15432);
    expect(config.settings.sslMode,SslMode.disable);
  });
  test('invalid URL errors do not expose credentials', () {
    try { read({'DATABASE_URL':'https://app:SECRET@example.com/private'});fail('must reject'); }
    catch (error) { expect('$error',isNot(contains('SECRET'))); }
  });
  test('old Neon config is explicitly rejected', () {
    expect(() => read({...settings(),'PGHOST':'retired.neon.tech'}),throwsStateError);
  });
  test('invalid port and TLS mode fail clearly before connecting', () {
    expect(() => read({...settings(),'PGPORT':'0'}),throwsFormatException);
    expect(() => read({...settings(),'PGSSLMODE':'unknown'}),throwsFormatException);
  });
  test('missing or malformed config file never prints secret contents', () {
    expect(() => read({...settings(),'DB_CONFIG_FILE':'missing'}),throwsStateError);
    File('${directory.path}/.env.local').writeAsStringSync('TOPSECRET');
    try { read({}); fail('must reject'); }
    catch (error) { expect('$error',isNot(contains('TOPSECRET'))); }
  });
  test('SSH authentication has a longer bounded connection timeout', () {
    expect(read(settings()).settings.connectTimeout,const Duration(seconds:8));
    final ssh={...settings(),'DB_SSH_TARGET':'user@server','DB_SSH_REMOTE_HOST':'db'};
    expect(read(ssh).settings.connectTimeout,const Duration(seconds:30));
    expect(read({...ssh,'PGCONNECT_TIMEOUT':'45'}).settings.connectTimeout,const Duration(seconds:45));
    expect(()=>read({...ssh,'PGCONNECT_TIMEOUT':'0'}),throwsFormatException);
  });

}
