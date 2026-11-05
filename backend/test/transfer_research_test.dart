import 'dart:convert';
import 'package:test/test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../app/TransferResearch.dart';
import '../app/TransferNews.dart';

Map<String,dynamic> event({String name='甲斐拓也',String team='巨人',String state='confirmed',String destination='楽天'}) => {
  'name':name,'team':team,'destination':destination,'season':2026,'date':'2026-10-30',
  'state':state,'type':'cash_trade','previous_team':'','source_kind':'official',
  'source_url':'https://www.rakuteneagles.jp/news/test.html',
  'evidence':'楽天は巨人の甲斐拓也選手を金銭トレードで獲得することに合意しました。',
  'detail':'金銭トレードが発表された。','source_label':'球団公式',
};
void main() {
  test('3時間枠は再起動してもJSTでもUTCでも同じ', () {
    final a=transferResearchSlot(DateTime.parse('2026-10-30T09:00:00+09:00'));
    expect(a,DateTime.utc(2026,10,30));
    expect(transferResearchSlot(DateTime.parse('2026-10-30T11:59:59+09:00')),a);
    expect(transferResearchSlot(DateTime.parse('2026-10-30T12:00:00+09:00')),a.add(transferResearchInterval));
    expect(transferResearchInterval.inHours,3);
  });
  test('移籍確定には公式本文、氏名、日付、移籍先が必要', () {
    final e=event(),now=DateTime.utc(2026,10,30,9);
    final body='<p>2026年10月30日 ${e['evidence']}</p>';
    expect(validateTransferNews(e,now,body),isNull);
    expect(validateTransferNews({...e,'source_url':'https://news.livedoor.com/article/1','source_kind':'news'},now,body),'confirmation_not_supported');
    expect(validateTransferNews({...e,'source_url':'https://rakuteneagles.jp.evil.example/news'},now,body),'untrusted_source');
    expect(validateTransferNews(e,now,body.replaceAll('甲斐拓也','他の選手')),'evidence_not_found');
    expect(validateTransferNews(e,now,body.replaceAll('2026年10月30日','2025年10月30日')),'date_not_supported');
  });
  test('検討・意向・否定をFA宣言に昇格しない', () {
    final now=DateTime.utc(2026,10,30,9);
    for(final action in ['FA宣言する方針を明かしました。','FA宣言を検討しています。','FA宣言していないと否定しました。']) {
      final e={...event(name:'宗佑磨',team:'オリックス',state:'declared',destination:''),
        'evidence':'オリックスの宗佑磨選手は$action'};
      expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),'declaration_not_supported');
    }
    final e={...event(name:'宗佑磨',team:'オリックス',state:'declared',destination:''),
      'evidence':'オリックスの宗佑磨選手はFA宣言しました。移籍先は未定です。'};
    expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),isNull);
  });
  test('更改合意だけを受理し、保留・予定・未合意を確定させない', () {
    final now=DateTime.utc(2026,10,30,9);
    final base={...event(name:'更改選手',team:'阪神',state:'renewed',destination:''),
      'type':'contract','source_kind':'news','source_url':'https://www.nikkansports.com/baseball/news/test.html'};
    for(final action in ['契約更改でサインしました。','契約を更新しました。','再契約に合意しました。']) {
      final e={...base,'evidence':'阪神の更改選手は$action'};
      expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),isNull,reason:action);
    }
    for(final action in ['契約更改交渉に臨みました。','契約更改でサインする予定です。',
      '契約更改で提示を保留し、サインしませんでした。','契約更改でサインしませんでした。',
      '再契約に合意せず交渉を終えました。','再契約は未合意です。','再契約の合意報道を否定しました。']) {
      final e={...base,'evidence':'阪神の更改選手は$action'};
      expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),'renewal_not_supported',reason:action);
    }
    final e={...base,'destination':'楽天','evidence':'阪神の更改選手は契約更改でサインしました。'};
    expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),'renewal_team_mismatch');
  });
  test('契約対象年には本文の年度・来季表現が必要', () {
    final now=DateTime.utc(2026,10,30,9);
    final base={...event(),'contract_year':2027};
    expect(validateTransferNews(base,now,'<p>2026/10/30 ${base['evidence']}</p>'),'contract_year_not_supported');
    for(final term in ['来季','2027シーズン']) {
      final e={...base,'evidence':'楽天は巨人の甲斐拓也選手を$termからの契約で獲得しました。'};
      expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),isNull);
    }
    expect(validateTransferNews({...base,'contract_year':2028},now,'<p>2026/10/30 ${base['evidence']}</p>'),'invalid_contract_year');
  });
  test('残留意向・否定と実際の残留決定を区別する', () {
    final now=DateTime.utc(2026,10,30,9);
    for(final action in ['残留の意向を明かしました。','残留する方針です。','残留しないと表明しました。','残留しませんと表明しました。','残留を否定しました。']) {
      final e={...event(state:'retained',destination:''),'evidence':'巨人の甲斐拓也選手は$action'};
      expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),'retention_not_supported');
    }
    final e={...event(state:'retained',destination:''),'evidence':'巨人の甲斐拓也選手はFA権を行使しないと表明しました。'};
    expect(validateTransferNews(e,now,'<p>2026/10/30 ${e['evidence']}</p>'),isNull);
  });
  test('契約更改で噂を置き換え、出典付きの詳細を重複なく保持する', () {
    final teams=<Map<String,dynamic>>[{'id_team':2,'name_team':'阪神','roster':[
      {'player_key':'renewal','name':'更改選手','transfer_reports':[
        {'year':2026,'source_url':'https://example.com/original'},
      ]},
    ]}];
    final rumor=event(name:'更改選手',team:'阪神',state:'considering',destination:'');
    final renewal={...rumor,'state':'renewed','type':'contract','date':'2026-11-01',
      'detail':'来季の契約更改でサイン。年俸は推定3000万円。'};
    TransferNews.apply(teams,[rumor],2026);
    expect((teams.single['roster'] as List).single['transfer_reports'],hasLength(2));
    for(var i=0;i<2;i++) { TransferNews.apply(teams,[renewal,rumor,{...rumor,'date':'2026-11-02'}],2026); }
    final player=(teams.single['roster'] as List).single as Map;
    expect(player['move_status'],'契約更改');
    expect(player['transfer_reports'],hasLength(1));
    expect(player['transfer_reports'].single['source_url'],'https://example.com/original');
    expect(player['contract_update']['state'],'renewed');
    expect(player['contract_update']['detail'],contains('推定3000万円'));
    expect(player['contract_update']['reported_at'],'2026-11-01');
    expect(player['contract_end_year'],isNull);
  });
  test('移籍後に更改しても新鮮な名簿へ入退団を復元する', () {
    final teams=<Map<String,dynamic>>[
      {'id_team':1,'name_team':'巨人','roster':[{'name':'甲斐拓也'}]},
      {'id_team':12,'name_team':'楽天','roster':[]},
    ];
    TransferNews.apply(teams,[event(),{...event(team:'楽天',state:'renewed',destination:''),
      'date':'2026-11-02','type':'contract'}],2026);
    expect((teams[0]['roster'] as List).single['departure_confirmed'],isTrue);
    final player=(teams[1]['roster'] as List).single as Map;
    expect(player['new_arrival'],isTrue);
    expect(player['contract_update']['state'],'renewed');
  });
  test('名簿にない残留・契約更改も名簿を変更せずHOMEへ反映する', () {
    for(final state in ['retained','renewed']) {
      final teams=<Map<String,dynamic>>[{'id_team':2,'name_team':'阪神','roster':[]}];
      final e={...event(name:'契約選手',team:'阪神',state:state,destination:''),'type':'contract'};
      TransferNews.apply(teams,[e],2026);
      expect(teams.single['roster'],isEmpty);
      expect((teams.single['transfer_news_candidates'] as List).single['contract_update']['state'],state);
    }
  });
  test('甲斐・ウォード・牧原の反映は冪等で名簿を重複させない', () {
    final teams=<Map<String,dynamic>>[
      {'id_team':1,'name_team':'巨人','roster':[{'player_key':'kai','name':'甲斐 拓也'}]},
      {'id_team':12,'name_team':'楽天','roster':[]},
      {'id_team':3,'name_team':'中日','roster':[]},
      {'id_team':7,'name_team':'ソフトバンク','roster':[{'player_key':'maki','name':'牧原 大成'}]},
    ];
    for(var i=0;i<2;i++){TransferNews.apply(teams,TransferNews.seeds(2026),2026);}
    expect((teams[0]['roster'] as List).single['departure_confirmed'],isTrue);
    final kai=(teams[1]['roster'] as List).where((p)=>transferName(p['name'])=='甲斐拓也').single as Map;
    expect(kai['new_arrival'],isTrue);expect(kai['move_method'],'金銭トレード');expect(kai['previous_team']['name'],'巨人');
    final ward=(teams[2]['roster'] as List).where((p)=>p['name']=='ライアン・ウォード').single as Map;
    expect(ward['new_arrival'],isTrue);expect(ward['previous_team']['name'],'ロサンゼルス・ドジャース');
    expect(ward['arrival_year'],2027);
    expect(ward['arrival_as_of'],'2026-09-23');
    final maki=(teams[3]['roster'] as List).single as Map;
    expect(maki['transfer_reports'],hasLength(1));
    expect((maki['transfer_reports'] as List).single['state_label'],'FA検討');expect(maki['move_status'],isNull);
  });
  test('動画考察は宣言にしない。宣言・残留後の古い噂で逆戻りしない', () {
    final teams=<Map<String,dynamic>>[{'id_team':11,'name_team':'オリックス','roster':[{'name':'宗佑磨'}]}];
    final speculative={...event(name:'宗佑磨',team:'オリックス',state:'commentary',destination:''),'date':'2026-10-29'};
    TransferNews.apply(teams,[speculative],2026);
    expect((teams.single['roster'] as List).single['move_status'],isNull);
    final declared=event(name:'宗佑磨',team:'オリックス',state:'declared',destination:'');
    TransferNews.apply(teams,[declared,{...speculative,'date':'2026-10-31'}],2026);
    expect((teams.single['roster'] as List).single['move_status'],'FA宣言（移籍先未定）');
    TransferNews.apply(teams,[declared,{...declared,'state':'retained','date':'2026-11-01'}],2026);
    expect((teams.single['roster'] as List).single['move_status'],'FA残留');
  });
  test('APIにはWeb検索とJSONスキーマを要求し検索なしの応答を受理しない', () async {
    final client=MockClient((r)async{
      final request=jsonDecode(r.body) as Map;
      expect(request['store'],isFalse);expect(request['tool_choice'],'required');expect(request['text']['format']['strict'],isTrue);
      final fields=request['text']['format']['schema']['properties']['events']['items']['properties'];
      expect(fields['state']['enum'],containsAll(['retained','renewed']));
      expect(fields['type']['enum'],contains('contract'));
      expect(request['instructions'],contains('FA資格や移籍の噂がない選手も対象'));
      return http.Response(jsonEncode({'status':'completed','output':[
        {'type':'message','content':[{'type':'output_text','text':'{"events":[]}'}]},
      ]}),200);
    });
    await expectLater(TransferResearch.query(client,key:'test',model:'gpt-5-mini',now:DateTime.utc(2026,10,30),known:[]),throwsStateError);
    client.close();
  });
  test('検索結果が空なら新情報なしとし、既存台帳を削除しない', () async {
    final client=MockClient((r)async=>http.Response(jsonEncode({'status':'completed','id':'test-response','output':[
      {'type':'web_search_call','status':'completed'},
      {'type':'message','content':[{'type':'output_text','text':'{"events":[]}'}]},
    ]}),200));
    final result=await TransferResearch.query(client,key:'test',model:'gpt-5-mini',now:DateTime.utc(2026,10,30),known:[]);
    expect(result['events'],isEmpty);expect(result['response_id'],'test-response');client.close();
  });
  test('指定動画の候補は名前とタイムスタンプ付きで登録する', () {
    final seeds=TransferNews.seeds(2026);
    final video=seeds.where((e)=>e['source_kind']=='video').toList();
    expect(video,hasLength(13));
    expect(video.every((e)=>e['state']=='commentary' && '${e['source_url']}'.contains('JnA4NrIUByI&t=')),isTrue);
    expect(video.map((e)=>e['name']),containsAll(['森下暢仁','床田寛樹','坂倉将吾','小深田大翔','宗佑磨']));
  });
  test('動画の候補を実際の選手名簿へ追加せずHOME用候補として保持する', () {
    final teams=<Map<String,dynamic>>[{'id_team':11,'name_team':'オリックス','roster':[]}];
    TransferNews.apply(teams,[event(name:'宗佑磨',team:'オリックス',state:'commentary',destination:'')],2026);
    expect(teams.single['roster'],isEmpty);
    expect(teams.single['transfer_news_candidates'],hasLength(1));
    final player=(teams.single['transfer_news_candidates'] as List).single;
    expect(player['name'],'宗佑磨');
    expect(player['move_status'],isNull);
  });
  test('出典のリダイレクト先も許可ドメインに限定する', () async {
    var calls=0;final client=MockClient((r)async{calls++;return http.Response('',302,headers:{'location':'http://127.0.0.1/private'});});
    await expectLater(TransferResearch.source(client,'https://npb.jp/news/test.html'),throwsFormatException);
    expect(calls,1);client.close();
  });
}
