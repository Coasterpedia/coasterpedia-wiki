#!/usr/bin/env python3
"""Add a cargo-query answer to live-cache.lua.

    python3 live-add.py '<MISSING json from live.lua>' <result.json>

<result.json> is the MCP cargo-query result ({"rows": [...]}), or a file the
MCP server saved when the result was too large to return inline.
"""
import json
import sys

KEYS = ['tables', 'fields', 'where', 'joinOn', 'groupBy', 'orderBy', 'limit']


def lua_str(s):
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\1', '\\001') + '"'


def main():
    query = json.loads(sys.argv[1])
    with open(sys.argv[2]) as f:
        rows = json.load(f)['rows']
    key = '\1'.join(str(query[k]) for k in KEYS)
    entries = {}
    try:
        with open('live-cache.json') as f:
            entries = json.load(f)
    except FileNotFoundError:
        pass
    entries[key] = rows
    with open('live-cache.json', 'w') as f:
        json.dump(entries, f)
    with open('live-cache.lua', 'w') as f:
        f.write('return {\n')
        for k, rs in entries.items():
            f.write('[' + lua_str(k) + '] = {\n')
            for r in rs:
                f.write('{' + ','.join('[' + lua_str(a) + ']=' + lua_str(b if b is not None else '') for a, b in r.items()) + '},\n')
            f.write('},\n')
        f.write('}\n')
    print(f'{len(rows)} rows cached; {len(entries)} queries in cache')


main()
