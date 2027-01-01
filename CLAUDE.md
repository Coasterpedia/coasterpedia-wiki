# Coasterpedia wiki code

MediaWiki wiki (Citizen skin, ~25,000 articles) documenting amusement rides.
This repo holds its Lua modules, TemplateStyles, templates, gadgets and site
CSS, along with some interface messages, help pages and policies. Articles are not here.

**Merging to `main` copies the changed pages to the wiki.** Make every change in
a pull request, and say in it which wiki pages will change. Don't edit these
pages on the wiki. `python3 tools/deploy.py` lists what the wiki is missing. It
changes nothing without `--save`, and only the workflow uses that. See
`docs/deploying.md`.

**`main` is what is on the wiki.** Check a page hasn't been edited there before
changing it here.

This repo is meant to be public. Keep out anything about a person, a server or
a key.

## Where things live

| Path | Wiki page |
| --- | --- |
| `pages/module/Mbox/Mbox.lua` | `Module:Mbox` |
| `pages/module/Mbox/README.mediawiki` | `Module:Mbox/doc` |
| `pages/module/Mbox/Example.lua` | `Module:Mbox/Example` |
| `pages/module/Mbox/styles.css` | `Module:Mbox/styles.css` |
| `pages/template/…` | `Template:…`, by the same rules, with `.wikitext` files |
| `pages/mediawiki/Patrol/Gadget-patrol.js` | `MediaWiki:Gadget-patrol.js`; the folder only groups files |
| `pages/mediawiki/Messages/…` | `MediaWiki:…`, the wording of the wiki's own interface |
| `pages/project/…` | `Coasterpedia:…` |
| `pages/help/…`, `pages/category/…` | `Help:…`, `Category:…` |
| `pages/main/…` | Ranking and year pages, which have no namespace |

A subpage with pages of its own gets a folder: `pages/module/Infobox/typed/typed.lua`
is `Module:Infobox/typed`. `tools/paths.py` is the definition.

`pages/mediawiki/Gadgets-definition.wikitext` is the only list of which files a
gadget loads. Edit it there.

Not every page is here. A doc page holding only `{{documentation}}` is left on
the wiki, and so are templates nobody has changed from this repo.

People edit the help, guide and policy pages on the wiki too. Run `python3
tools/deploy.py` before changing one, and if it was edited there, bring that
edit into the pull request first. Every night, `tools/wiki_edits.py` opens a pull
request with any such edits.

## Checks

    python3 tools/test_lua.py [word]
    python3 tools/test.py [word]
    python3 tools/paths.py --check
    python3 tools/lint_lua.py
    python3 -m unittest discover -b tests/tools

New module tests go in `testcases.lua` beside the module, which `test_lua.py`
runs. `tests/` holds the gadget tests and the older module tests. Move an older
one to `testcases.lua` when you're changing its module anyway.

## Design and writing

Follow `docs/design-standards.md` for anything a reader sees, including the
words. Change it in the same pull request as the thing that changes the rule.

The shared classes are the first block of `pages/mediawiki/Common.css`, and the
`t-` prefix belongs to that block. Keep it first in the file, because components
override it by source order. A new shared class needs a new job, and a new page
that wants one isn't a new job.

## Data layers

**A page that counts, ranks or lists attractions does not query Cargo itself.**
It builds a `Module:Scope`, asks a render-free layer-2 module, and draws the
rows. Layer 2 today: `Counts`, `Records`, `LinkTally` / `ManufacturerTally` /
`ParkTally`, `ValueTally`, `TimeSeries`, `Milestones`, `ProductRoster`,
`ParkRoster`, `Roster`, `LeadImage`, `Provenance`, `CompanyParks`, `CoasterTracks`. If none answers the question, extend Scope or add a
layer-2 module — do not write the query into the renderer.

- **Status is counted raw; the page bundles it.** `Counts.byStatus` and
  `Counts.sum`. "Can I ride it" and "can I photograph it" are different bundles,
  so no layer-2 module picks one.
- **`scope:filter(table)`**, not `scope:where(table)` plus a hand-appended
  namespace guard.
- **A new table or dimension is declared in Scope's registry**, never guessed:
  an unknown field kills the whole query silently.

## Travelling rule

**Where an attraction is comes from `Module:Travelling.classify`, nowhere else.**
A module that needs to know calls it (or `Travelling.clause` in SQL) and renders
the answer; it never tests Park, Owner or Location itself. First match wins:

1. Location, or an unlinked Park, starts with "travel" → **travelling**
2. Location starts with "in storage" / "stored" → **storage** — not travelling
3. Park is linked → **park**; with an Owner other than the park, **on loan**
4. Park is "Standalone" / "Stand alone" → **standalone**
5. Location names a place → **standalone**
6. No place, but an Owner or unlinked Park text → **travelling**
7. Nothing → **unknown**

A placeholder — `unknown`, `Owner unknown`, a bare country — counts as empty
before any of it. A linked company beside a travel marker is the showman, not a
park. On loan is `kind = 'park'` plus `onLoan`, never a kind of its own, so
every park count and photo spell still holds; storage at a park with an owner
stays storage.

Attractions record **Owner** (`|owner=`, Cargo `Owner`); `|operator=` is only
an alias. Parks keep separate Owner and Operator columns, and a photo still
names its showman in `Images.Operator`.

## Gotchas

- **TemplateStyles is prefixed `.mw-parser-output`**, so a module's styles can
  never reach gadget-rendered DOM. Shared appearance has to go in Common.css,
  which carries no such prefix — that is where the primitives live.
- **TemplateStyles is injected inline in the body**, so it beats Common.css and
  gadget CSS on any equal-specificity tie.
- **TemplateStyles is sanitised**; gadget CSS is not. `@container` is the real
  casualty: no sanitiser is registered for it, so it is dropped whole — which is
  why Module:ImageGallery's column steps sit in Common.css. `auto-fill` is
  accepted — css-sanitizer's grid matcher takes
  `repeat( auto-fill, minmax( 120px, 1fr ) )` — and 3.0.0 is expected to accept
  a `var()` inside `minmax()` too; confirm that one on deploy before relying
  on it. Since
  TemplateStylesExtender 3.0.0 `color-mix()`, `light-dark()`,
  `backdrop-filter` (unprefixed only — `-webkit-backdrop-filter` errors), `:has()`/`:is()`/`:where()`, `:focus-visible` and a
  `:not()` taking complex selectors are supported; `prefers-reduced-transparency`
  is still **unverified** — nothing on the wiki uses it. Every declaration is
  checked against its own property's grammar; a `var()` elsewhere in the file
  excuses nothing. A
  rejected declaration is dropped silently rather than breaking the page — the
  only trace is an error comment inside the emitted `<style>` — so the failure
  mode is a surface that quietly stays opaque. If a surface needs modern CSS
  and it is a gadget's own DOM, put the styles on the gadget line rather than
  in TemplateStyles; that is why the Attractions Browser's stylesheet moved out
  of `Template:AttractionBrowser/styles.css`.
- **No URLs in a module stylesheet.** 3.0.0 holds every `url()` to
  `$wgTemplateStylesAllowedUrls` — Commons uploads only — so a `data:` URI is
  refused, and it rejects `url()`, `image-set()`, `image()`, `src()` and
  `attr()` inside a custom property value outright. An icon mask therefore
  cannot be driven from TemplateStyles; Common.css or the gadget line paints
  it, as `Module:Button/styles.css` notes.
- **Don't write `var( --token, #hex )` fallbacks.** They tend to be another
  skin's values, such as `#36c` blue where the token resolves to our green, and
  they hide a token that isn't working.
- **Never a `<ref>` inside an infobox parameter.** The infoboxes are typed and
  strict — dropdowns validate against `strictValues`, dates feed Cargo `Date`
  columns — so an appended citation fails validation and lands in the "Data
  issues" panel. Citations go in the article body, on the sentence that makes
  the claim. Park data tables are uncited by design too; the Manual of Style
  sends those citations to the attraction article.
- **Parser cache**: changing a class name a module emits does not update the
  ~25,000 articles already cached. Emit both names for a full `refreshLinks`
  cycle before removing the old one.
- Gadgets reach Lua via `action=parse` returning JSON in a marker div. That is a
  data transport, not a render path — one network round-trip per query.

## Cargo

Ask before designing a schema change or a big automated edit, and don't work
around Cargo when the fix belongs in the schema. Three gotchas: `HOLDS` is
the only operator a list field takes, an unknown field kills the whole query
silently, and a list field's name inside a `WHERE` string literal breaks it
unless escaped.

Some comments in `pages/` mention DR numbers. Those are older design records
that aren't published. Where one still matters, its rule is in
`docs/design-standards.md` or here. Don't add new references to them.
