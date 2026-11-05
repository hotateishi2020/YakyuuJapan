/// Annual salary comparisons only. Contract totals, projected continuation and
/// team payroll shares must never stand in for an individual's annual salary.
library;

List<Map<String, dynamic>> _maps(dynamic value) => value is List ? value.whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList() : [];
int _int(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _name(dynamic value) => '${value ?? ''}'.replaceAll(RegExp(r'[\s　・･.]'), '').replaceAll('髙', '高').replaceAll('﨑', '崎');
String _key(Map<String, dynamic> player) => '${player['player_key'] ?? player['source_player_id'] ?? _name(player['name'])}';
bool _source(dynamic value) => ['http', 'https'].contains(Uri.tryParse('${value ?? ''}')?.scheme);

int salaryComparisonYear(List<Map<String, dynamic>> teams, int season, DateTime today) {
  final ends = teams.map((t) => DateTime.tryParse('${t['season_end'] ?? ''}')).whereType<DateTime>();
  return ends.any((end) => end.year == season && DateTime(today.year, today.month, today.day).isAfter(DateTime(end.year, end.month, end.day))) ? season + 1 : season;
}

int? _yen(Map<String, dynamic> salary) {
  final amount = _int(salary['amount']);
  if (amount <= 0 || salary['projected'] == true || !_source(salary['source_url'])) return null;
  if ((salary['currency'] ?? 'JPY') == 'JPY') return amount;
  if (salary['currency'] != 'USD') return null;
  final rate = num.tryParse('${salary['usd_jpy_rate']}');
  if (rate == null || !rate.isFinite || rate <= 0 || !_source(salary['exchange_source']) || DateTime.tryParse('${salary['signed_date']}') == null) {
    return null;
  }
  return (amount * rate).round();
}

Map<String, dynamic>? _annual(List<Map<String, dynamic>> history, int year) {
  final rows = history.where((s) => _int(s['year']) == year && _yen(s) != null).toList();
  if (rows.isEmpty) return null;
  final amounts = rows.map(_yen).toSet();
  if (amounts.length == 1) return {...rows.first, 'yen': amounts.single};
  // Conflicting undated imports are not silently resolved by input order.
  final dated = rows.where((s) => DateTime.tryParse('${s['reported_at'] ?? s['signed_date'] ?? ''}') != null).toList()..sort((a, b) => '${b['reported_at'] ?? b['signed_date']}'.compareTo('${a['reported_at'] ?? a['signed_date']}'));
  if (dated.isEmpty) return null;
  final latestDate = dated.first['reported_at'] ?? dated.first['signed_date'];
  final latest = dated.where((s) => (s['reported_at'] ?? s['signed_date']) == latestDate).toList();
  return latest.map(_yen).toSet().length == 1 ? {...latest.first, 'yen': _yen(latest.first)} : null;
}

/// Four league/role groups, shared by HOME and the offline payload verifier.
List<Map<String, dynamic>> salaryChangeGroups(List<Map<String, dynamic>> teams, int contractYear, {required bool increase}) {
  final npb = teams.where((t) => [1, 2].contains(_int(t['id_league'])) && t['org'] != 'mlb').toList();
  final people = <String, Map<String, dynamic>>{};
  final nameKeys = <String, Set<String>>{};
  for (final team in npb) {
    for (final player in [..._maps(team['roster']), ..._maps(team['transfer_news_candidates'])]) {
      if (player['departure_confirmed'] == true) continue;
      final key = _key(player);
      final existing = people[key];
      if (existing != null && existing['team']['id_team'] != team['id_team']) {
        existing['ambiguous_team'] = true;
        continue;
      }
      people[key] = {'player': player, 'team': team, if (existing?['ambiguous_team'] == true) 'ambiguous_team': true};
      nameKeys.putIfAbsent(_name(player['name']), () => {}).add(key);
    }
  }
  final histories = <String, List<Map<String, dynamic>>>{};
  for (final team in npb) {
    for (final contract in _maps(team['contracts'])) {
      var key = _key(contract);
      if (!people.containsKey(key)) {
        final matches = nameKeys[_name(contract['name'])];
        if (matches?.length != 1) continue;
        key = matches!.single;
        // Two different official IDs with the same name are different people.
        if (RegExp(r'^npb:\d+$').hasMatch(_key(contract)) && RegExp(r'^npb:\d+$').hasMatch(key)) {
          continue;
        }
      }
      histories.putIfAbsent(key, () => []).addAll(_maps(contract['salary_history']));
    }
  }
  final rows = <Map<String, dynamic>>[];
  for (final entry in people.entries) {
    final person = entry.value;
    if (person['ambiguous_team'] == true) continue;
    final player = person['player'] as Map<String, dynamic>, team = person['team'] as Map<String, dynamic>;
    final position = ['position_group', 'txt_position', 'position'].map((field) => '${player[field] ?? ''}').firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final pitcher = position == '投手' || position == 'P';
    if (!pitcher && !RegExp(r'捕手|内野手|外野手|指名打者|野手|^(?:C|1B|2B|3B|SS|OF|LF|CF|RF|DH)$').hasMatch(position)) continue;
    final history = [...?histories[entry.key], ..._maps(player['salary_history'])];
    final update = player['contract_update'];
    if (update is Map && ['renewed', 'retained', 'confirmed'].contains(update['state']) && _int(update['contract_year']) == contractYear && _source(update['source_url'])) {
      for (final item in [('salary_yen', contractYear), ('previous_salary_yen', contractYear - 1)]) {
        if (_int(update[item.$1]) > 0) {
          history.add({
            'year': item.$2,
            'amount': update[item.$1],
            'currency': 'JPY',
            'source_url': update['source_url'],
            'reported_at': update['reported_at'],
            'estimated': true,
          });
        }
      }
    }
    final before = _annual(history, contractYear - 1), after = _annual(history, contractYear);
    if (before == null || after == null) continue;
    final difference = _int(after['yen']) - _int(before['yen']);
    if (increase ? difference <= 0 : difference >= 0) continue;
    rows.add({
      ...player,
      'name_player': player['name'],
      'name_full': player['name'],
      'id_team': team['id_team'],
      'id_league': team['id_league'],
      'name_team': team['name_shortest'] ?? team['name_short'] ?? team['name_team'],
      'color_back': team['color_back'],
      'color_font': team['color_font'],
      'txt_position': position,
      'flg_pitcher': pitcher,
      'batting': !pitcher,
      'contract_year': contractYear,
      'previous_salary_yen': before['yen'],
      'salary_yen': after['yen'],
      'difference_yen': difference,
      'estimated': before['estimated'] != false || after['estimated'] != false,
      'converted': before['currency'] == 'USD' || after['currency'] == 'USD',
    });
  }
  return [
    for (final league in [1, 2])
      for (final batting in [false, true])
        (() {
          final group = rows.where((r) => _int(r['id_league']) == league && r['batting'] == batting).toList()
            ..sort((a, b) {
              final difference = _int(b['difference_yen']).abs().compareTo(_int(a['difference_yen']).abs());
              return difference != 0 ? difference : _name(a['name_player']).compareTo(_name(b['name_player']));
            });
          var rank = 0;
          for (var i = 0; i < group.length; i++) {
            if (i == 0 || group[i]['difference_yen'] != group[i - 1]['difference_yen']) rank = i + 1;
            group[i]['int_rank'] = rank;
          }
          return {'id_league': league, 'batting': batting, 'label': '${league == 1 ? 'セ' : 'パ'}・リーグ ${batting ? '野手' : '投手'}', 'rows': group};
        })()
  ];
}
