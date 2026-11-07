import 'dart:convert';
import 'dart:io';
import 'app/PageSnapshot.dart';
import 'app/OrgLeague.dart';
import 'tools/Postgres.dart';
Future<void> main(List<String> args) async {
  if (args.contains('--db-only')) PageSnapshot.localStore = null;
  final year = DateTime.now().toUtc().add(const Duration(hours:9)).year;
  final results = <Map<String,dynamic>>[];
  final targets = args.contains('--all-tabs') ? PageSnapshot.currentTargets(year) :
      [for (final code in ['npb','mlb']) ('records',code,year)];
  for (final target in targets) {
    final (kind, code, _) = target;
    final org = OrgKind.parse(code);
    for (final section in kind == 'records' ? ['titles','timeline'] : <String?>[null]) {
      final watch = Stopwatch()..start();
      final data = args.contains('--db-only') ? await Postgres.withConnection((conn) => PageSnapshot.read(conn,
        kind: kind, org: org, year: year, section: section)) :
        await PageSnapshot.read(null, kind:kind, org:org,year:year,section:section);
      final result = {'tab': kind == 'home' ? 'home' : '$code:${section == 'titles' ? 'record_titles' : section ?? kind}',
        'prepared_ms': watch.elapsedMilliseconds, 'bytes': utf8.encode(jsonEncode(data)).length, 'pending':data['pending']==true};
      results.add(result);
      print(jsonEncode(result));
    }
  }
  await File('/tmp/koko-tab-prepared-audit.json').writeAsString(jsonEncode(results));
  exit(0);
}
