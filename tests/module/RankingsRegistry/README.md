# RankingsRegistry harness

Data-only module, so the harness is data-only too: no `mw.html`, no Cargo.
`env.lua` supplies `libraryUtil.checkType` and a no-op `strict`.

```bash
cd Modules/RankingsRegistry-harness
cp ../RankingsRegistry.lua ../Continents.lua .
luac5.4 -p Continents.lua RankingsRegistry.lua && lua5.4 run.lua
```

What it asserts, beyond the accessors: every record has exactly one `source`,
every preset resolves to a computable parent, and **every country appears in
exactly one region** — the lists are hand-written, so a duplicate would put a
country in two continents and double-count it in every regional ranking.
