import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/View/AuthDialogs.dart';
import 'package:Yakyuu_Japan/View/AccountDialogs.dart';
import 'package:Yakyuu_Japan/logic/auth_session.dart';

Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label);
http.Response json(Map<String, dynamic> data, [int status = 200]) =>
    http.Response(jsonEncode(data), status,
        headers: {'content-type': 'application/json; charset=utf-8'});
Future<void> open(WidgetTester tester, bool password) async {
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => password
                      ? showChangePasswordDialog(context)
                      : showRegisterDialog(context),
                  child: const Text('開く'))))));
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
  if (password) {
    await tester.enterText(field('現在のパスワード'), 'oldpassword');
    await tester.enterText(field('新しいパスワード（4文字以上）'), 'newpassword');
    await tester.enterText(field('新しいパスワード（確認）'), 'newpassword');
  } else {
    await tester.enterText(field('メールアドレス'), 'new@example.test');
    await tester.enterText(field('ユーザーID'), 'newuser');
    await tester.enterText(field('パスワード（4文字以上）'), 'newpassword');
  }
}

void main() {
  setUp(() => AuthSession.instance.clearLocal());
  tearDown(() => AuthSession.instance.clearLocal());
  for (final password in [false, true]) {
    testWidgets('${password ? 'パスワード変更' : '登録'}はコードを確認するまで完了せず、空欄では再送もしない',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      if (password) AuthSession.instance.token = 'test-session';
      await http.runWithClient(() async {
        await open(tester, password);
        await tester.tap(find.text('認証コードを送る'));
        await tester.pumpAndSettle();
        expect(bodies, hasLength(1));
        expect(bodies.single['code'], '');
        expect(field('認証コード'), findsOneWidget);
        expect(
            tester
                .widget<TextField>(field(password ? '現在のパスワード' : 'メールアドレス'))
                .readOnly,
            isTrue);
        expect(find.text('コードを再送（あと60秒）'), findsOneWidget);
        await tester.tap(find.text(password ? '認証して変更' : '認証して登録'));
        await tester.pumpAndSettle();
        expect(bodies, hasLength(1));
        expect(find.text('メールに届いた6桁の認証コードを入力してください'), findsOneWidget);
        await tester.enterText(field('認証コード'), '123456');
        await tester.tap(find.text(password ? '認証して変更' : '認証して登録'));
        await tester.pumpAndSettle();
        expect(bodies, hasLength(2));
        expect(bodies.last['code'], '123456');
        expect(field('認証コード'), findsNothing);
        if (password) {
          expect(find.text('パスワードを変更しました'), findsOneWidget);
        } else {
          expect(AuthSession.instance.isLoggedIn, isTrue);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
          () => MockClient((request) async {
                bodies.add(Map<String, dynamic>.from(jsonDecode(request.body)));
                return bodies.length == 1
                    ? json({'ok': true, 'need_code': true})
                    : password
                        ? json({'ok': true})
                        : json({
                            'ok': true,
                            'token': 'registered-token',
                            'user': {
                              'id': 7,
                              'name_handle': 'newuser',
                              'mailaddress': 'new@example.test'
                            }
                          });
              }));
    });
  }
  testWidgets('メール送信失敗では登録を確定せず、入力を修正できる', (tester) async {
    await http.runWithClient(() async {
      await open(tester, false);
      await tester.tap(find.text('認証コードを送る'));
      await tester.pumpAndSettle();
      expect(find.text('認証メールを送れませんでした'), findsOneWidget);
      expect(field('認証コード'), findsNothing);
      expect(AuthSession.instance.isLoggedIn, isFalse);
      expect(tester.widget<TextField>(field('メールアドレス')).readOnly, isFalse);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient(
            (_) async => json({'ok': false, 'error': '認証メールを送れませんでした'}, 503)));
  });
  testWidgets('入力変更でコード入力を破棄し、再度のメール認証を要求する', (tester) async {
    await http.runWithClient(() async {
      await open(tester, false);
      await tester.tap(find.text('認証コードを送る'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('入力内容を変更'));
      await tester.pumpAndSettle();
      expect(field('認証コード'), findsNothing);
      expect(tester.widget<TextField>(field('メールアドレス')).readOnly, isFalse);
      expect(find.text('認証コードを送る'), findsOneWidget);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => json({'ok': true, 'need_code': true})));
  });
  testWidgets('60秒後に明示再送でき、入力済みコードは消える', (tester) async {
    var calls = 0;
    await http.runWithClient(() async {
      await open(tester, false);
      await tester.tap(find.text('認証コードを送る'));
      await tester.pumpAndSettle();
      await tester.enterText(field('認証コード'), '123456');
      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      await tester.tap(find.text('コードを再送'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(
          tester.widget<TextField>(field('認証コード')).controller!.text, isEmpty);
      expect(find.text('コードを再送（あと60秒）'), findsOneWidget);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((request) async {
              calls++;
              expect(jsonDecode(request.body)['code'], '');
              return json({'ok': true, 'need_code': true});
            }));
  });
}
