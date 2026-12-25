import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../tools/Postgres.dart';
import 'JapanClock.dart';
import 'NpbResearchPolicy.dart' show researchTeams;
import 'OrgLeague.dart';
import 'PageSnapshot.dart';
import 'StrengthUsage.dart';
import 'TransferResearch.dart';
import 'TeamStrength.dart';

bool transferWorkerAuthorized(String? authorization, String token) {
  if (token.length < 32 || authorization == null) return false;
  final expected = sha256.convert(utf8.encode('Bearer $token')).bytes;
  final actual = sha256.convert(utf8.encode(authorization)).bytes;
  var difference = 0;
  for (var i = 0; i < expected.length; i++) {
    difference |= expected[i] ^ actual[i];
  }
  return difference == 0;
}

/// Research happens in Codex; direct article retrieval only verifies its evidence.
Future<
        ({
          List<Map<String, dynamic>> accepted,
          List<Map<String, dynamic>> rejected
        })>
    verifyTransferResearch(List<Map<String, dynamic>> events, DateTime now,
        Future<String> Function(String) readSource) async {
  if (events.length > 60) throw const FormatException('Too many events');
  final accepted = <Map<String, dynamic>>[],
      rejected = <Map<String, dynamic>>[];
  final sources = <String, String>{};
  for (final e in events) {
    String? error;
    try {
      final url = '${e['source_url']}';
      if (!transferSource(url)) {
        error = 'untrusted_source';
      } else {
        final source = sources[url] ??= await readSource(url);
        error = validateTransferNews(e, now, source);
      }
    } catch (_) {
      error = 'source_unavailable';
    }
    if (error == null) {
      accepted.add(e);
    } else {
      rejected.add({'name': e['name'], 'reason': error});
    }
  }
  return (accepted: accepted, rejected: rejected);
}

void registerTransferResearchRoutes(Router app,
    {required void Function() onUpdated}) {
  String token() => Platform.environment['TRANSFER_RESEARCH_TOKEN'] ?? '';
  Response json(Object data, [int status = 200]) =>
      Response(status, body: jsonEncode(data), headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store'
      });
  app.get('/internal/transfer-research/context', (Request request) async {
    if (!transferWorkerAuthorized(request.headers['authorization'], token()))
      return Response.forbidden('Forbidden');
    final now = JapanClock.now();
    return Postgres.withConnection((conn) async {
      await TransferResearch.ensure(conn);
      final data = await TeamStrength.read(conn, org: 'npb', year: now.year);
      final candidates = <Map<String, dynamic>>[];
      for (final team in usageMaps(data['teams'])) {
        for (final p in [
          ...usageMaps(team['roster']),
          ...usageMaps(team['transfer_news_candidates'])
        ]) {
          if (p['departure_confirmed'] == true || p['new_arrival'] == true ||
              ['retained', 'renewed'].contains(usageMap(p['contract_update'])['state']) ||
              ['FA残留', '残留決定', '契約更改'].contains(p['move_status'])) continue;
          if (usageMaps(p['transfer_reports']).isEmpty &&
              p['move_status'] == null &&
              usageInt(p['contract_end_year']) != now.year &&
              usageInt(p['fa_rights_year']) != now.year) continue;
          candidates.add({
            'team': team['name_team'],
            'name': p['name'],
            'known_status': p['move_status'],
            'as_of': p['status_as_of']
          });
        }
      }
      return json({
        'date': now.toIso8601String().substring(0, 10),
        'season': now.year,
        'teams': researchTeams,
        'candidates': candidates,
        'schema': transferResearchSchema()
      });
    });
  });
  app.post('/internal/transfer-research/ingest', (Request request) async {
    if (!transferWorkerAuthorized(request.headers['authorization'], token()))
      return Response.forbidden('Forbidden');
    final bytes = <int>[];
    await for (final chunk in request.read()) {
      bytes.addAll(chunk);
      if (bytes.length > 500000) return json({'error': 'body_too_large'}, 413);
    }
    Map<String, dynamic> input;
    try {
      input = Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    } catch (_) {
      return json({'error': 'invalid_json'}, 400);
    }
    if (input['events'] is! List ||
        (input['events'] as List).length > 60 ||
        (input['events'] as List).any((e) => e is! Map))
      return json({'error': 'invalid_events'}, 400);
    final now = DateTime.now().toUtc();
    final year = JapanClock.now().year;
    final events = usageMaps(input['events']);
    if (events.any((e) => usageInt(e['season']) != year))
      return json({'error': 'invalid_season'}, 400);
    final client = http.Client();
    try {
      final result = await verifyTransferResearch(
          events, now, (url) => TransferResearch.source(client, url));
      final saved = await Postgres.withConnection((conn) async {
        await TransferResearch.ensure(conn);
        final count = await conn.runTx((tx) async {
          await tx.execute('SELECT pg_advisory_xact_lock(735842,\$1)',
              parameters: [year]);
          await tx.execute(
              "INSERT INTO t_transfer_news_run(slot,status,accepted,finished_at) VALUES(\$1,'completed',\$2,now())",
              parameters: [now, result.accepted.length]);
          var inserted = 0;
          for (final e in result.accepted) {
            final key = sha256
                .convert(utf8.encode(jsonEncode([
                  e['season'],
                  e['name'],
                  e['team'],
                  e['destination'],
                  e['state'],
                  e['date'],
                  e['source_url'],
                  e['contract_year'],
                  e['salary_yen'],
                  e['previous_salary_yen']
                ])))
                .toString();
            final rows = await tx.execute(
                "INSERT INTO t_transfer_news_event(event_key,season,slot,payload,validation) VALUES(\$1,\$2,\$3,\$4::jsonb,'accepted') ON CONFLICT(event_key) DO NOTHING RETURNING event_key",
                parameters: [key, year, now, jsonEncode(e)]);
            inserted += rows.length;
          }
          return inserted;
        });
        // Rebuild even on a retry: the ledger may have committed before a previous mirror failure.
        if (result.accepted.isNotEmpty) {
          await PageSnapshot.refresh(conn,
              kind: 'strength',
              org: OrgKind.npb,
              year: year,
              waitForLock: true);
          onUpdated();
        }
        return count;
      });
      return json({
        'accepted': result.accepted.length,
        'inserted': saved,
        'rejected': result.rejected
      });
    } finally {
      client.close();
    }
  });
}
