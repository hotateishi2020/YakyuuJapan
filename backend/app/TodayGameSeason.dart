import 'package:koko_shared/championship_schedule.dart';
import 'package:postgres/postgres.dart';
import 'JapanClock.dart';
import 'OrgLeague.dart';

/// Keep the clinching day live; stop on the following day until spring games.
bool todayGamesPaused(List<Map<String, dynamic>> games, DateTime now, String org) {
  final today = DateTime(now.year, now.month, now.day);
  final code = org == 'mlb' ? 'WS' : 'JS';
  final ends = championshipEndDates(games).entries
      .where((e) => e.key.endsWith('|$code'))
      .map((e) => DateTime.parse(e.value))
      .where((d) => d.isBefore(today)).toList()..sort();
  if (ends.isEmpty) return false;
  final end = ends.last;
  final openings = games.where((g) {
    final type = '${g['code_game']}'.toUpperCase();
    final raw = '${g['date'] ?? g['datetime_start'] ?? ''}';
    final day = raw.length < 10 ? null : DateTime.tryParse(raw.substring(0, 10));
    // Older MLB imports label spring games NM/EX. Include those as a fallback.
    return day != null && day.year > end.year &&
        ['OP', 'ST', 'NM', 'EX'].contains(type) &&
        !'${g['state']}'.contains('中止');
  }).map((g) => DateTime.parse('${g['date'] ?? g['datetime_start']}'.substring(0, 10)))
    .toList()..sort();
  // Future-schedule checks continue independently and discover the opening date.
  return openings.isEmpty || today.isBefore(openings.first);
}

Future<bool> pauseTodayGames(Connection conn, String org) async {
  final now = JapanClock.now();
  final rows = await conn.execute('''
    SELECT g.id, g.code_game, g.datetime_start::date::text AS date,
      g.state, g.score_home, g.score_away, g.id_team_home, g.id_team_away
    FROM t_game g JOIN m_team t ON t.id=g.id_team_home
    WHERE t.id_league=ANY(\$1::int[]) AND NOT COALESCE(g.flg_delete,false)
      AND g.datetime_start >= \$2::date AND g.datetime_start < \$3::date
      AND (upper(g.code_game) IN ('JS','WS','OP','ST','EX') OR
        upper(g.code_game)='NM' AND EXTRACT(MONTH FROM g.datetime_start) IN (2,3))
    ORDER BY g.datetime_start
  ''', parameters: [OrgKind.parse(org).leagueIds,
    '${now.year - 1}-01-01', '${now.year + 2}-01-01']);
  return todayGamesPaused(rows.map((r) => r.toColumnMap()).toList(), now, org);
}
