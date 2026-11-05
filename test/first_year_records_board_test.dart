import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Yakyuu_Japan/View/additional_records_board.dart';
import 'package:Yakyuu_Japan/widgets/navigation_picker.dart';

final records = <Map<String, dynamic>>[
  {'cohort': 'high_school', 'type': 'b', 'label': '本塁打', 'unit': '本塁打', 'leaders': [
    {'name': '清原和博', 'year': 1986, 'display': '31', 'team': '西武', 'player_key': 'npb:41343862'},
  ]},
  {'cohort': 'university', 'type': 'p', 'label': 'セーブ', 'unit': 'S', 'leaders': [
    {'name': '山﨑康晃', 'year': 2015, 'display': '37', 'team': 'DeNA', 'player_key': 'npb:41845130'},
    {'name': '大勢', 'year': 2022, 'display': '37', 'team': '巨人', 'player_key': 'npb:81085155'},
  ]},
  {'cohort': 'university', 'type': 'b', 'label': '打率', 'qualified': '規定打席到達者', 'leaders': []},
];

void main() {
  for (final width in [375.0, 1400.0]) {
    testWidgets('年齢記録内で高卒・大卒1年目を切り替え同記録者と未確認を表示 width=$width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body:
        AgeRecordsBoard(rows: const [], firstYearRecords: records))));
      await tester.pumpAndSettle();
      expect(find.text('年齢記録は未取得です'), findsOneWidget);
      for (final mode in [1, 2]) {
        final picker = find.byKey(const ValueKey('age-record-mode-picker'));
        if (picker.evaluate().isNotEmpty) {
          await tester.tap(picker);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(ValueKey('age-record-mode-$mode')).last);
        await tester.pumpAndSettle();
        if (mode == 1) {
          expect(find.text('清原和博'), findsOneWidget);
          expect(find.text('31本塁打'), findsOneWidget);
          expect(find.text('山﨑康晃'), findsNothing);
        } else {
          expect(find.text('山﨑康晃'), findsOneWidget);
          expect(find.text('大勢'), findsOneWidget);
          expect(find.text('37S'), findsNWidgets(2));
          expect(find.text('規定打席到達者'), findsOneWidget);
          expect(find.text('未確認'), findsNWidgets(3));
          expect(find.text('清原和博'), findsNothing);
        }
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets('MLBでは日本の学歴別記録を表示しない', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      AgeRecordsBoard(rows: const [], firstYearRecords: records, showFirstYear: false))));
    expect(find.text('高卒1年目記録'), findsNothing);
    expect(find.text('大卒1年目記録'), findsNothing);
  });
  testWidgets('統合ナビゲーションでも1年目の切り替えを操作できる', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NavigationPickerScope(
      child: Column(children: [
        const NavigationPickerBar(),
        NavigationPicker(level: 2, labels: const {0: '年齢記録'}, value: 0,
          onChanged: (_) {}, color: Colors.blue, foreground: Colors.white),
        Expanded(child: AgeRecordsBoard(rows: const [], firstYearRecords: records)),
      ])))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高卒1年目記録'));
    await tester.pumpAndSettle();
    expect(find.text('清原和博'), findsOneWidget);
    await tester.tap(find.text('大卒1年目記録'));
    await tester.pumpAndSettle();
    expect(find.text('大勢'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
