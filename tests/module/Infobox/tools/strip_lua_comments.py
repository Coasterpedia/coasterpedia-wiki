#!/usr/bin/env python3
"""Lua-aware comment stripper.

Removes -- line comments and --[[ ]] / --[=[ ]=] block comments WITHOUT touching
-- sequences that appear inside string literals (short 'x' / "x" or long [[..]]).
Preserves all code bytes exactly; only comment spans are removed. Trailing
whitespace left by an inline comment removal is trimmed; lines that become blank
are dropped so the result is tidy.
"""
import sys

def strip(src):
    i, n = 0, len(src)
    out = []
    while i < n:
        c = src[i]
        # short string
        if c == '"' or c == "'":
            q = c
            out.append(c); i += 1
            while i < n:
                ch = src[i]
                out.append(ch)
                if ch == '\\' and i + 1 < n:
                    out.append(src[i+1]); i += 2; continue
                i += 1
                if ch == q:
                    break
            continue
        # long bracket string  [[ ... ]]  or [=[ ... ]=]
        if c == '[':
            j = i + 1
            eq = 0
            while j < n and src[j] == '=':
                eq += 1; j += 1
            if j < n and src[j] == '[':
                close = ']' + '=' * eq + ']'
                end = src.find(close, j + 1)
                if end == -1:
                    end = n
                else:
                    end += len(close)
                out.append(src[i:end]); i = end
                continue
            out.append(c); i += 1
            continue
        # comment?
        if c == '-' and i + 1 < n and src[i+1] == '-':
            k = i + 2
            # block comment --[[ / --[=[
            if k < n and src[k] == '[':
                m = k + 1; eq = 0
                while m < n and src[m] == '=':
                    eq += 1; m += 1
                if m < n and src[m] == '[':
                    close = ']' + '=' * eq + ']'
                    end = src.find(close, m + 1)
                    if end == -1:
                        end = n
                    else:
                        end += len(close)
                    i = end
                    continue
            # line comment: drop to end of line (keep the newline)
            end = src.find('\n', i)
            if end == -1:
                end = n
            i = end
            continue
        out.append(c); i += 1
    return ''.join(out)

def tidy(text):
    lines = text.split('\n')
    kept = []
    for ln in lines:
        stripped = ln.rstrip()
        if stripped == '':
            # collapse: skip if previous kept line is also blank
            if kept and kept[-1] == '':
                continue
            kept.append('')
        else:
            kept.append(stripped)
    # drop leading/trailing blank lines
    while kept and kept[0] == '':
        kept.pop(0)
    while kept and kept[-1] == '':
        kept.pop()
    return '\n'.join(kept) + '\n'

if __name__ == '__main__':
    data = open(sys.argv[1], encoding='utf-8').read()
    sys.stdout.write(tidy(strip(data)))
