import 'TodayGameSeason.dart';
import 'GameBench.dart';
import 'PitcherChangeRepair.dart';
import 'PlayerIdentity.dart';
import 'FetchMLB.dart';
import 'GameLiveBrief.dart';
import 'package:http/http.dart' as http;

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'AppSql.dart';
import 'MlbProfileStats.dart';
import 'ClinchedGames.dart';
import 'MlbScheduleReconcile.dart';
import 'InjuryList.dart';
import 'RegisteredPosition.dart';
import '../tools/Postgres.dart';
import '../tools/StringTool.dart';
import '../tools/DateTimeTool.dart';
import '../tools/DBModel.dart';
import 'DB/m_player.dart';
import 'DB/m_player_career.dart';
import 'DB/t_game_details.dart';
import 'BoxScore.dart';
import 'LiveText.dart';
import 'DB/t_game_summary.dart';
import 'DB/t_stats_player.dart';
import 'DB/t_stats_player_latest.dart';
import 'DB/t_game.dart';
import 'DB/m_stadium.dart';
import 'DB/t_stats_team.dart';
import 'package:intl/intl.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'BirthPlaceRegistry.dart';
import 'DisplaySnapshot.dart';
import 'GameFetchSchedule.dart';
import 'JapanClock.dart';
import 'StadiumImages.dart';
import 'GameStatsLoad.dart';
import 'OrgLeague.dart';
import 'Postseason.dart';
import 'Value.dart';
import 'YahooTeamNames.dart';
import 'YahooHtml.dart';
import 'PlayerName.dart';

/// 「18:00」や「18：00」を、その日の開始時刻にする。読めなければ null。
DateTime? gameStartOn(String date, String raw) {
  final match = RegExp(r'(\d{1,2})\s*[:：]\s*(\d{2})').firstMatch(raw);
  if (match == null) return null;
  final hour = match.group(1)!.padLeft(2, '0');
  final minute = match.group(2)!;
  return DateTime.tryParse('$date $hour:$minute:00');
}

/// 出場成績の投手表、先頭列の勝・敗・H・S。
String pitcherDecisionCode(String mark) {
  if (mark.contains('勝')) return Value.CodeGameResultPitcher.WIN;
  if (mark.contains('敗') || mark.contains('負')) return Value.CodeGameResultPitcher.LOSE;
  if (mark.contains('Ｓ') || mark.contains('セーブ') || mark.contains('S')) return Value.CodeGameResultPitcher.SAVE;
  if (mark.contains('H') || mark.contains('ホールド')) return Value.CodeGameResultPitcher.HOLD;
  return '';
}

class FetchURL {
  static String decodeHtmlResponse(http.Response res) => _decodeHtml(res);

  /// Yahoo 試合URLの index/top/stats/text を目的ページへ揃える（NPB・MLB共通）。
  static String gamePageHref(String href, String kind) {
    var path = href.trim();
    for (final from in const ['index', 'top', 'stats', 'text', 'score']) {
      if (path.contains(from)) {
        path = path.replaceFirst(from, kind);
        break;
      }
    }
    return path;
  }

  static bool _veloColumnReady = false;
  static bool _veloColumnSkip = false;
  static bool _appColumnsReady = false;
  static bool _appColumnsSkip = false;
  static bool _imageSeedStarted = false;
  static Future<void>? _veloFlight;
  static Future<void>? _appColumnsFlight;
  static const Duration schemaEnsureTimeout = Duration(seconds: 8);

  static Future<Set<String>> _columnNames(Connection c, String table) async {
    final rows = await c.execute(
      '''
        SELECT column_name::text
        FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = \$1
      ''',
      parameters: [table],
    );
    return {for (final row in rows) '${row[0]}'.toLowerCase()};
  }

  static Future<void> _addColumnIfMissing(
    Connection c,
    String table,
    String column,
    String ddl,
  ) async {
    final have = await _columnNames(c, table);
    if (have.contains(column.toLowerCase())) return;
    await c.execute("SET lock_timeout = '2s'");
    try {
      await c.execute(ddl);
    } finally {
      try {
        await c.execute("SET lock_timeout = '0'");
      } catch (_) {}
    }
  }

  static Future<void> _runOnce({
    required bool ready,
    required bool skipped,
    required Future<void>? flight,
    required void Function(Future<void>? next) setFlight,
    required void Function() markSkipped,
    required Future<void> Function(Connection c) run,
  }) async {
    if (ready || skipped) return;
    final existing = flight;
    if (existing != null) {
      try {
        await existing.timeout(schemaEnsureTimeout);
      } on TimeoutException {
        // 初期表示は待たない。進行中の DDL は裏で続け、接続は切らない。
      }
      return;
    }
    final done = Completer<void>();
    setFlight(done.future);
    try {
      // ALTER は呼び出し元のトランザクションに載せない。
      // scrape 中に AccessExclusiveLock が残ると初期表示の SELECT が止まる。
      await Postgres.withConnection(run, urgent: true);
      done.complete();
    } catch (e, st) {
      setFlight(null);
      done.completeError(e, st);
      rethrow;
    }
  }

  static void kickSchemaEnsures() {
    unawaited(ensureGameDetailsVelo());
    unawaited(() async {
      await ensureAppColumns();
      unawaited(seedStadiumImagesAndTeamColors());
    }());
  }

  /// 球場画像パスを補完。チームカラーは管理済みの m_team の値を保持する。
  static Future<void> seedStadiumImagesAndTeamColors() async {
    if (_imageSeedStarted) return;
    _imageSeedStarted = true;
    try {
      await Postgres.withConnection((c) async {
        await StadiumImages.seed(c);
      }, urgent: true);
    } catch (e, st) {
      _imageSeedStarted = false;
      print('stadium/team seed failed: $e\n$st');
    }
  }

  static Future<void> ensureGameDetailsVelo([Connection? conn]) async {
    if (_veloColumnReady || _veloColumnSkip) return;
    await _runOnce(
      ready: _veloColumnReady,
      skipped: _veloColumnSkip,
      flight: _veloFlight,
      setFlight: (next) => _veloFlight = next,
      markSkipped: () => _veloColumnSkip = true,
      run: (c) async {
        await _addColumnIfMissing(
          c,
          't_game_details',
          'int_velo',
          'ALTER TABLE t_game_details ADD COLUMN IF NOT EXISTS int_velo integer',
        );
        _veloColumnReady = true;
      },
    );
  }

  /// 国名「ドミニカ共和国」や長い試合状態が varchar 上限で落ちないようにする。
  static Future<void> ensureAppColumns([Connection? conn]) async {
    if (_appColumnsReady || _appColumnsSkip) return;
    await _runOnce(
      ready: _appColumnsReady,
      skipped: _appColumnsSkip,
      flight: _appColumnsFlight,
      setFlight: (next) => _appColumnsFlight = next,
      markSkipped: () => _appColumnsSkip = true,
      run: (c) async {
        // 列が既にあるときは information_schema だけ見て ALTER しない。
        // ADD COLUMN IF NOT EXISTS でも AccessExclusiveLock が付き、
        // 初期の試合 SELECT が待たされる。
        await GameStatsLoad.ensureColumn(c);
        await _addColumnIfMissing(
          c,
          't_game_summary',
          'int_batting_order',
          'ALTER TABLE t_game_summary ADD COLUMN IF NOT EXISTS int_batting_order integer NOT NULL DEFAULT 0',
        );
        await _addColumnIfMissing(
          c,
          't_game_summary',
          'code_position_from',
          "ALTER TABLE t_game_summary ADD COLUMN IF NOT EXISTS code_position_from varchar(8) NOT NULL DEFAULT ''",
        );
        await _addColumnIfMissing(
          c,
          't_game_details',
          'flg_fine_play',
          'ALTER TABLE t_game_details ADD COLUMN IF NOT EXISTS flg_fine_play BOOLEAN NOT NULL DEFAULT FALSE',
        );
        await _addColumnIfMissing(c, 't_game', 'txt_live_brief',
          "ALTER TABLE t_game ADD COLUMN IF NOT EXISTS txt_live_brief TEXT NOT NULL DEFAULT '{}'");
        await _addColumnIfMissing(
          c,
          't_game',
          'txt_lineup_announced',
          "ALTER TABLE t_game ADD COLUMN IF NOT EXISTS txt_lineup_announced TEXT NOT NULL DEFAULT ''",
        );
        await _addColumnIfMissing(
          c,
          't_system_log',
          'txt_detail',
          "ALTER TABLE t_system_log ADD COLUMN IF NOT EXISTS txt_detail TEXT NOT NULL DEFAULT ''",
        );
        await _addColumnIfMissing(
          c,
          't_system_log_error',
          'txt_detail',
          "ALTER TABLE t_system_log_error ADD COLUMN IF NOT EXISTS txt_detail TEXT NOT NULL DEFAULT ''",
        );
        await StadiumImages.ensureColumns(c);
        _appColumnsReady = true;
      },
    );
  }

  // Detect encoding (header/meta) and decode bytes accordingly (UTF-8 preferred)
  static String _decodeHtml(http.Response res) {
    final bytes = res.bodyBytes;
    String? charset;
    final ct = res.headers['content-type'] ?? res.headers['Content-Type'];
    if (ct != null) {
      final m = RegExp(r'charset=([A-Za-z0-9_\-]+)', caseSensitive: false).firstMatch(ct);
      if (m != null) charset = m.group(1)?.toLowerCase();
    }
    charset ??= _detectCharsetFromMeta(bytes);

    // Prefer UTF-8; otherwise fall back to latin1 to avoid exceptions
    if (charset == null || charset.contains('utf')) {
      return utf8.decode(bytes, allowMalformed: true);
    }
    // latin1 fallback (header/meta missing or unexpected values)
    return latin1.decode(bytes, allowInvalid: true);
  }

  static String? _detectCharsetFromMeta(Uint8List bytes) {
    final headLen = min(bytes.length, 4096);
    final head = latin1.decode(bytes.sublist(0, headLen), allowInvalid: true);
    final m = RegExp(r'charset\s*=\s*([A-Za-z0-9_\-]+)', caseSensitive: false).firstMatch(head);
    return m?.group(1)?.toLowerCase();
  }

  /// 試合トップの本塁打欄から、選手名 → 今季号数のリストを取り出す。
  static Map<String, List<int>> _parseHomerunTotalsFromTop(Document doc) {
    final totals = <String, List<int>>{};
    final section = doc.querySelector('#async-homerun') ?? doc.querySelector('#homerun');
    if (section == null) return totals;

    for (final td in section.querySelectorAll('td')) {
      final players = td.querySelectorAll('a.bb-gameTable__player');
      if (players.isEmpty) continue;

      var rest = StringTool.noSpace(td.text);
      for (var i = 0; i < players.length; i++) {
        final name = StringTool.noSpace(players[i].text.trim());
        if (name.isEmpty) continue;

        final start = rest.indexOf(name);
        var chunk = rest;
        if (start >= 0) {
          chunk = rest.substring(start + name.length);
          if (i + 1 < players.length) {
            final nextName = StringTool.noSpace(players[i + 1].text.trim());
            if (nextName.isNotEmpty) {
              final nextAt = chunk.indexOf(nextName);
              if (nextAt >= 0) {
                rest = chunk.substring(nextAt);
                chunk = chunk.substring(0, nextAt);
              }
            }
          }
        }

        final nums = <int>[
          for (final m in RegExp(r'(\d+)号').allMatches(chunk))
            if (int.tryParse(m.group(1) ?? '') != null) int.parse(m.group(1)!),
        ];
        if (nums.isNotEmpty) {
          totals.putIfAbsent(name, () => []).addAll(nums);
        }
      }
    }
    return totals;
  }

  /// 出場成績の打者名に、トップページで取った号数を "11, 12" 形式で結びつける。
  static String _homerunTotalForBatter(String batterName, int homerCount, Map<String, List<int>> totals) {
    if (homerCount <= 0 || totals.isEmpty) return '';
    final key = StringTool.noSpace(batterName);
    if (key.isEmpty) return '';

    final exact = totals[key];
    if (exact != null && exact.isNotEmpty) {
      return exact.join(', ');
    }

    String? best;
    var bestLen = 0;
    for (final name in totals.keys) {
      if (name.isEmpty) continue;
      final matched = key.startsWith(name) || name.startsWith(key);
      if (!matched) continue;
      if (name.length > bestLen) {
        bestLen = name.length;
        best = name;
      }
    }
    final nums = best == null ? null : totals[best];
    if (nums == null || nums.isEmpty) return '';
    return nums.join(', ');
  }

  /// 最終試合の翌日以降、来シーズン開幕日の前日までは公式戦の定期取得を止める。
  static Future<bool> isOfficialSeasonBreak(Connection conn) async {
    final rows = await conn.execute(
      AppSql.selectOfficialSeasonBreak(),
      parameters: [
        Value.SystemCode.Code.ADMIN,
        Value.SystemCode.Key.DATE_FINAL_GAME,
        Value.SystemCode.Key.DATE_OPEN_GAME,
      ],
    );
    if (rows.isEmpty) return false;
    final value = rows.first.toColumnMap()['flg_break'];
    if (value == true) return true;
    final text = '$value'.trim().toLowerCase();
    return text == 'true' || text == 't';
  }

  static Future<Response> fetchStatsTeamNPB(Connection conn) async {
    final url = Uri.parse('https://baseball.yahoo.co.jp/npb/standings/');
    final res = await http.get(url);

    if (res.statusCode != 200) {
      throw Exception('Failed to fetch standings');
    }

    final html = _decodeHtml(res);
    final document = parse(html);
    final htmlTables = document.querySelectorAll('table.bb-rankTable');
    var cnt = 0;
    List<t_stats_team> teams = [];

    for (final html_table in htmlTables) {
      if (cnt == 2) {
        break;
      }

      final htmlTeams = html_table.querySelectorAll('tbody tr');

      for (final html_team in htmlTeams) {
        final cells = html_team.querySelectorAll('td');
        if (cells.length >= 3) {
          var teamName = cells[1].text.trim();
          var rTeam = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [teamName]);
          if (rTeam.isEmpty) continue;
          var team = t_stats_team();
          team.id_league = cnt + 1;
          if (cells[0].text.trim() == '優勝') {
            team.int_rank = 1;
            team.game_behind = '優勝';
          } else {
            team.int_rank = int.tryParse(cells[0].text.trim()) ?? 0;
            team.game_behind = cells[7].text.trim();
          }

          team.year = DateTimeTool.getThisYear();
          team.id_team = rTeam.first.toColumnMap()['id'];
          team.int_game = int.tryParse(cells[2].text.trim()) ?? 0;
          team.int_win = int.tryParse(cells[3].text.trim()) ?? 0;
          team.int_lose = int.tryParse(cells[4].text.trim()) ?? 0;
          team.int_draw = int.tryParse(cells[5].text.trim()) ?? 0;
          team.int_rbi = int.tryParse(cells[9].text.trim()) ?? 0;
          team.int_homerun = int.tryParse(cells[11].text.trim()) ?? 0;
          team.int_sh = int.tryParse(cells[12].text.trim()) ?? 0;
          team.num_avg_batting = double.tryParse("0${cells[13].text.trim()}") ?? 0;
          team.num_era_total = double.tryParse(cells[14].text.trim()) ?? 0;
          teams.add(team);
          print('$teamNameの基本情報を登録します。');
        }
      } //for html各チーム
      cnt++;
    } //for htmlリーグ

    //先発防御率と中継ぎ防御率
    var urlsPitching = [];
    urlsPitching.add('https://baseballdata.jp/c/#');
    urlsPitching.add('https://baseballdata.jp/p/');
    var urlsDefence = [];
    final statsYear = DateTimeTool.getThisYear();
    urlsDefence.add('https://npb.jp/bis/$statsYear/stats/tmf_c.html');
    urlsDefence.add('https://npb.jp/bis/$statsYear/stats/tmf_p.html');

    for (int i = 0; i < 2; i++) {
      //先発防御率・中継ぎ防御率をスクレイピング
      print("🔷先発防御率・中継ぎ防御率をスクレイピングします。");
      final urlPitching = Uri.parse(urlsPitching[i]);
      final resPitching = await http.get(urlPitching);

      if (resPitching.statusCode != 200) {
        throw Exception('Failed to fetch standings');
      }

      final htmlPitching = _decodeHtml(resPitching);
      final document = parse(htmlPitching);
      final divs = document.querySelectorAll('body section.content-panel');
      final rows = divs[2].querySelectorAll('table.pitching-table tbody tr');

      for (final tr in rows) {
        print("🟢先発防御率・中継ぎ防御率をスクレイピングします。");
        final ths = tr.querySelectorAll('th');
        final tds = tr.querySelectorAll('td');
        if (ths.isEmpty || tds.length < 3) {
          print("continue");
          continue;
        }
        var teamName = ths[0].text.trim();
        if (teamName == '阪') {
          teamName = '神';
        } else if (teamName == 'D') {
          teamName = 'デ';
        }
        var pitchingRateStarter = tds[1].text.trim();
        var pitchingRateReliever = tds[2].text.trim();
        print("先発防御率：$pitchingRateStarter");
        print("中継ぎ防御率：$pitchingRateReliever");
        var rTeam = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [teamName]);
        if (rTeam.isEmpty) {
          // チーム名が一致しないケースはスキップ
          print('防御率のチーム名$teamNameに該当するデータが見つかりませんでした。');
          continue;
        }
        var idx = Postgres.findIndex(teams, 'id_team', rTeam.first.toColumnMap()['id']);
        if (idx < 0 || idx >= teams.length) {
          print('インデックスが見つかりませんでした。');
          continue;
        }
        teams[idx].num_era_starter = double.tryParse(pitchingRateStarter) ?? 0;
        teams[idx].num_era_relief = double.tryParse(pitchingRateReliever) ?? 0;
      }

      //チーム守備率をスクレイピング
      final urlDefence = Uri.parse(urlsDefence[i]);
      final resDefence = await http.get(urlDefence);

      if (resDefence.statusCode != 200) {
        print('チーム守備率のページを読めませんでした: $urlDefence');
        continue;
      }

      final htmlDefence = _decodeHtml(resDefence);
      final documentDefence = parse(htmlDefence);
      final rowsDefence = documentDefence.querySelectorAll('table tbody tr');

      for (final tr_defence in rowsDefence) {
        // 先頭行（ヘッダーなど）はスキップ
        // if (cnt < 2) {
        //   cnt++;
        //   continue;
        // }

        final tds = tr_defence.querySelectorAll('td');
        if (tds.length < 2) {
          continue;
        }

        var teamNameDefence = tds[0].text.trim();
        print("守備率チーム名：$teamNameDefence");
        var defenceRate = tds[1].text.trim();
        var rTeamDefence = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [StringTool.noSpace(teamNameDefence)]);

        print(teamNameDefence);
        print(defenceRate);

        if (rTeamDefence.isEmpty) {
          print('守備率のチーム名$teamNameDefenceに該当するデータが見つかりませんでした。');
          continue;
        }

        var idxDefence = Postgres.findIndex(teams, 'id_team', rTeamDefence.first.toColumnMap()['id']);
        if (idxDefence < 0 || idxDefence >= teams.length) {
          print('インデックスが見つかりませんでした。');
          continue;
        }
        teams[idxDefence].num_avg_fielding = double.tryParse(defenceRate) ?? 0;
      }
    }

    await Postgres.insertMulti(conn, teams);
    await DisplaySnapshot.refreshTeams(conn, DateTimeTool.getThisYear());
    return Response.ok('ok');
  }

  /// CS・日本シリーズの試合前情報・速報・終了成績を更新する。
  static Future<void> refreshRecentPostseasonDetails(Connection conn) async {
    await ensureGameDetailsVelo(conn);
    final now = JapanClock.now();
    final formatter = DateFormat('yyyy-MM-dd');
    for (var i = -2; i <= 5; i++) {
      final date = now.add(Duration(days: i));
      final formatted = formatter.format(date);
      if (await GameStatsLoad.skipPastSchedule(
        conn,
        org: 'npb',
        date: date,
        now: now,
        leagueIds: OrgKind.npb.leagueIds,
      )) {
        print('NPBポストシーズン $formatted は成績済のためスキップ');
        continue;
      }
      final url = Uri.parse('https://baseball.yahoo.co.jp/npb/schedule/?date=$formatted');
      try {
        final document = await YahooHtml.fetchDocument(url);
        final root = document.querySelector('#gm_card');
        if (root == null) continue;
        for (final section in root.querySelectorAll('section')) {
          final title = section.querySelector('.bb-score__title')?.text.trim() ?? '';
          if (!isPostseasonHeading(title)) continue;
          await _refreshStartedCards(conn, url, section, formatted);
        }
      } on YahooPageUnavailable catch (e) {
        print('ページが取得できないため試合読み込みを打ち切ります ($formatted): $e');
        break;
      } catch (e) {
        print('ポストシーズン一球速報の再取得に失敗しました ($formatted): $e');
      }
    }
  }

  static Future<void> _refreshStartedCards(
    Connection conn,
    Uri pageUrl,
    Element section,
    String date,
  ) async {
    final cards = section.querySelectorAll('li.bb-score__item');
    final items = cards.isNotEmpty ? cards : section.querySelectorAll('li');
    for (final card in items) {
      final href = card.querySelector('a')?.attributes['href']?.trim() ?? '';
      if (href.isEmpty) continue;
      final state = (card.querySelector('.bb-score__link')?.text.trim() ?? card.querySelector('.bb-score__status')?.text.trim() ?? '').trim();
      final started = state.contains('試合終了') || state.contains('回') || state.contains('終了') || state.contains('試合中');
      final homeName = YahooTeamNames.normalize(card.querySelector('.bb-score__homeLogo')?.text.trim() ?? '');
      final awayName = YahooTeamNames.normalize(card.querySelector('.bb-score__awayLogo')?.text.trim() ?? '');
      if (homeName.isEmpty || awayName.isEmpty) continue;
      final homeTeam = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [homeName]);
      final awayTeam = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [awayName]);
      if (homeTeam.isEmpty || awayTeam.isEmpty) continue;
      final idHome = homeTeam.first.toColumnMap()['id'] as int;
      final idAway = awayTeam.first.toColumnMap()['id'] as int;
      final existing = await Postgres.execute(conn, AppSql.selectGameOnDate(), data: [idHome, idAway, date]);
      if (existing.isEmpty) continue;
      final gameId = existing.first.toColumnMap()['id'] as int;
      final loaded = await GameStatsLoad.isLoaded(conn, gameId);
      final decisionsMissing = await GameStatsLoad.pitcherDecisionsMissing(conn, gameId);
      final refreshDetails = started && (GameStatsLoad.needsRefresh(finished: state.contains('試合終了'), loaded: loaded, live: GameStatsLoad.isLive(state)) || decisionsMissing);
      var summarySaved = false;
      try {
        summarySaved = await _syncPostseasonPitchers(
          conn,
          pageUrl,
          href,
          card,
          gameId,
          idHome,
          idAway,
          state: state,
          started: started,
          refreshLines: refreshDetails,
        );
      } catch (e) {
        print('ポストシーズンの投手を反映できませんでした ($awayName vs $homeName): $e');
      }
      if (!refreshDetails || !summarySaved) continue;
      try {
        await refreshGameDetails(conn, pageUrl, href, gameId, idHome, idAway, 0, 0, saveMaxVelo: state.contains('試合終了'));
        await GameStatsLoad.markIfComplete(conn, gameId, finished: state.contains('試合終了'));
      } on YahooPageUnavailable {
        rethrow;
      } catch (e) {
        print('試合詳細の再取得に失敗しました ($awayName vs $homeName): $e');
      }
    }
  }

  /// クライマックスは通常の試合ループに入らないため、先発・責任投手・投球成績をここで書く。
  static Future<bool> _syncPostseasonPitchers(
    Connection conn,
    Uri pageUrl,
    String href,
    Element card,
    int gameId,
    int idHome,
    int idAway, {
    required String state,
    required bool started,
    required bool refreshLines,
  }) async {
    var summarySaved = false;
    final presence = await Postgres.execute(conn, AppSql.selectGamePitcherPresence(), data: [gameId]);
    final row = presence.isEmpty ? <String, dynamic>{} : presence.first.toColumnMap();
    final haveHome = int.tryParse('${row['id_pitcher_home']}') ?? 0;
    final haveAway = int.tryParse('${row['id_pitcher_away']}') ?? 0;
    final haveLineup = '${row['txt_lineup_announced'] ?? ''}'.trim().length > 2;
    // The caller has already checked finished/unloaded or an active live viewer.
    // Do not suppress postseason batting/pitching lines until the game ends.
    final needLines = refreshLines;
    // 試合前・予告先発・見どころで先発が既にあれば、詳細ページは開かない。
    final awaitingLineup = !started && !haveLineup;
    final needPage = haveHome <= 0 || haveAway <= 0 || needLines || awaitingLineup || (started && !state.contains('試合終了'));
    if (!needPage && !started) {
      print('試合前で先発済みのため詳細ページは開きません (game=$gameId)');
    }
    var idPitcherHome = 0;
    var idPitcherAway = 0;
    var idPitcherWin = 0;
    var idPitcherLose = 0;
    var idPitcherSave = 0;
    if (needPage) {
      final topUrl = pageUrl.resolve(gamePageHref(href, 'top'));
      try {
        final doc = await YahooHtml.fetchDocument(topUrl);
        await saveGameTop(conn, doc, gameId, idHome, idAway, state);
        final starters = _starterNames(doc);
        idPitcherHome = await _playerIdOnTeam(conn, starters.$1, idHome);
        idPitcherAway = await _playerIdOnTeam(conn, starters.$2, idAway);
        final homeLabel = card.querySelector('.bb-score__homeLogo')?.text.trim() ?? '';
        final awayLabel = card.querySelector('.bb-score__awayLogo')?.text.trim() ?? '';
        final decisions = _decisionNames(doc, homeLabel: homeLabel, awayLabel: awayLabel);
        idPitcherWin = await _playerIdOnTeam(
            conn,
            decisions.win,
            decisions.winTeam == 'home'
                ? idHome
                : decisions.winTeam == 'away'
                    ? idAway
                    : 0);
        idPitcherLose = await _playerIdOnTeam(
            conn,
            decisions.lose,
            decisions.loseTeam == 'home'
                ? idHome
                : decisions.loseTeam == 'away'
                    ? idAway
                    : 0);
        idPitcherSave = await _playerIdOnTeam(
            conn,
            decisions.save,
            decisions.saveTeam == 'home'
                ? idHome
                : decisions.saveTeam == 'away'
                    ? idAway
                    : 0);
      } on YahooPageUnavailable {
        rethrow;
      } catch (e) {
        print('先発投手のページを読めませんでした: $e');
      }
      if (needLines) {
        try {
          final statsUrl = pageUrl.resolve(gamePageHref(href, 'stats'));
          final stats = await YahooHtml.fetchDocument(statsUrl);
          summarySaved = await FetchMLB.saveGameBoxSummary(conn, statsUrl, gameId, idHome, idAway, document: stats);
        } catch (e) {
          print('投手成績を読めませんでした: $e');
        }
      }
    }
    final scoreHome = int.tryParse(card.querySelector('.bb-score__score--left')?.text.trim() ?? '');
    final scoreAway = int.tryParse(card.querySelector('.bb-score__score--right')?.text.trim() ?? '');
    final homeMark = _cardDecision(card, home: true);
    final awayMark = _cardDecision(card, home: false);
    if (idPitcherWin <= 0) {
      idPitcherWin = await _playerIdOnTeam(conn, homeMark.win.isNotEmpty ? homeMark.win : awayMark.win, homeMark.win.isNotEmpty ? idHome : idAway);
    }
    if (idPitcherLose <= 0) {
      idPitcherLose = await _playerIdOnTeam(conn, homeMark.lose.isNotEmpty ? homeMark.lose : awayMark.lose, homeMark.lose.isNotEmpty ? idHome : idAway);
    }
    if (idPitcherSave <= 0) {
      idPitcherSave = await _playerIdOnTeam(conn, homeMark.save.isNotEmpty ? homeMark.save : awayMark.save, homeMark.save.isNotEmpty ? idHome : idAway);
    }
    await conn.execute(
      AppSql.updateGameCardPitchers(),
      parameters: [
        state,
        scoreHome ?? -1,
        scoreAway ?? -1,
        idPitcherHome,
        idPitcherAway,
        idPitcherWin,
        idPitcherLose,
        idPitcherSave,
        gameId,
      ],
    );
    return summarySaved;
  }

  static (String, String) _starterNames(Document doc) {
    final root = doc.querySelector('#strt_mem') ?? doc.querySelector('#strt_pit');
    if (root == null) return ('', '');
    final items = root.querySelectorAll('.bb-splits__item');
    final scopes = items.length >= 2 ? items : root.querySelectorAll('table');
    final names = <String>[];
    for (final scope in scopes) {
      final link = scope.querySelector('tbody tr a') ?? scope.querySelector('a');
      final name = link?.text.trim() ?? '';
      if (name.isEmpty) continue;
      names.add(name);
      if (names.length == 2) break;
    }
    return (names.isNotEmpty ? names[0] : '', names.length > 1 ? names[1] : '');
  }

  /// 既に取得したトップページを使う。成績表への追加アクセスはしない。
  static Future<void> saveGameTop(Connection conn, Document doc, int gameId, int home, int away, String state) async {
    if (gameId <= 0) return;
    await GameBench.save(conn, doc, gameId, home, away);
    final announced = _announcedLineup(doc, home, away);
    if (announced.isNotEmpty && !state.contains('回') && !state.contains('試合中') && !state.contains('終了')) {
      await conn.execute('UPDATE t_game SET txt_lineup_announced = \$1 WHERE id = \$2', parameters: [jsonEncode(announced), gameId]);
    }
    if (!state.contains('回') && !state.contains('試合中')) return;
    final teams = await Postgres.execute(conn, AppSql.selectTeamNamesByIds(), data: [home, away]);
    String label(int id) => teams.map((r) => r.toColumnMap()).where((r) => r['id'] == id).map((r) => '${r['name_short'] ?? ''}').firstOrNull ?? '';
    final brief = parseGameLiveBrief(doc, home: label(home), away: label(away));
    if (brief.isEmpty) return;
    await conn.execute("UPDATE t_game SET txt_live_brief = (COALESCE(NULLIF(txt_live_brief, ''), '{}')::jsonb || \$1::jsonb)::text WHERE id = \$2", parameters: [jsonEncode(brief), gameId]);
  }

  /// スタメン発表（#strt_mem）の打順。先発投手の表の次の表を打順として読む。
  static List<Map<String, dynamic>> _announcedLineup(Document doc, int idHome, int idAway) {
    final root = doc.querySelector('#strt_mem') ?? doc.querySelector('#strt_pit');
    if (root == null) return const [];
    final items = root.querySelectorAll('.bb-splits__item');
    if (items.length < 2) return const [];
    final result = <Map<String, dynamic>>[];
    for (var i = 0; i < 2; i++) {
      final team = i == 0 ? idHome : idAway;
      if (team <= 0) continue;
      final tables = items[i].querySelectorAll('table');
      final batting = tables.length > 1 ? tables.skip(1) : tables;
      for (final table in batting) {
        for (final tr in table.querySelectorAll('tr')) {
          final cells = tr.querySelectorAll('th, td');
          if (cells.length < 2) continue;
          var order = 0;
          var pos = '';
          var name = '';
          for (final cell in cells) {
            final text = cell.text.trim();
            final asOrder = int.tryParse(text);
            if (order == 0 && asOrder != null && asOrder >= 1 && asOrder <= 9) {
              order = asOrder;
              continue;
            }
            if (order > 0 && pos.isEmpty && _announcedPos(text).isNotEmpty && text.length <= 3) {
              pos = _announcedPos(text);
              continue;
            }
            final link = cell.querySelector('a')?.text.trim() ?? '';
            if (name.isEmpty && link.isNotEmpty) name = link;
          }
          if (order < 1 || name.isEmpty) continue;
          result.add({
            'id_team': team,
            'order': order,
            'players': [
              {'name': name, 'role': '', 'pos': pos, 'plays': '', 'rbi': 0, 'field_marks': ''},
            ],
          });
        }
      }
    }
    return result;
  }

  static String _announcedPos(String raw) {
    const short = {'投', '捕', '一', '二', '三', '遊', '左', '中', '右', '指'};
    final text = raw.trim();
    if (short.contains(text)) return text;
    return '';
  }

  static ({String win, String lose, String save, String winTeam, String loseTeam, String saveTeam}) _decisionNames(
    Document doc, {
    required String homeLabel,
    required String awayLabel,
  }) {
    var win = '';
    var lose = '';
    var save = '';
    var winTeam = '';
    var loseTeam = '';
    var saveTeam = '';
    String sideOf(String teamLabel) {
      if (teamLabel.isEmpty) return '';
      if (homeLabel.isNotEmpty && (teamLabel.contains(homeLabel) || homeLabel.contains(teamLabel))) return 'home';
      if (awayLabel.isNotEmpty && (teamLabel.contains(awayLabel) || awayLabel.contains(teamLabel))) return 'away';
      return '';
    }

    for (final row in doc.querySelectorAll('#async-resultPitcher tr')) {
      final label = row.querySelector('th')?.text.trim() ?? '';
      final name = row.querySelector('a')?.text.trim() ?? '';
      if (name.isEmpty) continue;
      final side = sideOf(row.querySelector('.bb-gameTable__team')?.text.trim() ?? '');
      if (label.contains('勝利')) {
        win = name;
        winTeam = side;
      } else if (label.contains('敗戦')) {
        lose = name;
        loseTeam = side;
      } else if (label.contains('セーブ')) {
        save = name;
        saveTeam = side;
      }
    }
    return (win: win, lose: lose, save: save, winTeam: winTeam, loseTeam: loseTeam, saveTeam: saveTeam);
  }

  static ({String win, String lose, String save}) _cardDecision(Element card, {required bool home}) {
    final box = card.querySelector(home ? '.bb-score__playerHome' : '.bb-score__playerAway');
    var win = '';
    var lose = '';
    var save = '';
    for (final item in box?.querySelectorAll('.bb-score__player') ?? const <Element>[]) {
      final text = item.text.trim();
      final name = text.replaceAll(RegExp(r'^[（(][^）)]+[）)]'), '').trim();
      if (name.isEmpty) continue;
      if (text.contains('勝')) {
        win = name;
      } else if (text.contains('敗')) {
        lose = name;
      } else if (text.contains('Ｓ') || text.contains('セーブ') || text.contains('(S)') || text.contains('（S）')) {
        save = name;
      }
    }
    return (win: win, lose: lose, save: save);
  }

  static Future<int> _playerIdOnTeam(Connection conn, String name, int teamId) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || teamId <= 0) return 0;
    final rows = await Postgres.execute(conn, AppSql.selectPlayerIdByNameOnTeam(), data: [StringTool.noSpace(trimmed), teamId]);
    if (rows.isEmpty) return 0;
    return int.tryParse('${rows.first.toColumnMap()['id']}') ?? 0;
  }


  static Future<bool> refreshTodayNPB() async {
    var keep = true;
    await Postgres.withConnection((conn) async {
      if (await pauseTodayGames(conn, 'npb')) {
        keep = false;
        return;
      }
      await ensureGameDetailsVelo(conn);
      await ensureAppColumns(conn);
      try {
        await Postgres.begin(conn);
      } catch (_) {}
      await fetchGamesNPB(conn, todayOnly: true);
      try {
        await Postgres.commit(conn);
      } catch (_) {}
      try {
        final today = DateFormat('yyyy-MM-dd').format(JapanClock.now());
        await DisplaySnapshot.refreshGames(conn, JapanClock.now().year, from: today, to: today);
      } catch (e) {
        print('今日の試合スナップショットを更新できませんでした: $e');
      }
      final key = DateFormat('yyyy-MM-dd').format(JapanClock.now());
      keep = !await GameStatsLoad.isDateFullyLoaded(conn, key, OrgKind.npb.leagueIds);
    });
    return keep;
  }

  /// 明日以降の日程カードを見て、表示が変わった試合だけ取り直す。
  static Future<void> refreshFutureIfChanged() async {
    final changed = <String>{};
    await Postgres.withConnection((conn) async {
      try {
        await Postgres.begin(conn);
      } catch (_) {}
      await fetchGamesNPB(conn, futureOnly: true, reloadedDates: changed);
      try {
        await Postgres.commit(conn);
      } catch (_) {}
      if (changed.isEmpty) return;
      final days = changed.toList()..sort();
      try {
        await DisplaySnapshot.refreshGames(conn, JapanClock.now().year, from: days.first, to: days.last);
      } catch (e) {
        print('未来の試合スナップショットを更新できませんでした: $e');
      }
    });
  }

  /// Same browser-independent preflight as MLB; retain completed game records.
  static Future<void> refreshNearSchedule() async {
    await Postgres.withConnection((conn) async {
      await Postgres.begin(conn);
      try {
        await fetchGamesNPB(conn, nearDaysOnly: true);
        await Postseason.sync(conn);
        await Postgres.commit(conn);
      } catch (_) {
        await Postgres.rollback(conn);
        rethrow;
      }
      for (final day in GameFetchSchedule.recheckDates(JapanClock.now())) {
        final key = DateFormat('yyyy-MM-dd').format(day);
        await DisplaySnapshot.refreshGames(conn, day.year, from: key, to: key);
      }
    });
  }

  static Future<Response> fetchGamesNPB(
    Connection conn, {
    bool todayOnly = false,
    bool nearDaysOnly = false,
    bool futureOnly = false,
    Set<String>? reloadedDates,
  }) async {
    final todayPaused = await pauseTodayGames(conn, 'npb');
    if (!futureOnly && !nearDaysOnly && todayPaused) {
      return Response.ok('offseason', headers: {'x-offseason': '1'});
    }
    GameFetchSchedule.armFutureWatch('npb', refreshFutureIfChanged);
    await ensureGameDetailsVelo(conn);
    final now = JapanClock.now();
    final includeFuture = futureOnly || (!todayOnly && GameFetchSchedule.takeFuture('npb', now));
    if (!futureOnly && !todayOnly && !includeFuture) {
      print('NPB明日以降は${GameFetchSchedule.futureInterval.inMinutes}分以内のためスキップ');
    }
    final today = DateTime(now.year, now.month, now.day);
    final listDate = nearDaysOnly
        ? GameFetchSchedule.recheckDates(now)
        : futureOnly
            ? [for (var i = 1; i <= 10; i++) today.add(Duration(days: i))]
            : todayOnly
                ? [today]
                : [
                    now,
                    for (var i = -2; i <= 10; i++)
                      if (i != 0 && (includeFuture || i <= 0)) now.add(Duration(days: i)),
                  ];

    for (var date in listDate) {
      final formatter = DateFormat('yyyy-MM-dd');
      final formatted = formatter.format(date);
      final isToday = formatted == formatter.format(now);
      if (isToday && todayPaused) continue;
      var lockedToday = false;
      if (isToday && !todayOnly) {
        if (GameFetchSchedule.isTodayBusy('npb')) {
          print('NPB $formatted は取得中のためスキップ');
          continue;
        }
        GameFetchSchedule.markTodayBusy('npb', true);
        lockedToday = true;
      }
      try {
        if (await GameStatsLoad.skipPastSchedule(
          conn,
          org: 'npb',
          date: date,
          now: now,
          leagueIds: OrgKind.npb.leagueIds,
        )) {
          print('NPB $formatted は成績済のためスキップ');
          continue;
        }
        print("$dateの試合を取得します。");
        var urlString = 'https://baseball.yahoo.co.jp/npb/schedule/?date=';
        final url = Uri.parse(urlString + formatted);
        final res = await http.get(url);
        print(urlString + formatted);

        if (res.statusCode >= 500) {
          throw YahooPageUnavailable(res.statusCode, url);
        }
        if (res.statusCode != 200) {
          throw Exception('Failed to fetch standings');
        }

        try {
          final document = parse(_decodeHtml(res));
          if (await reconcileNpbSchedule(conn, formatted, document) > 0) reloadedDates?.add(formatted);
          final cardsRoot = document.querySelector('#gm_card');
          if (cardsRoot == null) {
            print('この日の試合カードはありません。');
            if (GameFetchSchedule.isPastDay(date, now)) {
              await GameStatsLoad.rememberPastDateIfSettled(
                conn,
                org: 'npb',
                date: formatted,
                leagueIds: OrgKind.npb.leagueIds,
                emptySchedule: true,
              );
            }
            continue;
          }
          final leagues = cardsRoot.querySelectorAll('section');

          for (var league in leagues) {
            final sectionTitle = league.querySelector('.bb-score__title')?.text.trim() ?? '';
            if (isPostseasonHeading(sectionTitle)) {
              await _refreshStartedCards(conn, url, league, formatted);
              if (GameFetchSchedule.isFutureDay(date, now)) {
                final wrote = await Postseason.syncSection(conn, formatted, league, onlyIfChanged: true);
                if (wrote) reloadedDates?.add(formatted);
              }
              continue;
            }
            DateTime datetimeGamestart = DateTime.now();

            final lists = league.querySelectorAll('ul');
            if (lists.isEmpty) {
              continue;
            }
            var cards = lists[0].querySelectorAll('li');

            for (var card in cards) {
              var idStadium = 0;
              var idTeamHome = 0;
              var idTeamAway = 0;
              var idPitcherHome = 0;
              var idPitcherAway = 0;
              var scoreHome = -1;
              var scoreAway = -1;
              var matchState = '';
              var nameTeamHome = '';
              var nameTeamAway = '';
              var idPitcherWin = 0;
              var idPitcherLose = 0;
              var idPitcherSave = 0;
              var homeLeague = 0;
              var awayLeague = 0;
              var homerunTotals = <String, List<int>>{};
              Document? gameTop;

              if (card.querySelectorAll('a').isEmpty) {
                continue;
              }
              var urlHref = card.querySelectorAll('a')[0].attributes['href']?.trim() ?? '';
              final futureDay = GameFetchSchedule.isFutureDay(date, now);
              final cardKey = 'npb|$formatted|$urlHref';
              final fingerprint = GameFetchSchedule.normalizeCard(urlHref, card.text);
              if (!nearDaysOnly && futureDay && GameFetchSchedule.futureCardUnchanged(cardKey, fingerprint)) {
                continue;
              }

              try {
                var urlDetail = url.resolve(urlHref.replaceFirst('index', 'top'));

                final resDetail = await http.get(urlDetail);

                if (resDetail.statusCode >= 500) {
                  throw YahooPageUnavailable(resDetail.statusCode, urlDetail);
                }
                if (resDetail.statusCode != 200) {
                  throw Exception('Failed to fetch standings');
                }

                final docDetail = parse(_decodeHtml(resDetail));
                gameTop = docDetail;
                final boards = docDetail.querySelectorAll('#gm_brd');
                if (boards.isEmpty) {
                  print('試合情報がないためスキップします。');
                  continue;
                }
                final match = boards[0];
                final info = match.querySelector('#async-gameCard');
                final timeNode = info?.querySelector('time') ?? match.querySelector('time');
                final timeText = timeNode?.text.trim() ?? '';
                var parsedStart = gameStartOn(formatted, timeText);
                final stadiumSource = info ?? timeNode?.parent;
                final stadiumText = stadiumSource?.nodes.last.text?.replaceAll(RegExp(r'\s+'), '') ?? '';
                final nameStadium = stadiumText;

                final teamLinks = match.querySelector('#async-gameDetail')?.querySelectorAll('a') ?? [];
                if (teamLinks.length < 2) {
                  print('対戦カードが未定のためスキップします。');
                  continue;
                }

                final a = match.querySelectorAll('#async-gameDetail')[0];
                final b = a..querySelectorAll('div')[0];
                final c = b.querySelectorAll('a')[0];
                final d = c.querySelectorAll('span')[1];
                print(d.text.trim());
                final teamHome = match.querySelectorAll('#async-gameDetail')[0].querySelectorAll('div')[0].querySelectorAll('a')[0].querySelectorAll('span')[1].text.trim();
                final teamAway = match.querySelectorAll('#async-gameDetail')[0].querySelectorAll('div')[2].querySelectorAll('a')[0].querySelectorAll('span')[1].text.trim();
                nameTeamHome = teamHome;
                nameTeamAway = teamAway;

                try {
                  scoreHome = int.tryParse(
                        match.querySelectorAll('#async-gameDetail')[0].querySelectorAll('div')[1].querySelectorAll('p')[0].querySelectorAll('span')[0].text.trim(),
                      ) ??
                      -1;
                  scoreAway = int.tryParse(match.querySelectorAll('#async-gameDetail')[0].querySelectorAll('div')[1].querySelectorAll('p')[0].querySelectorAll('span')[2].text.trim()) ?? -1;
                  matchState = match.querySelectorAll('#async-gameDetail')[0].querySelectorAll('div')[1].querySelectorAll('p')[1].text.trim();
                } catch (e) {
                  print('試合前なのでスコアのスクレイピングは行いませんでした。');
                }

                String pitcherHome = '';
                String pitcherAway = '';
                var flgNoPitcher = false;

                try {
                  pitcherHome = docDetail.querySelectorAll('#strt_mem')[0].querySelectorAll('section')[0].querySelectorAll('div')[0].querySelectorAll('section')[0].querySelectorAll('table')[0].querySelectorAll('tbody')[0].querySelectorAll('tr')[0].querySelectorAll('td')[2].querySelectorAll('a')[0].text.trim();

                  pitcherAway = docDetail.querySelectorAll('#strt_mem')[0].querySelectorAll('section')[0].querySelectorAll('div')[0].querySelectorAll('section')[1].querySelectorAll('table')[0].querySelectorAll('tbody')[0].querySelectorAll('tr')[0].querySelectorAll('td')[2].querySelectorAll('a')[0].text.trim();

                  print("試合中もしくは試合後の先発投手を取得しました。");
                } catch (e) {
                  try {
                    pitcherHome = docDetail.querySelectorAll('#strt_pit')[0].querySelectorAll('div')[0].querySelectorAll('div')[0].querySelectorAll('section')[0].querySelectorAll('div')[1].querySelectorAll('div')[0].querySelectorAll('table')[0].querySelectorAll('tbody')[0].querySelectorAll('tr')[0].querySelectorAll('td')[2].querySelectorAll('a')[0].text.trim();

                    pitcherAway = docDetail.querySelectorAll('#strt_pit')[0].querySelectorAll('div')[0].querySelectorAll('div')[0].querySelectorAll('section')[1].querySelectorAll('div')[1].querySelectorAll('div')[0].querySelectorAll('table')[0].querySelectorAll('tbody')[0].querySelectorAll('tr')[0].querySelectorAll('td')[2].querySelectorAll('a')[0].text.trim();

                    print('試合前なので予告先発投手を取得しました。');
                  } catch (e) {
                    print('予告先発投手が発表されていないので詳細のスクレイピングは行いませんでした。');
                    flgNoPitcher = true;
                  }
                }

                //勝利投手、敗戦投手、セーブ投手を取得
                try {
                  var playersResult = docDetail.querySelectorAll('#async-resultPitcher table tbody tr');
                  if (playersResult.isEmpty) {
                    throw Exception('試合が終了していないので活躍投手のHTMLが存在しません。');
                  }
                  for (var player in playersResult) {
                    var nameTeamBlock = player.querySelectorAll('td')[0].querySelectorAll('span');

                    if (nameTeamBlock.isEmpty) {
                      continue;
                    }

                    var nameTeam = nameTeamBlock[0].text.trim();

                    print(nameTeam);

                    var result = player.querySelectorAll('th')[0].text.trim();
                    var hrefPlayer = player.querySelectorAll('td')[0].querySelectorAll('a')[0].attributes['href']?.trim() ?? '';

                    var urlPlayer = url.resolve(hrefPlayer);

                    final resPlayer = await http.get(urlPlayer);

                    if (resPlayer.statusCode != 200) {
                      throw Exception('Failed to fetch standings');
                    }

                    final docPlayer = parse(_decodeHtml(resPlayer));
                    final namePlayer = docPlayer.querySelectorAll('ruby.bb-profile__ruby')[0].text.split('（')[0].trim();
                    print(StringTool.noSpace(namePlayer));
                    final teamResult = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [nameTeam]);

                    final idTeamResult = teamResult.first.toColumnMap()['id'];
                    final resultPlayer = await Postgres.execute(conn, AppSql.selectPlayerWhereFullNameAndTeamID(), data: [StringTool.noSpace(namePlayer), idTeamResult]);
                    final idPlayerResult = resultPlayer.first.toColumnMap()['id'] as int;
                    await BirthPlaceRegistry.applyFromProfile(conn, idPlayerResult, docPlayer);

                    if (result == '勝利投手') {
                      idPitcherWin = idPlayerResult;
                      print("勝利投手を取得しました。");
                    } else if (result == '敗戦投手') {
                      idPitcherLose = idPlayerResult;
                      print("敗戦投手を取得しました。");
                    } else if (result == 'セーブ') {
                      idPitcherSave = idPlayerResult;
                      print("セーブ投手を取得しました。");
                    }
                    print('');
                  } //for players_result
                } catch (e) {
                  print('試合が終了していないので活躍選手を取得できませんでした。');
                }

                try {
                  homerunTotals = _parseHomerunTotalsFromTop(docDetail);
                  if (homerunTotals.isNotEmpty) {
                    print('本塁打号数を取得しました: $homerunTotals');
                  }
                } catch (e) {
                  print('本塁打号数を取得できませんでした。');
                }

                final resultTeamHome = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [teamHome]);

                idTeamHome = resultTeamHome.first.toColumnMap()['id'];
                homeLeague = int.tryParse('${resultTeamHome.first.toColumnMap()['id_league']}') ?? 0;

                final resultsTeamAway = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [teamAway]);

                idTeamAway = resultsTeamAway.first.toColumnMap()['id'];
                awayLeague = int.tryParse('${resultsTeamAway.first.toColumnMap()['id_league']}') ?? 0;

                if (parsedStart == null) {
                  final stored = await Postgres.execute(conn, AppSql.selectGameOnDate(), data: [idTeamHome, idTeamAway, formatted]);
                  if (stored.isEmpty) {
                    print('開始時刻が未定のためスキップします。');
                    continue;
                  }
                  final rawStart = stored.first.toColumnMap()['datetime_start'];
                  parsedStart = rawStart is DateTime ? rawStart : DateTime.tryParse('$rawStart');
                  if (parsedStart == null) {
                    print('開始時刻が未定のためスキップします。');
                    continue;
                  }
                  print('ページに開始時刻がないため、登録済みの開始時刻を使います。');
                }
                datetimeGamestart = parsedStart;

                if (flgNoPitcher == false) {
                  //先発投手が発表されている場合
                  try {
                    final resultPitcherHome = await conn.execute(AppSql.selectPlayerWhereFullNameAndTeamID(), parameters: [StringTool.noSpace(pitcherHome), idTeamHome]);
                    idPitcherHome = resultPitcherHome.first.toColumnMap()['id'];
                  } catch (e) {
                    final player = m_player();
                    if (pitcherHome.split(' ').length == 2) {
                      player.name_last = pitcherHome.split(' ')[0];
                      player.name_first = pitcherHome.split(' ')[1];
                      player.name_full = player.name_last + player.name_first;
                    } else {
                      player.name_last = pitcherHome;
                      player.name_full = pitcherHome;
                    }
                    print(player.toMap());
                    player.id_team = idTeamHome;
                    idPitcherHome = await Postgres.insert(conn, player);

                    print('未登録の選手が先発予定投手になっていたので選手情報を登録しました。');
                  }
                  try {
                    final resultPitcherAway = await conn.execute(AppSql.selectPlayerWhereFullNameAndTeamID(), parameters: [StringTool.noSpace(pitcherAway), idTeamAway]);
                    idPitcherAway = resultPitcherAway.first.toColumnMap()['id'];
                  } catch (e) {
                    final player = m_player();
                    if (pitcherAway.split(' ').length == 2) {
                      player.name_last = pitcherAway.split(' ')[0];
                      player.name_first = pitcherAway.split(' ')[1];
                      player.name_full = player.name_last + player.name_first;
                    } else {
                      player.name_last = pitcherAway;
                      player.name_full = pitcherAway;
                    }
                    print(player.toMap());
                    player.id_team = idTeamAway;

                    idPitcherAway = await Postgres.insert(conn, player);
                    print('未登録の選手が先発予定投手になっていたので選手情報を登録しました。');
                  }
                }

                final resultStadium = await Postgres.execute(conn, AppSql.selectStadium(), data: ['%$nameStadium%']);

                if (resultStadium.isEmpty) {
                  //DBに存在しないスタジアムの場合は新規登録する。
                  var stadium = m_stadium();
                  stadium.name_short = nameStadium;
                  stadium.id_team = idTeamHome;
                  final paths = StadiumImages.lookup(nameStadium);
                  stadium.path_image_inside = paths.inside;
                  stadium.path_image_outside = paths.outside;
                  idStadium = await Postgres.insert(conn, stadium);
                } else {
                  //DBに存在するスタジアムの場合
                  idStadium = resultStadium.first.toColumnMap()['id'];
                }
              } on YahooPageUnavailable {
                rethrow;
              } catch (e, stacktrace) {
                print(e);
                print(stacktrace);
                print('予想外のバグが発生しました。');
                continue;
              }
              final resultGame = await conn.execute(AppSql.selectExistsGame(), parameters: [idTeamHome, idTeamAway, datetimeGamestart]);

              final game = t_game();
              game.id_stadium = idStadium;
              game.id_team_home = idTeamHome;
              game.id_team_away = idTeamAway;
              game.id_pitcher_home = idPitcherHome;
              game.id_pitcher_away = idPitcherAway;
              game.datetime_start = datetimeGamestart;
              game.score_home = scoreHome;
              game.score_away = scoreAway;
              game.state = matchState;
              game.id_pitcher_win = idPitcherWin;
              game.id_pitcher_lose = idPitcherLose;
              game.id_pitcher_save = idPitcherSave;
              game.code_game = regularGameCode(sectionTitle, homeLeague, awayLeague);

              // チームID|選手名 → 出場成績の打席結果（中安、左２など）を打順どおり
              final boxPlays = <String, List<String>>{};
              var boxPlates = <BoxPlate>[];
              var summarySaved = false;
              var detailsSaved = false;
              if (resultGame.isEmpty) {
                //DBに同じ日付、同じ組み合わせの試合が登録されていない場合、新規登録する
                game.id = await Postgres.insert(conn, game);
                if (futureDay) {
                  GameFetchSchedule.rememberFutureCard(cardKey, fingerprint);
                  reloadedDates?.add(formatted);
                }
              } else {
                //DBに同じ日付、同じ組み合わせの試合が登録されている場合は更新する
                game.id = resultGame.first.toColumnMap()['id'];
                await Postgres.update(conn, game);
                if (futureDay) {
                  GameFetchSchedule.rememberFutureCard(cardKey, fingerprint);
                  reloadedDates?.add(formatted);
                }
              }
              await saveGameTop(conn, gameTop, game.id, idTeamHome, idTeamAway, matchState);
              {
                final loaded = await GameStatsLoad.isLoaded(conn, game.id);
                if (!GameStatsLoad.needsRefresh(finished: matchState.contains('試合終了'), loaded: loaded, live: GameStatsLoad.isLive(matchState))) {
                  print('NPB試合スキップ(成績済): $nameTeamAway vs $nameTeamHome');
                  continue;
                }
                //打席結果を取得
                print('打席結果を取得します。');
                try {
                  // js-scoreBord--3 table tbody tr 14列目以降
                  var urlStats = url.resolve(urlHref.replaceFirst('index', 'stats'));
                  print(urlStats);
                  final resStats = await http.get(urlStats);
                  if (resStats.statusCode != 200) {
                    throw Exception('Failed to fetch standings');
                  }
                  final docStats = parse(_decodeHtml(resStats));
                  boxPlays.addAll(_boxScorePlays(docStats, idTeamAway, idTeamHome));
                  boxPlates = parseBoxPlates(docStats, idTeamAway, idTeamHome);
                  var listGameSummary = <t_game_summary>[];

                  var gameSummaryAwayBatting = docStats.querySelectorAll('#async-gameBatterStats .bb-blowResultsTable table tbody tr');
                  if (gameSummaryAwayBatting.isEmpty) {
                    throw Exception('試合が開始していないので試合結果のHTMLが存在しません。');
                  }

                  // var idx_col = 0;
                  var idTeam = idTeamAway;
                  final battingTracker = BoxBattingOrderTracker();
                  for (var game_summary_away_row in gameSummaryAwayBatting) {
                    //もしrow直下にthがある場合はスキップ
                    if (game_summary_away_row.querySelectorAll('th').isNotEmpty) {
                      idTeam = idTeamHome;
                      battingTracker.reset();
                      continue;
                    }
                    var txtBatter = game_summary_away_row.querySelectorAll('td')[1].text.trim();
                    print("打者名：$txtBatter");
                    final resultPlayer = await Postgres.execute(conn, AppSql.selectPlayerWhereFullNameAndTeamID(), data: [StringTool.noSpace(txtBatter), idTeam]);
                    if (resultPlayer.isEmpty) {
                      print('未登録の選手が打者になっていたのでスキップします。');
                      continue;
                    }
                    final idPlayerResult = resultPlayer.first.toColumnMap()['id'];
                    final badge = game_summary_away_row.querySelectorAll('td').first.text;
                    final battingSlot = battingTracker.take(badge);

                    var gameSummary = t_game_summary();
                    gameSummary.id_game = game.id;
                    gameSummary.id_player = idPlayerResult;
                    gameSummary.int_batting_order = battingSlot.originalStarter ? battingSlot.order : 0;
                    gameSummary.code_position_from = boxBadgePosition(badge);
                    gameSummary.int_batting = int.tryParse(game_summary_away_row.querySelectorAll('td')[3].text.trim()) ?? 0;
                    gameSummary.int_homerun = int.tryParse(game_summary_away_row.querySelectorAll('td')[13].text.trim()) ?? 0;
                    gameSummary.int_hit1 = int.tryParse(game_summary_away_row.querySelectorAll('td')[5].text.trim()) ?? 0;
                    gameSummary.int_fourball = int.tryParse(game_summary_away_row.querySelectorAll('td')[8].text.trim()) ?? 0;
                    gameSummary.int_dead_batting = int.tryParse(game_summary_away_row.querySelectorAll('td')[9].text.trim()) ?? 0;
                    gameSummary.int_sacrifice = int.tryParse(game_summary_away_row.querySelectorAll('td')[10].text.trim()) ?? 0;
                    gameSummary.int_rbi = int.tryParse(game_summary_away_row.querySelectorAll('td')[6].text.trim()) ?? 0;
                    gameSummary.int_steal_base = int.tryParse(game_summary_away_row.querySelectorAll('td')[11].text.trim()) ?? 0;
                    gameSummary.int_error = int.tryParse(game_summary_away_row.querySelectorAll('td')[12].text.trim()) ?? 0;
                    gameSummary.txt_homerun_total = _homerunTotalForBatter(txtBatter, gameSummary.int_homerun, homerunTotals);
                    listGameSummary.add(gameSummary);
                    // print(game_summary.toMap());
                  }

                  //async-gamePitcherStats section table tbody tr
                  print('投手成績を取得します。');
                  var sections = docStats.querySelectorAll('#async-gamePitcherStats section');

                  var idTeamPitcher = idTeamAway;
                  for (var section in sections) {
                    var gameSummaryPitcher = section.querySelectorAll('table tbody tr');
                    if (gameSummaryPitcher.isEmpty) {
                      idTeamPitcher = idTeamHome;
                      continue;
                    }

                    final pitcherHeads = section.querySelectorAll('table thead th').map((cell) => cell.text.trim()).toList();
                    String cellOf(Element row, String header) {
                      final index = pitcherHeads.indexOf(header);
                      final cells = row.querySelectorAll('td');
                      if (index < 0 || index >= cells.length) return '';
                      return cells[index].text.trim();
                    }

                    for (var game_summary_pitcher_row in gameSummaryPitcher) {
                      final cells = game_summary_pitcher_row.querySelectorAll('td');
                      if (cells.length < 2) continue;
                      var codeResultPitcher = cells.first.text.trim();
                      var txtPitcher = cellOf(game_summary_pitcher_row, '選手名');
                      if (txtPitcher.isEmpty) txtPitcher = cells[1].text.trim();
                      print("投手名：$txtPitcher");
                      final resultPlayer = await Postgres.execute(conn, AppSql.selectPlayerWhereFullNameAndTeamID(), data: [StringTool.noSpace(txtPitcher), idTeamPitcher]);
                      if (resultPlayer.isEmpty) {
                        print('未登録の選手が投手になっていたのでスキップします。');
                        continue;
                      }
                      final idPlayerResult = resultPlayer.first.toColumnMap()['id'];

                      var gameSummaryPitcher = t_game_summary();
                      for (var game_summary in listGameSummary) {
                        if (game_summary.id_player == idPlayerResult) {
                          gameSummaryPitcher = game_summary;
                          listGameSummary.remove(game_summary);
                          break;
                        }
                      }

                      gameSummaryPitcher.code_result_pitcher = pitcherDecisionCode(codeResultPitcher);

                      gameSummaryPitcher.id_game = game.id;
                      gameSummaryPitcher.id_player = idPlayerResult;
                      gameSummaryPitcher.double_inning_pitch = double.tryParse(cellOf(game_summary_pitcher_row, '投球回')) ?? 0.0;
                      gameSummaryPitcher.int_pitch = int.tryParse(cellOf(game_summary_pitcher_row, '投球数')) ?? 0;
                      gameSummaryPitcher.int_hit = int.tryParse(cellOf(game_summary_pitcher_row, '被安打')) ?? 0;
                      gameSummaryPitcher.int_strike_out = int.tryParse(cellOf(game_summary_pitcher_row, '奪三振')) ?? 0;
                      gameSummaryPitcher.int_four = int.tryParse(cellOf(game_summary_pitcher_row, '与四球')) ?? 0;
                      gameSummaryPitcher.int_dead_pitching = int.tryParse(cellOf(game_summary_pitcher_row, '与死球')) ?? 0;
                      gameSummaryPitcher.int_balk = int.tryParse(cellOf(game_summary_pitcher_row, 'ボーク')) ?? 0;
                      gameSummaryPitcher.int_runs = int.tryParse(cellOf(game_summary_pitcher_row, '失点')) ?? 0;
                      gameSummaryPitcher.int_runs_earned = int.tryParse(cellOf(game_summary_pitcher_row, '自責点')) ?? 0;

                      listGameSummary.add(gameSummaryPitcher);
                    } //for row
                    idTeamPitcher = idTeamHome;
                  } //for sections

                  await Postgres.execute(conn, AppSql.deleteGameSummary(), data: [game.id]);
                  final lineScore = _parseLineScore(docStats, nameTeamHome, nameTeamAway);
                  if (lineScore != null) {
                    for (final summary in listGameSummary) {
                      summary.txt_scores_home = lineScore.scoresHome;
                      summary.txt_scores_away = lineScore.scoresAway;
                      summary.int_runs_home = lineScore.runsHome;
                      summary.int_runs_away = lineScore.runsAway;
                      summary.int_error_home = lineScore.errorsHome;
                      summary.int_error_away = lineScore.errorsAway;
                      summary.int_hit_home = lineScore.hitsHome;
                      summary.int_hit_away = lineScore.hitsAway;
                    }
                  }
                  await Postgres.insertMulti(conn, listGameSummary);
                  summarySaved = listGameSummary.isNotEmpty;
                  print('打席結果を登録しました。');
                } catch (e, stacktrace) {
                  print('打席結果のスクレイピングに失敗しました。');
                  print(stacktrace);
                }
              }
              if (game.id != 0 && GameStatsLoad.needsRefresh(
                  finished: matchState.contains('試合終了'), loaded: false,
                  live: GameStatsLoad.isLive(matchState))) {
                try {
                  await _saveGameLiveText(
                    conn,
                    url,
                    urlHref,
                    game.id,
                    idTeamHome,
                    idTeamAway,
                    idPitcherHome,
                    idPitcherAway,
                    boxPlates: boxPlates,
                    saveMaxVelo: matchState.contains('試合終了'),
                  );
                  detailsSaved = true;
                } catch (e, stacktrace) {
                  print('テキスト速報のスクレイピングに失敗しました。');
                  print(stacktrace);
                }
                if (boxPlays.isNotEmpty) {
                  try {
                    await _fillMissingDirections(conn, game.id, boxPlays);
                  } catch (e, stacktrace) {
                    print('出場成績からの打球方向の補完に失敗しました。');
                    print(stacktrace);
                  }
                }
                if (summarySaved && detailsSaved) await GameStatsLoad.markIfComplete(conn, game.id, finished: matchState.contains('試合終了'));
              }
            } //for card
          } //for league
        } on YahooPageUnavailable catch (e) {
          print('ページが取得できないため試合読み込みを打ち切ります ($formatted): $e');
          break;
        } catch (e, stacktrace) {
          print(e);
          print(stacktrace);
          print('スクレイピングに失敗しました。当日は試合がない場合があります。');
        }
        print('');
        print("$dateの試合を全て取得しました。");
        print('');
        if (GameFetchSchedule.isPastDay(date, now)) {
          await GameStatsLoad.rememberPastDateIfSettled(
            conn,
            org: 'npb',
            date: formatted,
            leagueIds: OrgKind.npb.leagueIds,
          );
        }
      } on YahooPageUnavailable catch (e) {
        print('ページが取得できないため試合読み込みを打ち切ります ($formatted): $e');
        break;
      } finally {
        if (lockedToday) {
          GameFetchSchedule.markTodayBusy('npb', false);
          GameFetchSchedule.scheduleTodayAgain('npb', refreshTodayNPB);
        }
      }
    } //for 今日から10日後
    await dropUnplayedClinchedGames(conn);
    return Response.ok('ok');
  }

  /// 出場成績を正本に、テキスト速報の補足を足して t_game_details を入れ直す。
  static Future<void> refreshGameDetails(
    Connection conn,
    Uri pageUrl,
    String urlHref,
    int gameId,
    int idTeamHome,
    int idTeamAway,
    int idPitcherHome,
    int idPitcherAway, {
    bool saveMaxVelo = true,
  }) async {
    if (!await GameStatsLoad.canFetchDetails(conn, gameId)) return;
    await ensureGameDetailsVelo(conn);
    var plates = <BoxPlate>[];
    final statsUrl = pageUrl.resolve(gamePageHref(urlHref, 'stats'));
    try {
      final doc = await YahooHtml.fetchDocument(statsUrl);
      plates = parseBoxPlates(doc, idTeamAway, idTeamHome);
      await _saveOfficialLineScore(conn, doc, gameId);
    } on YahooPageUnavailable {
      rethrow;
    }
    await _saveGameLiveText(
      conn,
      pageUrl,
      urlHref,
      gameId,
      idTeamHome,
      idTeamAway,
      idPitcherHome,
      idPitcherAway,
      boxPlates: plates,
      saveMaxVelo: saveMaxVelo,
    );
  }

  /// スポーツナビ（Yahoo）のテキスト速報を取り直し、t_game_details へ登録する。
  static Future<void> refreshLiveText(
    Connection conn,
    Uri pageUrl,
    String urlHref,
    int gameId,
    int idTeamHome,
    int idTeamAway,
    int idPitcherHome,
    int idPitcherAway,
  ) async {
    if (!await GameStatsLoad.canFetchDetails(conn, gameId)) return;
    return _saveGameLiveText(
      conn,
      pageUrl,
      urlHref,
      gameId,
      idTeamHome,
      idTeamAway,
      idPitcherHome,
      idPitcherAway,
    );
  }

  /// 出場成績の打席を入れ直し、テキスト速報からは打点・場面・盗塁・交代だけ足す。
  static Future<void> _writeBoxScoreDetails({
    required Connection conn,
    required int gameId,
    required List<BoxPlate> boxPlates,
    required ParsedLiveText? parsed,
    required int Function(String name, int teamId) playerId,
    required int idTeamHome,
    required int idTeamAway,
    required int idPitcherHome,
    required int idPitcherAway,
    required String homeShortest,
    required String homeShort,
    required String awayShortest,
    required String awayShort,
  }) async {
    final notes = parsed == null
        ? <LivePlateNote>[]
        : boxLiveNotes(
            parsed,
            idTeamHome: idTeamHome,
            idTeamAway: idTeamAway,
            idPitcherHome: idPitcherHome,
            idPitcherAway: idPitcherAway,
            playerId: playerId,
            resolveScore: (event, bottom, home, away) => _resolvedLiveScore(
              event,
              homeShortest,
              homeShort,
              awayShortest,
              awayShort,
              bottom: bottom,
              beforeHome: home,
              beforeAway: away,
            ),
          );

    final placed = attachLiveNotes(boxPlates, notes);
    applyBoxPlateScoring(boxPlates);
    final storedRows = await conn.execute(
      'SELECT * FROM t_game_details WHERE id_game = \$1 AND COALESCE(flg_delete, false) = false ORDER BY id',
      parameters: [gameId],
    );
    final storedVelocity = <int, int>{};
    for (final row in storedRows) {
      final map = row.toColumnMap();
      final pitcher = _detailInt(map['id_pitcher']);
      final velo = _detailInt(map['int_velo']);
      if (velo > (storedVelocity[pitcher] ?? 0)) storedVelocity[pitcher] = velo;
    }
    final storedBatting = <({int inning, bool bottom, String result, int batter, int runs, String state})>[];
    for (final row in storedRows) {
      final map = row.toColumnMap();
      final result = '${map['code_result'] ?? ''}';
      if (!livePlateFinishedResults.contains(result)) continue;
      storedBatting.add((
        inning: _detailInt(map['int_inning']),
        bottom: _detailBool(map['flg_bottom']),
        result: result,
        batter: _detailInt(map['id_batter']),
        runs: _detailInt(map['int_runs']),
        state: '${map['code_state_score'] ?? ''}',
      ));
    }
    for (final plate in boxPlates) {
      final batterId = playerId(plate.name, plate.teamId);
      if (batterId == 0) continue;
      for (final old in storedBatting) {
        if (old.inning != plate.inning || old.bottom != plate.bottom || old.result != plate.result || old.batter != batterId) {
          continue;
        }
        if (!plate.matched) {
          if (old.runs > plate.runs) plate.runs = old.runs;
          plate.stateScore = richerStateScore(old.state, plate.stateScore);
        }
      }
    }
    final details = <t_game_details>[];
    int dist(int order, int start) {
      if (order < 1 || order > 9) return 30;
      return (order - start + 9) % 9;
    }

    var maxInning = 0;
    for (final plate in boxPlates) {
      if (plate.inning > maxInning) maxInning = plate.inning;
    }
    for (final extra in placed) {
      if (extra.inning > maxInning) maxInning = extra.inning;
    }
    final cursor = <bool, int>{false: 1, true: 1};
    final ordered = <({int inning, int half, int outs, int distance, int kind, int seq, t_game_details detail})>[];
    var seq = 0;
    for (var inning = 1; inning <= maxInning; inning++) {
      for (final bottom in [false, true]) {
        final halfPlates = boxPlates.where((plate) => plate.inning == inning && plate.bottom == bottom).toList();
        final start = cursor[bottom]!;
        halfPlates.sort((a, b) {
          final byDist = dist(a.order, start).compareTo(dist(b.order, start));
          if (byDist != 0) return byDist;
          return a.seq.compareTo(b.seq);
        });
        var lastOut = 0;
        for (final plate in halfPlates) {
          if (plate.matched) {
            lastOut = plate.outs;
          } else {
            plate.outs = lastOut;
          }
          final batterId = playerId(plate.name, plate.teamId);
          if (batterId == 0) continue;
          final detail = t_game_details();
          detail.id_game = gameId;
          detail.int_inning = plate.inning;
          detail.flg_bottom = plate.bottom;
          detail.int_batting_order = plate.order;
          detail.id_batter = batterId;
          detail.cnt_out = plate.outs;
          detail.flg_runner_first = plate.runnerFirst;
          detail.flg_runner_second = plate.runnerSecond;
          detail.flg_runner_third = plate.runnerThird;
          detail.code_category = Value.CodeGameResultCategory.BATTING;
          detail.code_result = plate.result;
          detail.double_total_bases = plate.totalBases;
          detail.int_runs = plate.runs;
          detail.cnt_homerun = plate.result == Value.CodeGameResult.HOME_RUN ? plate.homerNumber : 0;
          detail.code_state_score = plate.stateScore;
          detail.flg_goodbye = plate.goodbye;
          detail.code_direction_batting = plate.direction;
          detail.code_position_from = plate.position;
          detail.int_score_home = plate.scoreHome;
          detail.int_score_away = plate.scoreAway;
          detail.id_pitcher = plate.pitcherId;
          ordered.add((inning: inning, half: bottom ? 1 : 0, outs: plate.outs, distance: dist(plate.order, start), kind: 0, seq: seq++, detail: detail));
        }
        if (halfPlates.isNotEmpty) {
          final last = halfPlates.last.order;
          if (last >= 1 && last <= 9) cursor[bottom] = last == 9 ? 1 : last + 1;
        }
        for (final extra in placed.where((row) => row.inning == inning && row.bottom == bottom)) {
          final batterId = playerId(extra.batterName, extra.teamId);
          if (batterId == 0) continue;
          final pitchingTeam = bottom ? idTeamAway : idTeamHome;
          final onBattingSide = extra.extra.result == Value.CodeGameResult.PINCH_HITTER || extra.extra.result == Value.CodeGameResult.PINCH_RUNNER || extra.extra.result == Value.CodeGameResult.STEAL_BASE_SAFE || extra.extra.result == Value.CodeGameResult.STEAL_BASE_OUT;
          final nameTeam = onBattingSide ? extra.teamId : pitchingTeam;
          final detail = t_game_details();
          detail.id_game = gameId;
          detail.int_inning = extra.inning;
          detail.flg_bottom = extra.bottom;
          detail.int_batting_order = extra.order;
          detail.id_batter = batterId;
          detail.cnt_out = extra.outs;
          detail.flg_runner_first = extra.runnerFirst;
          detail.flg_runner_second = extra.runnerSecond;
          detail.flg_runner_third = extra.runnerThird;
          detail.code_category = extra.extra.category;
          detail.int_runs = extra.extra.runs;
          detail.code_state_score = extra.extra.stateScore;
          detail.code_direction_batting = extra.extra.direction;
          detail.code_result = extra.extra.result;
          detail.code_position_from = extra.extra.positionFrom;
          detail.code_position_to = extra.extra.positionTo;
          detail.int_score_home = extra.scoreHome;
          detail.int_score_away = extra.scoreAway;
          detail.id_pitcher = extra.pitcherId;
          if (extra.extra.exitName.isNotEmpty) detail.id_player_exit = playerId(extra.extra.exitName, nameTeam);
          if (extra.extra.enterName.isNotEmpty) detail.id_player_enter = playerId(extra.extra.enterName, nameTeam);
          ordered.add((
            inning: inning,
            half: bottom ? 1 : 0,
            outs: extra.outs,
            distance: dist(extra.order, start),
            kind: extra.extra.result == Value.CodeGameResult.ERROR_RUNNING || extra.extra.runs > 0 ? -1 : 1,
            seq: seq++,
            detail: detail,
          ));
        }
      }
    }
    ordered.sort((a, b) {
      final byInning = a.inning.compareTo(b.inning);
      if (byInning != 0) return byInning;
      final byHalf = a.half.compareTo(b.half);
      if (byHalf != 0) return byHalf;
      final byOut = a.outs.compareTo(b.outs);
      if (byOut != 0) return byOut;
      final byDist = a.distance.compareTo(b.distance);
      if (byDist != 0) return byDist;
      final byKind = a.kind.compareTo(b.kind);
      if (byKind != 0) return byKind;
      return a.seq.compareTo(b.seq);
    });
    for (final row in ordered) {
      row.detail.int_velo = storedVelocity[row.detail.id_pitcher] ?? 0;
      details.add(row.detail);
    }
    if (details.isEmpty) return;
    final boxCounts = <int, int>{};
    for (final plate in boxPlates) {
      final ord = halfOrd(plate.inning, plate.bottom);
      boxCounts[ord] = (boxCounts[ord] ?? 0) + 1;
    }
    final storedCounts = <int, int>{};
    for (final old in storedBatting) {
      final ord = halfOrd(old.inning, old.bottom);
      storedCounts[ord] = (storedCounts[ord] ?? 0) + 1;
    }
    // 終了時は訂正された打点や、途中で欠けた失策も確定記録で置き換える。
    final resume = parsed?.finished == true ? 0 : resumeHalfOrd(storedCounts: storedCounts, boxCounts: boxCounts);
    await Postgres.execute(conn, 'BEGIN');
    try {
      if (resume <= 0) {
        await Postgres.execute(conn, AppSql.deleteGameDetails(), data: [gameId]);
        await Postgres.insertMulti(conn, details);
      } else {
        final resumeInning = resume ~/ 2;
        final resumeBottom = resume.isOdd;
        for (final plate in boxPlates) {
          if (halfOrd(plate.inning, plate.bottom) >= resume) continue;
          final batterId = playerId(plate.name, plate.teamId);
          if (batterId == 0) continue;
          if (plate.runs <= 0 && plate.stateScore.isEmpty) continue;
          await Postgres.execute(conn, AppSql.enrichGameDetailScoring(), data: [
            gameId,
            plate.inning,
            plate.bottom,
            plate.result,
            plate.runs,
            plate.stateScore,
            plate.runnerFirst,
            plate.runnerSecond,
            plate.runnerThird,
            batterId,
          ]);
        }
        await Postgres.execute(conn, AppSql.deleteGameDetailsFromHalf(), data: [gameId, resumeInning, resumeBottom]);
        final fresh = [
          for (final row in ordered)
            if (halfOrd(row.inning, row.half == 1) >= resume) row.detail,
        ];
        if (fresh.isNotEmpty) await Postgres.insertMulti(conn, fresh);
      }
      final errors = <int, int>{};
      for (final extra in placed) {
        if (extra.extra.result != Value.CodeGameResult.ERROR_RUNNING || extra.extra.enterName.isEmpty) continue;
        final fielder = playerId(extra.extra.enterName, extra.bottom ? idTeamAway : idTeamHome);
        if (fielder > 0) errors[fielder] = (errors[fielder] ?? 0) + 1;
      }
      for (final entry in errors.entries) {
        // MLB投手の出場成績表には失策列がないため、速報の名指し記録で補完する。
        await conn.execute(
          'UPDATE t_game_summary SET int_error = GREATEST(COALESCE(int_error, 0), \$3) WHERE id_game = \$1 AND id_player = \$2',
          parameters: [gameId, entry.key, entry.value],
        );
      }
      await Postgres.commit(conn);
    } catch (e) {
      await Postgres.rollback(conn);
      rethrow;
    }
    print('出場成績から${boxPlates.length}打席、速報の補足${placed.length}件を登録しました。');
  }

  /// スポーツナビ（Yahoo）のテキスト速報を t_game_details へ登録する。
  /// 取得済みのイニングは読み飛ばし、進行中の最後の打席だけ取り直して続きから登録する。
  static String _starterPosition(ParsedLiveText parsed, bool bottom, String batterName) {
    final side = parsed.positions[bottom];
    if (side == null || side.isEmpty) return '';
    final name = StringTool.noSpace(batterName);
    for (final entry in side.entries) {
      if (name.startsWith(entry.key) || entry.key.startsWith(name)) return entry.value;
    }
    return '';
  }

  static Future<void> _saveGameLiveText(
    Connection conn,
    Uri pageUrl,
    String urlHref,
    int gameId,
    int idTeamHome,
    int idTeamAway,
    int idPitcherHome,
    int idPitcherAway, {
    List<BoxPlate> boxPlates = const [],
    bool saveMaxVelo = true,
  }) async {
    await ensureGameDetailsVelo(conn);
    final urlText = pageUrl.resolve(gamePageHref(urlHref, 'text'));
    ParsedLiveText? parsedLive;
    try {
      final live = LiveText.parse(await YahooHtml.fetchDocument(urlText));
      if (live.halves.isNotEmpty) parsedLive = live;
    } catch (e) {
      print('テキスト速報を取得できませんでした: $e');
    }
    if (parsedLive == null && boxPlates.isEmpty) return;
    final parsed = parsedLive;

    final storedRows = await Postgres.execute(conn, AppSql.selectGameDetails(), data: [gameId]);
    final stored = <_StoredDetail>[];
    for (final row in storedRows) {
      final map = row.toColumnMap();
      stored.add(_StoredDetail(
        id: _detailInt(map['id']),
        inning: _detailInt(map['int_inning']),
        bottom: _detailBool(map['flg_bottom']),
        order: _detailInt(map['int_batting_order']),
        batter: _detailInt(map['id_batter']),
        outs: _detailInt(map['cnt_out']),
        runnerFirst: _detailBool(map['flg_runner_first']),
        runnerSecond: _detailBool(map['flg_runner_second']),
        runnerThird: _detailBool(map['flg_runner_third']),
        runs: _detailInt(map['int_runs']),
        result: '${map['code_result'] ?? ''}',
        enter: _detailInt(map['id_player_enter']),
      ));
    }

    final plates = <_StoredPlate>[];
    for (final row in stored) {
      if (plates.isNotEmpty && plates.last.sameSituation(row)) {
        plates.last.results.add(row.result);
        continue;
      }
      plates.add(_StoredPlate(row));
    }

    final rosterRows = await Postgres.execute(conn, AppSql.selectPlayersByTeams(), data: [idTeamHome, idTeamAway]);
    final roster = <_RosterName>[];
    for (final row in rosterRows) {
      final map = row.toColumnMap();
      roster.add(_RosterName(
        _detailInt(map['id']),
        _detailInt(map['id_team']),
        StringTool.noSpace('${map['name_full'] ?? ''}'),
        StringTool.noSpace('${map['name_last'] ?? ''}'),
        '${map['name_first_initial'] ?? ''}'.trim().toUpperCase(),
        List<String>.from(map['name_patterns'] as List? ?? []),
      ));
    }

    final teamRows = await Postgres.execute(conn, AppSql.selectTeamNamesByIds(), data: [idTeamHome, idTeamAway]);
    var homeShortest = '';
    var homeShort = '';
    var awayShortest = '';
    var awayShort = '';
    for (final row in teamRows) {
      final map = row.toColumnMap();
      final id = _detailInt(map['id']);
      if (id == idTeamHome) {
        homeShortest = '${map['name_shortest'] ?? ''}';
        homeShort = '${map['name_short'] ?? ''}';
      } else if (id == idTeamAway) {
        awayShortest = '${map['name_shortest'] ?? ''}';
        awayShort = '${map['name_short'] ?? ''}';
      }
    }

    final participants = await conn.execute(
      'SELECT DISTINCT id_player FROM t_game_summary WHERE id_game = \$1',
      parameters: [gameId],
    );
    final participantIds = {for (final row in participants) _detailInt(row[0])};

    int playerId(String name, int teamId) {
      final key = StringTool.noSpace(name);
      if (key.isEmpty) return 0;
      final team = roster.where((player) => player.teamId == teamId).toList();
      final candidates = team
          .where((player) {
            return playerNameMatches(
              query: key,
              nameFull: player.name,
              nameLast: player.nameLast,
              storedInitial: player.initial,
              patterns: player.patterns,
            );
          })
          .map((player) => (
                id: player.id,
                nameFull: player.name,
                nameLast: player.nameLast,
                initial: player.initial,
              ))
          .toList();

      final picked = pickBestPlayerId(query: key, candidates: candidates, preferredIds: participantIds);
      if (picked == null) {
        print('選手IDが見つかりません: $name');
        return 0;
      }

      // 略称からフル名へ紐づいたらイニシャルを学習
      final parsed = parsePlayerName(key);
      if (parsed.hasInitial) {
        final row = team.firstWhere((p) => p.id == picked);
        if (row.initial.isEmpty) {
          row.initial = parsed.initial!;
          unawaited(_persistPlayerInitial(conn, picked, parsed.initial!));
        }
      }
      return picked;
    }

    if (boxPlates.isNotEmpty) {
      await _writeBoxScoreDetails(
        conn: conn,
        gameId: gameId,
        boxPlates: boxPlates,
        parsed: parsed,
        playerId: playerId,
        idTeamHome: idTeamHome,
        idTeamAway: idTeamAway,
        idPitcherHome: idPitcherHome,
        idPitcherAway: idPitcherAway,
        homeShortest: homeShortest,
        homeShort: homeShort,
        awayShortest: awayShortest,
        awayShort: awayShort,
      );
      if (saveMaxVelo) {
        await _saveMaxPitchVelo(
          conn: conn,
          pageUrl: pageUrl,
          urlHref: urlHref,
          gameId: gameId,
          playerId: playerId,
          idTeamHome: idTeamHome,
          idTeamAway: idTeamAway,
        );
      }
      return;
    }
    if (parsed == null) return;

    int ord(int inning, bool bottom) => inning * 2 + (bottom ? 1 : 0);
    final lastOrd = plates.isEmpty ? -1 : ord(plates.last.inning, plates.last.bottom);
    final startAt = <int, int>{};
    final backfill = <int, List<int>>{};
    int? deleteFrom;

    for (final half in parsed.halves) {
      final key = ord(half.inning, half.bottom);
      final storedHere = plates.where((plate) => plate.inning == half.inning && plate.bottom == half.bottom).toList();
      if (plates.isNotEmpty && key < lastOrd) {
        final battingTeam = half.bottom ? idTeamHome : idTeamAway;
        final missing = unmatchedLivePlates(
          plates: half.plates,
          stored: [
            for (final plate in storedHere)
              StoredLivePlate(
                order: plate.order,
                batter: plate.batter,
                outs: plate.outs,
                runnerFirst: plate.runnerFirst,
                runnerSecond: plate.runnerSecond,
                runnerThird: plate.runnerThird,
              ),
          ],
          batterIdOf: (name) => playerId(name, battingTeam),
        );
        if (missing.isNotEmpty) backfill[key] = missing;
        continue;
      }
      if (plates.isEmpty || key > lastOrd) {
        startAt[key] = 0;
        continue;
      }

      if (storedHere.length > half.plates.length) continue;

      final lastFinished = storedHere.isNotEmpty && storedHere.last.results.any(livePlateFinishedResults.contains);
      final laterHalf = parsed.halves.any((other) => ord(other.inning, other.bottom) > key);
      final reopen = storedHere.isNotEmpty && (!lastFinished || (!parsed.finished && !laterHalf));
      if (reopen) {
        startAt[key] = storedHere.length - 1;
        deleteFrom = storedHere.last.firstId;
      } else if (storedHere.length < half.plates.length) {
        startAt[key] = storedHere.length;
      }
    }

    var pitcherHome = idPitcherHome;
    var pitcherAway = idPitcherAway;
    var scoreHome = 0;
    var scoreAway = 0;
    for (final row in stored) {
      if (deleteFrom != null && row.id >= deleteFrom) break;
      if (row.result == Value.CodeGameResult.CHANGE_PITCHER && row.enter != 0) {
        if (row.bottom) {
          pitcherAway = row.enter;
        } else {
          pitcherHome = row.enter;
        }
      }
      if (row.runs > 0) {
        if (row.bottom) {
          scoreHome += row.runs;
        } else {
          scoreAway += row.runs;
        }
      }
    }

    final pending = <t_game_details>[];
    for (final half in parsed.halves) {
      final key = ord(half.inning, half.bottom);
      final indexes = <int>[...?backfill[key]];
      final start = startAt[key];
      if (start != null) {
        for (var index = start; index < half.plates.length; index++) {
          if (!indexes.contains(index)) indexes.add(index);
        }
      }
      if (indexes.isEmpty) continue;
      final battingTeam = half.bottom ? idTeamHome : idTeamAway;

      for (final index in indexes) {
        final plate = half.plates[index];
        final batterId = playerId(plate.batterName, battingTeam);
        var plateRuns = 0;
        var runsAssigned = false;
        int? absoluteHome;
        int? absoluteAway;

        for (final event in plate.events) {
          final pitchingTeam = half.bottom ? idTeamAway : idTeamHome;
          final pitchingId = half.bottom ? pitcherAway : pitcherHome;
          final detail = t_game_details();
          detail.id_game = gameId;
          detail.int_inning = half.inning;
          detail.flg_bottom = half.bottom;
          detail.int_score_home = scoreHome;
          detail.int_score_away = scoreAway;
          detail.id_pitcher = pitchingId;
          detail.id_batter = batterId;
          detail.int_batting_order = plate.battingOrder;
          detail.cnt_out = plate.outs;
          detail.flg_runner_first = plate.runnerFirst;
          detail.flg_runner_second = plate.runnerSecond;
          detail.flg_runner_third = plate.runnerThird;
          detail.code_category = event.category;
          detail.code_result = event.result;
          detail.double_total_bases = event.totalBases;
          detail.cnt_homerun = event.homerNumber;
          detail.code_state_score = event.stateScore;
          detail.flg_goodbye = event.goodbye;
          detail.code_direction_batting = event.direction;
          detail.flg_fine_play = event.finePlay;
          detail.code_position_from = event.positionFrom;
          detail.code_position_to = event.positionTo;
          if (detail.code_position_from.isEmpty && livePlateFinishedResults.contains(event.result)) {
            detail.code_position_from = _starterPosition(parsed, half.bottom, plate.batterName);
          }

          final onBattingSide = event.result == Value.CodeGameResult.PINCH_HITTER || event.result == Value.CodeGameResult.PINCH_RUNNER || event.result == Value.CodeGameResult.STEAL_BASE_SAFE || event.result == Value.CodeGameResult.STEAL_BASE_OUT;
          final nameTeam = onBattingSide ? battingTeam : pitchingTeam;
          if (event.exitName.isNotEmpty) {
            final exitId = playerId(event.exitName, nameTeam);
            detail.id_player_exit = exitId != 0 ? exitId : (event.pitcherChange ? pitchingId : 0);
          } else if (event.pitcherChange) {
            detail.id_player_exit = pitchingId;
          }
          if (event.enterName.isNotEmpty) {
            detail.id_player_enter = playerId(event.enterName, nameTeam);
          }
          if (event.result == Value.CodeGameResult.EXIT && detail.id_player_exit == 0 && event.exitName.isNotEmpty) {
            final other = nameTeam == battingTeam ? pitchingTeam : battingTeam;
            detail.id_player_exit = playerId(event.exitName, other);
          }

          if (!runsAssigned && (event.scoreLeft != null || event.linguisticRuns > 0 || event.timely)) {
            final resolved = _resolvedLiveScore(
              event,
              homeShortest,
              homeShort,
              awayShortest,
              awayShort,
              bottom: half.bottom,
              beforeHome: scoreHome,
              beforeAway: scoreAway,
            );
            if (resolved != null) {
              final newHome = resolved.home;
              final newAway = resolved.away;
              final delta = half.bottom ? newHome - scoreHome : newAway - scoreAway;
              detail.int_runs = preferredLiveRuns(
                result: event.result,
                linguisticRuns: event.linguisticRuns,
                runnerFirst: plate.runnerFirst,
                runnerSecond: plate.runnerSecond,
                runnerThird: plate.runnerThird,
                scoreDelta: delta < 0 ? 0 : delta,
              );
              absoluteHome = newHome;
              absoluteAway = newAway;
              if (detail.code_state_score.isEmpty && detail.int_runs > 0) {
                detail.code_state_score = scoreStateFromTransition(
                  bottom: half.bottom,
                  beforeHome: scoreHome,
                  beforeAway: scoreAway,
                  afterHome: newHome,
                  afterAway: newAway,
                );
              }
            } else {
              detail.int_runs = preferredLiveRuns(
                result: event.result,
                linguisticRuns: event.linguisticRuns,
                runnerFirst: plate.runnerFirst,
                runnerSecond: plate.runnerSecond,
                runnerThird: plate.runnerThird,
              );
            }
            if (detail.code_state_score.isEmpty && detail.int_runs > 0) {
              detail.code_state_score = scoreStateFromTransition(
                bottom: half.bottom,
                beforeHome: scoreHome,
                beforeAway: scoreAway,
                afterHome: half.bottom ? scoreHome + detail.int_runs : scoreHome,
                afterAway: half.bottom ? scoreAway : scoreAway + detail.int_runs,
              );
            }
            plateRuns = detail.int_runs;
            final timelyHit = event.timely && (event.result == Value.CodeGameResult.HIT_SINGLE || event.result == Value.CodeGameResult.HIT_DOUBLE || event.result == Value.CodeGameResult.HIT_TRIPLE);
            if (timelyHit && detail.int_runs < 1) {
              detail.int_runs = 1;
            }
            runsAssigned = true;
          }

          pending.add(detail);
          if (event.pitcherChange && detail.id_player_enter != 0) {
            if (half.bottom) {
              pitcherAway = detail.id_player_enter;
            } else {
              pitcherHome = detail.id_player_enter;
            }
          }
        }

        if (absoluteHome != null && absoluteAway != null) {
          scoreHome = absoluteHome;
          scoreAway = absoluteAway;
        } else if (half.bottom) {
          scoreHome += plateRuns;
        } else {
          scoreAway += plateRuns;
        }
      }
    }

    if (deleteFrom != null) {
      await Postgres.execute(conn, AppSql.deleteGameDetailsFromId(), data: [gameId, deleteFrom]);
    }
    // 過去の取得時に選手IDを解決できなかった継投も、再取得時に補完する。
    // 新しい打席がない終了試合でも、速報の選手名と一意に一致した行だけ更新する。
    for (final half in parsed.halves) {
      final pitchingTeam = half.bottom ? idTeamAway : idTeamHome;
      final battingTeam = half.bottom ? idTeamHome : idTeamAway;
      for (final plate in half.plates) {
        for (final event in plate.events.where((e) => e.pitcherChange && e.enterName.isNotEmpty)) {
          final entered = playerId(event.enterName, pitchingTeam);
          if (entered == 0) continue;
          final batter = playerId(plate.batterName, battingTeam);
          final missing = stored.where((r) => r.enter == 0 && r.result == Value.CodeGameResult.CHANGE_PITCHER &&
              r.inning == half.inning && r.bottom == half.bottom && r.batter == batter && r.outs == plate.outs).toList();
          if (missing.length != 1) continue;
          await Postgres.execute(conn,
            'UPDATE t_game_details SET id_player_enter = \$2 WHERE id = \$1 AND COALESCE(id_player_enter, 0) = 0',
            data: [missing.single.id, entered]);
        }
      }
    }

    // 選手・イニング・打者・アウト数が一意に一致する既存行の空欄だけ補完する。
    for (final half in parsed.halves) {
      final team = half.bottom ? idTeamAway : idTeamHome;
      for (final plate in half.plates) {
        for (final event in plate.events.where((e) => e.result == 'CHANGE_POSITION' || e.result == 'PINCH_FIELDER')) {
          if (event.positionFrom.isEmpty || event.positionTo.isEmpty) continue;
          final entered = playerId(event.enterName, team);
          final batter = playerId(plate.batterName, half.bottom ? idTeamHome : idTeamAway);
          if (entered == 0 || batter == 0) continue;
          final matching = stored.where((r) => r.inning == half.inning && r.bottom == half.bottom &&
              r.enter == entered && r.batter == batter && r.outs == plate.outs && r.result == event.result).toList();
          if (matching.length != 1) continue;
          await Postgres.execute(conn, '''
            UPDATE t_game_details SET
              code_position_from = COALESCE(NULLIF(BTRIM(code_position_from), ''), \$2),
              code_position_to = COALESCE(NULLIF(BTRIM(code_position_to), ''), \$3)
            WHERE id = \$1 AND id_game = \$4
              AND (COALESCE(BTRIM(code_position_from), '') = '' OR COALESCE(BTRIM(code_position_to), '') = '')
          ''', data: [matching.single.id, event.positionFrom, event.positionTo, gameId]);
        }
      }
    }

    final seenPos = <int>{};
    for (final half in parsed.halves) {
      final battingTeam = half.bottom ? idTeamHome : idTeamAway;
      for (final plate in half.plates) {
        final pos = _starterPosition(parsed, half.bottom, plate.batterName);
        if (pos.isEmpty) continue;
        final id = playerId(plate.batterName, battingTeam);
        if (id == 0 || !seenPos.add(id)) continue;
        await Postgres.execute(
          conn,
          '''
          UPDATE t_game_details
          SET code_position_from = \$3
          WHERE id_game = \$1
            AND id_batter = \$2
            AND COALESCE(BTRIM(code_position_from), '') = ''
            AND code_result NOT IN (
              'CHANGE_PITCHER', 'CHANGE_POSITION', 'PINCH_FIELDER', 'PINCH_HITTER',
              'PINCH_RUNNER', 'EXIT', 'STEAL_BASE_SAFE', 'STEAL_BASE_OUT'
            )
          ''',
          data: [gameId, id, pos],
        );
      }
    }
    if (pending.isEmpty) {
      await repairPitcherChanges(conn, gameId: gameId, homeTeam: idTeamHome, awayTeam: idTeamAway, parsed: parsed, playerId: playerId);
      print('テキスト速報に新しい打席はありません。');
      if (saveMaxVelo) {
        await _saveMaxPitchVelo(
          conn: conn,
          pageUrl: pageUrl,
          urlHref: urlHref,
          gameId: gameId,
          playerId: playerId,
          idTeamHome: idTeamHome,
          idTeamAway: idTeamAway,
        );
      }
      return;
    }
    await Postgres.insertMulti(conn, pending);
    await repairPitcherChanges(conn, gameId: gameId, homeTeam: idTeamHome, awayTeam: idTeamAway, parsed: parsed, playerId: playerId);
    await conn.execute('UPDATE t_game SET updat = NOW() WHERE id = \$1', parameters: [gameId]);
    print('テキスト速報を${pending.length}件登録しました。');
    if (saveMaxVelo) {
      await _saveMaxPitchVelo(
        conn: conn,
        pageUrl: pageUrl,
        urlHref: urlHref,
        gameId: gameId,
        playerId: playerId,
        idTeamHome: idTeamHome,
        idTeamAway: idTeamAway,
      );
    }
  }

  /// 試合終了後に一球速報から投手ごとの最速球速を t_game_details.int_velo へ書く。
  static Future<void> _saveMaxPitchVelo({
    required Connection conn,
    required Uri pageUrl,
    required String urlHref,
    required int gameId,
    required int Function(String name, int teamId) playerId,
    required int idTeamHome,
    required int idTeamAway,
  }) async {
    if (gameId <= 0 || urlHref.trim().isEmpty) return;
    await ensureGameDetailsVelo(conn);
    final stateRows = await Postgres.execute(conn, 'SELECT state FROM t_game WHERE id = \$1', data: [gameId]);
    if (stateRows.isEmpty) return;
    final state = '${stateRows.first.toColumnMap()['state'] ?? ''}';
    if (!state.contains('試合終了')) return;
    final have = await Postgres.execute(
      conn,
      'SELECT 1 FROM t_game_details WHERE id_game = \$1 AND COALESCE(int_velo, 0) > 0 LIMIT 1',
      data: [gameId],
    );
    if (have.isNotEmpty) return;

    final scoreUrl = pageUrl.resolve(gamePageHref(urlHref, 'score'));
    Document root;
    try {
      root = await YahooHtml.fetchDocument(scoreUrl);
    } catch (e) {
      print('一球速報の取得に失敗しました: $e');
      return;
    }
    final pending = Queue<String>()..addAll(LiveText.scorePlateIndexes(root).toList()..sort());
    if (pending.isEmpty) pending.add('0110100');
    final seen = <String>{};
    final maxByPitcher = <String, int>{};
    var fetched = 0;
    const maxPages = 160;
    const concurrency = 5;

    void absorb(Document doc) {
      final found = LiveText.maxKmhOnScorePage(doc);
      if (found == null) return;
      final key = StringTool.noSpace(found.pitcher);
      if (key.isEmpty) return;
      final current = maxByPitcher[key] ?? 0;
      if (found.kmh > current) maxByPitcher[key] = found.kmh;
    }

    absorb(root);

    while (pending.isNotEmpty && fetched < maxPages) {
      final batch = <String>[];
      while (pending.isNotEmpty && batch.length < concurrency && fetched + batch.length < maxPages) {
        final index = pending.removeFirst();
        if (seen.add(index)) batch.add(index);
      }
      if (batch.isEmpty) break;
      fetched += batch.length;
      if (fetched > concurrency) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      final pages = await Future.wait(batch.map((index) async {
        try {
          return await YahooHtml.fetchDocument(scoreUrl.replace(queryParameters: {'index': index}));
        } catch (e) {
          print('一球速報 index=$index を取得できませんでした: $e');
          return null;
        }
      }));
      for (final doc in pages) {
        if (doc == null) continue;
        absorb(doc);
        final next = LiveText.nextScoreIndex(doc);
        if (next != null && next.isNotEmpty && !seen.contains(next)) pending.add(next);
        for (final extra in LiveText.scorePlateIndexes(doc)) {
          if (!seen.contains(extra)) pending.add(extra);
        }
      }
    }

    if (maxByPitcher.isEmpty) {
      print('一球速報から球速を読めませんでした。');
      return;
    }

    for (final entry in maxByPitcher.entries) {
      var id = playerId(entry.key, idTeamHome);
      if (id == 0) id = playerId(entry.key, idTeamAway);
      if (id == 0) {
        print('最速球速の投手IDが見つかりません: ${entry.key}');
        continue;
      }
      await Postgres.execute(
        conn,
        '''
        UPDATE t_game_details
        SET int_velo = \$3
        WHERE id_game = \$1
          AND id_pitcher = \$2
          AND COALESCE(flg_delete, FALSE) = FALSE
        ''',
        data: [gameId, id, entry.value],
      );
    }
    print('最速球速を${maxByPitcher.length}投手分登録しました。');
  }

  static Future<Response> fetchNPBPlayers(Connection conn) async {
    final results = await conn.execute(AppSql.selectTeams());
    final clubs = results
        .map((row) => CareerClub(
              id: row[0] as int,
              league: row[1] as int,
              shortName: '${row[2] ?? ''}',
              fullName: '${row[3] ?? ''}',
              url: '${row[4] ?? ''}',
            ))
        .toList();

    List<m_player> players = [];
    final details = <_RosterDetail>[];

    for (final club in clubs.where((c) => c.url.isNotEmpty)) {
      final res = await http.get(Uri.parse(club.url));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }

      final doc = parse(_decodeHtml(res));
      final tables = doc.querySelectorAll('table.rosterlisttbl');
      if (tables.isEmpty) {
        throw Exception('テーブルが見つかりませんでした');
      }
      final table = tables.first;

      for (final tr in table.querySelectorAll('tr')) {
        final tds = tr.querySelectorAll('td');
        if (tds.isEmpty) continue;

        final cols = tds.map((td) => td.text.trim()).toList();
        print(cols);

        m_player player = m_player();

        if (cols[1].split("　").length == 2) {
          player.name_last = cols[1].split("　")[0];
          player.name_first = cols[1].split("　")[1];
        } else {
          if (StringTool.isKatakana(cols[1])) {
            player.name_last = cols[1];
          } else {
            player.name_first = cols[1];
          }
        }

        player.date_birth = _rosterBirthDate(cols[2]);
        player.uniform_number = cols[0];
        player.name_middle = '';
        player.name_full = player.name_last + player.name_first;
        player.height = int.tryParse(cols[3]) ?? 0;
        player.weight = int.tryParse(cols[4]) ?? 0;
        player.id_team = club.id;

        if (cols.length > 5) {
          if (cols[5] == '右') {
            player.pitching = 0;
          } else if (cols[5] == '左') {
            player.pitching = 1;
          } else {
            player.pitching = 2;
          }
          if (cols[6] == '右') {
            player.batting = 0;
          } else if (cols[6] == '左') {
            player.batting = 1;
          } else {
            player.batting = 2;
          }
        }
        players.add(player);

        final href = tds[1].querySelector('a')?.attributes['href']?.trim() ?? '';
        if (href.isNotEmpty) {
          details.add(_RosterDetail(player, _npbPlayerUrl(href)));
        }
      }
    }

    for (final player in players) {
      final detail=details.where((d)=>identical(d.player,player)).firstOrNull;
      final officialId=RegExp(r'/players/(\d+)\.html').firstMatch(detail?.url ?? '')?[1];
      if(officialId!=null) {
        final id=await PlayerIdentity.ensure(conn,name:'${player.name_last}${player.name_first}',
          teamId:player.id_team,source:'npb',externalId:officialId,url:detail!.url,birthDate:player.date_birth);
        if(id<=0) throw StateError('NPB roster identity requires review: $officialId');
        // This is the current official roster, unlike historical season imports.
        await conn.execute('UPDATE m_player SET id_team=\$2 WHERE id=\$1',parameters:[id,player.id_team]);
      }
      await Postgres.insert(conn, player);
    }
    print('選手名・別名を照合した人数：${players.length}');
    var birthUpdated = 0;
    for (final player in players) {
      if (player.date_birth == null) continue;
      final birth = player.date_birth!;
      final birthText = '${birth.year.toString().padLeft(4, '0')}-'
          '${birth.month.toString().padLeft(2, '0')}-'
          '${birth.day.toString().padLeft(2, '0')}';
      final updated = await conn.execute(
        AppSql.updatePlayerBirthDate(),
        parameters: [player.name_last, player.name_first, player.id_team, birthText],
      );
      birthUpdated += updated.affectedRows;
    }
    print('生年月日を更新した選手の数：$birthUpdated');
    await _insertPlayerCareers(conn, clubs, details);
    return Response.ok('ok');
  }

  /// 名簿の選手詳細から年度別成績を m_player_career へ入れる。
  /// 成績行が既にある選手は取り直さない。新人フラグが true の選手は経歴を見て、
  /// メジャー球団がいれば false にする。
  static Future<void> _insertPlayerCareers(Connection conn, List<CareerClub> clubs, List<_RosterDetail> details) async {
    var inserted = 0;
    var skipped = 0;
    var rookies = 0;
    for (final detail in details) {
      final player = detail.player;
      try {
        final found = await conn.execute(
          AppSql.selectPlayerIdByNameAndTeam(),
          parameters: [player.name_last, player.name_first, player.id_team],
        );
        if (found.isEmpty) {
          print('選手IDが見つかりません: ${player.name_full}');
          continue;
        }
        final idPlayer = found.first[0] as int;
        final exists = await conn.execute(
          AppSql.selectPlayerCareerExists(),
          parameters: [idPlayer],
        );
        final flagged = await conn.execute(
          '''
          SELECT id
          FROM m_player
          WHERE name_last = \$1
            AND name_first = \$2
            AND id_team = \$3
            AND flg_rookie IS TRUE
          ''',
          parameters: [player.name_last, player.name_first, player.id_team],
        );
        if (exists.isNotEmpty && flagged.isEmpty) {
          skipped++;
          continue;
        }

        final res = await http.get(Uri.parse(detail.url)).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) {
          print('選手詳細の取得に失敗: ${detail.url} HTTP ${res.statusCode}');
          continue;
        }
        final page = parseNpbPlayerCareer(parse(_decodeHtml(res)), clubs);
        await _ensureOutsideLeagueRows(conn, idPlayer, page, clubs);
        if (page.hasMlb && flagged.isNotEmpty) {
          for (final row in flagged) {
            await conn.execute(AppSql.updatePlayerNotRookie(), parameters: [row[0]]);
          }
          print('メジャー在籍のため新人解除: ${player.name_full}');
        }
        if (exists.isNotEmpty) {
          skipped++;
          continue;
        }
        for (final row in page.rows) {
          row.id_player = idPlayer;
        }
        if (page.rows.isNotEmpty) {
          await Postgres.insertMulti(conn, page.rows);
          inserted += page.rows.length;
        }
        if (page.isRookie) {
          await conn.execute(AppSql.updatePlayerRookie(), parameters: [idPlayer]);
          rookies++;
          print('新人: ${player.name_full}');
        }
      } catch (e, stacktrace) {
        print('個人成績の登録に失敗: ${player.name_full} ${detail.url}');
        print(e);
        print(stacktrace);
      }
    }
    print('個人成績の登録行数: $inserted / 既存のためスキップ: $skipped / 新人: $rookies');
    final refreshed = await conn.execute(AppSql.updateRookieFlagsFromCareer());
    print('規定超過またはデビュー5年超過で新人解除: ${refreshed.affectedRows}');
  }

  /// 名簿の生年月日。`1988.11.01` と ISO の両方を読む。
  static DateTime? _rosterBirthDate(String raw) {
    final text = raw.trim();
    final iso = DateTime.tryParse(text);
    if (iso != null) return DateTime(iso.year, iso.month, iso.day);
    final m = RegExp(r'^(\d{4})[./](\d{1,2})[./](\d{1,2})$').firstMatch(text);
    if (m == null) return null;
    final year = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    final day = int.parse(m.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(year, month, day);
  }

  static String _npbPlayerUrl(String href) {
    if (href.startsWith('http://') || href.startsWith('https://')) return href;
    if (href.startsWith('//')) return 'https:$href';
    if (href.startsWith('/')) return 'https://npb.jp$href';
    return 'https://npb.jp/$href';
  }

  /// 選手詳細ページの年度別投手・打撃成績と、経歴にメジャー球団が含まれるかを読む。
  static NpbCareerPage parseNpbPlayerCareer(Document doc, List<CareerClub> clubs) {
    final page = NpbCareerPage();
    page.careerText = _profileText(doc, '経歴');
    page.hasMlb = _careerHasMlb(page.careerText, clubs);
    page.hasStatsTable = doc.querySelector('#tablefix_b') != null || doc.querySelector('#tablefix_p') != null;

    final byYear = <String, m_player_career>{};
    final battingSeen = <String>{};

    var unmatchedTeams = 0;

    void takeTable(String tableId, int minCells, void Function(m_player_career row, List<Element> cells) apply, bool batting) {
      final table = doc.querySelector('#$tableId');
      if (table == null) return;
      for (final tr in table.querySelectorAll('tr.registerStats')) {
        final cells = tr.children.where((e) => e.localName == 'td').toList();
        if (cells.length < minCells) continue;
        final year = int.tryParse(cells[0].text.replaceAll(RegExp(r'\s'), '')) ?? 0;
        if (year <= 0) continue;
        final teamLabel = cells[1].text.replaceAll(RegExp(r'\s'), '');
        final teamId = _matchClubId(teamLabel, clubs);
        if (teamId == null) {
          unmatchedTeams++;
          print('所属球団を特定できません: $year $teamLabel');
          continue;
        }
        final key = '$year|$teamId';
        final row = byYear.putIfAbsent(key, () {
          final created = m_player_career();
          created.int_year = year;
          created.id_team = teamId;
          return created;
        });
        apply(row, cells);
        if (batting) battingSeen.add(key);
      }
    }

    takeTable('tablefix_b', 23, (row, cells) {
      row.int_games = _cellInt(cells[2]);
      row.int_appearance = _cellInt(cells[3]);
      row.int_batting = _cellInt(cells[4]);
      row.int_runs = _cellInt(cells[5]);
      row.int_hit1 = _cellInt(cells[6]);
      row.int_hit2 = _cellInt(cells[7]);
      row.int_hit3 = _cellInt(cells[8]);
      row.int_homerun = _cellInt(cells[9]);
      row.int_total_bases = _cellInt(cells[10]);
      row.int_rbi = _cellInt(cells[11]);
      row.int_steal_base = _cellInt(cells[12]);
      row.int_steal_caught = _cellInt(cells[13]);
      row.int_sacrifice = _cellInt(cells[14]);
      row.int_four_batting = _cellInt(cells[16]);
      row.int_dead_batting = _cellInt(cells[17]);
      row.int_strike_out_batting = _cellInt(cells[18]);
      row.int_double_play = _cellInt(cells[19]);
      row.double_average_batting = _cellDouble(cells[20]);
      row.double_average_slugging = _cellDouble(cells[21]);
      row.double_average_onbase = _cellDouble(cells[22]);
    }, true);

    takeTable('tablefix_p', 24, (row, cells) {
      if (!battingSeen.contains('${row.int_year}|${row.id_team}')) {
        row.int_games = _cellInt(cells[2]);
      }
      row.int_pitching = _cellInt(cells[2]);
      row.int_win = _cellInt(cells[3]);
      row.int_lose = _cellInt(cells[4]);
      row.int_save = _cellInt(cells[5]);
      row.int_hold = _cellInt(cells[6]);
      row.int_hold_point = _cellInt(cells[7]);
      row.int_complete_game = _cellInt(cells[8]);
      row.int_shutout = _cellInt(cells[9]);
      row.int_without_walks = _cellInt(cells[10]);
      row.double_average_win = _cellDouble(cells[11]);
      row.int_batter = _cellInt(cells[12]);
      row.double_inning = _cellDouble(cells[13]);
      row.int_hit_pitcher = _cellInt(cells[14]);
      row.int_homerun_pitcher = _cellInt(cells[15]);
      row.int_four_pitcher = _cellInt(cells[16]);
      row.int_dead_pitcher = _cellInt(cells[17]);
      row.int_strike_out_pitcher = _cellInt(cells[18]);
      row.int_wild_pitch = _cellInt(cells[19]);
      row.int_balk = _cellInt(cells[20]);
      row.int_runs_allowed = _cellInt(cells[21]);
      row.int_earned_runds = _cellInt(cells[22]);
      row.double_average_earned_runs = _cellDouble(cells[23]);
    }, false);

    page.rows = byYear.values.toList()..sort((a, b) => a.int_year.compareTo(b.int_year));
    page.isRookie = page.hasStatsTable && unmatchedTeams == 0 && !page.hasMlb && _withinRookieWindow(page.rows);
    return page;
  }

  static String _profileText(Document doc, String label) {
    for (final tr in doc.querySelectorAll('tr')) {
      final th = tr.querySelector('th');
      if (th == null || th.text.trim() != label) continue;
      final td = tr.querySelector('td');
      if (td != null) return td.text.trim();
    }
    return '';
  }

  /// 経歴欄のNPB以外の球団。高校・大学・マイナーは除く。巨人の正式名称に「ジャイアンツ」が含まれても、NPBの略称が含まれるトークンはNPB所属として外す。
  static List<int> outsideClubIds(String career, List<CareerClub> clubs) {
    final ids = <int>[];
    final tokens = career.split(RegExp(r'\s*[-－–—]\s*')).map((s) => s.trim()).where((s) => s.isNotEmpty);
    for (final token in tokens) {
      if (_skipCareerToken(token)) continue;
      final id = _matchOutsideClubId(token, clubs);
      if (id == null || ids.contains(id)) continue;
      ids.add(id);
    }
    return ids;
  }

  static bool _skipCareerToken(String token) {
    final name = token.replaceAll('・', '').replaceAll(RegExp(r'[\s　]'), '');
    if (name.isEmpty) return true;
    if (name.contains('マイナー') || name.contains('独立')) return true;
    if (name.contains('高校') || name.contains('大学')) return true;
    return name.endsWith('高') || name.endsWith('大') || name.endsWith('校');
  }

  static int? _matchOutsideClubId(String token, List<CareerClub> clubs) {
    final name = token.replaceAll('・', '').replaceAll(RegExp(r'[\s　]'), '');
    if (name.isEmpty) return null;
    final npb = clubs.where((c) => c.league == 1 || c.league == 2);
    if (npb.any((c) {
      final short = c.shortName.replaceAll('・', '');
      return short.length >= 2 && name.contains(short);
    })) {
      return null;
    }
    int? bestId;
    var best = 0;
    for (final club in clubs) {
      if (club.league < 3) continue;
      final short = club.shortName.replaceAll('・', '').replaceAll(RegExp(r'[\s　]'), '');
      final full = club.fullName.replaceAll('・', '').replaceAll(RegExp(r'[\s　]'), '');
      var score = 0;
      if (short.length >= 2 && name.contains(short)) score = short.length;
      if (name.length >= 2 && full.contains(name)) score = max(score, name.length);
      if (score > best) {
        best = score;
        bestId = club.id;
      }
    }
    return bestId;
  }

  /// 年度別成績表に出てこない他リーグ在籍を、NPB初年度の前年の所属として残す。
  /// すでにNPB以外の年度別成績がある選手は上書きしない。
  static Future<void> _ensureOutsideLeagueRows(
    Connection conn,
    int idPlayer,
    NpbCareerPage page,
    List<CareerClub> clubs,
  ) async {
    final covered = page.rows.map((row) => row.id_team).toSet();
    final ids = outsideClubIds(page.careerText, clubs).where((id) => !covered.contains(id)).toList();
    if (ids.isEmpty) return;
    final already = await conn.execute(
      '''
        SELECT 1
        FROM m_player_career AS c
        JOIN m_team AS t ON t.id = c.id_team
        WHERE c.id_player = \$1::int
          AND COALESCE(c.flg_delete, FALSE) = FALSE
          AND COALESCE(t.id_league, 0) >= 3
        LIMIT 1
      ''',
      parameters: [idPlayer],
    );
    if (already.isNotEmpty) return;
    final npbYears = page.rows.map((row) => row.int_year).where((year) => year > 0);
    final first = npbYears.isEmpty ? DateTimeTool.getThisYear() : npbYears.reduce(min);
    final year = first - 1;
    if (year < 1900) return;
    for (final teamId in ids) {
      await conn.execute(
        '''
          INSERT INTO m_player_career
            (id_player, int_year, id_team, int_games, flg_delete, crtat, updat)
          SELECT \$1::int, \$2::int, \$3::int, 0, FALSE, NOW(), NOW()
          WHERE NOT EXISTS (
            SELECT 1 FROM m_player_career
            WHERE id_player = \$1::int AND int_year = \$2::int AND id_team = \$3::int
              AND COALESCE(flg_delete, FALSE) = FALSE
          )
        ''',
        parameters: [idPlayer, year, teamId],
      );
    }
  }

  /// 経歴の所属遍歴に、m_team.id_league が 3 または 4 の球団が含まれるか。
  static bool _careerHasMlb(String career, List<CareerClub> clubs) {
    final tokens = career.split(RegExp(r'\s*[-－–—]\s*')).map((s) => s.trim()).where((s) => s.isNotEmpty);
    final npb = clubs.where((c) => c.league == 1 || c.league == 2);
    final mlb = clubs.where((c) => c.league == 3 || c.league == 4);
    for (final token in tokens) {
      final name = token.replaceAll('・', '').replaceAll(RegExp(r'\s'), '');
      final npbHit = npb.any((c) => c.shortName.length >= 2 && name.contains(c.shortName));
      if (npbHit) continue;
      final mlbHit = mlb.any((c) {
        if (c.shortName.length >= 2 && name.contains(c.shortName)) return true;
        final full = c.fullName.replaceAll('・', '').replaceAll(RegExp(r'\s'), '');
        return name.length >= 2 && full.contains(name);
      });
      if (mlbHit) return true;
    }
    return false;
  }

  static int? matchCareerClubId(
    String raw,
    List<CareerClub> clubs, {
    bool preferMlb = false,
  }) =>
      _matchClubId(raw, clubs, preferMlb: preferMlb);

  static int? _matchClubId(
    String raw,
    List<CareerClub> clubs, {
    bool preferMlb = false,
  }) {
    final name = raw.replaceAll(RegExp(r'[\s　]'), '').replaceAll('・', '');
    if (name.isEmpty) return null;
    int? bestId;
    var bestScore = 0;
    for (final club in clubs) {
      final short = club.shortName.replaceAll('・', '');
      final full = club.fullName.replaceAll(RegExp(r'[\s　]'), '').replaceAll('・', '');
      var score = 0;
      if (short.length >= 2 && name.contains(short)) score = short.length * 10;
      if (name.length >= 2 && full.contains(name)) score = max(score, name.length * 10 + 1);
      if (score == 0) continue;
      final leagueBonus = preferMlb ? ((club.league == 3 || club.league == 4) ? 1 : 0) : ((club.league == 1 || club.league == 2) ? 1 : 0);
      final total = score * 10 + leagueBonus;
      if (total > bestScore) {
        bestScore = total;
        bestId = club.id;
      }
    }
    return bestId;
  }

  /// 初年度から5年のあいだだけ新人候補。期間を過ぎていれば対象外。
  /// 期間内は、今季より前の通算打席が60以内、かつ通算投球回が30以内。
  /// 基準に達したシーズンも新人王の有資格なので、今季の成績は通算に含めない。
  static bool _withinRookieWindow(List<m_player_career> rows) {
    final years = rows.map((r) => r.int_year).where((y) => y > 0);
    if (years.isEmpty) return true;
    final first = years.reduce(min);
    final last = first + 4;
    final thisYear = DateTimeTool.getThisYear();
    if (thisYear > last) return false;
    var pa = 0;
    var thirds = 0;
    for (final row in rows) {
      if (row.int_year < first || row.int_year > last || row.int_year >= thisYear) continue;
      pa += row.int_appearance;
      thirds += _ipThirds(row.double_inning);
    }
    return pa <= 60 && thirds <= 90;
  }

  /// 186.1 のような野球の投球回を、1/3回単位の整数にする。
  static int _ipThirds(double ip) {
    final whole = ip.truncate();
    final frac = ((ip - whole) * 10).round().clamp(0, 2);
    return whole * 3 + frac;
  }

  static int _cellInt(Element cell) {
    return int.tryParse(cell.text.replaceAll(RegExp(r'\s'), '')) ?? 0;
  }

  static double _cellDouble(Element cell) {
    return double.tryParse(cell.text.replaceAll(RegExp(r'\s'), '')) ?? 0;
  }

  /// 盗塁と盗塁死から成功率（%）。表示は小数1桁。企図が無ければ null。
  static double? stolenBaseSuccessPercent(int steals, int caught) {
    final attempts = steals + caught;
    if (steals < 0 || caught < 0 || attempts <= 0) return null;
    return (steals * 1000 / attempts).round() / 10;
  }

  /// 162.1 は 162回1/3。小数のまま割らない。
  static double baseballInnings(String raw) {
    final v = double.tryParse(raw.trim()) ?? 0;
    if (v <= 0) return 0;
    final whole = v.truncate();
    final thirds = ((v - whole) * 10).round().clamp(0, 2);
    return whole + thirds / 3.0;
  }

  /// 奪三振と与四球から K/BB。与四球が無い選手は順位に載せない。
  static double? strikeoutsPerWalk(int strikeouts, int walks) {
    if (strikeouts < 0 || walks <= 0) return null;
    return (strikeouts * 100 / walks).round() / 100;
  }

  /// 与四球と投球回から BB/9。表示は小数2桁。
  static double? walksPerNine(int walks, String innings) {
    final ip = baseballInnings(innings);
    if (walks < 0 || ip <= 0) return null;
    return (walks * 9 / ip * 100).round() / 100;
  }

  /// 同値は同じ順位。次の順位は人数分飛ばす。
  static void assignCompetitionRanks(List<t_stats_player> rows, {required bool higherIsBetter}) {
    rows.sort((a, b) {
      final cmp = higherIsBetter ? b.stats.compareTo(a.stats) : a.stats.compareTo(b.stats);
      if (cmp != 0) return cmp;
      return b.cnt_play.compareTo(a.cnt_play);
    });
    var rank = 0;
    double? prev;
    for (var i = 0; i < rows.length; i++) {
      if (prev == null || rows[i].stats != prev) {
        rank = i + 1;
        prev = rows[i].stats;
      }
      rows[i].int_rank = rank;
    }
  }

  static Future<Response> fetchStatsPlayerNPB(Connection conn) async {
    try {
      await InjuryList.removeExcludedSource(conn);
    } catch (_) {
      print('旧出典の怪我人情報の整理失敗: 登録済み情報を保持して成績更新を継続します');
    }
    await RegisteredPosition.syncNpb(conn);
    final response = await fetchStatsPlayerForLeagues(conn, const [1, 2]);
    await backfillRankingBirthplaces(conn);
    await DisplaySnapshot.refreshPlayers(conn, DateTimeTool.getThisYear());
    return response;
  }

  /// 個人成績表の選手ページから、未登録の出身地を埋める。佐賀出身の「佐」に使う。
  static Future<int> backfillRankingBirthplaces(Connection conn) async {
    final pages = Postgres.toMap(await conn.execute(AppSql.selectStatsDetails(leagueIds: const [1, 2])));
    final profiles = <String, ({String name, String team})>{};
    for (final stat in pages) {
      final url = '${stat['url'] ?? ''}'.trim();
      if (url.isEmpty || url.contains('/mlb/')) continue;
      http.Response res;
      try {
        res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      } catch (e) {
        print('出身地ランキング取得失敗: $e');
        continue;
      }
      if (res.statusCode != 200) continue;
      final doc = parse(_decodeHtml(res));
      for (final tr in doc.querySelectorAll('#js-playerTable tr')) {
        final tds = tr.querySelectorAll('td');
        if (tds.length < 2) continue;
        final parsed = _parseYahooRankingPlayerCell(tds[1].text);
        if (parsed.player.isEmpty || parsed.team.isEmpty) continue;
        final href = tds[1].querySelector('a')?.attributes['href']?.trim() ?? '';
        if (href.isEmpty) continue;
        final profileUrl = href.startsWith('http') ? href : 'https://baseball.yahoo.co.jp$href';
        profiles.putIfAbsent(profileUrl, () => (name: StringTool.noSpace(parsed.player), team: parsed.team));
      }
    }

    var updated = 0;
    for (final entry in profiles.entries) {
      final found = await conn.execute(
        '''
          SELECT p.id
          FROM m_player p
          JOIN m_team t ON t.id = p.id_team
          WHERE regexp_replace(COALESCE(p.name_full, ''), '[[:space:]]', '', 'g') LIKE '%' || \$1 || '%'
            AND t.name_shortest = \$2
            AND COALESCE(p.id_place_birth, 0) = 0
            AND COALESCE(p.flg_delete, FALSE) = FALSE
        ''',
        parameters: [entry.value.name, entry.value.team],
      );
      if (found.length != 1) continue;
      final playerId = found.first.toColumnMap()['id'] as int;
      try {
        final res = await http.get(Uri.parse(entry.key)).timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) continue;
        final doc = parse(_decodeHtml(res));
        await BirthPlaceRegistry.applyFromProfile(conn, playerId, doc);
        await BirthPlaceRegistry.applyBirthDate(conn, playerId, BirthPlaceRegistry.extractBirthDate(doc));
        updated++;
      } catch (e) {
        print('出身地取得スキップ (${entry.value.name}): $e');
      }
    }
    print('出身地の補完数$updated');
    return updated;
  }

  /// 与四球率と同じ投手ランキング URL で K/BB を計算できるよう、指標と URL を足す。
  static Future<void> ensureKbbStat(Connection conn) async {
    await conn.execute('''
      INSERT INTO m_stats (
        title, flg_pitcher, flg_positive, flg_delete, int_index, code_display, title_shortest,
        crtpgm, updpgm, crtat, updat
      )
      SELECT
        'K/BB', TRUE, TRUE, FALSE,
        COALESCE((SELECT MAX(int_index) FROM m_stats), 0) + 1,
        'DEC_2', 'KBB',
        'K/BB', 'K/BB', NOW(), NOW()
      WHERE NOT EXISTS (
        SELECT 1 FROM m_stats WHERE title = 'K/BB' AND COALESCE(flg_delete, FALSE) = FALSE
      )
    ''');
    await conn.execute('''
      INSERT INTO m_stats_details (
        id_stats, id_league, flg_predict, url, int_idx_col, id_website, flg_delete,
        int_idx_col_details, int_idx_row_details, crtpgm, updpgm, crtat, updat
      )
      SELECT
        k.id, d.id_league, FALSE, d.url, d.int_idx_col, d.id_website, FALSE,
        d.int_idx_col_details, d.int_idx_row_details, 'K/BB', 'K/BB', NOW(), NOW()
      FROM m_stats k
      JOIN m_stats src ON src.title = '与四球率' AND COALESCE(src.flg_delete, FALSE) = FALSE
      JOIN m_stats_details d
        ON d.id_stats = src.id
       AND COALESCE(d.flg_delete, FALSE) = FALSE
       AND COALESCE(d.url, '') <> ''
      WHERE k.title = 'K/BB'
        AND COALESCE(k.flg_delete, FALSE) = FALSE
        AND NOT EXISTS (
          SELECT 1 FROM m_stats_details x
          WHERE x.id_stats = k.id AND x.id_league = d.id_league
        )
    ''');
  }

  /// Register RISP rankings; qualification is checked against PA and team games
  /// when building and reading the display snapshot, including supplemental rows.
  static Future<void> ensureRispStat(Connection conn) async {
    await conn.execute("""
      INSERT INTO m_stats (title,flg_pitcher,flg_positive,flg_delete,int_index,
        code_display,title_shortest,crtpgm,updpgm,crtat,updat)
      SELECT '得点圏打率',false,true,false,
        COALESCE((SELECT MAX(int_index) FROM m_stats),0)+1,
        code_display,'得点圏','RISP','RISP',NOW(),NOW()
      FROM m_stats WHERE title='打率' AND NOT COALESCE(flg_delete,false)
        AND NOT EXISTS (SELECT 1 FROM m_stats WHERE title='得点圏打率' AND NOT COALESCE(flg_delete,false))
      LIMIT 1
    """);
    await conn.execute("""
      INSERT INTO m_stats_details (id_stats,id_league,flg_predict,url,int_idx_col,
        id_website,flg_delete,int_idx_col_details,int_idx_row_details,crtpgm,updpgm,crtat,updat)
      SELECT k.id,d.id_league,false,
        CASE WHEN d.url LIKE '%type=%' THEN regexp_replace(d.url,'type=[^&]*','type=risp')
          ELSE d.url || CASE WHEN d.url LIKE '%?%' THEN '&' ELSE '?' END || 'type=risp' END,24,d.id_website,false,
        d.int_idx_col_details,d.int_idx_row_details,'RISP','RISP',NOW(),NOW()
      FROM m_stats k JOIN m_stats src ON src.title='打率' AND NOT COALESCE(src.flg_delete,false)
      JOIN m_stats_details d ON d.id_stats=src.id AND NOT COALESCE(d.flg_delete,false)
      WHERE k.title='得点圏打率' AND NOT COALESCE(k.flg_delete,false)
        AND d.url LIKE '%baseball.yahoo.co.jp/%'
        AND NOT EXISTS (SELECT 1 FROM m_stats_details x WHERE x.id_stats=k.id AND x.id_league=d.id_league AND NOT COALESCE(x.flg_delete,false))
    """);
  }

  /// 勝率の専用ランキングを取得し、提供元の対象投手と順位を保持する。
  static Future<void> ensureWinningPercentageStat(Connection conn) async {
    await conn.execute("""
      INSERT INTO m_stats (title,flg_pitcher,flg_positive,flg_delete,int_index,
        code_display,title_shortest,crtpgm,updpgm,crtat,updat)
      SELECT '勝率',true,true,false,
        COALESCE((SELECT MAX(int_index) FROM m_stats),0)+1,
        'NUM_NO_ZERO_3','勝率','WIN_RATE','WIN_RATE',NOW(),NOW()
      FROM m_stats WHERE title='防御率' AND NOT COALESCE(flg_delete,false)
        AND NOT EXISTS (SELECT 1 FROM m_stats WHERE title='勝率' AND NOT COALESCE(flg_delete,false))
      LIMIT 1
    """);
    await conn.execute("""
      INSERT INTO m_stats_details (id_stats,id_league,flg_predict,url,int_idx_col,
        id_website,flg_delete,int_idx_col_details,int_idx_row_details,crtpgm,updpgm,crtat,updat)
      SELECT k.id,d.id_league,false,
        CASE WHEN d.url LIKE '%type=%' THEN regexp_replace(d.url,'type=[^&]*','type=wpct')
          ELSE d.url || CASE WHEN d.url LIKE '%?%' THEN '&' ELSE '?' END || 'type=wpct' END,13,d.id_website,false,
        13,1,'WIN_RATE','WIN_RATE',NOW(),NOW()
      FROM m_stats k JOIN m_stats src ON src.title='防御率' AND NOT COALESCE(src.flg_delete,false)
      JOIN m_stats_details d ON d.id_stats=src.id AND NOT COALESCE(d.flg_delete,false)
      WHERE k.title='勝率' AND NOT COALESCE(k.flg_delete,false)
        AND d.url LIKE '%baseball.yahoo.co.jp/%'
        AND NOT EXISTS (SELECT 1 FROM m_stats_details x WHERE x.id_stats=k.id AND x.id_league=d.id_league AND NOT COALESCE(x.flg_delete,false))
    """);
    await conn.execute("""
      UPDATE m_stats_details d SET
        url=regexp_replace(d.url,'type=[^&]*','type=wpct'),
        int_idx_col_details=13,int_idx_row_details=1
      FROM m_stats s WHERE s.id=d.id_stats AND s.title='勝率'
        AND d.url LIKE '%baseball.yahoo.co.jp/%' AND d.url LIKE '%type=%'
        AND NOT COALESCE(d.flg_delete,false)
    """);
  }

  /// HPの専用ランキングを取得し、提供元の対象投手と順位を保持する。
  static Future<void> ensureHoldPointsStat(Connection conn) async {
    await conn.execute("""
      INSERT INTO m_stats (title,flg_pitcher,flg_positive,flg_delete,int_index,
        code_display,title_shortest,crtpgm,updpgm,crtat,updat)
      SELECT 'HP',true,true,false,
        COALESCE((SELECT MAX(int_index) FROM m_stats),0)+1,
        'INTEGER','HP','HOLD_POINTS','HOLD_POINTS',NOW(),NOW()
      FROM m_stats WHERE title='防御率' AND NOT COALESCE(flg_delete,false)
        AND NOT EXISTS (SELECT 1 FROM m_stats WHERE title='HP' AND NOT COALESCE(flg_delete,false))
      LIMIT 1
    """);
    await conn.execute("""
      INSERT INTO m_stats_details (id_stats,id_league,flg_predict,url,int_idx_col,
        id_website,flg_delete,int_idx_col_details,int_idx_row_details,crtpgm,updpgm,crtat,updat)
      SELECT k.id,d.id_league,false,
        CASE WHEN d.url LIKE '%type=%' THEN regexp_replace(d.url,'type=[^&]*','type=hldp')
          ELSE d.url || CASE WHEN d.url LIKE '%?%' THEN '&' ELSE '?' END || 'type=hldp' END,11,d.id_website,false,
        d.int_idx_col_details,d.int_idx_row_details,'HOLD_POINTS','HOLD_POINTS',NOW(),NOW()
      FROM m_stats k JOIN m_stats src ON src.title='防御率' AND NOT COALESCE(src.flg_delete,false)
      JOIN m_stats_details d ON d.id_stats=src.id AND NOT COALESCE(d.flg_delete,false)
      WHERE k.title='HP' AND NOT COALESCE(k.flg_delete,false)
        AND d.id_league IN (1,2) AND d.url LIKE '%baseball.yahoo.co.jp/%'
        AND NOT EXISTS (SELECT 1 FROM m_stats_details x WHERE x.id_stats=k.id AND x.id_league=d.id_league AND NOT COALESCE(x.flg_delete,false))
    """);
  }

  /// NPB / MLB 共通。指定リーグの m_stats_details URL を巡回して個人成績を登録する。
  static Future<Response> fetchStatsPlayerForLeagues(Connection conn, List<int> leagueIds, {String? onlyTitle}) async {
    await ensureKbbStat(conn);
    await ensureRispStat(conn);
    await ensureWinningPercentageStat(conn);
    await ensureHoldPointsStat(conn);
    // t_stats_player は履歴用に削除せず INSERT のみ。
    // t_stats_player_latest のみ同内容で deleteInsert する。
    final results = await conn.execute(AppSql.selectStatsDetails(leagueIds: leagueIds));
    final stats = Postgres.toMap(results);

    for (final stat in stats) {
      final title = '${stat['title'] ?? ''}'.trim();
      if (onlyTitle != null && title != onlyTitle) continue;
      print('statsID:${stat['id_stats']} $title');
      var url = '${stat['url'] ?? ''}'.trim();
      if (url.isEmpty) continue;
      // MLB: DB に古い gameKindId=1/2 や誤った /npb/ パスが残っていても補正する。
      final leagueId = int.tryParse('${stat['id_league']}') ?? 0;
      if (leagueId == 3 || leagueId == 4) {
        url = url.replaceAll('/npb/stats/', '/mlb/stats/');
        url = url.replaceAllMapped(RegExp(r'gameKindId=(\d+)'), (match) {
          final id = match.group(1)!;
          if (id == '1') return 'gameKindId=1001';
          if (id == '2') return 'gameKindId=1002';
          return match.group(0)!;
        });
      }
      http.Response res;
      try {
        res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 45));
      } catch (e) {
        print('個人成績URL取得失敗 ($title): $e');
        continue;
      }
      if (res.statusCode != 200) {
        print('個人成績HTTP ${res.statusCode} ($title) $url');
        continue;
      }

      final doc = parse(_decodeHtml(res));
      final tables = doc.querySelectorAll('#js-playerTable');
      if (tables.isEmpty) {
        print('個人成績テーブルなし ($title) $url');
        continue;
      }

      final table = tables.first;
      final rankingRows = table.querySelectorAll('tr').toList();
      final seenRows = rankingRows.map((r) => r.text.trim()).toSet();
      // Follow the provider's own page links when fewer than 50 players are on
      // the first page. Keep requests bounded and within the same ranking URL.
      final baseUri = Uri.parse(url);
      final pages = <Uri>{};
      for (final link in doc.querySelectorAll('a[href]')) {
        final candidate = baseUri.resolve(link.attributes['href']!);
        final page = int.tryParse(candidate.queryParameters['page'] ?? '');
        if (candidate.origin == baseUri.origin && candidate.path == baseUri.path && page != null && page > 1 && page <= 5 && baseUri.queryParameters.entries.where((e) => e.key != 'page').every((e) => candidate.queryParameters[e.key] == e.value)) {
          pages.add(candidate);
        }
      }
      final orderedPages = pages.toList()..sort((a, b) => int.parse(a.queryParameters['page']!).compareTo(int.parse(b.queryParameters['page']!)));
      for (final page in orderedPages) {
        if (rankingRows.where((r) => r.querySelectorAll('td').isNotEmpty).length >= 50) break;
        try {
          final next = await http.get(page).timeout(const Duration(seconds: 15));
          if (next.statusCode != 200) break;
          final nextRows = parse(_decodeHtml(next)).querySelectorAll('#js-playerTable tr');
          for (final row in nextRows) {
            if (row.querySelectorAll('td').isNotEmpty && seenRows.add(row.text.trim())) rankingRows.add(row);
          }
        } catch (_) {
          break;
        }
      }
      List<t_stats_player> listStats = [];
      final colIdx = title == 'ホールド'
          ? table.querySelectorAll('thead th').indexWhere((th) => th.text.replaceAll(RegExp(r'\s|　'), '') == 'ホールド')
          : title == 'HP'
              ? table.querySelectorAll('thead th').indexWhere((th) => th.text.replaceAll(RegExp(r'\s|　'), '').replaceAll('Ｈ', 'H').replaceAll('Ｐ', 'P') == 'HP')
              : title == '勝率'
                  ? yahooRankingColumn(table, '勝率')
                  : title == '得点圏打率'
                      ? table.querySelectorAll('thead th').indexWhere((th) => th.text.replaceAll(RegExp(r'\s'), '').contains('得点圏'))
                      : int.tryParse('${stat['int_idx_col']}') ?? 0;
      final isPitcherTable = url.contains('/pitcher');

      for (final tr in rankingRows) {
        try {
          final tds = tr.querySelectorAll('td');
          if (tds.isEmpty) continue;

          final cols = tds.map((td) => td.text.trim()).toList();
          if (cols.length < 2) continue;

          final parsed = _parseYahooRankingPlayerCell(cols[1]);
          var namePlayer = parsed.player;
          final nameTeamHome = parsed.team;
          if (namePlayer.isEmpty || nameTeamHome.isEmpty) continue;

          //同じ球団内に同じ名字の選手が複数在籍していないかチェックする
          final resultPlayer = await Postgres.execute(
            conn,
            AppSql.selectPlayerWhereFullNameAndTeamIDLike(),
            data: [StringTool.noSpace(namePlayer), nameTeamHome],
          );

          if (resultPlayer.length > 1) {
            //一つの球団に同じ名字の選手が複数人在籍している場合、さらに選手ページをクリックしてフルネームを取得する
            final href = tds[1].querySelector('a')?.attributes['href']?.trim() ?? '';
            if (href.isNotEmpty) {
              final urlPlayer = href.startsWith('http') ? href : 'https://baseball.yahoo.co.jp$href';
              final resPlayer = await http.get(Uri.parse(urlPlayer));
              if (resPlayer.statusCode == 200) {
                final docPlayer = parse(_decodeHtml(resPlayer));
                final ruby = docPlayer.querySelector('ruby.bb-profile__ruby')?.text ?? '';
                if (ruby.isNotEmpty) {
                  namePlayer = ruby.split('（')[0].trim();
                }
              }
            }
          }

          // Yahoo の個人成績表。野手は 4打席 18盗塁 19盗塁死、投手は 3登板 14投球回 19与四球。
          double? value;
          var playCount = 0;
          var appearances = 0;
          var starts = 0;
          var innings = 0.0;
          var wins = 0;
          var strikeouts = 0;
          var era = 0.0;
          int? rank = int.tryParse(cols[0]);
          if (title == '盗塁成功率') {
            final steals = int.tryParse(cols.elementAtOrNull(18) ?? '') ?? -1;
            final caught = int.tryParse(cols.elementAtOrNull(19) ?? '') ?? -1;
            value = stolenBaseSuccessPercent(steals, caught);
            playCount = steals + caught;
            rank = null;
          } else if (title == '与四球率') {
            final walks = int.tryParse(cols.elementAtOrNull(19) ?? '') ?? -1;
            final rawIp = cols.elementAtOrNull(14) ?? '';
            value = walksPerNine(walks, rawIp);
            innings = double.tryParse(rawIp) ?? 0;
            appearances = int.tryParse(cols.elementAtOrNull(3) ?? '') ?? 0;
            playCount = innings > 0 ? innings.truncate() : 0;
            rank = null;
          } else if (title == 'K/BB') {
            final kCount = int.tryParse(cols.elementAtOrNull(17) ?? '') ?? -1;
            final walkCount = int.tryParse(cols.elementAtOrNull(19) ?? '') ?? -1;
            final rawIp = cols.elementAtOrNull(14) ?? '';
            value = strikeoutsPerWalk(kCount, walkCount);
            innings = double.tryParse(rawIp) ?? 0;
            if (innings <= 0) value = null;
            appearances = int.tryParse(cols.elementAtOrNull(3) ?? '') ?? 0;
            strikeouts = kCount > 0 ? kCount : 0;
            playCount = walkCount > 0 ? walkCount : 0;
            rank = null;
          } else if (colIdx >= 0 && colIdx < cols.length) {
            value = double.tryParse(cols[colIdx]);
            if (isPitcherTable) {
              appearances = int.tryParse(cols.elementAtOrNull(3) ?? '') ?? 0;
              starts = int.tryParse(cols.elementAtOrNull(4) ?? '') ?? 0;
              wins = int.tryParse(cols.elementAtOrNull(8) ?? '') ?? 0;
              innings = double.tryParse(cols.elementAtOrNull(14) ?? '') ?? 0;
              strikeouts = int.tryParse(cols.elementAtOrNull(17) ?? '') ?? 0;
              era = double.tryParse(cols.elementAtOrNull(2) ?? '') ?? 0;
              playCount = innings > 0 ? innings.truncate() : 0;
            } else {
              playCount = int.tryParse(cols.elementAtOrNull(4) ?? '') ?? 0;
            }
          }
          if (value == null) continue;

          t_stats_player statsPlayer = t_stats_player();
          statsPlayer.id_league = stat['id_league'] as int;
          statsPlayer.id_stats = stat['id_stats'] as int;
          statsPlayer.stats = value;
          statsPlayer.cnt_play = playCount;
          statsPlayer.int_rank = rank ?? 0;
          statsPlayer.playerName = StringTool.noSpace(namePlayer);
          statsPlayer.teamName = nameTeamHome;
          statsPlayer.seasonAppearances = appearances;
          statsPlayer.seasonStarts = starts;
          statsPlayer.seasonInnings = innings;
          statsPlayer.seasonWins = wins;
          statsPlayer.seasonStrikeouts = strikeouts;
          statsPlayer.seasonEra = era;
          final playerHref = tds[1].querySelector('a[href*="/mlb/player/"]')?.attributes['href']?.trim() ?? tds[1].querySelector('a')?.attributes['href']?.trim() ?? '';
          if (playerHref.isNotEmpty) {
            statsPlayer.playerUrl = playerHref.startsWith('http') ? playerHref : 'https://baseball.yahoo.co.jp$playerHref';
          }
          listStats.add(statsPlayer);
        } catch (e) {
          print('個人成績行スキップ ($title): $e');
        }
      } //for選手

      if (title == '盗塁成功率' || title == '得点圏打率') {
        assignCompetitionRanks(listStats, higherIsBetter: true);
      } else if (title == '与四球率') {
        assignCompetitionRanks(listStats, higherIsBetter: false);
      } else if (title == 'K/BB') {
        assignCompetitionRanks(listStats, higherIsBetter: true);
      }
      if (listStats.isEmpty) continue;

      final leagueIdForPlayers = int.tryParse('${stat['id_league']}') ?? 0;
      if (leagueIdForPlayers == 3 || leagueIdForPlayers == 4) {
        for (final row in listStats) {
          await _ensureMlbRankingPlayer(
            conn,
            row.playerName,
            row.teamName,
            playerUrl: row.playerUrl,
          );
        }
      }
      if (isPitcherTable) {
        for (final row in listStats) {
          if (row.seasonAppearances <= 0 && row.seasonInnings <= 0) continue;
          await upsertPitcherSeasonLine(
            conn,
            playerName: row.playerName,
            teamToken: row.teamName,
            appearances: row.seasonAppearances,
            starts: row.seasonStarts,
            innings: row.seasonInnings,
            wins: row.seasonWins,
            strikeouts: row.seasonStrikeouts,
            era: row.seasonEra,
          );
        }
      }

      var sql = AppSql.selectInsertStatsPlayer(listStats);

      var cntRows = await Postgres.execute(conn, sql);
      print("個人成績の登録数${cntRows.affectedRows}");

      // t_stats_player_latest を同内容で deleteInsert
      await conn.execute(
        AppSql.deleteStatsPlayerLatestByStats(),
        parameters: [stat['id_stats'] as int, stat['id_league'] as int],
      );
      final cntLatest = await Postgres.execute(
        conn,
        AppSql.selectInsertStatsPlayer(
          listStats,
          tableName: t_stats_player_latest().tableName,
        ),
      );
      print("個人成績latestの登録数${cntLatest.affectedRows}");
    } //for stat

    //予想者が予想した選手がランク外だった場合は選手個人のサイトをスクレイピングして個人成績を取得する
    List<DBModel> listStatsPlayerNoRank = [];
    final resultStatsPlayer = await Postgres.execute(conn, AppSql.selectStatsPlayerNoRank(), data: [DateTimeTool.getThisYear()]);
    final statsPlayerMap = Postgres.toMap(resultStatsPlayer);
    final leagueIdSet = leagueIds.toSet();

    final supplementalPages = <String, Document>{};
    if (statsPlayerMap.isNotEmpty) {
      for (final stats_player in statsPlayerMap) {
        if (onlyTitle != null && stats_player['title'] != onlyTitle) continue;
        final rowLeague = int.tryParse('${stats_player['id_league']}') ?? 0;
        if (!leagueIdSet.contains(rowLeague)) continue;
        try {
          print(stats_player);
          var url = '${stats_player['url'] ?? ''}';
          if (url.isEmpty) continue;

          var doc = supplementalPages[url];
          if (doc == null) {
            final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
            if (res.statusCode != 200) continue;
            doc = parse(_decodeHtml(res));
            supplementalPages[url] = doc;
          }
          if (rowLeague == 3 || rowLeague == 4) {
            final pitching = stats_player['flg_pitcher'] == true;
            final values = mlbProfileStats(doc, pitching: pitching);
            final value = values[mlbProfileStatLabel('${stats_player['title']}')];
            if (value == null) continue;
            final count = values[pitching ? '投球回' : '打席']?.truncate() ?? 0;
            if (!pitching && count == 0) continue;
            listStatsPlayerNoRank.add(t_stats_player()
              ..id_player = stats_player['id_player'] as int
              ..id_team = stats_player['id_team'] as int
              ..id_league = rowLeague
              ..id_stats = stats_player['id_stats'] as int
              ..stats = value
              ..cnt_play = count
              ..int_rank = 1000);
            continue;
          }
          final rows = doc.querySelectorAll('#js-tabDom01 table.bb-playerStatsTable tbody tr');
          if (rows.isEmpty) {
            print('ランク外選手テーブルなし: $url');
            continue;
          }

          var idxCol = stats_player['int_idx_col_details'] as int;
          var idxRow = stats_player['int_idx_row_details'] as int;
          if (idxRow < 0 || idxRow >= rows.length) continue;
          final detailCols = rows[idxRow].querySelectorAll('td');
          if (idxCol < 0 || idxCol >= detailCols.length) continue;

          t_stats_player statsPlayer = t_stats_player();
          statsPlayer.id_player = stats_player['id_player'] as int;
          statsPlayer.id_team = stats_player['id_team'] as int;
          statsPlayer.id_league = stats_player['id_league'] as int;
          statsPlayer.id_stats = stats_player['id_stats'] as int;
          final supplementalValue = double.tryParse(detailCols[idxCol].text.trim());
          if (supplementalValue == null) continue;
          statsPlayer.stats = supplementalValue;
          statsPlayer.int_rank = 1000;
          statsPlayer.playerName = '${stats_player['name_full'] ?? ''}';
          statsPlayer.teamName = '${stats_player['name_shortest'] ?? ''}';
          if (stats_player['flg_pitcher'] as bool) {
            //投手の場合は投球回のセルから数値をスクレイピング（例: 12.1 → 12）
            final rawIp = detailCols.length > 14 ? detailCols[14].text.trim() : '';
            statsPlayer.cnt_play = double.tryParse(rawIp)?.truncate() ?? int.tryParse(rawIp) ?? 0;
          } else {
            //野手の場合は打席数のセルから数値をスクレイピング
            final rawPa = detailCols.length > 2 ? detailCols[2].text.trim() : '';
            statsPlayer.cnt_play = double.tryParse(rawPa)?.truncate() ?? int.tryParse(rawPa) ?? 0;
          }
          if (statsPlayer.cnt_play == 0) {
            print('☠️打席数または投球回をスクレイピングできませんでした。☠️');
          }
          print(statsPlayer.toMap());
          listStatsPlayerNoRank.add(statsPlayer);
        } catch (e) {
          print('ランク外選手スキップ: $e');
        }
      }
    }

    if (listStatsPlayerNoRank.isNotEmpty) {
      await Postgres.insertMulti(conn, listStatsPlayerNoRank);

      // t_stats_player_latest を同内容で deleteInsert
      final List<DBModel> listLatest = [];
      for (final model in listStatsPlayerNoRank) {
        final src = model as t_stats_player;
        await conn.execute(
          AppSql.deleteStatsPlayerLatestByPlayer(),
          parameters: [src.id_player, src.id_stats, src.id_league],
        );
        final latest = t_stats_player_latest();
        latest.id_league = src.id_league;
        latest.id_stats = src.id_stats;
        latest.id_player = src.id_player;
        latest.id_team = src.id_team;
        latest.int_rank = src.int_rank;
        latest.stats = src.stats;
        latest.cnt_play = src.cnt_play;
        listLatest.add(latest);
      }
      await Postgres.insertMulti(conn, listLatest);
    }

    return Response.ok('ok');
  }

  /// MLB 個人成績用。略称（NYY 等）または name_short で球団を引き、未登録選手を作る。
  /// [playerUrl] があれば出身地を取り、国・県/州を登録する。
  /// [fetchProfile] が false のときは URL 紐づけのみ（ランキング横断の一括補完用）。
  static Future<void> ensureMlbRankingPlayer(
    Connection conn,
    String playerName,
    String teamToken, {
    String? playerUrl,
    bool fetchProfile = true,
  }) async {
    await _ensureMlbRankingPlayer(
      conn,
      playerName,
      teamToken,
      playerUrl: playerUrl,
      fetchProfile: fetchProfile,
    );
  }

  static Future<void> _ensureMlbRankingPlayer(
    Connection conn,
    String playerName,
    String teamToken, {
    String? playerUrl,
    bool fetchProfile = true,
  }) async {
    final name = StringTool.noSpace(playerName);
    final teamKey = teamToken.trim();
    if (name.isEmpty || teamKey.isEmpty) return;
    Result teamRows = await Postgres.execute(conn, AppSql.selectTeamsWhereNameShortest(), data: [teamKey]);
    if (teamRows.isEmpty) {
      teamRows = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [YahooTeamNames.normalize(teamKey)]);
    }
    if (teamRows.isEmpty) {
      print('MLB個人成績: 未知の球団略称 "$teamKey" ($name)');
      return;
    }
    final teamId = teamRows.first.toColumnMap()['id'] as int;
    final resolved = await PlayerIdentity.ensure(conn, name:playerName.trim(),
        teamId:teamId, url:playerUrl);
    if (resolved <= 0) return;
    final existing = await conn.execute(
      'SELECT id,name_full,id_country,url,date_birth FROM m_player WHERE id=\$1', parameters:[resolved]);
    var playerId = 0;
    var needsCountry = true;
    var needsBirth = true;
    var storedUrl = '';
    if (existing.isNotEmpty) {
      final row = existing.first.toColumnMap();
      playerId = row['id'] as int;
      storedUrl = '${row['url'] ?? ''}'.trim();
      final countryRaw = row['id_country'];
      needsCountry = countryRaw == null || '$countryRaw' == '0';
      needsBirth = row['date_birth'] == null;
      final full = '${row['name_full'] ?? ''}';
      if (full.isEmpty) {
        await conn.execute(
          '''
            UPDATE m_player
            SET name_full = \$1::text,
                name_last = COALESCE(NULLIF(name_last, ''), \$1::text),
                updat = NOW()
            WHERE id = \$2::int
          ''',
          parameters: [name, playerId],
        );
      }
    }
    if (playerId <= 0) return;

    final url = (playerUrl ?? '').trim();
    if (url.isNotEmpty) {
      storedUrl = storedUrl.isEmpty ? url : storedUrl;
      await conn.execute(
        '''
          UPDATE m_player
          SET url = CASE WHEN COALESCE(url, '') = '' THEN \$1::text ELSE url END,
              updat = NOW()
          WHERE id = \$2::int
        ''',
        parameters: [url, playerId],
      );
    }

    if (!fetchProfile) return;
    if (!needsCountry && !needsBirth) return;
    final profileUrl = (url.isNotEmpty ? url : storedUrl).replaceFirst(RegExp(r'/top/?$'), '/');
    if (profileUrl.isEmpty) return;
    try {
      final res = await http.get(Uri.parse(profileUrl)).timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) return;
      final doc = parse(_decodeHtml(res));
      if (needsCountry) await BirthPlaceRegistry.applyFromProfile(conn, playerId, doc);
      if (needsBirth) await BirthPlaceRegistry.applyBirthDate(conn, playerId, BirthPlaceRegistry.extractBirthDate(doc));
    } catch (e) {
      print('MLBプロフィール取得スキップ ($name): $e');
    }
  }

  /// 投手ランキング行から得たシーズン成績を m_player_career に反映する。
  static Future<bool> upsertPitcherSeasonLine(
    Connection conn, {
    required String playerName,
    required String teamToken,
    required int appearances,
    int starts = 0,
    required double innings,
    int wins = 0,
    int strikeouts = 0,
    double era = 0,
  }) async {
    final name = StringTool.noSpace(playerName);
    final teamKey = teamToken.trim();
    if (name.isEmpty || teamKey.isEmpty) return false;
    if (appearances <= 0 && innings <= 0) return false;

    Result teamRows = await Postgres.execute(conn, AppSql.selectTeamsWhereNameShortest(), data: [teamKey]);
    if (teamRows.isEmpty) {
      teamRows = await Postgres.execute(conn, AppSql.selectTeamsWhereName(), data: [YahooTeamNames.normalize(teamKey)]);
    }
    if (teamRows.isEmpty) return false;
    final teamId = teamRows.first.toColumnMap()['id'] as int;

    // MLB の "C.シュリトラー" と "キャメロン・シュリトラー" を姓でつなぐ。
    final surname = name.contains('.') ? name.split('.').last.trim() : name;
    final players = await conn.execute(
      '''
        SELECT id FROM m_player
        WHERE id_team = \$1::int
          AND (
            name_full = \$2::text
            OR name_last = \$2::text
            OR COALESCE(name_last, '') || COALESCE(name_first, '') = \$2::text
            OR name_full LIKE '%' || \$2::text || '%'
            OR COALESCE(name_last, '') || COALESCE(name_first, '') LIKE '%' || \$2::text || '%'
            OR (\$3::text <> '' AND (
              name_full LIKE '%' || \$3::text || '%'
              OR name_last LIKE '%' || \$3::text || '%'
              OR name_last = \$3::text
            ))
          )
        ORDER BY
          CASE
            WHEN name_full = \$2::text OR name_last = \$2::text THEN 0
            WHEN \$3::text <> '' AND (name_full LIKE '%' || \$3::text OR name_last = \$3::text) THEN 1
            ELSE 2
          END
        LIMIT 1
      ''',
      parameters: [teamId, name, surname],
    );
    if (players.isEmpty) return false;
    final playerId = players.first.toColumnMap()['id'] as int;
    final year = DateTimeTool.getThisYear();

    final existing = await conn.execute(
      '''
        SELECT id FROM m_player_career
        WHERE id_player = \$1::int
          AND int_year = \$2::int
          AND COALESCE(flg_delete, FALSE) = FALSE
        LIMIT 1
      ''',
      parameters: [playerId, year],
    );
    if (existing.isEmpty) {
      final career = m_player_career()
        ..id_player = playerId
        ..int_year = year
        ..id_team = teamId
        ..int_pitching = appearances
        ..int_games = starts > 0 ? starts : appearances
        ..double_inning = innings
        ..int_win = wins
        ..int_strike_out_pitcher = strikeouts
        ..double_average_earned_runs = era;
      await Postgres.insert(conn, career);
      return true;
    }
    await conn.execute(
      '''
        UPDATE m_player_career
        SET int_pitching = GREATEST(COALESCE(int_pitching, 0), \$1::int),
            double_inning = GREATEST(COALESCE(double_inning, 0), \$2::float8),
            int_win = GREATEST(COALESCE(int_win, 0), \$3::int),
            int_strike_out_pitcher = GREATEST(COALESCE(int_strike_out_pitcher, 0), \$4::int),
            double_average_earned_runs = CASE
              WHEN \$5::float8 > 0 THEN \$5::float8
              ELSE COALESCE(double_average_earned_runs, 0)
            END,
            int_games = GREATEST(COALESCE(int_games, 0), \$6::int),
            id_team = \$7::int,
            updat = NOW()
        WHERE id = \$8::int
      ''',
      parameters: [
        appearances,
        innings,
        wins,
        strikeouts,
        era,
        starts > 0 ? starts : appearances,
        teamId,
        existing.first.toColumnMap()['id'],
      ],
    );
    return true;
  }

  /// Yahoo ランキング表の「選手名 (球団)」セルを NPB/MLB 共通で分解する。
  static ({String player, String team}) parseYahooRankingPlayerCell(String raw) => _parseYahooRankingPlayerCell(raw);

  /// Yahoo ランキング表の「選手名 (球団)」セルを NPB/MLB 共通で分解する。
  static ({String player, String team}) _parseYahooRankingPlayerCell(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return (player: '', team: '');
    final paren = RegExp(r'[\(（]([^\)）]+)[\)）]').firstMatch(text);
    if (paren != null) {
      final team = paren.group(1)?.trim() ?? '';
      final player = text.substring(0, paren.start).trim();
      // NPB は姓名の先頭トークン、MLB は "Y.アルバレス" のような1トークンを優先
      final tokens = player.split(RegExp(r'[\s　]+')).where((e) => e.isNotEmpty).toList();
      final nameToken = tokens.isEmpty ? player : tokens.first;
      return (player: nameToken, team: team);
    }
    final parts = text.split(RegExp(r'[\s　]+')).where((e) => e.isNotEmpty).toList();
    if (parts.length >= 2) {
      return (
        player: parts.first,
        team: parts[1].replaceAll(RegExp(r'[\(（\)）]'), ''),
      );
    }
    return (player: text, team: '');
  }
}

int _detailInt(Object? value) {
  if (value is int) return value;
  if (value is BigInt) return value.toInt();
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? 0;
}

bool _detailBool(Object? value) {
  if (value is bool) return value;
  final text = '${value ?? ''}'.toLowerCase();
  return text == 'true' || text == 't';
}

const _mlbAbbrevAliases = <String, List<String>>{
  'ATL': ['ブレーブス'],
  'MIA': ['マーリンズ'],
  'NYM': ['メッツ'],
  'PHI': ['フィリーズ'],
  'WSH': ['ナショナルズ'],
  'WAS': ['ナショナルズ'],
  'CHC': ['カブス'],
  'CIN': ['レッズ'],
  'MIL': ['ブルワーズ', 'ブリュワーズ'],
  'PIT': ['パイレーツ'],
  'STL': ['カージナルス'],
  'ARI': ['ダイヤモンドバックス', 'Dバックス'],
  'COL': ['ロッキーズ'],
  'LAD': ['ドジャース'],
  'LA': ['ドジャース'],
  'SD': ['パドレス'],
  'SDP': ['パドレス'],
  'SF': ['ジャイアンツ'],
  'BAL': ['オリオールズ'],
  'BOS': ['レッドソックス', 'Rソックス'],
  'NYY': ['ヤンキース'],
  'TB': ['レイズ'],
  'TBR': ['レイズ'],
  'TOR': ['ブルージェイズ'],
  'CWS': ['ホワイトソックス', 'Wソックス'],
  'CHW': ['ホワイトソックス', 'Wソックス'],
  'CLE': ['ガーディアンズ'],
  'DET': ['タイガース'],
  'KC': ['ロイヤルズ'],
  'MIN': ['ツインズ'],
  'HOU': ['アストロズ'],
  'LAA': ['エンゼルス'],
  'OAK': ['アスレチックス'],
  'ATH': ['アスレチックス'],
  'SEA': ['マリナーズ'],
  'TEX': ['レンジャーズ'],
};

bool _mlbAbbrevMatches(String abbrev, String teamName) {
  final key = abbrev.toUpperCase();
  final aliases = _mlbAbbrevAliases[key];
  if (aliases == null) return false;
  final team = StringTool.noSpace(teamName);
  return aliases.any((alias) => team.contains(alias) || alias.contains(team));
}

bool? _liveScoreLeftIsHome(
  ParsedLiveEvent event,
  String homeShortest,
  String homeShort,
  String awayShortest,
  String awayShort,
) {
  bool matches(String name) {
    final left = StringTool.noSpace(event.scoreLeftName);
    final team = StringTool.noSpace(name);
    if (left.isEmpty || team.isEmpty) return false;
    if (left == team || team.startsWith(left) || left.startsWith(team)) return true;
    return _mlbAbbrevMatches(left, team);
  }

  final home = matches(homeShortest) || matches(homeShort);
  final away = matches(awayShortest) || matches(awayShort);
  if (home && !away) return true;
  if (away && !home) return false;
  return null;
}

({int home, int away})? _resolvedLiveScore(
  ParsedLiveEvent event,
  String homeShortest,
  String homeShort,
  String awayShortest,
  String awayShort, {
  required bool bottom,
  required int beforeHome,
  required int beforeAway,
}) {
  final left = event.scoreLeft;
  final right = event.scoreRight;
  if (left == null || right == null) return null;

  final leftIsHome = _liveScoreLeftIsHome(event, homeShortest, homeShort, awayShortest, awayShort);
  if (leftIsHome != null) {
    return leftIsHome ? (home: left, away: right) : (home: right, away: left);
  }

  // MLB 速報のスコアは球団略称（MIL 3-2 CHC 等）で、DB の日本語球団名と
  // 一致しないことがある。攻撃側だけ得点が増え、守備側は変わらない向きを採る。
  final candidates = <({int home, int away})>[
    (home: left, away: right),
    (home: right, away: left),
  ];
  final valid = candidates.where((score) {
    if (bottom) {
      return score.away == beforeAway && score.home >= beforeHome;
    }
    return score.home == beforeHome && score.away >= beforeAway;
  }).toList();
  if (valid.length == 1) return valid.single;
  if (valid.length > 1) {
    valid.sort((a, b) {
      final aRuns = bottom ? a.home - beforeHome : a.away - beforeAway;
      final bRuns = bottom ? b.home - beforeHome : b.away - beforeAway;
      return bRuns.compareTo(aRuns);
    });
    return valid.first;
  }
  return null;
}

class _LineScore {
  String scoresHome = '';
  String scoresAway = '';
  int runsHome = 0;
  int runsAway = 0;
  int hitsHome = 0;
  int hitsAway = 0;
  int errorsHome = 0;
  int errorsAway = 0;
}

bool _sameTeamName(String a, String b) {
  final left = YahooTeamNames.normalize(StringTool.noSpace(a)).toLowerCase();
  final right = YahooTeamNames.normalize(StringTool.noSpace(b)).toLowerCase();
  if (left.isEmpty || right.isEmpty) return false;
  return left == right || left.contains(right) || right.contains(left);
}

/// 出場成績のイニング得点を、保存済みの試合サマリーへそのまま書く。
Future<void> _saveOfficialLineScore(Connection conn, Document doc, int gameId) async {
  final names = await Postgres.execute(
    conn,
    '''
      SELECT
        home.name_short AS name_home,
        home.name_shortest AS name_home_shortest,
        away.name_short AS name_away,
        away.name_shortest AS name_away_shortest
      FROM t_game g
      JOIN m_team home ON home.id = g.id_team_home
      JOIN m_team away ON away.id = g.id_team_away
      WHERE g.id = \$1
    ''',
    data: [gameId],
  );
  if (names.isEmpty) return;
  final row = names.first.toColumnMap();
  final homeShort = '${row['name_home'] ?? ''}';
  final awayShort = '${row['name_away'] ?? ''}';
  final homeShortest = '${row['name_home_shortest'] ?? ''}';
  final awayShortest = '${row['name_away_shortest'] ?? ''}';
  // MLB は略称表記が多いので short / shortest の順で照合する
  final line = _parseLineScore(doc, homeShort, awayShort) ?? _parseLineScore(doc, homeShortest, awayShortest) ?? _parseLineScore(doc, homeShortest.isNotEmpty ? homeShortest : homeShort, awayShortest.isNotEmpty ? awayShortest : awayShort) ?? _parseLineScore(doc, '__home__', '__away__');
  if (line == null) return;
  await Postgres.execute(
    conn,
    '''
      UPDATE t_game_summary
      SET txt_scores_home = \$1,
          txt_scores_away = \$2,
          int_runs_home = \$3,
          int_runs_away = \$4,
          int_hit_home = \$5,
          int_hit_away = \$6,
          int_error_home = \$7,
          int_error_away = \$8
      WHERE id_game = \$9
    ''',
    data: [
      line.scoresHome,
      line.scoresAway,
      line.runsHome,
      line.runsAway,
      line.hitsHome,
      line.hitsAway,
      line.errorsHome,
      line.errorsAway,
      gameId,
    ],
  );
}

/// 出場成績ページのイニング得点表。未実施の回は空欄なので除き、カンマ区切りにする。
_LineScore? _parseLineScore(Document doc, String homeName, String awayName) {
  final table = doc.querySelector('#ing_brd');
  if (table == null) return null;
  final heads = table.querySelectorAll('thead th').map((cell) => cell.text.trim()).toList();
  final totalAt = heads.indexOf('計');
  if (totalAt < 2) return null;
  final lines = <({String name, List<String> innings, int runs, int hits, int errors})>[];
  for (final row in table.querySelectorAll('tbody tr')) {
    final cells = row.querySelectorAll('td').map((cell) => cell.text.trim()).toList();
    if (cells.length <= totalAt + 2) continue;
    final innings = <String>[];
    for (var i = 1; i < totalAt && i < cells.length; i++) {
      final text = cells[i].trim();
      final walkoff = RegExp(r'^(\d+)\s*[xX×]$').firstMatch(text);
      if (walkoff != null) {
        innings.add('${walkoff.group(1)}x');
        continue;
      }
      if (text == 'X' || text == 'x' || text == '×') {
        innings.add('X');
        continue;
      }
      final n = int.tryParse(text);
      innings.add(n != null ? '$n' : '0');
    }
    lines.add((
      name: cells.first,
      innings: innings,
      runs: int.tryParse(cells[totalAt]) ?? 0,
      hits: int.tryParse(cells[totalAt + 1]) ?? 0,
      errors: int.tryParse(cells[totalAt + 2]) ?? 0,
    ));
  }
  if (lines.length < 2) return null;

  var home = -1;
  var away = -1;
  for (var i = 0; i < lines.length; i++) {
    if (home < 0 && _sameTeamName(lines[i].name, homeName)) home = i;
    if (away < 0 && _sameTeamName(lines[i].name, awayName)) away = i;
  }
  if (home < 0 && away < 0) {
    away = 0;
    home = 1;
  } else if (home < 0) {
    home = away == 0 ? 1 : 0;
  } else if (away < 0) {
    away = home == 0 ? 1 : 0;
  }
  if (home == away) return null;

  final score = _LineScore();
  score.scoresHome = lines[home].innings.join(',');
  score.scoresAway = lines[away].innings.join(',');
  score.runsHome = lines[home].runs;
  score.runsAway = lines[away].runs;
  score.hitsHome = lines[home].hits;
  score.hitsAway = lines[away].hits;
  score.errorsHome = lines[home].errors;
  score.errorsAway = lines[away].errors;
  if (score.scoresHome.isEmpty && score.scoresAway.isEmpty) return null;
  return score;
}

/// 出場成績のイニング欄。チームIDと選手名（空白なし）をキーに、打席結果を打順で持つ。
Map<String, List<String>> _boxScorePlays(Document doc, int idTeamAway, int idTeamHome) {
  final plays = <String, List<String>>{};
  for (final group in batterStatsGroups(doc, idTeamAway, idTeamHome)) {
    var teamId = group.teamId;
    var switched = false;
    for (final row in group.rows) {
      if (row.querySelector('th') != null) {
        if (group.switchOnTh && !switched) {
          teamId = idTeamHome;
          switched = true;
        }
        continue;
      }
      final tds = row.querySelectorAll('td');
      if (tds.length < 2) continue;
      final name = StringTool.noSpace(tds[1].text);
      if (name.isEmpty) continue;
      final list = plays.putIfAbsent('$teamId|$name', () => <String>[]);
      for (final cell in row.querySelectorAll('td.bb-statsTable__data--inning')) {
        final details = cell.querySelectorAll('.bb-statsTable__dataDetail');
        if (details.isEmpty) {
          final text = cell.text.trim();
          if (text.isNotEmpty) list.add(text);
          continue;
        }
        for (final detail in details) {
          final text = detail.text.trim();
          if (text.isNotEmpty) list.add(text);
        }
      }
    }
  }
  return plays;
}

class _PlateDir {
  final String plateKey;
  final String result;
  String direction;
  final List<int> emptyIds;

  _PlateDir(this.result, this.direction, int id, bool empty, this.plateKey) : emptyIds = empty ? [id] : [];
}

bool _isBoxPlate(String result) {
  const r = Value.CodeGameResult;
  return result == r.HIT_SINGLE || result == r.HIT_DOUBLE || result == r.HIT_TRIPLE || result == r.HOME_RUN || result == r.OUT_FLY || result == r.OUT_GROUND || result == r.OUT_POP_UP || result == r.OUT_DOUBLE_PLAY || result == r.OUT_LINE_DRIVE || result == r.SACRIFICE_BUNT || result == r.SACRIFICE_FLY || result == r.SQUEEZE || result == r.STRIKE_OUT || result == r.WALK_BALL || result == r.WALK_DEAD || result == r.WALK_ERROR || result == r.ERROR_FIELDING || result == r.INTERFERENCE_BATTING || result == r.FIELDERS_CHOICE;
}

/// 出場成績の表記（左２、中安、二ゴロ）が、テキスト速報で付いた結果コードと同じ打席か。
bool _boxMatches(String cell, String result) {
  final text = cell.replaceAll(RegExp(r'\s+'), '');
  bool has(String token) => text.contains(token);
  const r = Value.CodeGameResult;
  if (result == r.HIT_DOUBLE) return has('２') || has('2');
  if (result == r.HIT_TRIPLE) return has('３') || has('3');
  if (result == r.HOME_RUN) return has('本');
  if (result == r.HIT_SINGLE) {
    return has('安') && !has('２') && !has('2') && !has('３') && !has('3') && !has('本');
  }
  if (result == r.OUT_POP_UP) return has('邪') || has('ポ');
  if (result == r.OUT_LINE_DRIVE) return has('直') || has('ライナー');
  if (result == r.OUT_GROUND || result == r.OUT_DOUBLE_PLAY) return has('ゴ') || has('併');
  if (result == r.SACRIFICE_FLY) return has('犠飛') || (has('飛') && has('犠'));
  if (result == r.OUT_FLY) return has('飛') && !has('邪') && !has('犠');
  if (result == r.STRIKE_OUT) return has('三振');
  if (result == r.WALK_BALL) return has('四球') || has('敬遠');
  if (result == r.WALK_DEAD) return has('死球');
  if (result == r.SACRIFICE_BUNT || result == r.SQUEEZE) return has('犠打') || has('バント');
  if (result == r.WALK_ERROR || result == r.ERROR_FIELDING) return has('失') || has('エラー');
  if (result == r.INTERFERENCE_BATTING) return has('打妨') || has('打撃妨害');
  if (result == r.FIELDERS_CHOICE) return has('野選');
  return false;
}

/// 左・中・右・一・二・三・遊・投・捕を code_direction_batting の値にする。方向が無い結果は空。
String _directionFromBox(String cell) {
  final text = cell.replaceAll(RegExp(r'\s+'), '');
  const p = Value.CodePosition;
  if (text.startsWith('左中')) return p.LF;
  if (text.startsWith('右中')) return p.RF;
  if (text.startsWith('左')) return p.LF;
  if (text.startsWith('中')) return p.CF;
  if (text.startsWith('右')) return p.RF;
  if (text.startsWith('遊')) return p.SS;
  if (text.startsWith('投')) return p.P;
  if (text.startsWith('捕')) return p.C;
  if (text.startsWith('一')) return p.FIRST;
  if (text.startsWith('二')) return p.SECOND;
  if (text.startsWith('三')) return p.THIRD;
  return '';
}

/// テキスト速報で打球方向が空の打席へ、出場成績の同じ打席の方向を書く。既にある方向は上書きしない。
Future<void> _fillMissingDirections(Connection conn, int idGame, Map<String, List<String>> boxPlays) async {
  final rows = await Postgres.execute(conn, AppSql.selectGameBatterPlays(), data: [idGame]);
  final groups = <String, List<_PlateDir>>{};
  for (final row in rows) {
    final map = row.toColumnMap();
    final result = '${map['code_result'] ?? ''}';
    if (!_isBoxPlate(result)) continue;
    final key = '${map['id_team']}|${StringTool.noSpace('${map['name_full'] ?? ''}')}';
    final id = _detailInt(map['id']);
    final direction = '${map['code_direction_batting'] ?? ''}'.trim();
    final plateKey = '${map['int_inning']}|${map['flg_bottom']}|${map['int_batting_order']}|${map['cnt_out']}|'
        '${map['flg_runner_first']}|${map['flg_runner_second']}|${map['flg_runner_third']}|$result';
    final list = groups.putIfAbsent(key, () => <_PlateDir>[]);
    if (list.isNotEmpty && list.last.plateKey == plateKey) {
      if (direction.isNotEmpty) {
        list.last.direction = direction;
      } else {
        list.last.emptyIds.add(id);
      }
    } else {
      list.add(_PlateDir(result, direction, id, direction.isEmpty, plateKey));
    }
  }

  var filled = 0;
  for (final entry in groups.entries) {
    final box = boxPlays[entry.key];
    if (box == null || box.isEmpty) continue;
    final live = entry.value;
    var bi = 0;
    for (var i = 0; i < live.length; i++) {
      final plate = live[i];
      if (bi >= box.length) break;
      var matched = -1;
      if (_boxMatches(box[bi], plate.result)) {
        matched = bi;
      } else if (bi + 1 < box.length && _boxMatches(box[bi + 1], plate.result) && (i + 1 >= live.length || !_boxMatches(box[bi], live[i + 1].result))) {
        matched = bi + 1;
      } else if (i + 1 < live.length && _boxMatches(box[bi], live[i + 1].result)) {
        continue;
      } else {
        continue;
      }
      bi = matched + 1;
      final fromBox = _directionFromBox(box[matched]);
      final use = plate.direction.isNotEmpty ? plate.direction : fromBox;
      if (use.isEmpty) continue;
      for (final id in plate.emptyIds) {
        await Postgres.execute(conn, AppSql.updateGameDetailDirection(), data: [id, use]);
        filled++;
      }
    }
  }
  if (filled > 0) {
    print('出場成績から打球方向を$filled件補いました。');
  }
}

class _StoredDetail {
  final int id;
  final int inning;
  final bool bottom;
  final int order;
  final int batter;
  final int outs;
  final bool runnerFirst;
  final bool runnerSecond;
  final bool runnerThird;
  final int runs;
  final String result;
  final int enter;

  _StoredDetail({
    required this.id,
    required this.inning,
    required this.bottom,
    required this.order,
    required this.batter,
    required this.outs,
    required this.runnerFirst,
    required this.runnerSecond,
    required this.runnerThird,
    required this.runs,
    required this.result,
    required this.enter,
  });
}

class _StoredPlate {
  final int inning;
  final bool bottom;
  final int order;
  final int batter;
  final int outs;
  final bool runnerFirst;
  final bool runnerSecond;
  final bool runnerThird;
  final int firstId;
  final List<String> results = [];

  _StoredPlate(_StoredDetail row)
      : inning = row.inning,
        bottom = row.bottom,
        order = row.order,
        batter = row.batter,
        outs = row.outs,
        runnerFirst = row.runnerFirst,
        runnerSecond = row.runnerSecond,
        runnerThird = row.runnerThird,
        firstId = row.id {
    results.add(row.result);
  }

  bool sameSituation(_StoredDetail row) {
    return inning == row.inning && bottom == row.bottom && order == row.order && batter == row.batter && outs == row.outs && runnerFirst == row.runnerFirst && runnerSecond == row.runnerSecond && runnerThird == row.runnerThird;
  }
}

class _RosterName {
  final int id;
  final int teamId;
  final String name;
  final String nameLast;
  String initial;

  final List<String> patterns;
  _RosterName(this.id, this.teamId, this.name, [this.nameLast = '', this.initial = '', this.patterns = const []]);
}

Future<void> _persistPlayerInitial(Connection conn, int playerId, String initial) async {
  final value = initial.trim().toUpperCase();
  if (playerId <= 0 || value.isEmpty) return;
  try {
    await conn.execute(
      '''
        UPDATE m_player
        SET name_first_initial = \$1::text,
            updat = NOW()
        WHERE id = \$2::int
          AND COALESCE(BTRIM(name_first_initial), '') = ''
      ''',
      parameters: [value, playerId],
    );
  } catch (e) {
    print('name_first_initial 更新スキップ (player=$playerId): $e');
  }
}

class CareerClub {
  final int id;
  final int league;
  final String shortName;
  final String fullName;
  final String url;

  CareerClub({
    required this.id,
    required this.league,
    required this.shortName,
    required this.fullName,
    this.url = '',
  });
}

class NpbCareerPage {
  List<m_player_career> rows = [];
  String careerText = '';
  bool hasMlb = false;
  bool hasStatsTable = false;
  bool isRookie = false;
}

class _RosterDetail {
  final m_player player;
  final String url;
  _RosterDetail(this.player, this.url);
}

/// Yahoo column headings contain both ASCII and full-width spaces.
int yahooRankingColumn(Element table, String title) => table.querySelectorAll('thead th')
    .indexWhere((th) => th.text.replaceAll(RegExp(r'[\s　]'), '') == title);
