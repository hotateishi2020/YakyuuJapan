import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/logic/auth_session.dart';
import 'package:Yakyuu_Japan/logic/calendar_event_visibility.dart';

void main() {
  tearDown(() { AuthSession.instance.user=null; AuthSession.instance.token=null; });
  void favorite({int? id,String name=''}) {
    AuthSession.instance.user=AuthUser.fromJson({'id':3,'id_team_fav':id,'name_team_fav':name});
    AuthSession.instance.token='test';
  }
  test('推し球団のIDまたは正式名・略称でキャンプを選別する', () {
    final camp=<String,dynamic>{'calendar_code':'npb_autumn_camp','camp_team':'ソフトバンク',
      'title_event':'ソフトバンク 秋季練習（筑後）'};
    favorite(id:7);
    expect(calendarEventVisible(camp),isTrue);
    expect(calendarEventVisible({...camp,'camp_team':'阪神','title_event':'阪神 秋季キャンプ'}),isFalse);
    favorite(name:'福岡ソフトバンクホークス');
    expect(calendarEventVisible(camp),isTrue);
    expect(calendarEventVisible({'title_event':'ホークス筑後秋季練習2026'}),isTrue);
    expect(calendarEventVisible({'title_event':'日本ハム 秋季キャンプ'}),isFalse);
  });
  test('春季キャンプ・MLBキャンプにも同じ設定を適用する', () {
    favorite(name:'ロサンゼルス・ドジャース');
    expect(calendarEventVisible({'calendar_code':'mlb_spring','name_team':'ドジャース','title_event':'春季キャンプ'}),isTrue);
    expect(calendarEventVisible({'calendar_code':'mlb_spring','name_team':'ヤンキース','title_event':'春季キャンプ'}),isFalse);
    expect(calendarEventVisible({'calendar_code':'npb_spring_camp','camp_team':'阪神'}),isFalse);
    favorite(name:'サンフランシスコ・ジャイアンツ');
    expect(calendarEventVisible({'title_event':'巨人 秋季キャンプ'}),isFalse);
  });
  test('推し未設定・未ログインではキャンプを隠し共通行事は残す', () {
    final camp={'calendar_code':'npb_autumn_camp','camp_team':'阪神'};
    favorite();
    expect(calendarEventVisible(camp),isFalse);
    favorite(id:2,name:'阪神'); AuthSession.instance.token=null;
    expect(calendarEventVisible(camp),isFalse);
    for(final title in ['日本シリーズ','FA権行使期間','ドラフト会議']) {
      expect(calendarEventVisible({'title_event':title}),isTrue);
    }
  });
}
