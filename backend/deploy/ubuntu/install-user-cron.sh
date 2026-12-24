#!/usr/bin/env bash
set -euo pipefail
umask 077
unit_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
base_url=''
check_only=0
while (($#)); do
  case "$1" in
    --base-url) base_url="${2:?--base-url requires a URL}"; shift 2 ;;
    --check) check_only=1; shift ;;
    *) echo 'Usage: install-user-cron.sh --base-url http://127.0.0.1:PORT [--check]' >&2; exit 64 ;;
  esac
done
if [[ ! "$base_url" =~ ^https?://[^[:space:]]+$ || "$base_url" == *'@'* || "$base_url" == *'?'* || "$base_url" == *'#'* ]]; then
  echo 'Specify an HTTP(S) base URL without credentials, query or fragment.' >&2
  exit 64
fi
for command in crontab flock timeout curl timedatectl; do
  command -v "$command" >/dev/null || { echo "Missing command: $command" >&2; exit 1; }
done
timezone=$(timedatectl show --property=Timezone --value)
case "$timezone" in
  Asia/Tokyo)
    game_hours='0,13-23'; early_hours='1-12'; stats_hours='0,16-23' ;;
  UTC|Etc/UTC)
    game_hours='4-15'; early_hours='0-3,16-23'; stats_hours='7-15' ;;
  *) echo "Unsupported cron timezone: $timezone; use the explicit-UTC systemd timers instead." >&2; exit 1 ;;
esac
script_dir="${XDG_DATA_HOME:-$HOME/.local/share}/koko-scheduler"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/koko"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/koko-scheduler"
# These paths are embedded in a crontab command, not interpreted as shell code.
case "$script_dir" in *[!a-zA-Z0-9_./-]*) echo 'Use a scheduler installation path without spaces or shell metacharacters.' >&2; exit 64 ;; esac
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
if ! LC_ALL=C crontab -l > "$temporary/previous" 2> "$temporary/error"; then
  if ! grep -q 'no crontab for' "$temporary/error"; then cat "$temporary/error" >&2; exit 1; fi
fi
awk '/^# BEGIN KOKO SCHEDULER$/ {skip=1;next} /^# END KOKO SCHEDULER$/ {skip=0;next} !skip {print}' \
  "$temporary/previous" > "$temporary/next"
cat >> "$temporary/next" <<EOF
# BEGIN KOKO SCHEDULER
# Host timezone: $timezone. Preserve the former Render/GitHub UTC schedule.
*/3 $game_hours * * * /bin/bash $script_dir/run-user-job.sh games
1-58/3 $game_hours * * * /bin/bash $script_dir/run-user-job.sh games-mlb
*/3 $early_hours * * * /bin/bash $script_dir/run-user-job.sh games-mlb
2 $stats_hours * * * /bin/bash $script_dir/run-user-job.sh stats-team
2 $stats_hours * * * /bin/bash $script_dir/run-user-job.sh stats-team-mlb
13,43 $stats_hours * * * /bin/bash $script_dir/run-user-job.sh stats-player
13,43 $stats_hours * * * /bin/bash $script_dir/run-user-job.sh stats-player-mlb
# END KOKO SCHEDULER
EOF
bash -n "$unit_dir/run-user-job.sh" "$unit_dir/../../scripts/cron_ping.sh"
if ((check_only)); then cat "$temporary/next"; exit 0; fi
systemctl is-active --quiet cron || { echo 'The Ubuntu cron service is not running.' >&2; exit 1; }
curl -fsS --connect-timeout 5 --max-time 10 "${base_url%/}/healthz" >/dev/null
mkdir -p "$script_dir" "$config_dir" "$state_dir"
install -m 700 "$unit_dir/run-user-job.sh" "$script_dir/run-user-job.sh"
install -m 700 "$unit_dir/../../scripts/cron_ping.sh" "$script_dir/cron_ping.sh"
printf 'PING_BASE_URL=%q\n' "${base_url%/}" > "$config_dir/scheduler.env"
chmod 600 "$config_dir/scheduler.env"
cp "$temporary/previous" "$state_dir/crontab.before-$(date -u +%Y%m%dT%H%M%SZ).txt"
crontab "$temporary/next"
echo "Installed Koko cron jobs for $(id -un), timezone $timezone, backend ${base_url%/}"
crontab -l
