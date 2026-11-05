import 'dart:convert';
import 'dart:io';
import 'app/TransferResearch.dart';
import 'app/TransferNews.dart';
import 'app/StrengthUsage.dart';
import 'tools/Postgres.dart';
import 'package:koko_shared/salary_changes.dart';

Future<void> main(List<String> args) async {
  final mode = args.firstOrNull ?? '--plan';
  try {
    if (mode == '--plan') {
      print(jsonEncode({
        'enabled': Platform.environment['TRANSFER_RESEARCH_ENABLED'] != 'false',
        'api_key_configured': (Platform.environment['OPENAI_API_KEY'] ?? '').isNotEmpty,
        'model': Platform.environment['OPENAI_TRANSFER_MODEL'] ?? Platform.environment['OPENAI_RESEARCH_MODEL'] ?? 'gpt-5-mini',
        'interval_hours': transferResearchInterval.inHours,
        'current_slot_utc': transferResearchSlot(DateTime.now()).toIso8601String(),
      }));
    } else if (mode == '--init') {
      await Postgres.withConnection(TransferResearch.ensure);
      print('Transfer research tables initialized. No OpenAI request made.');
    } else if (mode == '--run') {
      print(jsonEncode(await TransferResearch.run()));
    } else if (mode == '--verify-salaries') {
      final year = args.length > 1 ? int.parse(args[1]) : DateTime.now().year;
      final payload = await Postgres.withConnection((c) => c.execute(
        "SELECT payload FROM t_team_strength WHERE code_org='npb' AND int_year=\$1 ORDER BY id_team", parameters: [year]));
      final teams = payload.map((r) => usageMap(r[0] is String ? jsonDecode(r[0] as String) : r[0])).toList();
      await Postgres.withConnection((c) => TransferNews.attach(c, teams, year));
      await File('/tmp/koko-salary-teams-$year.json').writeAsString(jsonEncode({'teams': teams}));
      print(jsonEncode({'teams': teams.length, 'salary_years': {
        for (final y in [year - 1, year, year + 1]) '$y': [
          for (final team in teams) for (final contract in usageMaps(team['contracts']))
            ...usageMaps(contract['salary_history']).where((s) => usageInt(s['year']) == y),
        ].length,
      }, 'groups': {
        for (final y in [year, year + 1]) '$y': {
          for (final increase in [true, false]) increase ? 'increase' : 'decrease':
            salaryChangeGroups(teams, y, increase: increase).map((g) => {
              'group': g['label'], 'players': usageMaps(g['rows']).length,
              'leaders': usageMaps(g['rows']).take(2).map((p) => {'name': p['name_player'], 'difference': p['difference_yen']}).toList(),
            }).toList(),
        },
      }}));
    } else if (mode == '--verify') {
      final year = args.length > 1 ? int.parse(args[1]) : DateTime.now().year;
      await Postgres.withConnection((c) async {
        final rows = await c.execute("SELECT payload FROM t_team_strength WHERE code_org='npb' AND int_year=\$1 ORDER BY id_team", parameters: [year]);
        final checked = <Map<String,dynamic>>[];
        var reports = 0;
        for (final row in rows) {
          final team = usageMap(row[0] is String ? jsonDecode(row[0] as String) : row[0]);
          for (final player in [...usageMaps(team['roster']), ...usageMaps(team['transfer_news_candidates'])]) {
            final news = usageMaps(player['transfer_reports']).where((r) => r['transfer_news'] == true).toList();
            reports += news.length;
            if (['甲斐拓也','ライアンウォード','牧原大成'].contains(transferName(player['name']))) {
              checked.add({'team':team['name_team'],'name':player['name'],
                'arrival':player['new_arrival'] == true,'departure':player['departure_confirmed'] == true,
                'arrival_year':player['arrival_year'],'season_end':team['season_end'],
                'method':player['move_method'],'states':news.map((r) => r['state_label']).toList()});
            }
          }
        }
        print(jsonEncode({'year':year,'teams':rows.length,'research_reports':reports,'players':checked}));
      });
    } else if (mode == '--apply') {
      final year = args.length > 1 ? int.parse(args[1]) : DateTime.now().year;
      await Postgres.withConnection((c) => c.runTx((tx) async {
        final rows = await tx.execute("SELECT payload FROM t_team_strength WHERE code_org='npb' AND int_year=\$1 FOR UPDATE", parameters: [year]);
        final teams = rows.map((r) => usageMap(r[0] is String ? jsonDecode(r[0] as String) : r[0])).toList();
        TransferNews.apply(teams, await TransferNews.read(tx, year), year,
          seasonEnd: await TransferNews.readSeasonEnd(tx, year));
        for (final team in teams) {
          await tx.execute("UPDATE t_team_strength SET payload=\$1::jsonb,updated_at=now() WHERE code_org='npb' AND int_year=\$2 AND id_team=\$3", parameters: [jsonEncode(team), year, team['id_team']]);
        }
        print('Updated ${teams.length} team snapshots for $year. No OpenAI request made.');
      }));
    } else {
      throw const FormatException('Usage: tool_transfer_research.dart --plan|--init|--run|--apply|--verify|--verify-salaries [year]');
    }
  } catch (e) { stderr.writeln(e); exitCode = 1; }
  await stdout.flush(); await stderr.flush(); exit(exitCode);
}
