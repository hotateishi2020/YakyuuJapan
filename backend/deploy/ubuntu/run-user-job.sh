#!/usr/bin/env bash
set -euo pipefail
umask 077
job="${1:-}"
case "$job" in
  games|games-mlb|stats-team|stats-team-mlb|stats-player|stats-player-mlb) ;;
  *) echo 'Unknown scheduler job' >&2; exit 64 ;;
esac
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/koko"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/koko-scheduler"
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$state_dir"
exec 9>"$state_dir/$job.lock"
# Keep the lock through retries; the next cron invocation skips the same job.
flock -n 9 || exit 0
log="$state_dir/$job.log"
if [[ -f "$log" ]] && (( $(wc -c < "$log") > 5242880 )); then
  mv -f "$log" "$log.1"
fi
exec >>"$log" 2>&1
source "$config_dir/scheduler.env"
export PING_BASE_URL
export CRON_JOB="$job"
result=0
timeout --signal=TERM --kill-after=30s 65m /bin/bash "$script_dir/cron_ping.sh" || result=$?
printf '[%s] exit_status=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$result"
exit "$result"
