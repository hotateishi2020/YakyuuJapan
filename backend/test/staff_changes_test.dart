import 'package:test/test.dart';
import '../app/StaffChanges.dart';

void main() {
  test('最新人事を球団別に採用し、選手名簿は変更しない', () {
    final roster = [{'name': '現役選手'}];
    final teams = <Map<String, dynamic>>[{'name_team': '阪神', 'roster': roster}, {'name_team': '巨人'}];
    final event = <String, dynamic>{'season': 2026, 'team': '阪神', 'name': '指導者',
      'date': '2026-10-20', 'status': '配置転換', 'role': '二軍監督', 'source_url': 'https://example.com/staff'};
    StaffChanges.apply(teams, [
      {...event, 'date': '2026-10-21', 'role': '一軍ヘッドコーチ'}, event,
      {...event, 'season': 2025, 'name': '前年度'},
      {...event, 'source_url': '', 'name': '出典なし'},
      {...event, 'status': '検討', 'name': '未確定'},
    ], 2026);
    final staff = teams.first['staff_changes'] as List;
    expect(staff, hasLength(1));
    expect(staff.single['role'], '一軍ヘッドコーチ');
    expect(teams.last['staff_changes'], isEmpty);
    expect(teams.first['roster'], same(roster));
    StaffChanges.apply(teams, [], 2026);
    expect(teams.first['staff_changes'], isEmpty);
  });
  test('収録データを12球団へ割り当てる', () {
    final teams = <Map<String, dynamic>>[
      for (final name in ['巨人', '阪神', 'DeNA', '広島', 'ヤクルト', '中日',
        'ソフトバンク', '日本ハム', 'ロッテ', '楽天', 'オリックス', '西武']) {'name_team': name},
    ];
    StaffChanges.attach(teams, 2026);
    for (final team in teams) {
      expect(team['staff_changes'], isNotEmpty, reason: '${team['name_team']}');
    }
    StaffChanges.attach(teams, 2024);
    expect(teams.every((t) => (t['staff_changes'] as List).isEmpty), isTrue);
  });
}
