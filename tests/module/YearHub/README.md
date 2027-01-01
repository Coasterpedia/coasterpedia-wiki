# YearHub harness

```bash
cd Modules/YearHub-harness
lua5.4 run.lua               # 95 checks; writes out.html
python3 ../../Tools/lua51-lint.py ../YearHub.lua ../Share.lua ../Provenance.lua ../OnThisDay.lua ../YearInReview.lua
```

Modules load straight from `Modules/`. `env.lua` is the YearInReview
harness's, plus `mw.html:node()`, tagless `mw.html.create()` and attributes in the order they were set.

- `counts.lua` is real per-year data from 2026-09-24. Rides 2023 moved is
  **119**: a `_pageName` join says 120, because Cargo's names compare case-blind
  and SpinOsaurus picks up the stints of Spinosaurus. `movedByYear` joins on
  `_pageID`, and the check pins that.
- The 24 September rows are real, and Hefei Sunac Land's coasters must fold into
  its line.
- A ride's Opened of 1780 is real data too. The hub shows it; the data gets fixed
  on the wiki, not here.
- No existence checks: a missing page is a red link.
