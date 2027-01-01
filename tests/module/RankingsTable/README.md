# RankingsTable harness

```bash
cd Modules/RankingsTable-harness
cp ../RankingsTable.lua ../RankingsRegistry.lua ../Continents.lua ../RankingsFormat.lua \
   ../Records.lua ../Scope.lua ../Status.lua ../CargoUtils.lua ../LeadImage.lua \
   ../Segmented.lua .
luac5.4 -p RankingsTable.lua && lua5.4 run.lua
```

Two seams beyond the portal harness: `_G.TITLE_EXISTS( title )` decides what
`mw.title.new().exists` says, which is how the region switcher's
present/absent branches get tested at all.

**Order the Cargo driver's branches by specificity.** The succession query
selects `Height_Metric = Value` as the ranking query does — match it loosely and
the sweep silently receives ranking rows with no dates.

Pinned down here:

- Ties share a rank and consume the ones after them; an unranked row takes no
  rank and does not consume one either.
- A tie is decided on the figure as printed, not as stored (Behemoth 70.1 m
  and Diamondback 230 ft are both 70.1), in title order, and a tie on the last
  rank is never cut. `_G.HISTORY` feeds the name-at-the-time read.
- `standing but not operating` groups as **transit**, not ended. An earlier
  assertion said ended and passed only because the rows it ran against had no
  status at all.
- **No gap query.** The "Not yet ranked" block below the table went on
  2026-09-22; one line under the answer says where the figures come from.
- Records is asked for `Location`, which only some tables have.

- Site policy: a `country=USA` page renders in `{{Feet}}` throughout, a
  `region=north-america` page in `{{Metres}}` — a continent is not a country.
  Conversions are checked against the live pages: 162 m is 531.5 ft and Kingda
  Ka's 456 ft round-trips exactly.

One more seam since the third pass:

- **`_G.TITLE_EXISTS` is set before the first render**, not only in the switcher
  block, because `Module:RankingsTable` memoises the `File:<country>.svg` lookup
  for the life of the module. Setting it afterwards cannot change what the flag
  cache already decided.

What the third pass pinned down:

- **No `<thead>` and no `<tbody>`.** MediaWiki's sanitiser escapes them and the
  HTML parser then foster-parents the escaped text out of the table, above it.
  Asserting on `cp-rk__row--head` alone would not catch a regression; the
  assertions are `not html:find('<thead')` as well.
- **`cut()` counts ranked rows**, so a limit of 25 does not end at rank 22.
- **A preset reaches the WHERE clause** — the wooden one adds `Wooden`, the
  shuttle one *removes* the `Shuttle` arm, and the parent keeps it.
- **A country with no flag file is skipped**, not red-linked.

## Lua 5.1

**Scribunto is Lua 5.1. `lua5.4` is what is installed here.** The gap is not
theoretical: `table.unpack` passed 83 assertions offline and threw a red Lua
error on the article.

`env.lua` removes the 5.2+ runtime additions and restores the 5.1 ones, so a
module reaching for them fails here first. Syntax it cannot reach — `goto`,
`::labels::`, `//`, `<const>`, the bitwise operators — so run the linter too:

```bash
python3 Tools/lua51-lint.py Modules/*.lua Modules/*/*.lua
```

`luac5.4 -p` passing says nothing about whether the wiki will load the file.

## Fourth pass (2026-09-23), after the live comparison

- `_G.RANKED_ROWS` replaces the height rows for one render — how the lede is
  tested against an unranked top row (Kingda Ka on North America).
- `TRACK` / `RIDER` answer the two inversion measures. The rider branch comes
  first: its expression mentions `Track_Inversions` too.
- The mock language object has `ucfirst` / `lcfirst`, which the lede now uses.
- A tie never takes a record: the fixture is the real 97° run (Vild-Svinet,
  Typhoon, Rage) that used to hand over alphabetically.
