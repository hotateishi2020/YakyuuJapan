import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_events_board.dart';

void main() {
  for (final width in [320.0, 375.0, 1280.0]) {
    testWidgets('イベントタイトル・日時・期間が欠けずカレンダーボタンを押せる width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var opened = 0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: MediaQuery(
        data: MediaQueryData(size: Size(width, 700), textScaler: TextScaler.linear(1.5)),
        child: HomeEventsBoard(onCalendar: () => opened++, events: const [
          {'title_event': 'とても長いイベントタイトルも途中で切らずに折り返す', 'date_from_temp': '2026-12-26 18:30', 'date_to': '2026-12-26 18:30'},
          {'title_event': '期間のあるイベント', 'date_from_temp': '2026-12-27', 'date_to': '2027-01-02'},
        ])))));
      await tester.pumpAndSettle();
      expect(find.textContaining('18:30'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(find.textContaining('2027/1/2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-open-calendar')));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    });
  }
  for (final width in [375.0, 1200.0]) {
    testWidgets('イベントは日時を先、タイトルを後に表示する width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeEventsBoard(
        onCalendar: () {}, events: const [
          {'title_event':'イベント名','date_from_temp':'2026-12-26 18:30'},
        ]))));
      await tester.pumpAndSettle();
      final date=tester.getRect(find.textContaining('18:30'));
      final title=tester.getRect(find.text('イベント名'));
      if (width >= 700) {
        expect(date.left,lessThan(title.left));
      } else {
        expect(date.top,lessThan(title.top));
      }
      expect(tester.takeException(),isNull);
    });
  }

}
