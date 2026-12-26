import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';

void main() {
  for (final width in [375.0, 1500.0, 2000.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('移籍カードが多くFA補償ラベルが折り返しても下端で欠けない width=$width scale=$scale',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(
            home: MediaQuery(
          data: MediaQueryData(
              size: Size(width, 800), textScaler: TextScaler.linear(scale)),
          child: Scaffold(
              body: SingleChildScrollView(
                  child: HomeTransferBoard(year: 2026, providedTeams: [
            {
              'id_team': 2,
              'id_league': 1,
              'name_team': '阪神',
              'roster': [
                for (var i = 0; i < 24; i++)
                  {
                    'name': '交渉中の投手$i',
                    'player_key': 'stress-$i',
                    'date_birth': '1985-01-01',
                    'contract_end_year': 2026,
                    'fa_rights_year': 2026,
                    'fa_rights_type': 'international',
                  }
              ],
            },
            {
              'id_team': 5,
              'id_league': 1,
              'name_team': 'DeNA',
              'roster': [
                for (var i = 0; i < 20; i++)
                  {
                    'name': '更改した選手$i',
                    'player_key': 'renewal-$i',
                    'contract_update': {
                      'year': 2026,
                      'contract_year': 2027,
                      'state': 'renewed',
                      'source_url': 'https://example.com/contract',
                      'salary_yen': 10000000,
                      'previous_salary_yen': 12000000
                    },
                  }
              ],
            }
          ]))),
        )));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('35歳以上・補償なし'), findsNWidgets(24));
        final scroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        final card =
            find.byKey(const ValueKey('home-transfer-player-stress-23'));
        final column = find.byKey(const ValueKey('home-transfer-team-阪神'));
        expect(tester.getBottomRight(card).dy,
            lessThanOrEqualTo(tester.getBottomRight(column).dy));
        if (width >= 700) {
          expect(tester.getSize(column).height,
              tester.getSize(find.byKey(const ValueKey('home-transfer-team-DeNA'))).height);
        } else {
          expect(find.byKey(const ValueKey('home-transfer-team-tabs')), findsOneWidget);
          expect(find.byKey(const ValueKey('home-transfer-team-DeNA')), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
