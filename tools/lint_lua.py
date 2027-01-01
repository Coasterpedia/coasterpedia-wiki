#!/usr/bin/env python3
"""Reject a Scribunto module that Lua 5.1 can't load.

Scribunto runs Lua 5.1. The offline harnesses run 5.4, which accepts a larger
language, so `luac5.4 -p` passing says nothing about whether the wiki will load
the file. Runtime additions (table.unpack, utf8, …) are stripped by each
harness's env.lua; this catches the ones that are SYNTAX, which no runtime shim
can reach. It then asks Lua 5.1's own compiler, luac5.1, to parse each file, which
finds any other mistake in the syntax.

    python3 tools/lint_lua.py              every module in pages/
    python3 tools/lint_lua.py <file> ...

Exits non-zero and names every offence. Comments and string literals are
skipped, so a line explaining `table.unpack` does not trip it.

Module:Citation/CS1 is skipped. Pass --all to check it too.
"""
import pathlib
import re
import shutil
import subprocess
import sys

# (pattern, what it is, when it arrived)
RULES = [
    (r'(?<![/])//(?![/])',            'integer division //',        '5.3'),
    (r'\bgoto\s+[A-Za-z_]',           'goto',                       '5.2'),
    (r'::\s*[A-Za-z_][A-Za-z_0-9]*\s*::', 'a goto label',           '5.2'),
    (r'<\s*(?:close|const)\s*>',      'an attribute (<close>/<const>)', '5.4'),
    (r'(?<![<>=~])[~](?!=)',          'bitwise ~',                  '5.3'),
    (r'(?<!<)<<(?!<)|(?<!>)>>(?!>)',  'a bit shift',                '5.3'),
    (r'\btable\.(unpack|pack|move)\b','table.%s',                   '5.2'),
    (r'\bmath\.(type|tointeger|ult)\b','math.%s',                   '5.3'),
    (r'\bstring\.(pack|unpack|packsize)\b', 'string.%s',            '5.3'),
    (r'\butf8\s*\.',                  'the utf8 library',           '5.3'),
    (r'\brawlen\b',                   'rawlen',                     '5.2'),
    (r'\bcoroutine\.(close|isyieldable)\b', 'coroutine.%s',         '5.2'),
]


def strip_noise(line):
    """Blank out string literals and a trailing line comment."""
    out, i, n = [], 0, len(line)
    while i < n:
        c = line[i]
        if c == '-' and line.startswith('--', i):
            break
        if c in '"\'':
            quote, i = c, i + 1
            out.append(' ')
            while i < n:
                if line[i] == '\\':
                    i += 2
                    continue
                if line[i] == quote:
                    i += 1
                    break
                i += 1
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def check(path):
    bad, in_block = [], False
    for n, raw in enumerate(open(path, encoding='utf-8'), 1):
        # Long comments and long strings: [[ … ]] / [==[ … ]==]
        if in_block:
            if re.search(r'\]=*\]', raw):
                in_block = False
            continue
        if re.search(r'--\[=*\[', raw) and not re.search(r'\]=*\]', raw):
            in_block = True
            continue
        line = strip_noise(raw)
        if not line.strip():
            continue
        for pattern, what, since in RULES:
            m = re.search(pattern, line)
            if m:
                name = what % m.group(1) if '%s' in what else what
                bad.append((n, name, since, raw.rstrip()))
    return bad


def main(paths):
    everything = '--all' in paths
    paths = [p for p in paths if p != '--all']
    if not paths:
        pages = pathlib.Path(__file__).resolve().parent.parent / 'pages'
        paths = [str(p) for p in sorted(pages.rglob('*.lua'))]
    if not everything:
        # Wikipedia's citation module has links in its comments that look like Lua 5.3's //.
        paths = [p for p in paths if '/Citation/CS1/' not in p]

    failed = False
    for path in paths:
        for n, what, since, text in check(path):
            failed = True
            print(f'{path}:{n}: {what} is Lua {since}; Scribunto is 5.1')
            print(f'    {text.strip()}')
    compiler = shutil.which('luac5.1')
    if not compiler:
        print('luac5.1 is not installed, so only the patterns were checked')
    elif paths:
        done = subprocess.run([compiler, '-p', *paths], capture_output=True, text=True)
        if done.returncode:
            failed = True
            print(done.stderr.strip())
    if failed:
        print('\nLua 5.1 only. The harness runs 5.4 and will not catch these.')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
