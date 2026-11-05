import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/EventCalendar.dart';
import 'package:Yakyuu_Japan/logic/auth_session.dart';
import '../backend/app/AutumnCampEvents.dart';

void main() {
  setUp(() {
    AuthSession.instance.user = AuthUser.fromJson({'id': 3, 'id_team_fav': 2, 'name_team_fav': '阪神タイガース'});
    AuthSession.instance.token = 'test';
  });
  tearDown(() { AuthSession.instance.user = null; AuthSession.instance.token = null; });
  for (final width in [375.0, 1400.0]) {
    for (final weekly in [true, false]) {
      testWidgets('秋季キャンプを週・月の期間帯で重ならず表示 width=$width weekly=$weekly', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: EventCalendar(
          initialMonth: DateTime(2026, 11),
          weekStart: weekly ? DateTime(2026, 11, 1) : null,
          events: autumnCampEvents([], 2026),
        ))));
        await tester.pumpAndSettle();
        expect(find.text('阪神 秋季キャンプ（安芸）'), findsWidgets);
        expect(find.text('日本ハム 秋季キャンプ（名護）'), findsNothing);
        expect(find.text('日本ハム 秋季キャンプ（国頭）'), findsNothing);
        final tooltip = tester.widgetList<Tooltip>(find.byType(Tooltip)).where((t) =>
            '${t.message}'.startsWith('阪神 秋季キャンプ（安芸）')).first;
        expect(tooltip.message, contains('2026-11-01 〜 2026-11-18'));
        expect(tooltip.message, contains('休養日：11月5日・9日・13日'));
        expect(tooltip.message, contains('https://www.hanshintigers.jp/'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
  testWidgets('推しチーム変更とログアウトを週・月の両方へ即時反映する', (tester) async {
    final events=[...autumnCampEvents([],2026), <String,dynamic>{
      'title_event':'共通イベント','date_from_temp':'2026-11-01','date_to':'2026-11-18',
    }];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Row(children:[
      for(final weekly in [true,false]) Expanded(child:EventCalendar(
        events:events,initialMonth:DateTime(2026,11),
        weekStart:weekly?DateTime(2026,11,1):null,
      )),
    ]))));
    await tester.pumpAndSettle();
    expect(find.text('阪神 秋季キャンプ（安芸）'),findsWidgets);
    AuthSession.instance.user=AuthUser.fromJson({'id':3,'id_team_fav':8,'name_team_fav':'北海道日本ハムファイターズ'});
    await tester.pumpAndSettle();
    expect(find.text('阪神 秋季キャンプ（安芸）'),findsNothing);
    for(final site in ['エスコン','名護','国頭']) {
      expect(find.text('日本ハム 秋季キャンプ（$site）'),findsWidgets);
    }
    expect(find.text('共通イベント'),findsWidgets);
    AuthSession.instance.token=null;
    await tester.pumpAndSettle();
    expect(find.textContaining('秋季キャンプ'),findsNothing);
    expect(find.text('共通イベント'),findsWidgets);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
