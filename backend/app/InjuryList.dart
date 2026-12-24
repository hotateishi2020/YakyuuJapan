import 'package:postgres/postgres.dart';

/// 12球団の故障者リスト。復帰予定は「不明」「今期絶望」「全治N週間」などに揃える。
/// 登録済みの故障者情報を読み込む。外部AIによる自動調査は行わない。
class InjuryList {
  static Future<void> ensureSchema(Connection conn) async {
    final rows = await conn.execute("SELECT column_name FROM information_schema.columns WHERE table_schema='public' AND table_name='m_player'");
    final existing = rows.map((r) => '${r[0]}').toSet();
    for (final column in <String, String>{
      'txt_injury': "varchar(40) NOT NULL DEFAULT ''",
      'txt_position': "varchar(16) NOT NULL DEFAULT ''",
      'flg_injury': 'boolean NOT NULL DEFAULT FALSE',
    }.entries) {
      if (!existing.contains(column.key)) await conn.execute('ALTER TABLE m_player ADD COLUMN IF NOT EXISTS ${column.key} ${column.value}');
    }
    await conn.execute('CREATE TABLE IF NOT EXISTS t_player_injury_details (id_player integer PRIMARY KEY, payload jsonb NOT NULL)');
  }

  static String compactName(String raw) {
    return raw.replaceAll(RegExp(r'[■\s　]'), '').trim();
  }

  /// 表の「復帰予定・全治」を短い期間表記にする。
  static String periodLabel(String raw) {
    final text = raw.replaceAll(RegExp(r'\s+'), '').trim();
    if (text.isEmpty) return '不明';
    if (text.contains('今季絶望') || text.contains('今期絶望')) return '今期絶望';
    final weekRange = RegExp(r'全治(\d+)[〜～~\-ー](\d+)週間').firstMatch(text);
    if (weekRange != null) return '全治${weekRange.group(1)}〜${weekRange.group(2)}週間';
    final weeks = RegExp(r'全治(\d+)週間').firstMatch(text);
    if (weeks != null) return '全治${weeks.group(1)}週間';
    final monthRange = RegExp(r'全治(\d+)[〜～~\-ー](\d+)ヶ?月').firstMatch(text);
    if (monthRange != null) return '全治${monthRange.group(1)}〜${monthRange.group(2)}ヶ月';
    final months = RegExp(r'全治(\d+)ヶ?月').firstMatch(text);
    if (months != null) return '全治${months.group(1)}ヶ月';
    if (text.contains('不明')) return '不明';
    if (text.contains('長期')) return '長期見込';
    return text.length > 20 ? text.substring(0, 20) : text;
  }

  /// Display requests only read registered data, including older schemas.
  static Future<List<Map<String, dynamic>>> read(Connection conn, {required List<int> leagueIds}) async {
    final ready = await conn.execute("SELECT to_regclass('public.t_player_injury_details') IS NOT NULL");
    final hasDetails = ready.first[0] == true;
    final rows = await conn.execute("""
      SELECT p.id AS id_player, p.name_full AS name_player, p.id_team,
        t.name_short AS name_team, t.color_back, t.color_font, t.id_league,
        p.txt_injury AS return_period, ${hasDetails ? 'd.payload' : 'NULL::jsonb'} AS injury_info
      FROM m_player p JOIN m_team t ON t.id=p.id_team
      ${hasDetails ? 'LEFT JOIN t_player_injury_details d ON d.id_player=p.id' : ''}
      WHERE COALESCE(p.flg_injury, false) AND NOT COALESCE(p.flg_delete, false)
        AND t.id_league=ANY(\$1::int[])
        ${hasDetails ? "AND COALESCE(d.payload->>'source_url','') NOT LIKE '%my-favorite-giants.net%'" : ''}
      ORDER BY t.id_league, t.id, p.name_full, p.id
    """, parameters: [leagueIds]);
    return [for (final row in rows) (() {
      final map = row.toColumnMap();
      final raw = map.remove('injury_info');
      final info = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      return <String, dynamic>{...map, for(final key in ['injury','injured_at','return_at','estimated','checked_at']) if(info.containsKey(key)) key: info[key], 'return_at': info['return_at'] ?? map['return_period']};
    })()];
  }

  /// Remove only records attributable to the discontinued source.
  static Future<int> removeExcludedSource(Connection conn) async {
    await ensureSchema(conn);
    return conn.runTx((tx) async {
      final removed = await tx.execute("DELETE FROM t_player_injury_details WHERE payload->>'source_url' LIKE '%my-favorite-giants.net%' RETURNING id_player");
      if (removed.isNotEmpty) {
        await tx.execute("UPDATE m_player SET flg_injury=false,txt_injury='',updat=NOW() WHERE id=ANY(\$1::int[])", parameters: [removed.map((r) => r[0] as int).toList()]);
      }
      return removed.length;
    });
  }

}
