import 'index.dart' as server;
import 'dart:io';
import 'dart:convert';
import 'app/PageSnapshot.dart';
import 'app/DisplaySnapshot.dart';
import 'app/OrgLeague.dart';
import 'tools/Postgres.dart';

Future<void> main(List<String> args) async {
  server.configurePageViews();
  final scheduleOnly = args.contains('--schedule-only');
  final allTabs = args.contains('--all-tabs');
  final selectedKind = args.where((a) => a.startsWith('--kind=')).firstOrNull?.substring(7);
  final years = args.where((arg) => !arg.startsWith('--')).toList();
  final year = years.isEmpty ? DateTime.now().year : int.parse(years.first);
  try {
    await Postgres.withConnection(PageSnapshot.ensure);
    final targets = allTabs ? PageSnapshot.currentTargets(year) : [
      for (final org in ['npb','mlb']) for (final kind in ['schedule', if (!scheduleOnly) 'records']) (kind, org, year),
    ];
    for (final target in targets) {
        final (kind, code, _) = target;
        if (selectedKind != null && kind != selectedKind) continue;
        final org = OrgKind.parse(code);
        final timer = Stopwatch()..start();
        await Postgres.withConnection((conn) async {
          final saved = allTabs && !args.contains('--force') ? await conn.execute(
            'SELECT payload,updated_at::text FROM t_page_snapshot WHERE kind=\$1 AND code_org=\$2 AND int_year=\$3',
            parameters: [kind, code, year]) : null;
          if (saved != null && saved.isNotEmpty) {
            final raw = saved.single[0];
            await PageSnapshot.localStore?.publish(kind, code, year,
              Map<String,dynamic>.from(raw is String ? jsonDecode(raw) : raw as Map), '${saved.single[1]}');
          } else {
            await PageSnapshot.refresh(conn, kind: kind, org: org, year: year);
          }
        });
        final readTimer = Stopwatch()..start();
        final data = await PageSnapshot.read(null, kind: kind, org: org, year: year);
        print('${org.code} $year $kind: prepare=${timer.elapsedMilliseconds}ms read=${readTimer.elapsedMilliseconds}ms bytes=${utf8.encode(jsonEncode(data)).length} pending=${data['pending'] == true} saved=${data['updated_at']}');
    }
    if (!scheduleOnly && !allTabs) await Postgres.withConnection((conn) => DisplaySnapshot.refreshTeams(conn, year));
    exit(0);
  } catch (e) { stderr.writeln(e); exit(1); }
}
