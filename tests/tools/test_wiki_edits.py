"""Tests for tools/wiki_edits.py, with a real git remote and a stand-in for `gh`.

    python3 -m unittest discover tests/tools
"""
import json
import os
import subprocess
import sys

import test_deploy

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import deploy  # noqa: E402
import wiki_edits  # noqa: E402

# Remembers what it was asked, and which pull request is open.
GH = '''#!%s
import json, os, sys
log = os.environ['GH_LOG']
state = json.load(open(log)) if os.path.exists(log) else {'open': None, 'calls': []}
a = sys.argv[1:]
state['calls'].append(a[:2])
if a[:2] == ['pr', 'list'] and state['open']: print(state['open'])
if a[:2] == ['pr', 'create']: state['open'] = 12
if a[:2] == ['pr', 'close']: state['open'] = None
if '--body-file' in a: state['body'] = open(a[a.index('--body-file') + 1]).read()
json.dump(state, open(log, 'w'))
'''


class WikiEditsTest(test_deploy.RepoTest):
    def setUp(self):
        super().setUp()
        side = self.root + '-side'
        self.addCleanup(subprocess.run, ['rm', '-rf', side])
        os.makedirs(side + '/bin')
        with open(side + '/bin/gh', 'w') as file:
            file.write(GH % sys.executable)
        os.chmod(side + '/bin/gh', 0o755)
        self.log, self.body, self.remote = side + '/gh.json', side + '/body.md', side + '/remote.git'
        os.environ.update(GH_LOG=self.log, PATH=side + '/bin:' + os.environ['PATH'])
        subprocess.run(['git', 'init', '-q', '--bare', self.remote], check=True)
        self.git('remote', 'add', 'origin', self.remote)
        self.commit({'help/Contents.wikitext': 'one\n', 'module/Foo/Foo.lua': 'return 1\n'})
        self.run_it('--save')

    def night(self):
        """One run of the workflow: a clean main, then both steps. Returns what it said."""
        self.git('reset', '-q', '--hard', 'main')
        self.git('checkout', '-q', '--detach', 'main')
        self.said.clear()
        deploy.Wiki = lambda token=None: self.wiki
        codes = [wiki_edits.main(['fetch', self.body]), wiki_edits.main(['propose', self.body])]
        self.git('checkout', '-q', 'main')
        self.assertEqual(codes, [0, 0], self.said)
        return '\n'.join(self.said)

    def gh(self):
        with open(self.log) as file:
            return json.load(file)

    def on_branch(self, path):
        done = subprocess.run(['git', 'show', 'wiki-edits:pages/' + path], cwd=self.remote, capture_output=True, text=True)
        return done.stdout if done.returncode == 0 else None

    def test_a_quiet_night_does_nothing(self):
        self.assertIn('No edits to bring in', self.night())
        self.assertEqual(self.gh()['calls'], [['pr', 'list']])

    def test_an_edit_becomes_a_pull_request_that_starts_its_own_checks(self):
        revision = self.wiki.put('Help:Contents', 'one, and a typo fixed', 'ExampleEditor')
        self.night()
        self.assertEqual(self.on_branch('help/Contents.wikitext'), 'one, and a typo fixed\n')
        self.assertEqual(self.on_branch('module/Foo/Foo.lua'), 'return 1\n')
        self.assertEqual(self.gh()['calls'][-2:], [['pr', 'create'], ['workflow', 'run']])
        self.assertIn('Help:Contents@%d' % revision, self.gh()['body'])
        self.assertNotIn('ExampleEditor', self.gh()['body'])

    def test_merging_it_leaves_nothing_to_deploy(self):
        self.wiki.put('Help:Contents', 'one, and a typo fixed')
        self.night()
        self.commit({'help/Contents.wikitext': self.on_branch('help/Contents.wikitext')})
        saved = len(self.wiki.saved)
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual(len(self.wiki.saved), saved)

    def test_the_next_night_it_only_changes_if_the_wiki_did(self):
        self.wiki.put('Help:Contents', 'two')
        self.night()
        calls = len(self.gh()['calls'])
        self.assertIn('already has these edits', self.night())
        self.assertEqual(len(self.gh()['calls']), calls + 1)
        self.wiki.put('Help:Contents', 'three')
        self.assertIn('Updated pull request 12', self.night())
        self.assertEqual(self.on_branch('help/Contents.wikitext'), 'three\n')

    def test_it_closes_the_pull_request_when_the_edit_is_undone(self):
        self.wiki.put('Help:Contents', 'nonsense')
        self.night()
        self.wiki.put('Help:Contents', 'one')
        self.assertIn('Closed pull request 12', self.night())
        self.assertIsNone(self.on_branch('help/Contents.wikitext'))

    def test_it_does_not_overwrite_somebody_elses_work_on_the_pull_request(self):
        self.wiki.put('Help:Contents', 'two')
        self.night()
        self.git('fetch', '-q', 'origin', 'wiki-edits')
        self.git('checkout', '-q', '--detach', 'FETCH_HEAD')
        self.commit({'help/Contents.wikitext': 'two, tidied in the pull request\n'})
        self.git('push', '-q', 'origin', 'HEAD:refs/heads/wiki-edits')
        self.git('checkout', '-q', 'main')
        self.wiki.put('Help:Contents', 'three')
        self.assertIn('left as it is', self.night())
        self.assertEqual(self.on_branch('help/Contents.wikitext'), 'two, tidied in the pull request\n')

    def test_a_branch_left_from_a_merged_pull_request_does_not_get_in_the_way(self):
        self.wiki.put('Help:Contents', 'two')
        self.night()
        self.commit({'help/Contents.wikitext': 'two\n'})
        with open(self.log, 'w') as file:
            json.dump({'open': None, 'calls': []}, file)
        self.wiki.put('Module:Foo', 'return "edited"')
        self.assertIn('Opened a pull request', self.night())
        self.assertEqual(self.on_branch('help/Contents.wikitext'), 'two\n')
        self.assertEqual(self.on_branch('module/Foo/Foo.lua'), 'return "edited"\n')

    def test_a_page_changed_in_both_places_is_reported_and_not_guessed_at(self):
        outputs = self.body + '.outputs'
        os.environ['GITHUB_OUTPUT'] = outputs
        self.wiki.put('Help:Contents', 'two')
        self.wiki.put('Module:Foo', 'return "edited"', 'ExampleEditor')
        self.commit({'module/Foo/Foo.lua': 'return 2\n'})
        self.assertIn('In conflict: Module:Foo', self.night())
        self.assertEqual(self.on_branch('module/Foo/Foo.lua'), 'return 2\n')
        self.assertIn('need a person', self.gh()['body'])
        self.assertNotIn('ExampleEditor', self.gh()['body'])
        with open(outputs) as file:
            self.assertEqual(file.read(), 'conflicts=true\n')

    def test_it_never_saves_to_the_wiki(self):
        saved = len(self.wiki.saved)
        self.wiki.put('Help:Contents', 'two')
        self.night()
        self.assertEqual(len(self.wiki.saved), saved)
