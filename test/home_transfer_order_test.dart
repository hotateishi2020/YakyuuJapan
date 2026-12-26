import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';

void main() {
  testWidgets('HOMEは役職・守備位置順で、入団決定と不要な契約ラベルを省く', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: HomeTransferBoard(year: 2026, providedTeams: [{
        'id_team': 2, 'id_league': 1, 'name_team': '阪神',
        'roster': [for (final position in ['外野手', '捕手', '内野手', '投手']) {
          'name': position, 'player_key': position, 'position_group': position,
          'new_arrival': true, 'arrival_year': 2027,
          'arrival_as_of': '2026-12-20', 'status_source': 'https://example.com/news',
          'move_method': '支配下契約・育成→支配下再契約・年俸3000万円・契約金1億円・増減なし',
        }],
        'staff_changes': [for (final role in ['コーチ', '三軍監督', '監督', '二軍監督']) {
          'name': '新$role', 'role': role, 'season': 2026, 'status': '就任',
        }],
      }]),
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'コーチ'));
    await tester.pumpAndSettle();
    final names = ['新監督', '新二軍監督', '新三軍監督', '新コーチ', '投手', '捕手', '内野手', '外野手'];
    for (var i = 1; i < names.length; i++) {
      expect(tester.getTopLeft(find.text(names[i - 1])).dy,
        lessThan(tester.getTopLeft(find.text(names[i])).dy));
    }
    for (final text in ['入団決定', '支配下契約', '支配下再契約', '契約金', '増減', '3000万円']) {
      expect(find.textContaining(text), findsNothing);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
