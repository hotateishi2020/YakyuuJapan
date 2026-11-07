import 'dart:convert';
import 'dart:io';
import 'index.dart' as server;
import 'app/OrgLeague.dart';
import 'tools/Postgres.dart';

Future<void> main() async {
  final now=DateTime.now().toUtc().add(const Duration(hours:9));
  for (final org in [OrgKind.npb,OrgKind.mlb]) {
    for (final part in ['info','standings','players','games']) {
      final watch=Stopwatch()..start();
      final data=await server.readPredictionPart(part,org,now.year);
      print(jsonEncode({'org':org.code,'part':part,'ms':watch.elapsedMilliseconds,
        'bytes':utf8.encode(jsonEncode(data)).length,'pending':data['pending']==true}));
    }
    final dates=await Postgres.withConnection((conn)=>conn.execute('''SELECT MAX(g.datetime_start)::date::text
      FROM t_game g JOIN m_team t ON t.id=g.id_team_home
      WHERE t.id_league=ANY(\$1::int[]) AND g.datetime_start>=make_date(\$2,1,1)
      AND g.datetime_start<\$3::date+INTERVAL '1 day' AND NOT COALESCE(g.flg_delete,false)''',
      parameters:[org.leagueIds,now.year,now.toIso8601String().substring(0,10)]));
    final date=dates.firstOrNull?.first;
    if (date is String) {
      final watch=Stopwatch()..start();
      final data=await server.readPredictionPart('games',org,now.year,from:date,to:date);
      print(jsonEncode({'org':org.code,'part':'last_games','date':date,'ms':watch.elapsedMilliseconds,
        'games':(data['games'] as List? ?? []).length,'pending':data['pending']==true}));
    }
  }
  exit(0);
}
