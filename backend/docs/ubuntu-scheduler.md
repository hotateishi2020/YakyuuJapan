# Ubuntuの定期処理

Render Cron Jobsの試合取得とGitHub Actionsの成績取得を、Ubuntuホストのユーザーcronへ移す。Docker運用でもホストから公開済みのローカルポートへアクセスするため、コンテナ内へのcron追加は不要。管理者権限を使える環境向けには、代替のsystemdタイマーも用意する。両方を同時に有効化しない。

## 移行するスケジュール

| ジョブ | 日本時間 | 呼び出し先 |
| --- | --- | --- |
| NPB試合 | 13時〜翌0時台、毎時0分から3分間隔 | `/fetchGamesNPB` |
| MLB試合 | 13時〜翌0時台は毎時1分から3分間隔、1〜12時台は毎時0分から3分間隔 | `/fetchGamesMLB` |
| NPBチーム成績 | 16時〜翌0時台、毎時2分 | `/fetchStatsTeamNPB` |
| MLBチーム成績 | 同上 | `/fetchStatsTeamMLB` |
| NPB選手成績 | 16時〜翌0時台、毎時13分・43分 | `/fetchStatsPlayerNPB` |
| MLB選手成績 | 同上 | `/fetchStatsPlayerMLB` |

### シーズンオフとアプリ内処理

NPB・MLBの当日試合取得は、DBの日本シリーズ／ワールドシリーズの4勝目で確定した最終戦の翌日から、翌シーズンのオープン戦初日の前日まで停止する。最終戦当日は結果の取得を続ける。cron入口と当日の短周期取得の両方に適用し、開幕日未登録時は停止を維持する。オープン戦日程を発見する未来日程の確認は継続し、近日日程の確認でも停止期間の当日は取得しない。MLBのスプリングトレーニングはOPとして登録し、旧データのNM/EXも再開判定の対象とする。

選手詳細の定期集計と未集計補完は6時間ごと。動画フィードは起動時に非同期で更新し、その後は1時間ごとに更新する。これらはcronではなくバックエンド内のタイマーで、変更の適用にはバックエンドの更新・再起動が必要。

ユーザーcronのインストーラーはUbuntuホストのタイムゾーンを確認し、Asia/TokyoまたはUTCに合わせて旧設定と同じ時刻へ変換する。他のタイムゾーンは誤登録を避けるため停止する。systemd版はUTC時刻を明示し、MLBのRenderジョブ2本を1個のタイマーにまとめる。

## ユーザーcronでの設定・起動（設置済みの方式）

実機ではホストの `http://127.0.0.1:18080/healthz` でバックエンドへ疎通でき、cronサービスが自動起動することを確認した。sudo権限・ログイン状態・SSH接続の維持は不要。

```sh
bash backend/deploy/ubuntu/install-user-cron.sh --base-url http://127.0.0.1:18080 --check
bash backend/deploy/ubuntu/install-user-cron.sh --base-url http://127.0.0.1:18080
crontab -l
tail -n 20 ~/.local/state/koko-scheduler/games.log
```

6種類の処理を7行で登録する（MLB試合は時間帯別に2行）。`# BEGIN KOKO SCHEDULER` から `# END KOKO SCHEDULER` の区間だけを更新し、他のcron行を保持する。更新前のcrontabも `~/.local/state/koko-scheduler/crontab.before-*.txt` へ退避する。

- 実行ファイル：`~/.local/share/koko-scheduler/cron_ping.sh` と `run-user-job.sh`
- 呼び出し先：`~/.config/koko/scheduler.env`
- ログ・ロック：`~/.local/state/koko-scheduler/`

同じジョブが実行中なら `flock` で後続をスキップする。ログはジョブ別に保存し、5MiBを超えると前回分1個を残して切り替える。終了コードを記録し、65分で実行を打ち切る。再登録は同じインストーラーで行う。停止は `crontab -e` で上記マーカー間を削除する。他の行を消す `crontab -r` は使わない。ホストのタイムゾーンを変更した際は再登録する。

Ubuntu実機で、タイムゾーンの時刻変換・他ジョブの保持・再登録・同一ジョブの重複起動防止等の7テストが成功した。NPB試合はcronによる自動起動と正常終了、MLB試合は手動での正常終了を確認した。シーズンオフのNPBは `offseason` を正常応答として返す。データ取得先のDNS障害はAPIのHTTPエラーとしてログへ残る。

### APIコンテナからの外部接続

移行先の `api-test` は `internal: true` のDB用ネットワークだけに接続されており、Yahooの名前解決に失敗していた。Ubuntuホスト自体の名前解決とHTTPS接続は正常だった。

サーバー上の `~/apps/YakyuuJapan/migration/compose.test.yaml` のAPIネットワーク指定を、バックアップを作成した上で次のように変更し、Compose全体の構文・DBの分離を確認した。

```yaml
services:
  api-test:
    networks: [database, default]
```

DBサービスは従来どおり `database` だけに接続し、`database` の `internal: true` も維持する。APIの公開ポートは追加しない。稼働中コンテナへ再起動なしで反映するコマンドは以下（sudo認証が必要）。以後のCompose再作成時は設定ファイルから反映される。

```sh
sudo docker network connect yakyuujapan_default yakyuujapan-api-test-1
```

既に接続済みなら重ねて接続する必要はない。反映後は `/fetchStatsTeamMLB` と `/fetchStatsPlayerMLB` の取得結果・ジョブログを確認する。

## systemdでの設定・起動（代替方式）

Ubuntu上で、この変更を含むリポジトリから実行する。待受ポートを実際の値に合わせる。Dart直接起動の既定は8080、`backend/Dockerfile`の既定は10000。Dockerの場合はホスト側に公開したポートを使う。

```sh
# ファイル・systemd構文だけを検証。APIを呼ばずインストールもしない。
bash backend/deploy/ubuntu/install-scheduler.sh --check

# 例：Ubuntuの127.0.0.1:8080でバックエンドが稼働している場合。
sudo bash backend/deploy/ubuntu/install-scheduler.sh --base-url http://127.0.0.1:8080
```

インストーラーは以下を配置し、6個のタイマーを自動起動・再起動後の起動対象にする。

- `/usr/local/lib/koko-scheduler/cron_ping.sh`
- `/etc/koko/scheduler.env`（rootのみ読み書き。呼び出し先URL）
- `/etc/systemd/system/koko-job@.service`
- `/etc/systemd/system/koko-*.timer`

設定を先に配置するだけなら `--no-enable` を付ける。既に有効なタイマーを停止するオプションではない。再実行時に `--base-url` を省略すると既存のURL設定を保持する。

```sh
sudo systemctl list-timers --all 'koko-*'
sudo systemctl start koko-job@games.service
sudo journalctl -u 'koko-job@*' --since today
```

手動起動は実際にデータ取得を行う。同じジョブが実行中ならsystemdは重ねて起動しない。HTTPエラーはサービスの失敗として残り、取得結果は既存のサーバー処理ログにも記録する。リトライ時間には上限を設け、サービス全体も65分で終了する。停止中の実行分は起動後にまとめて再生せず、次の予定時刻から再開する。

アプリ内の選手成績・戦力・高校野球・表示用スナップショット等の定期処理は、バックエンド起動時に登録されるためそのまま動く。バックエンド自体も既存のsystemdサービスまたはDockerの再起動設定で常駐させる。今回のタイマーはバックエンドを起動するサービスではない。削除済みのOpenAI API処理は復活させない。

## 旧環境の停止

Ubuntuで設定検証とバックエンドへの疎通を確認してから、Renderの以下3個のCron Jobをダッシュボードで停止または削除する。

- `koko-fetch-games-day`
- `koko-fetch-games-mlb-day`
- `koko-fetch-games-mlb-early`

`render.yaml` は定期ジョブのない状態に変更済みだが、既に作られたRenderリソースの停止を保証するものではない。`.github/workflows/ping.yml` は定期実行を削除し、手動実行だけを残す。GitHub Actions側の反映には変更をデフォルトブランチへ反映する。切替中の二重実行を避けるには、旧ジョブを止めた後にUbuntuタイマーを有効化する。切替後は旧ジョブを再開しない。

## 停止・更新

```sh
sudo systemctl disable --now koko-games.timer koko-games-mlb.timer \
  koko-stats-team.timer koko-stats-team-mlb.timer \
  koko-stats-player.timer koko-stats-player-mlb.timer
```

タイマー停止だけでは実行中のサービスを中断しない。必要な場合は対象の `koko-job@<ジョブ名>.service` も停止する。設定の更新はインストーラーを再実行する。

systemd仕様：[calendarの時刻・タイムゾーン](https://www.freedesktop.org/software/systemd/man/latest/systemd.time.html)、[タイマーと実行中サービスの扱い](https://www.freedesktop.org/software/systemd/man/latest/systemd.timer.html)。

## ストーブリーグのAI調査

Codex CLIによる10分ごとのニュース調査は、上記6ジョブとは独立したユーザーcronとして用意する。CLIログインとAPIコンテナの専用トークン設定が必要なため、通常デプロイ後に一度登録する。コーディング中にUbuntuへ直接反映しない。詳細は[transfer-research.md](transfer-research.md)。

### HOMEと年跨ぎカレンダーの表示ビュー

スクレイピング処理とAPI内の定期ワーカーを別運用する構成でも、未作成の`home`・`schedule`表示ビューはAPIが既存データから補完する。HOMEは日本時間の日付変更も検査する。補完にはDBのアドバイザリロックを使い、同じビューの同時作成を避ける。外部サイトへの取得処理は起動しない。

年末の週間表示は翌年のNPB・MLB日程も要求するため、当年分だけを作成すると翌年分が`pending`になっていた。カレンダー画面は`pending`時に間隔を空けて最大4回再確認する。HOMEには取得済みのイベント一覧を表示し、年間日程の要求はカレンダーボタンを押してから行う。

HOMEの`game_information_visible`は既存の当日試合取得と同じシーズン判定を使う。NPB・MLBがともにポストシーズン終了翌日から翌年のオープン戦／春季試合開始前ならfalseにし、どちらかがシーズン中ならtrueにする。判定フィールドを持たない旧HOMEビューは次回読み取り時に補完する。

柳田悠岐の2026年11月20日の契約更改は、出典付き補完情報を`shared/lib/npb_contract_updates.dart`で管理する。バックエンドの移籍データ反映とフロントの旧キャッシュ補正で同じ情報を使い、FA権保有情報の取得日が新しくても更改の確定を取り消さない。
