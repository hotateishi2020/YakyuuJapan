import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/widgets/lazy_pinned_table.dart';
import 'package:Yakyuu_Japan/View/compact_card_layout.dart';
import 'package:Yakyuu_Japan/View/BlinkBg.dart';
import 'package:Yakyuu_Japan/View/strength_grids.dart';

class _PaintCounter extends CustomPainter {
  _PaintCounter(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
  }

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => false;
}

void main() {
  testWidgets('歴代レギュラーの実表も可視年度だけを構築する', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StrengthRegularGrid(teams: [
      for (var i = 0; i < 150; i++)
        {
          'id_team': i,
          'name_team': '年度$i',
          'positions': [
            {
              'slot': 'C',
              'total': 100,
              'players': [
                {'name': '捕手$i', 'player_key': 'c$i', 'count': 80}
              ]
            },
          ]
        },
    ]))));
    expect(find.text('年度0'), findsOneWidget);
    expect(find.text('年度149'), findsNothing);
    expect(find.text('捕手149'), findsNothing);
    final body = tester.widget<CustomScrollView>(
        find.byKey(const ValueKey('regular-vertical-scroll')));
    body.controller!.jumpTo(84 * 100);
    await tester.pump();
    expect(find.text('年度100'), findsOneWidget);
    expect(find.text('捕手100'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  for (final varied in [false, true]) {
    testWidgets('長い表は可視行だけを描画し、横移動で再構築・縦ずれしない varied=$varied', (tester) async {
      final horizontal = ScrollController(), vertical = ScrollController();
      addTearDown(horizontal.dispose);
      addTearDown(vertical.dispose);
      var builds = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: SizedBox(
            height: 400,
            child: LazyPinnedTable(
              horizontal: horizontal,
              vertical: vertical,
              pinnedWidth: 80,
              contentWidth: 1400,
              headerHeight: 40,
              header: const Text('列'),
              pinnedHeader:
                  const ColoredBox(color: Colors.white, child: Text('年度')),
              verticalKey: const ValueKey('body'),
              horizontalKey: const ValueKey('horizontal'),
              rowCount: 1000,
              rowHeight: 60,
              rowExtent: varied ? (i) => 40 + (i % 3) * 20.0 : null,
              pinnedBuilder: (_, i) =>
                  ColoredBox(color: Colors.white, child: Text('年$i')),
              rowBuilder: (_, i) {
                builds++;
                return Text('row$i');
              },
            )),
      )));
      expect(builds, lessThan(20));
      expect(find.text('row900'), findsNothing);
      final extent = vertical.position.maxScrollExtent;
      vertical.jumpTo(12000);
      await tester.pump();
      final before = builds;
      final pinnedX = tester.getTopLeft(find.text('年度')).dx;
      horizontal.jumpTo(300);
      await tester.pump();
      expect(builds, before);
      expect(tester.getTopLeft(find.text('年度')).dx, pinnedX);
      expect(vertical.offset, 12000);
      expect(vertical.position.maxScrollExtent, closeTo(extent, .1));
      await tester.sendEventToBinding(const PointerScrollEvent(
          position: Offset(200, 20), scrollDelta: Offset(0, 120)));
      await tester.pump();
      expect(vertical.offset, 12120);
      await tester.fling(
          find.byKey(const ValueKey('body')), const Offset(0, -250), 1000);
      await tester.pumpAndSettle();
      expect(vertical.offset, greaterThan(12120));
      expect(vertical.position.maxScrollExtent, closeTo(extent, .1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('経歴・自主トレのカードは画面外まで毎回ペイントしない', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final painted = <int>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
      height: 300,
      child: SingleChildScrollView(
          controller: scroll,
          child: CompactCardLayout(columns: 2, children: [
            for (var i = 0; i < 100; i++)
              SizedBox(
                  height: 100,
                  child: CustomPaint(
                      painter: _PaintCounter(() => painted.add(i)))),
          ])),
    ))));
    expect(painted.length, lessThan(12));
    painted.clear();
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(painted, contains(99));
    expect(painted.length, lessThan(12));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('打撃・試合情報の点滅が文字や周囲の再描画を発生させない', (tester) async {
    var foregroundPaints = 0;
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: BlinkBg(
      base: const BoxDecoration(color: Colors.white),
      color: Colors.orange,
      child: SizedBox(
          width: 100,
          height: 30,
          child: CustomPaint(painter: _PaintCounter(() => foregroundPaints++))),
    ))));
    final rect = tester.getRect(find.byType(BlinkBg));
    final boundary = tester.renderObject<RenderRepaintBoundary>(find
        .descendant(
            of: find.byType(BlinkBg), matching: find.byType(RepaintBoundary))
        .first);
    Future<List<int>> pixel() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = bytes!.buffer
          .asUint8List()
          .sublist((5 * image.width + 5) * 4, (5 * image.width + 5) * 4 + 4);
      image.dispose();
      return result;
    }

    final before = await tester.runAsync(pixel);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(foregroundPaints, 1);
    expect(tester.getRect(find.byType(BlinkBg)), rect);
    expect(await tester.runAsync(pixel), isNot(orderedEquals(before!)));
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
