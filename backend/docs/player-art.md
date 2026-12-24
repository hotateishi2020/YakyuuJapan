# 選手キャラクター画像の登録と配信

2026-12-07、OpenAI APIによる選手情報の自動調査、画像生成、画像検査、定期実行を削除しました。名簿の変更から生成待ちキューを作る処理もありません。以前の有効化設定が残っていても生成は再開しません。

登録済み画像と資料は保持し、`GET /player-art/<filename>` と選手詳細の `character_image` で引き続き配信します。現在の所属・背番号と一致しない画像を表示しない検証も継続します。画像の保存先は `PLAYER_ART_DIR`（既定 `data/player-art`）です。

ユーザー指定の画像作成条件は `prompts/player-character-v1.md`、作成当時の資料は既存メタデータに保持しています。

ローカルファイルの手動登録だけを利用できます（backendディレクトリ）：

- `dart run tool_player_art.dart register-reviewed`：既存マニフェストの確認済み画像を登録。
- `dart run tool_player_art.dart register-official <metadata.json> <image.png>`：公式選手ID付き画像を登録。
- `dart run tool_player_art.dart register <research.json> <image.png>`：旧選手ID用の画像を登録。

`run`、`sync`、`baseline` は廃止しました。既存の生成待ち行がDBに残っていても、実行するワーカーはありません。データや画像ファイルを削除する移行処理は実行しません。
