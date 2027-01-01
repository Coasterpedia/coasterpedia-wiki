-- Node 1b proof: the degrade floor (suppress-and-restore fork).
--
-- Decision: fewer than 2 promotable items ⇒ NO hero grid, and each survivor renders
-- in its ORIGINAL reference-grid place. 2+ ⇒ grid. This battery exercises the floor
-- at the buildHeroTier level (not just the core selectHero), because the load-bearing
-- half of the decision is the dedupe interaction: on a floor, buildHeroTier must
-- publish an EMPTY _heroShown set so /typed suppresses no reference-grid row.
--
-- Boundaries under test:
--   0 promotable  → no grid, empty _heroShown, nothing suppressed.
--   1 promotable  → no grid, empty _heroShown, the lone item stays in the grid.
--   2 promotable  → grid renders, both keys in _heroShown, both grid rows suppressed.
require('tenv')
package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end
local Tiered = require('Module:Infobox/tiered/sandbox')

local common = require('Module:Infobox/common/sandbox')
common.processDate = function(d)
	if d ~= nil and (d:sub(1, 2) == 'c.' or d:sub(-1) == 's') then return nil end
	return d
end

local Typed = dofile('new_typed.lua')

-- No anchors, no distribution: every present physical axis is an equal-priority
-- contest candidate (score 0 → §7.2 emission order), which is the simplest way to
-- control exactly how many promotable items a box has.
local TIER = { heroSlots = 4, hero = {
	{ key = 'height',     icon = 'TI-Mountain.svg',          alt = 'Height',     suffix = 'tall' },
	{ key = 'speed',      icon = 'TI-Gauge.svg',             alt = 'Speed' },
	{ key = 'length',     icon = 'TI-Arrows-horizontal.svg', alt = 'Length',     suffix = 'long' },
	{ key = 'inversions', icon = 'TI-Rotate.svg',            alt = 'Inversions', suffix = 'inversions' },
} }

-- Build a box rendering exactly the leaves named in `present` (so only those axes
-- resolve → only those are promotable), then a reference grid over the same axes.
local function build(present)
	local args = {}
	for _, k in ipairs(present) do args[k] = ({ height='30', speed='85', length='1170', inversions='3' })[k] end
	local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC' } })
	ib:renderHeroTier({ tiers = TIER })
	local content = {}
	local render = {
		height     = function() return ib:renderLength({ param = 'height', metric = true }) end,
		speed      = function() return ib:renderSpeed({ param = 'speed', metric = true }) end,
		length     = function() return ib:renderLength({ param = 'length', metric = true }) end,
		inversions = function() return ib:renderInteger({ param = 'inversions', allowZero = true }) end,
	}
	for _, k in ipairs(present) do content[#content + 1] = render[k]() end
	ib:renderSection({ title = 'SPECS', content = content })
	return ib, ib:renderInfobox()
end

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function idx(h, s) return (h:find(s, 1, true)) end
local function gridOf(h) return (h:match('SPECS(.*)') or '') end
local function shownCount(ib) local n = 0 for _ in pairs(ib._heroShown or {}) do n = n + 1 end return n end

-- ── 0 promotable: nothing present ────────────────────────────────────────────
do
	local ib, h = build({})
	check('0a no hero grid',                     idx(h, 'infobox__heroTier') == nil)
	check('0b _heroShown published empty',        ib._heroShown ~= nil and shownCount(ib) == 0)
end

-- ── 1 promotable: lone survivor is suppressed and restored to the grid ───────
do
	local ib, h = build({ 'height' })
	check('1a no hero grid (floor fires at 1)',   idx(h, 'infobox__heroTier') == nil)
	check('1b _heroShown published empty',        ib._heroShown ~= nil and shownCount(ib) == 0)
	check('1c lone height restored to grid',      idx(gridOf(h), 'Height') ~= nil)
	check('1d height value present in grid',      idx(gridOf(h), '30') ~= nil)
end

-- Any single axis, not just the first — the floor is about COUNT, not identity.
do
	local _, h = build({ 'inversions' })
	check('1e lone inversions also floored (no grid)', idx(h, 'infobox__heroTier') == nil)
	check('1e inversions restored to grid',            idx(gridOf(h), 'Inversions') ~= nil)
end

-- ── 2 promotable: the grid renders and both rows dedupe out ──────────────────
do
	local ib, h = build({ 'height', 'speed' })
	check('2a hero grid renders at 2',            idx(h, 'infobox__heroTier') ~= nil)
	check('2b both keys in _heroShown',           shownCount(ib) == 2 and ib._heroShown.height and ib._heroShown.speed)
	check('2c hero shows both values',            idx(h, '>30<') ~= nil and idx(h, '>85<') ~= nil)
	-- restored/suppressed: the two hero'd rows leave the grid (dedupe), so the grid
	-- carries neither the 'Height' nor 'Speed' label any more.
	check('2d height row suppressed from grid',   idx(gridOf(h), 'Height') == nil)
	check('2e speed row suppressed from grid',    idx(gridOf(h), 'Speed') == nil)
end

-- ── boundary crispness: 2 is a grid, dropping to 1 is not ────────────────────
do
	local _, h3 = build({ 'height', 'speed', 'length' })
	local _, h2 = build({ 'height', 'speed' })
	local _, h1 = build({ 'height' })
	check('B 3 promotable → grid',   idx(h3, 'infobox__heroTier') ~= nil)
	check('B 2 promotable → grid',   idx(h2, 'infobox__heroTier') ~= nil)
	check('B 1 promotable → no grid', idx(h1, 'infobox__heroTier') == nil)
end

print(string.format('\n=== degrade floor (Node 1b): %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
