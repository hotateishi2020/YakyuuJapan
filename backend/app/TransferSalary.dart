/// Accept annual yen amounts only when the verified quotation identifies them
/// as annual pay. A contract total or signing bonus cannot populate rankings.
int? _money(String text) {
  text = text.replaceAll(',', '');
  final oku = RegExp(r'([0-9.]+)億').firstMatch(text);
  final man = RegExp(r'([0-9.]+)万').firstMatch(text);
  if (oku == null && man == null) return int.tryParse(text.replaceAll('円', ''));
  return (((num.tryParse(oku?[1] ?? '0') ?? 0) * 100000000) + ((num.tryParse(man?[1] ?? '0') ?? 0) * 10000)).round();
}

String? validateTransferSalary(Map<String, dynamic> event, String evidence) {
  final salary = event['salary_yen'], before = event['previous_salary_yen'];
  if (salary == null && before == null) return null;
  if (!['renewed', 'retained', 'confirmed'].contains(event['state']) || event['contract_year'] is! int || salary is! int || salary <= 0 || before != null && (before is! int || before <= 0)) {
    return 'invalid_annual_salary';
  }
  final text = evidence.replaceAllMapped(RegExp(r'[０-９]'), (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0)).replaceAll(RegExp(r'[\s,，]'), '');
  const amount = r'(?:\d+(?:\.\d+)?億(?:\d+(?:\.\d+)?万)?|\d+(?:\.\d+)?万|\d+)円';
  // The new amount must be explicitly labelled as annual salary, or follow
  // an explicitly reported increase/decrease in a completed renewal.
  final current = <int>{
    for (final match in RegExp('年俸(?:は|が|を|の|で|:|：)?(?:推定)?($amount)').allMatches(text))
      if (!RegExp(r'(?:今季|昨季|前年|前年度)(?:の)?(?:推定)?$').hasMatch(text.substring(match.start > 12 ? match.start - 12 : 0, match.start)))
        if (_money(match[1]!) case final int value) value,
    for (final match in RegExp('$amount(?:増|減)(?:額)?(?:の|で)(?:推定)?(?:年俸)?($amount)').allMatches(text))
      if (_money(match[1]!) case final int value) value,
  };
  if (current.length != 1 || !current.contains(salary)) return 'annual_salary_not_supported';
  if (before != null) {
    final previous = <int>{
      for (final match in RegExp('(?:今季|昨季|前年|前年度)(?:の)?(?:推定)?年俸(?:は|が|の)?(?:推定)?($amount)').allMatches(text))
        if (_money(match[1]!) case final int value) value,
    };
    // A stated change supports the prior amount by exact arithmetic.
    for (final match in RegExp('($amount)(増|減)(?:額)?(?:の|で)(?:推定)?(?:年俸)?($amount)').allMatches(text)) {
      final change = _money(match[1]!), next = _money(match[3]!);
      if (change != null && next == salary) previous.add(match[2] == '増' ? salary - change : salary + change);
    }
    if (!previous.contains(before)) return 'previous_salary_not_supported';
  }
  return null;
}
