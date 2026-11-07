import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import '../app/PreparedPageCompression.dart';
import '../app/GameVisibility.dart';
import '../app/RequestMetrics.dart';

void main() {
  final body=jsonEncode({'regular_history':List.filled(1000,{'year':2026,'name_team':'球団','name':'選手'})});
  test('大きいJSONを圧縮し、復号後も全データと既存のVaryを保つ', () async {
    final handler=preparedPageCompression()((_)=>Response.ok(body,headers:{
      'content-type':'application/json; charset=utf-8','vary':'Authorization, Cookie','cache-control':'private, no-store'}));
    final response=await handler(Request('GET',Uri.parse('http://localhost/regular-history'),headers:{'accept-encoding':'br, gzip'}));
    final bytes=await response.read().expand((b)=>b).toList();
    expect(response.headers['content-encoding'],'gzip');
    expect(bytes.length,lessThan(utf8.encode(body).length ~/ 5));
    expect(utf8.decode(gzip.decode(bytes)),body);
    expect(response.headers['vary'],'Authorization, Cookie, Accept-Encoding');
    expect(response.headers['cache-control'],'private, no-store');
  });
  test('非対応クライアント・gzip禁止・小さい応答を圧縮しない', () async {
    for (final encoding in ['', 'gzip;q=0, *;q=1', 'br']) {
      final handler=preparedPageCompression()((_)=>Response.ok(body,headers:{'content-type':'application/json'}));
      final response=await handler(Request('GET',Uri.parse('http://localhost/records'),headers:{'accept-encoding':encoding}));
      expect(response.headers['content-encoding'],isNull);
      expect(await response.readAsString(),body);
    }
    final handler=preparedPageCompression()((_)=>Response.ok('{}',headers:{'content-type':'application/json'}));
    final response=await handler(Request('GET',Uri.parse('http://localhost/home'),headers:{'accept-encoding':'gzip'}));
    expect(response.headers['content-encoding'],isNull);
  });
  test('応答メトリクスは圧縮後に実際に転送するバイト数を記録する', () async {
    Map<String,Object>? measured;
    final handler=RequestMetrics.middleware()(preparedPageCompression()((request) {
      RequestMetrics.of(request)!.onComplete((result)async {measured=result;});
      return Response.ok(body,headers:{'content-type':'application/json'});
    }));
    final response=await handler(Request('GET',Uri.parse('http://localhost/records'),headers:{'accept-encoding':'gzip'}));
    final bytes=await response.read().expand((b)=>b).toList();
    expect(measured!['response_bytes'],bytes.length);
  });
  test('圧縮前に閲覧権限を反映し、共有ビューの予想情報をゲストに漏らさない', () async {
    final raw=jsonEncode({'predict_team':[{'username':'private'}],'padding':'x'*2000});
    final handler=preparedPageCompression()(gameVisibility((_)async=>null)((_)=>Response.ok(raw,headers:{'content-type':'application/json'})));
    final response=await handler(Request('GET',Uri.parse('http://localhost/predictions'),headers:{'accept-encoding':'gzip'}));
    final bytes=await response.read().expand((b)=>b).toList();
    final data=jsonDecode(utf8.decode(gzip.decode(bytes)));
    expect(data.containsKey('predict_team'),false);
    expect(response.headers['vary'],contains('Authorization'));
    expect(response.headers['vary'],contains('Accept-Encoding'));
  });
}
