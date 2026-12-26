import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/View/home_board.dart';
import 'package:Yakyuu_Japan/tools/home_data_cache.dart';
import 'package:Yakyuu_Japan/widgets/home_scroll_section.dart';
void main() {
  setUp(HomeDataCache.clear);
  for(final active in [false,true]) {
    testWidgets('HOMEはオフ期の試合情報を隠し昇給減俸ランキングを配置しない active=$active', (tester) async {
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home:Scaffold(body:HomeBoard(
          gameInformation:Text('試合データ'),year:2026))));
        await tester.pumpAndSettle();
        final list=tester.widget<ListView>(find.byKey(const ValueKey('home-scroll')));
        final children=(list.childrenDelegate as SliverChildListDelegate).children
          .map((w)=>w is HomeScrollSection?w.child:w).toList();
        expect(children.any((w)=>w.key==const ValueKey('home-section-試合情報')),active);
        expect(children.any((w)=>w.key==const ValueKey("home-section-TODAY'S HERO — 今日の試合")),active);
        expect(children.any((w)=>w.key==const ValueKey('home-section-契約更改・移籍の昇給・減俸ランキング')),false);
        await tester.pumpWidget(const SizedBox());
      },()=>MockClient((r) async=>http.Response(jsonEncode({
        'today':'2026-12-26','game_information_visible':active,'games':[{'id_game':1,'org':'NPB','date_game':'2026-12-26','state':'試合終了','name_team_home':'阪神','name_team_away':'巨人'}],
        'heroes':[],'birthdays':[],'teams':[],
      }),200,headers:{'content-type':'application/json; charset=utf-8'})));
    });
  }
}
