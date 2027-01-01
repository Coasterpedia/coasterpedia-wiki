"""Tests for tools/deploy.py, against a wiki that only exists in memory.

    python3 -m unittest discover tests/tools
"""
import hashlib
import http.server
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import deploy  # noqa: E402
import paths  # noqa: E402

BOT = 'ExampleDeploy'


class FakeWiki(deploy.Wiki):
    """Answers the same calls the real one does, and remembers every save."""

    def __init__(self, signed_in=True):
        super().__init__('token' if signed_in else None, pause=0)
        self.pages, self.events, self.saved, self.next = {}, {}, [], 100
        self.refuses, self.alters, self.protected = {}, {}, {}
        if signed_in:
            self.sign_in()

    def put(self, title, text, user='ExampleEditor'):
        self.next += 1
        self.pages.setdefault(title, []).insert(0, {
            'revid': self.next, 'user': user, 'text': text,
            'sha1': hashlib.sha1(text.rstrip().encode()).hexdigest()})
        return self.next

    def text(self, title):
        return self.pages[title][0]['text']

    def call(self, post=False, **p):
        if p.get('meta') == 'userinfo':
            return {'query': {'userinfo': {'name': BOT}}}
        if p.get('meta') == 'tokens':
            return {'query': {'tokens': {'csrftoken': 't'}}}
        if p.get('list') == 'logevents':
            return {'query': {'logevents': self.events.get(p['letitle'], [])}}
        if 'revids' in p:
            assert self.token, "the wiki doesn't give a page's text to somebody signed out"
            text = next(r['text'] for rs in self.pages.values() for r in rs if r['revid'] == p['revids'])
            return {'query': {'pages': [{'revisions': [{'slots': {'main': {'content': text}}}]}]}}
        if p.get('prop') == 'revisions':
            assert p['titles'].count('|') < 50, 'the wiki takes 50 titles at a time'
            return {'query': {'pages': [
                {'title': t, 'revisions': self.pages[t][:None if 'rvlimit' in p else 1]} if t in self.pages
                else {'title': t, 'missing': True} for t in p['titles'].split('|')]}}
        if p.get('prop') == 'info':
            assert p['titles'].count('|') < 50
            return {'query': {'pages': [
                {'title': t, 'actions': {
                    'edit': [{'code': 'cascadeprotected', 'text': self.protected[t]}] if t in self.protected else [],
                    'create': [{'code': 'exists', 'text': 'Exists'}] if t in self.pages else []}}
                for t in p['titles'].split('|')]}}
        if p['action'] == 'parse':
            return {'parse': {'text': p['text'].replace('~~~~', '[[User:%s]]' % BOT)}}
        assert p['action'] == 'edit' and post and self.token and p['assertuser'] == BOT, p
        if p['title'] in self.refuses:
            raise deploy.Stop('The wiki refused: ' + self.refuses[p['title']])
        assert p['bot'], 'marked as a bot edit'
        assert ('createonly' in p) == (p['title'] not in self.pages), 'creating and updating are told apart'
        if 'baserevid' in p:
            assert p['baserevid'] == self.pages[p['title']][0]['revid'], 'saved over a newer edit'
        self.put(p['title'], self.alters.get(p['title'], p['text']), BOT)
        self.saved.append((p['title'], p['summary']))
        return {'edit': {'result': 'Success'}}


class RepoTest(unittest.TestCase):
    """A repo in a temporary folder, and a wiki for it."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = os.path.realpath(folder.name)
        old = paths.ROOT, paths.PAGES, deploy.Wiki, dict(os.environ)
        self.addCleanup(self.restore, *old)
        paths.ROOT, paths.PAGES = self.root, os.path.join(self.root, 'pages')
        for name in [n for n in os.environ if n.startswith('GIT_')] + ['GITHUB_STEP_SUMMARY']:
            os.environ.pop(name, None)
        os.environ['WIKI_TOKEN'] = 'token'
        self.git('init', '-q', '-b', 'main')
        self.wiki = FakeWiki()
        self.said = []
        self.addCleanup(setattr, deploy, 'note', deploy.note)
        deploy.note = self.said.append

    def restore(self, root, pages, wiki, environment):
        paths.ROOT, paths.PAGES, deploy.Wiki = root, pages, wiki
        os.environ.clear()
        os.environ.update(environment)

    def git(self, *arguments):
        subprocess.run(['git', '-c', 'user.name=Example', '-c', 'user.email=example@example.org',
                        '-c', 'commit.gpgsign=false', *arguments], cwd=self.root, check=True, capture_output=True)

    def commit(self, files, message='Change something (#7)'):
        for path, text in files.items():
            path = os.path.join(self.root, 'pages', path)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, 'w', encoding='utf-8') as file:
                file.write(text)
        self.git('add', '-A')
        self.git('commit', '-q', '-m', message)

    def run_it(self, *arguments):
        deploy.Wiki = lambda token=None: self.wiki
        return deploy.main(list(arguments)), '\n'.join(self.said)


class DeployTest(RepoTest):
    # What gets copied

    def test_an_older_version_is_updated_and_the_summary_says_where_from(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        self.wiki.put('Module:Foo', 'return 1')
        self.commit({'module/Foo/Foo.lua': 'return 2\n'}, 'Make Foo return 2 (#7)')
        code, _ = self.run_it('--save')
        self.assertEqual((code, self.wiki.text('Module:Foo')), (0, 'return 2'))
        self.assertRegex(self.wiki.saved[0][1], r'^Make Foo return 2 \(#7\)\. From https://github\.com/\S+/commit/[0-9a-f]+$')

    def test_it_catches_up_when_the_wiki_is_several_versions_behind(self):
        for n in (1, 2, 3):
            self.commit({'module/Foo/Foo.lua': 'return %d\n' % n})
        self.wiki.put('Module:Foo', 'return 1')
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual(self.wiki.text('Module:Foo'), 'return 3')

    def test_a_new_page_is_created(self):
        self.commit({'project/Map/data/parks.wikitext': 'hello\n'})
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual(self.wiki.text('Coasterpedia:Map/data/parks'), 'hello')

    def test_matching_pages_are_not_touched_and_running_twice_does_nothing(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        self.run_it('--save')
        self.run_it('--save')
        self.assertEqual(len(self.wiki.saved), 1)

    def test_going_back_to_an_earlier_version_is_copied(self):
        for text in ('return 1\n', 'return 2\n', 'return 1\n'):
            self.commit({'module/Foo/Foo.lua': text})
            self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual(self.wiki.text('Module:Foo'), 'return 1')

    def test_without_save_nothing_is_saved(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        code, said = self.run_it()
        self.assertEqual((code, self.wiki.saved), (0, []))
        self.assertIn('Module:Foo', said)

    # Somebody has edited the wiki

    def test_an_edit_the_repo_never_had_stops_everything(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n', 'module/Bar/Bar.lua': 'return 1\n'})
        self.wiki.put('Module:Bar', 'return 1')
        edited = self.wiki.put('Module:Foo', 'return "edited by hand"')
        self.commit({'module/Foo/Foo.lua': 'return 2\n', 'module/Bar/Bar.lua': 'return 2\n'})
        code, said = self.run_it('--save')
        self.assertEqual((code, self.wiki.saved), (1, []))
        self.assertIn('Module:Foo@%d' % edited, said)

    def test_an_edit_to_a_text_page_only_holds_that_page_back(self):
        self.commit({'help/Contents.wikitext': 'one\n', 'module/Foo/Foo.lua': 'return 1\n'})
        edited = self.wiki.put('Help:Contents', 'one, edited by hand')
        self.commit({'help/Contents.wikitext': 'two\n', 'main/Example.wikitext': 'an article\n'})
        code, said = self.run_it('--save')
        self.assertEqual(code, 1, 'it still shows as failed, so that somebody looks')
        self.assertEqual([t for t, _ in self.wiki.saved], ['Module:Foo', 'Example'])
        self.assertEqual(self.wiki.text('Help:Contents'), 'one, edited by hand')
        self.assertIn('Everything else was copied', said)
        self.assertIn('Help:Contents@%d' % edited, said)

    def test_an_edit_to_a_page_this_deploy_has_nothing_new_for_is_left_alone(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n', 'module/Bar/Bar.lua': 'return 1\n'})
        self.run_it('--save')
        self.wiki.put('Module:Foo', 'return "edited by hand"')
        self.commit({'module/Bar/Bar.lua': 'return 2\n'})
        code, said = self.run_it('--save')
        self.assertEqual((code, self.wiki.text('Module:Foo'), self.wiki.text('Module:Bar')),
                         (0, 'return "edited by hand"', 'return 2'))
        self.assertIn('left alone', said)

    def test_undoing_a_deploy_on_the_wiki_is_not_overruled_by_the_next_one(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        self.run_it('--save')
        self.commit({'module/Foo/Foo.lua': 'return 2\n'})
        self.run_it('--save')
        self.wiki.put('Module:Foo', 'return 1')
        self.commit({'module/Bar/Bar.lua': 'return 1\n'})
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual(self.wiki.text('Module:Foo'), 'return 1')

    def test_a_page_deleted_on_the_wiki_is_not_brought_back(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        self.wiki.events['Module:Foo'] = [{'type': 'delete', 'action': 'delete', 'user': 'ExampleAdmin'}]
        self.assertEqual((self.run_it('--save')[0], self.wiki.saved), (1, []))
        self.assertEqual(self.run_it('--save', '--replace', 'Module:Foo@missing')[0], 0)

    def test_replace_takes_the_revision_you_looked_at_and_no_later_one(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        seen = self.wiki.put('Module:Foo', 'return "a"')
        newer = self.wiki.put('Module:Foo', 'return "b"')
        self.assertEqual((self.run_it('--save', '--replace', 'Module:Foo@%d' % seen)[0], self.wiki.saved), (1, []))
        self.assertEqual(self.run_it('--save', '--replace', 'Module:Foo@%d' % newer)[0], 0)
        self.assertEqual(self.wiki.text('Module:Foo'), 'return 1')

    def test_a_mistyped_replace_is_refused(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        for value in ('Module:Foo', 'Module:Foo@latest', 'Module:Fooo@12'):
            self.assertEqual((self.run_it('--save', '--replace', value)[0], self.wiki.saved), (1, []), value)

    # Things that go wrong

    def test_text_the_wiki_would_change_is_refused_before_anything_is_saved(self):
        self.commit({'module/Bar/Bar.lua': 'return 1\n', 'template/Foo/Foo.wikitext': 'Signed ~~~~\n'})
        code, said = self.run_it('--save')
        self.assertEqual((code, self.wiki.saved), (1, []))
        self.assertIn('Template:Foo', said)

    def test_pages_it_may_not_save_are_all_named_before_anything_is_saved(self):
        self.commit({'module/%s/%s.lua' % (n, n): 'return 1\n' for n in 'ABC'})
        self.wiki.put('Module:C', 'return 1')
        self.commit({'module/C/C.lua': 'return 2\n'})
        self.wiki.protected = {'Module:B': 'Protected by\n* Template:X', 'Module:C': 'Protected too'}
        code, said = self.run_it('--save')
        self.assertEqual((code, self.wiki.saved), (1, []))
        self.assertIn('- Module:B: Protected by * Template:X\n- Module:C: Protected too', said)
        self.assertNotIn('Module:A: ', said.split('Nothing was copied')[1])

    def test_a_refusal_halfway_says_what_was_copied_and_the_next_run_carries_on(self):
        self.commit({'module/%s/%s.lua' % (n, n): 'return 1\n' for n in 'ABC'})
        self.wiki.refuses['Module:B'] = 'protected page'
        code, said = self.run_it('--save')
        self.assertEqual((code, [t for t, _ in self.wiki.saved]), (1, ['Module:A']))
        self.assertIn('Not copied: Module:B, Module:C', said)
        self.wiki.refuses.clear()
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual([t for t, _ in self.wiki.saved], ['Module:A', 'Module:B', 'Module:C'])

    def test_it_notices_if_the_wiki_stored_something_else(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        self.wiki.alters['Module:Foo'] = 'return "merged"'
        code, said = self.run_it('--save')
        self.assertEqual(code, 1)
        self.assertIn('something different: Module:Foo', said)

    def test_it_will_not_save_without_a_token(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        del os.environ['WIKI_TOKEN']
        self.assertEqual((self.run_it('--save')[0], self.wiki.saved), (1, []))

    def test_it_needs_the_whole_history(self):
        self.commit({'module/Foo/Foo.lua': 'return 1\n'})
        self.commit({'module/Foo/Foo.lua': 'return 2\n'})
        clone = self.root + '-shallow'
        self.addCleanup(subprocess.run, ['rm', '-rf', clone])
        self.git('clone', '-q', '--depth', '1', 'file://' + self.root, clone)
        paths.ROOT, paths.PAGES = clone, os.path.join(clone, 'pages')
        code, said = self.run_it('--save')
        self.assertEqual((code, self.wiki.saved), (1, []))
        self.assertIn('shallow', said)

    # Order

    def test_what_others_need_goes_first(self):
        self.commit({
            'mediawiki/Gadgets-definition.wikitext': 'x\n', 'mediawiki/Foo/Gadget-foo.js': 'x\n',
            'template/Foo/Foo.wikitext': 'x\n', 'module/Foo/README.mediawiki': 'x\n',
            'module/A/A.lua': "local b = require('Module:B')\n",
            'module/B/B.lua': 'local c = mw.loadData( "Module:C/data" )\n',
            'module/C/data.lua': "return { a = require 'Module:A' }\n", 'module/A/styles.css': 'x\n'})
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual([t for t, _ in self.wiki.saved], [
            'Module:A/styles.css', 'Module:C/data', 'Module:B', 'Module:A', 'Template:Foo',
            'MediaWiki:Gadget-foo.js', 'MediaWiki:Gadgets-definition', 'Module:Foo/doc'])

    def test_more_than_fifty_pages(self):
        self.commit({'module/M%d/M%d.lua' % (n, n): 'return 1\n' for n in range(120)})
        self.assertEqual(self.run_it('--save')[0], 0)
        self.assertEqual(len(self.wiki.saved), 120)


class CallTest(unittest.TestCase):
    """The part that talks to the wiki, against a real local server."""

    def serve(self, *answers):
        seen = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def reply(self):
                body = self.rfile.read(int(self.headers.get('Content-Length') or 0)).decode()
                seen.append((self.command, self.path, body, self.headers.get('Authorization')))
                status, answer = answers[min(len(seen), len(answers)) - 1]
                self.send_response(status)
                self.end_headers()
                self.wfile.write(json.dumps(answer).encode())
            do_GET = do_POST = reply

            def log_message(self, *_):
                pass

        server = http.server.HTTPServer(('127.0.0.1', 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return deploy.Wiki('secret', 'http://127.0.0.1:%d/api.php' % server.server_port, pause=0), seen

    def test_it_waits_and_asks_again_when_told_to(self):
        busy = {'errors': [{'code': 'maxlag', 'text': 'Waiting'}]}
        wiki, seen = self.serve((429, {}), (200, busy), (200, {'ok': 1}))
        self.assertEqual(wiki.call(post=True, action='edit'), {'ok': 1})
        self.assertEqual(len(seen), 3)

    def test_a_refusal_is_reported_once_and_never_shows_the_token(self):
        wiki, seen = self.serve((200, {'errors': [{'code': 'protectedpage', 'text': 'Protected'}]}))
        with self.assertRaises(deploy.Stop) as caught:
            wiki.call(post=True, action='edit')
        self.assertIn('protectedpage', str(caught.exception))
        self.assertNotIn('secret', str(caught.exception))
        self.assertEqual(len(seen), 1)

    def test_a_save_that_may_have_worked_is_not_sent_twice(self):
        for status in (500, 502, 504):
            wiki, seen = self.serve((status, {}))
            with self.assertRaises(deploy.Stop):
                wiki.call(post=True, action='edit')
            self.assertEqual(len(seen), 1, status)

    def test_it_waits_out_a_restart_of_the_wiki_while_reading(self):
        wiki, seen = self.serve((502, {}), (504, {}), (200, {'ok': 1}))
        self.assertEqual(wiki.call(post=True, action='query'), {'ok': 1})
        self.assertEqual(len(seen), 3)

    def test_the_token_goes_in_the_header_and_not_the_address(self):
        wiki, seen = self.serve((200, {'ok': 1}))
        wiki.call(action='query')
        _, path, _, authorization = seen[0]
        self.assertEqual(authorization, 'Bearer secret')
        self.assertNotIn('secret', path)
        self.assertIn('assert=user', path)


class SavingTest(unittest.TestCase):
    def test_files_the_wiki_would_rewrite(self):
        with tempfile.TemporaryDirectory() as folder:
            for name, text, fine in (
                    ('a.js', "x = '~~~~'\n", False), ('b.lua', "return '{{subst:x}}'\n", False),
                    ('c.json', '{\n\t"a": 1\n}\n', True), ('d.json', '{"a": 1}\n', False), ('e.json', '{', False),
                    ('f.css', 'a ~ b {}\n', True), ('g.wikitext', '<nowiki>~~~~</nowiki>\n', True)):
                path = os.path.join(folder, name)
                with open(path, 'w') as file:
                    file.write(text)
                self.assertEqual(paths.changed_by_saving(path) is None, fine, name)


if __name__ == '__main__':
    unittest.main()
