import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';
void main() {
  for(final width in [375.0,1600.0]) {
    for(final scale in [1.0,1.5]) {
      testWidgets('長い選手名が一行に収まり前所属ラベルは名前の右 width=$width scale=$scale', (tester) async {
        await tester.binding.setSurfaceSize(Size(width,800));
        addTearDown(()=>tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(home:MediaQuery(
          data:MediaQueryData(size:Size(width,800),textScaler:TextScaler.linear(scale)),
          child:Scaffold(body:SingleChildScrollView(child:HomeTransferBoard(year:2026,providedTeams:[{
            'id_team':4,'id_league':1,'name_team':'DeNA','roster':[{
              'name':'カルロス・エルナンデス','player_key':'long-case',
              'new_arrival':true,'arrival_year':2027,'arrival_as_of':'2026-12-20',
              'move_method':'新外国人','previous_team':{'name':'ロサンゼルス・ドジャース','name_shortest':'LAD'},
            }],
          }]))))));
        await tester.pumpAndSettle();
        final name=find.text('カルロス・エルナンデス');
        final badge=find.byKey(const ValueKey('transfer-previous-team-long-case'));
        expect(tester.widget<Text>(name).maxLines,1);
        expect(tester.widget<Text>(name).softWrap,false);
        expect(tester.widget<FittedBox>(find.byKey(const ValueKey('home-transfer-name-long-case'))).fit,BoxFit.scaleDown);
        expect(find.text('LAD'),findsOneWidget);
        expect(tester.getRect(name).right,lessThan(tester.getRect(badge).left));
        expect(tester.getRect(name).center.dy,closeTo(tester.getRect(badge).center.dy,.5));
        final card=tester.getRect(find.byKey(const ValueKey('home-transfer-player-long-case')));
        expect(tester.getRect(badge).right,lessThanOrEqualTo(card.right));
        expect(tester.takeException(),isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
