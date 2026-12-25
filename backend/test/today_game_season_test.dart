import 'package:test/test.dart';
import '../app/TodayGameSeason.dart';
import '../app/FetchMLB.dart';

void main() {
  for (final org in ['npb', 'mlb']) {
    final games = <Map<String, dynamic>>[
      for (var i = 0; i < 4; i++) {
        'id': i + 1, 'date': '2026-10-${24 + i}',
        'code_game': org == 'npb' ? 'JS' : 'WS',
        'state': '試合終了', 'score_home': 3, 'score_away': 1,
        'id_team_home': 1, 'id_team_away': 2,
      },
      {'date': '2026-11-01', 'code_game': org == 'npb' ? 'JS' : 'WS'},
      {'date': '2027-02-20', 'code_game': 'OP'},
      {'date': '2027-03-26', 'code_game': 'NM'},
    ];
    test('$org clinching day active; pause across January until spring opener', () {
      expect(todayGamesPaused(games, DateTime(2026,10,27), org), isFalse);
      for (final day in [DateTime(2026,10,28), DateTime(2027,1,1), DateTime(2027,2,19)]) {
        expect(todayGamesPaused(games, day, org), isTrue);
      }
      expect(todayGamesPaused(games, DateTime(2027,2,20), org), isFalse);
      expect(todayGamesPaused(games, DateTime(2027,3,1), org), isFalse);
    });
    test('$org unknown opener pauses; undecided championship stays active', () {
      expect(todayGamesPaused(games.take(4).toList(), DateTime(2027,1,1), org), isTrue);
      expect(todayGamesPaused(games.take(3).toList(), DateTime(2026,10,28), org), isFalse);
    });
  }
  test('MLB spring schedule recognized', () {
    expect(FetchMLB.mlbGameCode('スプリングトレーニング', 3, 3), 'OP');
    expect(FetchMLB.mlbGameCode('Spring Training', 3, 4), 'OP');
  });
}
