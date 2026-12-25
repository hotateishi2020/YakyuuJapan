import 'package:koko_shared/career_regions.dart';
import 'NewsReadDate.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';

import '../tools/Postgres.dart';
import 'AuthEmailCode.dart';

/// メール＋パスワードのログイン / 新規登録 / セッショントークン / プロフィール。
class Auth {
  static const sessionDays = 30;
  static const _colors = [
    'red',
    'blue',
    'green',
    'orange',
    'purple',
    'teal',
    'crimson',
    'navy',
    'gold',
  ];

  static bool _schemaReady = false;
  static Future<void>? _schemaFlight;

  static Future<void> ensureSchema(Connection conn) async {
    if (_schemaReady) return;
    final existing = _schemaFlight;
    if (existing != null) {
      await existing;
      return;
    }
    final done = Completer<void>();
    _schemaFlight = done.future;
    try {
      final existing = await conn.execute('''
        SELECT to_regclass('public.t_user_session') IS NOT NULL
          AND to_regclass('public.t_auth_code') IS NOT NULL
          AND (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='t_auth_code' AND column_name IN ('attempts','sent_at'))=2
          AND EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='t_auth_code' AND column_name='code' AND data_type='text')
          AND (SELECT COUNT(*) FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = 'm_user'
              AND column_name IN ('nickname', 'name_handle', 'id_team_fav', 'id_player_fav',
                'flg_notify_news', 'flg_notify_event', 'flg_admin', 'favorite_high_school', 'flg_special', 'date_read_news', 'residence_prefecture')) = 11
      ''');
      if (existing.isNotEmpty && existing.first[0] == true) {
        // A migrated database may already contain every column but still have
        // the default FALSE flag for the reserved administrator account.
        await _ensureInitialAdministrator(conn);
        _schemaReady = true;
        done.complete();
        return;
      }
      await conn.execute('''
        CREATE TABLE IF NOT EXISTS t_user_session (
          token VARCHAR(80) PRIMARY KEY,
          id_user INTEGER NOT NULL,
          expire_at TIMESTAMPTZ NOT NULL,
          crtat TIMESTAMPTZ DEFAULT NOW()
        )
      ''');
      await conn.execute(
          "ALTER TABLE m_user ADD COLUMN IF NOT EXISTS nickname VARCHAR(100) DEFAULT ''");
      await conn.execute(
          "ALTER TABLE m_user ADD COLUMN IF NOT EXISTS name_handle VARCHAR(100) DEFAULT ''");
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS id_team_fav INTEGER');
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS favorite_high_school TEXT');
      await conn.execute(
          "UPDATE m_user SET favorite_high_school='佐賀北' WHERE id=1 AND favorite_high_school IS NULL");
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS id_player_fav INTEGER');
      await ensureNewsReadDate(conn);
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS residence_prefecture TEXT');
      await conn.execute(
          "UPDATE m_user SET residence_prefecture=CASE id WHEN 1 THEN '佐賀県' WHEN 2 THEN '長野県' END WHERE id IN (1,2) AND residence_prefecture IS NULL");
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS flg_notify_news BOOLEAN DEFAULT TRUE');
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS flg_notify_event BOOLEAN DEFAULT TRUE');
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS flg_admin BOOLEAN NOT NULL DEFAULT FALSE');
      await conn.execute(
          'ALTER TABLE m_user ADD COLUMN IF NOT EXISTS flg_special BOOLEAN NOT NULL DEFAULT FALSE');
      await conn.execute(
          'UPDATE m_user SET flg_special = (id IN (1, 2)) WHERE flg_special IS DISTINCT FROM (id IN (1, 2))');
      await _ensureInitialAdministrator(conn);
      await conn.execute('''
        CREATE TABLE IF NOT EXISTS t_auth_code (
          purpose VARCHAR(20) NOT NULL,
          mailaddress VARCHAR(200) NOT NULL,
          code VARCHAR(10) NOT NULL,
          payload TEXT NOT NULL,
          expire_at TIMESTAMPTZ NOT NULL,
          PRIMARY KEY (purpose, mailaddress)
        )
      ''');
      await AuthEmailCode.ensure(conn);
      _schemaReady = true;
      done.complete();
    } catch (e, st) {
      _schemaFlight = null;
      done.completeError(e, st);
      rethrow;
    }
  }

  static Future<void> _ensureInitialAdministrator(Connection conn) =>
      conn.execute(
        'UPDATE m_user SET flg_admin = TRUE WHERE id = 1 AND COALESCE(flg_admin, FALSE) = FALSE',
      );

  static Future<Response> _withAuthDb(
      Future<Response> Function(Connection conn) fn,
      {Duration timeout = const Duration(seconds: 12)}) async {
    final work = Postgres.withConnection(fn, urgent: true);
    try {
      return await work.timeout(timeout);
    } on TimeoutException {
      unawaited(work.catchError((_) => _json(503, {
            'ok': false,
            'error': 'ログインが混み合っています。少し待って再度お試しください',
          })));
      return _json(503, {
        'ok': false,
        'error': 'ログインが混み合っています。少し待って再度お試しください',
      });
    }
  }

  /// 先頭の @ を除いたログインID / ハンドル
  static String _normalizeHandle(String raw) {
    var s = raw.trim();
    while (s.startsWith('@')) {
      s = s.substring(1).trim();
    }
    return s;
  }

  static String hashPassword(String password, String salt) {
    final digest = sha256.convert(utf8.encode('$salt|$password'));
    return digest.toString();
  }

  static String _newSalt() {
    final r = Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static String _newToken() {
    final r = Random.secure();
    final bytes = List<int>.generate(32, (_) => r.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static bool _looksHashed(String stored) =>
      stored.length == 64 && RegExp(r'^[0-9a-f]+$').hasMatch(stored);

  static String _encodePassword(String password) {
    final salt = _newSalt();
    return 'sha256:$salt:${hashPassword(password, salt)}';
  }

  static Future<bool> _passwordMatches(
      Connection conn, int userId, String stored, String input) async {
    if (stored.startsWith('sha256:')) {
      final parts = stored.split(':');
      if (parts.length != 3) return false;
      return hashPassword(input, parts[1]) == parts[2];
    }
    if (stored == input) {
      final hashed = _encodePassword(input);
      await conn.execute(
        'UPDATE m_user SET password = \$1::text, updat = NOW() WHERE id = \$2::int',
        parameters: [hashed, userId],
      );
      return true;
    }
    if (_looksHashed(stored) && hashPassword(input, '') == stored) return true;
    return false;
  }

  static Map<String, dynamic> _publicUser(Map<String, dynamic> row) => {
        'id': row['id'],
        'name_last': row['name_last'] ?? '',
        'name_first': row['name_first'] ?? '',
        'nickname': row['nickname'] ?? '',
        'name_handle': row['name_handle'] ?? '',
        'mailaddress': row['mailaddress'] ?? '',
        'code_color': row['code_color'] ?? '',
        'residence_prefecture': row['residence_prefecture'],
        'favorite_high_school': row['favorite_high_school'],
        'id_team_fav': row['id_team_fav'],
        'id_player_fav': row['id_player_fav'],
        'name_team_fav': row['name_team_fav'] ?? '',
        'name_player_fav': row['name_player_fav'] ?? '',
        'flg_notify_news': row['flg_notify_news'] ?? true,
        'flg_notify_event': row['flg_notify_event'] ?? true,
        'date_read_news': row['date_read_news'],
        'date_latest_news': row['date_latest_news'],
        'flg_read_event': row['flg_read_event'] ?? true,
        'flg_admin': row['flg_admin'] ?? false,
        'flg_special': row['flg_special'] ?? false,
      };

  static const _userSelect = '''
    SELECT u.id, u.name_last, u.name_first, u.nickname, u.name_handle, u.mailaddress, u.code_color,
           u.id_team_fav, u.id_player_fav, u.favorite_high_school, u.residence_prefecture,
           COALESCE(u.flg_notify_news, TRUE) AS flg_notify_news,
           COALESCE(u.flg_notify_event, TRUE) AS flg_notify_event,
           u.date_read_news::text AS date_read_news,
           (SELECT MAX(n.crtat)::timestamptz::text FROM t_nortification n WHERE NOT COALESCE(n.flg_delete,FALSE) AND n.id_user IS NULL) AS date_latest_news,
           COALESCE(u.flg_read_event, TRUE) AS flg_read_event,
           COALESCE(t.name_short, t.name_shortest, '') AS name_team_fav,
           COALESCE(u.flg_admin, FALSE) AS flg_admin,
           COALESCE(u.flg_special, FALSE) AS flg_special,
           CASE
             WHEN p.id IS NULL THEN ''
             ELSE COALESCE(p.name_full, COALESCE(p.name_last, '') || COALESCE(p.name_first, ''))
           END AS name_player_fav
    FROM m_user u
    LEFT JOIN m_team t ON t.id = u.id_team_fav
    LEFT JOIN m_player p ON p.id = u.id_player_fav
  ''';

  static Future<String> _createSession(Connection conn, int userId) async {
    final token = _newToken();
    final expire =
        DateTime.now().toUtc().add(const Duration(days: sessionDays));
    await conn.execute(
      '''
        INSERT INTO t_user_session (token, id_user, expire_at)
        VALUES (\$1::text, \$2::int, \$3::timestamptz)
      ''',
      parameters: [token, userId, expire.toIso8601String()],
    );
    return token;
  }

  static Future<Map<String, dynamic>?> _userById(
      Connection conn, int id) async {
    final rows = await conn.execute(
      '$_userSelect WHERE u.id = \$1::int AND COALESCE(u.flg_delete, FALSE) = FALSE LIMIT 1',
      parameters: [id],
    );
    if (rows.isEmpty) return null;
    return rows.first.toColumnMap();
  }

  static Future<int?> _requireUserId(Connection conn, Request request,
      {bool readOnly = false}) async {
    final token = _bearer(request);
    if (token == null) return null;
    if (!readOnly) await ensureSchema(conn);
    final rows = await conn.execute(
      '''
        SELECT s.id_user
        FROM t_user_session s
        JOIN m_user u ON u.id = s.id_user
        WHERE s.token = \$1::text
          AND s.expire_at > NOW()
          AND COALESCE(u.flg_delete, FALSE) = FALSE
        LIMIT 1
      ''',
      parameters: [token],
    );
    if (rows.isEmpty) return null;
    return rows.first.toColumnMap()['id_user'] as int;
  }

  /// 管理者だけ通す。フラグが無い、または false なら null。
  static Future<int?> adminUserId(Connection conn, Request request) async {
    final userId = await _requireUserId(conn, request);
    if (userId == null) return null;
    await ensureSchema(conn);
    final rows = await conn.execute(
      'SELECT COALESCE(flg_admin, FALSE) AS flg_admin FROM m_user WHERE id = \$1::int',
      parameters: [userId],
    );
    if (rows.isEmpty) return null;
    final flag = rows.first.toColumnMap()['flg_admin'];
    final ok = flag == true ||
        '$flag'.trim().toLowerCase() == 'true' ||
        '$flag' == 't';
    return ok ? userId : null;
  }

  static Future<int?> userIdOf(Connection conn, Request request) =>
      _requireUserId(conn, request);

  /// 初期表示では認証スキーマの作成や更新を行わない。
  static Future<int?> readOnlyUserIdOf(Connection conn, Request request) =>
      _requireUserId(conn, request, readOnly: true);

  /// 未ログインの公開ページで、認証用の接続やスキーマ確認を待たない。
  static bool hasSessionToken(Request request) => _bearer(request) != null;

  static bool _validVerificationMail(String mail) =>
      mail.length <= 200 &&
      RegExp(r'^[^@\s,;<>]+@[^@\s,;<>]+\.[^@\s,;<>]+$').hasMatch(mail);

  static bool _pendingPasswordMatches(String stored, String input) {
    final parts = stored.split(':');
    return parts.length == 3 &&
        parts[0] == 'sha256' &&
        hashPassword(input, parts[1]) == parts[2];
  }

  static Future<Response> register(Request request) async {
    return _withAuthDb((conn) async {
      await ensureSchema(conn);
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final mail = '${body['mailaddress'] ?? ''}'.trim().toLowerCase();
      final password = '${body['password'] ?? ''}';
      final handle =
          _normalizeHandle('${body['name_handle'] ?? body['user_id'] ?? ''}');
      final nameLast = '${body['name_last'] ?? ''}'.trim();
      if (!_validVerificationMail(mail)) {
        return _json(400, {'ok': false, 'error': 'メールアドレスを入力してください'});
      }
      if (handle.isEmpty) {
        return _json(400, {'ok': false, 'error': 'ユーザーIDを入力してください'});
      }
      if (!RegExp(r'^[A-Za-z0-9_.-]{3,40}$').hasMatch(handle)) {
        return _json(
            400, {'ok': false, 'error': 'ユーザーIDは半角英数字と _ . - の3〜40文字です'});
      }
      if (password.length < 4) {
        return _json(400, {'ok': false, 'error': 'パスワードは4文字以上にしてください'});
      }
      final mailExists = await conn.execute(
        '''
          SELECT id FROM m_user
          WHERE lower(COALESCE(mailaddress, '')) = \$1::text
            AND COALESCE(flg_delete, FALSE) = FALSE
          LIMIT 1
        ''',
        parameters: [mail],
      );
      if (mailExists.isNotEmpty) {
        return _json(409, {'ok': false, 'error': 'このメールアドレスは既に登録されています'});
      }
      final handleExists = await conn.execute(
        '''
          SELECT id FROM m_user
          WHERE lower(COALESCE(name_handle, '')) = lower(\$1::text)
            AND COALESCE(flg_delete, FALSE) = FALSE
          LIMIT 1
        ''',
        parameters: [handle],
      );
      if (handleExists.isNotEmpty) {
        return _json(409, {'ok': false, 'error': 'このユーザーIDは既に使われています'});
      }
      final hashed = _encodePassword(password);
      final color = _colors[Random().nextInt(_colors.length)];
      final display = nameLast.isNotEmpty ? nameLast : handle;
      final code = '${body['code'] ?? ''}'.trim();
      if (code.isEmpty) {
        final error = await AuthEmailCode.issue(conn,
            purpose: 'register',
            mail: mail,
            payload: {
              'handle': handle,
              'display': display,
              'password': hashed,
              'color': color
            },
            subject: 'YakyuuJapan ユーザー登録の認証コード',
            lead: 'ユーザー登録を完了するための認証コードです。');
        if (error != null)
          return _json(
              error.contains('60秒') ? 429 : 503, {'ok': false, 'error': error});
        return _json(200, {'ok': true, 'need_code': true});
      }
      final verified = await conn.runTx((tx) async {
        for (final key in [
          'register-mail:$mail',
          'register-handle:${handle.toLowerCase()}'
        ]..sort()) {
          await tx.execute('SELECT pg_advisory_xact_lock(hashtext(\$1))',
              parameters: [key]);
        }
        final duplicate = await tx.execute(
            '''SELECT id FROM m_user WHERE NOT COALESCE(flg_delete,FALSE)
          AND (lower(mailaddress)=\$1 OR lower(name_handle)=lower(\$2)) LIMIT 1''',
            parameters: [mail, handle]);
        if (duplicate.isNotEmpty)
          return (id: null, error: 'メールアドレスまたはユーザーIDは既に使われています');
        final checked = await AuthEmailCode.consume(tx,
            purpose: 'register',
            mail: mail,
            code: code,
            binding: (saved) =>
                saved['handle'] == handle &&
                saved['display'] == display &&
                _pendingPasswordMatches('${saved['password']}', password));
        if (checked.error != null) return (id: null, error: checked.error);
        final saved = checked.payload!;
        final inserted = await tx.execute('''
          INSERT INTO m_user(name_last,name_first,name_handle,nickname,mailaddress,password,code_color,flg_delete,crtat,updat)
          VALUES(\$1,'',\$2,\$1,\$3,\$4,\$5,FALSE,NOW(),NOW()) RETURNING id
        ''', parameters: [
          saved['display'],
          saved['handle'],
          mail,
          saved['password'],
          saved['color']
        ]);
        return (id: inserted.first.toColumnMap()['id'] as int?, error: null);
      });
      if (verified.error != null)
        return _json(400, {'ok': false, 'error': verified.error});
      final id = verified.id!;
      final user = await _userById(conn, id);
      final token = await _createSession(conn, id);
      return _json(200, {
        'ok': true,
        'token': token,
        'expire_days': sessionDays,
        'user': _publicUser(user!),
      });
    }, timeout: const Duration(seconds: 75));
  }

  static Future<Response> login(Request request) async {
    return _withAuthDb((conn) async {
      await ensureSchema(conn);
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final rawLogin =
          '${body['login'] ?? body['mailaddress'] ?? body['name_handle'] ?? ''}'
              .trim();
      final password = '${body['password'] ?? ''}';
      final key = _normalizeHandle(rawLogin);
      if (key.isEmpty || password.isEmpty) {
        return _json(
            400, {'ok': false, 'error': 'メールアドレスまたはユーザーIDとパスワードを入力してください'});
      }
      final rows = await conn.execute(
        '''
          SELECT id, password
          FROM m_user
          WHERE COALESCE(flg_delete, FALSE) = FALSE
            AND (
              lower(COALESCE(mailaddress, '')) = lower(\$1::text)
              OR lower(COALESCE(name_handle, '')) = lower(\$1::text)
            )
          ORDER BY id
          LIMIT 1
        ''',
        parameters: [key],
      );
      if (rows.isEmpty) {
        return _json(
            401, {'ok': false, 'error': 'メールアドレス／ユーザーIDまたはパスワードが違います'});
      }
      final row = rows.first.toColumnMap();
      final userId = row['id'] as int;
      final ok = await _passwordMatches(
          conn, userId, '${row['password'] ?? ''}', password);
      if (!ok) {
        return _json(
            401, {'ok': false, 'error': 'メールアドレス／ユーザーIDまたはパスワードが違います'});
      }
      final user = await _userById(conn, userId);
      final token = await _createSession(conn, userId);
      return _json(200, {
        'ok': true,
        'token': token,
        'expire_days': sessionDays,
        'user': _publicUser(user!),
      });
    });
  }

  static Future<Response> me(Request request) async {
    return _withAuthDb((conn) async {
      final userId = await _requireUserId(conn, request);
      if (userId == null) return _json(401, {'ok': false, 'error': '未ログイン'});
      final user = await _userById(conn, userId);
      if (user == null) return _json(401, {'ok': false, 'error': 'セッションが無効です'});
      return _json(200, {'ok': true, 'user': _publicUser(user)});
    });
  }

  static Future<Response> logout(Request request) async {
    return _withAuthDb((conn) async {
      await ensureSchema(conn);
      final token = _bearer(request);
      if (token != null) {
        await conn.execute('DELETE FROM t_user_session WHERE token = \$1::text',
            parameters: [token]);
      }
      return _json(200, {'ok': true});
    });
  }

  static Future<Response> changePassword(Request request) async {
    return _withAuthDb((conn) async {
      final userId = await _requireUserId(conn, request);
      if (userId == null) return _json(401, {'ok': false, 'error': '未ログイン'});
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final current = '${body['current_password'] ?? ''}';
      final next = '${body['new_password'] ?? ''}';
      if (current.isEmpty || next.isEmpty) {
        return _json(400, {'ok': false, 'error': '現在のパスワードと新しいパスワードを入力してください'});
      }
      if (next.length < 4) {
        return _json(400, {'ok': false, 'error': '新しいパスワードは4文字以上にしてください'});
      }
      final rows = await conn.execute(
        'SELECT password, mailaddress FROM m_user WHERE id = \$1::int LIMIT 1',
        parameters: [userId],
      );
      if (rows.isEmpty)
        return _json(404, {'ok': false, 'error': 'ユーザーが見つかりません'});
      final storedRow = rows.first.toColumnMap();
      final mail = '${storedRow['mailaddress'] ?? ''}'.trim().toLowerCase();
      if (!_validVerificationMail(mail)) {
        return _json(400, {'ok': false, 'error': 'メールアドレスが登録されていないため認証できません'});
      }
      final code = '${body['code'] ?? ''}'.trim();
      final session =
          sha256.convert(utf8.encode(_bearer(request) ?? '')).toString();
      if (code.isEmpty) {
        final stored = '${storedRow['password'] ?? ''}';
        final ok = await _passwordMatches(conn, userId, stored, current);
        if (!ok) {
          return _json(401, {'ok': false, 'error': '現在のパスワードが違います'});
        }
        final currentRows = await conn.execute(
            'SELECT password FROM m_user WHERE id=\$1',
            parameters: [userId]);
        final verifiedCurrent = '${currentRows.first[0]}';
        final error = await AuthEmailCode.issue(conn,
            purpose: 'password',
            mail: mail,
            payload: {
              'user_id': userId,
              'password': _encodePassword(next),
              'previous_password': verifiedCurrent,
              'session': session
            },
            subject: 'YakyuuJapan パスワード変更の認証コード',
            lead: 'パスワード変更を完了するための認証コードです。');
        if (error != null)
          return _json(
              error.contains('60秒') ? 429 : 503, {'ok': false, 'error': error});
        return _json(200, {'ok': true, 'need_code': true});
      }
      final error = await conn.runTx((tx) async {
        final latest = await tx.execute(
            'SELECT password,mailaddress FROM m_user WHERE id=\$1 FOR UPDATE',
            parameters: [userId]);
        if (latest.isEmpty) return 'ユーザーが見つかりません';
        if ('${latest.first[1]}'.trim().toLowerCase() != mail)
          return 'メールアドレスが変更されています。コードを再送してください';
        final checked = await AuthEmailCode.consume(tx,
            purpose: 'password',
            mail: mail,
            code: code,
            binding: (saved) =>
                saved['user_id'] == userId &&
                saved['session'] == session &&
                saved['previous_password'] == latest.first[0] &&
                _pendingPasswordMatches('${saved['password']}', next) &&
                _pendingPasswordMatches(
                    '${saved['previous_password']}', current));
        if (checked.error != null) return checked.error;
        await tx.execute(
            'UPDATE m_user SET password=\$1,updat=NOW() WHERE id=\$2',
            parameters: [checked.payload!['password'], userId]);
        await tx.execute(
            'DELETE FROM t_user_session WHERE id_user=\$1 AND token<>\$2',
            parameters: [userId, _bearer(request)]);
        return null;
      });
      if (error != null) return _json(400, {'ok': false, 'error': error});
      return _json(200, {'ok': true});
    }, timeout: const Duration(seconds: 75));
  }

  static Future<Response> updateResidence(Request request) async {
    return _withAuthDb((conn) async {
      final userId = await _requireUserId(conn, request);
      if (userId == null) return _json(401, {'ok': false, 'error': '未ログイン'});
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final prefecture = body['residence_prefecture'];
      if (!japanRegions.values.expand((v) => v).contains(prefecture)) {
        return _json(400, {'ok': false, 'error': '都道府県を選択してください'});
      }
      await conn.execute(
          r'UPDATE m_user SET residence_prefecture=$1, updat=NOW() WHERE id=$2',
          parameters: [prefecture, userId]);
      return _json(200, {'ok': true, 'residence_prefecture': prefecture});
    });
  }

  static Future<Response> updateProfile(Request request) async {
    return _withAuthDb((conn) async {
      final userId = await _requireUserId(conn, request);
      if (userId == null) return _json(401, {'ok': false, 'error': '未ログイン'});
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      // 画面上の「ニックネーム」は name_last に保存
      final nameLast = '${body['name_last'] ?? body['nickname'] ?? ''}'.trim();
      final mail = '${body['mailaddress'] ?? ''}'.trim().toLowerCase();
      final teamFav = int.tryParse('${body['id_team_fav'] ?? ''}');
      final playerFav = int.tryParse('${body['id_player_fav'] ?? ''}');
      if (nameLast.isEmpty) {
        return _json(400, {'ok': false, 'error': 'ニックネームを入力してください'});
      }
      if (!_validVerificationMail(mail)) {
        return _json(400, {'ok': false, 'error': 'メールアドレスを入力してください'});
      }
      final dup = await conn.execute(
        '''
          SELECT id FROM m_user
          WHERE lower(COALESCE(mailaddress, '')) = \$1::text
            AND id <> \$2::int
            AND COALESCE(flg_delete, FALSE) = FALSE
          LIMIT 1
        ''',
        parameters: [mail, userId],
      );
      if (dup.isNotEmpty) {
        return _json(409, {'ok': false, 'error': 'このメールアドレスは既に使われています'});
      }
      if (teamFav != null) {
        final t = await conn.execute(
            'SELECT id FROM m_team WHERE id = \$1::int LIMIT 1',
            parameters: [teamFav]);
        if (t.isEmpty) return _json(400, {'ok': false, 'error': '押しのチームが不正です'});
      }
      if (playerFav != null) {
        final p = await conn.execute(
            'SELECT id FROM m_player WHERE id = \$1::int LIMIT 1',
            parameters: [playerFav]);
        if (p.isEmpty) return _json(400, {'ok': false, 'error': '押しの選手が不正です'});
      }
      await conn.execute(
        '''
          UPDATE m_user SET
            name_last = \$1::text,
            mailaddress = \$2::text,
            id_team_fav = \$3::int,
            id_player_fav = \$4::int,
            favorite_high_school = COALESCE(\$6::text, favorite_high_school),
            updat = NOW()
          WHERE id = \$5::int
        ''',
        parameters: [
          nameLast,
          mail,
          teamFav,
          playerFav,
          userId,
          body.containsKey('favorite_high_school')
              ? '${body['favorite_high_school']}'.trim()
              : null
        ],
      );
      final user = await _userById(conn, userId);
      return _json(200, {'ok': true, 'user': _publicUser(user!)});
    });
  }

  static Future<Response> markRead(Request request) async {
    return _withAuthDb((conn) async {
      final userId = await _requireUserId(conn, request);
      if (userId == null) return _json(401, {'ok': false, 'error': '未ログイン'});
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final target = '${body['target'] ?? ''}'.trim().toLowerCase();
      if (target != 'news' && target != 'event') {
        return _json(400, {'ok': false, 'error': 'target は news または event です'});
      }
      if (target == 'news') {
        await conn.execute(
          'UPDATE m_user SET date_read_news = NOW(), updat = NOW() WHERE id = \$1::int',
          parameters: [userId],
        );
      } else {
        await conn.execute(
          'UPDATE m_user SET flg_read_event = TRUE, updat = NOW() WHERE id = \$1::int',
          parameters: [userId],
        );
      }
      final user = await _userById(conn, userId);
      return _json(200, {'ok': true, 'user': _publicUser(user!)});
    });
  }

  static Future<Response> updateNotifications(Request request) async {
    return _withAuthDb((conn) async {
      final userId = await _requireUserId(conn, request);
      if (userId == null) return _json(401, {'ok': false, 'error': '未ログイン'});
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final news = body['flg_notify_news'] == true ||
          '${body['flg_notify_news']}' == 'true';
      final event = body['flg_notify_event'] == true ||
          '${body['flg_notify_event']}' == 'true';
      await conn.execute(
        '''
          UPDATE m_user SET
            flg_notify_news = \$1::bool,
            flg_notify_event = \$2::bool,
            updat = NOW()
          WHERE id = \$3::int
        ''',
        parameters: [news, event, userId],
      );
      final user = await _userById(conn, userId);
      return _json(200, {'ok': true, 'user': _publicUser(user!)});
    });
  }

  static Future<Response> listTeams(Request request) async {
    return _withAuthDb((conn) async {
      final rows = await conn.execute('''
        SELECT t.id, t.name_short, t.name_shortest, t.id_league,
               COALESCE(l.name_short, l.name_shortest, '') AS name_league
        FROM m_team t
        LEFT JOIN m_league l ON l.id = t.id_league
        WHERE COALESCE(t.flg_delete, FALSE) = FALSE
          AND t.id_league IN (1, 2, 3, 4)
        ORDER BY t.id_league, t.id
      ''');
      final teams = [
        for (final r in rows)
          {
            'id': r.toColumnMap()['id'],
            'name': r.toColumnMap()['name_short'] ??
                r.toColumnMap()['name_shortest'] ??
                '',
            'name_shortest': r.toColumnMap()['name_shortest'] ?? '',
            'id_league': r.toColumnMap()['id_league'],
            'name_league': r.toColumnMap()['name_league'] ?? '',
          }
      ];
      return _json(200, {'ok': true, 'teams': teams});
    });
  }

  static Future<Response> listPlayers(Request request) async {
    return _withAuthDb((conn) async {
      final teamId = int.tryParse(request.url.queryParameters['id_team'] ?? '');
      final q = (request.url.queryParameters['q'] ?? '').trim();
      if (teamId == null || teamId <= 0) {
        return _json(400, {'ok': false, 'error': 'チームを指定してください'});
      }
      final params = <Object?>[teamId];
      var sql = '''
        SELECT id, name_last, name_first,
               COALESCE(name_full, COALESCE(name_last, '') || COALESCE(name_first, '')) AS name_disp
        FROM m_player
        WHERE id_team = \$1::int
          AND COALESCE(flg_delete, FALSE) = FALSE
      ''';
      if (q.isNotEmpty) {
        params.add('%$q%');
        sql += '''
          AND (
            COALESCE(name_full, COALESCE(name_last, '') || COALESCE(name_first, '')) ILIKE \$2::text
            OR COALESCE(name_last, '') ILIKE \$2::text
            OR COALESCE(name_first, '') ILIKE \$2::text
          )
        ''';
      }
      sql += ' ORDER BY name_last, name_first LIMIT 200';
      final rows = await conn.execute(sql, parameters: params);
      final players = [
        for (final r in rows)
          {
            'id': r.toColumnMap()['id'],
            'name': r.toColumnMap()['name_disp'] ?? '',
            'name_last': r.toColumnMap()['name_last'] ?? '',
            'name_first': r.toColumnMap()['name_first'] ?? '',
          }
      ];
      return _json(200, {'ok': true, 'players': players});
    });
  }

  static String? _bearer(Request request) {
    final h = request.headers['authorization'] ??
        request.headers['Authorization'] ??
        '';
    if (h.toLowerCase().startsWith('bearer ')) {
      final t = h.substring(7).trim();
      if (t.isNotEmpty) return t;
    }
    final q = request.url.queryParameters['token']?.trim();
    if (q != null && q.isNotEmpty) return q;
    // ログイン中のブラウザが /fetchGamesNPB などを開いたときは Cookie にトークンがある。
    final cookie = _cookie(request, 'koko_auth_token');
    if (cookie != null && cookie.isNotEmpty) return cookie;
    return null;
  }

  static String? _cookie(Request request, String name) {
    final raw = request.headers['cookie'] ?? request.headers['Cookie'] ?? '';
    for (final part in raw.split(';')) {
      final item = part.trim();
      final eq = item.indexOf('=');
      if (eq <= 0) continue;
      if (item.substring(0, eq) != name) continue;
      final value = Uri.decodeComponent(item.substring(eq + 1)).trim();
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  static Response _json(int status, Map<String, dynamic> body) {
    return Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}
