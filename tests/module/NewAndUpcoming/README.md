# NewAndUpcoming harness

Offline checks for `Modules/NewAndUpcoming.lua`, in the shape the other module
harnesses in this repo use: a mock `mw` (`env.lua`, shared with MapData) plus
the extras this module needs — `mw.language:formatDate`, a recordable
`mw.ext.cargo.query`, and stubs for `Module:Arguments` / `Module:ImageGallery`.
`Module:CargoUtils` is loaded for real, so the subtitle's link-stripping is
genuinely exercised. So are `Module:Scope`, `Module:Milestones` and
`Module:LeadImage`, read straight from `../`: the queries and the park-day
collapse live there now, and these checks are what proves the lift.

```bash
cd Modules/NewAndUpcoming-harness
cp ../NewAndUpcoming.lua Module_NewAndUpcoming.lua
cp ../CargoUtils.lua     Module_CargoUtils.lua
lua5.4 run.lua           # 58 checks
luac5.4 -p ../NewAndUpcoming.lua
```

`preview.lua` renders the three cards from `fixtures.lua` — real Cargo rows
pulled 2026-09-08, plus a preview-only fourth card of the awkward dates and
subtitle fallbacks — into `cards.html`, which the repo's `.whatsnew-preview.html`
wraps in the live Citizen token values.

`fixtures.lua` is keyed by **source table**, because a card runs one query per
table and the park table's rows have no `Park` column. `SERVE( fixture )`
(env_extra) routes each query to the matching key, answers the manual-image
lookup from every `Image=` the fixture carries, and answers the park-day
suppression lookup — the second `Amusement_Parks` query, told apart by having no
`Amusement_Parks.Name` in its SELECT — from `fixture.parkDates`.

A card shows ten rows, so anything the live fixtures push past the tenth row is
asserted against a small purpose-built fixture instead of the real one.

`env_extra.lua` freezes "now" to `NOW_YEAR`, because the date column's decision
to print a year or not depends on the current one.
