import 'package:flutter/material.dart';
import '../tools/json_utils.dart';
import 'player_detail_dialog.dart';

class FirstYearRecordsBoard extends StatelessWidget {
  const FirstYearRecordsBoard({super.key, required this.records, required this.cohort});
  final List<Map<String, dynamic>> records;
  final String cohort;

  @override
  Widget build(BuildContext context) {
    final rows = records.where((r) => r['cohort'] == cohort).toList();
    const ink = Color(0xff243449);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 4), child: Text(
        '1950年以降の一軍公式戦・高校／大学から直接入団した初年度（育成入団年を含む）。社会人・独立リーグ経由、学校中退は対象外。旧制中学出身は高卒に含めません。',
        style: TextStyle(fontSize: 11, color: Colors.black54))),
      Expanded(child: rows.isEmpty ? const Center(child: Text('1年目記録は未取得です')) :
        SingleChildScrollView(scrollDirection: Axis.horizontal,
          child: SingleChildScrollView(child: DataTable(
            key: ValueKey('first-year-records-$cohort'),
            columnSpacing: 20, horizontalMargin: 12,
            headingRowHeight: 38, dataRowMinHeight: 42, dataRowMaxHeight: double.infinity,
            headingRowColor: const WidgetStatePropertyAll(Color(0xff34465f)),
            headingTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
            dataTextStyle: const TextStyle(fontSize: 13, color: ink),
            columns: [for (final label in ['区分', '記録', '成績', '選手名', '年度・所属球団']) DataColumn(label: Text(label))],
            rows: [for (final row in rows) DataRow(cells: [
              DataCell(Text(row['type'] == 'p' ? '投手' : '打撃')),
              DataCell(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${row['label']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                if ('${row['qualified'] ?? ''}'.isNotEmpty) Text('${row['qualified']}', style: const TextStyle(fontSize: 10, color: Colors.black54)),
              ])),
              for (final field in ['value', 'name', 'year_team']) DataCell(
                listMapFromJson(row['leaders']).isEmpty ? const Text('未確認') :
                Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(
                  mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final player in listMapFromJson(row['leaders']))
                    Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: field == 'name'
                      ? PlayerNameLink(player: player, child: Text('${player['name']}', style: const TextStyle(fontWeight: FontWeight.w600)))
                      : Text(field == 'value' ? '${player['display']}${row['unit'] ?? ''}' : '${player['year']}年・${player['team']}')),
                ]))),
            ])],
          )))),
      const Padding(padding: EdgeInsets.all(12), child: Text(
        'NPB公式年度別成績と入団経歴を照合した範囲の最高記録。同値は全員掲載（率は公式掲載の桁数で比較）。規定到達を確認できない率、公式未掲載の数値は比較から除外。セーブは1974年以降、ホールドは2005年以降。',
        style: TextStyle(fontSize: 11, color: Colors.black54))),
    ]);
  }
}
