import 'dart:convert';
import 'dart:io';
import 'package:postgres/postgres.dart';
import 'app/AdditionalRecords.dart';
import 'app/AllStarHistory.dart';
import 'app/BaseballCatalog.dart';
import 'app/ClubData.dart';
import 'app/DisplaySnapshot.dart';
import 'app/HomeDashboard.dart';
import 'app/InjuryList.dart';
import 'app/JapaneseMlbStats.dart';
import 'app/NpbResearchEvents.dart';
import 'app/OrgLeague.dart';
import 'app/PageSnapshot.dart';
import 'app/TeamStrength.dart';
import 'tools/Postgres.dart';

/// Read-only audit. Measure source reads and an upload/download JSON probe
/// (the probe is not the latency of a persisted SELECT); no refreshes, external fetches or data writes.
Future<void> main(List<String> args) async {
  final now = DateTime.now().toUtc().add(const Duration(hours: 9));
  final year = now.year;
  final day = now.toIso8601String().substring(0, 10);
  final jobs = <String, Future<Object?> Function(Connection)>{
    'home': (c) => readHomeSummary(c, day),
    for (final org in [OrgKind.npb, OrgKind.mlb]) ...{
      '${org.code}:strength': (c) => TeamStrength.read(c, org: org.code, year: year),
      '${org.code}:regular_history': (c) async => {'regular_history': await readRegularHistory(c, org, year)},
      for (final section in ['stadiums', 'uniforms', 'hall'])
        '${org.code}:catalog_$section': (c) => BaseballCatalog.read(c, org: org, year: year, section: section),
      '${org.code}:injuries': (c) async => {'players': await InjuryList.read(c, leagueIds: org.leagueIds)},
      '${org.code}:schedule': (c) => PageSnapshot.read(c, kind: 'schedule', org: org, year: year),
      '${org.code}:record_titles': (c) => PageSnapshot.read(c, kind: 'records', org: org, year: year, section: 'titles'),
      '${org.code}:timeline': (c) => PageSnapshot.read(c, kind: 'records', org: org, year: year, section: 'timeline'),
      '${org.code}:players': (c) async => (await DisplaySnapshot.playerPart(c, year, org.leagueIds)).stats,
      '${org.code}:standings': (c) => DisplaySnapshot.teams(c, year),
      '${org.code}:club': (_) async => readClubFile('club-hub-${org.code}-$year.json'),
    },
    'mlb:japanese': (c) => readJapaneseMlbStats(c, year),
    'npb:draft': (c) async => {'years': await NpbResearchEvents.drafts(c, year, false)},
    'npb:active_draft': (c) async => {'years': await NpbResearchEvents.drafts(c, year, true)},
    'npb:allstar': (_) async => readAllStarHistory(year),
  };
  final results = <Map<String, dynamic>>[];
  for (final job in jobs.entries) {
    if (args.isNotEmpty && !args.any((filter) => job.key.contains(filter))) continue;
    try {
      final result = await Postgres.withConnection((conn) async {
        await conn.execute("SET statement_timeout='60s'");
        try {
          final watch = Stopwatch()..start();
          final data = await job.value(conn);
          final sourceMs = watch.elapsedMilliseconds;
          final body = jsonEncode(data);
          watch.reset();
          await conn.execute(r'SELECT $1::jsonb', parameters: [body]);
          return <String, dynamic>{'tab': job.key, 'source_ms': sourceMs,
            'json_roundtrip_probe_ms': watch.elapsedMilliseconds, 'bytes': utf8.encode(body).length};
        } finally { await conn.execute('RESET statement_timeout'); }
      });
      results.add(result);
      stdout.writeln(jsonEncode(result));
    } catch (e) {
      final result = {'tab': job.key, 'error': '$e'};
      results.add(result);
      stdout.writeln(jsonEncode(result));
    }
  }
  await File('/tmp/koko-tab-read-audit.json').writeAsString(jsonEncode(results));
  exit(results.any((r) => r.containsKey('error')) ? 1 : 0);
}
