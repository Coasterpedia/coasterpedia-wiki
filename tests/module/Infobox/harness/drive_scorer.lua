-- Phase 4 coaster scorer proof (Node 2). Exercises the scoring behaviour BEHIND
-- the content-agnostic boundary: the world-distribution read, the straight ramp,
-- the anchored-plus-contest priority bands, and the per-axis eligibility gates
-- (inversions floor; opened operating-only + recent/historic, never a filler).
--
-- The distribution is INJECTED via a fake mw.ext.cargo.query so the scorer can be
-- proven offline with fabricated breakpoints (the builder that computes real
-- breakpoints is a separate module with its own battery). A faithful feet->metres
-- switchUnit is installed so the metric-canonical scoring path is genuinely
-- exercised (the default harness mock stubs conversion).

require('tenv')

-- Faithful unit conversion for the imperial-canonical test (default mock is a
-- non-numeric stub). Install before typed is loaded so it binds this version.
local function faithfulSwitch(stored, units, target, _fmt)
	if stored == nil then return nil end
	local n = tonumber(stored)
	if n == nil then return stored end
	if tostring(units):lower():find('imp') then
		if target == 'meters' or target == 'metres' then return tostring(n * 0.3048) end
		if target == 'km/h' then return tostring(n * 1.609344) end
	end
	return tostring(n)   -- metric input: identity
end
package.loaded['Module:UnitConverter']  = { switchUnit = faithfulSwitch }
package.preload['Module:UnitConverter'] = function() return { switchUnit = faithfulSwitch } end

package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end
local Tiered = require('Module:Infobox/tiered/sandbox')
Tiered._currentYear = function() return 2026 end   -- pin recency reference

local common = require('Module:Infobox/common/sandbox')
common.processDate = function(d)
	if d ~= nil and (d:sub(1,2)=='c.' or d:sub(-1)=='s') then return nil end
	return d
end
local Typed = dofile('new_typed.lua')

-- ── injectable distribution + a query-call counter (for the memo guard) ──────
local QUERY_CALLS = 0
local DIST = {}   -- list of { axis, direction, pct, value } rows
local function setDist(rows)
	DIST = rows
	Tiered._resetDistribution()   -- clear the module-level memo between pages
end
mw.ext.cargo.query = function(_tables, _fields, _args)
	QUERY_CALLS = QUERY_CALLS + 1
	return DIST
end

-- Fabricated world breakpoints (metric). Tail only, foot at p90.
local FULL_DIST = {
	{ axis='length',     direction='up',   pct=90, value=1000 },
	{ axis='length',     direction='up',   pct=95, value=1200 },
	{ axis='length',     direction='up',   pct=99, value=1500 },
	{ axis='length',     direction='up',   pct=100, value=2500 },
	{ axis='inversions', direction='up',   pct=90, value=1 },
	{ axis='inversions', direction='up',   pct=95, value=3 },
	{ axis='inversions', direction='up',   pct=99, value=7 },
	{ axis='inversions', direction='up',   pct=100, value=14 },
	{ axis='angle',      direction='up',   pct=90, value=80 },
	{ axis='angle',      direction='up',   pct=99, value=95 },
	{ axis='angle',      direction='up',   pct=100, value=100 },
	{ axis='g-force',    direction='up',   pct=90, value=4 },
	{ axis='g-force',    direction='up',   pct=99, value=5.5 },
	{ axis='g-force',    direction='up',   pct=100, value=6.5 },
	{ axis='opened',     direction='down', pct=90, value=1980 },  -- older = more notable
	{ axis='opened',     direction='down', pct=95, value=1960 },
	{ axis='opened',     direction='down', pct=99, value=1930 },
	{ axis='opened',     direction='down', pct=100, value=1901 },
}

-- §7.2 tier map, height + speed flagged as anchors.
local TIER = {
	heroSlots = 4,
	statusKey = 'status',
	hero = {
		{ key = 'height',     icon = 'TI-Mountain.svg',          alt = 'Height',     suffix = 'tall', anchor = true },
		{ key = 'speed',      icon = 'TI-Gauge.svg',             alt = 'Speed',                       anchor = true },
		{ key = 'length',     icon = 'TI-Arrows-horizontal.svg', alt = 'Length',     suffix = 'long' },
		{ key = 'inversions', icon = 'TI-Rotate.svg',            alt = 'Inversions', suffix = 'inversions' },
		{ key = 'angle',      icon = 'TI-Angle.svg',             alt = 'Steepest drop', valueSuffix = '°', heroUnit = 'drop' },
		{ key = 'g-force',    icon = 'TI-Letter-g.svg',          alt = 'G-Force',    heroUnit = 'G-Force' },
		{ key = 'opened',     icon = 'TI-Calendar.svg',          alt = 'Opened' },
	},
}

local function build(args)
	local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC' } })
	ib:renderHeroTier({ tiers = TIER })
	ib:renderSection({ title = 'SPECS', content = {
		ib:renderStatus({ param = 'status' }),
		ib:renderLength({ param = 'height', metric = true }),
		ib:renderSpeed({ param = 'speed', metric = true }),
		ib:renderLength({ param = 'length', metric = true }),
		ib:renderInteger({ param = 'inversions', allowZero = true }),
		ib:renderFloat({ param = 'angle', unit = '°' }),
		ib:renderFloat({ param = 'g-force', unit = " ''g''" }),
		ib:renderDate({ param = 'opened', label = 'Opened' }),
	} })
	return ib:renderInfobox()
end

-- ── assertion helpers ────────────────────────────────────────────────────────
local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
-- the hero grid only (before SPECS), so grid-row matches don't create false hits
local function heroOf(h) return (h:match('(infobox__heroTier.-)SPECS')) or h end
local function inHero(h, s) return (heroOf(h):find(s, 1, true)) ~= nil end
local function heroCells(h) local n=0 for _ in heroOf(h):gmatch('infobox__stat__value') do n=n+1 end return n end
local function order(h, a, b) local H=heroOf(h); local ia,ib=H:find(a,1,true),H:find(b,1,true); return ia and ib and ia<ib end

-- ── 1. Contest picks top-N by percentile; anchors always take top slots ──────
do
	setDist(FULL_DIST)
	-- anchors height/speed; length 1600 (~p99), inversions 10 (~p99+), angle 50
	-- (below foot 80 → 0), g-force 4.2 (~just above foot). Top-2 contest = length,
	-- inversions. angle + g-force excluded.
	local h = build({ units='metric', status='operating', height='30', speed='85',
		length='1600', inversions='10', angle='50', ['g-force']='4.2' })
	check('1 four cells filled',                     heroCells(h) == 4)
	check('1 anchors present (height, speed)',       inHero(h,'>30<') and inHero(h,'>85<'))
	check('1 anchors lead (height<speed<contest)',   order(h,'>30<','>85<') and order(h,'>85<','>1,600<'))
	check('1 contest winners length + inversions',   inHero(h,'>1,600<') and inHero(h,'>10<'))
	check('1 low-pct angle excluded (below foot)',   not inHero(h,'>50°<'))
	check('1 lower g-force excluded (top-2 contest)', not inHero(h,'>4.2<'))
end

-- ── 2. Empty distribution ⇒ §7.2 fallback order (physical axes) ──────────────
do
	setDist({})   -- table not built yet
	local h = build({ units='metric', status='operating', height='30', speed='85',
		length='1170', inversions='2', angle='50', ['g-force']='4.5' })
	check('2 empty dist → four cells',               heroCells(h) == 4)
	check('2 fallback = §7.2 (h,s,length,inversions)',
		order(h,'>30<','>85<') and order(h,'>85<','>1,170<') and order(h,'>1,170<','>2<'))
	check('2 angle/g-force excluded by §7.2 order',  not inHero(h,'>50°<') and not inHero(h,'>4.5<'))
end

-- ── 3. inversions floor: 0 disqualified, ≥1 eligible ─────────────────────────
do
	setDist(FULL_DIST)
	-- height + speed anchor a real (2-cell) hero; inversions 0 is floored OUT of it
	-- (still Cargo + reference grid). A lone survivor would hit the Node-1b degrade
	-- floor and show no hero at all, so we give it two anchors to observe the floor.
	local h0 = build({ units='metric', status='operating', height='30', speed='85', inversions='0' })
	check('3a inversions 0 floored (not in hero)',   not inHero(h0,'>inversions<'))
	check('3a hero renders on anchors, inv absent',  heroCells(h0) == 2 and inHero(h0,'>30<') and inHero(h0,'>85<'))
	local h1 = build({ units='metric', status='operating', height='30', inversions='1' })
	check('3b inversions 1 eligible (shown)',        inHero(h1,'>1<') and inHero(h1,'>inversions<'))
end

-- ── 4. opened gate: operating + (recent | historic), defunct suppressed ──────
do
	setDist(FULL_DIST)
	-- Each case carries height + speed anchors so a real 2-cell hero renders and the
	-- opened gate is observed against the ISOLATED hero (a lone survivor would hit
	-- the Node-1b floor, suppress the hero, and let reference-grid rows pollute the
	-- "not in hero" check).
	-- defunct historic-old coaster → opened suppressed
	local hd = build({ units='metric', status='defunct', height='30', speed='85', opened='1920' })
	check('4a defunct opened suppressed',            not inHero(hd,'>1920<'))
	-- operating + historic (1920 ≤ p100 on down-dist) → shown
	local hh = build({ units='metric', status='operating', height='30', opened='1920' })
	check('4b operating historic opened shown',      inHero(hh,'>1920<'))
	-- operating + recent (2025, currentYear 2026, N=1) → shown
	local hr = build({ units='metric', status='operating', height='30', opened='2025' })
	check('4c operating recent opened shown',        inHero(hr,'>2025<'))
	-- operating + mid-age (2005: not recent, 2005 > foot-year 1980 → not historic) → not shown
	local hm = build({ units='metric', status='operating', height='30', speed='85', opened='2005' })
	check('4d operating mid-age opened NOT shown',   not inHero(hm,'>2005<'))
	-- opened never a filler: two anchors present, two SPARE slots, mid-age opened
	-- still stays out (contrast: it WOULD have filled pre-Phase-4).
	check('4e mid-age opened not used as filler',    heroCells(hm) == 2)   -- only the anchors
end

-- ── 5. opened 'down' direction ranks older as more notable ───────────────────
do
	setDist(FULL_DIST)
	-- a very old operating coaster outranks a merely-notable length: with height
	-- anchor + length p95 + opened 1905 (~p100 down), opened should win a slot.
	local h = build({ units='metric', status='operating', height='30',
		length='1250', opened='1905' })
	check('5 old opened features alongside length',  inHero(h,'>1905<') and inHero(h,'>1,250<'))
end

-- ── 6. Imperial input scores against the METRIC distribution ─────────────────
do
	setDist(FULL_DIST)
	-- direct proof the canonical is metric-normalised (not the raw feet input):
	local function resolvedOf(args)
		local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC' } })
		ib:renderLength({ param = 'length', metric = true })
		ib:renderInfobox()
		return ib._resolved
	end
	local imp = resolvedOf({ units='imperial', length='5250' })
	local met = resolvedOf({ units='metric',   length='1600' })
	check('6 imperial canonical is metres (~1600, not 5250)',
		imp.length.canonical > 1590 and imp.length.canonical < 1610)
	check('6 imperial display keeps input value 5,250', imp.length.number == '5,250')
	check('6 metric canonical ~1600', met.length.canonical > 1590 and met.length.canonical < 1610)
	-- and the whole pipeline: 5250 ft ≈ 1600 m → same p99 band → featured.
	local h = build({ units='imperial', status='operating', height='100',
		length='5250', inversions='10' })
	check('6 imperial length featured (scored on metres)', inHero(h,'>5,250<'))
	check('6 imperial inversions also featured',           inHero(h,'>10<'))
	check('6 both contest slots filled under imperial',    heroCells(h) == 3)
	-- discriminator: 3000 ft ≈ 914 m is BELOW the p90 foot (1000 m); a coaster whose
	-- ONLY contest axis is this length must fall back (score 0), proving the score
	-- used metres — 3000 read as feet would sit above p100 and score max.
	setDist(FULL_DIST)
	local hlow = build({ units='imperial', status='operating', height='100', speed='60',
		length='3000', inversions='5', angle='95' })
	-- length(914 m, score 0) must rank BELOW angle(95→p99) for the contest slots.
	check('6 sub-foot imperial length outranked by real p99 angle',
		order(hlow, '>95°<', '>3,000<') or not inHero(hlow, '>3,000<'))
end

-- ── 7. Memoised guarded read: one query per page, shared across infoboxes ─────
do
	setDist(FULL_DIST)             -- resets memo, QUERY_CALLS unaffected
	QUERY_CALLS = 0
	build({ units='metric', status='operating', height='30', length='1600' })
	build({ units='metric', status='operating', height='40', length='1300' })  -- same "page": no reset
	check('7 single Cargo query shared across 2 infoboxes', QUERY_CALLS == 1)
	Tiered._resetDistribution()    -- simulate a new page-parse
	build({ units='metric', status='operating', height='30', length='1600' })
	check('7 new page-parse re-queries once', QUERY_CALLS == 2)
end

-- ── 8. Absent-table guard: a failing/nil query memoises as absent, no re-query ─
do
	Tiered._resetDistribution()
	local saved = mw.ext.cargo.query
	QUERY_CALLS = 0
	mw.ext.cargo.query = function() QUERY_CALLS = QUERY_CALLS + 1; error('cargo down') end
	local h = build({ units='metric', status='operating', height='30', speed='85',
		length='1170', inversions='2' })
	check('8a query error → §7.2 fallback still renders', heroCells(h) == 4)
	build({ units='metric', status='operating', height='30', length='1170' })  -- same page
	check('8b failed read memoised absent (no re-query)', QUERY_CALLS == 1)
	mw.ext.cargo.query = saved
end

print(string.format('\n=== scorer (Phase 4): %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
