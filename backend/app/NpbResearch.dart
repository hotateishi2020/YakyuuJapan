import 'dart:convert';
import 'package:http/http.dart' as http;
import 'NpbResearchPolicy.dart';

/// Direct, allowlisted source retrieval; no automated research service.
class NpbResearch {
  static Future<String> source(http.Client client, String url) async {
    var uri = Uri.parse(url);
    for (var redirects = 0; redirects < 4; redirects++) {
      if (!researchSource(uri.toString())) {
        throw const FormatException('Source domain rejected');
      }
      final response = await client
          .send(http.Request('GET', uri)..followRedirects = false)
          .timeout(const Duration(seconds: 25));
      if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
        await response.stream.drain<void>();
        final next = response.headers['location'];
        if (next == null) throw const FormatException('Missing redirect');
        uri = uri.resolve(next);
        continue;
      }
      if (response.statusCode != 200) {
        await response.stream.drain<void>();
        throw StateError('Source HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 25))) {
        bytes.addAll(chunk);
        if (bytes.length > 3000000) {
          throw const FormatException('Source too large');
        }
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
    throw const FormatException('Too many redirects');
  }

}
