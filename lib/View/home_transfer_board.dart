import 'package:koko_shared/departure_transfer.dart';
import '../logic/transfer_team_name.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../logic/transfer_candidates.dart';
import '../logic/strength_usage.dart' show rosterDepartureLabel, usagePlayerKey;
import '../tools/Env.dart';
import '../tools/color_parse.dart';
import '../tools/home_data_cache.dart';
import '../tools/json_utils.dart';
import '../widgets/baseball_loading.dart';
import '../widgets/equal_height_columns.dart';
import '../widgets/home_scroll_section.dart';
import 'player_detail_dialog.dart';
import 'transfer_info.dart';
import 'fa_rank_info.dart';
import 'personal_stats_style.dart';

const _clubs = [
  ('巨人', 1, Color(0xFFF58220)), ('阪神', 1, Color(0xFFFFD900)),
  ('DeNA', 1, Color(0xFF0066BB)), ('広島', 1, Color(0xFFE60012)),
  ('ヤクルト', 1, Color(0xFF006A39)), ('中日', 1, Color(0xFF005BAC)),
  ('ソフトバンク', 2, Color(0xFFF6C500)), ('日本ハム', 2, Color(0xFF006DB6)),
  ('ロッテ', 2, Color(0xFF333333)), ('楽天', 2, Color(0xFF870011)),
  ('オリックス', 2, Color(0xFF172A4A)), ('西武', 2, Color(0xFF00356A)),
];

/// Twelve current-team columns for sourced transfers, renewals and retention.
class HomeTransferBoard extends StatefulWidget {
  const HomeTransferBoard({super.key, required this.year, this.providedTeams});
  final int year;
  final List<Map<String, dynamic>>? providedTeams;
  @override
  State<HomeTransferBoard> createState() => _HomeTransferBoardState();
}

class _HomeTransferBoardState extends State<HomeTransferBoard> {
  final _horizontal = ScrollController();
  List<Map<String, dynamic>> _teams = [];
  bool _loading = true;
  List<Map<String, dynamic>>? _candidates;
  List<Map<String, dynamic>>? _departureRows;
  int? _selectedClub;
  bool _showManagers = true;
  bool _showCoaches = false;
  bool _showDevelopmentRecontracts = false;
  bool _showRetained = false;
  bool _showReleased = false;
  String? _error;
  int _request = 0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState(); _load();
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_loading && widget.providedTeams == null) _load(refresh: true);
    });
  }
  @override
  void didUpdateWidget(covariant HomeTransferBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.year != widget.year || oldWidget.providedTeams != widget.providedTeams) {
      _teams = [];
      _candidates = null; _departureRows = null;
      _load();
    }
  }
  @override
  void dispose() { _refreshTimer?.cancel(); _horizontal.dispose(); super.dispose(); }

  Future<void> _load({bool refresh = false}) async {
    final request = ++_request;
    if (widget.providedTeams != null) {
      setState(() { _teams = widget.providedTeams!; _candidates = null; _departureRows = null; _loading = false; _error = null; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final data = await HomeDataCache.read('home-transfers:npb:${widget.year}', () async {
        final response = await http.get(Env.api('/team-strength?org=npb&year=${widget.year}'))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) throw const FormatException();
        if (mounted) await HomeScrollSection.waitForIdle(context);
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
      }, refresh: refresh, maxAge: const Duration(seconds: 45));
      if (data['pending'] == true || listMapFromJson(data['teams']).isEmpty) {
        throw const FormatException();
      }
      if (!mounted) { return; }
      await HomeScrollSection.waitForIdle(context);
      if (mounted && request == _request) {
        setState(() {
          _teams = listMapFromJson(data['teams']);
          _candidates = null; _departureRows = null;
        });
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _error = '移籍・契約情報を取得できませんでした。再読み込みしてください。');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Map<String, dynamic>? _team(String name, int league) {
    return _teams.where((t) => int.tryParse('${t['id_league']}') == league &&
      ['name_team', 'name_team_full', 'name_short'].any((key) => '${t[key] ?? ''}'.contains(name))).firstOrNull;
  }

  bool _developmentRecontract(Map<String, dynamic> row) {
    final player = row['player'] as Map;
    final renewal = ['契約更改', '残留決定'].contains(row['status']);
    if (!renewal && row['status'] != '入団決定') return false;
    final descriptions = [row['detail'], ...row['labels'] as List,
      if (row['status'] == '入団決定' ||
          int.tryParse('${player['move_method_year']}') == widget.year)
        player['move_method'],
    ].map((value) => '${value ?? ''}'.replaceAll(RegExp(r'[\s　]'), '')).toList();
    if (descriptions.any((text) =>
        RegExp(r'育成.*(?:→|⇒|から).*支配下(?:再)?契約').hasMatch(text))) {
      return false;
    }
    return descriptions.any((text) =>
      RegExp(r'育成.{0,20}再契約|再契約.{0,20}育成').hasMatch(text) ||
      renewal && RegExp(r'育成(?:選手)?契約|育成選手として').hasMatch(text)) ||
      renewal && player['registration'] == '育成';
  }

  int _playerOrder(Map<String, dynamic> row) {
    final player = row['player'] as Map;
    final position = ['position_group', 'txt_position', 'position']
        .map((key) => '${player[key] ?? ''}').join(' ');
    for (final entry in ['投手', '捕手', '内野', '外野'].indexed) {
      if (position.contains(entry.$2)) return entry.$1;
    }
    return 4;
  }

  int _staffOrder(Map<String, dynamic> change) {
    final role = '${change['role'] ?? ''}'.isNotEmpty
        ? '${change['role']}' : '${change['previous_role'] ?? ''}';
    if (role.contains('監督')) {
      if (RegExp(r'三軍|3軍|３軍').hasMatch(role)) return 2;
      if (RegExp(r'二軍|2軍|２軍|ファーム').hasMatch(role)) return 1;
      return 0;
    }
    return 3;
  }

  bool _departed(Map<String, dynamic> row) =>
      row['departure'] == true || row['status'] == '移籍決定';

  bool _releasedDeparture(Map<String, dynamic> row) {
    if (!_departed(row) || row['destination_label'] != null ||
        row['destination'] != null || row['status'] == '引退') {
      return false;
    }
    final player = row['player'] as Map;
    return row['status'] == '自由契約' ||
        RegExp(r'自由契約|released', caseSensitive: false).hasMatch(
          '${player['departure_type'] ?? ''} ${player['departure_reason'] ?? ''}');
  }

  List<Map<String, dynamic>> _departures(List<Map<String, dynamic>> current) {
    final result = <Map<String, dynamic>>[];
    for (final team in _teams) {
      final seen = <String>{};
      for (final player in [...listMapFromJson(team['roster']),
          ...listMapFromJson(team['transfer_news_candidates'])]) {
        if (!seen.add(usagePlayerKey(player))) continue;
        final date = DateTime.tryParse('${player['departure_as_of'] ?? player['status_as_of'] ?? ''}');
        // Autumn roster announcements belong to this stove league, including
        // releases announced before the team's last game.
        if (date == null || date.year != widget.year || date.month < 9 ||
            player['departure_confirmed'] != true) {
          continue;
        }
        if (current.any((row) => row['team']['id_team'] == team['id_team'] &&
            usagePlayerKey(Map<String, dynamic>.from(row['player'] as Map)) == usagePlayerKey(player))) {
          continue;
        }
        final destination = confirmedDepartureDestination(player);
        result.add({'player': player, 'team': team, 'departure': true,
          'status': destination == null ? rosterDepartureLabel(player) ?? '退団'
              : majorLeagueDeparture(player, destination) ? 'MLB移籍決定' : '移籍決定',
          if (destination != null) 'destination_label': destination,
          'labels': <String>[]});
      }
    }
    return result;
  }

  Widget _playerCard(Map<String, dynamic> row, Color color) {
    final player = Map<String, dynamic>.from(row['player'] as Map);
    final team = row['team'] as Map;
    final departed = _departed(row);
    final background = departed ? Colors.grey.shade200 : ['position_group', 'txt_position', 'position']
        .map((field) => personalStatPositionColor('${player[field] ?? ''}'))
        .whereType<Color>().firstOrNull ?? Colors.white;
    final labels = (row['labels'] as List).expand((label) => '$label'.split('・'))
        .where((label) => label.trim().isNotEmpty &&
          !RegExp(r'入団決定|支配下(?:再)?契約|契約金|増減|年俸|\d+(?:億|万)?円|^[→⇒\s]+$').hasMatch(label)).toList();
    final formerName = transferFormerTeamName(player);
    final showFormer = row['status'] == '入団決定' &&
        formerName.isNotEmpty && formerName != '前所属未確認';
    final confirmed = ['入団決定', '移籍決定', '残留決定', '契約更改'].contains(row['status']);
    return Card(key: ValueKey('home-transfer-player-${player['player_key'] ?? player['source_player_id'] ?? player['name']}'),
      color: background, surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 8), elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: Colors.black)),
      child: Padding(padding: const EdgeInsets.all(9), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: PlayerNameLink(player: {...player, 'id_team': team['id_team']},
            child: Align(alignment: Alignment.centerLeft, child: FittedBox(
              key: ValueKey('home-transfer-name-${player['player_key'] ?? player['name']}'),
              fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
              child: Text('${player['name']}', maxLines: 1, softWrap: false,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14,
                  color: departed ? Colors.grey.shade600 : null)))))),
          if (showFormer) Padding(padding: const EdgeInsets.only(left: 4),
            child: TransferInfo(row: row, teams: _teams,
              showDescription: false, showSalary: false)),
        ]),
        if ('${row['status'] ?? ''}'.isNotEmpty && row['status'] != '入団決定') ...[
          const SizedBox(height: 5),
          Text('${row['status']}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: departed ? Colors.grey.shade600 : confirmed ? const Color(0xFF00734B) : const Color(0xFF9A5B00))),
        ],
        if (departed && '${row['destination_label'] ?? ''}'.isNotEmpty)
          Text('移籍先：${row['destination_label']}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        if (!departed && labels.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(labels.join('・'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
        if (!departed && row['fa_rank'] is Map) ...[
          const SizedBox(height: 5),
          FaRankBadge(rank: Map<String, dynamic>.from(row['fa_rank'] as Map)),
        ],
        if (!departed && row['status'] != '入団決定') ...[
          const SizedBox(height: 5),
          TransferInfo(row: row, teams: _teams, showDescription: false, showSalary: false),
        ],
      ])));
  }

  Widget _staffCard(Map<String, dynamic> change, Color color) {
    final role = '${change['role'] ?? ''}';
    final previousRole = '${change['previous_role'] ?? ''}';
    final status = '${change['status']}';
    return Card(
      key: ValueKey('home-transfer-staff-${change['name']}'),
      margin: const EdgeInsets.only(bottom: 8), elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Colors.black)),
      child: Padding(padding: const EdgeInsets.all(9),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text('${change['name']}', maxLines: 1, softWrap: false,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
          const SizedBox(height: 5),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(role.isNotEmpty ? role : previousRole, maxLines: 1, softWrap: false,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Text(status, maxLines: 1, softWrap: false,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
                  color: ['退任', '退団', '契約終了', '契約満了'].contains(status)
                    ? Colors.black54 : const Color(0xFF00734B))),
            ])),
        ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates ??= transferCandidates(_teams, widget.year, includeContractUpdates: true);
    final rows = candidates
        .where((r) => r['reported'] == true || r['negotiating'] == true || (r['attention'] as int? ?? 0) >= 3)
        .where((r) => _showDevelopmentRecontracts || !_developmentRecontract(r))
        .where((r) => _showRetained || !['残留決定', '契約更改'].contains(r['status'])).toList();
    rows.addAll(_departureRows ??= _departures(candidates));
    if (!_showReleased) rows.removeWhere(_releasedDeparture);
    return PlayerDetailScope(org: 'npb', year: widget.year,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${widget.year}年・所属球団別の移籍・FA・契約更改・残留情報・監督／コーチ人事', style: const TextStyle(fontSize: 12, color: Colors.black54))),
          IconButton(tooltip: '移籍・契約情報を再読み込み', onPressed: _loading ? null : () => _load(refresh: true), icon: const Icon(Icons.refresh)),
        ]),
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilterChip(key: const ValueKey('home-transfer-show-managers'),
            label: const Text('監督'), selected: _showManagers,
            onSelected: (value) => setState(() => _showManagers = value)),
          FilterChip(key: const ValueKey('home-transfer-show-coaches'),
            label: const Text('コーチ'), selected: _showCoaches,
            onSelected: (value) => setState(() => _showCoaches = value)),
          SizedBox(width: 190, child: CheckboxListTile(
            key: const ValueKey('home-transfer-show-retained'),
            title: const Text('残留・契約更改を表示', style: TextStyle(fontSize: 13)),
            value: _showRetained, dense: true,
            contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            onChanged: (value) => setState(() => _showRetained = value ?? false))),
          SizedBox(width: 220, child: CheckboxListTile(
            key: const ValueKey('home-transfer-show-released'),
            title: const Text('自由契約による退団を表示', style: TextStyle(fontSize: 13)),
            value: _showReleased, dense: true,
            contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            onChanged: (value) => setState(() => _showReleased = value ?? false))),
          SizedBox(width: 190, child: CheckboxListTile(
            key: const ValueKey('home-transfer-show-development-recontracts'),
            title: const Text('育成再契約を表示', style: TextStyle(fontSize: 13)),
            value: _showDevelopmentRecontracts, dense: true,
            contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            onChanged: (value) => setState(() => _showDevelopmentRecontracts = value ?? false))),
        ])),
        if (_loading && _teams.isEmpty) const BaseballLoading(compact: true),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
        LayoutBuilder(builder: (context, constraints) {
          final columnWidth = math.max(132.0, constraints.maxWidth / 12);
          Widget clubColumn((String, int, Color) club, double width) {
            final team = _team(club.$1, club.$2);
            final color = parseColorNameOrNull('${team?['color_back'] ?? ''}') ?? club.$3;
            final cards = team == null ? <Map<String, dynamic>>[] : rows.where((r) => '${r['team']['id_team']}' == '${team['id_team']}').toList();
            final staff = listMapFromJson(team?['staff_changes']).where((change) {
              if (int.tryParse('${change['season']}') != widget.year) return false;
              final role = '${change['role'] ?? ''}';
              final manager = (role.isNotEmpty ? role : '${change['previous_role'] ?? ''}').contains('監督');
              return manager ? _showManagers : _showCoaches;
            }).toList();
            // Preserve the existing order within each role/position.
            final orderedCards = cards.indexed.toList()..sort((a, b) {
              final departureOrder = (_departed(a.$2) ? 1 : 0).compareTo(_departed(b.$2) ? 1 : 0);
              if (departureOrder != 0) return departureOrder;
              final order = _playerOrder(a.$2).compareTo(_playerOrder(b.$2));
              return order != 0 ? order : a.$1.compareTo(b.$1);
            });
            final orderedStaff = staff.indexed.toList()..sort((a, b) {
              final order = _staffOrder(a.$2).compareTo(_staffOrder(b.$2));
              return order != 0 ? order : a.$1.compareTo(b.$1);
            });
            return Container(key: ValueKey('home-transfer-team-${club.$1}'), width: width,
              decoration: BoxDecoration(color: color.withValues(alpha: .035), border: Border.all(color: Colors.black12, width: .5)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(height: 44, alignment: Alignment.center, color: color, padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(club.$1, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold,
                    color: color.computeLuminance() > .45 ? Colors.black : Colors.white))),
                Padding(padding: const EdgeInsets.all(6), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final entry in orderedStaff) _staffCard(entry.$2, color),
                  for (final entry in orderedCards) _playerCard(entry.$2, color),
                  if (cards.isEmpty && staff.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_loading ? '取得中' : _error != null ? '未取得' : '登録情報なし',
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.black54))),
                ])),
              ]));
          }
          if (constraints.maxWidth < 700) {
            final selected = _selectedClub ?? _clubs.indexWhere((club) => _team(club.$1, club.$2) != null);
            final index = selected < 0 ? 0 : selected;
            return DefaultTabController(length: _clubs.length, initialIndex: index,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TabBar(key: const ValueKey('home-transfer-team-tabs'),
                  isScrollable: true, tabAlignment: TabAlignment.start,
                  onTap: (value) => setState(() => _selectedClub = value),
                  tabs: [for (final club in _clubs) Tab(text: club.$1)]),
                clubColumn(_clubs[index], constraints.maxWidth),
              ]));
          }
          return Scrollbar(controller: _horizontal, thumbVisibility: true,
            child: ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
              ...ScrollConfiguration.of(context).dragDevices, PointerDeviceKind.mouse,
            }), child: SingleChildScrollView(key: const ValueKey('home-transfer-scroll'),
              controller: _horizontal, scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 14),
              child: EqualHeightColumns(columnWidth: columnWidth,
                children: [for (final club in _clubs) clubColumn(club, columnWidth)]))));
        }),
        FaRankLegend(year: widget.year, showSalaryNote: false),
      ]));
  }
}
