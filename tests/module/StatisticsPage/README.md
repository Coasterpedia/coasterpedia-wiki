# StatisticsPage harness

```bash
cd Modules/StatisticsPage-harness
lua5.4 run.lua        # checks; writes out.html
python3 ../../Tools/lua51-lint.py ../StatisticsPage.lua ../ValueTally.lua
```

Modules load straight from `Modules/`. `env.lua` is the YearHub harness's.

`fixtures.lua` is real Cargo data from 20 December 2026. Countries and
manufacturers hold only each table's largest rows, with the other countries
spread over `Elsewhere 1` to `Elsewhere 20`. So the totals are right, but "See
all 39 countries" isn't the real number.

To see it in Citizen, save the live page's HTML and wrap the output in it:

```bash
curl -A 'Mozilla/5.0 (wiki maintenance script)' -o shell.html https://coasterpedia.net/wiki/Coasterpedia:Statistics
python3 preview.py shell.html
```

Then open `preview.html` through the `harness-static` server. `shell.html`,
`preview.html` and `css/` are throwaway. Once the new page is live the shell
already holds it, and `preview.py` still swaps in the local one.
