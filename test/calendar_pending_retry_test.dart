import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/View/season_schedule_board.dart';
import 'package:Yakyuu_Japan/config/org_config.dart';

void main() {
  setUp(HomeCalendarCache.clear);
  tearDown(HomeCalendarCache.clear);
  testWidgets('準備中の日程は手動再読み込みなしで再確認して表示する', (tester) async {
    var calls=0;
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SeasonScheduleLoader(
        org: OrgConfig.npb, year: 2027, reuseLoaded:true,
        builder:(games)=>Text(games.isEmpty?'empty':'loaded'),
      ))));
      await tester.pumpAndSettle();
      expect(find.text('準備中'),findsOneWidget);
      expect(calls,1);
      await tester.pump(const Duration(seconds:3));
      await tester.pumpAndSettle();
      expect(calls,2);
      expect(find.text('loaded'),findsOneWidget);
      expect(find.text('再読み込み'),findsNothing);
      await tester.pumpWidget(const SizedBox());
    },()=>MockClient((request) async {
      calls++;
      return http.Response(jsonEncode(calls==1?{'pending':true,'message':'準備中'}:{'games':[{'id':1}],'events':[]}),200,headers:{'content-type':'application/json; charset=utf-8'});
    }));
  });
}
