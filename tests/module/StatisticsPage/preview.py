#!/usr/bin/env python3
"""Put out.html inside the live page's own HTML and CSS, as preview.html.

    lua5.4 run.lua && python3 preview.py shell.html

shell.html is a saved copy of https://coasterpedia.net/wiki/Coasterpedia:Statistics.
Converts only the wikitext this module emits: headings and links.
"""
import html
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).parent
MODULES = HERE.parent
SITE = 'https://coasterpedia.net'


def css(url):
    cached = HERE / 'css' / (re.sub(r'\W+', '_', url)[-80:] + '.css')
    if not cached.exists():
        cached.parent.mkdir(exist_ok=True)
        req = urllib.request.Request(SITE + url, headers={'User-Agent': 'Mozilla/5.0 (wiki maintenance script)'})
        cached.write_bytes(urllib.request.urlopen(req).read())
    return cached.read_text().replace('url(/', 'url(' + SITE + '/')


def scoped(path):
    """TemplateStyles: every selector under .mw-parser-output."""
    text = re.sub(r'/\*.*?\*/', '', path.read_text(), flags=re.S)

    def rule(m):
        sel = m.group(1)
        if sel.strip().startswith('@'):
            return m.group(0)
        return ', '.join('.mw-parser-output ' + s.strip() for s in sel.split(',')) + ' {'
    return re.sub(r'([^{};]+)\{', rule, text)


def wikitext(body):
    body = re.sub(r'\[\[Category:[^\]]+\]\]', '', body)
    body = re.sub(r'\[\[:?([^\]|]+)\|([^\]]+)\]\]', lambda m: link(m[1], m[2]), body)
    body = re.sub(r'\[\[:?([^\]|]+)\]\]', lambda m: link(m[1], m[1]), body)
    body = re.sub(r'\[(https://\S+) ([^\]]+)\]', r'<a class="external text" href="\1">\2</a>', body)
    parts = re.split(r'\n== (.+?) ==\n', body)
    out = parts[0]
    for title, content in zip(parts[1::2], parts[2::2]):
        out += (f'<section data-mw-section-id="-1"><div class="mw-heading mw-heading2"><h2 id="{title}">{title}</h2>'
                f'</div>{content}</section>')
    return out


def link(page, text):
    return f'<a href="{SITE}/wiki/{urllib.parse.quote(page.replace(" ", "_"))}">{text}</a>'


def main():
    shell = Path(sys.argv[1]).read_text()
    body = (HERE / 'out.html').read_text()
    body = re.sub(r'<!--ts:Module:(.+?)-->', lambda m: '<style>' + scoped(MODULES / m[1]) + '</style>', body)
    start = re.search(r'<div class="(?:cp-stats )?cp-module-page"', shell).start()
    end = shell.index('</div>', shell.rindex('</section>', 0, shell.index('id="catlinks"') if 'id="catlinks"' in shell else len(shell)))
    page = shell[:start] + wikitext(body) + '</section>' + shell[end:]
    page = re.sub(r'<link rel="stylesheet" href="([^"]+)">',
                  lambda m: '' if 'noscript' in m[1].split('modules=')[1][:9] else '<style>' + css(html.unescape(m[1])) + '</style>', page)
    page = re.sub(r'<script.*?</script>', '', page, flags=re.S)
    page = page.replace('client-nojs', 'client-js').replace('performance-mode-clientpref-1', 'performance-mode-clientpref-0')
    # The year and quarter switch, as Gadget:Segmented builds it.
    gadget = (MODULES.parent / 'Gadgets/Segmented/segmented.js').read_text()
    page = page.replace('</body>', '<script>window.mw = { hook: function () { return { add: function ( f ) '
                        '{ f( [ document ] ); } }; } };</script><script>' + gadget + '</script></body>')
    (HERE / 'preview.html').write_text(page)


main()
