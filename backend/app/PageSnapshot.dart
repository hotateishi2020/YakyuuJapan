import 'package:koko_shared/preseason_events.dart';
import 'package:koko_shared/championship_schedule.dart';
import 'SeasonCalendarEvents.dart';
import 'FirstYearRecords.dart';
import 'dart:async';
import 'dart:convert';
import 'package:postgres/postgres.dart';
import '../tools/Postgres.dart';
import 'ClubData.dart';
import 'DisplaySnapshot.dart';
import 'OrgLeague.dart';
import 'Records.dart';
import 'ScheduledLog.dart';
import 'SnapshotWork.dart';
import 'AdditionalRecords.dart';
import 'BaseballCatalog.dart';
import 'HomeDashboard.dart';
import 'JapaneseMlbStats.dart';
import 'TeamStrength.dart';
import 'TodayMapData.dart';
import 'PreparedPageStore.dart';
import 'InjuryList.dart';
import 'AppSql.dart';
import 'PredictionSnapshot.dart';

/// Persistent page results; local development can rebuild missing views on demand.
class PageSnapshot {
  static Timer? _timer;
  static bool _ensured = false;
  static DateTime? _lastTeamsRefresh;
  static bool _busy = false;
  static PreparedPageStore? localStore = PreparedPageStore();
  static bool localReadThrough = false;
  static final _localReads = <String, Future<Map<String, dynamic>>>{};
  static final _missingReads = <String, Future<Map<String, dynamic>>>{};

  // Ubuntu can run source scrapers separately from the API. Missing lightweight
  // views must not depend on an in-process periodic worker being enabled.
  static Future<Map<String, dynamic>> _prepareForRead(Connection? conn,
      String kind, OrgKind org, int year, String? section) async {
    final key = '$kind|${org.code}|$year';
    final existing = _missingReads[key];
    if (existing != null) return existing;
    Future<Map<String, dynamic>> prepare(Connection c) async {
      await refresh(c, kind: kind, org: org, year: year);
      return read(c, kind: kind, org: org, year: year, section: section,
          prepareMissing: false);
    }
    final pending = conn == null
        ? Postgres.withConnection(prepare, urgent: true) : prepare(conn);
    _missingReads[key] = pending;
    try { return await pending; }
    finally { if (identical(_missingReads[key], pending)) _missingReads.remove(key); }
  }

  static bool _localDataCurrent(
      String kind, int year, Map<String, dynamic> data) {
    final jst = DateTime.now().toUtc().add(const Duration(hours: 9));
    final today = jst.toIso8601String().substring(0, 10);
    if (kind == 'home' || kind == 'today_map')
      return data[kind == 'home' ? 'today' : 'date'] == today &&
          (kind != 'home' || data['game_information_visible'] is bool);
    if (kind == 'games' && year == DateTime.now().year) {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      String date(DateTime d) => d.toIso8601String().substring(0, 10);
      return data['from'] ==
              date(day.subtract(const Duration(days: AppSql.gamesPastDays))) &&
          data['to'] ==
              date(day.add(const Duration(days: AppSql.gamesFutureDays)));
    }
    return true;
  }

  static Future<Map<String, dynamic>> Function(String, OrgKind, int)?
      buildExtra;
  static void request(String kind, OrgKind org, int year) =>
      _requested.add((kind, org.code, year));
  static final _requested = <(String, String, int)>{};
  static final _attempted = <(String, String, int), DateTime>{};
  static const historicalKinds = [
    'schedule',
    'records',
    'strength',
    'regular_history',
    'catalog_stadiums',
    'catalog_uniforms',
    'catalog_hall',
    'japanese',
    'player_stats'
  ];

  static List<(String, String, int)> currentTargets(int year) => [
        ('home', 'npb', year),
        ('info', 'npb', year),
        for (final org in ['npb', 'mlb']) ...[
          ('games', org, year),
          ('team_stats', org, year),
          ('live_predictions', org, year)
        ],
        ('schedule', 'npb', year),
        ('schedule', 'mlb', year),
        ('today_map', 'npb', year),
        for (final org in ['npb', 'mlb']) ('injuries', org, year),
        for (final org in ['npb', 'mlb'])
          for (final kind in historicalKinds)
            if (kind != 'schedule' && (kind != 'japanese' || org == 'mlb'))
              (kind, org, year),
      ];

  static Future<void> ensure(Connection conn) async {
    if (_ensured) return;
    await conn.execute('''CREATE TABLE IF NOT EXISTS t_page_snapshot (
      kind text NOT NULL, code_org text NOT NULL, int_year int NOT NULL,
      payload jsonb NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(),
      PRIMARY KEY(kind,code_org,int_year))''');
    _ensured = true;
  }

  static Future<Map<String, dynamic>> read(Connection? conn,
      {required String kind,
      required OrgKind org,
      required int year,
      String? section, bool refreshLocal = false, bool prepareMissing = true}) async {
    final fields = PreparedPageStore.sections[section];
    String valueFor(String key) {
      // Filter saved JSON only; do not scan or aggregate source tables.
      if (section == 'titles' && ['titles', 'standings'].contains(key)) {
        return "jsonb_path_query_array(payload, '\$.$key[*] ? (@.year == \$year)', jsonb_build_object('year',int_year))";
      }
      return "payload->'$key'";
    }

    final projection = fields == null
        ? 'payload'
        : "jsonb_build_object(${fields.map((key) => "'$key',${valueFor(key)}").join(',')})";
    var local = refreshLocal ? null : await localStore?.read(
        kind, org.code, year, fields == null ? null : section);
    if (localReadThrough && local != null) {
      if (!_localDataCurrent(kind, year, local)) {
        local = null;
      } else if (!(await localStore!.cachedRecently(kind, org.code, year,
          fields == null ? null : section, interval(kind, year, DateTime.now().year)))) {
        if (conn != null) {
          local = null;
        } else {
          // Keep a usable page visible while its replacement crosses the SSH link.
          unawaited(read(null, kind: kind, org: org, year: year,
              section: section, refreshLocal: true).then<void>((_) {},
              onError: (Object error, StackTrace stack) {
                print('ローカル表示データの更新失敗: $kind');
              }));
        }
      }
    }
    if (!localReadThrough && local == null && localStore != null)
      _requested.add((kind, org.code, year));
    if (local == null && conn == null) {
      Future<Map<String, dynamic>> fetch() => Postgres.withConnection(
          (c) => read(c, kind: kind, org: org, year: year, section: section, refreshLocal: refreshLocal, prepareMissing: prepareMissing),
          urgent: true);
      if (!localReadThrough) return fetch();
      final key = '$kind|${org.code}|$year|$section';
      final existing = _localReads[key];
      if (existing != null) return existing;
      final pending = fetch();
      _localReads[key] = pending;
      try {
        return await pending;
      } finally {
        if (identical(_localReads[key], pending)) _localReads.remove(key);
      }
    }
    final rows = local == null
        ? await conn!.execute(
            '''SELECT ${localReadThrough ? 'payload' : projection},updated_at::text
      FROM t_page_snapshot WHERE kind=\$1 AND code_org=\$2 AND int_year=\$3''',
            parameters: [kind, org.code, year])
        : null;
    if (localReadThrough && local == null) {
      final raw = rows!.isEmpty ? null : rows.single[0];
      var data = raw == null
          ? null
          : Map<String, dynamic>.from(
              raw is String ? jsonDecode(raw) : raw as Map);
      var stamp = rows.isEmpty ? null : '${rows.single[1]}';
      if (data == null ||
          data['pending'] == true ||
          !_localDataCurrent(kind, year, data)) {
        // Compute a missing view from existing source rows, without scraping or
        // publishing changes back to the shared Ubuntu database.
        data = await _buildData(conn!, kind: kind, org: org, year: year);
        stamp = DateTime.now().toUtc().toIso8601String();
      }
      if (data['pending'] == true) return data;
      await localStore?.publish(kind, org.code, year, data, stamp!);
      local = await localStore?.read(
          kind, org.code, year, fields == null ? null : section);
      local ??= {...data, 'updated_at': stamp};
    }
    if (local == null && rows!.isEmpty) {
      if (prepareMissing && const ['home', 'schedule'].contains(kind)) {
        return _prepareForRead(conn, kind, org, year, section);
      }
      // Only enqueue locally. The timer owns DB writes and expensive work.
      _requested.add((kind, org.code, year));
      return {
        'org': org.code,
        'year': year,
        'pending': true,
        'message': '表示データを事前集計しています。少し待って再読み込みしてください。'
      };
    }
    final raw = local ?? rows!.single[0];
    final data =
        Map<String, dynamic>.from(raw is String ? jsonDecode(raw) : raw as Map);
    final updatedAt = local?['updated_at'] ?? rows!.single[1];
    if (kind == 'home' || kind == 'today_map') {
      final today = DateTime.now()
          .toUtc()
          .add(const Duration(hours: 9))
          .toIso8601String()
          .substring(0, 10);
      if (data[kind == 'home' ? 'today' : 'date'] != today ||
          kind == 'home' && data['game_information_visible'] is! bool) {
        if (prepareMissing && kind == 'home') {
          return _prepareForRead(conn, kind, org, year, section);
        }
        _requested.add((kind, org.code, year));
        return {'pending': true, 'message': '今日の表示データを準備中です。少し待って再読み込みしてください。'};
      }
    }
    if (kind == 'info' && data['pending'] != true) {
      data['events'] = withPreseasonEvents([
        for (final event in data['events'] as List? ?? const [])
          if (event is Map) Map<String, dynamic>.from(event),
      ], year, includeNextSeason: true);
    }
    if (kind == 'records' && org == OrgKind.npb && fields == null) {
      data['first_year_records'] = readFirstYearRecords(year);
    }
    if (kind == 'schedule') {
      // Enrich old snapshots too, without source queries or waiting for refresh.
      final events = data['events'];
      final games = (data['games'] as List? ?? [])
          .whereType<Map>()
          .map((g) => Map<String, dynamic>.from(g))
          .toList();
      data['games'] = championshipSchedule(games);
      data['events'] = seasonCalendarEvents(
        org: org.code,
        year: year,
        games: games,
        legacy: const [],
        researched: events is List
            ? events
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : [],
      );
    }
    return {...data, 'updated_at': updatedAt};
  }

  static Duration interval(String kind, int year, int currentYear) =>
      year < currentYear
          ? const Duration(days: 1)
          : kind.startsWith('games_')
              ? const Duration(minutes: 3)
              : switch (kind) {
                  'home' ||
                  'today_map' ||
                  'games' =>
                    const Duration(minutes: 3),
                  'records' => const Duration(minutes: 30),
                  'strength' ||
                  'japanese' ||
                  'player_stats' =>
                    const Duration(minutes: 15),
                  'regular_history' ||
                  'catalog_stadiums' ||
                  'catalog_uniforms' ||
                  'catalog_hall' =>
                    const Duration(hours: 6),
                  _ => const Duration(minutes: 5),
                };

  static Future<Map<String, dynamic>> _buildData(Connection conn,
          {required String kind,
          required OrgKind org,
          required int year}) async =>
      switch (kind) {
        'schedule' => await readSeasonSchedule(conn, org, year),
        'records' =>
          await Records.read(conn, org: org, year: year, force: true),
        'home' => await readHomeSummary(
            conn,
            DateTime.now()
                .toUtc()
                .add(const Duration(hours: 9))
                .toIso8601String()
                .substring(0, 10)),
        'today_map' => await buildTodayMap(
            conn,
            DateTime.now()
                .toUtc()
                .add(const Duration(hours: 9))
                .toIso8601String()
                .substring(0, 10),
            year),
        'strength' => await TeamStrength.read(conn, org: org.code, year: year),
        'regular_history' => {
            'regular_history': await readRegularHistory(conn, org, year)
          },
        'japanese' => await readJapaneseMlbStats(conn, year),
        'player_stats' => {
            'stats_player':
                (await DisplaySnapshot.playerPart(conn, year, org.leagueIds))
                    .stats
          },
        'injuries' => {
            'players': await InjuryList.read(conn, leagueIds: org.leagueIds)
          },
        'info' => {
            'org': org.code,
            'part': 'info',
            'events': Postgres.toJson(
                await Postgres.execute(conn, AppSql.selectEventsDetails())),
            'notification': Postgres.toJson(
                await Postgres.execute(conn, AppSql.selectNotification())),
            'predict_team': []
          },
        'team_stats' => {
            'stats_team': (await DisplaySnapshot.teams(conn, year))
                .where((r) =>
                    org.leagueIds.contains(int.tryParse('${r['id_league']}')))
                .toList()
          },
        'live_predictions' =>
          await PredictionSnapshot.livePayload(conn, year, org.leagueIds),
        'catalog_stadiums' ||
        'catalog_uniforms' ||
        'catalog_hall' =>
          await BaseballCatalog.read(conn,
              org: org, year: year, section: kind.substring('catalog_'.length)),
        _ => buildExtra != null
            ? await buildExtra!(kind, org, year)
            : throw ArgumentError.value(kind),
      };

  static Future<void> refresh(Connection conn,
      {required String kind,
      required OrgKind org,
      required int year,
      Future<Map<String, dynamic>> Function()? build,
      bool waitForLock = false}) async {
    final key = 'page:$kind:${org.code}:$year';
    if (waitForLock) {
      await conn
          .execute('SELECT pg_advisory_lock(hashtext(\$1))', parameters: [key]);
    } else {
      final lock = await conn.execute(
          'SELECT pg_try_advisory_lock(hashtext(\$1))',
          parameters: [key]);
      if (lock.first[0] != true) return;
    }
    try {
      final data = build != null
          ? await build()
          : await _buildData(conn, kind: kind, org: org, year: year);
      if (data['pending'] == true)
        throw StateError('元の表示データの事前作成を待っています: $kind');
      // A failed build leaves the previous good result untouched.
      final published = await conn.execute(
          '''INSERT INTO t_page_snapshot(kind,code_org,int_year,payload)
        VALUES(\$1,\$2,\$3,\$4::jsonb)
        ON CONFLICT(kind,code_org,int_year) DO UPDATE
        SET payload=excluded.payload,updated_at=now() RETURNING updated_at::text''',
          parameters: [kind, org.code, year, jsonEncode(data)]);
      await localStore?.publish(
          kind,
          org.code,
          year,
          data,
          published.isNotEmpty
              ? '${published.single[0]}'
              : DateTime.now().toUtc().toIso8601String());
    } finally {
      await conn.execute('SELECT pg_advisory_unlock(hashtext(\$1))',
          parameters: [key]);
    }
  }

  static Future<void> tick() async {
    if (_busy || !SnapshotWork.tryStart()) return;
    _busy = true;
    try {
      final year = DateTime.now().toUtc().add(const Duration(hours: 9)).year;
      if (DisplaySnapshot.hasRequestedGames) {
        try {
          await ScheduledLog.run(
              'requested_game_view',
              () => Postgres.withConnection(
                  DisplaySnapshot.refreshRequestedGames));
        } catch (e) {
          print('要求された試合ビューの更新: $e');
        }
      }
      final saved = await Postgres.withConnection((conn) async {
        await ensure(conn);
        return await conn.execute(
            'SELECT kind,code_org,int_year,updated_at::text FROM t_page_snapshot');
      });
      final dates = <(String, String, int), DateTime>{
        for (final r in saved)
          ('${r[0]}', '${r[1]}', r[2] as int): DateTime.parse('${r[3]}')
      };
      final targets = <(String, String, int)>{
        ...currentTargets(year),
        ..._requested,
        ...dates.keys,
      };
      // Prepare historical seasons gradually, without flooding the DB on startup.
      final years = await Postgres.withConnection((conn) => conn.execute('''
        SELECT DISTINCT year FROM t_stats_team WHERE year IS NOT NULL
        UNION SELECT DISTINCT EXTRACT(YEAR FROM datetime_start)::int FROM t_game
        WHERE datetime_start IS NOT NULL ORDER BY year DESC'''));
      for (final r in years) {
        final y = r[0] as int;
        if (y < 1876 || y > year + 1) continue;
        for (final org in ['npb', 'mlb']) {
          if (org == 'npb' && y < 1936) continue;
          for (final kind in ['schedule', 'records']) {
            targets.add((kind, org, y));
          }
        }
      }
      var updated = 0;
      final ordered = targets.toList()
        ..sort((a, b) {
          // Every current page gets a turn, including after a slow/failed build.
          final aCurrent = a.$3 == year || _requested.contains(a);
          final bCurrent = b.$3 == year || _requested.contains(b);
          if (aCurrent != bCurrent) return aCurrent ? -1 : 1;
          return (_attempted[a] ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(
                  _attempted[b] ?? DateTime.fromMillisecondsSinceEpoch(0));
        });
      for (final key in ordered) {
        final at = dates[key];
        if (at != null &&
            DateTime.now().difference(at) < interval(key.$1, key.$3, year) &&
            !(_requested.contains(key) &&
                (['home', 'today_map'].contains(key.$1) ||
                    key.$1.startsWith('games')))) {
          final stamp =
              '${saved.firstWhere((r) => r[0] == key.$1 && r[1] == key.$2 && r[2] == key.$3)[3]}';
          if (localStore != null &&
              (_requested.contains(key) ||
                  await localStore!
                      .needsMirror(key.$1, key.$2, key.$3, stamp))) {
            _attempted[key] = DateTime.now();
            try {
              await Postgres.withConnection((conn) async {
                final rows = await conn.execute(
                    'SELECT payload,updated_at::text FROM t_page_snapshot WHERE kind=\$1 AND code_org=\$2 AND int_year=\$3',
                    parameters: [key.$1, key.$2, key.$3]);
                if (rows.isEmpty) return;
                final raw = rows.single[0];
                await localStore?.publish(
                    key.$1,
                    key.$2,
                    key.$3,
                    Map<String, dynamic>.from(
                        raw is String ? jsonDecode(raw) : raw as Map),
                    '${rows.single[1]}');
                _requested.remove(key);
              });
            } catch (e) {
              print('表示ファイル同期 $key: $e');
            }
            if (++updated >= 6) break;
          }
          continue;
        }
        _attempted[key] = DateTime.now();
        try {
          await ScheduledLog.run(
              'page_${key.$1}_${key.$2}',
              () => Postgres.withConnection((conn) => refresh(conn,
                  kind: key.$1, org: OrgKind.parse(key.$2), year: key.$3)));
          _requested.remove(key);
        } catch (e) {
          print('表示用集計 $key: $e');
        }
        if (++updated >= 6) break;
      }
      // Workload is now calculated only here / when source standings are saved.
      if (_lastTeamsRefresh == null ||
          DateTime.now().difference(_lastTeamsRefresh!) >=
              const Duration(minutes: 5)) {
        await ScheduledLog.run(
            'standings_snapshot',
            () => Postgres.withConnection(
                (conn) => DisplaySnapshot.refreshTeams(conn, year)));
        _lastTeamsRefresh = DateTime.now();
      }
    } finally {
      _busy = false;
      SnapshotWork.finish();
    }
  }

  static void start() {
    _timer?.cancel();
    Future<void> run() async {
      try {
        await tick();
      } catch (e) {
        print('表示用スナップショット更新: $e');
      }
    }

    _timer =
        Timer.periodic(const Duration(minutes: 1), (_) => unawaited(run()));
    unawaited(run());
  }
}
