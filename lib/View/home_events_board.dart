import 'package:flutter/material.dart';
import '../logic/calendar_event_visibility.dart';

/// HOME's compact event feed. The full calendar is created only on request.
class HomeEventsBoard extends StatelessWidget {
  const HomeEventsBoard({super.key, required this.events, required this.onCalendar,
    this.loading = false});
  final List<Map<String, dynamic>> events;
  final VoidCallback onCalendar;
  final bool loading;

  DateTime? _date(Object? value) => DateTime.tryParse('${value ?? ''}'.replaceFirst(' ', 'T'));
  String _format(DateTime date) {
    const weekdays = ['月', '火', '水', '木', '金', '土', '日'];
    final day = '${date.year}/${date.month}/${date.day}（${weekdays[date.weekday - 1]}）';
    return date.hour == 0 && date.minute == 0 ? day
      : '$day ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
  String _when(Map<String, dynamic> event) {
    final timing = '${event['txt_timing'] ?? ''}'.trim();
    if (timing.isNotEmpty) return timing;
    final start = _date(event['date_from_temp']);
    final end = _date(event['date_to']);
    if (start == null) return '日時未定';
    final range = end != null && end.isAfter(start);
    return range ? '${_format(start)} 〜 ${_format(end)}' : _format(start);
  }

  @override
  Widget build(BuildContext context) {
    final unique = <String, Map<String, dynamic>>{};
    for (final event in events.where(calendarEventVisible)) {
      unique['${event['title_event']}|${event['date_from_temp']}|${event['date_to']}|${event['event_category']}'] = event;
    }
    final rows = unique.values.toList()..sort((a, b) {
      final startA = _date(a['date_from_temp']);
      final startB = _date(b['date_from_temp']);
      if (startA == null) return startB == null ? 0 : 1;
      if (startB == null) return -1;
      return startA.compareTo(startB);
    });
    return Container(
      key: const ValueKey('home-events'),
      height: 200, clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white,
        border: Border.all(color: Colors.black45), borderRadius: BorderRadius.circular(4)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ColoredBox(color: Colors.black, child: Padding(
          padding: const EdgeInsets.only(left: 8, right: 4), child: Row(children: [
            const Expanded(child: Text('イベント日程', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            TextButton.icon(key: const ValueKey('home-open-calendar'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: onCalendar, icon: const Icon(Icons.calendar_month, size: 18),
              label: const Text('カレンダー')),
          ]))),
        Expanded(child: loading && rows.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : rows.isEmpty ? const Center(child: Text('登録されているイベントはありません。'))
          : ListView.separated(
              primary: false, padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final event = rows[index];
                return Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                  child: LayoutBuilder(builder: (context, constraints) {
                    final title = Text('${event['title_event'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600));
                    final date = Text(_when(event), style: const TextStyle(fontSize: 12));
                    if (constraints.maxWidth < 700) {
                      return Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [date, const SizedBox(height: 4), title]);
                    }
                    return Row(crossAxisAlignment: CrossAxisAlignment.start,
                      children: [SizedBox(width: 360, child: date), const SizedBox(width: 16),
                        Expanded(child: title)]);
                  }));
              })),
      ]));
  }
}
