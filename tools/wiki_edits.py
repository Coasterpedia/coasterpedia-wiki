#!/usr/bin/env python3
"""Bring edits made on the wiki into this repo, as a pull request.

    python3 tools/wiki_edits.py fetch NOTES      put the edited pages into pages/, and say so in NOTES
    python3 tools/wiki_edits.py propose NOTES    put what changed in pages/ into a pull request

.github/workflows/wiki-edits.yml runs these every night. `fetch` needs WIKI_TOKEN, because the
wiki only gives a page's text to somebody signed in. `propose` needs `gh` signed in to GitHub.
They're apart so that neither step holds both tokens.

It brings in the pages tools/deploy.py calls "edited". A page "in conflict" has changed here as
well, so which text is right is for a person to decide: the page is left alone and NOTES says so.
"""
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import deploy  # noqa: E402
import paths  # noqa: E402

BRANCH = 'wiki-edits'
TITLE = 'Bring in edits made on the wiki'
BOT = ('github-actions[bot]', '41898282+github-actions[bot]@users.noreply.github.com')
WIKI = 'https://coasterpedia.net/w/index.php'


def fetch(wiki):
    """Write the edited pages to their files. Returns (pages brought in, pages in conflict)."""
    files = {title: os.path.join(paths.ROOT, where) for title, where in paths.check()[0].items()}
    pages = deploy.plan(wiki, files, deploy.versions())
    edited = [p for p in pages if p.state == 'edited']
    for page in edited:
        text = wiki.text_of(page.revid)
        with open(page.path, 'w', encoding='utf-8') as file:
            file.write(text.rstrip() + '\n')
    return edited, [p for p in pages if p.state == 'conflict']


def describe(edited, conflicts):
    """The pull request's text. It links to each edit and doesn't name the editor: somebody who
    changes their username on the wiki, or asks for it to be removed, shouldn't still be named here."""
    lines = ['Somebody edited these pages on the wiki. This brings their text into the repo, so merging it changes '
             'nothing on the wiki.', '']
    lines += ['- [%s](%s?oldid=%d)' % (p.title, WIKI, p.revid) for p in edited]
    lines += ['', '**If you want the edits**, merge this.', '',
              "**If you don't want one of them**, don't merge it. Put the repo's version back by running the "
              '[Deploy workflow](%s/actions/workflows/deploy.yml) with the page and revision, and this pull request '
              'will drop it the next night:' % deploy.REPO, '',
              '```', '|'.join('%s@%d' % (p.title, p.revid) for p in edited), '```']
    if conflicts:
        lines += ['', '**These were edited on the wiki and changed here too**, so they need a person. '
                  '[docs/deploying.md](%s/blob/main/docs/deploying.md) says how to settle them:' % deploy.REPO, '']
        lines += ['- [%s](%s?oldid=%d)' % (p.title, WIKI, p.revid) if p.revid
                  else '- %s, which was deleted or moved' % p.title for p in conflicts]
    return '\n'.join(lines) + '\n'


def run(*command):
    return subprocess.run(command, cwd=paths.ROOT, check=True, capture_output=True, text=True).stdout.strip()


def propose(body):
    """Open the pull request, or bring the one that's open up to date. Returns what it did."""
    found = run('gh', 'pr', 'list', '--head', BRANCH, '--base', 'main', '--state', 'open',
                '--json', 'number', '--jq', '.[0].number // empty')
    there = bool(run('git', 'ls-remote', '--heads', 'origin', BRANCH))
    if there:
        run('git', 'fetch', '-q', 'origin', BRANCH)
        # Pressing "Update branch" on GitHub makes a merge commit, which is nobody's work.
        authors = set(run('git', 'log', '--no-merges', '--format=%ae', 'HEAD..FETCH_HEAD').split())
        if found and authors - {BOT[1]}:
            return 'Somebody has added to pull request %s, so it was left as it is.' % found
    run('git', 'add', '-A', '--', 'pages')
    if not run('git', 'diff', '--cached', '--name-only'):
        if found:
            run('gh', 'pr', 'close', found, '--comment',
                'The wiki and the repo match again, so there is nothing left to bring in.')
            run('git', 'push', '-q', 'origin', '--delete', BRANCH)
            return 'Nothing left to bring in. Closed pull request %s.' % found
        return 'No edits to bring in.'
    run('git', '-c', 'user.name=' + BOT[0], '-c', 'user.email=' + BOT[1], 'commit', '-q', '-m', TITLE)
    if there and found and not run('git', 'diff', '--name-only', 'HEAD', 'FETCH_HEAD', '--', 'pages'):
        return 'Pull request %s already has these edits.' % found
    run('git', 'push', '-q', '--force', 'origin', 'HEAD:refs/heads/' + BRANCH)
    if found:
        run('gh', 'pr', 'edit', found, '--body-file', body)
    else:
        run('gh', 'pr', 'create', '--head', BRANCH, '--base', 'main', '--title', TITLE, '--body-file', body)
    run('gh', 'workflow', 'run', 'checks.yml', '--ref', BRANCH)
    return 'Updated pull request %s.' % found if found else 'Opened a pull request.'


def main(arguments):
    if len(arguments) != 2 or arguments[0] not in ('fetch', 'propose'):
        print(__doc__)
        return 2
    step, body = arguments
    try:
        if step == 'propose':
            deploy.note(propose(body))
            return 0
        token = os.environ.get('WIKI_TOKEN', '').strip()
        if not token:
            raise deploy.Stop('This needs the wiki token in WIKI_TOKEN.')
        wiki = deploy.Wiki(token)
        wiki.sign_in()
        edited, conflicts = fetch(wiki)
        with open(body, 'w', encoding='utf-8') as file:
            file.write(describe(edited, conflicts))
        deploy.note('Edited on the wiki: %s' % (', '.join(p.title for p in edited) or 'nothing'))
        if conflicts:
            deploy.note('In conflict: ' + ', '.join(p.title for p in conflicts))
            if os.environ.get('GITHUB_OUTPUT'):
                with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as file:
                    file.write('conflicts=true\n')
        return 0
    except deploy.Stop as problem:
        deploy.note(str(problem))
        return 1
    except subprocess.CalledProcessError as problem:
        deploy.note('%s failed: %s' % (' '.join(problem.cmd[:3]), (problem.stderr or '').strip()[:500]))
        return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
