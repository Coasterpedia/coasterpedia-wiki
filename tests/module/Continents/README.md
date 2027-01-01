# Continents harness

Covered by `../RankingsRegistry-harness/run.lua`, which loads both modules —
the registry's regions *are* `Continents.all()`, so testing them apart would
mean testing the seam twice and the join not at all.

```bash
cd Modules/RankingsRegistry-harness
cp ../RankingsRegistry.lua ../Continents.lua .
luac5.4 -p Continents.lua RankingsRegistry.lua && lua5.4 run.lua
```

The assertions that matter: exactly seven transcontinental countries, each in
exactly two continents; `primaryOnly` partitions the world (no country twice)
**and** loses nobody; and every primary is one of that country's own
continents. The lists were lifted from `Module:RecordsTable`, so a change that
breaks those invariants is a change to what the live regional pages produce.
