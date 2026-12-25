import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../logic/transfer_candidates.dart';
import '../tools/Env.dart';
import '../tools/color_parse.dart';
import '../tools/home_data_cache.dart';
import '../tools/json_utils.dart';
import '../widgets/baseball_loading.dart';
import '../widgets/equal_height_columns.dart';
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
  bool _showManagers = true;
  bool _showCoaches = false;
  bool _showDevelopmentRecontracts = false;
  bool _showRetained = false;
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
      _load();
    }
  }
  @override
  void dispose() { _refreshTimer?.cancel(); _horizontal.dispose(); super.dispose(); }

  Future<void> _load({bool refresh = false}) async {
    final request = ++_request;
    if (widget.providedTeams != null) {
      setState(() { _teams = widget.providedTeams!; _loading = false; _error = null; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final data = await HomeDataCache.read('home-transfers:npb:${widget.year}', () async {
        final response = await http.get(Env.api('/team-strength?org=npb&year=${widget.year}'))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) throw const FormatException();
        return Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
      }, refresh: refresh, maxAge: const Duration(seconds: 45));
      if (data['pending'] == true || listMapFromJson(data['teams']).isEmpty) {
        throw const FormatException();
      }
      if (mounted && request == _request) setState(() => _teams = listMapFromJson(data['teams']));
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
    ].map((value) => '${value ?? ''}'.replaceAll(RegExp(r'[\s　]'), ''));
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

  Widget _playerCard(Map<String, dynamic> row, Color color) {
    final player = Map<String, dynamic>.from(row['player'] as Map);
    final team = row['team'] as Map;
    final background = ['position_group', 'txt_position', 'position']
        .map((field) => personalStatPositionColor('${player[field] ?? ''}'))
        .whereType<Color>().firstOrNull ?? Colors.white;
    final labels = (row['labels'] as List).expand((label) => '$label'.split('・'))
        .where((label) => label.trim().isNotEmpty &&
          !RegExp(r'入団決定|支配下契約|契約金|増減').hasMatch(label)).toList();
    final confirmed = ['入団決定', '残留決定', '契約更改'].contains(row['status']);
    return Card(key: ValueKey('home-transfer-player-${player['player_key'] ?? player['source_player_id'] ?? player['name']}'),
      color: background, surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 8), elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: color.withValues(alpha: .3))),
      child: Padding(padding: const EdgeInsets.all(9), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PlayerNameLink(player: {...player, 'id_team': team['id_team']},
          child: Text('${player['name']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
        if ('${row['status'] ?? ''}'.isNotEmpty && row['status'] != '入団決定') ...[
          const SizedBox(height: 5),
          Text('${row['status']}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: confirmed ? const Color(0xFF00734B) : const Color(0xFF9A5B00))),
        ],
        if (labels.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(labels.join('・'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
        if (row['fa_rank'] is Map) ...[
          const SizedBox(height: 5),
          FaRankBadge(rank: Map<String, dynamic>.from(row['fa_rank'] as Map)),
        ],
        const SizedBox(height: 5),
        TransferInfo(row: row, teams: _teams, showDescription: false),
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
        side: BorderSide(color: color.withValues(alpha: .3))),
      child: Padding(padding: const EdgeInsets.all(9),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${change['name']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 5),
          Text(status, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
            color: ['退任', '退団', '契約終了', '契約満了'].contains(status)
              ? Colors.black54 : const Color(0xFF00734B))),
          const SizedBox(height: 5),
          Text(role.isNotEmpty ? role : previousRole,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = transferCandidates(_teams, widget.year, includeContractUpdates: true)
        .where((r) => r['reported'] == true || r['negotiating'] == true || (r['attention'] as int? ?? 0) >= 3)
        .where((r) => _showDevelopmentRecontracts || !_developmentRecontract(r))
        .where((r) => _showRetained || r['status'] != '残留決定').toList();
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
            title: const Text('残留決定を表示', style: TextStyle(fontSize: 13)),
            value: _showRetained, dense: true,
            contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            onChanged: (value) => setState(() => _showRetained = value ?? false))),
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
          return Scrollbar(controller: _horizontal, thumbVisibility: true,
            child: ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
              ...ScrollConfiguration.of(context).dragDevices, PointerDeviceKind.mouse,
            }), child: SingleChildScrollView(key: const ValueKey('home-transfer-scroll'),
              controller: _horizontal, scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 14),
              child: EqualHeightColumns(columnWidth: columnWidth, children: [
                for (final club in _clubs) Builder(builder: (context) {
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
                    final order = _playerOrder(a.$2).compareTo(_playerOrder(b.$2));
                    return order != 0 ? order : a.$1.compareTo(b.$1);
                  });
                  final orderedStaff = staff.indexed.toList()..sort((a, b) {
                    final order = _staffOrder(a.$2).compareTo(_staffOrder(b.$2));
                    return order != 0 ? order : a.$1.compareTo(b.$1);
                  });
                  return Container(key: ValueKey('home-transfer-team-${club.$1}'), width: columnWidth,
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
                }),
              ]))));
        }),
        FaRankLegend(year: widget.year),
      ]));
  }
}
