import 'package:test/test.dart';
import 'package:koko_shared/preseason_events.dart';
import '../app/SeasonCalendarEvents.dart';
import '../app/PageSnapshot.dart';
import '../app/OrgLeague.dart';
import 'page_snapshot_test.dart' show FakeConnection;
void main() {
  setUp(() {PageSnapshot.localStore=null;PageSnapshot.localReadThrough=false;});
  test('公式発表済みの2027オープン戦だけを追加する', () {
    final events=withPreseasonEvents([],2026,includeNextSeason:true);
    expect(events,hasLength(1));
    expect(events.single['date_from_temp'],'2027-02-20');
    expect(events.single['date_to'],'2027-03-21');
    expect(events.single['source_url'],'https://npb.jp/news/detail/20261218_01.html');
    expect(withPreseasonEvents([],2028),isEmpty);
  });
  test('既存の発表済み日程を優先して重複を作らない', () {
    final events=[{'title_event':'オープン戦','event_category':'NPB',
      'date_from_temp':'2027-02-21','date_to':'2027-03-22'}];
    expect(withPreseasonEvents(events,2027),events);
    final schedule=seasonCalendarEvents(org:'npb',year:2027,legacy:events,researched:[]);
    expect(schedule.where((e)=>'${e['title_event']}'.contains('オープン戦')),hasLength(1));
    expect(schedule.singleWhere((e)=>'${e['title_event']}'.contains('オープン戦'))['date_from_temp'],'2027-02-21');
  });
  test('古いInfoビューにも日程を補完しMLB年次日程には混入させない', () async {
    final conn=FakeConnection()..saved=[[{'events':[]},'2026-12-01']];
    final data=await PageSnapshot.read(conn,kind:'info',org:OrgKind.npb,year:2026);
    expect((data['events'] as List).single['calendar_code'],'npb_preseason');
    expect(conn.queries,hasLength(1));
    final mlb=seasonCalendarEvents(org:'mlb',year:2027,legacy:[],researched:[]);
    expect(mlb.where((e)=>e['calendar_code']=='npb_preseason'),isEmpty);
  });
}
