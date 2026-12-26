import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';

void main() {
  for (final width in [320.0, 375.0, 699.0]) {
    testWidgets('狭い画面は選択した球団だけを表示し切り替えられる width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: HomeTransferBoard(year: 2026, providedTeams: [
          {'id_team':1, 'id_league':1, 'name_team':'巨人', 'roster':[]},
          {'id_team':2, 'id_league':1, 'name_team':'阪神', 'roster':[]},
        ])))));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byKey(const ValueKey('home-transfer-team-巨人')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-transfer-team-阪神')), findsNothing);
      await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('阪神')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-transfer-team-阪神')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-transfer-team-巨人')), findsNothing);
      expect(find.byKey(const ValueKey('home-transfer-scroll')), findsNothing);
      expect(tester.getSize(find.byKey(const ValueKey('home-transfer-team-阪神'))).width, width);
      if (width == 375) {
        await tester.binding.setSurfaceSize(const Size(1000, 800));
        await tester.pumpAndSettle();
        expect(find.byType(TabBar), findsNothing);
        expect(find.byKey(const ValueKey('home-transfer-team-巨人')), findsOneWidget);
        await tester.binding.setSurfaceSize(Size(width, 800));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-transfer-team-阪神')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-transfer-team-巨人')), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
