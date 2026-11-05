import 'package:test/test.dart';
import '../app/SeasonCalendarEvents.dart';
void main() {
  List<Map<String,dynamic>> camps({String org='npb',int year=2026,List<Map<String,dynamic>> researched=const []}) =>
    seasonCalendarEvents(org:org,year:year,legacy:[],researched:researched)
      .where((e)=>e['calendar_code']=='npb_autumn_camp').toList();
  test('公式発表の秋季日程を12球団分追加し会場別の期間と休養日を保持する', () {
    final events=camps();
    expect(events,hasLength(20));
    expect(events.map((e)=>e['camp_team']).toSet(),{
      '巨人','阪神','DeNA','広島','ヤクルト','中日','ソフトバンク','日本ハム','オリックス','西武','ロッテ','楽天',
    });
    final tigers=events.singleWhere((e)=>e['camp_team']=='阪神');
    expect(tigers['date_from_temp'],'2026-11-01');
    expect(tigers['date_to'],'2026-11-18');
    expect(tigers['detail'],contains('休養日：11月5日・9日・13日'));
    final fighters=events.where((e)=>e['camp_team']=='日本ハム').toList();
    expect(fighters,hasLength(3));
    expect(fighters.singleWhere((e)=>'${e['venue']}'.contains('名護'))['date_to'],'2026-11-02');
    expect(fighters.singleWhere((e)=>'${e['venue']}'.contains('国頭'))['date_from_temp'],'2026-11-04');
    final lions=events.where((e)=>e['camp_team']=='西武').toList();
    expect(lions,hasLength(3));
    expect(lions.singleWhere((e)=>e['venue']=='志太スタジアム')['date_from_temp'],'2026-11-04');
    expect(events.every((e)=>'${e['source_url']}'.startsWith('https://')),isTrue);
    expect(camps(org:'mlb'),isEmpty);
    expect(camps(year:2027),isEmpty);
  });
  test('楽天は公開日のみ単日登録し未発表のキャンプ終了日を推定しない', () {
    final events=camps().where((e)=>e['camp_team']=='楽天').toList();
    expect(events.map((e)=>e['date_from_temp']),['2026-10-31','2026-11-01','2026-11-03']);
    expect(events.every((e)=>e['date_from_temp']==e['date_to']),isTrue);
    expect(events.every((e)=>'${e['title_event']}'.contains('公開日')),isTrue);
  });
  test('再読み出しで重複せず、調査済み会場の日程変更を優先する', () {
    final original=camps();
    expect(camps(researched:original),original);
    final changed=<String,dynamic>{'title_event':'中日 高知秋季キャンプ','calendar_code':'npb_autumn_camp',
      'venue':'春野球場','date_from_temp':'2026-11-02','date_to':'2026-11-15'};
    final events=camps(researched:[changed]);
    expect(events.where((e)=>'${e['venue']}'.contains('春野')),[changed]);
    expect(events.where((e)=>e['venue']=='ナゴヤ球場'),hasLength(1));
    final ticket={...changed,'calendar_kind':'ticket','title_event':'中日 秋季キャンプ観覧チケット受付'};
    expect(camps(researched:[ticket]).where((e)=>'${e['venue']}'.contains('春野')),hasLength(2));
  });
  final japan = {'title_event': '日本シリーズ', 'event_category': 'NPB',
    'date_from_temp': DateTime.utc(2026,10,24), 'date_to': DateTime.utc(2026,11,1)};
  test('従来の期間を復元し年度・組織で絞る', () {
    List<Map<String,dynamic>> events(String org,int year) => seasonCalendarEvents(org:org,year:year,legacy:[japan],researched:[]);
    expect(events('npb',2026).firstWhere((e) => e['title_event'] == '日本シリーズ')['date_to'],'2026-11-01');
    expect(events('npb',2025),isEmpty);
    expect(events('mlb',2025),isEmpty);
  });
  test('公式日程のワールドシリーズ予定期間を日本時間で補完する', () {
    final result=seasonCalendarEvents(org:'mlb',year:2026,legacy:[],researched:[]).where((e) => e['title_event'] == 'ワールドシリーズ').toList();
    expect(result.single['title_event'],'ワールドシリーズ');
    expect(result.single['date_from_temp'],'2026-10-24');
    expect(result.single['date_to'],'2026-11-01');
  });
  test('調査済みの期間を優先し帯を重複させない', () {
    final result=seasonCalendarEvents(org:'npb',year:2026,legacy:[japan],researched:[{...japan,'date_to':'2026-10-31'}]).where((e) => e['title_event'] == '日本シリーズ').toList();
    expect(result,hasLength(1));
    expect(result.single['date_to'],'2026-10-31');
  });
  test('パテレAWARDは2026年12月11日のNPBイベントとして一度だけ追加する', () {
    final events = seasonCalendarEvents(org: 'npb', year: 2026, legacy: [], researched: []);
    final event = events.singleWhere((e) => e['title_event'] == 'パテレAWARD');
    expect(event['date_from_temp'], '2026-12-11');
    expect(event['date_to'], '2026-12-11');
    expect(seasonCalendarEvents(org: 'npb', year: 2026, legacy: [], researched: events), events);
    final existing = {...event, 'title_event': 'パテレアワード2026'};
    expect(seasonCalendarEvents(org: 'npb', year: 2026, legacy: [], researched: [existing])
      .where((e) => '${e['title_event']}'.contains('パテレ')), [existing]);
    for (final scope in [('mlb', 2026), ('npb', 2027)]) {
      expect(seasonCalendarEvents(org: scope.$1, year: scope.$2, legacy: [], researched: [])
        .where((e) => '${e['title_event']}'.contains('パテレ')), isEmpty);
    }
  });
  test('APBCは開催期間の帯として追加し既存スナップショットへの再適用でも重複しない', () {
    for (final org in ['npb', 'mlb']) {
      final events = seasonCalendarEvents(org: org, year: 2026, legacy: [], researched: []);
      final event = events.singleWhere((e) => e['title_event'] == 'アジアプロ野球チャンピオンシップ');
      expect(event['date_from_temp'], '2026-11-12');
      expect(event['date_to'], '2026-11-15');
      expect(event['event_category'], '侍JAPAN');
      expect(seasonCalendarEvents(org: org, year: 2026, legacy: [], researched: events), events);
      expect(seasonCalendarEvents(org: org, year: 2027, legacy: [], researched: [])
        .where((e) => e['title_event'] == 'アジアプロ野球チャンピオンシップ'), isEmpty);
    }
  });
}
