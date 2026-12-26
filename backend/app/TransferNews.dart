import 'package:koko_shared/npb_contract_updates.dart';
import 'dart:convert';
import 'dart:io';
import 'package:postgres/postgres.dart';
import 'RosterMoves.dart';
import 'StrengthUsage.dart';
import 'package:koko_shared/championship_schedule.dart';

String transferName(dynamic value) => '$value'.replaceAll(RegExp(r'[\s　・･]'), '').replaceAll('髙', '高');
int transferPriority(String state) => switch (state) {
      'confirmed' || 'retained' || 'renewed' => 5,
      'declared' => 4,
      'negotiating' => 3,
      'intent' => 3,
      'considering' || 'rumored' => 2,
      _ => 1,
    };
String transferLabel(String state) => switch (state) {
      'confirmed' => '入団・移籍決定',
      'declared' => 'FA宣言',
      'intent' => 'FA行使意向',
      'considering' => 'FA検討',
      'retained' => '残留決定',
      'renewed' => '契約更改',
      'negotiating' => '契約更改交渉中',
      'commentary' => '動画内の考察',
      _ => '移籍報道',
    };

class TransferNews {
  static List<Map<String, dynamic>> seeds(int year) {
    final root = Directory('data').existsSync() ? 'data' : 'backend/data';
    final file = File('$root/transfer-news-$year.json');
    return [
      ...npbContractUpdates.where((event) => event['season'] == year),
      if (file.existsSync()) ...usageMaps(jsonDecode(file.readAsStringSync())),
    ];
  }

  static Future<List<Map<String, dynamic>>> read(Session conn, int year) async {
    final exists = await conn.execute("SELECT to_regclass('public.t_transfer_news_event') IS NOT NULL");
    return [
      ...seeds(year),
      if (exists.first[0] == true)
        for (final row in await conn.execute("SELECT payload FROM t_transfer_news_event WHERE season=\$1 AND validation='accepted' ORDER BY created_at,event_key", parameters: [year])) usageMap(row[0] is String ? jsonDecode(row[0] as String) : row[0]),
    ];
  }

  static Future<String?> readSeasonEnd(Session conn, int year) async {
    final exists = await conn.execute("SELECT to_regclass('public.t_page_snapshot') IS NOT NULL");
    if (exists.first[0] != true) return null;
    final rows = await conn.execute("SELECT payload->'games' FROM t_page_snapshot WHERE kind='schedule' AND code_org='npb' AND int_year=\$1", parameters: [year]);
    if (rows.isEmpty) return null;
    final raw = rows.first[0];
    return championshipEndDates(usageMaps(raw is String ? jsonDecode(raw) : raw))['$year|JS'];
  }

  static Future<void> attach(Connection conn, List<Map<String, dynamic>> teams, int year) async => apply(teams, await read(conn, year), year, seasonEnd: await readSeasonEnd(conn, year));

  static void apply(List<Map<String, dynamic>> teams, List<Map<String, dynamic>> events, int year, {String? seasonEnd}) {
    // Rumors may appear in HOME, but must never add a player to a real roster.
    for (final team in teams) {
      if (seasonEnd != null) team['season_end'] = seasonEnd;
      final roster = usageMaps(team['roster']).where((p) => !'${p['player_key'] ?? ''}'.startsWith('transfer:$year:')).toList();
      for (final p in roster) {
        p['transfer_reports'] = usageMaps(p['transfer_reports']).where((r) => !(r['transfer_news'] == true && usageInt(r['year']) == year)).toList();
        final update = usageMap(p['contract_update']);
        if (update['transfer_news'] == true && usageInt(update['year']) == year) p.remove('contract_update');
      }
      team['roster'] = roster;
      team['transfer_news_candidates'] = <Map<String, dynamic>>[];
    }
    final latest = <String, Map<String, dynamic>>{};
    final confirmed = <String, Map<String, dynamic>>{};
    final chronological = events.where((e) => usageInt(e['season']) == year).toList()
      ..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
    for (final e in chronological) {
      final key = transferName(e['name']);
      if (e['state'] == 'confirmed' && '${e['date']}'.compareTo('${confirmed[key]?['date'] ?? ''}') >= 0) {
        confirmed[key] = e;
      }
      final old = latest[key];
      final date = '${e['date']}'.compareTo('${old?['date'] ?? ''}');
      if (old != null && date < 0) continue;
      if (old != null && date == 0 && transferPriority('${e['state']}') < transferPriority('${old['state']}')) continue;
      // A later speculative story cannot undo a completed move or a declaration.
      if (old != null && transferPriority('${old['state']}') >= 4 &&
          transferPriority('${e['state']}') < transferPriority('${old['state']}')) continue;
      latest[key] = e;
    }
    final moves = <Map<String, dynamic>>[];
    // A renewal after a trade must keep the earlier arrival/departure intact.
    for (final e in [...confirmed.values, ...latest.values.where((e) => e['state'] != 'confirmed')]) {
      final state = '${e['state']}';
      final base = <String, dynamic>{
        'name': e['name'],
        'aliases': e['aliases'] ?? [],
        'team': e['team'],
        'status_as_of': e['date'],
        'status_source': e['source_url'],
        'status_year': year,
        if (e['player_key'] != null) 'player_key': e['player_key'],
        if (e['source_player_id'] != null) 'source_player_id': e['source_player_id'],
        'position_group': e['position'] ?? '',
      };
      if (state == 'confirmed') {
        final method = e['type'] == 'cash_trade'
            ? '金銭トレード'
            : e['type'] == 'foreign_signing'
                ? '新外国人'
                : e['type'] == 'fa'
                    ? 'FA移籍'
                    : '移籍';
        final destination = '${e['destination'] ?? ''}';
        if (destination.isEmpty) continue;
        if (e['team'] != destination) {
          moves.add({...base, 'kind': 'departure', 'departure_type': 'transfer', 'departure_reason': method, 'move_method': method, 'destination_team_name': destination});
        }
        final contractYear = usageInt(e['contract_year'] ?? e['arrival_year']);
        moves.add({...base, 'team': destination, 'kind': 'arrival', 'move_method': method, if (contractYear >= year && contractYear <= year + 1) 'arrival_year': contractYear, 'previous_team_name': e['previous_team'] ?? e['team']});
      } else if (state == 'declared' || state == 'retained' || state == 'renewed') {
        moves.add({
          ...base,
          'kind': 'status',
          'move_status': state == 'declared'
              ? 'FA宣言（移籍先未定）'
              : state == 'renewed'
                  ? '契約更改'
                  : e['type'] == 'contract'
                      ? '残留決定'
                      : 'FA残留'
        });
      }
    }
    final before = [
      for (final t in teams) {...t, 'roster': usageMaps(t['roster']).map((p) => Map<String, dynamic>.from(p)).toList()}
    ];
    applyRosterMoves(teams, moves, year, previous: before, identities: teams, reconcileSource: false);
    for (final team in teams) {
      final roster = usageMaps(team['roster']);
      for (final e in latest.values) {
        final confirmedSalary = e['state'] == 'confirmed' && usageInt(e['salary_yen']) > 0 && usageInt(e['contract_year']) > 0;
        if ((confirmedSalary ? e['destination'] : e['team']) != team['name_team'] || e['state'] == 'confirmed' && !confirmedSalary) {
          continue;
        }
        final matches = roster.where((p) => transferName(p['name']) == transferName(e['name'])).toList();
        if (matches.length > 1) continue;
        final player = matches.firstOrNull ?? <String, dynamic>{'name': e['name'], 'player_key': 'transfer:$year:${team['id_team']}:${transferName(e['name'])}', 'position_group': e['position'] ?? ''};
        if (player['departure_confirmed'] == true) continue;
        final contractUpdate = ['retained', 'renewed', 'negotiating'].contains(e['state']) || confirmedSalary;
        if (!contractUpdate && (player['new_arrival'] == true || ['FA残留', '残留決定', '契約更改'].contains(player['move_status']))) continue;
        if (matches.isEmpty) {
          (team['transfer_news_candidates'] as List).add(player);
          if (e['state'] == 'declared') {
            player.addAll({'move_status': 'FA宣言（移籍先未定）', 'move_status_year': year, 'status_as_of': e['date'], 'status_source': e['source_url']});
          }
        }
        if (contractUpdate) {
          player['contract_update'] = {
            'transfer_news': true,
            'year': year,
            'state': e['state'],
            'state_label': e['state_label'] ?? transferLabel('${e['state']}'),
            'reported_at': e['date'],
            'source_url': e['source_url'],
            'source_label': e['source_label'] ?? '',
            'source_kind': e['source_kind'],
            'detail': e['detail'],
            if (e['contract_year'] != null) 'contract_year': e['contract_year'],
            if (e['salary_yen'] != null) 'salary_yen': e['salary_yen'],
            if (e['previous_salary_yen'] != null) 'previous_salary_yen': e['previous_salary_yen'],
          };
          continue;
        }
        player['transfer_reports'] = [
          ...usageMaps(player['transfer_reports']).where((r) => r['transfer_news'] != true),
          {
            'transfer_news': true,
            'year': year,
            'status': 'rumored',
            'type': e['type'] == 'posting'
                ? 'posting'
                : e['type'] == 'international'
                    ? 'international'
                    : 'domestic',
            'state_label': e['state_label'] ?? transferLabel('${e['state']}'),
            'reported_at': e['date'],
            'source_url': e['source_url'],
            'source_label': e['source_label'] ?? '',
            'source_kind': e['source_kind'],
            'detail': e['detail']
          },
        ];
      }
      team['roster'] = roster;
    }
  }
}
