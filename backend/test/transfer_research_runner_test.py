import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('worker', Path(__file__).resolve().parents[1] / 'deploy/ubuntu/transfer-research.py')
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)


class WorkerTest(unittest.TestCase):
    def context(self):
        return {'date': '2026-12-25', 'season': 2026, 'teams': ['阪神'], 'candidates': [],
                'schema': {'properties': {'events': {}}}}

    def test_uses_search_readonly_and_only_posts_successful_new_output(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            token = root / 'token'; token.write_text('a' * 48)
            calls = []
            def api(base, secret, path, data=None):
                calls.append((path, data))
                return self.context() if data is None else {'accepted': 0, 'rejected': []}
            def execute(command, **kwargs):
                self.assertIn('--search', command)
                self.assertIn('--ignore-user-config', command)
                self.assertIn('shell_tool', command)
                self.assertIn('multi_agent', command)
                self.assertEqual(command[command.index('--sandbox') + 1], 'read-only')
                self.assertNotIn('TRANSFER_RESEARCH_TOKEN', kwargs['env'])
                self.assertNotIn('SMTP_PASSWORD', kwargs['env'])
                Path(command[command.index('--output-last-message') + 1]).write_text('{"events":[]}')
            with patch.object(worker, 'api', side_effect=api), patch.object(worker.subprocess, 'run', side_effect=execute), patch.dict(os.environ, {'TRANSFER_RESEARCH_TOKEN': 'secret', 'SMTP_PASSWORD': 'secret'}):
                worker.run('http://127.0.0.1:18080', token, 'codex', root / 'state')
            self.assertEqual(calls[-1], ('/internal/transfer-research/ingest', {'events': []}))
            self.assertTrue((root / 'state/last-result.json').exists())

    def test_failure_never_posts_old_output(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            token = root / 'token'; token.write_text('a' * 48)
            with patch.object(worker, 'api', return_value=self.context()) as api, patch.object(worker.subprocess, 'run', side_effect=subprocess.TimeoutExpired('codex', 600)):
                with self.assertRaises(subprocess.TimeoutExpired):
                    worker.run('http://127.0.0.1:18080', token, 'codex', root / 'state')
            self.assertEqual(api.call_count, 1)
            self.assertFalse((root / 'state/last-result.json').exists())

    def test_installer_preserves_existing_jobs_and_is_idempotent(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / 'bin'; binary.mkdir()
            (root / '.config/koko').mkdir(parents=True)
            (root / '.config/koko/transfer-research.token').write_text('a' * 48)
            cron = root / 'cron'; cron.write_text('5 * * * * old-job\n')
            scripts = {
                'codex': '#!/bin/sh\nif [ "$1" = exec ]; then echo --ignore-user-config; fi\n',
                'crontab': '#!/bin/sh\nif [ "$1" = -l ]; then cat "$FAKE_CRON"; else cp "$1" "$FAKE_CRON"; fi\n',
            }
            for name, text in scripts.items():
                path = binary / name; path.write_text(text); path.chmod(0o700)
            (binary / 'python3').symlink_to(sys.executable)
            env = {**os.environ, 'HOME': str(root), 'PATH': str(binary) + ':' + os.environ['PATH'], 'FAKE_CRON': str(cron)}
            installer = Path(__file__).resolve().parents[1] / 'deploy/ubuntu/install-transfer-research.sh'
            for _ in range(2):
                subprocess.run(['bash', str(installer)], env=env, check=True, stdout=subprocess.DEVNULL)
            lines = cron.read_text().splitlines()
            self.assertIn('5 * * * * old-job', lines)
            jobs = [line for line in lines if line.startswith('*/10')]
            self.assertEqual(len(jobs), 1)
            command = jobs[0].split(' ', 5)[5]
            subprocess.run(['bash', '-n', '-c', command], check=True)

    def test_credentials_not_sent_over_nonlocal_http(self):
        with patch.object(worker, 'api') as api:
            with self.assertRaises(ValueError):
                worker.run('http://example.com', Path('/unused'), 'codex', Path('/unused'))
            api.assert_not_called()


if __name__ == '__main__':
    unittest.main()
