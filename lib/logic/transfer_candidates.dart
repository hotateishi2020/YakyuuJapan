import 'package:koko_shared/npb_contract_updates.dart';
import '../data/npb_registration_status.dart';
import '../data/npb_transfer_reports.dart';
import '../data/npb_fa_holders.dart';
import '../data/npb_retirement_announcements.dart';
import '../tools/json_utils.dart';
import 'contract_fa.dart';
import 'fa_rank.dart';
import 'roster_contract_status.dart';
import 'strength_usage.dart';
import 'roster_transfer_status.dart';

bool _retiring(
    Map<String, dynamic> player, Map<String, dynamic> team, int year) {
  final retirementYear = usageInt(player['retirement_year']);
  if ((player['retirement_confirmed'] == true ||
          player['retirement_announced'] == true) &&
      (retirementYear == 0 || retirementYear <= year)) {
    return true;
  }
  if (usageInt(player['move_status_year']) == year &&
      const {'引退', '現役引退', '引退表明', '引退予定', '今季限りで引退'}
          .contains(player['move_status'])) {
    return true;
  }
  return npbRetirementAnnouncements.any((announcement) =>
      usageInt(announcement['year']) <= year &&
      (announcement['player_key'] == usagePlayerKey(player) ||
          (usageInt(team['id_team']) == announcement['team_id'] &&
              '${player['name']}'.replaceAll(RegExp(r'[\s　]'), '') ==
                  '${announcement['name']}'.replaceAll(RegExp(r'[\s　]'), ''))));
}

enum TransferSort { attention, team }

bool _upcomingContract(Map<String, dynamic> player, Map<String, dynamic> team, int year,
    {required int contractYear, required DateTime? announced}) {
  if (contractYear == year + 1) return true;
  final period = player['arrival_period'];
  if (period == '昨オフ' || period == '今季') return false;
  if (announced == null || announced.year != year) return false;
  final end = DateTime.tryParse('${team['season_end'] ?? ''}');
  // Do not infer the offseason from an October date while games may remain.
  if (end != null && end.year == year) return announced.isAfter(end);
  return period == '今オフ';
}

List<Map<String, dynamic>> transferCandidates(
    List<Map<String, dynamic>> teams, int year, {TransferSort sort = TransferSort.attention,
    bool includeContractUpdates = false}) {
  final result = <Map<String, dynamic>>[];
  for (final team in teams.where(npbContractTeam)) {
    final seen = <String>{};
    for (final player in [...listMapFromJson(team['roster']), ...listMapFromJson(team['transfer_news_candidates'])]) {
      if (!seen.add(usagePlayerKey(player)) ||
          _retiring(player, team, year)) {
        continue;
      }
      final status = usageInt(player['move_status_year']) == year
          ? player['move_status']
          : null;
      var update = player['contract_update'] is Map
          ? Map<String, dynamic>.from(player['contract_update'] as Map)
          : <String, dynamic>{};
      final correction = npbContractCorrection('${player['name'] ?? ''}',
          '${team['name_team'] ?? team['name_team_full'] ?? ''}', year);
      final latestDate = [
        if (usageInt(update['year']) == year &&
            ['retained', 'renewed', 'confirmed'].contains(update['state']))
          '${update['reported_at'] ?? ''}',
        if (['FA残留', '残留決定', '契約更改'].contains(status))
          '${player['status_as_of'] ?? ''}',
        '',
      ]..sort();
      if (correction != null && '${correction['date']}'.compareTo(latestDate.last) >= 0) {
        if (correction['state'] == 'confirmed') {
          result.add({
            'player': player, 'team': team, 'reported': true, 'attention': 3,
            'status': '移籍決定', 'contract': '移籍決定', 'labels': ['海外FA'],
            'destination': correction['destination'],
            'destination_label': correction['destination_label'],
            'detail': correction['detail'], 'reported_at': correction['date'],
            'sources': [correction['source_url']],
          });
          continue;
        }
        update = {...correction, 'year': year, 'reported_at': correction['date']};
      }
      if (player['departure_confirmed'] == true) continue;
      if (usageInt(update['year']) == year && update['state'] == 'negotiating' &&
          '${update['source_url'] ?? ''}'.isNotEmpty) {
        result.add({
          'player': player, 'team': team, 'reported': true, 'attention': 3,
          'negotiating': true, 'status': update['state_label'] ?? '契約更改交渉中',
          'contract': '未締結', 'labels': ['契約更改'],
          'detail': update['detail'], 'reported_at': update['reported_at'],
          'sources': [update['source_url']],
        });
        continue;
      }
      final hasUpdate = usageInt(update['year']) == year &&
          ['retained', 'renewed'].contains(update['state']) &&
          '${update['source_url'] ?? ''}'.isNotEmpty;
      final settled = hasUpdate || ['FA残留', '残留決定', '契約更改'].contains(status);
      if (settled) {
        final source = hasUpdate ? '${update['source_url']}' : '${player['status_source'] ?? ''}';
        final renewed = hasUpdate ? update['state'] == 'renewed' : status == '契約更改';
        final announced = DateTime.tryParse('${hasUpdate ? update['reported_at'] : player['status_as_of']}');
        if (renewed && !_upcomingContract({}, team, year,
            contractYear: usageInt(update['contract_year']), announced: announced)) {
          continue;
        }
        if (includeContractUpdates && source.isNotEmpty) {
          result.add({
            'player': player, 'team': team, 'reported': false, 'attention': 3,
            'attention_reason': renewed ? '契約更改を確認' : '残留を確認',
            'status': renewed ? '契約更改' : '残留決定',
            'contract_year': year + 1,
            'labels': <String>[],
            'contract': renewed ? '契約更改' : '残留決定',
            'detail': hasUpdate ? '${update['detail'] ?? ''}' : renewed ? '契約更改の発表を確認。' : '残留の発表を確認。',
            'reported_at': hasUpdate ? update['reported_at'] : player['status_as_of'],
            'sources': [source],
          });
        }
        continue;
      }
      final method = '${player['move_method'] ?? ''}';
      final draftType = '${player['arrival_draft_type'] ?? ''}';
      final activeDraft = method.contains('現役ドラフト') || draftType.contains('現役');
      final rookieDraft = !activeDraft &&
          (method.contains('ドラフト') || draftType.isNotEmpty ||
              usageInt(player['arrival_draft_rank']) > 0);
      if (rookieDraft) continue;
      final arrivalYear = usageInt(player['arrival_year']);
      final announced = DateTime.tryParse('${player['arrival_as_of'] ?? player['move_method_as_of'] ?? player['status_as_of'] ?? ''}');
      final newArrival = player['new_arrival'] == true &&
          rosterTransferBlock(player, team, year) == 0 &&
          (arrivalYear == year || arrivalYear == year + 1) &&
          _upcomingContract(player, team, year, contractYear: arrivalYear, announced: announced) &&
          (announced != null ? announced.year == year :
              arrivalYear == year || usageInt(player['move_method_year']) == year);
      if (newArrival) {
        final previous = player['previous_team'];
        final previousName = previous is Map
            ? '${previous['name'] ?? previous['label'] ?? ''}'
            : '${player['previous_team_name'] ?? previous ?? ''}';
        final sources = <String>{
          for (final key in ['status_source', 'arrival_source', 'move_method_source'])
            if ('${player[key] ?? ''}'.isNotEmpty) '${player[key]}',
        };
        result.add({
          'player': player, 'team': team,
          'labels': [method.isEmpty ? '新加入' : method],
          'reported': false, 'attention': 3,
          'attention_reason': '入団・移籍決定',
          'contract': '入団決定', 'status': '入団決定',
          'detail': [
            if (arrivalYear == year + 1) '${year + 1}シーズンから加入予定',
            if (previousName.isNotEmpty && previousName != '前所属未確認') '$previousName → ${team['name_team']}',
            if (announced != null) '${announced.toIso8601String().substring(0,10)} 発表',
          ].join('\n'),
          'sources': sources.toList(),
        });
        continue;
      }
      if ((usageInt(player['move_method_year']) == year &&
              player['move_method'] == 'FA移籍')) {
        continue;
      }
      final contract = rosterContract(player, team);
      final end = rosterContractEnd(player, contract, year);
      String normalized(dynamic value) =>
          '$value'.replaceAll(RegExp(r'[\s　]'), '').replaceAll('髙', '高');
      final reports = [
        ...npbTransferReports
            .where((e) => e['player_key'] == usagePlayerKey(player)),
        ...npbPostingReports
            .where((e) => normalized(e['name']) == normalized(player['name']))
            .map((e) => {...e, 'type': 'posting'}),
        ...listMapFromJson(player['posting_reports'])
            .map((e) => {...e, 'type': 'posting'}),
        ...listMapFromJson(contract?['posting_reports'])
            .map((e) => {...e, 'type': 'posting'}),
        ...listMapFromJson(player['transfer_reports']),
      ]
          .where((e) =>
              usageInt(e['year']) == year &&
              e['status'] == 'rumored' &&
              '${e['source_url'] ?? ''}'.isNotEmpty)
          .toList();
      // An unknown contract term stays explicitly unknown, never "expired".
      final eligibility = rosterContractLabels(
              {...player, if (end == null) 'contract_end_year': year},
              team,
              year)
          .where((label) => label == '国内FA' || label == '海外FA')
          .toSet();
      final faDeclared = ['FA宣言（移籍先未定）', 'FA宣言・移籍先未定', 'FA宣言', 'FA権行使'].contains(status) ||
          reports.any((report) => report['state'] == 'declared' ||
            '${report['state_label'] ?? ''}'.replaceAll('・移籍先未定', '') == 'FA宣言');
      if (status == 'ポスティング容認') eligibility.add('ポスティング容認');
      for (final report in reports) {
        switch (report['type']) {
          case 'posting':
            eligibility.add('ポスティング？');
          case 'international':
            eligibility.remove('国内FA');
            eligibility.add('海外FA');
          case 'domestic':
            if (!eligibility.contains('海外FA')) eligibility.add('国内FA');
        }
      }
      if (eligibility.isEmpty) {
        if (reports.isEmpty && !faDeclared) continue;
        if (!faDeclared) eligibility.add('移籍報道');
      }
      final sources = <String>{
        for (final r in reports) '${r['source_url']}',
        for (final e in contractFaEvents(player, contract, isNpb: true))
          if (usageInt(e['year']) == year && e['projected'] != true)
            '${e['source_url']}',
        for (final e in npbFaHolders)
          if (e['player_key'] == usagePlayerKey(player) &&
              usageInt(e['year']) >= year - 1 &&
              usageInt(e['year']) <= year)
            '${e['source_url']}',
        if (player['status_source'] != null) '${player['status_source']}',
      };
      final reportLabel = reports.map((r) => '${r['state_label'] ?? ''}'.replaceAll('・移籍先未定', ''))
          .where((s) => s.isNotEmpty && s != '動画内の考察').lastOrNull;
      final nextSalaryKnown = [
        ...listMapFromJson(player['salary_history']),
        ...listMapFromJson(contract?['salary_history']),
      ].any((salary) => usageInt(salary['year']) == year + 1 &&
        salary['projected'] != true && usageInt(salary['amount']) > 0);
      final negotiating = end == year && !nextSalaryKnown && !faDeclared &&
          status != 'ポスティング容認';
      result.add({
        'player': player,
        'team': team,
        'labels': eligibility.toList(),
        if (eligibility.any((label) => label.contains('FA')))
          'fa_rank': candidateFaRank(player, team, year),
        'reported': reports.isNotEmpty,
        'negotiating': negotiating,
        'reports': reports,
        'attention': status == 'ポスティング容認' || faDeclared
            ? 3 : reports.isNotEmpty ? 2 : 1,
        'attention_reason': status == 'ポスティング容認' || faDeclared
            ? 'FA宣言・ポスティング容認' : reports.isNotEmpty ? '' : '権利保有・行使未確認',
        'contract': end == null
            ? '契約期限未確認'
            : end == year
                ? '$year年まで'
                : '$end年まで',
        'status': status == 'ポスティング容認' ? 'ポスティング容認・契約成立未確認'
            : faDeclared ? 'FA宣言'
            : reportLabel ?? (negotiating ? '交渉中' : reports.isNotEmpty ? '' : '権利保有・行使未確認'),
        'detail': status == 'ポスティング容認' ? '球団の公式発表により容認を確認。移籍先との契約成立は別途確認します。' : reports.isNotEmpty
            ? reports
                .map((e) => e['detail'] ?? '移籍の可能性に関する報道。')
                .toSet()
                .join('\n')
            : 'FA権保有状況から掲載。権利行使・移籍の意思を示したものではありません。',
        'sources': sources.where((s) => s.isNotEmpty).toList(),
      });
    }
  }
  result.sort((a, b) {
    final attention = usageInt(b['attention']).compareTo(usageInt(a['attention']));
    final team = usageInt(a['team']['id_team']).compareTo(usageInt(b['team']['id_team']));
    final primary = sort == TransferSort.attention ? attention : team;
    if (primary != 0) return primary;
    final secondary = sort == TransferSort.attention ? team : attention;
    if (secondary != 0) return secondary;
    return '${a['player']['name']}'.compareTo('${b['player']['name']}');
  });
  return result;
}
