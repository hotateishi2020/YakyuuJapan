import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';
import 'package:Yakyuu_Japan/View/home_board.dart';
import 'package:Yakyuu_Japan/View/today_event_map.dart';
import 'package:Yakyuu_Japan/View/player_detail_dialog.dart';
import 'package:Yakyuu_Japan/tools/home_data_cache.dart';
import 'package:Yakyuu_Japan/View/season_schedule_board.dart';
import 'package:Yakyuu_Japan/widgets/home_scroll_section.dart';

List<Map<String, dynamic>> teams() => [
      {
        'id_team': 2,
        'id_league': 1,
        'name_team': '阪神',
        'color_back': 'yellow',
        'roster': [
          {
            'player_key': 'reported',
            'name': '移籍報道選手',
            'source_player_id': 'npb:123',
            'transfer_reports': [
              {'year': 2026, 'status': 'rumored', 'type': 'domestic', 'reported_at': '2026-10-29', 'source_url': 'https://example.com/report', 'detail': 'FA行使を検討しているとの報道。'}
            ]
          },
          {'player_key': 'eligible', 'name': '権利保有のみ', 'fa_rights_year': 2026, 'fa_rights_type': 'domestic'},
          {
            'player_key': 'old',
            'name': '前年の報道',
            'transfer_reports': [
              {'year': 2025, 'status': 'rumored', 'type': 'domestic', 'source_url': 'https://example.com/old'}
            ]
          },
          {
            'player_key': 'no-source',
            'name': '出典なし',
            'transfer_reports': [
              {'year': 2026, 'status': 'rumored', 'type': 'domestic'}
            ]
          },
          {
            'player_key': 'gone',
            'name': '移籍済み',
            'departure_confirmed': true,
            'transfer_reports': [
              {'year': 2026, 'status': 'rumored', 'type': 'domestic', 'source_url': 'https://example.com/gone'}
            ]
          },
          {'player_key': 'last-offseason', 'name': '昨オフの加入選手', 'new_arrival': true, 'arrival_year': 2026, 'arrival_as_of': '2026-01-15', 'move_method': 'トレード', 'status_source': 'https://example.com/last-offseason'},
          {'player_key': 'mid-season', 'name': '今季途中の加入選手', 'new_arrival': true, 'arrival_year': 2026, 'arrival_as_of': '2026-06-15', 'move_method': 'トレード', 'status_source': 'https://example.com/mid-season'},
        ],
      }
    ];

void main() {
  testWidgets('今年で契約終了の移籍候補はHOMEに交渉中として表示する', (tester) async {
    Map<String, dynamic> player(String key, int end) => {
          'name': key,
          'player_key': key,
          'contract_end_year': end,
          'fa_rights_year': 2026,
          'fa_rights_type': 'domestic',
        };
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: HomeTransferBoard(year: 2026, providedTeams: [
      {
        'id_team': 2,
        'id_league': 1,
        'name_team': '阪神',
        'roster': [
          player('交渉選手', 2026),
          player('複数年選手', 2027),
          {
            ...player('来季契約済み', 2026),
            'salary_history': const [
              {'year': 2027, 'amount': 30000000, 'currency': 'JPY'}
            ]
          },
          {...player('引退選手', 2026), 'retirement_confirmed': true, 'retirement_year': 2026},
        ],
      }
    ])))));
    await tester.pumpAndSettle();
    expect(find.text('交渉選手'), findsOneWidget);
    expect(find.text('交渉中'), findsOneWidget);
    for (final name in ['複数年選手', '来季契約済み', '引退選手']) {
      expect(find.text(name), findsNothing);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('更改・残留年俸はお札色ラベル、増減は緑・赤で表示する', (tester) async {
    for (final state in ['renewed', 'retained']) {
      for (final previous in [10000000, 35000000]) {
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: HomeTransferBoard(year: 2026, providedTeams: [
          {
            'id_team': 2,
            'id_league': 1,
            'name_team': '阪神',
            'roster': [
              {
                'player_key': 'salary',
                'name': '更改選手',
                if (state == 'retained')
                  'salary_history': [
                    {'year': 2027, 'amount': 30000000, 'currency': 'JPY'},
                    {'year': 2026, 'amount': previous, 'currency': 'JPY'},
                  ],
                'contract_update': {
                  'year': 2026,
                  'contract_year': 2027,
                  'state': state,
                  'source_url': 'https://example.com/renewed',
                  if (state == 'renewed') ...{'salary_yen': 30000000, 'previous_salary_yen': previous},
                  'detail': '来季の契約を更改。年俸は推定3000万円。',
                }
              }
            ],
          }
        ])))));
        await tester.pumpAndSettle();
        if (state == 'retained' && !(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('home-transfer-show-retained'))).value ?? false)) {
          await tester.tap(find.byKey(const ValueKey('home-transfer-show-retained')));
          await tester.pumpAndSettle();
        }
        expect(find.text('現所属と契約更新'), findsNothing);
        expect(find.textContaining('来季の契約を更改'), findsNothing);
        final salary = find.text('3000万円');
        expect(salary, findsOneWidget);
        expect(find.text('推定3000万円'), findsNothing);
        expect(find.text('表示している金額は、報道に基づく推定額です。'), findsOneWidget);
        final label = tester.widget<Container>(find.ancestor(of: salary, matching: find.byType(Container)).first);
        expect((label.decoration as BoxDecoration).color, const Color(0xFFE5DCBC));
        final increase = previous == 10000000;
        final change = find.text(increase ? '+2000万円' : '-500万円');
        expect(tester.widget<Text>(change).style!.color, increase ? const Color(0xFF00734B) : Colors.red);
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('監督・コーチ人事は選手と区別して球団別に表示する', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: HomeTransferBoard(year: 2026, providedTeams: [
      {
        'id_team': 2,
        'id_league': 1,
        'name_team': '阪神',
        'roster': [],
        'staff_changes': [
          {'season': 2026, 'name': '退任コーチ', 'previous_role': '投手コーチ', 'status': '退任'},
          {'season': 2026, 'name': '異動コーチ', 'role': '一軍ヘッドコーチ', 'status': '配置転換'},
          {'season': 2026, 'name': '新監督', 'role': '監督', 'status': '就任'},
          {'season': 2025, 'name': '前年度コーチ', 'role': '打撃コーチ', 'status': '就任'},
        ],
      }
    ])))));
    await tester.pumpAndSettle();
    final team = find.byKey(const ValueKey('home-transfer-team-阪神'));
    expect(find.text('新監督'), findsOneWidget);
    expect(find.text('退任コーチ'), findsNothing);
    expect(find.text('異動コーチ'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-transfer-show-coaches')));
    await tester.pumpAndSettle();
    for (final name in ['新監督', '退任コーチ', '異動コーチ']) {
      expect(find.descendant(of: team, matching: find.text(name)), findsOneWidget);
    }
    expect(find.descendant(of: team, matching: find.text('登録情報なし')), findsNothing);
    expect(find.text('前年度コーチ'), findsNothing);
    expect(find.text('投手コーチ'), findsOneWidget);
    expect(find.text('一軍ヘッドコーチ'), findsOneWidget);
    expect(tester.getTopLeft(find.text('新監督')).dy, lessThan(tester.getTopLeft(find.text('退任コーチ')).dy));
    expect(tester.getTopLeft(find.text('退任コーチ')).dy, lessThan(tester.getTopLeft(find.text('異動コーチ')).dy));
    expect(find.byType(PlayerNameLink), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-transfer-show-managers')));
    await tester.pumpAndSettle();
    expect(find.text('新監督'), findsNothing);
    expect(find.text('退任コーチ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-transfer-show-coaches')));
    await tester.pumpAndSettle();
    expect(find.text('退任コーチ'), findsNothing);
    expect(find.descendant(of: team, matching: find.text('登録情報なし')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  setUp(HomeDataCache.clear);
  tearDown(HomeCalendarCache.clear);
  testWidgets('残留・契約更改へ更新しても日時・出典の文字列を表示しない', (tester) async {
    Future<void> show(Map<String, dynamic> player) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: HomeTransferBoard(year: 2026, providedTeams: [
        {
          'id_team': 2,
          'id_league': 1,
          'name_team': '阪神',
          'season_end': '2026-10-28',
          'roster': [player],
        }
      ])))));
      await tester.pumpAndSettle();
    }

    final player = <String, dynamic>{
      'player_key': 'contract',
      'name': '契約選手',
      'transfer_reports': [
        {'year': 2026, 'status': 'rumored', 'type': 'domestic', 'state_label': 'FA検討', 'reported_at': '2026-10-29', 'source_url': 'https://example.com/rumor', 'detail': 'FA行使を検討。'},
      ]
    };
    await show(player);
    expect(find.text('FA検討'), findsOneWidget);
    for (final state in ['retained', 'renewed']) {
      await show({
        ...player,
        'contract_update': {
          'year': 2026,
          'state': state,
          'reported_at': '2026-11-02',
          'source_url': 'https://example.com/$state',
          'source_label': '日刊スポーツ',
          'detail': state == 'renewed' ? '2026-11-02 日刊スポーツ\n来季の契約にサイン。年俸は推定3000万円。' : '2026年11月2日（月）10時30分\nFA権を行使せず残留を表明。',
        }
      });
      if (state == 'retained') {
        await tester.tap(find.byKey(const ValueKey('home-transfer-show-retained')));
        await tester.pumpAndSettle();
      }
      expect(find.text('FA検討'), findsNothing);
      expect(find.text(state == 'renewed' ? '契約更改' : '残留決定'), findsOneWidget);
      expect(find.textContaining('2026-11-02'), findsNothing);
      expect(find.textContaining('2026年11月2日'), findsNothing);
      expect(find.textContaining('日刊スポーツ'), findsNothing);
      expect(find.text('発表元を開く'), findsNothing);
      expect(find.text('報道元を開く'), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('home-transfer-team-阪神')), matching: find.byKey(const ValueKey('home-transfer-player-contract'))), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    expect(find.textContaining('推定3000万円'), findsNothing);
    expect(find.textContaining('来季の契約にサイン'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('確定した甲斐・ウォード、FA宣言、牧原の検討を別の状態で表示する', (tester) async {
    final data = <Map<String, dynamic>>[
      {
        'id_team': 12,
        'id_league': 2,
        'name_team': '楽天',
        'season_end': '2026-10-28',
        'roster': [
          {
            'player_key': 'kai',
            'name': '甲斐拓也',
            'new_arrival': true,
            'arrival_year': 2026,
            'arrival_as_of': '2026-10-30',
            'move_method': '金銭トレード',
            'status_source': 'https://www.rakuteneagles.jp/news/test.html',
            'previous_team': {'name': '巨人'}
          },
        ]
      },
      {
        'id_team': 3,
        'id_league': 1,
        'name_team': '中日',
        'roster': [
          {
            'player_key': 'ward',
            'name': 'ライアン・ウォード',
            'new_arrival': true,
            'arrival_year': 2027,
            'arrival_as_of': '2026-09-23',
            'move_method': '新外国人',
            'status_source': 'https://www.nikkansports.com/baseball/test.html',
            'previous_team': {'name': 'ドジャース'}
          },
        ]
      },
      {
        'id_team': 7,
        'id_league': 2,
        'name_team': 'ソフトバンク',
        'roster': [
          {
            'player_key': 'maki',
            'name': '牧原大成',
            'transfer_reports': [
              {'year': 2026, 'status': 'rumored', 'type': 'international', 'state_label': 'FA検討', 'reported_at': '2026-10-29', 'source_url': 'https://www.nikkansports.com/baseball/test.html', 'detail': '海外FA権の行使を熟考。'},
            ]
          },
        ]
      },
      {
        'id_team': 11,
        'id_league': 2,
        'name_team': 'オリックス',
        'roster': [
          {'player_key': 'declared', 'name': '宣言済み選手', 'move_status': 'FA宣言（移籍先未定）', 'move_status_year': 2026, 'status_as_of': '2026-10-30', 'status_source': 'https://npb.jp/announcement/test.html'},
        ]
      },
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HomeTransferBoard(year: 2026, providedTeams: data)))));
    await tester.pumpAndSettle();
    for (final pair in [('楽天', 'kai'), ('中日', 'ward'), ('ソフトバンク', 'maki'), ('オリックス', 'declared')]) {
      expect(find.descendant(of: find.byKey(ValueKey('home-transfer-team-${pair.$1}')), matching: find.byKey(ValueKey('home-transfer-player-${pair.$2}'))), findsOneWidget);
    }
    expect(find.text('入団決定'), findsNothing);
    expect(find.text('FA宣言'), findsWidgets);
    expect(find.text('FA検討'), findsOneWidget);
    expect(find.text('金銭トレード'), findsOneWidget);
    final kaiCard = find.byKey(const ValueKey('home-transfer-player-kai'));
    final wardCard = find.byKey(const ValueKey('home-transfer-player-ward'));
    expect(find.descendant(of: kaiCard, matching: find.text('巨')), findsOneWidget);
    expect(find.descendant(of: wardCard, matching: find.text('LAD')), findsOneWidget);
    expect(find.descendant(of: kaiCard, matching: find.textContaining('楽天')), findsNothing);
    expect(find.descendant(of: wardCard, matching: find.textContaining('中日')), findsNothing);
    expect(find.textContaining('→'), findsNothing);
    expect(find.text('発表元を開く'), findsNothing);
    expect(find.textContaining('2026-10-30'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  for (final width in [375.0, 1800.0]) {
    testWidgets('12球団を1列に並べ出典・日時を省いた選手カードを表示 width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HomeTransferBoard(year: 2026, providedTeams: teams())))));
      await tester.pumpAndSettle();
      final columns = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('home-transfer-team-'));
      expect(columns, findsNWidgets(12));
      final top = tester.getTopLeft(find.byKey(const ValueKey('home-transfer-team-巨人'))).dy;
      for (final column in columns.evaluate()) {
        expect(tester.getTopLeft(find.byWidget(column.widget)).dy, closeTo(top, .1));
      }
      final tigers = find.byKey(const ValueKey('home-transfer-team-阪神'));
      final card = find.byKey(const ValueKey('home-transfer-player-reported'));
      expect(find.descendant(of: tigers, matching: card), findsOneWidget);
      expect(tester.getTopLeft(card).dy, greaterThan(top + 44));
      expect(find.textContaining('2026-10-29'), findsNothing);
      expect(find.text('報道元を開く'), findsNothing);
      expect(find.byType(PlayerNameLink), findsOneWidget);
      expect(find.textContaining('FA行使を検討しているとの報道。'), findsNothing);
      for (final name in ['権利保有のみ', '前年の報道', '出典なし', '移籍済み', '昨オフの加入選手', '今季途中の加入選手']) {
        expect(find.text(name), findsNothing);
      }
      final scroll = tester.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('home-transfer-scroll')), matching: find.byType(Scrollable)));
      if (width < 1500) {
        expect(scroll.position.maxScrollExtent, greaterThan(0));
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(const ValueKey('home-transfer-team-西武'))).right, lessThanOrEqualTo(width));
      } else {
        expect(scroll.position.maxScrollExtent, 0);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('取得失敗の再試行とHOME再訪時のキャッシュ共有', (tester) async {
    var calls = 0;
    await http.runWithClient(() async {
      const page = MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HomeTransferBoard(year: 2026))));
      await tester.pumpWidget(page);
      await tester.pumpAndSettle();
      expect(find.textContaining('取得できませんでした'), findsOneWidget);
      expect(find.text('登録情報なし'), findsNothing);
      await tester.tap(find.byTooltip('移籍・契約情報を再読み込み'));
      await tester.pumpAndSettle();
      expect(find.text('移籍報道選手'), findsOneWidget);
      expect(calls, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page);
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              calls++;
              expect(r.url.queryParameters, {'org': 'npb', 'year': '2026'});
              return calls == 1 ? http.Response('', 500) : http.Response(jsonEncode({'teams': teams()}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
            }));
  });

  testWidgets('HOMEは地図を表示せずカレンダーの直後に移籍表を配置する', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HomeBoard(year: 2026))));
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(find.byKey(const ValueKey('home-scroll')));
      final children = (list.childrenDelegate as SliverChildListDelegate).children
          .map((child) => child is HomeScrollSection ? child.child : child).toList();
      expect(children.whereType<TodayEventMap>(), isEmpty);
      expect(find.byKey(const ValueKey('home-today-event-map')), findsNothing);
      final calendarIndex = children.indexWhere((w) => w.key == const ValueKey('home-section-今週・翌週のカレンダー（NPB・MLB）'));
      expect(calendarIndex, greaterThanOrEqualTo(0));
      expect(children[calendarIndex + 1].key, const ValueKey('home-section-移籍・FA・契約更改・残留情報（12球団）'));
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      for (var i = 0; i < 30 && find.byType(HomeTransferBoard).evaluate().isEmpty; i++) {
        scroll.jumpTo((scroll.pixels + 200).clamp(0, scroll.maxScrollExtent));
        await tester.pumpAndSettle();
      }
      expect(find.byType(HomeTransferBoard), findsOneWidget);
      expect(tester.widget<HomeTransferBoard>(find.byType(HomeTransferBoard)).year, 2026);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async => http.Response(
            jsonEncode({
              'today': '2026-10-30',
              'games': [],
              'events': [],
              'teams': teams(),
              'channels': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'})));
  });
}
