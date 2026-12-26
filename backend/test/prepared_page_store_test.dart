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
    root = await Directory.systemTemp.createTemp('prepared-page-test-');
    store = PreparedPageStore(root.path);
    PageSnapshot.localStore = store;
  });
  tearDown(() async { PageSnapshot.localStore = null; await root.delete(recursive: true); });

  test('完成済みビューがあればDBに触れず表示し、読み手による変更も保存内容に影響しない', () async {
    await store.publish('strength','npb',2026,{'teams': [{'name': '球団'}]},'2026-11-07');
    final conn = FakeConnection();
    final first = await PageSnapshot.read(conn,kind:'strength',org:OrgKind.npb,year:2026);
    (first['teams'] as List).clear();
    final next = await PageSnapshot.read(conn,kind:'strength',org:OrgKind.npb,year:2026);
    expect(next['teams'], [{'name': '球団'}]);
    expect(conn.queries, isEmpty);
    expect(await store.needsMirror('strength','npb',2026,'2026-11-07'),false);
    expect(await store.needsMirror('strength','npb',2026,'2026-11-08'),true);
  });

  test('タイトル用ファイルは選択年だけ、年表と歴代タイトルは履歴を残す', () async {
    await store.publish('records','npb',2026,{'year':2026,
      'titles':[{'year':2025},{'year':2026}], 'standings':[{'year':2025},{'year':2026}],
      'timeline':[2025,2026], 'career':List.filled(100,'large')},'2026-11-07');
    final titles = await store.read('records','npb',2026,'titles');
    expect(titles!['titles'],[{'year':2026}]);
    expect(titles.containsKey('career'),false);
    final timeline = await store.read('records','npb',2026,'timeline');
    expect(timeline!['standings'],hasLength(2));
    expect(timeline['timeline'],[2025,2026]);
    expect((await store.read('records','npb',2026,'record_titles'))!['titles'],hasLength(2));
  });

  test('壊れたローカルファイルはDBの保存JSONにフォールバックする', () async {
    await store.publish('strength','npb',2026,{'teams':[]},'2026-11-07');
    await File('${root.path}/strength-npb-2026-all.json').writeAsString('{broken');
    final conn=FakeConnection()..saved=[[{'teams':[1]},'2026-11-07']];
    expect((await PageSnapshot.read(conn,kind:'strength',org:OrgKind.npb,year:2026))['teams'],[1]);
    expect(conn.queries,hasLength(1));
    expect(await File('${root.path}/strength-npb-2026-all.json').readAsString(),'{broken');
  });

  test('集計失敗で前回の表示用ファイルを壊さず、日付が変わったHOMEを表示しない', () async {
    await store.publish('home','npb',2026,{'today':'1900-01-01','heroes':['old']},'2026-11-06');
    final conn=FakeConnection();
    await expectLater(PageSnapshot.refresh(conn,kind:'home',org:OrgKind.npb,year:2026,
      build:() async => throw StateError('failed')),throwsStateError);
    expect((await store.read('home','npb',2026,null))!['heroes'],['old']);
    final result=await PageSnapshot.read(conn,kind:'home',org:OrgKind.npb,year:2026);
    expect(result['pending'],isNot(true));
    expect(result['heroes'],isEmpty);
    expect(result['today'],DateTime.now().toUtc().add(const Duration(hours:9)).toIso8601String().substring(0,10));
  });

  test('日付別の試合ビューを読み取り、準備中の再集計で前回の完成版を上書きしない', () async {
    const kind='games_20261107_20261107';
    await store.publish(kind,'npb',2026,{'games':[{'id_game':7}]},'2026-11-07');
    final conn=FakeConnection();
    final result=await PageSnapshot.read(conn,kind:kind,org:OrgKind.npb,year:2026);
    expect(result['games'],[{'id_game':7}]);
    expect(conn.queries,isEmpty);
    await expectLater(PageSnapshot.refresh(conn,kind:kind,org:OrgKind.npb,year:2026,
      build:() async => {'pending':true}),throwsStateError);
    expect((await store.read(kind,'npb',2026,null))!['games'],[{'id_game':7}]);
    expect(await store.revision(kind,'npb',2026),'2026-11-07');
    expect(PageSnapshot.interval(kind,2026,2026),const Duration(minutes:3));
  });

  test('重い共通画面を定期対象にし、更新頻度と団体を分ける', () {
    final targets=PageSnapshot.currentTargets(2026);
    for (final kind in ['strength','player_stats','regular_history','catalog_uniforms','catalog_stadiums','catalog_hall']) {
      for (final org in ['npb','mlb']) { expect(targets,contains((kind,org,2026))); }
    }
    expect(targets,contains(('japanese','mlb',2026)));
    expect(targets, isNot(contains(('japanese','npb',2026))));
    expect(PageSnapshot.interval('home',2026,2026), const Duration(minutes:3));
    expect(PageSnapshot.interval('strength',2026,2026), const Duration(minutes:15));
    expect(PageSnapshot.interval('catalog_uniforms',2026,2026), const Duration(hours:6));
    expect(PageSnapshot.interval('player_stats',2025,2026), const Duration(days:1));
  });
}
