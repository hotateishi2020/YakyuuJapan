import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/tools/home_data_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';

void main() {
  testWidgets('残留は初期非表示、チェックで表示し古いFA検討へ戻さない', (tester) async {
    final teams = <Map<String, dynamic>>[
      {
        'id_team': 2,
        'id_league': 1,
        'name_team': '阪神',
        'roster': [
          {
            'name': '残留選手',
            'player_key': 'retained',
            'contract_end_year': 2026,
            'fa_rights_year': 2026,
            'fa_rights_type': 'domestic',
            'transfer_reports': [
              {
                'year': 2026,
                'state_label': 'FA検討',
                'source_url': 'https://example.com/old'
              }
            ],
            'contract_update': {
              'year': 2026,
              'state': 'retained',
              'source_url': 'https://example.com/new',
              'reported_at': '2026-12-20'
            }
          },
          {
            'name': '交渉選手',
            'player_key': 'negotiating',
            'contract_end_year': 2026,
            'fa_rights_year': 2026,
            'fa_rights_type': 'domestic'
          },
        ],
      }
    ];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: HomeTransferBoard(year: 2026, providedTeams: teams)))));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('home-transfer-show-retained'));
    expect(tester.widget<CheckboxListTile>(toggle).value, isFalse);
    expect(find.text('残留選手'), findsNothing);
    expect(find.text('交渉選手'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('残留選手'), findsOneWidget);
    expect(find.text('残留決定'), findsOneWidget);
    expect(find.text('FA検討'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('残留選手'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('表示中も1分後にDB反映済みの決着を再取得し古い検討を消す', (tester) async {
    HomeDataCache.clear();
    addTearDown(HomeDataCache.clear);
    var calls = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: HomeTransferBoard(year: 2026)))));
      await tester.pumpAndSettle();
      expect(find.text('FA検討'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('FA検討'), findsNothing);
      expect(find.text('更新選手'), findsNothing);
      await tester
          .tap(find.byKey(const ValueKey('home-transfer-show-retained')));
      await tester.pumpAndSettle();
      expect(find.text('更新選手'), findsOneWidget);
      expect(find.text('残留決定'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              calls++;
              return http.Response(
                  jsonEncode({
                    'teams': [
                      {
                        'id_team': 2,
                        'id_league': 1,
                        'name_team': '阪神',
                        'roster': [
                          {
                            'name': '更新選手',
                            'player_key': 'live',
                            'transfer_reports': [
                              {
                                'year': 2026,
                                'status': 'rumored',
                                'state_label': 'FA検討',
                                'source_url': 'https://example.com/old'
                              }
                            ],
                            if (calls > 1)
                              'contract_update': {
                                'year': 2026,
                                'state': 'retained',
                                'source_url': 'https://example.com/new',
                                'reported_at': '2026-12-25'
                              },
                          }
                        ],
                      }
                    ]
                  }),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }));
  });
}
