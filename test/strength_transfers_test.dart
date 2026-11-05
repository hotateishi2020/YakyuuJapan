import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/logic/transfer_candidates.dart';
import 'package:Yakyuu_Japan/logic/contract_fa.dart';
import 'package:Yakyuu_Japan/logic/roster_contract_status.dart';
import 'package:Yakyuu_Japan/View/strength_transfers.dart';

void main() {
  test('行使済みのFA宣言は以前の行使意向より優先する', () {
    final rows = transferCandidates([{
      'id_team': 11, 'id_league': 2, 'name_team': 'オリックス',
      'roster': [{'name': '宣言選手', 'player_key': 'declared',
        'move_status': 'FA宣言（移籍先未定）', 'move_status_year': 2026,
        'transfer_reports': [{'year': 2026, 'status': 'rumored', 'type': 'domestic',
          'state_label': 'FA行使意向', 'source_url': 'https://example.com/intent'}],
      }],
    }], 2026);
    expect(rows.single['status'], 'FA宣言');
    expect(rows.single['attention'], 3);
  });
  testWidgets('説明は移籍グリッドの末尾で本文と一緒にスクロールする', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: StrengthTransfers(teams: [], year: 2026))));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('transfer-grid'));
    final legend = find.byKey(const ValueKey('fa-rank-legend'));
    expect(find.descendant(of: grid, matching: legend), findsOneWidget);
    final before = tester.getTopLeft(legend).dy;
    await tester.dragFrom(const Offset(100, 220), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(legend).dy, lessThan(before));
    expect(tester.takeException(), isNull);
  });
  for(final width in [375.0,1400.0]) {
    testWidgets('移籍セルは前所属の最短名ラベルを表示し移籍先・出典・日時を省く width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width,900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final teams=<Map<String,dynamic>>[
        {'id_team':1,'id_league':1,'name_team':'巨人','name_shortest':'巨','color_back':'orange','color_font':'black','roster':[]},
        {'id_team':12,'id_league':2,'name_team':'楽天','name_shortest':'楽','season_end':'2026-10-28','roster':[
          {'player_key':'kai','name':'甲斐拓也','new_arrival':true,'arrival_year':2026,
            'arrival_as_of':'2026-10-30','move_method':'金銭トレード',
            'previous_team':{'name':'巨人'},'status_source':'https://example.com/announcement'},
        ]},
        {'id_team':3,'id_league':1,'name_team':'中日','name_shortest':'中','roster':[
          {'player_key':'ward','name':'ライアン・ウォード','new_arrival':true,'arrival_year':2027,
            'arrival_as_of':'2026-09-23','move_method':'新外国人',
            'previous_team':{'name':'ドジャース','label':'ドジャース'},'status_source':'https://example.com/report'},
        ]},
      ];
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:StrengthTransfers(teams:teams,year:2026))));
      await tester.pumpAndSettle();
      final kai=find.byKey(const ValueKey('transfer-previous-team-kai'));
      final ward=find.byKey(const ValueKey('transfer-previous-team-ward'));
      expect(find.descendant(of:kai,matching:find.text('巨')),findsOneWidget);
      expect(find.descendant(of:ward,matching:find.text('LAD')),findsOneWidget);
      expect((tester.widget<Container>(kai).decoration as BoxDecoration).color,const Color(0xFFFF9800));
      expect(find.textContaining('→'),findsNothing);
      expect(find.textContaining('2026-10-30'),findsNothing);
      expect(find.textContaining('2026-09-23'),findsNothing);
      expect(find.textContaining('発表元'),findsNothing);
      expect(find.textContaining('報道元'),findsNothing);
      expect(find.textContaining('https://'),findsNothing);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  test('HOMEは残留・契約更改の出典と詳細を表示し移籍候補からは外す', () {
    final data=<Map<String,dynamic>>[{'id_team':2,'id_league':1,'name_team':'阪神','season_end':'2026-10-28','roster':[
      {'player_key':'renewed','name':'更改済み選手','contract_update':{
        'year':2026,'state':'renewed','reported_at':'2026-11-02',
        'source_url':'https://example.com/renewed','detail':'来季の契約を更改。推定3000万円。',
      },'transfer_reports':[{'year':2026,'status':'rumored','type':'domestic','source_url':'https://example.com/old'}]},
      {'player_key':'retained','name':'残留選手','move_status':'FA残留','move_status_year':2026,
        'status_source':'https://example.com/retained','status_as_of':'2026-11-01'},
      {'player_key':'previous','name':'前年更改選手','contract_update':{
        'year':2025,'state':'renewed','source_url':'https://example.com/previous',
      }},
      {'player_key':'no-source','name':'出典なし更改','contract_update':{'year':2026,'state':'renewed'}},
    ],'transfer_news_candidates':[
      {'player_key':'unmatched','name':'未収録選手','contract_update':{
        'year':2026,'state':'retained','source_url':'https://example.com/unmatched','reported_at':'2026-11-02',
      }},
    ]}];
    expect(transferCandidates(data,2026),isEmpty);
    final rows=transferCandidates(data,2026,includeContractUpdates:true);
    expect(rows.map((r)=>r['player']['name']),unorderedEquals(['更改済み選手','残留選手','未収録選手']));
    final renewed=rows.singleWhere((r)=>r['player']['name']=='更改済み選手');
    expect(renewed['status'],'契約更改');
    expect(renewed['sources'],['https://example.com/renewed']);
    expect(renewed['detail'],contains('推定3000万円'));
    expect(renewed['reports'],isNull);
    expect(rows.singleWhere((r)=>r['player']['name']=='残留選手')['status'],'残留決定');
  });
  test('名簿未一致の動画候補もHOME用候補から掲載する', () {
    final rows=transferCandidates([{'id_team':2,'id_league':1,'name_team':'阪神','roster':[],
      'transfer_news_candidates':[{'player_key':'video','name':'動画候補','transfer_reports':[
        {'year':2026,'status':'rumored','type':'domestic','state_label':'動画内の考察','source_url':'https://www.youtube.com/watch?v=JnA4NrIUByI'},
      ]}],
    }],2026);
    expect(rows,hasLength(1));
    expect(rows.single['status'],'');
  });
  test('FA権がなくても出典付きの移籍報道は掲載する', () {
    final rows = transferCandidates([{
      'id_team': 2, 'id_league': 1, 'name_team': '阪神',
      'roster': [
        {'player_key': 'trade-report', 'name': 'トレード報道選手', 'transfer_reports': [
          {'year': 2026, 'status': 'rumored', 'type': 'trade', 'source_url': 'https://example.com/trade'},
        ]},
        {'player_key': 'no-report', 'name': '報道なし選手'},
      ],
    }], 2026);
    expect(rows, hasLength(1));
    expect(rows.single['player']['name'], 'トレード報道選手');
    expect(rows.single['labels'], ['移籍報道']);
    expect(rows.single['reported'], isTrue);
    expect(rows.single['reports'], hasLength(1));
  });

  test('シーズン中の契約は来季加入だけ掲載し今季加入と昨オフを除外する', () {
    Map<String,dynamic> arrival(String name, {String method = '', String type = ''}) => {
      'player_key': name,'name': name,'new_arrival': true,'arrival_year': 2027,
      'arrival_as_of': '2026-09-23','move_method': method,
      if (type.isNotEmpty) 'arrival_draft_type': type,
      'status_source': 'https://example.com/announcement',
      'previous_team': {'name': 'ドジャース'},
    };
    final rows = transferCandidates([{
      'id_team': 3,'id_league': 1,'name_team': '中日','season_end':'2026-10-28','roster': [
        arrival('ライアン・ウォード'),
        arrival('FA加入',method: 'FA移籍'),
        arrival('新人',method: '新人ドラフト1位'),
        arrival('育成',type: '育成'),
        arrival('現役移籍',method: '現役ドラフト',type: '現役'),
        {...arrival('前年の新加入'), 'arrival_as_of': '2025-12-01'},
        {...arrival('1月加入の昨オフ移籍'), 'arrival_year':2026,'arrival_as_of': '2026-01-15'},
        {...arrival('開幕前の加入'), 'arrival_year':2026,'arrival_as_of': '2026-03-26'},
        {...arrival('昨オフ区分'), 'arrival_year':2026,'arrival_period': '昨オフ'},
        {...arrival('今季の途中加入'), 'arrival_year':2026,'arrival_as_of':'2026-06-15'},
        {...arrival('10月のシーズン中加入'), 'arrival_year':2026,'arrival_as_of':'2026-10-10'},
        {...arrival('終了当日の加入'), 'arrival_year':2026,'arrival_as_of':'2026-10-28'},
        {...arrival('今オフの加入決定'), 'arrival_year':2026,'arrival_as_of':'2026-10-30'},
        {...arrival('翌年加入決定'), 'arrival_year': 2027},
        {...arrival('退団済み'), 'departure_confirmed': true},
      ],
    }], 2026);
    expect(rows.map((r) => r['player']['name']).toSet(),
        {'ライアン・ウォード','FA加入','現役移籍','翌年加入決定','今オフの加入決定'});
    final ward = rows.singleWhere((r) => r['player']['name'] == 'ライアン・ウォード');
    expect(ward['status'], '入団決定');
    expect(ward['labels'], ['新加入']);
    expect(ward['detail'], contains('ドジャース → 中日'));
    expect(ward['detail'], contains('2027シーズンから加入予定'));
    expect(ward['sources'], ['https://example.com/announcement']);
  });
  test('シーズン中の更改は契約対象年度が来季と確認できる場合だけHOMEに掲載する', () {
    final players=[for(final entry in [
      ('今季契約',2026,'2026-07-01'),('来季契約',2027,'2026-07-01'),
      ('対象年度不明',0,'2026-07-01'),('今オフの更改',0,'2026-11-01'),
    ]) <String,dynamic>{'player_key':entry.$1,'name':entry.$1,'contract_update':{
      'year':2026,'state':'renewed','contract_year':entry.$2,
      'reported_at':entry.$3,'source_url':'https://example.com/contract',
    }}];
    final data=<Map<String,dynamic>>[{'id_team':2,'id_league':1,'name_team':'阪神',
      'season_end':'2026-10-28','roster':players}];
    expect(transferCandidates(data,2026,includeContractUpdates:true).map((r)=>r['player']['name']),
      unorderedEquals(['来季契約','今オフの更改']));
  });
  final team = <String, dynamic>{
    'id_team': 7,
    'name_team': '西武',
    'name_shortest': '西',
    'id_league': 2,
    'roster': [
      {
        'player_key': 'npb:71075130',
        'name': '髙橋 光成',
        'contract_end_year': 2027
      },
      {'player_key': 'npb:31035136', 'name': '平良 海馬'},
      {
        'player_key': 'eligible',
        'name': 'FA候補',
        'contract_end_year': 2026,
        'fa_rights_type': 'domestic',
        'fa_rights_year': 2026
      },
      {
        'player_key': 'extended',
        'name': '契約継続',
        'contract_end_year': 2028,
        'fa_rights_type': 'domestic',
        'fa_rights_year': 2026
      },
      {
        'player_key': 'departed',
        'name': '移籍済み',
        'departure_confirmed': true,
        'contract_end_year': 2026,
        'fa_rights_type': 'domestic',
        'fa_rights_year': 2026
      },
    ]
  };
  final sortedTeams = [
    {...team, 'id_team': 1, 'name_team': '球団A', 'roster': [
      {'player_key': 'attention-low', 'name': '権利保有選手', 'fa_rights_type': 'domestic', 'fa_rights_year': 2026},
    ]},
    {...team, 'id_team': 2, 'name_team': '球団B', 'roster': [
      {'player_key': 'attention-high', 'name': '宣言選手', 'fa_rights_type': 'domestic', 'fa_rights_year': 2026,
        'move_status': 'FA宣言（移籍先未定）', 'move_status_year': 2026},
      {'player_key': 'attention-medium', 'name': '報道選手', 'fa_rights_type': 'domestic', 'fa_rights_year': 2026,
        'transfer_reports': [{'year': 2026, 'status': 'rumored', 'source_url': 'https://example.com/report'}]},
    ]},
  ];
  test('初期表示は注目度順で、チーム別では球団内を注目度順にする', () {
    final rows = transferCandidates(sortedTeams, 2026);
    expect(rows.map((r) => r['attention']), [3, 2, 1]);
    expect(rows.map((r) => r['player']['name']), ['宣言選手', '報道選手', '権利保有選手']);
    expect(transferCandidates(sortedTeams, 2026, sort: TransferSort.team).map((r) => r['player']['name']),
      ['権利保有選手', '宣言選手', '報道選手']);
  });
  testWidgets('注目度列と並び順切替を表示する', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StrengthTransfers(teams: sortedTeams, year: 2026))));
    expect(find.text('注目度'), findsOneWidget);
    expect(find.text('★★★'), findsOneWidget);
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '注目度順')).selected, isTrue);
    expect(t.getTopLeft(find.text('宣言選手')).dy, lessThan(t.getTopLeft(find.text('権利保有選手')).dy));
    await t.tap(find.text('チーム別'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('権利保有選手')).dy, lessThan(t.getTopLeft(find.text('宣言選手')).dy));
    await t.tap(find.text('注目度順'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('宣言選手')).dy, lessThan(t.getTopLeft(find.text('権利保有選手')).dy));
    expect(t.takeException(), isNull);
  });
  test('高橋の海外FA取得と今オフ報道を掲載し確定・前年の候補を混ぜない', () {
    final rows = transferCandidates([team], 2026);
    expect(rows.map((r) => r['player']['name']),
        containsAll(['髙橋 光成', '平良 海馬', 'FA候補']));
    expect(rows.length, 3);
    expect(rows.firstWhere((r) => r['player']['name'] == '髙橋 光成')['labels'],
        ['海外FA']);
    expect(rows.firstWhere((r) => r['player']['name'] == '平良 海馬')['labels'],
        ['ポスティング？']);
    expect(transferCandidates([team], 2027), isEmpty);
    expect(
        transferCandidates([
          {...team, 'org': 'mlb'}
        ], 2026),
        isEmpty);
    final events =
        contractFaEvents({'player_key': 'npb:71075130'}, null, isNpb: true);
    expect(
        events.any((e) =>
            e['year'] == 2026 &&
            e['type'] == 'international' &&
            e['projected'] == false),
        isTrue);
    expect(rosterContractLabels({'player_key': 'npb:31035136'}, team, 2026),
        ['ポスティング？']);
  });
  test('引退表明・引退確定はFA権があっても移籍候補から除外する', () {
    Map<String, dynamic> candidate(String key, Map<String, dynamic> extra) => {
          'player_key': key,
          'name': key,
          'fa_rights_type': 'domestic',
          'fa_rights_year': 2026,
          ...extra,
        };
    final roster = [
      candidate('npb:51755115', {'name': '栗山 巧'}),
      candidate('名前のみ', {'name': '栗山　巧'}),
      candidate('引退確定', {'retirement_confirmed': true}),
      candidate(
          '引退表明', {'retirement_announced': true, 'retirement_year': 2026}),
      candidate('当年ステータス', {'move_status': '引退表明', 'move_status_year': 2026}),
      candidate('未確定', {'move_status': '引退の可能性', 'move_status_year': 2026}),
      candidate(
          '翌年引退', {'retirement_announced': true, 'retirement_year': 2027}),
      candidate('現役', {}),
    ];
    final result = transferCandidates([
      {...team, 'roster': roster}
    ], 2026);
    expect(result.map((r) => r['player']['name']),
        unorderedEquals(['未確定', '翌年引退', '現役']));
    expect(
        transferCandidates([
          {
            ...team,
            'roster': [
              candidate(
                  'npb:51755115', {'name': '栗山 巧', 'fa_rights_year': 2025}),
            ]
          }
        ], 2025),
        hasLength(1));
  });
  testWidgets('狭い画面の移籍一覧に引退表明済み選手を表示しない', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StrengthTransfers(
      year: 2026,
      teams: [
        {
          ...team,
          'roster': [
            ...(team['roster'] as List),
            const {
              'player_key': 'npb:51755115',
              'name': '栗山 巧',
              'fa_rights_type': 'international',
              'fa_rights_year': 2026
            },
          ]
        }
      ],
    ))));
    await t.pump();
    expect(find.text('海外FA'), findsOneWidget);
    expect(find.text('ポスティング？'), findsOneWidget);
    expect(find.text('平良 海馬'), findsOneWidget);
    expect(find.text('栗山 巧'), findsNothing);
    expect(find.byKey(const ValueKey('transfer-grid')), findsOneWidget);
    final before = t.getTopLeft(find.text('平良 海馬'));
    expect(find.text('西武'), findsNothing);
    expect(find.text('西'), findsWidgets);
    await t.drag(find.byKey(const ValueKey('transfer-horizontal-scroll')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('平良 海馬')), before);
    expect(t.takeException(), isNull);
  });
}
