import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:koko_shared/salary_changes.dart';
import '../logic/auth_session.dart';
import '../tools/Env.dart';
import '../tools/home_data_cache.dart';
import '../tools/json_utils.dart';
import '../widgets/baseball_loading.dart';
import 'SeasonTable.dart' show PersonalStatRankingPanel;
import 'player_detail_dialog.dart';

String salaryChangeAmount(int amount) {
  final oku = amount ~/ 100000000;
  final man = amount % 100000000 ~/ 10000;
  final yen = amount % 10000;
  return '${oku > 0 ? '$oku億' : ''}${man > 0 ? '$man万' : ''}${yen > 0 || amount == 0 ? yen : ''}円';
}

class HomeSalaryChanges extends StatefulWidget {
  const HomeSalaryChanges({super.key, required this.year, this.providedTeams, this.today});
  final int year;
  final List<Map<String, dynamic>>? providedTeams;
  final DateTime? today;
  @override
  State<HomeSalaryChanges> createState() => _HomeSalaryChangesState();
}

class _HomeSalaryChangesState extends State<HomeSalaryChanges> {
  List<Map<String, dynamic>> _teams = [];
  bool _loading = true;
  String? _error;
  int? _selectedYear;
  int _request = 0;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(minutes: 10), (_) {
      if (!_loading && widget.providedTeams == null) _load();
    });
  }
  @override
  void didUpdateWidget(covariant HomeSalaryChanges oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.year != widget.year || oldWidget.providedTeams != widget.providedTeams) {
      if (oldWidget.year != widget.year) _selectedYear = null;
      _teams = [];
      _load();
    }
  }
  @override
  void dispose() { _timer?.cancel(); super.dispose(); }

  Future<void> _load({bool refresh = false}) async {
    final request = ++_request;
    setState(() { _loading = true; _error = null; });
    try {
      final data = widget.providedTeams != null ? {'teams': widget.providedTeams} :
        await HomeDataCache.read('home-transfers:npb:${widget.year}', () async {
          final response = await http.get(Env.api('/team-strength?org=npb&year=${widget.year}'))
              .timeout(const Duration(seconds: 20));
          if (response.statusCode != 200) throw const FormatException();
          final value = Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
          if (value['pending'] == true || listMapFromJson(value['teams']).isEmpty) throw const FormatException();
          return value;
        }, refresh: refresh, maxAge: const Duration(minutes: 10));
      if (widget.providedTeams == null &&
          (data['pending'] == true || listMapFromJson(data['teams']).isEmpty)) {
        throw const FormatException();
      }
      if (mounted && request == _request) setState(() => _teams = listMapFromJson(data['teams']));
    } catch (_) {
      if (mounted && request == _request) setState(() => _error = '昇給・減俸ランキングを取得できませんでした。');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetYear = _selectedYear ?? salaryComparisonYear(_teams, widget.year,
      widget.today ?? DateTime.now().toUtc().add(const Duration(hours: 9)));
    return PlayerDetailScope(org: 'npb', year: targetYear,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: DropdownButtonHideUnderline(child: DropdownButton<int>(
            key: const ValueKey('salary-comparison-year'), value: targetYear, isExpanded: true,
            style: const TextStyle(fontSize: 12, color: Colors.black87),
            items: [for (final year in [widget.year + 1, widget.year]) DropdownMenuItem(
              value: year, child: Text('$year年の年俸（${year - 1}年比）'))],
            onChanged: (year) {
              if (year == null) return;
              unawaited(AuthSession.instance.reportAction('年俸比較年度: $year', year: year));
              setState(() => _selectedYear = year);
            }))),
          IconButton(tooltip: '昇給・減俸ランキングを再読み込み',
            onPressed: _loading ? null : () => _load(refresh: true), icon: const Icon(Icons.refresh)),
        ]),
        if (_loading) const BaseballLoading(compact: true),
        if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_error!,
          style: const TextStyle(fontSize: 12, color: Colors.red))),
        if (!_loading || _teams.isNotEmpty) HomeSalaryChangeGrid(teams: _teams, contractYear: targetYear),
      ]));
  }
}

class HomeSalaryChangeGrid extends StatelessWidget {
  const HomeSalaryChangeGrid({super.key, required this.teams, required this.contractYear});
  final List<Map<String, dynamic>> teams;
  final int contractYear;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (final increase in [true, false]) ...[
      Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(increase ? '昇給額ランキング' : '減俸額ランキング',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
      _SalaryRankingRow(groups: salaryChangeGroups(teams, contractYear, increase: increase), increase: increase),
    ],
    const Padding(padding: EdgeInsets.only(top: 8), child: Text(
      '前年からの年俸の増減額順（推定額を含む）。各表は上位10名、「…」で全員を表示。同額は同順位。'
      '移籍選手は新所属球団のリーグに掲載。年俸未公表・前年額不明・総額のみの契約・同額更改は除外。'
      'ドル建ては契約時の円換算レートが確認できる場合のみ含みます。',
      style: TextStyle(fontSize: 11, color: Colors.black54))),
  ]);
}

class _SalaryRankingRow extends StatefulWidget {
  const _SalaryRankingRow({required this.groups, required this.increase});
  final List<Map<String, dynamic>> groups;
  final bool increase;
  @override
  State<_SalaryRankingRow> createState() => _SalaryRankingRowState();
}

class _SalaryRankingRowState extends State<_SalaryRankingRow> {
  final _horizontal = ScrollController();
  @override
  void dispose() { _horizontal.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final width = math.max(280.0 * textScale, constraints.maxWidth / 4);
    final direction = widget.increase ? 'increase' : 'decrease';
    return Scrollbar(controller: _horizontal, thumbVisibility: true,
      child: ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
        ...ScrollConfiguration.of(context).dragDevices, PointerDeviceKind.mouse,
      }), child: SingleChildScrollView(key: ValueKey('salary-$direction-scroll'),
        controller: _horizontal, scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final group in widget.groups) Builder(builder: (context) {
            final title = '${group['label']} ${widget.increase ? '昇給' : '減俸'}';
            final rows = [for (final row in listMapFromJson(group['rows'])) {
              ...row, 'title': title,
              'stats': '${widget.increase ? '+' : '−'}${salaryChangeAmount((row['difference_yen'] as int).abs())}',
            }];
            return SizedBox(width: width, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              PersonalStatRankingPanel(key: ValueKey('salary-$direction-${group['id_league']}-${group['batting'] == true ? 'batting' : 'pitching'}'),
                title: title, rows: rows, batting: group['batting'] == true, width: width),
              if (rows.isEmpty) SizedBox(width: width, child: const Padding(padding: EdgeInsets.all(6),
                child: Text('比較できる年俸情報はありません', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.black54)))),
            ]));
          }),
        ]))));
  });
}
