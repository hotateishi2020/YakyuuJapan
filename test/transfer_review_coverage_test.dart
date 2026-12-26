import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/logic/transfer_candidates.dart';

void main() {
  List<Map<String,dynamic>> fixture() => (jsonDecode(File('test/fixtures/unsettled_transfers_20261226.json').readAsStringSync()) as List)
    .map((t)=>Map<String,dynamic>.from(t as Map)).toList();
  test('画面に残っていた18人全員を確認済みの状態にし、未締結は確定させない', () {
    final teams=fixture();
    final rows=transferCandidates(teams,2026,includeContractUpdates:true);
    expect(rows,hasLength(18));
    expect(rows.where((r)=>r['status']=='契約更改'),hasLength(14));
    expect(rows.where((r)=>r['status']=='残留決定'),hasLength(2));
    expect(rows.where((r)=>r['status']=='移籍決定'),hasLength(1));
    final pending=rows.singleWhere((r)=>r['negotiating']==true);
    expect(pending['player']['name'],'才木浩人');
    expect(pending['status'],'更改大筋合意（未締結）');
    expect(rows.any((r)=>['交渉中','FA検討','FA宣言',''].contains(r['status'])),false);
    expect(rows.every((r)=>(r['sources'] as List).isNotEmpty),true);
    final move=rows.singleWhere((r)=>r['status']=='移籍決定');
    expect(move['player']['name'],'髙橋光成');
    expect(move['destination_label'],'Dバックス');
  });
  test('旧名簿で退団済みになっても正式な移籍結果を出典付きで表示する', () {
    final teams=fixture();
    for(final t in teams) {
      for(final p in t['roster'] as List) {
        if(p['name']=='髙橋光成')p['departure_confirmed']=true;
      }
    }
    final rows=transferCandidates(teams,2026,includeContractUpdates:true);
    expect(rows.where((r)=>r['status']=='移籍決定'),hasLength(1));
  });
  test('補完データより新しい確定情報は上書きしない', () {
    final teams=fixture();
    for(final t in teams) {
      for(final p in t['roster'] as List) {
        if(p['name']=='牧原大成')p['contract_update']={
          'year':2026,'state':'retained','reported_at':'2026-12-25',
          'contract_year':2027,'source_url':'https://example.test/new-confirmation'};
      }
    }
    final row=transferCandidates(teams,2026,includeContractUpdates:true)
      .singleWhere((r)=>r['player']['name']=='牧原大成');
    expect(row['status'],'残留決定');
    expect(row['sources'],['https://example.test/new-confirmation']);
  });
}
