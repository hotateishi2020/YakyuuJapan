# ATLAS 時空地図
Godot 4.7.2 でこのディレクトリの project.godot を読み込み F5 で実行する。macOS では atlas 内で次のコマンドも使える。

```sh
/Applications/Godot.app/Contents/MacOS/Godot --path .
/Applications/Godot.app/Contents/MacOS/Godot --headless --script test.gd --quit-after 30
```

テストは PASS とエラーの有無を確認する。画面付きでテストすると /tmp/atlas-preview.png に初期画面を保存する。

1900年1月1日18時 UTC から24時間の架空の比較展示。23時から600倍で開始する。下のバーで時刻を指定すると停止する。倍率を選んで逆再生すると巻き戻せる。先頭ボタンで最初から再生する。人物の記録は翌日6時から7時まで空白。マーカーをクリックして詳細を表示し、余白をクリックして解除する。ホイールで拡大するとドラッグで移動できる。近接点は15ピクセルの区画ごとに代表を表示する。

背景は [Natural Earth 1:110m Land](https://github.com/nvkelso/natural-earth-vector/blob/master/geojson/ne_110m_land.geojson) を同梱。[利用規約](https://www.naturalearthdata.com/about/terms-of-use/) でパブリックドメインを確認。陸地外周のみの概略図で、拡大しても詳細地形は追加されない。交通と人物は地形や当時の交通事情に合わせていない。JSON はエクスポート時に data/*.json を含めること。
