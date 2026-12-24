import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/logic/auth_session.dart';
import 'package:Yakyuu_Japan/pages/admin_logs_page.dart';

http.Response logs() => http.Response(jsonEncode({'logs': [
  {'log_type':'エラー','action':'管理者のエラーログ'},
]}), 200, headers: {'content-type':'application/json; charset=utf-8'});

void main() {
  setUp(() {
    AuthSession.instance.user = null;
    AuthSession.instance.token = null;
  });
  tearDown(() {
    AuthSession.instance.user = null;
    AuthSession.instance.token = null;
  });
  testWidgets('認証復元後は再取得し、古い403で管理者の結果を上書きしない', (tester) async {
    final first = Completer<http.Response>();
    final headers = <String?>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: AdminLogsPage()));
      await tester.pump();
      AuthSession.instance.user = AuthUser.fromJson({'id':1, 'flg_admin':true});
      AuthSession.instance.token = 'restored-admin-token';
      await tester.pumpAndSettle();
      expect(find.text('管理者のエラーログ'), findsOneWidget);
      expect(headers, contains('Bearer restored-admin-token'));
      first.complete(http.Response('forbidden', 403));
      await tester.pumpAndSettle();
      expect(find.text('管理者だけが開けます'), findsNothing);
      expect(find.text('管理者のエラーログ'), findsOneWidget);
      AuthSession.instance.token = null;
      AuthSession.instance.user = null;
      await tester.pumpAndSettle();
      expect(find.text('管理者のエラーログ'), findsNothing);
      expect(find.text('ログイン情報を確認できません。再ログインしてください'), findsOneWidget);
      expect(find.text('ログはありません'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async {
      if (request.url.path != '/admin/logs') return http.Response('{}', 200);
      headers.add(request.headers['authorization']);
      if (headers.length == 1) return first.future;
      return request.headers['authorization'] == 'Bearer restored-admin-token'
          ? logs() : http.Response('unauthorized', 401);
    }));
  });
  testWidgets('403と通信失敗は空のログ一覧と区別し再取得できる', (tester) async {
    var permitted = false;
    await http.runWithClient(() async {
      AuthSession.instance.token = 'regular-token';
      await tester.pumpWidget(const MaterialApp(home: AdminLogsPage()));
      await tester.pumpAndSettle();
      expect(find.text('管理者だけが開けます'), findsOneWidget);
      expect(find.text('ログはありません'), findsNothing);
      permitted = true;
      await tester.tap(find.text('再読み込み'));
      await tester.pumpAndSettle();
      expect(find.text('管理者のエラーログ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async => request.url.path == '/admin/logs'
        ? permitted ? logs() : http.Response('forbidden', 403)
        : http.Response('{}', 200)));
  });
}
