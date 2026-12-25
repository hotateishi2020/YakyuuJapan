import 'package:test/test.dart';
import '../app/TransferResearchRoutes.dart';
import '../app/TransferNews.dart';

void main() {
  test('worker token is mandatory and must match exactly', () {
    final token = 'a' * 48;
    expect(transferWorkerAuthorized('Bearer $token', token), isTrue);
    expect(transferWorkerAuthorized('Bearer other', token), isFalse);
    expect(transferWorkerAuthorized(null, token), isFalse);
    expect(transferWorkerAuthorized('Bearer short', 'short'), isFalse);
  });
  test(
      'retention wins regardless of input order and later speculation/declaration',
      () {
    final retained = <String, dynamic>{
      'name': '確定選手',
      'team': '阪神',
      'season': 2026,
      'state': 'retained',
      'type': 'contract',
      'date': '2026-11-01',
      'source_url': 'https://example.com/retained'
    };
    final rumors = [
      for (final state in ['considering', 'declared'])
        {...retained, 'date': '2026-11-02', 'state': state}
    ];
    for (final events in [
      [...rumors, retained],
      [retained, ...rumors]
    ]) {
      final teams = <Map<String, dynamic>>[
        {
          'id_team': 2,
          'name_team': '阪神',
          'roster': [
            {'name': '確定選手', 'player_key': 'retained'},
          ]
        }
      ];
      TransferNews.apply(teams, events, 2026);
      final player = (teams.single['roster'] as List).single;
      expect(player['contract_update']['state'], 'retained');
      expect(player['move_status'], '残留決定');
    }
  });
  test('AI output without matching article evidence cannot be imported',
      () async {
    final event = <String, dynamic>{
      'name': '確定選手',
      'team': '阪神',
      'season': 2026,
      'state': 'retained',
      'type': 'contract',
      'date': '2026-12-25',
      'source_url': 'https://www.hanshintigers.jp/news/test.html',
      'source_kind': 'official',
      'evidence': '阪神の確定選手は残留することが決定しました。'
    };
    final valid = await verifyTransferResearch(
        [event],
        DateTime.utc(2026, 12, 25, 8),
        (_) async => '<p>2026年12月25日 ${event['evidence']}</p>');
    expect(valid.accepted, hasLength(1));
    final invalid = await verifyTransferResearch([event],
        DateTime.utc(2026, 12, 25, 8), (_) async => '<p>別の選手の予想です</p>');
    expect(invalid.accepted, isEmpty);
    expect(invalid.rejected, hasLength(1));
  });
  test('untrusted sources are rejected without fetching', () async {
    var fetched = false;
    final result = await verifyTransferResearch([
      {'source_url': 'http://127.0.0.1/private'}
    ], DateTime.now(), (_) async {
      fetched = true;
      return '';
    });
    expect(fetched, isFalse);
    expect(result.accepted, isEmpty);
  });
}
