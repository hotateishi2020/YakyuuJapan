# Ubuntu PostgreSQLへの接続

Neonへの固定接続・認証情報は削除した。設定がなければ接続せず、設定不足のエラーで停止する。`.neon.tech`宛ての古い設定も拒否する。

## Macで `dart run index.dart` を起動する

DockerのDBは外部公開されていないため、MacからはSSH転送を使う。ローカル設定に次を指定すると、通常起動・F5起動・接続確認ツールでPostgreSQLプロトコルの応答まで確認し、なければバックグラウンドで開始する。既存の転送は再利用し、サーバー側の設定は変更しない。

```dotenv
DB_SSH_TARGET=atsuhiro@100.88.197.80
DB_SSH_REMOTE_HOST=172.18.0.2
DB_SSH_REMOTE_PORT=5432
```

SSH鍵が登録済みで、`ssh atsuhiro@100.88.197.80`が対話認証なしで接続できる必要がある。転送は起動元のターミナルやデバッグの終了後も継続する。転送が停止した場合や、待受だけ残ってDBの応答が返らない場合は、次の新規DB接続時に再作成する。既存プロセスのユーザー・SSH接続先・転送元ポート・転送先がこの設定とすべて一致する場合だけ、そのSSHを終了する。他のポート利用者やDBプロセスは停止しない。自動転送は明示設定したローカル開発だけで有効になり、Ubuntu本番では有効にしない。

DBコンテナのIPを確認する場合はUbuntuで実行する。

```sh
sudo docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' yakyuujapan-db-1
```

`backend/.env.example`を`backend/.env.local`へコピーし、`PGPASSWORD_FILE`にはUbuntuのアプリ用DBパスワードと同じ内容を保存したローカルファイルのパスを指定する。管理者用DBパスワードは使わない。設定ファイル・パスワードファイルは600権限にし、gitへ登録しない。

```sh
cd backend
cp .env.example .env.local
chmod 600 .env.local
# 接続設定とパスワードファイルの準備後、書き込みをしない接続確認
dart run tool_check_database.dart
dart run index.dart
```

2026年12月25日の確認ではDBコンテナのIPは`172.18.0.2`。DBコンテナ再作成でIPが変わった場合はSSH転送を起動し直す。DBポートをインターネットへ公開する必要はない。

## 設定の優先順位

1. プロセスの環境変数
2. `.env.local`（リポジトリ直下で起動した場合は`backend/.env.local`も探す）
3. 既存Ubuntuビルドスクリプトがコンパイル時に差し替える接続設定（ソース中の初期値はすべて空）

任意の設定ファイルを使う場合は`DB_CONFIG_FILE=/path/to/config`を指定する。URL方式の`DATABASE_URL`がある場合はそのURLを優先する。

- `PGHOST` / `DB_HOST`
- `PGPORT` / `DB_PORT`（省略時5432）
- `PGDATABASE` / `DB_NAME`
- `PGUSER` / `DB_USER`
- `PGPASSWORD_FILE` / `DB_PASSWORD_FILE`、または`PGPASSWORD` / `DB_PASSWORD`
- `PGSSLMODE` / `DB_SSLMODE`：`require`（既定）、`verify-full`、`disable`

`.env.local`はシェルとして実行せず、`$`等の展開も行わない。パスワードを含む設定内容・URLはエラーメッセージに出さない。SSL無効はSSH転送またはDocker内部接続用に明示指定し、一般の外部DBではTLSを使用する。

DB接続待ちは通常8秒、ローカルSSH転送利用時は認証の往復を考慮して30秒。`PGCONNECT_TIMEOUT`（1〜120秒）で変更できる。SSHの生存判定はTCPの待受だけでなく、8秒以内にPostgreSQLが応答することを確認する。

## 通常デプロイとの互換性

Ubuntuの既存`migration/deploy/build-api.sh`は`Postgres.dart`の接続定数を`db`・`yakyuu`へ差し替え、パスワードを`/run/secrets/app`から読む形にしている。空の差し替え対象とSSL設定の互換性は維持した。今後このビルド差し替えを廃止する際は、上記環境変数とDocker secretを設定する。Mac側には差し替えがないためローカル設定が必要。

## VS CodeのF5デバッグ

「Backend API (server only)」を選んでF5を押す。実行ファイル・作業ディレクトリ・設定ファイルはlaunch.jsonでbackendに固定し、出力はデバッグコンソールに残す。通常起動の`dart run index.dart`が動作中の場合は、そちらのターミナルでCtrl+Cを押してからF5を起動する。同じ8080番で通常起動とデバッグ起動を同時に動かすことはできない。DB用のSSH転送は自動開始・再利用されるため、別ターミナルで維持する必要はない。

Kokoとbackendを同時に開くマルチルート構成では、それぞれの`.vscode/launch.json`にバックエンドの起動設定を用意している。backend内の補助ファイルを開いた状態でも、起動構成は`Backend API (server only)`を選び、`index.dart`を起動する。

## ローカル再起動と定期集計

SSH転送の再作成は`.dart_tool/db-tunnels/`のファイルロックでプロセス間でも排他し、F5とターミナル起動が重なっても互いの転送を壊さない。SSH起動は最大3回再試行し、認証失敗・通信タイムアウト・ポート競合を区別したメッセージを出す。秘密情報を含み得るSSHの生ログは表示しない。

UbuntuのDBへSSH接続するMac起動では、定期集計ワーカーは既定で開始せず、表示データをMacにキャッシュする。保存済みビューが欠けている場合やHOMEの日付が古い場合は、既存DBのデータだけで必要な画面を作り直す。スクレイピングや共有DBへのビュー書き戻しは行わない。キャッシュは画面ごとの更新間隔で再取得し、SSH転送には圧縮を使う。Ubuntu側の更新処理は変更しない。通常の本番接続では従来通りワーカーを起動する。Macで集計を意図的に実行する場合のみ`KOKO_BACKGROUND_WORKERS=1`を設定する。
