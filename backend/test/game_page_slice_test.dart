import 'package:test/test.dart';
import '../app/GamePageSlice.dart';

void main() {
  final page={'from':'2026-11-04','to':'2026-11-17','updated_at':'saved',
    'postseason_games':[{'id_game':9}], 'games':[
      {'id_game':1,'date_game':'2026-11-06','lineup':[{'name':'前日'}]},
      {'id_game':2,'date_game':'2026-11-07 18:00','lineup':[{'name':'当日'}]},
      {'id_game':3,'date_game':'2026-11-08'},
    ]};
  test('作成済み期間内の日付移動は完成済みデータを切り出し、打順やトーナメントを保つ', () {
    final sliced=sliceGamePage(page,'2026-11-07','2026-11-07')!;
    expect((sliced['games'] as List).single,{'id_game':2,'date_game':'2026-11-07 18:00','lineup':[{'name':'当日'}]});
    expect(sliced['postseason_games'],page['postseason_games']);
    expect(sliced['updated_at'],'saved');
    expect(page['games'],hasLength(3));
    expect(sliceGamePage(page,'2026-11-04','2026-11-05')!['games'],isEmpty);
  });
  test('未作成期間は空の試合として誤表示せず背景作成へ回す', () {
    expect(sliceGamePage(page,'2026-11-03','2026-11-07'),isNull);
    expect(sliceGamePage(page,'2026-11-07','2026-11-18'),isNull);
    expect(sliceGamePage({...page,'pending':true},'2026-11-07','2026-11-07'),isNull);
  });
}
