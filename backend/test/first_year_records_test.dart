import 'dart:convert';
import 'dart:io';
import 'package:test/test.dart';
import '../app/FirstYearRecords.dart';
import '../app/StrengthUsage.dart';

Map<String, dynamic> person(String name, int entryYear, String cohort,
    List<Map<String, dynamic>> seasons, {bool qualified = true}) => {
  'name': name, 'player_key': 'npb:$name', 'entry_year': entryYear,
  'cohort': cohort, 'qualified_b': qualified, 'qualified_p': qualified,
  'seasons': seasons,
};
Map<String, dynamic> season(int year, String type, Map<String, dynamic> stats) =>
  {'year': year, 'type': type, 'team': '球団', 'stats': stats};

void main() {
  test('pitching nested innings tables and blank columns preserve alignment', () {
    final profile = parseFirstYearProfile('''
      <li id="pc_v_name">検証選手<span>別名</span></li>
      <section id="pc_bio"><table><tr><th>経歴</th><td>高校 - 大学</td></tr></table></section>
      <table id="tablefix_p"><thead><tr>
        <th>年度</th><th>所属球団</th><th>登板</th><th>セーブ</th><th>H</th><th>投球回</th><th>三振</th><th>防御率</th>
      </tr></thead><tbody><tr class="registerStats">
        <td>1956</td><td>球団</td><td>61</td><td></td><td></td>
        <td><table><tbody><tr><th>262</th><td>.1</td></tr></tbody></table></td><td>182</td><td>1.06</td>
      </tr><tr><td></td><td>通算</td><td>800</td><td></td><td></td><td>3000</td><td>2000</td><td>2.00</td></tr></tbody></table>
    ''', 'https://npb.jp/bis/players/12345678.html');
    final rows = usageMaps(profile['seasons']);
    expect(rows, hasLength(1));
    final stats = usageMap(rows.single['stats']);
    expect(stats['セーブ'], isNull);
    expect(stats['H'], isNull);
    expect(stats['投球回'], '262.1');
    expect(stats['三振'], '182');
    expect(profile['name'], '検証選手');
    expect(firstYearInningOuts(stats['投球回']), 787);
    expect(firstYearInningOuts('329 .2'), 989);
    expect(firstYearInningOuts('329.3'), isNull);
  });

  test('direct school graduates exclude company, independent and dropout paths', () {
    expect(firstYearCohort('PL学園高'), 'high_school');
    expect(firstYearCohort('高校 - 大学'), 'university');
    expect(firstYearCohort('高校 - 大学 - トヨタ自動車'), isNull);
    expect(firstYearCohort('高校 - 大学中退'), isNull);
    expect(firstYearCohort('高校 - 独立リーグ'), isNull);
    expect(firstYearCohort('旧制中'), isNull);
  });

  test('first entry season, historical cutoff, ties and missing rates are distinct', () {
    final players = [
      person('初年度', 2000, 'high_school', [season(2000, 'b', {'本塁打': '3', '打率': '.300'})]),
      person('同値', 2001, 'high_school', [season(2001, 'b', {'本塁打': '3', '打率': '.300'})]),
      person('後年デビュー', 2000, 'high_school', [season(2002, 'b', {'本塁打': '30', '打率': '.400'})]),
      person('未来', 2027, 'high_school', [season(2027, 'b', {'本塁打': '50', '打率': '.500'})]),
      person('規定未達', 2026, 'high_school', [season(2026, 'b', {'打率': '1.000'})], qualified: false),
      person('不明', 2026, 'high_school', [season(2026, 'p', {'防御率': null, 'セーブ': null})]),
      person('実測0', 2026, 'high_school', [season(2026, 'p', {'防御率': '0.00'})]),
    ];
    final rows = buildFirstYearRecords(players, 2026).where((r) => r['cohort'] == 'high_school').toList();
    List<Map<String, dynamic>> leaders(String label) => usageMaps(rows.singleWhere((r) => r['label'] == label)['leaders']);
    expect(leaders('本塁打').map((p) => p['name']), ['初年度', '同値']);
    expect(leaders('打率').map((p) => p['name']), ['初年度', '同値']);
    expect(leaders('防御率').single['name'], '実測0');
    expect(leaders('セーブ'), isEmpty);
    final past = buildFirstYearRecords(players, 2000);
    expect(usageMaps(past.firstWhere((r) => r['cohort'] == 'high_school' && r['label'] == '本塁打')['leaders']), hasLength(1));
  });

  test('verified catalogue contains official historical and current record holders', () {
    final catalogue = jsonDecode(File('data/first-year-records.json').readAsStringSync()) as Map;
    final rows = buildFirstYearRecords(usageMaps(catalogue['players']), 2026);
    List<Map<String, dynamic>> leaders(String cohort, String label) =>
      usageMaps(rows.singleWhere((r) => r['cohort'] == cohort && r['label'] == label)['leaders']);
    expect(rows, hasLength(54));
    expect(rows.every((r) => usageMaps(r['leaders']).isNotEmpty), true);
    expect(leaders('high_school', '本塁打').single['display'], '31');
    expect(leaders('high_school', '安打').single['display'], '146');
    expect(leaders('high_school', '三塁打'), hasLength(3));
    expect(leaders('high_school', '防御率').single['display'], '1.06');
    expect(leaders('high_school', '投球回').single['display'], '329 2/3');
    expect(leaders('university', '安打').single['display'], '180');
    expect(leaders('university', '死球').map((p) => p['display']), ['13', '13']);
    expect(leaders('university', '犠打').single['display'], '27');
    expect(leaders('university', 'セーブ').map((p) => p['year']), [2015, 2022]);
    expect(leaders('university', '完封勝'), hasLength(2));
    expect(rows.expand((r) => usageMaps(r['leaders'])).every((p) =>
      '${p['source_url']}'.startsWith('https://npb.jp/bis/players/')), true);
  });
}
