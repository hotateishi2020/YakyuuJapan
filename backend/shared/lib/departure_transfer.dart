/// A departure alone (or a posting application) does not confirm a transfer.
/// Old roster snapshots may store the destination only inside the reason.
String? confirmedDepartureDestination(Map<String, dynamic> player) {
  if (player['departure_confirmed'] != true) return null;
  final reason = '${player['departure_reason'] ?? ''}';
  if (RegExp(r'交渉中|検討|可能性|見込み|未定|申請|手続き|希望|目指').hasMatch(reason)) {
    return null;
  }
  final destination = '${player['destination_team_name'] ?? ''}'.trim();
  if (destination.isNotEmpty) return destination;
  final match = RegExp(r'[（(]\s*(?:MLB|メジャー)\s*[・：:]\s*([^）)]+)[）)]',
    caseSensitive: false).firstMatch(reason);
  final name = match?.group(1)?.trim();
  return name == null || name.isEmpty ? null : name;
}

bool majorLeagueDeparture(Map<String, dynamic> player, String destination) {
  final reason = '${player['departure_reason'] ?? ''}';
  if (RegExp(r'マイナー|minor', caseSensitive: false).hasMatch(reason)) return false;
  if (RegExp(r'読売|巨人|阪神|中日|ヤクルト|DeNA|広島|ソフトバンク|日本ハム|オリックス|楽天|ロッテ|西武').hasMatch(destination)) return false;
  return RegExp(r'MLB|メジャー', caseSensitive: false).hasMatch(reason) ||
    RegExp(r'ダイヤモンドバックス|Dバックス|ブレーブス|オリオールズ|レッドソックス|カブス|ホワイトソックス|レッズ|ガーディアンズ|ロッキーズ|タイガース|アストロズ|ロイヤルズ|エンゼルス|ドジャース|マーリンズ|ブルワーズ|ツインズ|メッツ|ヤンキース|アスレチックス|フィリーズ|パイレーツ|パドレス|ジャイアンツ|マリナーズ|カージナルス|レイズ|レンジャーズ|ブルージェイズ|ナショナルズ|Diamondbacks|Cubs|Dodgers|Blue Jays',
      caseSensitive: false).hasMatch(destination);
}
