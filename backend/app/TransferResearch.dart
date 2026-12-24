import 'dart:convert';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:postgres/postgres.dart';
import 'NpbResearchPolicy.dart' show researchDomains, researchTeams, researchJst, researchDate;
import 'StrengthUsage.dart';
import 'TransferSalary.dart';

const transferResearchInterval = Duration(hours: 3);
const transferMediaDomains = ['nikkansports.com', 'sponichi.co.jp', 'hochi.news', 'sanspo.com', 'daily.co.jp', 'sports.yahoo.co.jp', 'news.livedoor.com', 'chunichi.co.jp', 'sportsbull.jp'];
const transferStates = ['rumored', 'considering', 'intent', 'declared', 'confirmed', 'retained', 'renewed'];

DateTime transferResearchSlot(DateTime now) {
  final utc = now.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day, (utc.hour ~/ 3) * 3);
}

bool transferSource(String value, {bool officialOnly = false}) {
  final u = Uri.tryParse(value);
  final domains = [...researchDomains, if (!officialOnly) ...transferMediaDomains];
  return u != null && u.scheme == 'https' && u.userInfo.isEmpty && (!u.hasPort || u.port == 443) && domains.any((d) => u.host == d || u.host.endsWith('.$d'));
}

Map<String, dynamic> transferResearchSchema() {
  final fields = <String, dynamic>{
    'name': {'type': 'string'},
    'team': {'type': 'string', 'enum': researchTeams},
    'destination': {'type': 'string'},
    'previous_team': {'type': 'string'},
    'season': {'type': 'integer'},
    'date': {'type': 'string'},
    'contract_year': {
      'type': ['integer', 'null']
    },
    'salary_yen': {
      'type': ['integer', 'null']
    },
    'previous_salary_yen': {
      'type': ['integer', 'null']
    },
    'state': {'type': 'string', 'enum': transferStates},
    'type': {
      'type': 'string',
      'enum': ['domestic', 'international', 'fa', 'posting', 'trade', 'cash_trade', 'foreign_signing', 'contract']
    },
    'source_kind': {
      'type': 'string',
      'enum': ['official', 'news']
    },
    for (final key in ['source_url', 'source_label', 'detail', 'evidence']) key: {'type': 'string'},
  };
  return {
    'type': 'object',
    'additionalProperties': false,
    'required': ['events'],
    'properties': {
      'events': {
        'type': 'array',
        'items': {
          'type': 'object',
          'additionalProperties': false,
          'required': fields.keys.toList(),
          'properties': fields,
        }
      }
    }
  };
}

/// Each accepted state must be grounded in the fetched article, never merely a
/// search snippet. Speculation cannot change the roster or become a declaration.
String? validateTransferNews(Map<String, dynamic> e, DateTime now, String source) {
  if (!transferStates.contains(e['state']) || !researchTeams.contains(e['team'])) return 'invalid_state_or_team';
  final date = DateTime.tryParse('${e['date']}');
  final today = DateTime.parse(researchDate(researchJst(now)));
  if (date == null || researchDate(date) != e['date'] || date.isAfter(today) || usageInt(e['season']) != date.year || date.isBefore(today.subtract(const Duration(days: 120)))) {
    return 'invalid_date';
  }
  final official = transferSource('${e['source_url']}', officialOnly: true);
  if (!transferSource('${e['source_url']}') || e['source_kind'] == 'official' && !official) return 'untrusted_source';
  final doc = html.parse(source);
  for (final node in doc.querySelectorAll('script,style,nav,footer')) {
    node.remove();
  }
  String compact(String s) => s.replaceAll(RegExp(r'\s'), '').replaceAll('髙', '高');
  final text = compact(doc.body?.text ?? '');
  final evidence = compact('${e['evidence'] ?? ''}');
  final name = compact('${e['name'] ?? ''}');
  if (name.length < 2 || evidence.length < 10 || !text.contains(evidence) || !evidence.contains(name) || !text.contains(compact('${e['team']}'))) {
    return 'evidence_not_found';
  }
  final dates = [researchDate(date), '${date.year}/${date.month}/${date.day}', '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}', '${date.year}年${date.month}月${date.day}日', '${date.year}.${date.month}.${date.day}'];
  if (!dates.any(text.contains)) return 'date_not_supported';
  final contractYear = e['contract_year'];
  if (contractYear != null) {
    if (contractYear is! int || ![date.year, date.year + 1].contains(contractYear)) return 'invalid_contract_year';
    final supported = evidence.contains('$contractYear') || contractYear == date.year + 1 && RegExp(r'来季|来シーズン|来年|次季|nextseason|nextyear', caseSensitive: false).hasMatch(evidence);
    if (!supported) return 'contract_year_not_supported';
  }
  final salaryError = validateTransferSalary(e, evidence);
  if (salaryError != null) return salaryError;
  final uncertain = RegExp(r'検討|熟考|意向|方針|可能性|見込み|なら|した場合|しない|せず|していない|未申請|否定|予想|観測');
  if (e['state'] == 'confirmed') {
    if (!official || uncertain.hasMatch(evidence) || evidence.contains('未定') || !RegExp(r'獲得|入団|契約|トレード').hasMatch(evidence)) return 'confirmation_not_supported';
    if (!researchTeams.contains(e['destination']) || !text.contains(compact('${e['destination']}'))) return 'destination_not_supported';
  }
  if (e['state'] == 'declared' && (uncertain.hasMatch(evidence) || !RegExp(r'FA宣言|ＦＡ宣言|権利.{0,8}行使.{0,8}(表明|発表|申請|通知)|行使することを(表明|発表)').hasMatch(evidence))) {
    return 'declaration_not_supported';
  }
  if (e['state'] == 'retained' && (RegExp(r'検討|熟考|可能性|見込み|未定|意向|方針|方向|予定|残留しない|残留しなかった|残留しません|残留せず|残留を否定|残留が否定|残留を断念').hasMatch(evidence) || !RegExp(r'残留|行使しない|宣言せず').hasMatch(evidence))) {
    return 'retention_not_supported';
  }
  if (e['state'] == 'renewed') {
    final unfinished = RegExp(r'検討|熟考|可能性|見込み|未定|意向|方針|予定|保留|決裂|難航|未合意|合意していない|合意しない|合意しなかった|合意しません|合意せず|合意に至ら|サインしな|サインしません|サインせず|サインを見送|更改していない|更新していない|契約しない|契約せず|再契約しない|再契約せず|否定');
    final agreement = RegExp(r'(契約更改|契約更新|再契約|複数年契約|単年契約).{0,28}(合意|サイン|締結|結ん|終え)|(契約を|契約に).{0,12}(サイン|合意|更新した|更新しました|更改した|更改しました|締結|結ん)|(サイン|合意).{0,18}(契約更改|契約更新|再契約)');
    if (unfinished.hasMatch(evidence) || !agreement.hasMatch(evidence)) return 'renewal_not_supported';
    if ('${e['destination'] ?? ''}'.isNotEmpty && e['destination'] != e['team']) return 'renewal_team_mismatch';
  }
  return null;
}

class TransferResearch {
  static Future<void> ensure(Connection c) async {
    await c.execute('''CREATE TABLE IF NOT EXISTS t_transfer_news_run (
      slot timestamptz PRIMARY KEY,status text NOT NULL,started_at timestamptz NOT NULL DEFAULT now(),
      finished_at timestamptz,response_id text,usage jsonb,accepted integer,error text)''');
    await c.execute('''CREATE TABLE IF NOT EXISTS t_transfer_news_event (
      event_key text PRIMARY KEY,season integer NOT NULL,slot timestamptz NOT NULL REFERENCES t_transfer_news_run(slot),
      payload jsonb NOT NULL,validation text NOT NULL,created_at timestamptz NOT NULL DEFAULT now())''');
  }

  static Future<String> source(http.Client client, String url) async {
    var uri = Uri.parse(url);
    for (var i = 0; i < 4; i++) {
      if (!transferSource(uri.toString())) throw const FormatException('Source rejected');
      final r = await client.send(http.Request('GET', uri)..followRedirects = false).timeout(const Duration(seconds: 25));
      if ([301, 302, 303, 307, 308].contains(r.statusCode)) {
        await r.stream.drain<void>();
        if (r.headers['location'] == null) throw const FormatException('Redirect missing');
        uri = uri.resolve(r.headers['location']!);
        continue;
      }
      if (r.statusCode != 200) {
        await r.stream.drain<void>();
        throw StateError('Source HTTP ${r.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in r.stream.timeout(const Duration(seconds: 25))) {
        bytes.addAll(chunk);
        if (bytes.length > 3000000) throw const FormatException('Source too large');
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
    throw const FormatException('Redirect limit');
  }

}
