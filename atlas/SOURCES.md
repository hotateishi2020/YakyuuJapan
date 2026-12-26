# 2022年9月23日（金・祝）資料照合記録

日本時間の計画ダイヤ。2022年の公表資料から移動の基準点を記録した。全日の運行実績を表すものではない。ウェブ上で閲覧できる資料について、時刻表・編成表を外部配布する包括許諾は確認できていない。原本、座席図、写真は同梱せず、ローカル検証に限定する。公開や第三者への提供前に各社への利用条件の確認が必要。

## 件数の数え方

SQLite 276件と regional.json 628件のうち、同名の「みどり」32本は武雄温泉で結合する。計872件は表示識別子の数。私鉄の区間分割や分岐先の別名を含む。独立した列車の実数、運転実績、全便収録率を意味しない。路線別は [ROUTES.md](ROUTES.md)。

## 私鉄の追加分

data/additions.json は事業者、路線、表示名、駅と時刻（HMM または HHMM）の順。時刻欄が一つの駅は一点として扱う。駅間の速度、列車交換の待ち時間、未掲載の着時刻は未確認。

|資料|表示件数|照合範囲・除外条件|
|---|---:|---|
|[甘木鉄道 9月23日改正](https://www.amatetsu.jp/new/2022revise.pdf)|68|基山〜甘木、上下34本ずつ。原表の赤字16本は土日祝運休。西鉄甘木線とは別。|
|[平成筑豊鉄道 改正案内](https://www.heichiku.net/2022/08/19/22129/)・[下り](https://www.heichiku.net/wp-content/uploads/2022/post/cf03436d5a03a859777ee645283a14c5.pdf)・[上り](https://www.heichiku.net/wp-content/uploads/2022/post/237a57923fce7babbb5af53327a7bfdd.pdf)|197|伊田線121区間、田川線40区間、糸田線36区間。表の列位置と駅順を照合。金田、田川伊田で分けたため直通時の停車や同一車両の追跡は未対応。表示名は路線・区間開始駅・開始時分。|
|[くま川鉄道 土休日表2頁](https://kumagawa-rail.com/wp-content/uploads/2022/06/kumatetu-jikoku-20211128.pdf#page=2)|17|2021年11月28日からの部分再開表。肥後西村〜湯前、あさぎり発着を含む。空欄と代替バスを除外。基準日までの臨時変更は未確認。|
|[南阿蘇鉄道 2022年3月19日〜11月30日](https://www.mt-torokko.com/img/page/timetable_2203.pdf)|6|中松〜高森。祝日欄のゆうすげ2・3・4・5・8・9号。臨時4本と不通区間を除外。|

## JR九州

[秋の改正時刻表](https://www.jrkyushu.co.jp/railway/dia2022/pdf/b_2022dia.pdf)と[8月19日発表の運転日](https://www.jrkyushu.co.jp/news/__icsFiles/afieldfile/2022/08/19/220819_kaisei_ikou_daiya.pdf)を照合。新規66件と既存32件の区間延長を data/regional.txt に収録。主要駅間の位置は線路長に応じた推定。掲載省略駅の通過・停車は判定できない。

- かささぎ18本は[鹿島市資料](https://www.city.saga-kashima.lg.jp/site_files/file/koutu/nagasakihonsenjikoku9.23kara.pdf)も参照。同市の時刻と異なる場合、JRの着・発別の表を優先。博多以北は省略。かもめ・リレーかもめ81〜88号計16本を運転日表から追加。途中時刻が不足する便は端点間を補間。平日指定のつばめ375号は対象外。
- みどり32本を佐世保へ延長。早岐での分離・併合は駅の公表時刻を境界とする。ハウステンボス10本を分岐区間だけ登録。臨時35・39・46・50号は運転日と端点のみ確認、早岐時刻は保留。
- ふたつ星4047、海幸山幸、指宿のたまて箱、36ぷらす3、あそぼーい！、かわせみ やませみ、あそ、A列車で行こう上りの計22件。海幸山幸4号の宮崎着は改正表16時53分、運転日資料16時51分のため南宮崎で表示終了。A列車3号の熊本発は改正表12時15分、8月19日資料12時16分のうち後者を採用。ソニック47・52・59号の中間時刻も修正。
- [台風14号後の運転情報](https://tetsudo-ch.com/12726203.html)と[日南線の復旧記録](https://www.jrkyushu.co.jp/common/inc/news/newtopics/__icsFiles/afieldfile/2023/02/22/230222_nichinan_untensaikai_zensen.pdf)を参照。ゆふいんの森、日南線南郷以南などは再生対象外。既存の春資料を含む全便の変更・運休照合は未完了。
- [島原鉄道](https://shimatetsu.co.jp/storage/content-template/jR7T7R6HiwEcuCSAUV3lfnISSv2qQm6fcCEtzTwg.pdf)は表面が2024年4月現在、[松浦鉄道](https://matutetu.com/files/libs/3869/202206280957078057.pdf)と[皿倉登山鉄道](https://www.sarakurayama-cablecar.co.jp/wp-content/uploads/2020/06/sarakurayamacablecar2022-englich.pdf)は基準日の個別時刻が不足。代わりに他年の列車を運行させない。

## 車両と根拠

data/assignments.json の列車名一致を優先。@早岐佐世保は分離区間の上書き。data/formation.json は列車名の接頭辞または事業者で照合。値は車両キーと注記、3要素目の true は表示例。両数不明の灰色マーカー1個は1両編成を意味しない。色・形状は模式図。

- [交通新聞社 2022年秋の編成表抜粋](https://www.kotsu.co.jp/products/files/pdf/sekiban_summer_autmun-20220920.pdf)、[JR九州長崎支社](https://www.jrkyushu.co.jp/railway/dia2022/pdf/press_nagasaki22_cps.pdf)、[みどりの列車別報道](https://news.mynavi.jp/article/20220903-2444280/)から、みどり32本、リレーかもめ30本、かいおう2本の計画を確認。リレーかもめの抜粋非掲載便を一律885系とはしない。
- [かささぎの定期17本](https://news.mynavi.jp/article/20220903-2444295/)と[初日の撮影報告](https://rail.hobidas.com/rmnews/418494/)を照合。かささぎ101号はBM-11、リレーかもめ9号はBM-6の報告。計82本の列車別キーのうち、かささぎの787系11本は両数未確認。臨時252号は車種未確認。
- [開業時の編成](https://www.jrkyushu.co.jp/common/inc/news/newtopics/__icsFiles/afieldfile/2022/08/23/220823_0923yoyaku.pdf)、[ふたつ星の設計](https://www.jrkyushu.co.jp/news/__icsFiles/afieldfile/2021/11/26/211126_4047_design.pdf)、[海幸山幸](https://www.jrkyushu.co.jp/trains/umisachiyamasachi/)、[36ぷらす3](https://www.jrkyushu-36plus3.jp/about/787/)、[あそぼーい！](https://www.jrkyushu.co.jp/trains/asoboy/)、[A列車](https://www.jrkyushu.co.jp/trains/atrain/)、[かわせみ やませみ](https://www.jrkyushu.co.jp/trains/kawasemiyamasemi/)、[指宿のたまて箱](https://www.jrkyushu.co.jp/trains/ibusukinotamatebako/)は標準仕様を参照。現行の紹介ページは当日の充当を保証しない。
- 車種候補の資料は[甘木](https://www.noritai-amatetu.com/amatetu-intro/amatetu-syaryou/)、[平成筑豊](https://www.heichiku.net/tanoshimu/cars/)、[くま川](https://2nd-train.net/topics/article/35872/)、[南阿蘇](https://fusshan-railway.pupu.jp/local/lc_minamiaso.html)、[ソニック](https://207hd.com/post-17224/)。特定の便への割り当ては未確認。

## 観光・寝台列車の参考ダイヤ（通常の872件とは別集計）
[JR九州の運休案内を含むスタッフブログ](https://www.cruisetrain-sevenstars.jp/column/page/16/)を参照し、2022年9月23日に「ななつ星」を混ぜない。以下は公表行程と当時の資料から抽出した地点・時刻に基づくローカル検証用。写真・原表は同梱しない。再配布の包括的許諾は未確認。

- ななつ星 in 九州は[公式第22期パンフレット](https://www.cruisetrain-sevenstars.jp/_mg/wp-content/themes/cruisetrain.wp/common/pdf/22_all.pdf?221014=)の2023年3月25日発の1泊2日コース。博多9時50分頃から翌日17時36分頃まで。公式の行程表は概算で、鹿児島中央の発時刻は[二次資料](https://runachi2021.com/sevenstars-service/)の22時18分を採用。[JR九州の編成資料](https://www.jrkyushu.co.jp/company/ir/library/integrated_report/online/pdf/ar03_1.pdf#page=2)で機関車と客車の構成を参照。途中の運転停車・遅延は未反映。
- おれんじ食堂2便は[やつしろぷれす2023年3月号](https://www.8-pre.net/wp-content/uploads/2023/03/%E3%82%84%E3%81%A4%E3%81%97%E3%82%8D%E3%81%B5%E3%82%9A%E3%82%8C%E3%81%992023.03HP%E7%94%A8.pdf#page=2)から新八代〜川内の主要駅を採用。[車両の参考資料](https://www.uraken.net/rail/chiho/hisastsu/100shokudo.html)。3月25日当日の運転は未確認。ななつ星と同時に再生する参考例。
- はやぶさ・富士は[改正前の記録](https://tekkenweb.sakura.ne.jp/railways/y2009/rfujihaya001.html)の門司〜熊本、門司〜大分の上下各1本。[牽引機の記録](https://1st-train.net/article/6923)も参照。2009年3月12日を改正前の例として設定。指定日の実際の時刻や機関車番号は未確認。門司以東や本州の夜行区間、併結・機関車交換の動作は対象外。
- 地図・駅・線形は国土数値情報2022年度。区間内は経路長で補間する。出発・到着の両方がない駅では待ち時間を作らない。路線ポップアップの時刻収録区分は通常ダイヤのもの。

### 南阿蘇鉄道 ゆうすげ号
[事業者のDB16説明](https://www.mt-torokko.com/shop/html/products/detail/146)と[全線再開前の2023年4月の乗車記録](https://fusshan-railway.pupu.jp/local/lc_minamiaso.html)から両端のDB16と中間客車3両を参考編成とした。2022年9月の当日編成・各客車の順序は未確認。利用者提供の画像を参考に独自に作図。写真・ロゴの取り込みなし。

### 車両表示の再調査
[外観資料・参考編成](MOCK_FLEET.md)を参照。通常の列車名別指定を優先し、公表時刻だけがある場合は「例」として代表車両を表示する。かささぎ252号は臨時便のため定期列車の比率で補完しない。時刻表と駅間補間には変更なし。
