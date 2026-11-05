import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'app/BaseballCatalog.dart';
import 'app/FirstYearRecords.dart';
import 'app/StrengthUsage.dart';
import 'app/PageSnapshot.dart';
import 'app/OrgLeague.dart';
import 'tools/Postgres.dart';

// entry year, qualified batting, qualified pitching. Older qualification rules
// are reviewed explicitly; a later major-league debut is never year one.
const historical = <String, (int, bool, bool)>{
  '41343862': (1986, true, false), // 清原
  '01303800': (1955, true, false), // 榎本
  '31233807': (1953, true, false), // 豊田
  '31233805': (1952, true, false), // 中西
  '61263821': (1960, true, false), // 矢ノ浦
  '21123866': (1988, true, false), // 立浪
  '81283809': (1954, false, true), // 宅和
  '71373802': (1956, false, true), // 稲尾
  '91093822': (1966, false, true), // 堀内
  '91793809': (1954, false, true), // 梶本
  '71373869': (1984, false, false), // 加藤伸一
  '41343824': (1967, false, true), // 江夏
  '81983806': (1958, true, false), // 長嶋
  '51953802': (1956, true, false), // 佐々木
  '91793808': (1959, true, false), // 桑田
  '91893809': (1954, true, false), // 広岡
  '61963801': (1950, true, false), // 蔭山
  '41243806': (1958, true, false), // 本屋敷
  '01303885': (1992, true, false), // 片岡
  '51953886': (1998, true, false), // 高橋由伸
  '61163809': (1964, true, false), // 石黒
  '51453808': (1959, false, true), // 村山
  '01703806': (1958, false, true), // 杉浦
  '01103802': (1956, false, true), // 秋山
  '41845130': (2015, false, false), // 山崎
  '81285139': (2014, false, false), // 松井裕樹
  '51553804': (1957, false, true), // 木村保
  '31933846': (1978, false, false), // 古屋英夫・新人最多死球の比較対象
  '31533806': (1958, true, false), // 小坂佳隆
  '41743826': (1968, true, false), // 高田繁
  '61165133': (2011, true, false), // 伊志嶺翔大・27犠打、13死球
  '31333861': (1980, true, false), // 岡田彰布
};

Future<void> main(List<String> args) async {
  if (args.contains('--verify-snapshot')) {
    final data = await Postgres.withConnection((conn) => PageSnapshot.read(conn,
      kind: 'records', org: OrgKind.npb, year: 2026));
    final rows = usageMaps(data['first_year_records']);
    if (rows.length != 54 || rows.any((r) => usageMaps(r['leaders']).isEmpty)) {
      throw StateError('Missing first-year records in saved page response');
    }
    print(jsonEncode({'org': data['org'], 'year': data['year'],
      'first_year_records': rows.length, 'missing': 0}));
    exit(0);
  }
  final client = http.Client();
  try {
    final cache = Directory('data/first-year-profile-sources')..createSync(recursive: true);
    final failures = <String>[];
    var next = 0;
    final ids = historical.keys.toList();
    await Future.wait(List.generate(4, (_) async {
      while (next < ids.length) {
        final id = ids[next++];
        final file = File('${cache.path}/$id.html');
        if (file.existsSync() && !args.contains('--force')) continue;
        final response = await client.get(Uri.parse('https://npb.jp/bis/players/$id.html'))
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) { failures.add('$id:${response.statusCode}'); continue; }
        final body = utf8.decode(response.bodyBytes);
        final profile = parseFirstYearProfile(body, 'https://npb.jp/bis/players/$id.html');
        if ('${profile['name']}'.isEmpty || usageMaps(profile['seasons']).isEmpty) {
          failures.add('$id:invalid-profile'); continue;
        }
        await file.writeAsString(body);
      }
    }));
    if (failures.isNotEmpty) throw StateError('Profiles failed: $failures');
    final draft = usageMap(jsonDecode(File('assets/data/draft_history.json').readAsStringSync()));
    final picks = <String, List<Map<String, dynamic>>>{};
    for (final entry in usageMap(draft['years']).entries) {
      for (final pick in usageMaps(usageMap(entry.value)['picks'])) {
        if (RegExp('入団せず|拒否|交渉権放棄').hasMatch('${pick['status']}')) continue;
        picks.putIfAbsent(catalogName(pick['name']), () => []).add({...pick,
          'entry_year': int.parse(entry.key) + 1, 'entry_source': usageMap(entry.value)['source']});
      }
    }
    final profiles = <String, Map<String, dynamic>>{};
    final local = Directory('data/player-art-npb-v3/sources');
    for (final file in [if (local.existsSync()) ...local.listSync().whereType<File>()
          .where((f) => f.path.endsWith('-npb.html')), ...cache.listSync().whereType<File>()]) {
      final id = RegExp(r'/(\d+)(?:-npb)?\.html$').firstMatch(file.path)?.group(1);
      if (id == null) continue;
      final source = 'https://npb.jp/bis/players/$id.html';
      final profile = parseFirstYearProfile(file.readAsStringSync(), source);
      final seed = historical[id];
      final draftYear = RegExp(r'(\d{4})年').firstMatch('${profile['draft']}');
      final entryYear = seed?.$1 ?? (draftYear == null ? 0 : int.parse(draftYear[1]!) + 1);
      final match = picks[catalogName(profile['name'])]?.where((p) => p['entry_year'] == entryYear).firstOrNull;
      final cohort = firstYearCohort('${match?['from'] ?? profile['career']}') ??
          (const {'01303800', '31233807', '91793809'}.contains(id) ? 'high_school' : null);
      if (cohort == null || entryYear < 1950) continue;
      final first = usageMaps(profile['seasons']).where((s) => s['year'] == entryYear).toList();
      if (first.isEmpty) continue;
      // Conservative fallback: 154 games is the historical two-league maximum.
      // Historical/shortened years can be verified explicitly in the seed.
      final batting = first.where((s) => s['type'] == 'b').firstOrNull;
      final pitching = first.where((s) => s['type'] == 'p').firstOrNull;
      final pa = usageInt(usageMap(batting?['stats'])['打席']);
      final outs = firstYearInningOuts(usageMap(pitching?['stats'])['投球回']) ?? 0;
      profiles[id] = {...profile, 'cohort': cohort, 'entry_year': entryYear,
        'entry_source': match?['entry_source'] ?? source,
        'qualified_b': seed?.$2 == true || pa >= 478,
        'qualified_p': seed?.$3 == true || outs >= 462,
        'seasons': first,
      };
    }
    final file = File('data/first-year-records.json');
    await file.writeAsString('${const JsonEncoder.withIndent('  ').convert({
      'checked_at': DateTime.now().toUtc().toIso8601String(),
      'scope': '1950年以降・高校／大学から直接NPBに入った初年度。育成入団年を含む。',
      'players': profiles.values.toList(),
    })}\n');
    final records = buildFirstYearRecords(profiles.values.toList(), 2026);
    print(jsonEncode({'players': profiles.length, 'file': file.path,
      'records': [for (final r in records) {'cohort': r['cohort'], 'label': r['label'],
        'leaders': usageMaps(r['leaders']).map((p) => '${p['name']}:${p['year']}:${p['display']}').toList()}]}));
  } finally { client.close(); }
}
