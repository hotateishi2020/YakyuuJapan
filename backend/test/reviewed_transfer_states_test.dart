import 'dart:convert';
import 'dart:io';
import 'package:test/test.dart';
import '../app/TransferNews.dart';
import '../../lib/logic/transfer_candidates.dart';

void main() {
  test('確定情報を繰り返し反映しても18人の状態と所属区分が逆戻りしない', () {
    final teams=(jsonDecode(File('../test/fixtures/unsettled_transfers_20261226.json').readAsStringSync()) as List)
      .map((t)=>Map<String,dynamic>.from(t as Map)).toList();
    String normalized(dynamic name) => '$name'.replaceAll(RegExp(r'[\s　]'),'').replaceAll('髙','高');
    final targets=teams.expand((t)=>t['roster'] as List).map((p)=>normalized(p['name'])).toSet();
    final seeds=TransferNews.seeds(2026);
    for(var i=0;i<2;i++) TransferNews.apply(teams,seeds,2026);
    final rows=transferCandidates(teams,2026,includeContractUpdates:true)
      .where((r)=>targets.contains(normalized(r['player']['name']))).toList();
    expect(rows,hasLength(18));
    expect(rows.where((r)=>r['status']=='契約更改'),hasLength(14));
    expect(rows.where((r)=>r['status']=='残留決定'),hasLength(2));
    expect(rows.where((r)=>r['status']=='移籍決定'),hasLength(1));
    expect(rows.where((r)=>r['status']=='更改大筋合意（未締結）'),hasLength(1));
    final saiki=teams.expand((t)=>t['roster'] as List).where((p)=>p['name']=='才木浩人').single as Map;
    expect(saiki['contract_update']['state'],'negotiating');
    expect(['契約更改','残留決定'].contains(saiki['move_status']),false);
    final taka=teams.expand((t)=>t['roster'] as List).where((p)=>p['name']=='髙橋光成').single as Map;
    expect(taka['departure_confirmed'],true);
  });
}
