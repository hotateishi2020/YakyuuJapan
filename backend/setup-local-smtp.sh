#!/usr/bin/env bash
# Configure this Mac only. Never copies credentials to Git or sends test mail.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
command -v dart >/dev/null || { echo 'dart がPATHに必要です。'; exit 1; }
if [ ! -t 0 ]; then echo 'Macのターミナルから実行してください。'; exit 1; fi
read -r -p 'Yahoo SMTP user: ' smtp_user
read -r -s -p 'Yahoo SMTP password: ' smtp_password
printf '\n'
read -r -s -p '再入力: ' smtp_confirm
printf '\n'
if [ -z "$smtp_user" ] || [ -z "$smtp_password" ] || [ "$smtp_password" != "$smtp_confirm" ]; then
  echo '入力が空か、パスワードが一致しません。設定は変更していません。'; exit 1
fi
mkdir -p .secrets
chmod 700 .secrets
printf '%s' "$smtp_user" > .secrets/smtp-user
printf '%s' "$smtp_password" > .secrets/smtp-password
chmod 600 .secrets/smtp-user .secrets/smtp-password
unset smtp_user smtp_password smtp_confirm
python3 - <<'PY'
from pathlib import Path
p=Path('.env.local')
keys={'SMTP_USER','SMTP_PASSWORD','SMTP_USER_FILE','SMTP_PASSWORD_FILE'}
lines=p.read_text().splitlines() if p.exists() else []
def keep(line):
    key=line.strip().removeprefix('export ').partition('=')[0].strip()
    return key not in keys
lines=[line for line in lines if keep(line)]
lines.extend(['SMTP_USER_FILE=.secrets/smtp-user','SMTP_PASSWORD_FILE=.secrets/smtp-password'])
p.write_text('\n'.join(lines)+'\n')
p.chmod(0o600)
PY
# Check the saved files, independently of old shell credential overrides.
env -u SMTP_USER -u SMTP_PASSWORD -u SMTP_USER_FILE -u SMTP_PASSWORD_FILE -u SMTP_CONFIG_FILE dart run tool_check_mail.dart
echo 'MacのSMTP設定を保存しました。バックエンドを再起動してください。'
