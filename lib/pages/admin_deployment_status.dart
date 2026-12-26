import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../tools/Env.dart';

/// Deployment completion time is published by the deployer, never inferred from
/// a browser build, API restart, or this page's load time.
class AdminDeploymentStatus extends StatefulWidget {
  const AdminDeploymentStatus({super.key});
  @override
  State<AdminDeploymentStatus> createState() => _AdminDeploymentStatusState();
}

class _AdminDeploymentStatusState extends State<AdminDeploymentStatus> {
  DateTime? _deployed;
  String? _commit;
  bool _loading = false;
  bool _failed = false;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final response = await http.get(
          Env.api('/deployment.json').replace(queryParameters: {
            '_t': '${DateTime.now().millisecondsSinceEpoch}',
          }),
          headers: {
            'Cache-Control': 'no-cache'
          }).timeout(const Duration(seconds: 10));
      DateTime? deployed;
      String? commit;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['deployed_at'] is String) {
          final raw = data['deployed_at'] as String;
          if (RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(raw)) {
            deployed = DateTime.tryParse(raw)?.toUtc();
          }
          final revision = '${data['commit'] ?? ''}';
          if (RegExp(r'^[0-9a-f]{40}$').hasMatch(revision)) commit = revision;
        }
      } else if (response.statusCode != 404) {
        throw const FormatException();
      }
      if (!mounted) return;
      if (deployed == null && _deployed != null) {
        setState(() => _failed = true);
        return;
      }
      setState(() {
        _deployed = deployed;
        _commit = commit;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _stamp(DateTime date) {
    final jst = date.add(const Duration(hours: 9));
    String two(int n) => '$n'.padLeft(2, '0');
    return '${jst.year}/${two(jst.month)}/${two(jst.day)} ${two(jst.hour)}:${two(jst.minute)}:${two(jst.second)}（日本時間）';
  }

  @override
  Widget build(BuildContext context) => Padding(
        key: const ValueKey('admin-deployment-status'),
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
        child: Row(children: [
          Expanded(
              child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                Text(
                    '最終デプロイ日時：${_deployed != null ? _stamp(_deployed!) : _loading ? '取得中…' : _failed ? '取得できませんでした' : '未記録'}',
                    style: const TextStyle(fontSize: 12)),
                if (_commit != null)
                  Tooltip(
                      message: 'コミット：$_commit',
                      child: Text(_commit!.substring(0, 8),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black54))),
                if (_failed && _deployed != null)
                  const Text('更新に失敗しました',
                      style: TextStyle(fontSize: 11, color: Colors.red)),
              ])),
          IconButton(
              tooltip: 'デプロイ情報を更新',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
              visualDensity: VisualDensity.compact),
        ]),
      );
}
