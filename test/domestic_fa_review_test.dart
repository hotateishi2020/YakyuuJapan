import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/logic/transfer_candidates.dart';
void main() {
  test('国内FAの権利保有のみだった12人の更改を出典付きで反映する', () {
    final teams=(jsonDecode(File('test/fixtures/domestic_fa_20261226.json').readAsStringSync()) as List)
      .map((t)=>Map<String,dynamic>.from(t as Map)).toList();
    final rows=transferCandidates(teams,2026,includeContractUpdates:true);
    expect(rows,hasLength(12));
    expect(rows.every((r)=>r['status']=='契約更改'),true);
    expect(rows.every((r)=>(r['sources'] as List).isNotEmpty),true);
    expect(transferCandidates(teams,2026),isEmpty);
  });
}
