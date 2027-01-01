"""Where a wiki page lives in this repo, and which page a file is.

    python3 tools/paths.py pages/module/Mbox/README.mediawiki   ->  Module:Mbox/doc
    python3 tools/paths.py --check                              ->  every file maps back to itself,
                                                                and the wiki would save it as it is

The rules, for modules and templates:

    pages/module/Mbox/Mbox.lua           Module:Mbox             the file named after its folder
    pages/module/Mbox/README.mediawiki   Module:Mbox/doc
    pages/module/Mbox/Example.lua        Module:Mbox/Example     anything else is a subpage
    pages/module/Mbox/styles.css         Module:Mbox/styles.css  .css and .json keep their extension

A subpage with pages of its own gets a folder too: pages/module/Infobox/ride/ride.lua is
Module:Infobox/ride.

Every other kind of page is one file, at the path its title gives:

    pages/project/Map/data/parks.wikitext   Coasterpedia:Map/data/parks
    pages/help/Contents.wikitext            Help:Contents
    pages/category/Years.wikitext           Category:Years
    pages/main/Attractions by year.wikitext Attractions by year, which has no namespace

For gadgets and interface messages the folder only groups files, so pages/mediawiki/Patrol/Gadget-patrol.js is
MediaWiki:Gadget-patrol.js.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAGES = os.path.join(ROOT, 'pages')
NAMESPACES = {'module': 'Module', 'template': 'Template', 'mediawiki': 'MediaWiki', 'project': 'Coasterpedia',
              'help': 'Help', 'category': 'Category', 'main': ''}
# Extensions that name the kind of file and are not part of the page's title.
DROPPED = ('.lua', '.wikitext')
README = 'README.mediawiki'


def title_of(path):
    """The wiki page a file under pages/ is published as, or None if it isn't one."""
    parts = os.path.relpath(os.path.abspath(path), PAGES).split(os.sep)
    if parts[0] not in NAMESPACES or len(parts) < 2 or parts[-1].startswith('.'):
        return None
    namespace = NAMESPACES[parts[0]]
    prefix = namespace + ':' if namespace else ''
    name = parts[-1]
    if parts[0] == 'mediawiki':
        return prefix + (name[:-9] if name.endswith('.wikitext') else name)
    folders = parts[1:-1]
    if name == README:
        return prefix + '/'.join(folders + ['doc'])
    for extension in DROPPED:
        if name.endswith(extension):
            name = name[:-len(extension)]
            if folders and folders[-1] == name:
                return prefix + '/'.join(folders)
            break
    return prefix + '/'.join(folders + [name])


def path_of(title, model, titles):
    """Where a module or template page goes, given every title the repo holds."""
    namespace, name = title.split(':', 1)
    parts = name.split('/')
    base = os.path.join('pages', namespace.lower())
    if len(parts) > 1 and parts[-1] == 'doc':
        return os.path.join(base, *parts[:-1], README)
    extension = {'Scribunto': '.lua', 'wikitext': '.wikitext'}.get(model, '')
    own_folder = len(parts) == 1 or any(other.startswith(title + '/') for other in titles)
    folders = parts if own_folder and extension else parts[:-1]
    return os.path.join(base, *folders, parts[-1] + extension)


def files():
    for folder, _, names in os.walk(PAGES):
        for name in sorted(names):
            if not name.startswith('.'):
                yield os.path.join(folder, name)


def changed_by_saving(path):
    """Why the wiki would save something other than this file, or None. Wikitext isn't checked."""
    if path.endswith(('.wikitext', '.mediawiki')):
        return None
    with open(path, encoding='utf-8') as file:
        text = file.read()
    found = re.search(r'~{3,}|\{\{\s*(?:safe)?subst:', text)
    if found:
        line = text.count('\n', 0, found.start()) + 1
        return 'has %s on line %d, which the wiki replaces when it saves the page' % (found.group(), line)
    if path.endswith('.json'):
        try:
            tidy = json.dumps(json.loads(text), ensure_ascii=False, indent='\t')
        except ValueError as error:
            return 'is not valid JSON: %s' % error
        if tidy != text.rstrip():
            return 'is not laid out as the wiki saves JSON: indent it with tabs, one item to a line'
    return None


def check():
    seen, problems = {}, []
    for path in files():
        title = title_of(path)
        where = os.path.relpath(path, ROOT)
        if title is None:
            problems.append(where + ' is not a wiki page')
        elif title in seen:
            problems.append('%s and %s are both %s' % (seen[title], where, title))
        else:
            seen[title] = where
    return seen, problems


if __name__ == '__main__':
    if sys.argv[1:] == ['--check']:
        pages, found = check()
        for where in pages.values():
            reason = changed_by_saving(os.path.join(ROOT, where))
            if reason:
                found.append('%s %s' % (where, reason))
        print('\n'.join(found + ['%d pages, %d problems' % (len(pages), len(found))]))
        sys.exit(bool(found))
    for argument in sys.argv[1:]:
        print(title_of(argument) or argument + ' is not a wiki page')
