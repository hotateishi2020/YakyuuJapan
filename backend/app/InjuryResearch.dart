import 'dart:convert';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'NpbResearchPolicy.dart';

const injuryDomains = [
  'npb.jp', 'giants.jp', 'hanshintigers.jp', 'dragons.jp', 'baystars.co.jp',
  'yakult-swallows.co.jp', 'carp.co.jp', 'softbankhawks.co.jp', 'seibulions.jp',
  'rakuteneagles.jp', 'buffaloes.co.jp', 'fighters.co.jp', 'marines.co.jp',
  'nikkansports.com', 'sponichi.co.jp', 'hochi.news', 'sanspo.com',
  'daily.co.jp', 'full-count.jp', 'baseballking.jp',
];
bool injurySource(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && uri.userInfo.isEmpty &&
      (!uri.hasPort || uri.port == 443) && injuryDomains.any((d) => uri.host == d || uri.host.endsWith('.$d'));
}

class InjuryResearch {
  static bool validate(Map<String, dynamic> p, String body, DateTime now) {
    final date = DateTime.tryParse('${p['source_as_of']}');
    final evidence = '${p['evidence'] ?? ''}';
    String compact(String value) => value.replaceAll(RegExp(r'\s+'), '').replaceAll('髙', '高');
    return injurySource('${p['source_url']}') && researchTeams.contains(p['team']) &&
        ['injured','recovered'].contains(p['status']) && p['estimated'] is bool &&
        ['name','injury','injured_at','return_at','source_as_of'].every((k) => p[k] is String && (p[k] as String).isNotEmpty) &&
        RegExp(p['status'] == 'recovered' ? '復帰|復活|出場|登板' : '痛|故障|負傷|離脱|手術|骨折|捻挫|損傷|炎|張り|リハビリ|けが|怪我|違和感|治療').hasMatch(evidence) && date != null && !date.isAfter(now) &&
        now.difference(date).inDays <= 730 && evidence.length >= 8 && evidence.length <= 200 &&
        compact(evidence).contains(compact('${p['name']}')) &&
        compact(html.parse(body).body?.text ?? '').contains(compact(evidence));
  }

  static Future<String> source(http.Client client, String url) async {
    var uri = Uri.parse(url);
    for (var i = 0; i < 4; i++) {
      if (!injurySource('$uri')) throw const FormatException('怪我人調査の対象外サイト');
      final response = await client.send(http.Request('GET', uri)..followRedirects = false)
          .timeout(const Duration(seconds: 20));
      if ([301,302,303,307,308].contains(response.statusCode)) {
        await response.stream.drain<void>();
        final location = response.headers['location'];
        if (location == null) break;
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {await response.stream.drain<void>(); throw StateError('記事取得失敗');}
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > 3000000) throw const FormatException('記事サイズ超過');
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
    throw const FormatException('記事リダイレクト失敗');
  }
}
