import 'dart:convert';
import 'dart:io';

import 'StrengthUsage.dart';

/// Staff appointments are separate from player rosters and contracts.
class StaffChanges {
  static void attach(List<Map<String, dynamic>> teams, int year) {
    final root = Directory('data').existsSync() ? 'data' : 'backend/data';
    final file = File('$root/staff-changes-$year.json');
    apply(teams, file.existsSync() ? usageMaps(jsonDecode(file.readAsStringSync())) : [], year);
  }

  static void apply(List<Map<String, dynamic>> teams, List<Map<String, dynamic>> events, int year) {
    for (final team in teams) {
      final latest = <String, Map<String, dynamic>>{};
      for (final event in events) {
        if (usageInt(event['season']) != year || event['team'] != team['name_team'] ||
            '${event['name'] ?? ''}'.trim().isEmpty ||
            !['http', 'https'].contains(Uri.tryParse('${event['source_url']}')?.scheme) ||
            !['就任', '退任', '退団', '配置転換', '役職変更', '契約終了', '契約満了'].contains(event['status'])) continue;
        final date = DateTime.tryParse('${event['date']}');
        if (date == null || date.year != year) continue;
        final key = '${event['name']}'.replaceAll(RegExp(r'[\s　]'), '');
        final old = latest[key];
        if (old == null || '${event['date']}'.compareTo('${old['date']}') >= 0) {
          latest[key] = Map<String, dynamic>.from(event);
        }
      }
      team['staff_changes'] = latest.values.toList()
        ..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    }
  }
}
