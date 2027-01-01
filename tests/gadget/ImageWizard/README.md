# ImageWizard offline harness

The JS counterpart of `Modules/ImageSubjects-harness`. Nothing in this directory
is deployed to the wiki — it exists so gadget logic can be proved before a file
is pasted into a `MediaWiki:Gadget-*` page.

```bash
cd Gadgets/ImageWizard-harness && npm install && npm test
```

The suites load the **real** gadget files from `../ImageWizard/`, so they test
the shipping code rather than a transcription of it:

* `tests/templates.js` — compiles every `.vue` file's `<template>` with
  `@vue/compiler-sfc`. The other suites drive `setup()` and so only ever compile
  the `<script>`, which let a broken template ship once: `{{ '{{' + x + '}}' }}`
  closes its own interpolation early and takes the gadget down on load while
  every assertion stays green. Not a rendering test — it asks only whether
  ResourceLoader could parse the file at all.
* `tests/api.js` — reads `image-wizard-api.js` verbatim, appends one export
  line, and runs it under a minimal `mw` shim. Covers the file-page wikitext
  (`|type=`, `|attraction=`), the auto-categories, the title stem, the
  extension a photo publishes under (a fetched photo's display name is the
  source's TITLE and usually carries none — the stashed extension is the
  authority), and the escaping that stops a typed `|` or `}}` ending the
  parameter, or the template, early.
* `tests/components.js` — compiles each `.vue` file's `<script>` with a shimmed
  `require` (real Vue, the real api module with its network/browser calls
  stubbed over, stubbed Codex and sibling components) and calls `setup()`
  directly. Covers the cascade's selection rules, the ride picker's kind
  scoping and grouping (and that a stint's showman leaves with the stint), the
  subject stage's completeness, projection, and its one externally-writable
  field, the upload stage's refusals — a link already in the batch, a second
  album, and a pre-flight rejection an embedded run would otherwise never show
  — the cull stage's hand-off to the queue, the category picker's existence
  checks, and the file-page editor's seed-and-save (including that an untouched
  title never renames and an untouched description is never rewritten).
* `tests/docedit.js` — the file-page editor's provable halves: the wikitext
  codec (`image-wizard-wikitext.js`, pure string work — reading and splicing
  template params and category links without disturbing anything either side)
  and the subject ↔ template-param round-trip in the real api. The codec suite
  is the one to extend first when a file page turns up in a shape it mangles.
  Note in particular the battery for a patch that both ADDS and REMOVES a
  param: those two edits can target the same offset, and getting their order
  wrong corrupted the page rather than failing.

* `tests/flickr.js` — Flickr's small copies: recognising a download by its name,
  what counts as small, taking an original on Upload and Source, and replacing
  files already on the wiki. Picture comparison needs a real browser, so check it
  in `preview.html` (`pv.load( 'image-wizard-flickr.js' ).samePicture( a, b )`).

`preview.html` draws the real wizard against a stand-in wiki and Flickr. The
comment at its top lists what it can show.

`setup()` returns raw refs; the harness proxies them through `vue.unref` so
assertions can read them the way a template would.
