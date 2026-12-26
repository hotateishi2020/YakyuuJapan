# エラーメール通知

送信サーバーはYahooメールの `smtp.mail.yahoo.co.jp`（465/TLS）、エラー通知先は `hotateishi2018@gmail.com`。送信元はSMTP認証に使用するアカウント。

2026-12-24、従来設定を使ったメール未送信の認証診断で、YahooからSMTP認証が拒否されることを確認した。UbuntuホストからのDNS解決・TLS接続は成功している。APIコンテナの外部通信設定が未反映の場合は、そちらも先に修正する。

## 認証設定

従来のソースに埋め込まれた認証情報は削除した。バックエンドの起動環境に、正しいYahooアカウントと外部メールソフト利用が許可された有効な認証情報を設定する。チャットやリポジトリにはパスワードを保存しない。

- `SMTP_USER` と `SMTP_PASSWORD`、または
- `SMTP_USER_FILE` と `SMTP_PASSWORD_FILE`（コンテナ内のDocker secret等のファイルパス）

ユーザー登録・パスワード変更の認証メールと、試合取得成功メールも同じSMTP設定を使うため、バックエンドの更新時には必ず設定を併せて反映する。

Docker Composeの設定例（`api-test` に追加し、実ファイルはサーバー上に作成する）：

```yaml
services:
  api-test:
    environment:
      SMTP_USER_FILE: /run/secrets/smtp_user
      SMTP_PASSWORD_FILE: /run/secrets/smtp_password
    secrets:
      - app
      - smtp_user
      - smtp_password
secrets:
  smtp_user:
    file: ./secrets/smtp-user.txt
  smtp_password:
    file: ./secrets/smtp-password.txt
```

既存の他の環境変数・secret指定は残す。認証情報ファイルは管理者だけが読める権限で作成する。Yahoo側の外部メールソフト利用設定も確認する。設定変更後は更新したバックエンドを再作成・起動する。

## メール未送信の診断

backendディレクトリで `dart run tool_check_mail.dart` を実行すると、設定されたSMTPへのTLS接続と認証だけを検査する。宛先は指定せず、メールを送信しない。認証情報や生のSMTP応答は表示しない。

API例外時は送信結果をサーバーの標準エラーログへ記録する。認証・DNS/接続・TLS・タイムアウト・設定不足を区別し、SMTPが受付成功した場合も受信箱への到着を保証する表現は使わない。通知に失敗しても元のAPIエラー処理は継続する。

cronがAPIへ接続できない場合やタイムアウトした場合、API内の例外通知は発火しない。cronランナーは現在、ローカルログへ記録するだけで別途メールは送信しない。

## setup-smtp.shの対応判定

Ubuntuのセットアップは`docker exec "$id" grep -aq SMTP_PASSWORD_FILE /server`で対応版を判定する。以前は環境変数名を動的に組み立てていたため、機能があってもAOTバイナリにキー名が残らず判定に失敗していた。`SMTP_USER_FILE`と`SMTP_PASSWORD_FILE`を実際の設定読み込み箇所に明示し、コンパイル後にも両方が存在することを確認する。認証情報そのものは含めない。

修正版をmainへpushした後は、Ubuntuの自動デプロイ完了を待ってから`sudo bash setup-smtp.sh`を再実行する。約90秒は更新確認の間隔であり、ビルド完了までの追加時間が必要。

## 稼働APIコンテナ内でのメール未送信診断

設定ファイルが読み取れても、SMTP認証やTLS接続が成功するとは限らない。診断対応版を通常デプロイした後、Ubuntuで次を実行する。

```sh
sudo docker exec -e KOKO_SMTP_CHECK_ONLY=1 yakyuujapan-api-test-1 /server
```

同じAPI実行ファイル・SMTP環境変数・secret・ネットワークを使い、DB・HTTPサーバー・定期処理を起動せずTLS接続と認証だけを検査する。メールは送信しない。設定不足・認証失敗・接続失敗・TLS失敗・タイムアウトを区別し、認証情報や生のSMTP応答は表示しない。

実際の登録・変更で送信に失敗した場合は、`認証メール送信失敗 purpose=register/password:`から始まる分類ログを標準エラーへ記録する。認証成功後でも送信要求が拒否される場合があるため、その際はこの分類ログを確認する。

## MacのデバッグAPIで送信する場合

UbuntuのDocker secretはMacのAPIには引き継がれない。Macのターミナルで次を一度実行する。

```sh
cd /Users/standapp/StudioProjects/Koko/backend
bash setup-local-smtp.sh
```

Yahoo SMTPのユーザー名とパスワードを対話入力する（パスワードは非表示）。スクリプトは無視対象の`.secrets/`へ600権限で保存し、既存のDB設定を保ったまま`.env.local`へ`SMTP_USER_FILE`・`SMTP_PASSWORD_FILE`を追加する。その後、メールを送らず接続・認証だけを確認する。成功したらMacのAPIを再起動し、画面から認証コードを再送する。

メール処理はカレントディレクトリの`.env.local`、または`backend/.env.local`を読む。別のファイルを使う場合は`SMTP_CONFIG_FILE`で指定する。ファイル内の相対secretパスは設定ファイルの場所を基準に解決する。プロセスの環境変数はローカル設定より優先するため、古い`SMTP_USER`・`SMTP_PASSWORD`をシェルや起動構成に残さない。本番のDocker secretによる送信設定はそのまま利用できる。

## 認証メールが未着の場合

認証コード入力画面へ進むのはSMTPが送信を受け付けた後であり、受信箱への到着確認ではない。パスワード変更の宛先はログイン中ユーザーの登録メールアドレスで、SMTP認証アカウントやエラー通知先を使い回さない。画面に送信先を表示する。成功時は`認証メール: SMTP受付成功 purpose=register/password`を標準エラーへ記録し、メールアドレス・認証コード・パスワードは出力しない。未着時は宛先の迷惑メール・すべてのメールと、送信元に返った配信エラーを確認する。
