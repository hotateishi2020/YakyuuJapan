# 管理者画面の最終デプロイ日時

管理者画面の上部に、最終成功デプロイ日時（日本時間）とコミットを表示する。1分ごとと更新ボタンで再取得する。情報がない場合は「未記録」と表示し、ビルド日時・API再起動日時・閲覧日時を代わりに表示しない。

## Ubuntuへの初回接続設定

現在の自動デプロイはアプリ向けの日時ファイルを書いていないため、画面変更だけのcommitでは日時を取得できない。通常のアプリ配信とは別に、次の2ファイルを同じディレクトリに配置し、一度だけインストーラーを実行する。

- `backend/deploy/ubuntu/record_deployment.py`
- `backend/deploy/ubuntu/install_deployment_info.py`

Ubuntuでこの2ファイルのあるディレクトリへ移動して実行する。

```sh
sudo python3 install_deployment_info.py
```

既定の対象：

- デプロイスクリプト：`/usr/local/lib/yakyuu-deploy/deploy.sh`
- 成功記録：`/var/lib/yakyuu-deploy/current`
- Web配信先：`/home/atsuhiro/apps/YakyuuJapan/migration/web-preview`

異なる配置は`--deploy-dir`・`--state-dir`・`--site`で指定する。インストーラーは既存のデプロイロックを使用し、デプロイ実行中なら変更せず終了する。旧スクリプトをバックアップし、完了行の手前に記録処理を挿入する。二度実行しても処理は重複しない。アプリのデプロイ・再起動、DB更新、SMTP設定変更は実行しない。

初回は、既存スクリプトが全ヘルスチェック後に書く`current`の更新日時とコミットから直近の成功記録を作る。その後は各デプロイの最終ヘルスチェックと成功状態更新の後で記録する。APIだけのデプロイも対象とし、失敗してロールバックされたデプロイでは更新しない。

## 配信データ

Web配信先へ`deployment.json`を一時ファイルから原子的に置き換えて公開する。既存のNginxは存在する静的ファイルを配信する構成なので、Nginxのルール追加は不要。

```json
{
  "version": 1,
  "deployed_at": "2026-12-26T01:02:03+00:00",
  "commit": "0123456789abcdef0123456789abcdef01234567",
  "components": {"web": true, "api": true}
}
```

含めるのは日時・コミット・更新対象だけで、認証情報や内部ログは含めない。初回の過去記録には更新対象の内訳が分からないため`components`を含めない。日時はUTCで保存し、管理画面で日本時間へ変換する。開発環境など、配信先にこのJSONがない環境では「未記録」と表示する。

## 検証

`python3 -m unittest discover -s backend/test -p deployment_info_test.py`で成功時のみ更新・APIのみ更新・初回成功記録からの復元・冪等性を検証する。Flutterテストで日本時間表示、再取得、記録なし、取得失敗時の前回値維持、既存管理画面への影響を確認する。
