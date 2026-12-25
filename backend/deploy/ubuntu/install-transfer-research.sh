#!/usr/bin/env bash
set -euo pipefail
umask 077
# Explicit local installation; never run remotely from the coding workflow.
base_url="${1:-http://127.0.0.1:18080}"
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
worker="$HOME/.local/share/koko-scheduler/transfer-research.py"
token_file="$HOME/.config/koko/transfer-research.token"
state="$HOME/.local/state/koko-transfer-research"
codex_bin=$(command -v codex)
python_bin=$(command -v python3)
for path in "$worker" "$token_file" "$state" "$codex_bin" "$python_bin" "$base_url"; do
  case "$path" in *[!a-zA-Z0-9_./:~-]*) echo 'Unsupported path or URL characters' >&2; exit 64 ;; esac
done
[[ -f "$token_file" ]] || { echo "Create $token_file and set the matching TRANSFER_RESEARCH_TOKEN in the API container first." >&2; exit 1; }
"$codex_bin" exec --help | grep -q -- '--ignore-user-config' || { echo 'Update Codex CLI to a version supporting --ignore-user-config.' >&2; exit 1; }
"$codex_bin" login status >/dev/null
mkdir -p "$(dirname "$worker")" "$state"
chmod 700 "$state"
chmod 600 "$token_file"
install -m 700 "$script_dir/transfer-research.py" "$worker"
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
if ! crontab -l > "$temporary/before" 2> "$temporary/error"; then
  grep -q 'no crontab for' "$temporary/error" || { cat "$temporary/error" >&2; exit 1; }
fi
cp "$temporary/before" "$state/crontab.before-$(date -u +%Y%m%dT%H%M%SZ).txt"
sed '/^# BEGIN KOKO TRANSFER RESEARCH$/,/^# END KOKO TRANSFER RESEARCH$/d' "$temporary/before" > "$temporary/next"
cat >> "$temporary/next" <<CRON
# BEGIN KOKO TRANSFER RESEARCH
*/10 * * * * PATH="$(dirname "$codex_bin"):$(dirname "$python_bin"):/usr/local/bin:/usr/bin:/bin" /bin/bash -c 'umask 077; [ ! -f "$state/worker.log" ] || [ \$(wc -c < "$state/worker.log") -le 5242880 ] || mv -f "$state/worker.log" "$state/worker.log.1"; "$python_bin" "$worker" --base-url "$base_url" --token-file "$token_file" --codex "$codex_bin" >> "$state/worker.log" 2>&1'
# END KOKO TRANSFER RESEARCH
CRON
crontab "$temporary/next"
echo 'Installed transfer research every 10 minutes. Other cron entries are preserved.'
