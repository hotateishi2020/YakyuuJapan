#!/usr/bin/env bash
set -euo pipefail

unit_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
script="$unit_dir/../../scripts/cron_ping.sh"
base_url=''
check_only=0
enable=1
while (($#)); do
  case "$1" in
    --base-url) base_url="${2:?--base-url requires a URL}"; shift 2 ;;
    --check) check_only=1; shift ;;
    --no-enable) enable=0; shift ;;
    *) echo 'Usage: install-scheduler.sh [--check] [--base-url http://127.0.0.1:PORT] [--no-enable]' >&2; exit 64 ;;
  esac
done

bash -n "$script"
for job in games games-mlb stats-team stats-team-mlb stats-player stats-player-mlb; do
  [[ -f "$unit_dir/koko-$job.timer" ]]
  PING_BASE_URL=http://127.0.0.1:8080 CRON_JOB="$job" PING_DRY_RUN=1 bash "$script"
done
if command -v systemd-analyze >/dev/null; then
  while IFS= read -r calendar; do
    systemd-analyze calendar "${calendar#OnCalendar=}" >/dev/null
  done < <(sed -n '/^OnCalendar=/p' "$unit_dir"/*.timer)
  SYSTEMD_UNIT_PATH="$unit_dir:" systemd-analyze verify "$unit_dir"/*.service "$unit_dir"/*.timer
fi
if ((check_only)); then
  echo 'Scheduler files checked; nothing installed or called.'
  exit 0
fi

[[ "$(uname -s)" == Linux ]] || { echo 'Install on the Ubuntu host.' >&2; exit 1; }
[[ "$EUID" == 0 ]] || { echo 'Run this installer with sudo.' >&2; exit 1; }
for command in systemctl systemd-analyze curl install; do
  command -v "$command" >/dev/null || { echo "Missing command: $command" >&2; exit 1; }
done
if [[ -n "$base_url" ]]; then
  if [[ ! "$base_url" =~ ^https?://[^[:space:]]+$ || "$base_url" == *'@'* || "$base_url" == *'?'* || "$base_url" == *'#'* ]]; then
    echo 'Use an HTTP(S) base URL without credentials, query or fragment.' >&2
    exit 64
  fi
elif [[ ! -f /etc/koko/scheduler.env ]]; then
  echo 'First install requires --base-url with the Ubuntu backend port.' >&2
  exit 64
fi

install -d -m 755 /usr/local/lib/koko-scheduler /etc/koko
install -m 755 "$script" /usr/local/lib/koko-scheduler/cron_ping.sh
if [[ -n "$base_url" ]]; then
  temporary=$(mktemp)
  trap 'rm -f "$temporary"' EXIT
  printf 'PING_BASE_URL=%s\n' "${base_url%/}" > "$temporary"
  install -m 600 "$temporary" /etc/koko/scheduler.env
fi
install -m 644 "$unit_dir"/*.service "$unit_dir"/*.timer /etc/systemd/system/
systemctl daemon-reload
timers=(koko-games.timer koko-games-mlb.timer koko-stats-team.timer koko-stats-team-mlb.timer koko-stats-player.timer koko-stats-player-mlb.timer)
if ((enable)); then
  systemctl enable --now "${timers[@]}"
  systemctl list-timers --all --no-pager 'koko-*'
else
  echo 'Installed. Timers were not newly enabled; existing enabled timers retain their state.'
fi
