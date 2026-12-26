import 'dart:io';
import 'package:test/test.dart';
import '../app/PageSnapshot.dart';
import '../app/PreparedPageStore.dart';
import '../app/OrgLeague.dart';
import 'page_snapshot_test.dart' show FakeConnection;

void main() {
  late Directory root;
  late PreparedPageStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('local-page-');
    store = PreparedPageStore(root.path);
    PageSnapshot.localStore = store;
    PageSnapshot.localReadThrough = true;
  });
  tearDown(() async {
    PageSnapshot.localReadThrough = false;
    PageSnapshot.localStore = null;
    PageSnapshot.buildExtra = null;
    await root.delete(recursive: true);
  });
  test('保存ビューをMacに保存し次回はDBを読まず期限後に再取得する', () async {
    final conn = FakeConnection()
      ..saved = [
        [
          {
            'teams': [1]
          },
          '2026-12-25'
        ]
      ];
    expect(
        (await PageSnapshot.read(conn,
            kind: 'strength', org: OrgKind.npb, year: 2026))['teams'],
        [1]);
    await PageSnapshot.read(conn,
        kind: 'strength', org: OrgKind.npb, year: 2026);
    expect(conn.queries, hasLength(1));
    await File('${root.path}/strength-npb-2026-all.json')
        .setLastModified(DateTime(2000));
    conn.saved = [
      [
        {
          'teams': [2]
        },
        '2026-12-26'
      ]
    ];
    expect(
        (await PageSnapshot.read(conn,
            kind: 'strength', org: OrgKind.npb, year: 2026))['teams'],
        [2]);
    expect(conn.queries, hasLength(2));
    expect(conn.queries.every((q) => q.trimLeft().startsWith('SELECT')), true);
  });
  test('古いHOMEを既存データだけで再作成し共有DBに書き込まない', () async {
    await store.publish(
        'home', 'npb', 2026, {'today': '1900-01-01'}, '1900-01-01');
    final conn = FakeConnection()
      ..saved = [
        [
          {'today': '1900-01-01'},
          '1900-01-01'
        ]
      ];
    final data = await PageSnapshot.read(conn,
        kind: 'home', org: OrgKind.npb, year: 2026);
    final today = DateTime.now()
        .toUtc()
        .add(const Duration(hours: 9))
        .toIso8601String()
        .substring(0, 10);
    expect(data['today'], today);
    expect(data['pending'], isNot(true));
    expect(conn.queries.every((q) => q.trimLeft().startsWith('SELECT')), true);
    final count = conn.queries.length;
    await PageSnapshot.read(conn, kind: 'home', org: OrgKind.npb, year: 2026);
    expect(conn.queries, hasLength(count));
  });
  test('準備中は保存せず完成したビューだけ保存する', () async {
    final conn = FakeConnection();
    PageSnapshot.buildExtra = (kind, org, year) async => {'pending': true};
    expect(
        (await PageSnapshot.read(conn,
            kind: 'test', org: OrgKind.npb, year: 2026))['pending'],
        true);
    expect(await store.read('test', 'npb', 2026, null), null);
    PageSnapshot.buildExtra = (kind, org, year) async => {
          'games': [7]
        };
    expect(
        (await PageSnapshot.read(conn,
            kind: 'test', org: OrgKind.npb, year: 2026))['games'],
        [7]);
    expect((await store.read('test', 'npb', 2026, null))!['games'], [7]);
    expect(conn.queries.every((q) => q.trimLeft().startsWith('SELECT')), true);
  });
  test('記録の部分表示でも完全なビューを保存してから切り出す', () async {
    final conn = FakeConnection()
      ..saved = [
        [
          {
            'titles': [
              {'year': 2026}
            ],
            'career': [1]
          },
          '2026-12-26'
        ]
      ];
    final data = await PageSnapshot.read(conn,
        kind: 'records', org: OrgKind.mlb, year: 2026, section: 'titles');
    expect(data['titles'], [
      {'year': 2026}
    ]);
    expect(data.containsKey('career'), false);
    expect((await store.read('records', 'mlb', 2026, null))!['career'], [1]);
  });
}
