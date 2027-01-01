-- Stage 3 hero-tier proof. Exercises Module:Infobox/tiered against the 2C typed
-- module + resolved-registry seam, through the shared harness env.
require('tenv')
package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end

-- Make the harness processDate FAITHFUL to live (tenv's stub is identity, which
-- would not exercise the circa/decade nilify path the hero-year fix relies on).
local common = require('Module:Infobox/common/sandbox')
common.processDate = function(d)
	if d ~= nil and (d:sub(1, 2) == 'c.' or d:sub(-1) == 's') then return nil end
	return d
end

local Typed = dofile('new_typed.lua')

-- §7.2 order, with the agreed placeholder icons and sub-line suffixes.
local TIER_MAP = {
	heroSlots = 4,
	hero = {
		{ key = 'height',     icon = 'TI-Mountain.svg',          alt = 'Height',        suffix = 'tall' },
		{ key = 'speed',      icon = 'TI-Gauge.svg',             alt = 'Speed' },
		{ key = 'length',     icon = 'TI-Arrows-horizontal.svg', alt = 'Length',        suffix = 'long' },
		{ key = 'inversions', icon = 'TI-Rotate.svg',            alt = 'Inversions',    suffix = 'inversions' },
		{ key = 'angle',      icon = 'TI-Angle.svg',             alt = 'Steepest drop' },
		{ key = 'g-force',    icon = 'TI-Letter-g.svg',          alt = 'G-Force' },
		{ key = 'opened',     icon = 'TI-Calendar.svg',          alt = 'Opened' },
	},
}

-- Build a coaster-shaped box. The hero root is appended BEFORE the leaves, so a
-- pass proves it reads values resolved in the store walk (which precedes the
-- placed-root render walk), not values known at its own append time.
local function build(args)
	local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER_MAP })                 -- appended FIRST (index 1)
	ib:renderSection({ title = 'SPECS', content = {         -- leaves appended AFTER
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

-- ── assertion helpers ───────────────────────────────────────────────────────
local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function cellCount(html) local n = 0 for _ in html:gmatch('infobox__stat__value') do n = n + 1 end return n end
local function idx(html, s) return (html:find(s, 1, true)) end
local function order(html, a, b) local ia, ib = idx(html, a), idx(html, b) return ia and ib and ia < ib end
local function gridOf(html) return (html:match('SPECS(.*)') or '') end   -- reference grid only

-- ── Scenario 1: metric, four primaries present ──────────────────────────────
do
	local h = build({ height = '30', speed = '85', length = '1170', inversions = '14',
		opened = 'May 5, 2018', angle = '50', ['g-force'] = '4.5' })
	print('\n--- Scenario 1 (metric, 4-up) hero HTML ---')
	print((h:match('(<div class="infobox__section[^\0]-infobox__stat__value.-</div></div></div>)') or h:sub(1, 900)))
	print('---')
	check('S1 four cells (slots full at 4)',            cellCount(h) == 4)
	check('S1 priority order height<speed<length<inv',  order(h, '>30<', '>85<') and order(h, '>85<', '>1,170<') and order(h, '>1,170<', '>14<'))
	check('S1 length comma-formatted 1,170',            idx(h, '>1,170<') ~= nil)
	check('S1 height sub-line "metres tall"',           idx(h, 'metres tall') ~= nil)
	check('S1 speed sub-line "km/h" (no suffix)',       idx(h, '>km/h<') ~= nil)
	check('S1 length sub-line "metres long"',           idx(h, 'metres long') ~= nil)
	check('S1 inversions sub-line "inversions"',        idx(h, '>inversions<') ~= nil)
	check('S1 g-force/opened excluded (slots full)',    idx(h, '>4.5<') == nil and idx(h, '>2018<') == nil)
	check('S1 hero grid emits before SPECS section',    order(h, 'infobox__heroTier', 'SPECS'))
	check('S1 icon delegated to Module:Icon',           idx(h, 'ICON(TI-Mountain.svg)') ~= nil)
end

-- ── Scenario 2: imperial — unit words flip, raw values unchanged ─────────────
do
	local h = build({ units = 'imperial', height = '30', speed = '85', length = '1170', inversions = '14' })
	check('S2 height "feet tall"',   idx(h, 'feet tall') ~= nil)
	check('S2 speed "mph"',          idx(h, '>mph<') ~= nil)
	check('S2 length "feet long"',   idx(h, 'feet long') ~= nil)
	check('S2 values unchanged (30/85/1,170)', idx(h, '>30<') and idx(h, '>85<') and idx(h, '>1,170<'))
end

-- ── Scenario 3: inversions absent → presence-walk falls through to angle ─────
do
	local h = build({ height = '30', speed = '85', length = '1170', angle = '50', ['g-force'] = '4.5' })
	check('S3 four cells',                    cellCount(h) == 4)
	check('S3 angle (50°) fills slot 4',      idx(h, '>50<') ~= nil and idx(h, '>°<') ~= nil)
	check('S3 g-force still excluded (cand 6)', idx(h, '>4.5<') == nil)
	check('S3 no inversions cell',            idx(h, '>inversions<') == nil)
end

-- ── Scenario 4: inversions=0 floored; lone survivor hits the Node-1b floor ───
-- 0 inversions is disqualified from the hero (still Cargo + reference grid). That
-- leaves only height promotable — a lone survivor — so the Node-1b degrade floor
-- suppresses the hero entirely and height renders in its ORIGINAL grid place.
do
	local h = build({ inversions = '0', height = '30' })
	check('S4 inversions 0 floored (not in hero)',   idx(h, '>inversions<') == nil)
	check('S4 lone survivor → no hero grid (floor)',  idx(h, 'infobox__heroTier') == nil)
	check('S4 zero hero cells',                       cellCount(h) == 0)
	check('S4 height kept in reference grid',         idx(gridOf(h), 'Height') ~= nil)
end

-- ── Scenario 5: opened hero year — gate + fuzzy skip, then the floor ─────────
do
	local h1 = build({ height = '30', opened = 'May 5, 2018' })   -- no operating status
	check('S5a opened gated out (no operating status)', idx(h1, '>2018<') == nil)
	check('S5a lone survivor → no hero grid (floor)',   idx(h1, 'infobox__heroTier') == nil)
	check('S5a height kept in reference grid',          idx(gridOf(h1), 'Height') ~= nil)

	local h2 = build({ height = '30', opened = 'c.1998' })        -- circa -> nil -> skip
	check('S5b circa "c.1998" skipped (no 1998 cell)',  idx(h2, '>1998<') == nil)
	check('S5b lone survivor → no hero grid (floor)',   idx(h2, 'infobox__heroTier') == nil)
	check('S5b height kept in reference grid',          idx(gridOf(h2), 'Height') ~= nil)

	local h3 = build({ opened = '1990s' })                        -- decade -> nil -> skip
	check('S5c decade "1990s" skipped -> empty hero -> no grid', idx(h3, 'infobox__heroTier') == nil)
end

print(string.format('\n=== hero tier: %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
