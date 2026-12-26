import 'dart:async';
import 'dart:io';
import 'package:test/test.dart';
import '../tools/DatabaseConfig.dart';
import '../tools/LocalDbTunnel.dart';

DatabaseConfig config({bool enabled=true,int port=15432}) => DatabaseConfig.load(
  directory:'/tmp/no-koko-local-config',environment:{'PGHOST':'127.0.0.1',
    'PGPORT':'$port','PGDATABASE':'app','PGUSER':'app','PGSSLMODE':'disable',
    if(enabled) ...{'DB_SSH_TARGET':'user@server','DB_SSH_REMOTE_HOST':'172.18.0.2'}});

void main() {
  test('production without opt-in does not probe or launch SSH', () async {
    await LocalDbTunnel.ensure(config(enabled:false),probe:() async=>throw StateError('no'),start:(_)async=>throw StateError('no'));
  });
  test('reuse an already listening port without starting a second tunnel', () async {
    await LocalDbTunnel.ensure(config(),probe:()async=>true,start:(_)async=>throw StateError('no'));
  });
  test('missing port starts detached SSH and verifies readiness', () async {
    var listening=false;
    await LocalDbTunnel.ensure(config(),probe:()async=>listening,start:(args)async {
      expect(args,contains('-f'));expect(args,contains('-C'));expect(args,contains('BatchMode=yes'));
      expect(args,contains('ExitOnForwardFailure=yes'));
      expect(args,contains('127.0.0.1:15432:172.18.0.2:5432'));
      listening=true;return 0;
    });
  });
  test('failed SSH has a clear error, no credentials or child output', () async {
    await expectLater(LocalDbTunnel.ensure(config(),probe:()async=>false,start:(_)async=>255),
      throwsA(isA<StateError>().having((e)=>e.message,'message',contains('SSH転送に失敗'))));
  });
  test('concurrent pool opens share one start', () async {
    final gate=Completer<void>();var listening=false;var starts=0;
    Future<int> start(List<String> _)async {starts++;await gate.future;listening=true;return 0;}
    final first=LocalDbTunnel.ensure(config(port:15433),probe:()async=>listening,start:start);
    final second=LocalDbTunnel.ensure(config(port:15433),probe:()async=>listening,start:start);
    await Future<void>.delayed(Duration.zero);gate.complete();
    await Future.wait([first,second]);expect(starts,1);
  });
  test('SSH options cannot be injected through target or remote host', () {
    for(final target in ['-oProxyCommand=evil','user@server;evil']) {
      expect(()=>DatabaseConfig.load(environment:{'PGHOST':'127.0.0.1',
        'PGDATABASE':'app','PGUSER':'app','DB_SSH_TARGET':target,'DB_SSH_REMOTE_HOST':'db'},
        directory:'/tmp/no-koko-local-config'),throwsFormatException);
    }
  });
  test('unhealthy forwarding is repaired before a replacement starts', () async {
    var healthy=false; final actions=<String>[];
    await LocalDbTunnel.ensure(config(port:15434),probe:()async=>healthy,
      repair:()async { actions.add('repair'); },
      start:(_)async { actions.add('start'); healthy=true; return 0; });
    expect(actions,['repair','start']);
  });
  test('real PostgreSQL protocol response reuses the existing port', () async {
    final server=await ServerSocket.bind(InternetAddress.loopbackIPv4,0);
    final sockets=<Socket>[];
    final listener=server.listen((socket) {
      sockets.add(socket);
      socket.listen((data) {
        expect(data,const [0,0,0,8,4,210,22,47]);
        socket.add(const [78]);
      });
    });
    try {
      await LocalDbTunnel.ensure(config(port:server.port),
        start:(_)async=>throw StateError('healthy forwarding must be reused'));
    } finally {
      for(final socket in sockets) {socket.destroy();}
      await listener.cancel();await server.close();
    }
  });
  test('an open TCP port without a PostgreSQL response is not healthy', () async {
    final server=await ServerSocket.bind(InternetAddress.loopbackIPv4,0);
    final sockets=<Socket>[]; var starts=0;
    final listener=server.listen((socket) {
      sockets.add(socket);
      socket.listen((_) { socket.add(const [88]); });
    });
    try {
      await expectLater(LocalDbTunnel.ensure(config(port:server.port),
        start:(_)async {starts++;return 0;}),throwsStateError);
      expect(starts,3);
    } finally {
      for(final socket in sockets) {socket.destroy();}
      await listener.cancel();await server.close();
    }
  });

  test('transient SSH startup failure is retried without repairing twice', () async {
    var starts=0;var repairs=0;var healthy=false;
    await LocalDbTunnel.ensure(config(port:15435),probe:()async=>healthy,
      repair:()async {repairs++;},start:(_)async {
        starts++;
        if(starts==2) healthy=true;
        return starts==1 ? 255 : 0;
      });
    expect(starts,2);expect(repairs,1);
  });

}
