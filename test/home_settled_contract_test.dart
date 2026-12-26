import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';
import 'package:Yakyuu_Japan/logic/transfer_candidates.dart';

void main() {
  final teams=<Map<String,dynamic>>[{
    'id_team':7,'id_league':2,'name_team':'ソフトバンク',
    'roster':[{
      'name':'柳田悠岐','player_key':'yanagita', 'contract_end_year':2026,
      'move_status':'海外FA権保有','move_status_year':2026,'status_as_of':'2026-12-21',
      'transfer_reports':[{'year':2026,'status':'rumored','state_label':'交渉中',
        'type':'international','source_url':'https://example.test/old'}],
    }],
  }];
  test('FA権保有情報の確認日が新しくても確定した契約更改を優先する', () {
    expect(transferCandidates(teams,2026),isEmpty);
    final rows=transferCandidates(teams,2026,includeContractUpdates:true);
    expect(rows.single['status'],'契約更改');
    expect(rows.single['sources'],['https://pacificleague.com/news/2026/11/10057188']);
    expect(rows.single['negotiating'],isNot(true));
  });
  testWidgets('柳田の更改は初期非表示、残留と共通のチェックで表示する', (tester) async {
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:HomeTransferBoard(year:2026,providedTeams:teams)))));
    await tester.pumpAndSettle();
    expect(find.text('柳田悠岐'),findsNothing);
    expect(find.text('交渉中'),findsNothing);
    final toggle=find.byKey(const ValueKey('home-transfer-show-retained'));
    expect(tester.widget<CheckboxListTile>(toggle).value,false);
    await tester.tap(toggle);await tester.pumpAndSettle();
    expect(find.text('柳田悠岐'),findsOneWidget);
    expect(find.text('契約更改'),findsOneWidget);
    expect(find.text('交渉中'),findsNothing);
    await tester.tap(toggle);await tester.pumpAndSettle();
    expect(find.text('柳田悠岐'),findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
