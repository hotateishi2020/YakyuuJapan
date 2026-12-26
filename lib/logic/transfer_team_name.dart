/// Registration annotations are sometimes imported into the former-team field.
/// Strip only those annotations, preserving actual NPB/MLB/independent team names.
String transferTeamName(String value) => value
    .replaceAll(RegExp(r'[（(]?\s*(?:→|⇒)?\s*(?:再支配下|支配下|育成)?(?:再)?契約\s*[）)]?'), '')
    .replaceAll(RegExp(r'^[\s　→⇒]+|[\s　→⇒]+$'), '')
    .replaceAll(RegExp(r'[（(]\s*[）)]'), '')
    .trim();

String transferFormerTeamName(Map<String, dynamic> player) {
  final raw = player['previous_team'];
  final former = raw is Map ? raw : const {};
  return transferTeamName('${former['name'] ?? player['previous_team_name'] ?? (raw is String ? raw : '')}');
}
