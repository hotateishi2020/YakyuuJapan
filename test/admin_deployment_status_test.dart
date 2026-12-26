import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:Yakyuu_Japan/pages/admin_deployment_status.dart';

void main() {
  testWidgets('最終成功日時を日本時間で表示し更新操作で新しいAPIデプロイを反映する', (tester) async {
    var calls = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: AdminDeploymentStatus())));
      await tester.pumpAndSettle();
      expect(find.text('最終デプロイ日時：2026/12/26 10:02:03（日本時間）'), findsOneWidget);
      expect(find.text('aaaaaaaa'), findsOneWidget);
      await tester.tap(find.byTooltip('デプロイ情報を更新'));
      await tester.pumpAndSettle();
      expect(find.text('最終デプロイ日時：2026/12/26 12:04:05（日本時間）'), findsOneWidget);
      expect(find.text('bbbbbbbb'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((request) async {
              expect(request.url.path, '/deployment.json');
              calls++;
              return http.Response(
                  jsonEncode({
                    'deployed_at': calls == 1
                        ? '2026-12-26T01:02:03Z'
                        : '2026-12-26T03:04:05Z',
                    'commit': (calls == 1 ? 'a' : 'b') * 40
                  }),
                  200);
            }));
  });
  testWidgets('記録がなければ現在時刻や再起動時刻を代わりに表示しない', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await http.runWithClient(() async {
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: AdminDeploymentStatus())));
      await tester.pumpAndSettle();
      expect(find.text('最終デプロイ日時：未記録'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => http.Response('', 404)));
  });
  for (final status in [503, 404]) {
    testWidgets('更新失敗（$status）では以前の成功日時を保持する', (tester) async {
      var calls = 0;
      await http.runWithClient(() async {
        await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: AdminDeploymentStatus())));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('デプロイ情報を更新'));
        await tester.pumpAndSettle();
        expect(find.text('最終デプロイ日時：2026/12/26 10:02:03（日本時間）'), findsOneWidget);
        expect(find.text('更新に失敗しました'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
          () => MockClient((_) async => ++calls == 1
              ? http.Response('{"deployed_at":"2026-12-26T01:02:03Z"}', 200)
              : http.Response('', status)));
    });
  }
}
