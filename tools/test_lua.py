#!/usr/bin/env python3
"""Run the testcases.lua beside each module, all of them or only those whose name contains a word.

    python3 tools/test_lua.py
    python3 tools/test_lua.py Scope

They run on Lua 5.1 with the real Scribunto library, in the Star Citizen Wiki's runner. The
first run downloads both into .scribuntounit/. scribuntounit.config.lua has the settings.

Needs lua5.1 on the PATH. Ubuntu: apt install lua5.1. macOS: build it from https://www.lua.org/ftp/.
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paths  # noqa: E402

ROOT = paths.ROOT
CACHE = os.path.join(ROOT, '.scribuntounit')
RUNNER = os.path.join(CACHE, 'runner')
RUNNER_REPO = 'https://github.com/StarCitizenTools/mediawiki-scribuntounit.git'
# The exact version somebody read before we started running it. Read the changes before moving it.
RUNNER_COMMIT = '43d31dc62cadb493976f2740326de4ab84f539a6'
TIMEOUT = 60


def git(*arguments):
    return subprocess.run(['git', *arguments], check=True, capture_output=True, text=True).stdout.strip()


def fetch():
    if not os.path.isdir(RUNNER) or git('-C', RUNNER, 'rev-parse', 'HEAD') != RUNNER_COMMIT:
        shutil.rmtree(RUNNER, ignore_errors=True)
        git('init', '-q', RUNNER)
        git('-C', RUNNER, 'fetch', '-q', '--depth', '1', RUNNER_REPO, RUNNER_COMMIT)
        git('-C', RUNNER, 'checkout', '-q', RUNNER_COMMIT)
    if not os.path.isfile(os.path.join(CACHE, 'lualib', 'mw.text.lua')):
        subprocess.run([os.path.join(RUNNER, 'bin', 'scribuntounit-fetch')], check=True, cwd=ROOT)


def run(name):
    """(name, tests passed, tests failed, output). A suite that can't start has -1 failures."""
    command = [os.path.join(RUNNER, 'bin', 'scribuntounit'), name + '/testcases']
    try:
        done = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        return name, 0, -1, 'took longer than %d seconds' % TIMEOUT
    counts = re.search(r'^Module:%s/testcases: (\d+) ok, (\d+) failed' % re.escape(name), done.stdout, re.M)
    failures = re.findall(r'^FAIL ', done.stderr, re.M)
    if not counts:
        return name, 0, -1, (done.stdout + done.stderr).strip()
    return name, int(counts[1]), len(failures), done.stderr.strip()


def main():
    word = sys.argv[1].lower() if len(sys.argv) > 1 else ''
    fetch()
    names = sorted(t[len('Module:'):-len('/testcases')] for t in paths.check()[0]
                   if t.startswith('Module:') and t.endswith('/testcases') and word in t.lower())
    bad = 0
    with concurrent.futures.ThreadPoolExecutor(max(2, (os.cpu_count() or 4) - 2)) as pool:
        for name, ok, failed, output in pool.map(run, names):
            print('%-28s %s' % (name, 'could not start' if failed < 0 else '%d checks passed, %d tests failed' % (ok, failed)))
            if failed:
                bad += 1
                print('\n'.join('    ' + line for line in output.split('\n')))
    print('%d of %d modules pass' % (len(names) - bad, len(names)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
