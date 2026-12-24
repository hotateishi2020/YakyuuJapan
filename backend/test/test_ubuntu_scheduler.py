"""Offline checks: python3 -m unittest discover -s backend/test -p test_ubuntu_scheduler.py"""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import shutil
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / 'backend/scripts/cron_ping.sh'
UNITS = ROOT / 'backend/deploy/ubuntu'
JOBS = {
    'games': '/fetchGamesNPB', 'games-mlb': '/fetchGamesMLB',
    'stats-team': '/fetchStatsTeamNPB', 'stats-team-mlb': '/fetchStatsTeamMLB',
    'stats-player': '/fetchStatsPlayerNPB', 'stats-player-mlb': '/fetchStatsPlayerMLB',
}


class SchedulerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        path = Path(self.tmp.name)
        self.record = path / 'curl.json'
        curl = path / 'curl'
        curl.write_text(f'#!{sys.executable}\n' +
                        'import json,os,sys\n' +
                        'open(os.environ["CURL_RECORD"],"w").write(json.dumps(sys.argv[1:]))\n' +
                        'sys.exit(int(os.environ.get("CURL_EXIT","0")))\n')
        curl.chmod(0o755)
        self.env = {**os.environ, 'PATH': f'{path}:{os.environ["PATH"]}',
                    'CURL_RECORD': str(self.record),
                    'PING_BASE_URL': 'http://127.0.0.1:18080/'}
        self.env.pop('PING_DRY_RUN', None)

    def run_job(self, job, **overrides):
        return subprocess.run(['bash', str(SCRIPT)], env={**self.env, 'CRON_JOB': job, **overrides},
                              text=True, capture_output=True)

    def test_every_job_uses_local_endpoint_and_scheduler_log_header(self):
        for job, endpoint in JOBS.items():
            with self.subTest(job=job):
                result = self.run_job(job)
                self.assertEqual(result.returncode, 0, result.stderr)
                args = json.loads(self.record.read_text())
                self.assertEqual(args[-1], f'http://127.0.0.1:18080{endpoint}')
                self.assertIn('X-Koko-Log-Source: scheduler', args)
                if job.startswith('stats-player'):
                    self.assertIn('--retry-max-time', args)
                    self.assertEqual(args[args.index('--retry-max-time') + 1], '1800')

    def test_failure_is_visible_to_systemd(self):
        self.assertEqual(self.run_job('games', CURL_EXIT='22').returncode, 22)

    def test_missing_target_and_unknown_job_never_call_curl(self):
        env = {**self.env, 'CRON_JOB': 'games'}
        env.pop('PING_BASE_URL')
        result = subprocess.run(['bash', str(SCRIPT)], env=env, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotEqual(self.run_job('unknown').returncode, 0)
        self.assertFalse(self.record.exists())

    def test_check_mode_never_changes_host_or_calls_api(self):
        result = subprocess.run(['bash', str(UNITS / 'install-scheduler.sh'), '--check'],
                                env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.record.exists())

    def test_full_day_utc_coverage_matches_previous_render_and_github_jobs(self):
        # Expand the supported systemd hour ranges/minute steps independently.
        def values(value, limit):
            result = set()
            for part in value.split(','):
                start, slash, step = part.partition('/')
                if '..' in start:
                    low, high = map(int, start.split('..'))
                else:
                    low, high = int(start), limit - 1 if slash else int(start)
                result.update(range(low, high + 1, int(step) if slash else 1))
            return result

        for job in JOBS:
            with self.subTest(job=job):
                text = (UNITS / f'koko-{job}.timer').read_text()
                self.assertIn(f'Unit=koko-job@{job}.service', text)
                self.assertIn('Persistent=false', text)
                actual = set()
                for hours, minutes in re.findall(r'OnCalendar=\*-\*-\* ([\d.,]+):([\d,/]+):00 UTC', text):
                    actual.update((h, m) for h in values(hours, 24) for m in values(minutes, 60))
                if job == 'games':
                    expected = {(h, m) for h in range(4, 16) for m in range(0, 60, 3)}
                elif job == 'games-mlb':
                    expected = {(h, m) for h in range(24) for m in
                                (range(1, 60, 3) if 4 <= h < 16 else range(0, 60, 3))}
                else:
                    expected = {(h, m) for h in range(7, 16) for m in
                                ([13, 43] if job.startswith('stats-player') else [2])}
                self.assertEqual(actual, expected)

    def mock_command(self, name, code):
        path = Path(self.tmp.name) / name
        path.write_text(f'#!{sys.executable}\n' + code)
        path.chmod(0o755)

    def test_user_cron_preserves_other_jobs_and_is_idempotent_in_both_timezones(self):
        path = Path(self.tmp.name)
        database = path / 'crontab.txt'
        unrelated = '5 2 * * * /usr/bin/true\n'
        self.mock_command('crontab',
            'import os,sys,pathlib\np=pathlib.Path(os.environ["CRON_DATABASE"])\n' +
            'if sys.argv[1]=="-l": print(p.read_text(),end="")\n' +
            'else: p.write_text(pathlib.Path(sys.argv[1]).read_text())\n')
        self.mock_command('timedatectl', 'import os\nprint(os.environ["MOCK_TIMEZONE"])\n')
        for command in ['flock', 'timeout', 'systemctl']:
            self.mock_command(command, 'pass\n')
        for timezone, offset in [('Asia/Tokyo', 9), ('UTC', 0)]:
            with self.subTest(timezone=timezone):
                database.write_text(unrelated)
                env = {**self.env, 'CRON_DATABASE': str(database), 'MOCK_TIMEZONE': timezone,
                       'XDG_DATA_HOME': str(path / 'data'), 'XDG_CONFIG_HOME': str(path / 'config'),
                       'XDG_STATE_HOME': str(path / 'state')}
                command = ['bash', str(UNITS / 'install-user-cron.sh'),
                           '--base-url', 'http://127.0.0.1:18080']
                for _ in range(2):
                    result = subprocess.run(command, env=env, capture_output=True, text=True)
                    self.assertEqual(result.returncode, 0, result.stderr)
                cron = database.read_text()
                self.assertTrue(cron.startswith(unrelated))
                self.assertEqual(cron.count('# BEGIN KOKO SCHEDULER'), 1)
                entries = [line.split() for line in cron.splitlines() if 'run-user-job.sh' in line]
                self.assertEqual(len(entries), 7)
                actual = {job: set() for job in JOBS}
                def expand(field, limit):
                    result = set()
                    for part in field.split(','):
                        span, _, step = part.partition('/')
                        first, last = (0, limit-1) if span == '*' else (
                            tuple(map(int, span.split('-'))) if '-' in span else (int(span), int(span)))
                        result.update(range(first, last+1, int(step or 1)))
                    return result
                for entry in entries:
                    actual[entry[-1]].update(((h-offset) % 24, m)
                        for h in expand(entry[1], 24) for m in expand(entry[0], 60))
                expected_games = {(h, m) for h in range(4, 16) for m in range(0, 60, 3)}
                expected_mlb = {(h, m) for h in range(24) for m in
                    (range(1, 60, 3) if 4 <= h < 16 else range(0, 60, 3))}
                self.assertEqual(actual['games'], expected_games)
                self.assertEqual(actual['games-mlb'], expected_mlb)
                for job in JOBS:
                    if job.startswith('stats-'):
                        self.assertEqual(actual[job], {(h, m) for h in range(7, 16)
                            for m in ([13, 43] if job.startswith('stats-player') else [2])})
                args = json.loads(self.record.read_text())
                self.assertEqual(args[-1], 'http://127.0.0.1:18080/healthz')

    @unittest.skipUnless(shutil.which('flock') and shutil.which('timeout'), 'Linux tools required')
    def test_user_runner_locks_same_job_and_records_exit_status(self):
        path = Path(self.tmp.name)
        runner = path / 'runner'
        runner.mkdir()
        shutil.copy(UNITS / 'run-user-job.sh', runner)
        shutil.copy(SCRIPT, runner)
        config = path / 'config/koko'
        config.mkdir(parents=True)
        (config / 'scheduler.env').write_text('PING_BASE_URL=http://127.0.0.1:18080\n')
        counter = path / 'calls'
        self.mock_command('curl', 'import os,pathlib,time\n' +
            'with open(os.environ["CALL_COUNTER"],"a") as f: f.write("called\\n")\n' +
            'time.sleep(.5)\n')
        env = {**self.env, 'XDG_CONFIG_HOME': str(path / 'config'),
               'XDG_STATE_HOME': str(path / 'state'), 'CALL_COUNTER': str(counter)}
        command = ['bash', str(runner / 'run-user-job.sh'), 'games']
        first = subprocess.Popen(command, env=env)
        try:
            for _ in range(100):
                if counter.exists(): break
                time.sleep(.01)
            self.assertTrue(counter.exists())
            second = subprocess.run(command, env=env, timeout=5)
            self.assertEqual(second.returncode, 0)
            self.assertEqual(first.wait(timeout=5), 0)
            self.assertEqual(counter.read_text().splitlines(), ['called'])
            log = (path / 'state/koko-scheduler/games.log').read_text()
            self.assertIn('exit_status=0', log)
        finally:
            if first.poll() is None: first.kill(); first.wait()


if __name__ == '__main__':
    unittest.main()
