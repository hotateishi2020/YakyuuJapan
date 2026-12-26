/// Announced NPB preseason periods. Never infer dates for an unannounced year.
const npbPreseasonEvents = <Map<String, dynamic>>[
  {
    'title_event': 'オープン戦（NPB）', 'calendar_code': 'npb_preseason',
    'date_from_temp': '2027-02-20', 'date_to': '2027-03-21',
    'event_category': 'NPB', 'event_category_color_back': 'navy',
    'event_category_color_font': 'white',
    'source_url': 'https://npb.jp/news/detail/20261218_01.html',
    'detail': 'NPBが2026年12月18日に発表した春季非公式試合の日程。',
  },
];

List<Map<String, dynamic>> withPreseasonEvents(List<Map<String, dynamic>> events,
    int year, {bool includeNextSeason = false}) {
  final result = [for (final event in events) {...event}];
  for (final event in npbPreseasonEvents) {
    final start = DateTime.parse(event['date_from_temp'] as String);
    if (start.year != year && !(includeNextSeason && start.year == year + 1)) continue;
    final exists = result.any((e) {
      final existingDate = DateTime.tryParse('${e['date_from_temp'] ?? ''}'.replaceFirst(' ', 'T'));
      return existingDate?.year == start.year &&
        (e['calendar_code'] == 'npb_preseason' ||
          '${e['title_event'] ?? ''}'.contains('オープン戦') &&
          '${e['event_category'] ?? ''}'.toLowerCase() != 'mlb');
    });
    if (!exists) result.add({...event});
  }
  return result;
}
