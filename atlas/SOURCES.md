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

## 交通参考ダイヤ
data/transport.json に発着時刻・便名と独自の概略座標を格納。基準日2026年12月24日（木）、10系統合計192便。原表、画像、ロゴ、キャラクターは取り込まない。機種・塗装・船型の外観例をGDScriptで描く。予定と観測実績を区別し、当日の運航や配船は保証しない。

- [天草エアライン定刻欄](https://www.amx.co.jp/time/unkou.php?mode=sp)と[12月計画運休](https://amx.co.jp/news/n_20260924_909.html)。天草発着の福岡6便、熊本2便。12月26日掲載の定刻を参考に使用。26日の欠航・遅延は24日に適用しない。[導入機材](https://www.amx.co.jp/dash/)の高翼・2基のプロペラと青系の配色を参考にした。
- [ORC 福岡〜宮崎 26年冬期](https://www.orc-air.co.jp/wp-content/uploads/2026/08/timetable_fukuoka-miyazaki-26w.pdf)の10便。[共通事業機の外観資料](https://flyteam.jp/news/article/139620)を参照し、Dash 8-400は長い白い胴体と青い尾翼を表現。
- [九商フェリー通常期](https://www.kyusho-ferry.co.jp/diagram/)の熊本〜島原18便と[乗船客用バス](https://www.kyusho-ferry.co.jp/bus/)15便。繁忙期の増便とドックダイヤを除外。熊本港8:10発バスは給油込みで熊本駅着8:50頃。[船体資料](https://www.kyusho-ferry.co.jp/img/pdf/rainbow2.pdf)と[シャトルバスの制作事例](https://www.you-plan.co.jp/works/2519/)を参考にした。船名・ラッピングは個別便に未照合。
- [熊本フェリー](https://www.kumamotoferry.co.jp/timefare/)の平日12便。[オーシャンアロー](https://www.kumamotoferry.co.jp/wp-content/uploads/about_oceanarrow.pdf)の細長い双胴と濃紺の窓を表現。到着は所要約30分で推定。減速による遅れは含めない。
- [桜島フェリー平日表](https://www.city.kagoshima.lg.jp/sakurajima-ferry/koro-jikoku/documents/202510heijitujikokuhyou2.pdf)94便。[標準所要約15分](https://www.city.kagoshima.lg.jp/sakurajima-ferry/koro-jikoku/timetable.html)で補間。[観光ガイド](https://www.city.kagoshima.lg.jp/sakurajima-ferry/kanko/documents/kankoguide1.pdf)の第二桜島丸の帯色を参考にした。
- [産交バス](https://www.sankobus.jp/bus/shuttle_amakusa/jikoku/)掲載の2024年4月改正[本渡〜天草空港](https://www.sankobus.jp/busportal/wp-content/uploads/tt-shuttle_amakusa-20240401.pdf)8便。天草市役所前の時刻を反映。欠航時の接続運休は未反映。
- [佐賀市営バス](https://www.bus.saga.saga.jp/info/kuukou8.10.25-9.3.27.pdf)は佐賀駅BC〜佐賀空港の準急13便。平日試験便を含み、国際線直行は含めない。[市営バス資料](https://www.bus.saga.saga.jp/pdf/jigyoshinkeieikeikaku2019.pdf)を参考にした。
- [大分交通](https://wp.oitakotsu.co.jp/wp-content/uploads/jidousha/airport/pdf/01_1_20261224_20270104.pdf)は別府駅前から大分空港行きのB系統14便のみ。[塗装参考](https://wp.oitakotsu.co.jp/wp-content/uploads/2018/02/bcf570a7f22ca71e5ca86ffe531aff7f.pdf)。バスは全路線で当日の車種未確認。

[AMX免責事項](https://www.amx.co.jp/menseki/)、[ORC利用規約](https://www.orc-air.co.jp/rule/)、[桜島フェリーのサイト利用条件](https://www.city.kagoshima.lg.jp/sakurajima-ferry/site.html)と各社掲載ページの権利表示を確認。桜島フェリーは個人・非営利利用の範囲、九商フェリーは無断転載禁止。各社時刻データの再配布や商用利用に対する包括的な許諾は確認できていない。ローカルの個人検証用とし、外部提供・公開前に利用範囲と許諾を改めて確認する。

### 離島航路（2026年12月24日発の参考便）
[九州郵船](https://www.kyu-you.co.jp/files/download/PdfFiles/3a5b7f8d-a255-43f8-8b6d-52c6b1f3b207/file#page=1)、[太古](https://www.nomo.co.jp/taiko/timetable.html)、[鷹巢・俊寛](https://www.nomo.co.jp/nomo/takasu-shunkan/)、[九州商船](https://kyusho.co.jp/schedule?shuppatsu=nagasaki&start=2026%E5%B9%B412%E6%9C%8810%E6%97%A5&touchaku=fukue)、[五島参考資料](https://konomachi-note.jp/guides/play-ferry-goto/)、[竹山運輸](https://www.saryokyo.com/member/member-05.html)、[種子屋久高速船](https://www.tykousoku.jp/fare_time/index.html)、[種子島参考資料](https://www.furusato-tanegashima.net/access/taneyakukosokusen.html)、[マリックスライン](https://marixline.com/service/downstream20261224/)、[三島村](https://mishimamura.com/ferry/)、[甑島商船](https://www.koshikisho.co.jp/timetable)、[姫島村](https://www.himeshima.jp/access/)、[津久見市](https://www.city.tsukumi.oita.jp/soshiki/10/21233.html)。
[指宿の寄港休止](https://www.tykousoku.jp/reserve/)と[十島村の運航案内](https://www.tokara.jp/ferryinfo/ferrytoshima/?id=005)も参照。24日発の奄美方面は条件付の亀徳までを表示。指宿、十島村、和泊・与論は当該便を動かさない。五島・種子屋久などは二次資料を含む部分収録。運航実績を示さない。姫島と保戸島の着時刻は所要時間から算出。中間港の公表時刻が一つなら停泊時間は設定しない。
data/islands.json の各行は事業者、船種・船名、港順、往路、復路、任意の所要分または注記。時刻は発・中間着発・着の順で翌日は24時以上。航路・港は手作業の概略、船影は船種別の模式図。南部の陸地は [Natural Earth 1:10m Land](https://www.naturalearthdata.com/about/terms-of-use/) の外周を加工（パブリックドメイン、小島の省略あり）。時刻の事実のみローカル検証に使用し、各社の図表や写真は収録しない。再配布許諾は未確認。

### 鉄道の収支
[JR九州 2025年度線区別収支](https://www.jrkyushu.co.jp/company/info/data/pdf/2025senkubetsu_bp.pdf) の公表値（百万円）を data/rail_finance.json に収録。平均通過人員2,000人/日未満が対象。営業費に本社・支社・指令所等の費用は含まれない。丸め誤差があるため損益は公表値を使用。災害で未算出の区間、非公表、未収録は赤字判定から除外。ranges は2022年度 network.json の折れ線番号と両端の頂点番号。地図の更新時に境界駅を再照合する。筑肥線の唐津～山本は唐津線として描画済み。

### 全国鉄道・収支（2026年12月26日照合）

[国土数値情報 鉄道 2025年版](https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html)（国土交通省、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）の駅と線形を加工。事業者名と路線名の組を1路線とし、駅は路線内で同名をまとめた延べ数。三国芦原線の一部の事業者・路線欄の入れ替わりを補正。背景は[自然地形 Natural Earth 10m Land](https://www.naturalearthdata.com/about/terms-of-use/)（パブリックドメイン）を抽出・簡略化。海岸・埋立地と線形にずれがある。

|公表資料|年度|件数|判定に使う値・単位|
|---|---|---:|---|
|[JR北海道](https://www.jrhokkaido.co.jp/corporate/mi/senkubetsu/reiwa07/pdf/20260703_KO_2025senku.pdf)|2025|20|営業損益。札幌圏の4区間は1件。石勝・根室線の南千歳～帯広も合算|
|[JR東日本](https://www.jreast.co.jp/press/2025/20251027_ho01.pdf)|2024|71|運輸収入と営業費用の収支。代行輸送を含む|
|[JR西日本](https://www.westjr.co.jp/press/article/2026/11/04/items/261104_00_press_yusoumitsudo.pdf)|2023～2025平均|32|収支率100%未満。収入・費用の億円表示は百万円換算。長門市～仙崎と小野田線の支線は各合算に含める|
|[JR四国](https://www.jr-shikoku.co.jp/04_company/disclose/pdf/operating_ratio/2025.pdf)|2025|18|直接費に対する営業損益。松山～宇和島は内子線経由、予讃線の海側は別計上|
|[JR九州](https://www.jrkyushu.co.jp/company/info/data/pdf/2025senkubetsu_bp.pdf)|2025|18|既存の営業損益データを共用。未算出を除く|
|[東京都交通局](https://www.kotsu.metro.tokyo.jp/about/information/closing/pdf/r07_closing04.pdf)|2025|4|決算に基づく路線別推計損益。千円から百万円換算|
|[名古屋市交通局](https://bus-sekkin.kotsu.city.nagoya.jp/rp/about/TRP0005669.htm)|2025|5|営業収支。名城・名港線は合算。上飯田線は試算欄を除外。千円から百万円換算|

公表数値を抽出し、各社の図表やロゴは同梱しない。営業損益と経常収支を区別し、端数処理後の差から損益を再計算しない。収録168件のうち159件が各資料の基準で赤字。JR東海・私鉄を含む未収録の路線については、会社全体の利益や乗車人員から推計しない。各社資料の再配布許諾は未確認。ローカル検証用。

tools/national.py は公表駅間と地図の線路を接続し、運行主体と路線ごとに最短経路を計算する。分岐や共用区間は経由駅を指定。営業キロと描画長は別物で、特に水上～越後湯沢・函館～長万部は上下別線や支線を含み、長万部～東室蘭も線形長と営業キロに差がある。複線の一部や駅構内は全線路を強調しない。地図は照合用の概略で現況、運行可否、個別列車の採算は示さない。

### 全国の総合再生

data/intercity.json に2026年12月24日を参考日とした基本ダイヤを追記。臨時便や当日の実績は未確認。時刻に合わせて経路上を補間する。飛行場・港の座標は概略。外部に公開せずローカル検証用とし、画像とロゴは使用しない。各資料の再配布許諾は未確認。

- [スカイマーク冬期基本時刻表](https://www.skymark.co.jp/en/news/detail/__icsFiles/afieldfile/2026/08/21/timetable_2026winterENG.pdf?lang=entimetabeleandfares)から羽田・新千歳の直行9区間98便。経由便を重複計上しない。[機体の配色参考](https://www.skymark.co.jp/ja/news/detail/1195552_1625.html)。機材は個別便に未照合。
- [津軽海峡フェリー](https://www.tsugarukaikyo.co.jp/service/timetable/hakodate-aomori/)青森～函館12便、[佐渡汽船](https://www.sadokisen.co.jp/news/wp-content/uploads/sites/14/2025/11/timetable_2026.pdf)新潟～両津のカーフェリー10便、[南海フェリー](https://nankai-ferry.co.jp/timetable/)和歌山～徳島12便（[減便](https://nankai-ferry.co.jp/3831/)を反映）、[宇和島運輸](https://www.uwajimaunyu.co.jp/timetable/)八幡浜～別府12便。表示用の全国地形で tools/sea.py の交差検査を再実行。
- 九州外は時刻表を複製せず模擬運行。車両は[JR東日本 E5系](https://www.jreast.co.jp/train/shinkan/e5.html)、[JR東海 N700S](https://jr-central.co.jp/news/release/_pdf/000034313.pdf)、[JR西日本 323系](https://www.westjr.co.jp/press/article/2014/12/page_6517.html)、[東京都交通局 12-600形](https://www.kotsu.metro.tokyo.jp/about/koukai/vehicle_outline/oedo_12-600_01.pdf)、[沖縄都市モノレール](https://www.yui-rail.co.jp/common/uploads/8aa2106c30440c638cbc36ac3f253ffb-1.pdf)等を参考にした例。汎用車の塗装と両数は仮定。2025年末の線路上を往復する説明用で、運休中の区間を含む。実在列車、運行本数、停車パターン、直通運転を表さない。

## 全国船舶・御船印の追加調査（2026年12月26日）

御船印めぐりプロジェクト公式の12月23日更新一覧を参照。第1〜177番のうち一覧にない21・24・56・83を除く173件。御船印取扱中・休業中・準備中は販売に関する区分。第123番は個別ページも参照。地域別マップには版の差があり、掲載地は代表地点。運営者が複数の場所を持つ場合に全施設、全寄港地、全運航商品を収録したものではない。座標・中間点・水道は手作業の概略。海岸線は既存の Natural Earth。国土数値情報 N09 は2012年の非商用資料のため取り込んでいない。

時刻は2026年12月24日（木）の参考。通常・冬期・平日ダイヤを含み終日運航の保証はない。津軽海峡の大間便は通常期。新日本海フェリーは12月配船表で舞鶴発の運休と小樽発を区別。敦賀発寄港便は26日着。オーシャン東九は24日出港の区間を採用し、24日新門司発の東京行きは含めない。さんふらわあは12月配船表の予定船名を反映。隠岐汽船は[12月24日指定](https://www.oki-kisen.co.jp/timetable/?day=2026%2F12%2F24)。安栄観光の所要時間に幅のある便は代表値を使用。経由便の途中到着は推定。天草はA列車運休時の参考時刻。時刻未収録の線には季節運航、休止の可能性がある区間や国際航路を含む。利用条件や時刻の適用期間に疑義があるものは時刻を掲載しない。

事業者の公表した発着地・時刻・所要時間等の事実をローカルの計算用データに整理した。サイトの表組み・写真・御船印の印影・ロゴ・PDFはプロジェクトに含めない。御船印は登録商標。各サイトの一般利用と外部配布の許諾は別で、公開・商用再利用の許諾は未取得。全社の規約確認は未完了。以下は主な照合先。

- 御船印　[参加社一覧](https://gosen-in.jp/member_list.php)、[地域別マップ](https://gosen-in.jp/document.php)、[金風呂丸](https://gosen-in.jp/member_detail.php?id=9)、[ゼリジャパン](https://gosen-in.jp/member_detail.php?id=123)、[海技教育機構](https://gosen-in.jp/member_detail.php?id=77)、[シークルーズ](https://gosen-in.jp/member_detail.php?id=157)、[海上保安協会](https://gosen-in.jp/member_detail.php?id=118)、[道東観光開発](https://gosen-in.jp/member_detail.php?id=82)
- 北海道・東北　[大間](https://www.tsugarukaikyo.co.jp/service/timetable/hakodate-oma/)、[室蘭](https://www.tsugarukaikyo.co.jp/service/timetable/muroran-aomori/)、[青函](https://www.seikan-ferry.co.jp/schedule/)、[八戸](https://www.silverferry.jp/route_guide/index.html)、[利尻](https://heartlandferry.jp/timetable/)、[礼文](https://heartlandferry.jp/timetable/time1/)、[奥尻](https://heartlandferry.jp/timetable/time3/)、[小樽・祝津](https://otaru-kankousen.jp/aobato-course/)、[新日本海](https://www.snf.jp/guide/time_schedule/)、[12月配船](https://www.snf.jp/cms/wp-content/uploads/2026.12_%E9%85%8D%E8%88%B9%E8%A1%A81.pdf#page=1)、[太平洋フェリー](https://www.taiheiyo-ferry.co.jp/josen/)、[大洗・苫小牧](https://sunflower.co.jp/route/facilities/timetable/pdf/timetable_2610.pdf#page=1)
- 関東・中部　[東京九州](https://tqf.co.jp/time_schedule/)、[オーシャン東九](https://www.otf.jp/schedule/)、[東京発](https://www.otf.jp/wp-content/uploads/2026/10/71cb98e5bc0fc67de7f8d20a0688aac9.pdf)、[徳島発西行](https://www.otf.jp/wp-content/uploads/2026/10/ad6e31c3f9fe182c18a4c3ee58e30986.pdf)、[新門司発](https://www.otf.jp/wp-content/uploads/2026/10/d0afb190d612d116a63de0a32f5afd8b.pdf)、[徳島発東行](https://www.otf.jp/wp-content/uploads/2026/10/67411cd36cb1677c1de3e6f750e5d2e3.pdf)、[小笠原](https://www.ogasawarakaiun.co.jp/service/index.html)、[青ヶ島](https://izu-syotou.jp/route01/index.html)、[東京湾](https://www.tokyowanferry.com/diagram/schedule/)、[伊勢湾](https://www.isewanferry.co.jp/pages/175/)、[津](https://tsu-airportline.co.jp/time-table/)、[名鉄海上](https://www.meikaijo.co.jp/timetable/)
- 関西・九州　[名門大洋](https://www.cityline.co.jp/route)、[阪九神戸](https://www.han9f.co.jp/kobe/timetable/)、[阪九泉大津](https://www.han9f.co.jp/izumiotsu/timetable/)、[大阪別府](https://www.ferry-sunflower.co.jp/route/osaka-beppu/time/)、[大阪志布志](https://www.ferry-sunflower.co.jp/route/osaka-shibushi/time/)、[神戸大分](https://www.ferry-sunflower.co.jp/route/kobe-oita/time/)、[12月配船](https://www.ferry-sunflower.co.jp/route/doc/schedule202612.pdf#page=1)、[宮崎](https://www.miyazakicarferry.com/schedule/)、[神戸関空](https://www.kobe-access.jp/time)、[九州運輸局](https://wwwtb.mlit.go.jp/kyushu/content/000369814.pdf#page=5)、[松山小倉廃止](https://www.city.kitakyushu.lg.jp/files/001149977.pdf#page=1)
- 瀬戸内・山陰　[東予](https://www.orange-ferry.co.jp/time-table/kansai/toyo-osaka/index.html)、[九四オレンジ](https://www.orange-ferry.co.jp/time-table/kyuushi/yawatahama-usuki/index.html)、[宇和島運輸](https://www.uwajimaunyu.co.jp/timetable/)、[国道九四](https://www.koku94.jp/operation)、[土庄](https://www.shikokuferry.com/route2)、[池田](https://ryobi-shodoshima.jp/timetable/timetable_takamatsu/)、[直島](https://shikokukisen.com/uno-miyanoura-ferry-unko/)、[JR宮島](https://jr-miyajimaferry.co.jp/timetable/)、[隠岐観光](https://www.okikankou.com/inter-island-ferry/)、[土生商船](https://habushosen.jp/)、[竹原](https://sanyo-shosen.jp/time.html)、[広島呉松山（区間のみ）](https://www.setonaikaikisen.co.jp/kouro/cruise/)、[広島県](https://www.pref.hiroshima.lg.jp/soshiki/221/outline-a04-2.html)、[香川県](https://www.pref.kagawa.lg.jp/shakaikiban/kuko-kowan/1008836/1008837/1008840.html)
- 九州北部　[福岡市](https://www.city.fukuoka.lg.jp/kowan/kyakusen/hakata-port/hyo.html)、[新宮](https://www.town.shingu.fukuoka.jp/kurashi/doro_kotsuu/2/2/3257.html)、[糸島](https://www.city.itoshima.lg.jp/s006/010/020/020/090/tosen.html)、[唐津市計画](https://www.city.karatsu.lg.jp/uploaded/attachment/20274.pdf#page=22)、[高島](https://www.city.karatsu.lg.jp/page/1004.html)、[神集島](https://www.city.karatsu.lg.jp/page/1537.html)、[向島](https://www.city.karatsu.lg.jp/page/1541.html)、[加唐島](https://www.city.karatsu.lg.jp/page/1538.html)、[松島](https://www.city.karatsu.lg.jp/page/1539.html)、[馬渡島](https://www.city.karatsu.lg.jp/page/15178.html)、[小川島](https://www.city.karatsu.lg.jp/page/1542.html)、[有明](https://www.ariake-ferry.com/route/)、[島鉄](https://shimatetsu.co.jp/ferry/guide)、[相浦・黒島](https://faq.city.sasebo.lg.jp/faqfa2/public/web/knowledge1974.html?categoryIdFromUrl=10168)、[長崎県](https://www.pref.nagasaki.jp/shared/uploads/2025/12/1766452361.pdf#page=23)
- 九州南部・南西諸島　[天草](https://www.seacruise.jp/teiki/faretable)、[島浦](https://www.city.nobeoka.miyazaki.jp/uploaded/attachment/30074.pdf)、[はいびすかす](https://www.yakushimaferry.com/hibisukasu-basic-information/)、[奄美海運](https://www.aline-ferry.com/amami/)、[渡嘉敷](https://www.vill.tokashiki.okinawa.jp/soshiki/sitekanri/5/2/1365.html)、[沖縄県](https://www.pref.okinawa.jp/machizukuri/dorokotsu/1012558/1012560/1012568.html)、[竹富](https://aneikankou.co.jp/timetable/detail/3)、[大原](https://aneikankou.co.jp/timetable/detail/1)、[小浜](https://aneikankou.co.jp/timetable/detail/2)、[黒島](https://aneikankou.co.jp/timetable/detail/4)、[上原](https://aneikankou.co.jp/timetable/detail/5)、[鳩間](https://aneikankou.co.jp/timetable/detail/7)、[波照間（区間のみ）](https://aneikankou.co.jp/timetable/detail/6)
- 利用条件　[さんふらわあ](https://www.ferry-sunflower.co.jp/other/terms.html)、[津軽海峡](https://www.tsugarukaikyo.co.jp/use/)、[阪九会員規約](https://www.han9f.co.jp/webmember/)、[オーシャン東九](https://www.otf.jp/transit-clause/)

### 港付近の補助海岸線
[国土数値情報 行政区域データ 2025年](https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N03-2025.html)（国土交通省、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）を加工。01・02・13・14・22・23・24・28・32・33・34・35・37・40〜47の都道府県別 ZIP を使用。Shapely 2 で `python3 tools/harbors.py /tmp/atlas-coast-*.zip` を実行して data/harbors.json を生成。航路を水面として確保し、Natural Earth で省略された島や岸を港周辺で補完。接岸点は簡略化した海岸線上の推定位置。実際の桟橋・岸壁の測量位置や航海用途には使えない。
