import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/View/home_salary_changes.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';
import 'package:Yakyuu_Japan/View/SeasonTable.dart';
import 'package:Yakyuu_Japan/tools/home_data_cache.dart';

List<Map<String, dynamic>> salaryTeams({int count = 12}) => [
  for (final league in [1, 2]) <String, dynamic>{
    'id_team': league, 'id_league': league, 'name_team': league == 1 ? '阪神' : '楽天',
    'name_shortest': league == 1 ? '神' : '楽', 'color_back': 'yellow', 'color_font': 'black',
    'season_end': '2026-10-28',
    'roster': [for (final batting in [false, true]) for (final increase in [true, false])
      for (var i = 0; i < count; i++) {
        'name': '${increase ? '増' : '減'}$league${batting ? '野' : '投'}$i',
        'player_key': '$league-$batting-$increase-$i',
        'position_group': batting ? '内野手' : '投手',
      }],
    'contracts': [for (final batting in [false, true]) for (final increase in [true, false])
      for (var i = 0; i < count; i++) {
        'player_key': '$league-$batting-$increase-$i',
        'salary_history': [
          {'year': 2026, 'amount': 100000000, 'currency': 'JPY', 'source_url': 'https://example.com/before'},
          {'year': 2027, 'amount': 100000000 + (increase ? 1 : -1) * (count - i) * 100000,
            'currency': 'JPY', 'source_url': 'https://example.com/after'},
        ],
      }],
  },
];

void main() {
  setUp(HomeDataCache.clear);
  for (final width in [375.0, 1400.0]) {
    testWidgets('昇給・減俸ごとにセパ投打4表を1列に並べ上位10名を表示 width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: HomeSalaryChanges(year: 2026, today: DateTime(2026, 11, 4), providedTeams: salaryTeams())))));
      await tester.pumpAndSettle();
      expect(find.text('2027年の年俸（2026年比）'), findsWidgets);
      for (final direction in ['increase', 'decrease']) {
        final panels = [for (final league in [1, 2]) for (final role in ['pitching', 'batting'])
          find.byKey(ValueKey('salary-$direction-$league-$role'))];
        expect(panels.map((p) => tester.getTopLeft(p).dy).toSet(), hasLength(1));
        expect(tester.getTopLeft(panels.last).dx, greaterThan(tester.getTopLeft(panels.first).dx));
        for (final panel in panels) {
          expect(find.descendant(of: panel, matching: find.byType(PlayerStatCell)), findsNWidgets(10));
          expect(find.descendant(of: panel, matching: find.byType(Scrollable)), findsNothing);
        }
        if (width < 1000) {
          final scroll = find.byKey(ValueKey('salary-$direction-scroll'));
          await tester.ensureVisible(scroll);
          await tester.drag(scroll, const Offset(-850, 0));
          await tester.pumpAndSettle();
          expect(tester.state<ScrollableState>(find.descendant(of: scroll, matching: find.byType(Scrollable))).position.pixels, greaterThan(0));
        }
      }
      expect(find.text('増1投10'), findsNothing);
      expect(find.text('+120万円'), findsNWidgets(4));
      expect(find.text('−120万円'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('…で50名を超える全件を開き末尾の選手まで表示する', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: HomeSalaryChanges(year: 2026, today: DateTime(2026, 11, 4), providedTeams: salaryTeams(count: 57))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('セ・リーグ 投手 昇給の全ランキング'));
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('personal-stat-ranking-セ・リーグ 投手 昇給'));
    expect((tester.widget<ListView>(list).childrenDelegate as SliverChildBuilderDelegate).childCount, 57);
    final position = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.descendant(of: list, matching: find.text('増1投56')), findsOneWidget);
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('空欄はゼロの選手にせず10行の枠を保ち年度を切り替える', (tester) async {
    final teams = salaryTeams(count: 1);
    for (final team in teams) { team['contracts'] = []; }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: HomeSalaryChanges(year: 2026, today: DateTime(2026, 11, 4), providedTeams: teams)))));
    await tester.pumpAndSettle();
    expect(find.byType(PersonalStatRankingPanel), findsNWidgets(8));
    expect(find.byType(PlayerStatCell), findsNothing);
    expect(find.byKey(const ValueKey('personal-stat-empty-row')), findsNWidgets(80));
    await tester.tap(find.byKey(const ValueKey('salary-comparison-year')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026年の年俸（2025年比）').last);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<int>>(find.byKey(const ValueKey('salary-comparison-year'))).value, 2026);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('移籍グリッドと読込を共有し失敗時は再試行する', (tester) async {
    var reads = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Column(children: [
        HomeTransferBoard(year: 2026), HomeSalaryChanges(year: 2026),
      ])))));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.text('昇給・減俸ランキングを取得できませんでした。'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('昇給・減俸ランキングを再読み込み'));
      await tester.tap(find.byTooltip('昇給・減俸ランキングを再読み込み'));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('昇給・減俸ランキングを取得できませんでした。'), findsNothing);
      expect(find.byType(PersonalStatRankingPanel), findsNWidgets(8));
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async {
      reads++;
      return reads == 1 ? http.Response('error', 500) : http.Response(jsonEncode({'teams': salaryTeams()}), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
    }));
  });

  test('1億円以上の増減も万円単位を省略しない', () {
    expect(salaryChangeAmount(129000000), '1億2900万円');
    expect(salaryChangeAmount(300000000), '3億円');
  });
}
