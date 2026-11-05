import 'contract_fa.dart';
import 'roster_contract_status.dart';
import 'strength_usage.dart';
import '../tools/json_utils.dart';

/// Use annual pay for the FA season, never next season's renewal or a contract total.
Map<String, dynamic>? salaryBasedFaRank(Map<String, dynamic> player,
    Map<String, dynamic> team, int year) {
  if (year >= 2029) return null;
  final roster = listMapFromJson(team['roster']);
  final contracts = listMapFromJson(team['contracts']);
  final people = <String, Map<String, dynamic>>{
    for (final person in roster) usagePlayerKey(person): person,
  };
  if (!people.containsKey(usagePlayerKey(player))) return null;
  bool excluded(Map<String, dynamic> person) {
    final nationality = '${person['nationality'] ?? ''}'.trim();
    return person['registration'] == '育成' || person['is_foreign'] == true ||
        person['flg_foreign'] == true || person['move_method'] == '新外国人' ||
        (nationality.isNotEmpty && !['日本', '日本国', 'Japan', 'Japanese', 'JPN', 'JP'].contains(nationality));
  }
  Map<String, dynamic>? annual(Map<String, dynamic> person) {
    final matches = contracts.where((c) => usagePlayerKey(c) == usagePlayerKey(person)).toList();
    final history = [
      ...listMapFromJson(person['salary_history']),
      for (final contract in matches) ...listMapFromJson(contract['salary_history']),
    ].where((s) => usageInt(s['year']) == year && (s['currency'] ?? 'JPY') == 'JPY' &&
      s['projected'] != true && usageInt(s['amount']) > 0).toList();
    final amounts = history.map((s) => usageInt(s['amount'])).toSet();
    return amounts.length == 1 ? history.first : null;
  }
  final target = annual(player);
  if (target == null || excluded(player)) return null;
  final amount = usageInt(target['amount']);
  var higher = 0, tied = 0, missing = 0;
  for (final person in people.values) {
    if (usagePlayerKey(person) == usagePlayerKey(player) || excluded(person)) continue;
    final salary = annual(person);
    if (salary == null) { missing++; continue; }
    final other = usageInt(salary['amount']);
    if (other > amount) higher++;
    if (other == amount) tied++;
  }
  String grade(int position) => position <= 3 ? 'A' : position <= (year >= 2027 ? 8 : 10) ? 'B' : 'C';
  final first = higher + 1, last = higher + tied + missing + 1;
  // Unknown salaries and ties may affect rank without affecting the grade.
  if (grade(first) != grade(last)) return null;
  return {
    'year': year, 'rank': grade(first), 'estimated': true,
    'method': 'team_salary', 'salary_yen': amount,
    'salary_position_min': first, 'salary_position_max': last,
    if (first == last) 'salary_position': first,
    'source_url': target['source_url'],
  };
}

// Current-season estimates, never carried into another salary year.
// Other 2026 estimates are supplied by the sourced acquisition catalogue.
const _rankSupplements = <String, Map<String, dynamic>>{
  '牧原大成': {'year': 2026, 'rank': 'B', 'birth': '1992-10-15'},
  '梅野隆太郎': {'year': 2026, 'rank': 'C', 'birth': '1991-06-17'},
  '藤岡裕大': {'year': 2026, 'rank': 'B', 'birth': '1993-08-08'},
};
const _salarySource = 'https://facounter.net/salary.html';

/// A sourced FA compensation grade, distinct from player ability or FA intent.
/// Prefer same-season salary ordering when its grade is unambiguous.
Map<String, dynamic> candidateFaRank(Map<String, dynamic> player,
    Map<String, dynamic> team, int year) {
  final contract = rosterContract(player, team);
  final estimates = <Map<String, dynamic>>[
    for (final event in contractFaEvents(player, contract, isNpb: true))
      if (usageInt(event['year']) == year &&
          RegExp(r'FAランクは[ＡＢＣABC]ランク').hasMatch('${event['detail']}'))
        {
          'year': year,
          'rank': RegExp(r'FAランクは([ＡＢＣABC])ランク')
              .firstMatch('${event['detail']}')!.group(1),
          'source_url': event['source_url'],
          'estimated': true,
        },
  ];
  final name = '${player['name']}'.replaceAll(RegExp(r'[\s　]'), '');
  final supplement = _rankSupplements[name];
  if (supplement?['year'] == year) {
    estimates.add({...supplement!, 'source_url': _salarySource, 'estimated': true});
  }
  // API-supplied grades must carry both the salary year and their evidence.
  for (final value in [player['fa_rank'], contract?['fa_rank']]) {
    if (value is Map && usageInt(value['year']) == year &&
        ['https', 'http'].contains(Uri.tryParse('${value['source_url']}')?.scheme) &&
        RegExp(r'^[ABCＡＢＣ]$').hasMatch('${value['rank']}')) {
      estimates.add({...Map<String, dynamic>.from(value), 'estimated': value['confirmed'] != true});
    }
  }
  final calculated = salaryBasedFaRank(player, team, year);
  if (calculated != null && !estimates.any((e) => e['confirmed'] == true)) {
    estimates.add(calculated);
  }
  final result = estimates.isEmpty ? <String, dynamic>{'year': year} : {...estimates.last};
  result['rank'] = '${result['rank'] ?? ''}'
      .replaceAll('Ａ', 'A').replaceAll('Ｂ', 'B').replaceAll('Ｃ', 'C');
  final birthValue = player['date_birth'] ??
      (supplement != null && supplement['year'] == year ? supplement['birth'] : null);
  final birth = DateTime.tryParse('${birthValue ?? ''}');
  if (birth != null && year >= 2026) {
    final cutoff = DateTime(year + 1, 4, 1);
    final age = cutoff.year - birth.year -
        (birth.month > 4 || birth.month == 4 && birth.day > 1 ? 1 : 0);
    if (age >= 35) result['age_exempt'] = true;
  }
  return result;
}

List<String> faCompensationNotes(int year) {
  if (year == 2027 || year == 2028) {
    return [
      'Aランク：旧所属球団の日本人選手の年俸上位1〜3位。翌年ドラフト2巡目の指名権、または金銭で補償。',
      'Bランク：同4〜8位。4〜7位は翌年ドラフト3巡目の指名権、または金銭で補償。8位は年俸の60％の金銭のみ。',
      'Cランク：同9位以下。人的・金銭補償なし。',
      '人的補償は廃止。FA行使翌年4月1日時点で35歳以上の選手は、ランクに関係なく補償なし。',
      '国内の他球団へのFA移籍に適用。海外球団への移籍・宣言残留は対象外。推定ランクは正式な確定情報ではありません。',
    ];
  }
  if (year >= 2029) {
    return ['この年度の補償制度は未確認です。2027・2028年オフの制度は2029年オフに再検討されるため、同じ条件とは断定しません。'];
  }
  return [
    'Aランク：旧所属球団の日本人選手の年俸上位1〜3位。人的補償1人＋年俸の50％、または年俸の80％の金銭補償。',
    'Bランク：同4〜10位。人的補償1人＋年俸の40％、または年俸の60％の金銭補償。',
    'Cランク：同11位以下。人的・金銭補償なし。',
    'A・Bの補償方法は旧所属球団が選択。上記金額は初回のFA移籍の場合で、2回目以降は金銭部分が半額。人的補償では28人のプロテクト外などの条件を満たす選手が対象。',
    if (year >= 2026) 'FA行使翌年4月1日時点で35歳以上の選手は、ランクに関係なく補償なし。人的補償の廃止は2027年オフから。',
    '国内の他球団へのFA移籍に適用。海外球団への移籍・宣言残留は対象外。ランクは当該年度の取得済み年俸から算出（外国人・育成選手を除く）。年俸欠損や同額で区分が定まらない場合は出典付きランクを使用。推定ランクは正式な確定情報ではありません。',
  ];
}
