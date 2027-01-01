#!/usr/bin/env python3
"""Run the tests, all of them or only those whose name contains a word.

    python3 tools/test.py
    python3 tools/test.py Rankings

The tests were written against an older layout (Modules/Foo.lua beside Modules/Foo-harness/),
so this copies the pages and the tests into .testtree/ in that shape and runs them there.
They always see the files in pages/, never a copy of their own. Nothing in the repo changes.

KNOWN_FAILURES lists tests that already failed when the repo was made. A test that isn't on
the list and fails is a failure; one that is on it and passes should come off it.
"""
import concurrent.futures
import os
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paths  # noqa: E402

ROOT = paths.ROOT
TREE = os.path.join(ROOT, '.testtree')
TIMEOUT = 120
# Plain `lua` can be any version, so ask for this one where it has its own name.
LUA = shutil.which('lua5.4') or 'lua'
# The one gadget whose folder had another name when its tests were written.
OLD_GADGET = {'AttractionBrowser': 'AttractionsBrowser'}
# Tests that load modules from their own folder. The real ones are put there for them.
LOCAL_MODULES = ('RankingsTable', 'RankingsPortal', 'RankingsRegistry')
with open(os.path.join(ROOT, 'tests', 'known-failures.txt')) as known:
    KNOWN_FAILURES = {line.strip() for line in known if line.strip() and not line.startswith('#')}


def put(source, *target):
    target = os.path.join(TREE, *target)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    shutil.copy2(source, target)


def build():
    shutil.rmtree(TREE, ignore_errors=True)
    for path in paths.files():
        namespace = paths.NAMESPACES[os.path.relpath(path, paths.PAGES).split(os.sep)[0]]
        title = paths.title_of(path)
        name = title.split(':', 1)[1] if namespace else title
        extension = next((e for e in paths.DROPPED if path.endswith(e)), '')
        if namespace == 'MediaWiki':
            folder = os.path.basename(os.path.dirname(path))
            if folder == 'mediawiki':
                put(path, name)
            else:
                put(path, 'Gadgets', OLD_GADGET.get(folder, folder), name.replace('Gadget-', '', 1))
        elif namespace not in ('Module', 'Template'):
            put(path, 'Pages', (namespace + '-' if namespace else '') + name + '.wikitext')
        elif name.endswith('/doc'):
            put(path, namespace + 's', name + '.wikitext')
        else:
            put(path, namespace + 's', name + extension)
    # Pages the tests read that this repo doesn't publish, such as the figures a bot writes.
    shutil.copytree(os.path.join(ROOT, 'tests', 'extra'), TREE, dirs_exist_ok=True)
    for kind, parent in (('module', 'Modules'), ('gadget', 'Gadgets')):
        for name in sorted(os.listdir(os.path.join(ROOT, 'tests', kind))):
            source = os.path.join(ROOT, 'tests', kind, name)
            if not os.path.isdir(source):
                continue
            target = os.path.join(TREE, parent, OLD_GADGET.get(name, name) + '-harness')
            shutil.copytree(source, target, symlinks=True, ignore=shutil.ignore_patterns('node_modules'))
            if os.path.isdir(os.path.join(source, 'node_modules')):
                os.symlink(os.path.join(source, 'node_modules'), os.path.join(target, 'node_modules'))
            if name in LOCAL_MODULES:
                for module in os.listdir(os.path.join(TREE, 'Modules')):
                    if module.endswith('.lua') and not os.path.exists(os.path.join(target, module)):
                        shutil.copy2(os.path.join(TREE, 'Modules', module), target)


def found():
    """(folder in the tree, command) for every test."""
    for kind, parent in (('module', 'Modules'), ('gadget', 'Gadgets')):
        for name in sorted(os.listdir(os.path.join(ROOT, 'tests', kind))):
            base = os.path.join(ROOT, 'tests', kind, name)
            for folder, folders, files in os.walk(base):
                folders[:] = [f for f in folders if f not in ('node_modules', 'fixtures', 'modules')]
                inside = os.path.relpath(folder, base)
                for file in sorted(files):
                    lua = kind == 'module' and file.endswith('.lua') and (
                        file in ('run.lua', 'tests.lua') or file.startswith(('drive_', 'compare_')) or file.endswith('_tests.lua'))
                    js = kind == 'gadget' and file.endswith('.js') and (
                        file.endswith('_tests.js') or file in ('test.js', 'templates.js') or inside == 'tests')
                    if lua or js:
                        where = os.path.join(parent, OLD_GADGET.get(name, name) + '-harness')
                        # A tests/ folder is run from its parent; anything else from where it is.
                        if inside not in ('.', 'tests'):
                            where = os.path.join(where, inside)
                        script = os.path.join('tests', file) if inside == 'tests' else file
                        label = '/'.join(filter(None, [kind, name, '' if inside == '.' else inside, file]))
                        yield label, where, [LUA if lua else 'node', script]


def run(test):
    label, where, command = test
    start = time.time()
    try:
        done = subprocess.run(command, cwd=os.path.join(TREE, where), capture_output=True, text=True, timeout=TIMEOUT)
        output, ok = done.stdout + done.stderr, done.returncode == 0
    except subprocess.TimeoutExpired:
        output, ok = 'took longer than %d seconds' % TIMEOUT, False
    return label, ok, output, time.time() - start


def main():
    word = sys.argv[1].lower() if len(sys.argv) > 1 else ''
    build()
    tests = [t for t in found() if word in t[0].lower()]
    passed, failed, known, fixed, slow = 0, [], [], [], []
    with concurrent.futures.ThreadPoolExecutor(max(2, (os.cpu_count() or 4) - 2)) as pool:
        for label, ok, output, seconds in pool.map(run, tests):
            passed += ok
            if seconds > 5:
                slow.append('%s took %d seconds' % (label, seconds))
            if ok and label in KNOWN_FAILURES:
                fixed.append(label)
            elif not ok:
                (known if label in KNOWN_FAILURES else failed).append(label)
                if label not in KNOWN_FAILURES:
                    print('FAILED %s\n%s\n' % (label, '\n'.join('  ' + line for line in output.strip().split('\n')[-12:])))
    print('%d passed, %d failed, %d already known to fail' % (passed, len(failed), len(known)))
    for line in slow:
        print('slow: ' + line)
    for label in fixed:
        print('now passes, so take it off tests/known-failures.txt: ' + label)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
