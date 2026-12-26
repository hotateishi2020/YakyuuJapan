import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/View/home_board.dart';
import 'package:Yakyuu_Japan/logic/auth_session.dart';
import 'package:Yakyuu_Japan/tools/home_data_cache.dart';

void main() {
  setUp(HomeDataCache.clear);
  for (final width in [375.0, 1200.0]) {
    testWidgets('Newsと日程はレスポンシブ・スコアは上・取得待ちもスクロール width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = AuthSession.instance;
      session.user = AuthUser.fromJson({'id': 1});
      session.token = 'layout-test';
      addTearDown(() { session.user = null; session.token = null; });
      final homeResponse = Completer<http.Response>();
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HomeBoard(
          year: 2026, news: SizedBox(key: ValueKey('news-probe'), height: 200, child: Text('News')),
          predictionScores: Text('タイトル予想のスコア'), eventsLoading: true,
        ))));
        await tester.pump();
        final news = find.byKey(const ValueKey('news-probe'));
        final events = find.byKey(const ValueKey('home-events'));
        expect(tester.getBottomLeft(find.text('タイトル予想のスコア')).dy,
          lessThan(tester.getTopLeft(news).dy));
        if (width >= 900) {
          expect(tester.getTopLeft(news).dy, tester.getTopLeft(events).dy);
          expect(tester.getRect(news).right, lessThan(tester.getRect(events).left));
        } else {
          expect(tester.getRect(news).bottom, lessThan(tester.getRect(events).top));
        }
        final position = tester.state<ScrollableState>(find.descendant(
          of: find.byKey(const ValueKey('home-scroll')), matching: find.byType(Scrollable)).first).position;
        await tester.drag(find.byKey(const ValueKey('home-scroll')), const Offset(0, -180));
        await tester.pump(const Duration(milliseconds: 150));
        expect(position.pixels, greaterThan(0));
        final oldPosition = position;
        homeResponse.complete(http.Response(jsonEncode({
          'today': '2026-12-26', 'birthdays': [], 'games': [], 'heroes': [],
          'game_information_visible': false,
        }), 200));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.state<ScrollableState>(find.descendant(
          of: find.byKey(const ValueKey('home-scroll')), matching: find.byType(Scrollable)).first).position, same(oldPosition));
        expect(position.pixels, greaterThan(0));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }, () => MockClient((request) async {
        if (request.url.path == '/home') return homeResponse.future;
        return http.Response('{"teams":[],"games":[],"channels":[]}', 200);
      }));
    });
  }
}
