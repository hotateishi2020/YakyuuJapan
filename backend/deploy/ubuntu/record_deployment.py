#!/usr/bin/env python3
"""Publish non-sensitive metadata only after a successful deployment."""
import datetime as dt
import json
import os
from pathlib import Path
import re
import sys
import tempfile


def record(site, commit, web=None, api=None, deployed_at=None):
    if not re.fullmatch(r'[0-9a-f]{40}', commit):
        raise ValueError('Invalid commit')
    timestamp = deployed_at or dt.datetime.now(dt.timezone.utc)
    if timestamp.tzinfo is None:
        raise ValueError('Timezone required')
    payload = {'version': 1, 'deployed_at': timestamp.astimezone(dt.timezone.utc).isoformat(),
               'commit': commit}
    if web is not None and api is not None:
        payload['components'] = {'web': bool(web), 'api': bool(api)}
    site = Path(site)
    # A typo must not create a new, unrelated publishing directory.
    if not site.is_dir():
        raise ValueError('Publishing directory missing')
    fd, temporary = tempfile.mkstemp(prefix='.deployment-', dir=site)
    try:
        with os.fdopen(fd, 'w') as output:
            json.dump(payload, output)
            output.flush()
            os.fsync(output.fileno())
            os.fchmod(output.fileno(), 0o644)
        os.replace(temporary, site / 'deployment.json')
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


if __name__ == '__main__':
    if len(sys.argv) != 5 or any(x not in ('0', '1') for x in sys.argv[3:]):
        raise SystemExit('Usage: record_deployment.py SITE COMMIT WEB_CHANGED API_CHANGED')
    record(sys.argv[1], sys.argv[2], sys.argv[3] == '1', sys.argv[4] == '1')
