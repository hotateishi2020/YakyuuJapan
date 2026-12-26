import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import '../app/HomeDashboard.dart';
import '../app/TransferNews.dart';

class SeasonDb implements Connection {
  SeasonDb(this.active);
  final String? active;
  @override
  dynamic noSuchMethod(Invocation call) {
    final sql='${call.positionalArguments.first}';
    final parameters=call.namedArguments[#parameters] as List?;
    final rows=<Map<String,Object?>>[];
    if(sql.contains('FROM t_game g JOIN m_team t')) {
      expect(sql,contains("upper(g.code_game) IN ('JS','WS','OP','ST','EX')"));
      final org=(parameters!.first as List).contains(1)?'npb':'mlb';
      if(org!=active) {
        final year=DateTime.now().year-1;
        for(var i=0;i<4;i++) rows.add({'id':i,'code_game':org=='npb'?'JS':'WS',
          'date':'$year-10-${24+i}','state':'試合終了','score_home':3,'score_away':1,
          'id_team_home':1,'id_team_away':2});
      }
    }
    final keys=rows.isEmpty?<String>[]:rows.first.keys.toList();
    final schema=ResultSchema([for(final k in keys) ResultSchemaColumn(columnName:k,typeOid:25,type:Type.text)]);
    return Future.value(Result(schema:schema,affectedRows:rows.length,
      rows:[for(final row in rows) ResultRow(schema:schema,values:[for(final k in keys)row[k]])]));
  }
}
void main() {
  for(final active in [null,'npb','mlb']) {
    test('HOMEの試合欄は両リーグがオフのときだけ隠す active=$active', () async {
      final data=await readHomeSummary(SeasonDb(active),'2026-12-26');
      expect(data['game_information_visible'],active!=null);
    });
  }
  test('柳田の確定した更改を再適用しても古い権利保有情報へ戻さない', () {
    final teams=<Map<String,dynamic>>[{'id_team':7,'name_team':'ソフトバンク','roster':[
      {'name':'柳田悠岐','player_key':'yanagita','move_status':'海外FA権保有',
        'move_status_year':2026,'status_as_of':'2026-12-21'}
    ]}];
    for(var i=0;i<2;i++) TransferNews.apply(teams,TransferNews.seeds(2026),2026);
    final player=(teams.single['roster'] as List).single as Map;
    expect(player['contract_update']['state'],'renewed');
    expect(player['contract_update']['contract_year'],2027);
    expect(player['contract_update']['source_url'],'https://pacificleague.com/news/2026/11/10057188');
  });
}
