import 'dart:io';
import 'app/AppSql.dart';
import 'app/DisplaySnapshot.dart';
import 'tools/Postgres.dart';
import 'index.dart' as server;
import 'app/PageSnapshot.dart';
import 'app/OrgLeague.dart';

Future<void> main(List<String> args) async {
  server.configurePageViews();
  final now = DateTime.now().toUtc().add(const Duration(hours:9));
  String day(DateTime d) => d.toIso8601String().substring(0,10);
  try {
    await Postgres.withConnection((conn) async {
      final from = day(now.subtract(Duration(days:AppSql.gamesPastDays)));
      final to = day(now.add(Duration(days:AppSql.gamesFutureDays)));
      final windows = <(String,String)>{(from,to)};
      final latest = await conn.execute('''SELECT MAX(datetime_start)::date::text FROM t_game
        WHERE datetime_start>=make_date(\$1,1,1) AND datetime_start<\$2::date+INTERVAL '1 day'
          AND NOT COALESCE(flg_delete,false)''',parameters:[now.year,day(now)]);
      final previous = latest.firstOrNull?.first;
      if (previous is String && previous.compareTo(from)<0) {
        windows.add((day(DateTime.parse(previous).subtract(const Duration(days:3))),previous));
      }
      for (final window in windows) {
        final watch=Stopwatch()..start();
        if (!args.contains('--pages-only')) await DisplaySnapshot.refreshGames(conn,now.year,from:window.$1,to:window.$2);
        print('games ${window.$1}..${window.$2}: ${watch.elapsedMilliseconds}ms');
      }
      for (final org in [OrgKind.npb,OrgKind.mlb]) {
        for (final kind in ['games',if(previous is String) 'games_${previous.replaceAll('-','')}_${previous.replaceAll('-','')}']) {
          final watch=Stopwatch()..start();
          await PageSnapshot.refresh(conn,kind:kind,org:org,year:now.year);
          print('${org.code} $kind prepared ${watch.elapsedMilliseconds}ms');
        }
      }
    });
    exit(0);
  } catch(e) {stderr.writeln(e);exit(1);}
}
