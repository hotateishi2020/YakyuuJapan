import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'OutboundMail.dart';
import 'program_error_notification.dart';

typedef AuthCodeSender = Future<void> Function(
    {required String to, required String subject, required String text});

class AuthEmailCode {
  static const lifetime = Duration(minutes: 15);
  static const maxAttempts = 5;
  static AuthCodeSender sender = sendOutboundMail;
  static void Function(String) logger = stderr.writeln;

  static Future<void> ensure(Session db) async {
    await db.execute('ALTER TABLE t_auth_code ALTER COLUMN code TYPE TEXT');
    await db.execute(
        'ALTER TABLE t_auth_code ADD COLUMN IF NOT EXISTS attempts INTEGER NOT NULL DEFAULT 0');
    await db.execute(
        'ALTER TABLE t_auth_code ADD COLUMN IF NOT EXISTS sent_at TIMESTAMPTZ NOT NULL DEFAULT NOW()');
  }

  static String digest(String code, String salt) =>
      sha256.convert(utf8.encode('$salt|$code')).toString();
  static bool matches(String stored, String code) {
    final parts = stored.split(':');
    if (parts.length != 3 ||
        parts[0] != 'v1' ||
        !RegExp(r'^\d{6}$').hasMatch(code)) return false;
    final expected = digest(code, parts[1]);
    if (expected.length != parts[2].length) return false;
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected.codeUnitAt(i) ^ parts[2].codeUnitAt(i);
    }
    return difference == 0;
  }

  static Future<String?> issue(Session db,
      {required String purpose,
      required String mail,
      required Map<String, dynamic> payload,
      required String subject,
      required String lead}) async {
    final random = Random.secure();
    final code = random.nextInt(1000000).toString().padLeft(6, '0');
    final salt =
        base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
    final stored = 'v1:$salt:${digest(code, salt)}';
    // The WHERE condition makes resend throttling atomic across API instances.
    final rows = await db.execute('''
      INSERT INTO t_auth_code(purpose,mailaddress,code,payload,expire_at,attempts,sent_at)
      VALUES(\$1,\$2,\$3,\$4,NOW()+INTERVAL '15 minutes',0,NOW())
      ON CONFLICT(purpose,mailaddress) DO UPDATE SET code=EXCLUDED.code,
        payload=EXCLUDED.payload,expire_at=EXCLUDED.expire_at,attempts=0,sent_at=NOW()
      WHERE t_auth_code.sent_at <= NOW()-INTERVAL '60 seconds'
      RETURNING code
    ''', parameters: [purpose, mail, stored, jsonEncode(payload)]);
    if (rows.isEmpty) return '再送は前回の送信から60秒後にお試しください';
    try {
      await sender(
          to: mail,
          subject: subject,
          text:
              '$lead\n\n認証コード: $code\n\n有効期限は15分です。コードは一度だけ使えます。\n心当たりがない場合はこのメールを破棄してください。');
      logger('認証メール: SMTP受付成功 purpose=$purpose（受信箱への到着は未確認）');
      return null;
    } catch (failure) {
      logger('認証メール送信失敗 purpose=$purpose: ${mailFailureReason(failure)}');
      // A failed older send must never delete a newer successful challenge.
      await db.execute(
          'DELETE FROM t_auth_code WHERE purpose=\$1 AND mailaddress=\$2 AND code=\$3',
          parameters: [purpose, mail, stored]);
      return '認証メールを送れませんでした。時間をおいて再送してください';
    }
  }

  /// Must run inside the same transaction as registration/password replacement.
  static Future<({Map<String, dynamic>? payload, String? error})> consume(
      Session db,
      {required String purpose,
      required String mail,
      required String code,
      required bool Function(Map<String, dynamic>) binding,
      DateTime? now}) async {
    final rows = await db.execute(
        'SELECT code,payload,expire_at,attempts FROM t_auth_code WHERE purpose=\$1 AND mailaddress=\$2 FOR UPDATE',
        parameters: [purpose, mail]);
    if (rows.isEmpty) return (payload: null, error: '認証コードを送ってから入力してください');
    final row = rows.first.toColumnMap();
    final expiry = row['expire_at'] is DateTime
        ? row['expire_at'] as DateTime
        : DateTime.parse('${row['expire_at']}');
    if (!expiry.isAfter(now ?? DateTime.now().toUtc()))
      return (payload: null, error: '認証コードの期限が切れています。再送してください');
    if ((int.tryParse('${row['attempts']}') ?? 0) >= maxAttempts)
      return (payload: null, error: '認証の試行回数を超えました。コードを再送してください');
    Map<String, dynamic>? payload;
    try {
      payload =
          Map<String, dynamic>.from(jsonDecode('${row['payload']}') as Map);
    } catch (_) {}
    if (!matches('${row['code']}', code.trim()) ||
        payload == null ||
        !binding(payload)) {
      await db.execute(
          'UPDATE t_auth_code SET attempts=attempts+1 WHERE purpose=\$1 AND mailaddress=\$2',
          parameters: [purpose, mail]);
      return (payload: null, error: '認証コードまたは送信時の入力内容が違います');
    }
    await db.execute(
        'DELETE FROM t_auth_code WHERE purpose=\$1 AND mailaddress=\$2',
        parameters: [purpose, mail]);
    return (payload: payload, error: null);
  }
}
