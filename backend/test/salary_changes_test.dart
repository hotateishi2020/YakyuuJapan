import 'package:test/test.dart';
import 'package:koko_shared/salary_changes.dart';
import '../app/TransferSalary.dart';
import '../app/TransferResearch.dart';
import '../app/TransferNews.dart';

Map<String, dynamic> pay(int year, int amount, {String source = 'https://example.com/salary'}) =>
  {'year': year, 'amount': amount, 'currency': 'JPY', 'source_url': source};
Map<String, dynamic> player(String name, {String position = '投手'}) =>
  {'name': name, 'player_key': 'npb:$name', 'position_group': position};
Map<String, dynamic> team(int id, int league, List<Map<String, dynamic>> roster,
    List<Map<String, dynamic>> contracts) => {
  'id_team': id, 'id_league': league, 'name_team': league == 1 ? '阪神' : '楽天',
  'name_shortest': league == 1 ? '神' : '楽', 'roster': roster, 'contracts': contracts,
};
Map<String, dynamic> contract(String name, List<Map<String, dynamic>> history) =>
  {'name': name, 'player_key': 'npb:$name', 'salary_history': history};
List<Map<String, dynamic>> rows(List<Map<String, dynamic>> groups) =>
  groups.expand((g) => (g['rows'] as List).cast<Map<String, dynamic>>()).toList();

void main() {
  test('four league/role groups rank increases and decreases by absolute amount with ties', () {
    final teams = [team(1, 1, [player('甲'), player('乙'), player('丙'), player('野手', position: '外野手')], [
      for (final item in [('甲', 300), ('乙', 300), ('丙', 200), ('野手', 20)])
        contract(item.$1, [pay(2026, 1000), pay(2027, 1000 + item.$2)]),
    ]), team(2, 2, [player('減俸投手'), player('減俸野手', position: '捕手')], [
      contract('減俸投手', [pay(2026, 1000), pay(2027, 400)]),
      contract('減俸野手', [pay(2026, 1000), pay(2027, 800)]),
    ])];
    final up = salaryChangeGroups(teams, 2027, increase: true);
    expect(up, hasLength(4));
    expect(up.map((g) => g['label']), ['セ・リーグ 投手', 'セ・リーグ 野手', 'パ・リーグ 投手', 'パ・リーグ 野手']);
    expect((up.first['rows'] as List).map((r) => r['int_rank']), [1, 1, 3]);
    expect(rows(up).map((r) => r['name_player']), ['乙', '甲', '丙', '野手']);
    final down = rows(salaryChangeGroups(teams, 2027, increase: false));
    expect(down.map((r) => r['difference_yen']), [-600, -200]);
  });

  test('traded player compares prior club salary once in the new league; payroll shares are not annual pay', () {
    final p = player('移籍');
    final teams = [
      team(1, 1, [{...p, 'departure_confirmed': true}], [contract('移籍', [pay(2026, 10000000)])]),
      team(2, 2, [p], [contract('移籍', [{...pay(2027, 30000000), 'team_shares': [
        {'team': '阪神', 'amount': 20000000}, {'team': '楽天', 'amount': 10000000},
      ]}])]),
    ];
    final ranked = rows(salaryChangeGroups(teams, 2027, increase: true));
    expect(ranked, hasLength(1));
    expect(ranked.single['id_league'], 2);
    expect(ranked.single['difference_yen'], 20000000);
  });

  test('missing, projected, total-only, unsourced, unchanged and mismatched years never become rankings', () {
    final roster = [for (final name in ['missing', 'projection', 'total', 'no-source', 'unchanged', 'wrong-year', 'conflicting', 'unknown-role'])
      player(name, position: name == 'unknown-role' ? '' : '投手')];
    final contracts = [
      contract('missing', [pay(2027, 200)]),
      contract('projection', [pay(2026, 100), {...pay(2027, 200), 'projected': true}]),
      {...contract('total', [pay(2026, 100)]), 'periods': [{'start_year': 2027, 'end_year': 2029, 'amount': 900}]},
      contract('no-source', [pay(2026, 100), pay(2027, 200, source: '')]),
      contract('unchanged', [pay(2026, 100), pay(2027, 100)]),
      contract('wrong-year', [pay(2025, 100), pay(2027, 200)]),
      contract('conflicting', [pay(2026, 100), pay(2027, 200), pay(2027, 300)]),
      contract('unknown-role', [pay(2026, 100), pay(2027, 200)]),
    ];
    expect(rows(salaryChangeGroups([team(1, 1, roster, contracts)], 2027, increase: true)), isEmpty);
  });

  test('API renewal and confirmed transfer salaries flow into ranked rows without fabricating history', () {
    final teams = [team(1, 1, [player('更改選手')], [])];
    final event = <String, dynamic>{'name': '更改選手', 'team': '阪神', 'position': '投手',
      'season': 2026, 'date': '2026-11-01', 'state': 'renewed', 'type': 'contract',
      'contract_year': 2027, 'salary_yen': 30000000, 'previous_salary_yen': 10000000,
      'source_url': 'https://www.nikkansports.com/baseball/news/test.html',
      'source_kind': 'news', 'evidence': '阪神の更改選手は来季の契約更改で2000万円増の年俸3000万円でサインした。'};
    expect(validateTransferNews(event, DateTime.utc(2026, 11, 2), '<p>2026年11月1日 ${event['evidence']}</p>'), isNull);
    TransferNews.apply(teams, [event], 2026);
    expect(rows(salaryChangeGroups(teams, 2027, increase: true)).single['difference_yen'], 20000000);
    expect(teams.single['contracts'], isEmpty);
    final moved = [team(1, 1, [player('移籍選手')], []), team(2, 2, [], [])];
    TransferNews.apply(moved, [{...event, 'name': '移籍選手', 'state': 'confirmed', 'type': 'fa', 'destination': '楽天'}], 2026);
    final ranked = rows(salaryChangeGroups(moved, 2027, increase: true));
    expect(ranked, hasLength(1));
    expect(ranked.single['id_league'], 2);
  });

  test('financial extraction rejects contract totals, signing bonuses, wrong prior amounts and speculation', () {
    final e = {'state': 'renewed', 'contract_year': 2027, 'salary_yen': 40000000, 'previous_salary_yen': 30000000};
    expect(validateTransferSalary(e, '今季年俸3000万円から1000万円増の年俸4000万円で更改した。'), isNull);
    expect(validateTransferSalary(e, '年俸４０００万円。今季の年俸３０００万円。'), isNull);
    expect(validateTransferSalary({...e, 'salary_yen': 120000000}, '3年総額1億2000万円で合意。'), 'annual_salary_not_supported');
    expect(validateTransferSalary({...e, 'salary_yen': 40000000}, '契約金4000万円で合意。'), 'annual_salary_not_supported');
    expect(validateTransferSalary({...e, 'previous_salary_yen': 20000000}, '今季年俸3000万円から年俸4000万円に更改。'), 'previous_salary_not_supported');
    expect(validateTransferSalary({...e, 'state': 'considering'}, '年俸4000万円を提示予定。'), 'invalid_annual_salary');
    expect(validateTransferSalary({...e, 'contract_year': null}, '年俸4000万円。'), 'invalid_annual_salary');
  });

  test('offseason defaults to next contract season only after the confirmed season end', () {
    final teams = [{'season_end': '2026-10-28'}];
    expect(salaryComparisonYear(teams, 2026, DateTime(2026, 10, 28)), 2026);
    expect(salaryComparisonYear(teams, 2026, DateTime(2026, 11, 4)), 2027);
    expect(salaryComparisonYear([], 2026, DateTime(2026, 11, 4)), 2026);
  });

  test('USD salary requires a sourced signing-date conversion; duplicate annual rows do not inflate pay', () {
    Map<String, dynamic> dollar(int year, int amount, {bool converted = true}) => {
      ...pay(year, amount), 'currency': 'USD',
      if (converted) ...{'usd_jpy_rate': 150, 'signed_date': '${year - 1}-12-01',
        'exchange_source': 'https://www.ecb.europa.eu/rates'},
    };
    final teams = [team(1, 1, [player('換算済'), player('未換算'), player('重複')], [
      contract('換算済', [dollar(2026, 100000), pay(2027, 30000000)]),
      contract('未換算', [dollar(2026, 100000, converted: false), pay(2027, 30000000)]),
      contract('重複', [pay(2026, 10000000), pay(2026, 10000000), pay(2027, 20000000)]),
    ])];
    final ranked = rows(salaryChangeGroups(teams, 2027, increase: true));
    expect(ranked.map((r) => r['name_player']), ['換算済', '重複']);
    expect(ranked.map((r) => r['difference_yen']), [15000000, 10000000]);
  });

  test('current offseason seed amounts are distinguished from last offseason', () {
    final updates = TransferNews.seeds(2026).where((e) => e['salary_yen'] != null).toList();
    expect(updates.length, greaterThanOrEqualTo(8));
    expect(updates.every((e) => e['contract_year'] == 2027 && e['state'] == 'renewed'), true);
    final win = updates.singleWhere((e) => e['name'] == '中川虎大');
    expect((win['salary_yen'] as int) - (win['previous_salary_yen'] as int), 27000000);
  });
}
