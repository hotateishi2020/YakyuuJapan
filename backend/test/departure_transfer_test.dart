import 'package:test/test.dart';
import 'package:koko_shared/departure_transfer.dart';

void main() {
  test('旧スナップショットの括弧内と構造化された移籍先を読む', () {
    for (final name in ['カブス', 'ブルージェイズ']) {
      final player = <String, dynamic>{'departure_confirmed': true,
        'departure_reason': '退団→ポスティング(MLB・$name)'};
      expect(confirmedDepartureDestination(player), name);
      expect(majorLeagueDeparture(player, name), true);
    }
    expect(confirmedDepartureDestination({'departure_confirmed': true,
      'destination_team_name': '広島', 'departure_reason': 'トレード'}), '広島');
    expect(majorLeagueDeparture({}, '読売ジャイアンツ'), false);
    expect(majorLeagueDeparture({'departure_reason': 'マイナー契約'}, 'カブス'), false);
  });
  test('申請・交渉中や移籍先未定を移籍確定にしない', () {
    for (final reason in ['ポスティング申請', '退団→ポスティング',
      '退団→ポスティング(MLB・移籍先未定)', 'カブスと交渉中', '自由契約']) {
      expect(confirmedDepartureDestination({'departure_confirmed': true,
        'departure_reason': reason}), isNull);
    }
    expect(confirmedDepartureDestination({'departure_reason': 'ポスティング(MLB・カブス)'}), isNull);
  });
}
