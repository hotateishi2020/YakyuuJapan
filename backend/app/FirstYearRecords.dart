import 'package:html/parser.dart' as html;
import 'BaseballCatalog.dart';
import 'StrengthUsage.dart';

/// Preserve blank statistics: absent historical SV/H/OBP are unknown, not zero.
Map<String, dynamic> parseFirstYearProfile(String body, String source) {
  final document = html.parse(body);
  final bio = <String, String>{};
  for (final row in document.querySelectorAll('#pc_bio tr')) {
    final key = row.querySelector('th')?.text.trim();
    if (key != null) bio[key] = row.querySelector('td')?.text.trim() ?? '';
  }
  final seasons = <Map<String, dynamic>>[];
  for (final type in ['b', 'p']) {
    final table = document.querySelector('#tablefix_$type');
    if (table == null) continue;
    final columns = table.querySelectorAll('thead th').map((e) => e.text.trim()).toList();
    for (final tr in table.querySelector('tbody')?.children ?? <dynamic>[]) {
      final cells = tr.children.where((e) => e.localName == 'td').toList();
      if (cells.length != columns.length) continue;
      final raw = {for (var i = 0; i < columns.length; i++)
        columns[i]: cells[i].text.replaceAll(RegExp(r'\s+'), '')};
      final year = int.tryParse(raw['年度'] ?? '');
      if (year == null || year < 1936) continue; // excludes career totals
      seasons.add({'year': year, 'type': type, 'team': raw['所属球団'], 'stats': {
        for (final entry in raw.entries)
          if (!['年度', '所属球団'].contains(entry.key))
            entry.key: entry.value.isEmpty || entry.value == '-' ? null : entry.value,
      }});
    }
  }
  final id = RegExp(r'/players/(\d+)\.html').firstMatch(source)?.group(1);
  return {
    'name': document.querySelector('li#pc_v_name')?.nodes
        .where((n) => n.nodeType == 3).map((n) => n.text).join().trim() ?? '',
    'player_key': 'npb:$id', 'source_player_id': id, 'source_url': source,
    'career': bio['経歴'] ?? '', 'draft': bio['ドラフト'] ?? '', 'seasons': seasons,
  };
}

int? firstYearInningOuts(Object? value) {
  final match = RegExp(r'^(\d+)(?:\.([012]))?$').firstMatch('$value'.replaceAll(RegExp(r'\s+'), ''));
  return match == null ? null : int.parse(match[1]!) * 3 + int.parse(match[2] ?? '0');
}

/// The final pre-professional affiliation determines the cohort. A graduate
/// subsequently playing company/independent ball is not a direct college hire.
String? firstYearCohort(String affiliation) {
  final last = affiliation.split(RegExp(r'\s[-－→]\s|\s[-－→]|[-－→]\s')).last.trim();
  if (RegExp(r'中退|退学|中途|社会人|クラブ|独立').hasMatch(last)) return null;
  if (RegExp(r'大学$|大$').hasMatch(last)) return 'university';
  if (RegExp(r'高校$|高等学校$|高$|高沖縄$').hasMatch(last)) return 'high_school';
  return null; // old-system middle schools are not silently called high school
}

const firstYearMetrics = <(String, String, String, bool)>[
  ('b', '試合', '試合', false), ('b', '打席', '打席', false),
  ('b', '打数', '打数', false), ('b', '得点', '得点', false),
  ('b', '安打', '安打', false), ('b', '二塁打', '二塁打', false),
  ('b', '三塁打', '三塁打', false), ('b', '本塁打', '本塁打', false),
  ('b', '塁打', '塁打', false), ('b', '打点', '打点', false),
  ('b', '盗塁', '盗塁', false), ('b', '犠打', '犠打', false),
  ('b', '四球', '四球', false), ('b', '死球', '死球', false),
  ('b', '打率', '', false), ('b', '長打率', '', false),
  ('b', '出塁率', '', false),
  ('p', '登板', '試合', false), ('p', '勝利', '勝', false),
  ('p', 'セーブ', 'S', false), ('p', 'H', 'H', false), ('p', 'HP', 'HP', false),
  ('p', '投球回', '回', false), ('p', '三振', '奪三振', false),
  ('p', '完投', '完投', false), ('p', '完封勝', '完封', false),
  ('p', '防御率', '', true),
];

List<Map<String, dynamic>> buildFirstYearRecords(List<Map<String, dynamic>> players, int year) {
  final result = <Map<String, dynamic>>[];
  for (final cohort in ['high_school', 'university']) {
    for (final metric in firstYearMetrics) {
      final candidates = <Map<String, dynamic>>[];
      for (final player in players) {
        final entryYear = usageInt(player['entry_year']);
        if (player['cohort'] != cohort || entryYear < 1950 || entryYear > year) continue;
        final seasons = usageMaps(player['seasons']).where((s) =>
          s['year'] == entryYear && s['type'] == metric.$1).toList();
        if (seasons.isEmpty) continue; // no first-year appearance != later debut
        final rate = ['打率', '長打率', '出塁率', '防御率'].contains(metric.$2);
        if (rate && player[metric.$1 == 'b' ? 'qualified_b' : 'qualified_p'] != true) continue;
        // Multiple team rows are not rate-averaged; verified totals required.
        if (rate && seasons.length != 1) continue;
        final values = seasons.map((s) => usageMap(s['stats'])[metric.$2]).toList();
        if (values.any((v) => v == null)) continue;
        final numbers = values.map((v) => metric.$2 == '投球回'
          ? firstYearInningOuts(v) : num.tryParse('$v')).toList();
        if (numbers.any((n) => n == null)) continue;
        final value = numbers.fold<num>(0, (sum, n) => sum + n!);
        if (!rate && value <= 0) continue;
        final display = metric.$2 == '投球回'
          ? '${value ~/ 3}${value.toInt() % 3 == 0 ? '' : ' ${value.toInt() % 3}/3'}'
          : rate ? (metric.$2 == '防御率' ? value.toStringAsFixed(2)
            : value.toStringAsFixed(3).replaceFirst(RegExp(r'^0'), '')) : '${value.toInt()}';
        candidates.add({
          'name': player['name'], 'player_key': player['player_key'],
          'source_player_id': player['source_player_id'],
          'source_url': player['source_url'], 'entry_source': player['entry_source'],
          'year': entryYear, 'team': seasons.map((s) => s['team']).toSet().join('・'),
          'value': value, 'display': display, 'career': player['career'],
        });
      }
      candidates.sort((a, b) => metric.$4
        ? (a['value'] as num).compareTo(b['value'] as num)
        : (b['value'] as num).compareTo(a['value'] as num));
      final leaders = candidates.isEmpty ? <Map<String, dynamic>>[] : candidates
        .where((c) => c['value'] == candidates.first['value']).toList()
        ..sort((a, b) => usageInt(a['year']).compareTo(usageInt(b['year'])));
      result.add({'cohort': cohort, 'type': metric.$1,
        'label': metric.$1 == 'p' && metric.$2 == '三振' ? '奪三振' : metric.$2 == 'H' ? 'ホールド' : metric.$2 == 'HP' ? 'ホールドポイント' : metric.$2,
        'unit': metric.$3, 'qualified': rateLabel(metric.$2), 'leaders': leaders,
        'comparison_count': candidates.length});
    }
  }
  return result;
}

String rateLabel(String metric) => ['打率', '長打率', '出塁率'].contains(metric)
  ? '規定打席到達者' : metric == '防御率' ? '規定投球回到達者' : '';

List<Map<String, dynamic>> readFirstYearRecords(int year) =>
  buildFirstYearRecords(usageMaps(catalogFile('first-year-records')['players']), year);
