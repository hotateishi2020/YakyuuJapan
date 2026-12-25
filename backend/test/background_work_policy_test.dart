import 'package:test/test.dart';
import '../app/BackgroundWorkPolicy.dart';
void main() {
  test('local SSH development does not duplicate Ubuntu workers by default', () {
    expect(backgroundWorkersEnabled(localSshDatabase:true),isFalse);
    expect(backgroundWorkersEnabled(localSshDatabase:false),isTrue);
  });
  test('explicit opt in and opt out work independently of connection location', () {
    expect(backgroundWorkersEnabled(localSshDatabase:true,override:'1'),isTrue);
    expect(backgroundWorkersEnabled(localSshDatabase:false,override:'0'),isFalse);
    expect(()=>backgroundWorkersEnabled(localSshDatabase:false,override:'typo'),throwsFormatException);
  });
}
