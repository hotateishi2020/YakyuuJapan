import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';

void main() {
  testWidgets('育成再契約は初期非表示でチェックにより切り替え、新外国人の育成契約は残す', (tester) async {
    Map<String, dynamic> renewal(String name, {String? registration, String detail = '来季の契約を更改。'}) => {
      'name': name, 'player_key': name,
      if (registration != null) 'registration': registration,
      'contract_update': {'year': 2026, 'contract_year': 2027, 'state': 'renewed',
        'source_url': 'https://example.com/contract', 'detail': detail},
    };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: HomeTransferBoard(year: 2026, providedTeams: [{
        'id_team': 2, 'id_league': 1, 'name_team': '阪神',
        'roster': [
          renewal('通常の更改選手'),
          renewal('育成再契約選手', detail: '来季は育成選手として再契約を締結。'),
          renewal('育成登録の更改選手', registration: '育成'),
          {...renewal('過去に育成再契約した選手'),
            'move_method': '育成再契約', 'move_method_year': 2025},
          const {'name': '再加入の育成選手', 'player_key': 'return',
            'new_arrival': true, 'arrival_year': 2027,
            'arrival_as_of': '2026-11-01', 'move_method': '育成再契約'},
          const {'name': '育成の新外国人', 'player_key': 'foreign',
            'new_arrival': true, 'arrival_year': 2027,
            'arrival_as_of': '2026-11-01', 'move_method': '育成契約（新外国人）'},
        ],
      }]),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('通常の更改選手'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-transfer-show-retained')));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('home-transfer-show-development-recontracts'));
    final filtered = ['育成再契約選手', '育成登録の更改選手', '再加入の育成選手'];
    void expectUnchanged() {
      for (final name in ['通常の更改選手', '育成の新外国人', '過去に育成再契約した選手']) {
        expect(find.text(name), findsOneWidget);
      }
    }
    expect(tester.widget<CheckboxListTile>(toggle).value, false);
    for (final name in filtered) { expect(find.text(name), findsNothing); }
    expectUnchanged();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(toggle).value, true);
    for (final name in filtered) { expect(find.text(name), findsOneWidget); }
    expectUnchanged();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    for (final name in filtered) { expect(find.text(name), findsNothing); }
    expectUnchanged();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
