import 'favorite_team.dart';

const _npbTeams = {
  '巨人': 1, '阪神': 2, '中日': 3, 'DeNA': 4, '広島': 5, 'ヤクルト': 6,
  'ソフトバンク': 7, '日本ハム': 8, 'ロッテ': 9, '西武': 10, 'オリックス': 11, '楽天': 12,
};

/// The same preference applies to HOME weeks/months and the league calendar.
/// Other events remain visible even when no favorite team is configured.
bool calendarEventVisible(Map<String, dynamic> event) {
  final title = '${event['title_event'] ?? ''}';
  final code = '${event['calendar_code'] ?? ''}';
  final camp = ['npb_autumn_camp', 'npb_spring_camp', 'mlb_spring'].contains(code) ||
      RegExp(r'キャンプ|秋季練習|秋季トレーニング|spring\s*training|fall\s*camp', caseSensitive: false).hasMatch(title);
  if (!camp) return true;
  final name = '${event['camp_team'] ?? event['name_team'] ?? title}';
  final npb = code.startsWith('npb_') ||
      '${event['event_category'] ?? ''}'.toLowerCase() == 'npb';
  final inferredTeam = npb ? _npbTeams.keys.where((t) => sameFavoriteTeamName(t, name)).firstOrNull : null;
  final teamId = int.tryParse('${event['camp_team_id'] ?? event['id_team'] ?? ''}') ?? _npbTeams[inferredTeam];
  return favoriteTeamOption([event], id: (_) => teamId, name: (_) => name) != null;
}
