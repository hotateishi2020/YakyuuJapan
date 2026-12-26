import '../logic/transfer_team_name.dart';
import 'package:flutter/material.dart';
import '../logic/record_awards.dart' show recordShortestTeam;
import '../logic/strength_usage.dart' show usagePlayerKey;
import '../logic/roster_contract_status.dart' show rosterContract;
import '../tools/json_utils.dart';
import '../tools/color_parse.dart';
import 'GamesBoard.dart' show mlbTeamAbbrev;

/// Compact transfer details shared by HOME cards and the transfer table.
class TransferInfo extends StatelessWidget {
  const TransferInfo({super.key, required this.row, required this.teams, this.showDescription = true, this.showSalary = true});
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> teams;
  final bool showDescription;
  final bool showSalary;

  @override
  Widget build(BuildContext context) {
    if (row['status'] == '移籍決定') {
      return Text('移籍先：${row['destination_label'] ?? row['destination'] ?? ''}',
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600));
    }
    if (row['status'] != '入団決定') {
      var detail = '${row['detail'] ?? ''}';
      final player = row['player'] is Map ? row['player'] as Map : const {};
      final update = player['contract_update'] is Map ? player['contract_update'] as Map : const {};
      final team = row['team'] is Map ? Map<String, dynamic>.from(row['team'] as Map) : <String, dynamic>{};
      final contract = rosterContract(Map<String, dynamic>.from(player), team);
      final contractYear = int.tryParse('${row['contract_year'] ?? update['contract_year']}');
      int? annualSalary(int? year) {
        if (year == null) return null;
        final amounts = [
          ...listMapFromJson(player['salary_history']),
          ...listMapFromJson(contract?['salary_history']),
        ].where((s) => int.tryParse('${s['year']}') == year &&
          (s['currency'] ?? 'JPY') == 'JPY' && s['projected'] != true)
          .map((s) => int.tryParse('${s['amount']}'))
          .whereType<int>().where((amount) => amount > 0).toSet();
        return amounts.length == 1 ? amounts.single : null;
      }
      final salary = int.tryParse('${update['salary_yen']}') ?? annualSalary(contractYear);
      final previous = int.tryParse('${update['previous_salary_yen']}') ??
          annualSalary(contractYear == null ? null : contractYear - 1);
      if (showSalary && ['契約更改', '残留決定'].contains(row['status']) && salary != null && salary > 0) {
        final difference = previous != null && previous > 0 ? salary - previous : null;
        return Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(color: const Color(0xFFE5DCBC), borderRadius: BorderRadius.circular(3)),
            child: Text(_yen(salary), style: const TextStyle(
              fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF675A3B))),
          ),
          if (difference != null)
            Text('${difference > 0 ? '+' : difference < 0 ? '-' : '±'}${_yen(difference.abs())}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
                color: difference > 0 ? const Color(0xFF00734B) : difference < 0 ? Colors.red : Colors.black54)),
        ]);
      }
      if (!showDescription) return const SizedBox.shrink();
      detail = detail.replaceAll('来季の契約を更改。', '');
      final reports = (row['reports'] as List? ?? []).whereType<Map>();
      for (final label in [update['source_label'], ...reports.map((r) => r['source_label'])]) {
        if (label is String && label.isNotEmpty) detail = detail.replaceAll(label, '');
      }
      detail = detail.split('\n').where((line) =>
          !RegExp(r'^\s*(発表元|報道元|出典|確認日|発表日|報道日|日時)\s*[：:]').hasMatch(line)).join('\n')
        .replaceAll(RegExp(r'https?://\S+'), '')
        .replaceAll(RegExp(r'\b\d{4}[-/]\d{1,2}[-/]\d{1,2}(?:[ T]\d{1,2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:\d{2})?)?'), '')
        .replaceAll(RegExp(r'(?:\d{4}年)?\d{1,2}月\d{1,2}日(?:[（(][月火水木金土日祝・]+[）)])?(?:\s*\d{1,2}時(?:\d{1,2}分)?)?'), '')
        .replaceAll(RegExp(r'\b\d{1,2}:\d{2}(?::\d{2})?\b'), '').trim();
      return Text(detail, style: const TextStyle(fontSize: 11, height: 1.45));
    }
    final player = Map<String, dynamic>.from(row['player'] as Map);
    final raw = player['previous_team'];
    final former = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final name = transferFormerTeamName(player);
    if (name.isEmpty || name == '前所属未確認') return const SizedBox.shrink();
    final known = teams.where((t) => [t['name_team'], t['name_team_full'], t['name_short']]
        .whereType<String>().any((n) => n == name)).firstOrNull;
    final canonical = recordShortestTeam({'team': name});
    final label = [former['name_shortest'], known?['name_shortest'],
        canonical != name ? canonical : mlbTeamAbbrev(name), former['label'], name]
        .whereType<String>().map(transferTeamName).where((s) => s.isNotEmpty).first;
    final color = parseColorNameOrNull('${former['color_back'] ?? known?['color_back']}') ?? Colors.blueGrey;
    final font = parseColorNameOrNull('${former['color_font'] ?? known?['color_font']}') ??
        (color.computeLuminance() > .45 ? Colors.black : Colors.white);
    return Semantics(label: '移籍前の球団：$name', child: Container(
      key: ValueKey('transfer-previous-team-${usagePlayerKey(player)}'),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: font)),
    ));
  }
}

String _yen(int amount) {
  final oku = amount ~/ 100000000;
  final man = amount % 100000000 ~/ 10000;
  final yen = amount % 10000;
  return '${oku > 0 ? '$oku億' : ''}${man > 0 ? '$man万' : ''}${yen > 0 || amount == 0 ? yen : ''}円';
}
