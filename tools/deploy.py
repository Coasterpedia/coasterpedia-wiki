#!/usr/bin/env python3
"""Copy the pages in this repo to the wiki.

    python3 tools/deploy.py            say what would be copied, and change nothing
    python3 tools/deploy.py --save     copy it, signed in with the token in WIKI_TOKEN

It compares every file with the live page, so it also picks up anything an earlier run
didn't finish. A page that differs is one of these:

    behind      the wiki has an older version from this repo, so it gets the new one
    new         the page doesn't exist yet, so it's created
    edited      it had this version, and then somebody changed it on the wiki. It's left
                alone and named in the output, because this deploy has nothing new for it
    conflict    the repo has something new, and the wiki has an edit the repo has never
                seen. Copying would lose that edit, so the page isn't copied. If it's a module,
                a template or a MediaWiki page then nothing else is either, because code depends
                on other code. A conflict in a text page, such as Help:, only holds that page back

To settle a conflict, or to put the repo's version back over an edit, name the page and the
revision you looked at. If anyone has edited it since, it's still a conflict:

    --replace 'Module:Example@12345|Template:Other@12346'

docs/deploying.md explains this for people merging pull requests.
"""
import argparse
import collections
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paths  # noqa: E402

API = 'https://coasterpedia.net/w/api.php'
REPO = 'https://github.com/Coasterpedia/coasterpedia-wiki'
# The wiki's server allows 100 requests a minute.
PAUSE = 0.7
TRIES = 4

Page = collections.namedtuple('Page', 'title path text state why revid')


class Stop(Exception):
    """Something a person has to sort out. Its message says what."""


def trimmed(data):
    """What MediaWiki keeps of a page: it drops the white space at the end."""
    return data.rstrip(b' \t\n\r\0\x0b')


def sha1(data):
    return hashlib.sha1(trimmed(data)).hexdigest()


# The wiki


class Wiki:
    def __init__(self, token=None, url=API, pause=PAUSE):
        self.token, self.url, self.pause, self.last = token, url, pause, 0
        self.user = None

    def call(self, post=False, **params):
        saving = params.get('action') == 'edit'
        params.update(format='json', formatversion=2, errorformat='plaintext')
        if self.token:
            params.update(assert_='user')
        data = urllib.parse.urlencode({k.rstrip('_'): v for k, v in params.items()}).encode()
        headers = {'User-Agent': 'CoasterpediaDeploy/1.0 (%s)' % REPO}
        if self.token:
            headers['Authorization'] = 'Bearer ' + self.token
        for attempt in range(1, TRIES + 1):
            time.sleep(max(0, self.last + self.pause - time.time()))
            self.last = time.time()
            request = urllib.request.Request(self.url if post else self.url + '?' + data.decode(),
                                             data if post else None, headers)
            try:
                with urllib.request.urlopen(request, timeout=60) as response:
                    answer = json.load(response)
            except urllib.error.HTTPError as error:
                # 429 and 503 turn us away before the wiki does anything. 502 and 504 are what you get
                # while the wiki's own server restarts, and a save may have gone through first.
                if (error.code in (429, 503) or error.code in (502, 504) and not saving) and attempt < TRIES:
                    time.sleep(int(error.headers.get('Retry-After') or 20) if self.pause else 0)
                    continue
                raise Stop('The wiki answered with error %d.' % error.code)
            except (urllib.error.URLError, TimeoutError, ValueError) as error:
                if not saving and attempt < TRIES:
                    time.sleep(5 if self.pause else 0)
                    continue
                raise Stop("Couldn't get an answer from the wiki: %s" % error)
            if 'errors' not in answer:
                return answer
            first = answer['errors'][0]
            if first['code'] in ('maxlag', 'ratelimited', 'readonly') and attempt < TRIES:
                time.sleep(20 if self.pause else 0)
                continue
            raise Stop('The wiki refused: %s (%s)' % (first.get('text', ''), first['code']))

    def sign_in(self):
        self.user = self.call(action='query', meta='userinfo')['query']['userinfo']['name']

    def live(self, titles):
        """{title: (revision id, sha1)} for the pages that exist."""
        found = {}
        for i in range(0, len(titles), 50):
            query = self.call(post=True, action='query', prop='revisions', rvprop='ids|sha1',
                              titles='|'.join(titles[i:i + 50]))['query']
            asked = {n['to']: n['from'] for n in query.get('normalized', [])}
            for page in query['pages']:
                if page.get('invalid'):
                    raise Stop('%s is not a title the wiki accepts.' % page['title'])
                if 'revisions' in page:
                    revision = page['revisions'][0]
                    found[asked.get(page['title'], page['title'])] = (revision['revid'], revision.get('sha1'))
        return found

    def text_of(self, revid):
        """The text of one revision. The wiki only gives it to somebody signed in."""
        page = self.call(action='query', prop='revisions', revids=revid, rvprop='ids|content',
                         rvslots='main')['query']['pages'][0]
        return page['revisions'][0]['slots']['main']['content']

    def history(self, title):
        """Up to 500 revisions, newest first."""
        page = self.call(action='query', prop='revisions', titles=title, rvprop='ids|sha1|user',
                         rvlimit='max')['query']['pages'][0]
        return page.get('revisions', [])

    def removed(self, title):
        """Why a page that's missing was there once, or None if it never was."""
        for event in self.call(action='query', list='logevents', letitle=title,
                               lelimit=20)['query']['logevents']:
            if (event.get('type'), event.get('action')) == ('delete', 'delete'):
                return 'was deleted by %s' % event.get('user', 'someone')
            if event.get('type') == 'move':
                return 'was moved by %s' % event.get('user', 'someone')
        return None

    def refusals(self, pages):
        """{title: why} for the pages this account isn't allowed to save."""
        found = {}
        for i in range(0, len(pages), 50):
            some = pages[i:i + 50]
            query = self.call(post=True, action='query', prop='info', titles='|'.join(p.title for p in some),
                              intestactions='edit|create', intestactionsdetail='full')['query']
            asked = {n['to']: n['from'] for n in query.get('normalized', [])}
            new = {p.title for p in some if not p.revid}
            for page in query['pages']:
                title = asked.get(page['title'], page['title'])
                actions = page.get('actions', {})
                problems = actions.get('edit', []) + (actions.get('create', []) if title in new else [])
                if problems:
                    found[title] = ' '.join(' '.join(p.get('text', p['code']) for p in problems).split())
        return found

    def as_saved(self, title, text):
        """What the wiki would store if this text were saved."""
        return self.call(post=True, action='parse', onlypst=1, title=title, text=text)['parse']['text']

    def save(self, page, summary):
        token = self.call(action='query', meta='tokens')['query']['tokens']['csrftoken']
        params = {'nocreate': 1, 'baserevid': page.revid} if page.revid else {'createonly': 1}
        answer = self.call(post=True, action='edit', title=page.title, text=page.text, summary=summary,
                           bot=1, watchlist='nochange', maxlag=5, assertuser=self.user, token=token, **params)
        if answer['edit'].get('result') != 'Success':
            raise Stop('The wiki did not save it: %s' % json.dumps(answer['edit'])[:300])


# The repo


def git(*arguments, **options):
    return subprocess.run(['git', *arguments], cwd=paths.ROOT, check=True, capture_output=True, **options).stdout


def versions():
    """{title: the sha1 of every version this repo has ever had of it}."""
    if git('rev-parse', '--is-shallow-repository').strip() == b'true':
        raise Stop('This is a shallow clone. The whole history is needed to tell an old version from an edit.')
    log = git('log', '-m', '--raw', '--no-abbrev', '--no-renames', '-z', '--format=', 'HEAD', '--', 'pages')
    parts, blobs = log.decode().split('\0'), collections.defaultdict(set)
    for i, part in enumerate(parts[:-1]):
        line = part.strip()
        if line.startswith(':'):
            blob = line.split()[3]
            title = paths.title_of(os.path.join(paths.ROOT, parts[i + 1]))
            if title and blob.strip('0'):
                blobs[blob].add(title)
    found = collections.defaultdict(set)
    out, at = git('cat-file', '--batch', input=('\n'.join(blobs) + '\n').encode()), 0
    while at < len(out):
        end = out.index(b'\n', at)
        blob, _, size = out[at:end].decode().split()
        for title in blobs[blob]:
            found[title].add(sha1(out[end + 1:end + 1 + int(size)]))
        at = end + 1 + int(size) + 1
    return found


def summary_of(path):
    commit, subject = git('log', '-1', '--format=%h%x00%s', '--', path).decode().strip().split('\0')
    return '%s. From %s/commit/%s' % (subject[:300].rstrip('.'), REPO, commit)


# Deciding what to copy


def plan(wiki, files, known, replace=None):
    """A Page for every file whose page differs. `known` is versions()."""
    replace, pages = dict(replace or {}), []
    live = wiki.live(sorted(files))
    for title in sorted(files):
        path = files[title]
        with open(path, 'rb') as file:
            data = trimmed(file.read())
        revid, current = live.get(title, (None, None))
        if current == sha1(data):
            replace.pop(title, None)
            continue
        state, why = judge(wiki, title, sha1(data), revid, current, known.get(title, ()))
        if title in replace:
            if replace[title] == revid:
                state, why = 'behind', 'you asked to replace revision %s' % revid
            elif state in ('edited', 'behind'):
                state, why = 'conflict', 'you asked to replace revision %s, but it is now at %s' % (replace[title], revid)
            del replace[title]
        pages.append(Page(title, path, data.decode('utf-8'), state, why, revid))
    if replace:
        raise Stop('--replace names pages this repo has no file for: ' + ', '.join(sorted(replace)))
    return pages


def judge(wiki, title, wanted, revid, current, known):
    if revid is None:
        gone = wiki.removed(title)
        return ('conflict', gone + ' on the wiki') if gone else ('new', 'not on the wiki yet')
    history = wiki.history(title)
    by = history[0].get('user', 'someone') if history else 'someone'
    if any(r.get('sha1') == wanted for r in history):
        # The wiki has had this version. If we made the last edit, the repo has gone back to an
        # older version. If somebody else did, they changed it or undid it, and meant to.
        if wiki.user and by == wiki.user:
            return 'behind', 'the repo has gone back to an earlier version'
        return 'edited', 'changed by %s in revision %s' % (by, revid)
    if current in known:
        return 'behind', 'the wiki has an older version'
    return 'conflict', 'edited by %s in revision %s, which this repo has never had' % (by, revid)


REQUIRES = re.compile(r'''(?:require|loadData|loadJsonData)\s*\(?\s*['"](Module:[^'"]+)['"]''')


def in_order(pages):
    """What others depend on goes first: styles, modules, templates, gadgets, then docs."""
    def step(page):
        if page.title.endswith(('/doc', '/testcases')):
            return 6
        if page.title == 'MediaWiki:Gadgets-definition':
            return 5
        if page.title.startswith('Module:'):
            return 1 if page.path.endswith('.lua') else 0
        if page.title.startswith('Template:'):
            return 2
        return 3 if page.title.startswith('MediaWiki:') else 4

    modules, done, ordered = {p.title: p for p in pages if step(p) == 1}, set(), []

    def visit(page):
        if page.title in done:
            return
        done.add(page.title)
        for needed in REQUIRES.findall(page.text):
            if needed in modules:
                visit(modules[needed])
        ordered.append(page)

    for title in sorted(modules):
        visit(modules[title])
    place = {p.title: i for i, p in enumerate(ordered)}
    return sorted(pages, key=lambda p: (step(p), place.get(p.title, 0), not p.title.endswith('.css'), p.title))


# Saying and doing it


WORDS = {'behind': 'To update', 'new': 'To create', 'edited': 'Edited on the wiki, so left alone',
         'conflict': 'In conflict'}


def report(pages):
    lines = []
    for state, words in WORDS.items():
        some = [p for p in pages if p.state == state]
        if some:
            lines += ['', '%s: %d' % (words, len(some)), '']
            lines += ['- %s: %s' % (p.title, p.why.replace('\n', ' ')) for p in some]
    return '\n'.join(lines) if lines else '\nEvery page on the wiki matches this repo.'


def note(text):
    """Print it, and put it on the run's summary page on GitHub."""
    print(text, flush=True)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as file:
            file.write(text + '\n')


def is_code(page):
    return page.title.startswith(('Module:', 'Template:', 'MediaWiki:'))


def how_to_settle(pages, held):
    return (('Nothing was copied. ' if held else 'Everything else was copied. ') + 'For each page in conflict, compare it with the file here. Put any edit worth '
            'keeping in a pull request. Then run this again, replacing the revisions you looked at:\n\n'
            '    ' + '|'.join('%s@%s' % (p.title, p.revid or 'missing') for p in pages if p.state == 'conflict'))


def copy(wiki, pages):
    """Save them, then make sure the wiki has exactly what the repo has."""
    todo = in_order([p for p in pages if p.state in ('behind', 'new')])
    refused = wiki.refusals(todo)
    if refused:
        raise Stop('Nothing was copied. The wiki won\'t let %s save these pages:\n\n%s' % (
            wiki.user, '\n'.join('- %s: %s' % item for item in sorted(refused.items()))))
    # Find out first, for every page, whether the wiki would store something else: it turns four
    # tildes into a signature, and lays JSON out its own way.
    for page in todo:
        if sha1(wiki.as_saved(page.title, page.text).encode()) != sha1(page.text.encode()):
            raise Stop('Nothing was copied. The wiki would change %s as it saved it. Look for ~~~~ or '
                       '{{subst: in the file, or JSON that is not indented with tabs.' % page.title)
    saved = []
    try:
        for page in todo:
            wiki.save(page, summary_of(page.path))
            saved.append(page)
            print('saved ' + page.title, flush=True)
    except Stop as problem:
        left = [p.title for p in todo[len(saved):]]
        raise Stop('%s\n\nIt stopped at %s. Copied before that: %s. Not copied: %s. Running it again carries on '
                   'from there.' % (problem, left[0], ', '.join(p.title for p in saved) or 'nothing', ', '.join(left)))
    now = wiki.live([p.title for p in saved])
    wrong = [p.title for p in saved if now.get(p.title, (None, None))[1] != sha1(p.text.encode())]
    if wrong:
        raise Stop('These were saved, but the wiki now has something different: ' + ', '.join(wrong))
    return saved


def replacements(value):
    found = {}
    for item in filter(None, (i.strip() for i in value.split('|'))):
        title, at, revision = item.rpartition('@')
        if not at or not (revision.isdigit() or revision == 'missing'):
            raise Stop("--replace needs each page as 'Title@revision', but got '%s'." % item)
        found[title] = None if revision == 'missing' else int(revision)
    return found


def main(arguments=None):
    parser = argparse.ArgumentParser(description='Copy the pages in this repo to the wiki.')
    parser.add_argument('--save', action='store_true', help='copy them; without this it only says what it would do')
    parser.add_argument('--replace', default='', help="'Title@revision', with | between more than one")
    options = parser.parse_args(arguments)
    try:
        token = os.environ.get('WIKI_TOKEN', '').strip()
        if options.save and not token:
            raise Stop('--save needs the wiki token in WIKI_TOKEN.')
        seen, problems = paths.check()
        if problems:
            raise Stop('\n'.join(problems))
        wiki = Wiki(token if options.save else None)
        if options.save:
            wiki.sign_in()
        files = {title: os.path.join(paths.ROOT, where) for title, where in seen.items()}
        pages = plan(wiki, files, versions(), replacements(options.replace))
        note(report(pages))
        conflicts = [p for p in pages if p.state == 'conflict']
        held = any(is_code(p) for p in conflicts)
        if options.save and not held:
            saved = len(copy(wiki, pages))
            note('\nCopied %d %s to the wiki.' % (saved, 'page' if saved == 1 else 'pages'))
        if conflicts:
            note('\n' + how_to_settle(pages, held or not options.save))
            return 1 if options.save else 0
        return 0
    except Stop as problem:
        note('\n' + str(problem))
        return 1


if __name__ == '__main__':
    sys.exit(main())
