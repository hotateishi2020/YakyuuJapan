/// Official 2026 autumn schedules. Open practice dates are kept separate from
/// a camp's full duration when the club has not published an end date.
final _camps = [
  (team: '巨人', site: 'G球場', venue: '読売ジャイアンツ球場', aliases: ['ジャイアンツ球場', 'G球場'],
    start: '10-30', end: '11-13', off: '11月2日・6日・10日', color: 'orange',
    title: '秋季キャンプ', note: '', source: 'https://tokyo-giants-town.yomiuriland.com/event/2026/10/20261030-cspv.html'),
  (team: '巨人', site: 'Gタウン', venue: 'ジャイアンツタウンスタジアム', aliases: ['ジャイアンツタウンスタジアム', 'Gタウン'],
    start: '10-31', end: '11-12', off: '11月2日・6日・10日', color: 'orange',
    title: '秋季キャンプ', note: '', source: 'https://tokyo-giants-town.yomiuriland.com/event/2026/10/20261030-cspv.html'),
  (team: '阪神', site: '安芸', venue: '安芸タイガース球場', aliases: ['安芸'],
    start: '11-01', end: '11-18', off: '11月5日・9日・13日', color: 'gold',
    title: '秋季キャンプ', note: '', source: 'https://www.hanshintigers.jp/news/topics/info_11313.html'),
  (team: 'DeNA', site: '横須賀', venue: 'DOCK OF BAYSTARS YOKOSUKA・横須賀スタジアム', aliases: ['DOCK', '横須賀'],
    start: '10-31', end: '11-17', off: '11月2日・6日・10日・14日', color: 'royalblue',
    title: '秋季トレーニング', note: '11月1〜3日は横須賀スタジアムを使用しません。日本シリーズ出場選手は後日合流。', source: 'https://www.baystars.co.jp/news/2026/10/1026_01.php'),
  (team: '広島', site: '日南', venue: '天福球場', aliases: ['天福', '日南'],
    start: '11-05', end: '11-21', off: '11月9日・13日・17日', color: 'crimson',
    title: '秋季キャンプ', note: '', source: 'https://www.carp.co.jp/news/20261030_01'),
  (team: 'ヤクルト', site: '松山', venue: '松山中央公園野球場（坊っちゃんスタジアム）', aliases: ['坊っちゃん', '松山'],
    start: '11-02', end: '11-12', off: '11月5日・9日', color: 'green',
    title: '秋季キャンプ', note: '', source: 'https://www.yakult-swallows.co.jp/news/detail/32665'),
  (team: '中日', site: '春野', venue: '高知・春野総合運動公園野球場', aliases: ['春野'],
    start: '11-02', end: '11-16', off: '11月5日・9日・13日', color: 'royalblue',
    title: '秋季キャンプ', note: '一般公開。', source: 'https://dragons.jp/news/2026/camp-autumn.php'),
  (team: '中日', site: 'ナゴヤ', venue: 'ナゴヤ球場', aliases: ['ナゴヤ球場'],
    start: '11-02', end: '11-16', off: '11月5日・9日・13日', color: 'royalblue',
    title: '秋季キャンプ', note: 'スタンド開放・練習公開はありません。', source: 'https://dragons.jp/news/2026/camp-autumn.php'),
  (team: 'ソフトバンク', site: '筑後', venue: 'HAWKSベースボールパーク筑後', aliases: ['筑後'],
    start: '10-31', end: '11-18', off: '11月3日・7日・11日・15日', color: 'gold',
    title: '秋季練習', note: '一部選手はみずほPayPayドームでも練習（一般非公開）。', source: 'https://www.softbankhawks.co.jp/news/detail/202601111583.html'),
  (team: '日本ハム', site: 'エスコン', venue: 'エスコンフィールドHOKKAIDO', aliases: ['エスコン'],
    start: '10-30', end: '11-08', off: '11月4日', color: 'royalblue',
    title: '秋季キャンプ', note: '', source: 'https://www.fighters.co.jp/news/detail/202600961042.html'),
  (team: '日本ハム', site: '名護', venue: 'Enagicスタジアム名護', aliases: ['名護'],
    start: '10-30', end: '11-02', off: '', color: 'royalblue',
    title: '秋季キャンプ', note: '11月3日は休日。11月4日から国頭へ会場移動。', source: 'https://www.fighters.co.jp/news/detail/202600958300.html'),
  (team: '日本ハム', site: '国頭', venue: 'かいぎんスタジアム国頭', aliases: ['国頭'],
    start: '11-04', end: '11-11', off: '11月7日', color: 'royalblue',
    title: '秋季キャンプ', note: '', source: 'https://www.fighters.co.jp/news/detail/202600958300.html'),
  (team: 'オリックス', site: '高知', venue: 'INOUE・東部スポーツパーク 野球場', aliases: ['東部スポーツパーク', '高知市東部', '東部球場'],
    start: '11-01', end: '11-18', off: '11月4日・9日・13日', color: 'navy',
    title: '秋季キャンプ', note: '', source: 'https://www.buffaloes.co.jp/team/camp/2026fall'),
  (team: '西武', site: '南郷', venue: '南郷中央公園南郷スタジアム', aliases: ['南郷'],
    start: '10-31', end: '11-17', off: '11月3日・7日・11日・15日', color: 'navy',
    title: '秋季キャンプ', note: '', source: 'https://www.seibulions.jp/news/detail/202600738091.html'),
  (team: '西武', site: '所沢', venue: 'ライオンズ トレーニングセンター・ベルーナドーム', aliases: ['トレーニングセンター', 'ベルーナ', '所沢'],
    start: '10-31', end: '11-17', off: '11月3日・7日・11日・15日', color: 'navy',
    title: '秋季キャンプ', note: 'ベルーナドームでの練習は10月31日〜11月2日（11月2日は非公開）。', source: 'https://www.seibulions.jp/news/detail/202600738091.html'),
  (team: '西武', site: '伊豆', venue: '志太スタジアム', aliases: ['志太', '伊豆'],
    start: '11-04', end: '11-17', off: '11月7日・11日・15日', color: 'navy',
    title: '秋季キャンプ', note: '', source: 'https://www.seibulions.jp/news/detail/202600738091.html'),
  (team: 'ロッテ', site: '都城', venue: '都城運動公園コアラのマーチスタジアム', aliases: ['都城', 'コアラのマーチ'],
    start: '10-30', end: '11-15', off: '11月4日・10日', color: 'black',
    title: '秋季キャンプ', note: '', source: 'https://www.marines.co.jp/news/detail/202600942023.html'),
  for (final day in ['10-31', '11-01', '11-03'])
    (team: '楽天', site: '仙台', venue: '楽天モバイル 最強パーク宮城', aliases: ['楽天モバイル', '仙台'],
      start: day, end: day, off: '', color: 'crimson',
      title: '秋季練習（公開日）', note: '公式に確認できる無料公開日。秋季練習全体の終了日は未確認のため期間を推定しません。開場10:00予定。', source: 'https://www.rakuteneagles.jp/news/detail/202601202636.html'),
];

List<Map<String, dynamic>> autumnCampEvents(List<Map<String, dynamic>> events, int year) {
  final result = events.where((e) => e['autumn_camp_generated'] != true).toList();
  if (year != 2026) return result;
  for (final camp in _camps) {
    final title = '${camp.team} ${camp.title}（${camp.site}）';
    final start = '$year-${camp.start}', end = '$year-${camp.end}';
    final covered = result.any((e) {
      final name = '${e['title_event'] ?? ''}';
      if (e['calendar_kind'] == 'ticket' || RegExp('チケット|発売|抽選|受付').hasMatch(name)) return false;
      if (camp.team == '楽天') {
        return name == title && '${e['date_from_temp']}'.startsWith(start) && '${e['date_to']}'.startsWith(end);
      }
      if (name == title) return true;
      if (e['calendar_code'] != 'npb_autumn_camp' && !RegExp('秋季(キャンプ|練習|トレーニング)').hasMatch(name)) return false;
      final venue = '${e['venue'] ?? ''}';
      return (name.contains(camp.team) || e['source_url'] == camp.source) &&
          camp.aliases.any((a) => venue.contains(a) || name.contains(a));
    });
    if (covered) continue;
    result.add({
      'autumn_camp_generated': true, 'calendar_code': 'npb_autumn_camp', 'calendar_kind': 'tournament',
      'camp_team': camp.team, 'venue': camp.venue,
      'title_event': title, 'date_from_temp': start, 'date_to': end,
      'event_category': 'NPB', 'event_category_color_back': camp.color,
      'event_category_color_font': ['orange', 'gold'].contains(camp.color) ? 'black' : 'white',
      'source_url': camp.source,
      'detail': '$start 〜 $end\n${camp.venue}\n${camp.off.isNotEmpty ? '休養日：${camp.off}\n' : ''}${camp.note.isNotEmpty ? '${camp.note}\n' : ''}日程は天候等により変更される場合があります。\n${camp.source}',
    });
  }
  return result;
}
