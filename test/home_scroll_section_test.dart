import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/widgets/home_scroll_section.dart';
import 'package:Yakyuu_Japan/View/GamesBoard.dart';

class _AnimatedSection extends StatefulWidget {
  const _AnimatedSection({super.key, required this.onTick});
  final VoidCallback onTick;
  @override
  State<_AnimatedSection> createState() => _AnimatedSectionState();
}

class _AnimatedSectionState extends State<_AnimatedSection>
    with SingleTickerProviderStateMixin {
  late final controller =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))
        ..addListener(widget.onTick)
        ..repeat();
  @override
  void initState() {
    super.initState();
    controller;
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 350, child: Text('保持対象'));
}

void main() {
  testWidgets('HOMEのセクションを再構築せず保持し、移動中と画面外のアニメーションを止める', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var ticks = 0;
    final probe = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(
      controller: scroll,
      children: [
        HomeScrollSection(
            child: _AnimatedSection(key: probe, onTick: () => ticks++)),
        const SizedBox(height: 4000),
      ],
    ))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(ticks, greaterThan(0));
    final state = probe.currentState;
    await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(300, 200), scrollDelta: Offset(0, 10)));
    await tester.pump();
    await tester.pump();
    final wheelTicks = ticks;
    for (var i = 0; i < 3; i++) {
      await tester.sendEventToBinding(const PointerScrollEvent(
          position: Offset(300, 200), scrollDelta: Offset(0, 10)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ticks, wheelTicks);
    final gesture = await tester.startGesture(const Offset(300, 300));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    await tester.pump();
    final moving = ticks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(ticks, moving);
    await gesture.up();
    scroll.jumpTo(1800);
    await tester.pump();
    await tester.pump();
    expect(probe.currentState, same(state));
    final hidden = ticks;
    await tester.pump(const Duration(milliseconds: 200));
    expect(ticks, hidden);
    scroll.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(probe.currentState, same(state));
    expect(ticks, greaterThan(hidden));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ホイール移動中のデータ反映を止め、停止後に再開する', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    late BuildContext sectionContext;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(
      controller: scroll, children: [HomeScrollSection(child: Builder(builder: (context) {
        sectionContext = context;
        return const SizedBox(height: 3000);
      }))],
    ))));
    await tester.pump();
    await tester.sendEventToBinding(const PointerScrollEvent(
      position: Offset(300, 200), scrollDelta: Offset(0, 10)));
    var applied = false;
    HomeScrollSection.waitForIdle(sectionContext).then((_) => applied = true);
    for (var i = 0; i < 4; i++) {
      await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(300, 200), scrollDelta: Offset(0, 10)));
      await tester.pump(const Duration(milliseconds: 40));
      expect(applied, false);
    }
    expect(scroll.offset, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(applied, true);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('埋め込み試合情報はHOMEの縦スクロールだけを使い末尾まで移動する', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(
      controller: scroll,
      children: const [
        BothLeagueGameDay(
            embedded: true,
            games: [],
            initialDate: '2026-11-07',
            trailing: [SizedBox(height: 1400), Text('試合情報末尾')])
      ],
    ))));
    await tester.pumpAndSettle();
    final inner = find.descendant(
        of: find.byType(BothLeagueGameDay), matching: find.byType(Scrollable));
    expect(inner, findsNothing);
    await tester.fling(find.byType(ListView), const Offset(0, -500), 1800);
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('試合情報末尾').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
