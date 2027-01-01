-- Phase 4 distribution BUILDER proof (Node 2, data-production half). Proves the
-- part drive_scorer deliberately fabricated: the fraction-strictly-below quantile
-- math, direction-awareness, the discrete-clump handling, and the sample/truncation
-- guards. Test 7 closes the loop: it feeds the builder's stored rows straight into
-- the SCORER's percentileOf, proving the two halves compose across the table
-- contract (Coaster_Distribution) without either importing the other.

require('tenv')
local B = dofile('Module_Coaster_distribution.lua')

-- scorer side, for the round-trip
package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end
local Tiered = require('Module:Infobox/tiered/sandbox')

-- ── assertion helpers ────────────────────────────────────────────────────────
local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
-- breakpoints as { [pct] = value }
local function byPct(bps) local t = {} for _, b in ipairs(bps) do t[b.pct] = b.value end return t end
-- repeat a value k times into t
local function rep(t, v, k) for _ = 1, k do t[#t + 1] = v end return t end

-- ── 1. Continuous 'up': ordinary nearest-rank percentile ─────────────────────
do
	local vals = {} for i = 1, 1000 do vals[i] = i end
	local bp = byPct(B._breakpointsFor(vals, 'up', 0))
	check('1 p90 = 901',  bp[90] == 901)
	check('1 p95 = 951',  bp[95] == 951)
	check('1 p99 = 991',  bp[99] == 991)
	check('1 p100 = 1000 (top)', bp[100] == 1000)
end

-- ── 2. Discrete clump (inversions): 0-clump must NOT reach the foot ──────────
do
	local vals = {}
	rep(vals, 0, 900); rep(vals, 1, 50); rep(vals, 2, 30); rep(vals, 3, 15); rep(vals, 4, 4); rep(vals, 5, 1)
	local bp = byPct(B._breakpointsFor(vals, 'up', 0))
	check('2a p90 breakpoint jumps the 0-clump to 1 (not 0)', bp[90] == 1)
	check('2b p90 value is strictly above 0',                 bp[90] > 0)
	check('2c higher pct → rarer values (p95=2, p99=4)',      bp[95] == 2 and bp[99] == 4)
	check('2d top = 5',                                       bp[100] == 5)
end

-- ── 3. Direction 'down' (opened years): older = more notable ─────────────────
do
	local vals = {}
	rep(vals, 2020, 900); rep(vals, 1980, 50); rep(vals, 1960, 30); rep(vals, 1940, 15); rep(vals, 1920, 4); rep(vals, 1901, 1)
	local bp = byPct(B._breakpointsFor(vals, 'down', 0))
	check('3a p90 = 1980 (recent-ish foot)',  bp[90] == 1980)
	check('3b p99 = 1920',                     bp[99] == 1920)
	check('3c p100 = 1901 (oldest, top)',      bp[100] == 1901)
	check('3d values DESCEND as pct ascends',  bp[90] > bp[95] and bp[95] > bp[99] and bp[99] > bp[100])
end

-- ── 4. Monotonicity in notability for both directions ────────────────────────
do
	local vals = {} for i = 1, 500 do vals[i] = i * 1.5 end
	local up = B._breakpointsFor(vals, 'up', 2)
	local okUp = true for i = 2, #up do if up[i].value < up[i-1].value then okUp = false end end
	check('4a up: breakpoint values non-decreasing with pct', okUp)
	local yrs = {} for i = 1, 500 do yrs[i] = 1900 + i end
	local dn = B._breakpointsFor(yrs, 'down', 0)
	local okDn = true for i = 2, #dn do if dn[i].value > dn[i-1].value then okDn = false end end
	check('4b down: breakpoint values non-increasing with pct', okDn)
end

-- ── injected corpus for the full-build tests ─────────────────────────────────
-- cargo.query(SOURCE, "<Column>=v", args) → rows [{ v = ... }]. Keyed by column.
local CORPUS = {}
local function setColumn(col, values) local r = {} for _, x in ipairs(values) do r[#r+1] = { v = x } end CORPUS[col] = r end
mw.ext.cargo.query = function(_tbl, fields, _args)
	local col = tostring(fields):gsub('=v$', '')
	return CORPUS[col] or {}
end
local function resetStore() _G.__CARGO_ROWS = {} end
local function storedByAxis()
	local t = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do
		if r.table == 'Coaster_Distribution' then
			t[r.data.axis] = t[r.data.axis] or {}
			table.insert(t[r.data.axis], r.data)
		end
	end
	return t
end

-- Build a healthy corpus: length (continuous), inversions (clumpy), g-force,
-- opened (years); angle DELIBERATELY tiny to trip MIN_SAMPLE.
local function healthyCorpus()
	CORPUS = {}
	local len = {} for i = 1, 1000 do len[i] = i * 3 end            -- 3..3000 m
	setColumn('Track_Length_Metric', len)
	local inv = {}; rep(inv, 0, 700); rep(inv, 1, 200); rep(inv, 2, 70); rep(inv, 3, 25); rep(inv, 7, 4); rep(inv, 14, 1)
	setColumn('Track_Inversions', inv)
	local g = {} for i = 1, 800 do g[i] = tostring(2 + (i / 800) * 4) end  -- strings, 2..6 (pre-merge form)
	setColumn('GForce', g)
	local yr = {}; rep(yr, 2015, 800); rep(yr, 1990, 150); rep(yr, 1930, 40); rep(yr, 1905, 10)
	setColumn('Opened', (function() local o = {} for _, y in ipairs(yr) do o[#o+1] = y .. '-06-15' end return o end)())
	local ang = {} for i = 1, 50 do ang[i] = 70 + i end             -- only 50 → below MIN_SAMPLE
	setColumn('Angle', ang)
end

-- ── 5. Full build: stores rows per healthy axis; skips the sparse one ────────
do
	healthyCorpus(); resetStore()
	local stored, notes = B._build()
	local byAxis = storedByAxis()
	check('5a length built (7 breakpoints)',      byAxis['length'] and #byAxis['length'] == 7)
	check('5b inversions built',                  byAxis['inversions'] ~= nil)
	check('5c g-force built (parsed from strings)', byAxis['g-force'] ~= nil)
	check('5d opened built (year from Date)',     byAxis['opened'] ~= nil)
	check('5e angle SKIPPED (sample < MIN_SAMPLE)', byAxis['angle'] == nil)
	local skipNote = false for _, ntxt in ipairs(notes) do if ntxt:find('angle SKIPPED') then skipNote = true end end
	check('5f skip is reported in notes',         skipNote)
	check('5g stored rows carry axis/direction/pct/value',
		stored[1].axis and stored[1].direction and stored[1].pct and stored[1].value ~= nil)
	-- opened rows must carry direction 'down'
	check('5h opened rows are direction=down',    byAxis['opened'][1].direction == 'down')
end

-- ── 6. Truncation guard: a pull at the row limit warns ───────────────────────
do
	CORPUS = {}
	local big = {} for i = 1, 20000 do big[i] = i end   -- == PULL_LIMIT
	setColumn('Track_Length_Metric', big)
	resetStore()
	local _, notes = B._build()
	local warned = false for _, ntxt in ipairs(notes) do if ntxt:find('length') and ntxt:find('truncated') then warned = true end end
	check('6 pull at row-limit warns of possible tail truncation', warned)
end

-- ── 7. Round-trip: builder output → scorer percentileOf (the contract) ───────
-- Build distributions, then consume the STORED rows exactly as the scorer's
-- loadDistribution would, and assert percentileOf ranks correctly. This is the
-- proof the two halves compose across Coaster_Distribution.
do
	healthyCorpus(); resetStore()
	B._build()
	-- assemble the scorer-side cache from stored rows
	local dist = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do
		if r.table == 'Coaster_Distribution' then
			local d = r.data
			dist[d.axis] = dist[d.axis] or { direction = d.direction, points = {} }
			table.insert(dist[d.axis].points, { value = d.value, pct = d.pct })
		end
	end
	for _, e in pairs(dist) do table.sort(e.points, function(a, b) return a.pct < b.pct end) end

	local pOf = Tiered._percentileOf
	-- length: a near-top value scores high; a below-foot value scores nil (→0)
	check('7a length 2985 m scores high (>=99)',      (pOf(dist['length'], 2985) or 0) >= 99)
	check('7b length 500 m is below the foot (nil)',  pOf(dist['length'], 500) == nil)
	check('7c length 2900 outranks length 1500',
		(pOf(dist['length'], 2900) or 0) > (pOf(dist['length'], 1500) or -1))
	-- inversions clump: 0 below foot; 14 at top
	check('7d 0 inversions below foot (nil)',         pOf(dist['inversions'], 0) == nil)
	check('7e 14 inversions at the top (=100)',       pOf(dist['inversions'], 14) == 100)
	-- opened 'down': an old year scores; a modern year is below the foot
	check('7f opened 1905 scores (>=99, historic)',   (pOf(dist['opened'], 1905) or 0) >= 99)
	check('7g opened 2015 below foot (nil, not historic)', pOf(dist['opened'], 2015) == nil)
	check('7h older opened outranks newer',
		(pOf(dist['opened'], 1905) or 0) > (pOf(dist['opened'], 1990) or -1))
end

print(string.format('\n=== builder (Phase 4 distribution): %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
