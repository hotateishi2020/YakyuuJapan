import 'dart:convert';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import '../app/PageSnapshot.dart';
import '../app/OrgLeague.dart';

class ViewDb implements Connection {
  final queries=<String>[];
  Map<String,dynamic>? saved;
  bool locked=true;
  @override
  dynamic noSuchMethod(Invocation call) {
    final sql='${call.positionalArguments.first}';
    queries.add(sql);
    final parameters=call.namedArguments[#parameters] as List?;
    var values=<List<Object?>>[];
    if (sql.contains('pg_try_advisory_lock')) values=[[locked]];
    else if (sql.contains('to_regclass')) values=[[false]];
    else if (sql.contains('SELECT payload,updated_at')) {
      if (saved!=null) values=[[saved,'2026-12-26']];
    } else if (sql.contains('INSERT INTO t_page_snapshot')) {
      saved=Map<String,dynamic>.from(jsonDecode(parameters![3] as String) as Map);
      values=[['2026-12-26']];
    }
    final schema=ResultSchema([]);
    return Future.value(Result(schema:schema,affectedRows:values.length,
      rows:[for(final v in values) ResultRow(schema:schema,values:v)]));
  }
}
void main() {
  setUp(() { PageSnapshot.localStore=null; PageSnapshot.localReadThrough=false; });
  test('翌年の日程ビューがなくても既存データから補完して初回要求に返す', () async {
    final db=ViewDb();
    final data=await PageSnapshot.read(db,kind:'schedule',org:OrgKind.npb,year:2027);
    expect(data['pending'],isNot(true));
    expect(data['year'],2027);
    expect(data['games'],isEmpty);
    expect(db.saved, isNotNull);
    expect(db.queries.where((q)=>q.contains('INSERT INTO t_page_snapshot')),hasLength(1));
    final count=db.queries.length;
    await PageSnapshot.read(db,kind:'schedule',org:OrgKind.npb,year:2027);
    expect(db.queries.length,count+1);
  });
  test('日付が変わったHOMEを今日のデータに更新する', () async {
    final db=ViewDb()..saved={'today':'1900-01-01','heroes':['old']};
    final data=await PageSnapshot.read(db,kind:'home',org:OrgKind.npb,year:2026);
    expect(data['today'],DateTime.now().toUtc().add(const Duration(hours:9)).toIso8601String().substring(0,10));
    expect(data['heroes'],isEmpty);
    expect(data['pending'],isNot(true));
  });
  test('別プロセスで作成中なら再帰や重複集計をせず準備中を返す', () async {
    final db=ViewDb()..locked=false;
    final data=await PageSnapshot.read(db,kind:'schedule',org:OrgKind.mlb,year:2027);
    expect(data['pending'],true);
    expect(db.queries.where((q)=>q.contains('pg_try_advisory_lock')),hasLength(1));
    expect(db.queries.where((q)=>q.contains('INSERT INTO')),isEmpty);
  });
}
