import 'dart:io';
import 'package:shelf/shelf.dart';

/// Run outside gameVisibility so only the final, authorized JSON is compressed.
/// Streaming avoids keeping an additional complete compressed body in memory.
Middleware preparedPageCompression() => (handler) => (request) async {
  final response = await handler(request);
  final encodings = <String,double>{};
  for (final part in (request.headers['accept-encoding'] ?? '').toLowerCase().split(',')) {
    final pieces = part.trim().split(';');
    if (pieces.first.isEmpty) continue;
    final q = pieces.skip(1).where((s) => s.trim().startsWith('q=')).firstOrNull;
    encodings[pieces.first.trim()] = q == null ? 1 : double.tryParse(q.trim().substring(2)) ?? 0;
  }
  final acceptsGzip=(encodings['gzip'] ?? encodings['*'] ?? 0)>0;
  if (request.method!='GET' || !acceptsGzip || response.statusCode!=200 ||
      !(response.headers['content-type'] ?? '').contains('application/json') ||
      response.headers.containsKey('content-encoding') || (response.contentLength ?? 1024)<1024) return response;
  return Response(response.statusCode, context:response.context,
    body:gzip.encoder.bind(response.read()), headers:{
      for (final entry in response.headers.entries) if(entry.key!='content-length') entry.key:entry.value,
      'content-encoding':'gzip',
      'vary':[if(response.headers['vary']!=null) response.headers['vary'], 'Accept-Encoding'].join(', '),
    });
};
