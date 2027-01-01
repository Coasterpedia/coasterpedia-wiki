require('strict')

--[[
	Module:Coaster distribution  —  Phase 4 world-distribution BUILDER.

	The data-production half of Phase 4, decoupled from the render-side scorer
	(Module:Infobox/tiered) by exactly one contract: the `Coaster_Distribution`
	Cargo table (columns axis / direction / pct / value). This module WRITES that
	table; /tiered READS it. Neither imports the other.

	Invoked MANUALLY on a maintenance page — {{#invoke:Coaster distribution|build}} —
	never at article render time. It pulls each contest axis's raw column from the
	coaster Cargo table, computes tail breakpoints in Lua (Cargo SQL can't express
	the percentile comfortably), and stores one row per (axis, breakpoint). The
	build populates the table for that page; the review gate is Cargo's own
	recreate-data → `Coaster_Distribution__Next` flow (rebuild the table, eyeball
	__Next, promote) — this module does not touch __Next itself.

	OPERATIONAL DISCIPLINE (not enforceable in code):
	  • Rebuild the COASTER tables first, this one SECOND — otherwise it quantiles
	    against stale coaster data.
	  • Review `__Next` before promoting; the promote is the site-wide gate.

	Only the five CONTEST axes are built (anchors height/speed no longer consult the
	distribution). Adding a scored axis is a one-line AXES entry here PLUS a tier-map
	slot in the coaster consumer; omitting either side degrades gracefully (an
	unscored tier axis falls to §7.2; an unread built axis is inert).
]]

local p = {}
local cargo = mw.ext.cargo

-- ── configuration ────────────────────────────────────────────────────────────
local DIST_TABLE  = 'Coaster_Distribution'
local SOURCE      = 'Roller_Coasters'
local PULL_LIMIT  = 20000    -- must exceed the corpus (≈3.6k) with headroom; the
                             -- build WARNS if a pull returns exactly this many
                             -- (the tail — the part that matters — may be cut).
local MIN_SAMPLE  = 200      -- axes with fewer non-null values are SKIPPED (a tiny
                             -- sample makes a p99.9 breakpoint noise); the scorer's
                             -- empty-axis fallback then scores that axis 0 → §7.2.
local BREAKPOINTS = { 90, 95, 97, 99, 99.5, 99.9, 100 }   -- the stored tail.

-- Pull a clean number from a raw cell that may be a number, a numeric string, a
-- formatted one, or (g-force, pre-merge) free text. Mirrors the typed leaf's
-- `numFrom`, so builder input and scorer `canonical` are extracted identically.
local function numFrom(v)
	if v == nil then return nil end
	return tonumber((tostring(v):gsub(',', '')):match('%-?%d+%.?%d*') or '')
end
-- Opened is a Cargo Date (e.g. "1997-03-22"); the axis value is its YEAR.
local function yearFrom(v)
	if v == nil then return nil end
	return tonumber(tostring(v):match('(%d%d%d%d)') or '')
end

-- Per-axis data binding. `column` is the canonical column in SOURCE (metric for
-- length, so builder input and scorer canonical share one scale); `direction`
-- 'up' = bigger more notable, 'down' = smaller more notable; `extract` pulls the
-- axis value from a raw cell; `round` decimals for the stored breakpoint (cosmetic,
-- for a readable __Next — does not affect selection order).
local AXES = {
	{ axis = 'length',     column = 'Track_Length_Metric', direction = 'up',   extract = numFrom,  round = 1 },
	{ axis = 'inversions', column = 'Track_Inversions',    direction = 'up',   extract = numFrom,  round = 0 },
	{ axis = 'angle',      column = 'Angle',               direction = 'up',   extract = numFrom,  round = 1 },
	{ axis = 'g-force',    column = 'GForce',              direction = 'up',   extract = numFrom,  round = 1 },
	{ axis = 'opened',     column = 'Opened',              direction = 'down', extract = yearFrom, round = 0 },
}
p._AXES = AXES

-- ── quantile core ─────────────────────────────────────────────────────────────
local function roundTo(x, dp)
	local m = 10 ^ (dp or 0)
	return math.floor(x * m + 0.5) / m
end

-- The breakpoint at percentile p, using the FRACTION-STRICTLY-BELOW convention
-- (in NOTABILITY order), which is what makes clumpy discrete axes rank correctly:
-- breakpoint(p) = the smallest-notability DISTINCT value v such that the fraction
-- of the sample with strictly-lower notability is >= p/100. On a big 0-inversions
-- clump this puts the p90 breakpoint at 1 (not 0), so 0 never meets the foot and
-- "1 inversion jumps past the whole zero-clump" — exactly the design intent. For
-- continuous axes with no ties it reduces to the ordinary nearest-rank percentile.
--   `s` must be sorted NOTABILITY-ascending: 'up' → value ascending; 'down' →
--   value descending (older year = higher notability). `up` selects which.
local function breakpointValue(s, p)
	local n = #s
	local need = p / 100 * n                 -- required strictly-below count
	for i = 1, n do
		if (i == 1 or s[i] ~= s[i - 1]) and (i - 1) >= need then
			return s[i]                      -- first distinct-run start clearing the bar
		end
	end
	return s[n]                              -- p = 100 (or need >= n): top notability
end

-- Compute the breakpoint rows for one axis from its raw value list.
local function breakpointsFor(values, direction, round)
	local up = direction ~= 'down'
	local s = {}
	for i = 1, #values do s[i] = values[i] end
	table.sort(s, function(a, b) if up then return a < b else return a > b end end)
	local out = {}
	for _, pct in ipairs(BREAKPOINTS) do
		out[#out + 1] = { pct = pct, value = roundTo(breakpointValue(s, pct), round) }
	end
	return out
end
p._breakpointsFor = breakpointsFor

-- Pull one axis's non-null values from the source table (aliased to `v` for a
-- stable result key regardless of column-name spacing). Returns the value list and
-- the raw row count (to detect truncation).
local function pullAxis(bind)
	local rows = cargo.query(SOURCE, bind.column .. '=v', {
		limit = PULL_LIMIT,
		where = bind.column .. " != ''",
	}) or {}
	local values = {}
	for _, row in ipairs(rows) do
		local x = bind.extract(row.v)
		if x ~= nil then values[#values + 1] = x end
	end
	return values, #rows
end

-- ── entry point ───────────────────────────────────────────────────────────────
-- Build the distribution: declare the table, store every breakpoint row, and
-- return a human-readable summary (the review surface on the maintenance page,
-- alongside Cargo's __Next). Split so a harness can drive the storing half
-- (p._build) without a live frame for the declare.
function p._build()
	local stored, notes = {}, {}
	for _, bind in ipairs(AXES) do
		local values, rawCount = pullAxis(bind)
		if rawCount >= PULL_LIMIT then
			notes[#notes + 1] = string.format(
				'⚠ %s: pull hit the %d-row limit — the tail may be truncated; raise PULL_LIMIT.',
				bind.axis, PULL_LIMIT)
		end
		if #values < MIN_SAMPLE then
			notes[#notes + 1] = string.format(
				'• %s SKIPPED: only %d values (< MIN_SAMPLE %d) — scorer falls back to §7.2 for it.',
				bind.axis, #values, MIN_SAMPLE)
		else
			for _, bp in ipairs(breakpointsFor(values, bind.direction, bind.round)) do
				local row = { axis = bind.axis, direction = bind.direction, pct = bp.pct, value = bp.value }
				cargo.store(DIST_TABLE, row)
				stored[#stored + 1] = { axis = bind.axis, direction = bind.direction,
					pct = bp.pct, value = bp.value, sample = #values }
			end
		end
	end
	return stored, notes
end

local function declare()
	mw.getCurrentFrame():preprocess(table.concat({
		'{{#cargo_declare:_table=', DIST_TABLE,
		'|axis=String|direction=String|pct=Float|value=Float}}',
	}))
end

local function summaryTable(stored, notes)
	local out = { "{| class=\"wikitable sortable\"\n! Axis !! Dir !! Pct !! Value !! Sample" }
	for _, r in ipairs(stored) do
		out[#out + 1] = string.format('|-\n| %s || %s || %s || %s || %d',
			r.axis, r.direction, tostring(r.pct), tostring(r.value), r.sample)
	end
	out[#out + 1] = '|}'
	if #notes > 0 then out[#out + 1] = '\n' .. table.concat(notes, '\n') end
	return table.concat(out, '\n')
end

function p.build(frame)   -- luacheck: ignore frame
	declare()
	local stored, notes = p._build()
	return summaryTable(stored, notes)
end

return p
