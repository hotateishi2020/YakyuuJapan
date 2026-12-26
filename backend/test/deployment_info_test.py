import datetime as dt
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

scripts = Path(__file__).resolve().parents[1] / 'deploy/ubuntu'
sys.path.insert(0, str(scripts))
from record_deployment import record
from install_deployment_info import install, MARKER


class DeploymentInfoTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.site = self.root / 'site'; self.site.mkdir()
        self.deploy = self.root / 'deploy'; self.deploy.mkdir()
        self.state = self.root / 'state'; self.state.mkdir()
        self.script = self.deploy / 'deploy.sh'
        self.script.write_text('''#!/bin/bash
set -euo pipefail
base="%s"
site="%s"
rev="$1"
web="$2"
api="$3"
if [[ ${FAIL_DEPLOY:-0} == 1 ]]; then exit 1; fi
echo "Deployed $rev"
''' % (self.deploy, self.site))
        self.script.chmod(0o755)

    def test_success_only_and_api_only_deployment_updates(self):
        install(self.deploy, self.state, self.site)
        subprocess.run(['bash', str(self.script), 'a' * 40, '1', '1'], check=True, stdout=subprocess.DEVNULL)
        target = self.site / 'deployment.json'
        first = target.read_bytes()
        failure = subprocess.run(['bash', str(self.script), 'b' * 40, '1', '1'], env={**os.environ, 'FAIL_DEPLOY': '1'})
        self.assertNotEqual(failure.returncode, 0)
        self.assertEqual(target.read_bytes(), first)
        subprocess.run(['bash', str(self.script), 'b' * 40, '0', '1'], check=True, stdout=subprocess.DEVNULL)
        data = json.loads(target.read_text())
        self.assertEqual(data['commit'], 'b' * 40)
        self.assertEqual(data['components'], {'web': False, 'api': True})
        self.assertIsNotNone(dt.datetime.fromisoformat(data['deployed_at']).tzinfo)

    def test_seed_uses_actual_success_record_mtime_and_install_is_idempotent(self):
        current = self.state / 'current'; current.write_text('c' * 40)
        stamp = dt.datetime(2026, 12, 26, 1, 2, 3, tzinfo=dt.timezone.utc)
        os.utime(current, (stamp.timestamp(), stamp.timestamp()))
        install(self.deploy, self.state, self.site)
        target = self.site / 'deployment.json'; initial = target.read_bytes()
        install(self.deploy, self.state, self.site)
        self.assertEqual(target.read_bytes(), initial)
        self.assertEqual(json.loads(initial)['deployed_at'], stamp.isoformat())
        self.assertEqual(self.script.read_text().count(MARKER), 1)
        self.assertEqual(len(list(self.deploy.glob('deploy.sh.before-metadata-*'))), 1)

    def test_invalid_commit_does_not_replace_previous_success(self):
        record(self.site, 'a' * 40)
        target = self.site / 'deployment.json'; old = target.read_bytes()
        with self.assertRaises(ValueError): record(self.site, 'not-a-commit')
        self.assertEqual(target.read_bytes(), old)
        self.assertEqual(list(self.site.glob('.deployment-*')), [])

    def test_unrecognized_deployer_is_left_unchanged(self):
        self.script.write_text('unknown deployment implementation')
        with self.assertRaises(ValueError): install(self.deploy, self.state, self.site)
        self.assertEqual(self.script.read_text(), 'unknown deployment implementation')


if __name__ == '__main__':
    unittest.main()
