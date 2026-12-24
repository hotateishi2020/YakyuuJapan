import 'package:test/test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../app/InjuryResearch.dart';

void main() {
  final event = <String,dynamic>{'team':'阪神','name':'対象選手','injury':'右肩痛',
    'injured_at':'不明','return_at':'不明','source_as_of':'2026-10-01',
    'source_url':'https://hanshintigers.jp/news/test.html',
    'evidence':'対象選手は右肩痛でリハビリを継続している。','estimated':true,'status':'injured'};
  test('禁止サイトと偽装ホスト・未来記事・根拠のない推定は採用しない', () {
    final body='<p>${event['evidence']}</p>';
    final now=DateTime(2026,10,23);
    expect(InjuryResearch.validate(event,body,now),true);
    for(final url in ['https://www.my-favorite-giants.net/npb/IL.htm','https://hanshintigers.jp.evil.example/a','http://hanshintigers.jp/a']) {
      expect(injurySource(url),false);
      expect(InjuryResearch.validate({...event,'source_url':url},body,now),false);
    }
    expect(InjuryResearch.validate({...event,'source_as_of':'2026-12-01'},body,now),false);
    expect(InjuryResearch.validate(event,'別人が右肩痛',now),false);
    expect(InjuryResearch.validate({...event,'status':'recovered'},body,now),false);
  });
  test('記事のリダイレクト先にも禁止サイトを許可しない', () async {
    var calls=0;
    final client=MockClient((r) async {calls++;return http.Response('',302,headers:{'location':'https://www.my-favorite-giants.net/npb/IL.htm'});});
    await expectLater(InjuryResearch.source(client,'https://hanshintigers.jp/a'),throwsFormatException);
    expect(calls,1);
    client.close();
  });
}
