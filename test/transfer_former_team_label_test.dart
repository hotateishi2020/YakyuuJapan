import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/logic/transfer_team_name.dart';
import 'package:Yakyuu_Japan/View/transfer_info.dart';

void main() {
  for(final text in ['支配下契約','→支配下契約','→支配下再契約','再支配下契約','→再支配下契約','→育成再契約','再契約']) {
    testWidgets('前所属に誤登録された契約区分のバッジを表示しない $text', (tester) async {
      expect(transferTeamName(text),'');
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:TransferInfo(
        row:{'status':'入団決定','player':{'name':'新外国人','previous_team':{'name':text,'label':text}}},teams:const[]))));
      expect(find.byType(Container),findsNothing);
      expect(find.textContaining('契約'),findsNothing);
    });
  }
  testWidgets('球団名と契約区分が混在した場合は実際の球団名だけを残す', (tester) async {
    expect(transferTeamName('ソフトバンク →支配下契約'),'ソフトバンク');
    expect(transferTeamName('広島（支配下再契約）'),'広島');
    expect(transferTeamName('ロサンゼルス・ドジャース'),'ロサンゼルス・ドジャース');
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:TransferInfo(
      row:{'status':'入団決定','player':{'name':'移籍選手','previous_team':{'name':'広島 →支配下契約','label':'広'}}},
      teams:[{'name_team':'広島','name_shortest':'広'}]))));
    expect(find.text('広'),findsOneWidget);
    expect(find.textContaining('契約'),findsNothing);
  });
  testWidgets('移籍成立は移籍先を表示し契約交渉中と混同しない', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:TransferInfo(
      row:{'status':'移籍決定','destination_label':'Dバックス'},teams:[]))));
    expect(find.text('移籍先：Dバックス'),findsOneWidget);
  });
}
