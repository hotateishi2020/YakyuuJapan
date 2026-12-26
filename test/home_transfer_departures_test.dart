import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';

void main() {
  for (final width in [375.0, 1600.0]) {
    testWidgets('退団選手は入団選手の下にグレー表示・人事は一行 width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: HomeTransferBoard(year: 2026, providedTeams: [{
          'id_team': 1, 'id_league': 1, 'name_team': '巨人',
          'staff_changes': [{
            'name': '監督テスト', 'season': 2026,
            'role': '一軍監督兼総合チーム統括責任者', 'status': '就任',
          }],
          'roster': [
            {'name': '退団投手', 'player_key': 'departed', 'position_group': '投手',
              'departure_confirmed': true, 'departure_as_of': '2026-10-20'},
            {'name': '加入外野手', 'player_key': 'arrival', 'position_group': '外野手',
              'new_arrival': true, 'arrival_year': 2027, 'arrival_as_of': '2026-12-20'},
            {'name': 'メジャー移籍選手', 'player_key': 'mlb',
              'departure_confirmed': true, 'departure_as_of': '2026-12-01',
              'departure_reason': '退団→ポスティング(MLB・カブス)'},
            {'name': '夏の退団', 'player_key': 'summer',
              'departure_confirmed': true, 'departure_as_of': '2026-06-20'},
            {'name': '前年の退団', 'player_key': 'old',
              'departure_confirmed': true, 'departure_as_of': '2025-10-20'},
          ],
        }]),
      ))));
      await tester.pumpAndSettle();
      final gone = find.byKey(const ValueKey('home-transfer-player-departed'));
      final arrival = find.byKey(const ValueKey('home-transfer-player-arrival'));
      expect(tester.getTopLeft(gone).dy, greaterThanOrEqualTo(tester.getBottomLeft(arrival).dy));
      expect(tester.widget<Card>(gone).color, Colors.grey.shade200);
      expect(tester.widget<Text>(find.text('退団投手')).style!.color, Colors.grey.shade600);
      expect(find.text('MLB移籍決定'), findsOneWidget);
      expect(find.text('移籍先：カブス'), findsOneWidget);
      expect(find.text('夏の退団'), findsNothing);
      expect(find.text('前年の退団'), findsNothing);
      for (final card in tester.widgetList<Card>(find.byType(Card))) {
        expect((card.shape as RoundedRectangleBorder).side.color, Colors.black);
      }
      final role = find.text('一軍監督兼総合チーム統括責任者');
      final status = find.text('就任');
      expect(tester.getCenter(role).dy, closeTo(tester.getCenter(status).dy, .5));
      expect(tester.getRect(role).right, lessThan(tester.getRect(status).left));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
