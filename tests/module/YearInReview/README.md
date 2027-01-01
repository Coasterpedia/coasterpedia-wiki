# YearInReview harness

```bash
cd Modules/YearInReview-harness
lua5.4 run.lua               # fixtures: 134 checks
lua5.4 live.lua 2023 rides   # the real 2023 page, from cached Cargo answers
python3 ../../Tools/lua51-lint.py ../YearInReview.lua ../Provenance.lua ../Milestones.lua ../Scope.lua
```

The modules load straight from `Modules/`, not from copies, so the harness
cannot drift from what gets deployed.

## run.lua

Fixtures are real 2023 rows, trimmed to the columns each query selects. What it
pins down:

- **Moved is not new.** A page with a past-location stint moved; it did not open
  for the first time. Records' "biggest" drops moved pages too: Xtreme
  Elevation is the tallest 2023 row and moved from Santa's Village.
- **The latest stint is the latest `Closed`**, not Ordering 1 (the Chair-O-Plane
  at Helter Skelter Fun Park). Undated stints sort last.
- **Collapse is date and precision.** A year-only ride at a park that opened on
  3 March stays in the list.
- **Year-only dates sort last in their park** and print as the year.
- **A rename is at the same location, of something that had opened.** Hyperia's
  "Project Exodus" is a working name and is dropped.
- **No `<table>`, no `<thead>`**, and one `<details>` per list, never nested.

The Cargo driver answers by table and field shape. `CargoUtils.quoteList`
single-quotes, so the mock matches `'Title'`, not `"Title"`.

## live.lua

Replays real Cargo answers. Anonymous `action=cargoquery` is refused on the wiki,
so answers come through the MediaWiki MCP server:

1. `lua5.4 live.lua 2023 rides` prints each unanswered query as `MISSING {json}`.
2. Run it through `cargo-query` (limit 500 is the MCP cap; the key keeps the
   module's own limit).
3. `python3 live-add.py '<json>' <answer.json>` caches it in `live-cache.lua`.

The stint and park lookups are IN lists hundreds of titles long, so they are
answered from pooled queries in `live-pools.lua`, filtered as the IN list
would filter them: stints of every page that opened that year, and the year's
parks (only a park opened that year can share a ride's opening date).

Checked 2026-09-24 against 2023 rides: 134 opened (110 at parks, 21
travelling, 3 standalone), 119 moved (42 to a park, 77 on the road), 3 parks
opened with rides, 3 renames. Closures were not replayed; the fixture run
covers their order.

## Lua 5.1

`env.lua` strips the 5.2+ runtime; `Tools/lua51-lint.py` catches the syntax.
