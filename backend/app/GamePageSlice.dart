/// Date navigation within a prepared window needs no new DB query or build.
Map<String,dynamic>? sliceGamePage(Map<String,dynamic> page,String from,String to) {
  if (page['pending']==true || page['from'] is! String || page['to'] is! String ||
      '${page['from']}'.compareTo(from)>0 || '${page['to']}'.compareTo(to)<0) return null;
  return {...page,'from':from,'to':to,'games':[
    for (final game in (page['games'] as List? ?? []).whereType<Map>())
      if (_day(game['date_game']).compareTo(from)>=0 && _day(game['date_game']).compareTo(to)<=0) game,
  ]};
}
String _day(Object? value) {
  final text='${value ?? ''}';
  return text.length>=10 ? text.substring(0,10) : '';
}
