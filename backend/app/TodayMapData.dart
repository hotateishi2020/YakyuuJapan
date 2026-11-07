import 'dart:convert';
import 'package:postgres/postgres.dart';
import 'BaseballCatalog.dart';

/// Only background snapshot workers call this source query.
Future<Map<String, dynamic>> buildTodayMap(Connection conn, String date, int year) async {
  final games = (await conn.execute(r'''SELECT g.id AS id_game,
    g.datetime_start::date::text AS date_game,to_char(g.datetime_start,'HH24:MI') AS time_game,
    g.state,h.name_short AS name_team_home,a.name_short AS name_team_away,
    COALESCE(NULLIF(s.name_full,''),s.name_short) AS name_stadium,
    s.latitude,s.longitude,g.id_stadium,g.code_game,
    h.id_league AS id_league_home,a.id_league AS id_league_away
    FROM t_game g JOIN m_team h ON h.id=g.id_team_home JOIN m_team a ON a.id=g.id_team_away
    LEFT JOIN m_stadium s ON s.id=g.id_stadium
    WHERE g.datetime_start >= $1::date AND g.datetime_start < $1::date + INTERVAL '1 day'
      AND NOT COALESCE(g.flg_delete,false)''', parameters: [date])).map((r) => r.toColumnMap()).toList();
  final schedules = await conn.execute(r'''SELECT payload->'events' FROM t_page_snapshot
    WHERE kind='schedule' AND code_org IN ('npb','mlb') AND int_year=$1''', parameters: [year]);
  if (schedules.length != 2) throw StateError('開催マップの元日程が未集計です');
  return {'date': date, 'games': games,
    'events': [for (final row in schedules) ...((row[0] is String ? jsonDecode(row[0] as String) : row[0]) as List? ?? [])],
    'venues': [...(catalogFile('stadium-catalog')['stadiums'] as List? ?? []),
      ...(catalogFile('event-venues')['venues'] as List? ?? [])]};
}
