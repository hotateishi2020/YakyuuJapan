import 'dart:convert';
import 'dart:io';

/// Local mirrors of published views. Workers normally publish these files;
/// local development also fills missing mirrors when reading a page.
class PreparedPageStore {
  PreparedPageStore([String? directory])
      : root = Directory(directory ??
            Platform.environment['PAGE_SNAPSHOT_DIR'] ??
            '.dart_tool/page-snapshots-v1');
  final Directory root;
  static const sections = {
    'timeline': [
      'org',
      'year',
      'standings',
      'timeline',
      'championship_summary'
    ],
    'record_titles': ['org', 'year', 'titles'],
    'titles': [
      'org',
      'year',
      'season_awards',
      'season_award_supplement',
      'titles',
      'minor_title_leaders',
      'standings',
      'season'
    ],
  };

  File _file(String kind, String org, int year, String? section) {
    final key = '$kind-$org-$year-${section ?? 'all'}';
    if (!RegExp(r'^[a-z][a-z0-9_]*-(npb|mlb)-\d{4}-[a-z_]+$').hasMatch(key))
      throw ArgumentError('Invalid page key');
    return File('${root.path}/$key.json');
  }

  Future<Map<String, dynamic>?> read(
      String kind, String org, int year, String? section) async {
    try {
      final file = _file(kind, org, year, section);
      if (!await file.exists()) return null;
      final value = jsonDecode(await file.readAsString());
      if (value is! Map ||
          value['version'] != 1 ||
          value['payload'] is! Map ||
          value['updated_at'] is! String) return null;
      return {
        ...Map<String, dynamic>.from(value['payload'] as Map),
        'updated_at': value['updated_at']
      };
    } catch (_) {
      return null;
    }
  }

  Future<bool> cachedRecently(
      String kind, String org, int year, String? section, Duration age) async {
    try {
      final modified = await _file(kind, org, year, section).lastModified();
      return DateTime.now().difference(modified) < age;
    } catch (_) {
      return false;
    }
  }

  Future<bool> needsMirror(
      String kind, String org, int year, String updatedAt) async {
    try {
      final file = _file(kind, org, year, null);
      if (!await file.exists()) return true;
      final stamp = File('${file.path}.updated');
      return !await stamp.exists() || (await stamp.readAsString()) != updatedAt;
    } catch (_) {
      return true;
    }
  }

  Future<String?> revision(String kind, String org, int year) async {
    try {
      final stamp = File('${_file(kind, org, year, null).path}.updated');
      return await stamp.exists() ? await stamp.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _atomic(File target, String contents) async {
    await root.create(recursive: true);
    final temp = File(
        '${target.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await temp.writeAsString(contents, flush: true);
      await temp.rename(target.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> publish(String kind, String org, int year,
      Map<String, dynamic> data, String updatedAt) async {
    Future<void> save(Map<String, dynamic> payload, String? section) => _atomic(
        _file(kind, org, year, section),
        jsonEncode(
            {'version': 1, 'updated_at': updatedAt, 'payload': payload}));
    if (kind == 'records') {
      for (final section in sections.entries) {
        await save({
          for (final field in section.value)
            field: section.key == 'titles' &&
                    ['titles', 'standings'].contains(field)
                ? (data[field] as List? ?? [])
                    .where((r) => r is Map && r['year'] == year)
                    .toList()
                : data[field]
        }, section.key);
      }
    }
    await save(data, null);
    await _atomic(
        File('${_file(kind, org, year, null).path}.updated'), updatedAt);
  }
}
