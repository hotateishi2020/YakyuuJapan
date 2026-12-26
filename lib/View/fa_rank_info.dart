import 'package:flutter/material.dart';
import '../logic/fa_rank.dart';

class FaRankBadge extends StatelessWidget {
  const FaRankBadge({super.key, required this.rank});
  final Map<String, dynamic> rank;

  @override
  Widget build(BuildContext context) {
    final grade = '${rank['rank'] ?? ''}';
    final color = switch (grade) {
      'A' => const Color(0xFF994500),
      'B' => const Color(0xFF2856A0),
      'C' => const Color(0xFF13704F),
      _ => Colors.blueGrey,
    };
    return Wrap(spacing: 4, runSpacing: 3, children: [
      Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: .09),
          border: Border.all(color: color.withValues(alpha: .4)), borderRadius: BorderRadius.circular(4)),
        child: Text(grade.isEmpty ? 'ランク未確認' : '$gradeランク',
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold))),
      if (rank['age_exempt'] == true)
        const Text('35歳以上・補償なし', style: TextStyle(fontSize: 11, color: Color(0xFF13704F))),
    ]);
  }
}

class FaRankLegend extends StatelessWidget {
  const FaRankLegend({super.key, required this.year, this.showSalaryNote = true});
  final int year;
  final bool showSalaryNote;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('fa-rank-legend'),
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (showSalaryNote) const Text('表示している金額は、報道に基づく推定額です。',
        style: TextStyle(fontSize: 11, color: Colors.black87)),
      const SizedBox(height: 8),
      Text('FAランクと補償（$year年オフ）', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
      const SizedBox(height: 4),
      for (final note in faCompensationNotes(year))
        Padding(padding: const EdgeInsets.only(bottom: 3),
          child: Text(note, style: const TextStyle(fontSize: 11, color: Colors.black87))),
    ]),
  );
}
