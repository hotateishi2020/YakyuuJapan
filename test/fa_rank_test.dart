import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/logic/fa_rank.dart';
import 'package:Yakyuu_Japan/logic/transfer_candidates.dart';
import 'package:Yakyuu_Japan/View/home_transfer_board.dart';
import 'package:Yakyuu_Japan/View/strength_transfers.dart';

Map<String, dynamic> candidate(String name, {String type = 'domestic'}) => {
  'name': name, 'player_key': name,
  'transfer_reports': [{'year': 2026, 'type': type, 'status': 'rumored',
    'source_url': 'https://example.com/news'}],
};
Map<String, dynamic> club(List<Map<String, dynamic>> players) => {
  'id_team': 2, 'id_league': 1, 'name_team': '阪神', 'roster': players,
};

void main() {
  test('契約タブと同年の球団内年俸順位からA/B/Cを算出する', () {
    final players = [for (var i = 0; i < 12; i++)
      {'name': '選手$i', 'player_key': 'salary:$i', 'nationality': '日本'}];
    final contracts = [for (var i = 0; i < 12; i++)
      {...players[i], 'salary_history': [
        {'year': 2026, 'amount': (12 - i) * 10000000, 'currency': 'JPY', 'source_url': 'https://example.com/salary'},
        {'year': 2027, 'amount': (i + 1) * 10000000, 'currency': 'JPY'},
      ]}];
    final team = {...club(players), 'contracts': contracts};
    for (final item in [(0, 'A'), (2, 'A'), (3, 'B'), (9, 'B'), (10, 'C')]) {
      final rank = candidateFaRank(players[item.$1], team, 2026);
      expect(rank['rank'], item.$2);
      expect(rank['salary_position'], item.$1 + 1);
      expect(rank['method'], 'team_salary');
    }
    expect(candidateFaRank(players[3], team, 2027)['rank'], 'C');
    final foreign = {...players[0], 'is_foreign': true};
    final development = {...players[1], 'registration': '育成'};
    final filtered = {...team, 'roster': [foreign, development, ...players.skip(2)]};
    expect(candidateFaRank(players[3], filtered, 2026)['rank'], 'A');
    expect(candidateFaRank(players[3], filtered, 2026)['salary_position'], 2);
  });
  test('年俸欠損・同額でランク境界をまたぐ場合は順位判定を保留する', () {
    final players = [for (var i = 0; i < 5; i++)
      {'name': '比較$i', 'player_key': 'comparison:$i', 'salary_history': [
        {'year': 2026, 'amount': i < 2 ? 50000000 : 30000000, 'currency': 'JPY'},
      ]}];
    expect(salaryBasedFaRank(players[2], club(players), 2026), isNull);
    final missing = {...players[0], 'salary_history': []};
    expect(salaryBasedFaRank(players[2], club([missing, ...players.skip(1)]), 2026), isNull);
    expect(salaryBasedFaRank(players[0], club(players), 2026)?['rank'], 'A');
  });
  test('FAの推定A/B/Cを掲載し能力評価・移籍意思と区別する', () {
    final players = ['森下暢仁', '坂倉将吾', '木浪聖也', '藤岡裕大', '牧原大成', '梅野隆太郎']
        .map((name) => candidate(name)).toList();
    final rows = transferCandidates([club(players)], 2026);
    for (final pair in [('森下暢仁', 'A'), ('坂倉将吾', 'B'), ('木浪聖也', 'C'),
      ('藤岡裕大', 'B'), ('牧原大成', 'B'), ('梅野隆太郎', 'C')]) {
      final rank = rows.singleWhere((r) => r['player']['name'] == pair.$1)['fa_rank'];
      expect(rank['rank'], pair.$2);
      expect(rank['estimated'], true);
      expect(rank['source_url'], startsWith('https://'));
    }
    expect(rows.singleWhere((r) => r['player']['name'] == '梅野隆太郎')['fa_rank']['age_exempt'], true);
    expect(rows.singleWhere((r) => r['player']['name'] == '牧原大成')['fa_rank']['age_exempt'], isNull);
  });

  test('不明・前年・無出典ランクを推測で埋めずポスティングやトレードへ付けない', () {
    final player = candidate('未確認');
    final team = club([player]);
    expect(candidateFaRank(player, team, 2026)['rank'], '');
    expect(candidateFaRank({'name': '森下暢仁'}, team, 2027)['rank'], '');
    for (final grade in [
      {'year': 2025, 'rank': 'A', 'source_url': 'https://example.com'},
      {'year': 2026, 'rank': 'A'},
    ]) {
      expect(candidateFaRank({...player, 'fa_rank': grade}, team, 2026)['rank'], '');
    }
    final rows = transferCandidates([club([candidate('投稿候補', type: 'posting'),
      candidate('トレード候補', type: 'trade')])], 2026);
    expect(rows.every((r) => !r.containsKey('fa_rank')), true);
  });

  test('35歳の判定はFA行使翌年4月1日の誕生日境界を使う', () {
    for (final pair in [('1992-04-01', true), ('1992-04-02', false)]) {
      expect(candidateFaRank({'name': '境界', 'date_birth': pair.$1}, club([]), 2026)['age_exempt'] == true, pair.$2);
    }
    expect(faCompensationNotes(2026).join(), contains('4〜10位'));
    expect(faCompensationNotes(2026).join(), contains('または年俸の80％'));
    expect(faCompensationNotes(2027).join(), contains('4〜8位'));
    expect(faCompensationNotes(2027).join(), contains('8位は年俸の60％'));
    expect(faCompensationNotes(2029).join(), contains('未確認'));
  });

  for (final width in [375.0, 1400.0]) {
    testWidgets('HOMEと移籍タブにFAバッジとグリッド下の凡例を表示 width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final teams = [club([candidate('木浪聖也'), candidate('梅野隆太郎'), candidate('未確認')])];
      for (final home in [true, false]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: home
          ? SingleChildScrollView(child: HomeTransferBoard(year: 2026, providedTeams: teams))
          : StrengthTransfers(teams: teams, year: 2026))));
        await tester.pumpAndSettle();
        expect(find.text('Cランク'), findsNWidgets(2));
        expect(find.text('FA Cランク（推定）'), findsNothing);
        expect(find.text('ランク未確認'), findsOneWidget);
        expect(find.text('35歳以上・補償なし'), findsOneWidget);
        final legend = find.byKey(const ValueKey('fa-rank-legend'));
        expect(legend, findsOneWidget);
        expect(tester.getTopLeft(legend).dy,
          greaterThan(tester.getTopLeft(find.text('木浪聖也')).dy));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
