# RankingsPortal harness

```bash
cd Modules/RankingsPortal-harness
cp ../RankingsPortal.lua ../RankingsRegistry.lua ../Continents.lua ../RankingsFormat.lua \
   ../Records.lua ../Scope.lua ../Status.lua ../LeadImage.lua ../CargoUtils.lua .
luac5.4 -p RankingsPortal.lua && lua5.4 run.lua
```

`env.lua` is an `mw.html` mock plus two seams: `_G.CARGO_DRIVER` answers
`mw.ext.cargo.query`, and `_G.FRAME.expandTemplate` records every conversion
template the module reaches for. `Module:Travelling` and `Module:ProductSchema`
are stubbed — neither is on the country or propulsion path.

**The driver returns rows keyed by the query's ALIAS, not by the Cargo column.**
Records selects `Height_Metric = Value`, so the mock row has `Value`. Keying it
by the column name makes every assertion pass against nothing.

What it pins down, beyond rendering:

- `propulsion` applies to `Roller_Coasters` and **not** to `Water_Slides` or
  `Rides`. Both tables have a `Class` column and only the coaster one holds
  roller/powered/alpine, so a shared dimension would quietly return nothing.
- A Europe scope labels itself `Europe` rather than reciting 49 country names.
- A figure is `Module:RankingsFormat.measurement` — `.cp-value` and `.cp-unit`
  inside a `.convertable-length` — and the portal expands **no** conversion
  template at all. That is what lets the stylesheet size the number and the
  unit apart, and what lets `Gadget:UnitSelect` rewrite each span in place
  instead of replacing the lot with flat text. `#_G.EXPANDED == 0` is the
  assertion that catches a regression back to `{{Metres}}`.
- An angle carries its degree sign inside `.cp-value` and gets no
  `.convertable-length` wrapper; a g-force's `g` is a separate word and does
  recede. Both match `Module:Infobox/common.get_scalar`.
- `opened` orders `ASC` — it is the one measure where smallest wins.
- Three records on one page is a hero; two is not. The hero goes to the page
  holding the **most**, with registry order breaking a tie — not to the first
  page that reaches three.
- No `.t-card`. Its rules live in `Module:Card/styles.css`, which only loads
  when that module runs, so the class reached the page with nothing behind it
  and the cards rendered unframed.

- **Do not end-anchor the measure alias.** `Module:Records` appends optional
  columns after `<metric> = Value`, so a driver matching `= Value%s*$` silently
  stops finding any measure and every record renders empty.

Third pass:

- **The driver reads the WHERE.** A preset asks the same measure with a
  different clause, so a driver that keys only on the field list answers every
  preset with the parent's holder and the portal looks like one ride holds
  everything. `BY_CLAUSE` matches Scope's parenthesised compare form
  (`(Tracks IS NOT NULL AND ...`), which Records' own `IS NOT NULL AND m > 0`
  guard is not — otherwise the plain inversions measure is mistaken for the
  inverting preset.
- **A preset does not count towards a hero sweep.** Falcon's Flight holds four
  records, not seven.
- **Every card carries a `Full ranking` link**, and the record's own label is
  not a link at all.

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
