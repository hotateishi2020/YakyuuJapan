import 'package:test/test.dart';
import '../app/PlayerArt.dart';

void main() {
  final p = <String, dynamic>{
    'id': 1,
    'name_full': '選手',
    'id_team': 7,
    'uniform_number': '00'
  };
  test(
      'transfer and uniform changes invalidate artwork but unrelated stats do not',
      () {
    final original = PlayerArt.fingerprint(p);
    expect(PlayerArt.fingerprint({...p, 'id_team': 8}), isNot(original));
    expect(
        PlayerArt.fingerprint({...p, 'uniform_number': '0'}), isNot(original));
    expect(PlayerArt.fingerprint({...p, 'year_retire': 2026}), isNot(original));
    expect(PlayerArt.fingerprint({...p, 'flg_delete': true}), isNot(original));
    expect(PlayerArt.fingerprint({...p, 'batting_average': .3}), original);
  });
  test('deleted and retired players are not active for artwork', () {
    expect(PlayerArt.active(p), isTrue);
    expect(PlayerArt.active({...p, 'flg_delete': true}), isFalse);
    expect(
        PlayerArt.active({...p, 'year_retire': DateTime.now().year}), isFalse);
  });
}
