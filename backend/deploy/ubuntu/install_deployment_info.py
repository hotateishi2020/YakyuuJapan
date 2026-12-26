#!/usr/bin/env python3
"""One-time local installer for the existing Ubuntu deployer; no deployment."""
import argparse
import datetime as dt
import fcntl
import os
from pathlib import Path
import shutil
import tempfile
from record_deployment import record

MARKER = '# BEGIN KOKO DEPLOYMENT INFO'
HOOK = '''# BEGIN KOKO DEPLOYMENT INFO
python3 "$base/record_deployment.py" "$site" "$rev" "$web" "$api"
# END KOKO DEPLOYMENT INFO
'''


def install(deploy_dir, state_dir, site):
    deploy_dir, state_dir, site = map(Path, (deploy_dir, state_dir, site))
    target = deploy_dir / 'deploy.sh'
    source = Path(__file__).with_name('record_deployment.py')
    # Share the existing deployer's lock so patching/seeding cannot race success.
    with (state_dir / 'deploy.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        original = target.read_text()
        anchor = 'echo "Deployed $rev"'
        if MARKER not in original:
            if original.count(anchor) != 1:
                raise ValueError('Deployment success marker not found; no change made')
            backup = target.with_name('deploy.sh.before-metadata-' + dt.datetime.now(dt.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
            shutil.copy2(target, backup)
            fd, temporary = tempfile.mkstemp(prefix='.deploy-info-', dir=deploy_dir)
            try:
                with os.fdopen(fd, 'w') as output:
                    output.write(original.replace(anchor, HOOK + anchor))
                    output.flush(); os.fsync(output.fileno())
                    os.fchmod(output.fileno(), target.stat().st_mode & 0o777)
                if source.resolve() != (deploy_dir / 'record_deployment.py').resolve():
                    shutil.copy2(source, deploy_dir / 'record_deployment.py')
                os.replace(temporary, target)
            finally:
                if os.path.exists(temporary): os.unlink(temporary)
        else:
            if source.resolve() != (deploy_dir / 'record_deployment.py').resolve():
                shutil.copy2(source, deploy_dir / 'record_deployment.py')
        current = state_dir / 'current'
        if current.is_file() and not (site / 'deployment.json').exists():
            # Existing deploy.sh atomically writes this file after all health checks.
            record(site, current.read_text().strip(), deployed_at=dt.datetime.fromtimestamp(current.stat().st_mtime, dt.timezone.utc))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--deploy-dir', type=Path, default=Path('/usr/local/lib/yakyuu-deploy'))
    parser.add_argument('--state-dir', type=Path, default=Path('/var/lib/yakyuu-deploy'))
    parser.add_argument('--site', type=Path, default=Path('/home/atsuhiro/apps/YakyuuJapan/migration/web-preview'))
    args = parser.parse_args()
    try:
        install(args.deploy_dir, args.state_dir, args.site)
    except BlockingIOError:
        raise SystemExit('Deployment is running. Retry after completion.')
    print('Deployment completion metadata installed. No deployment or restart performed.')
