-- Stage 3B proof: hero-only unit override (cand.heroUnit) in Module:Infobox/tiered.
-- heroUnit REPLACES the resolved unit in the hero sub-line only; the Specifications
-- grid is untouched. Omitted heroUnit inherits the dynamic resolved unit (keeps
-- metric<->imperial live). '' force-suppresses the sub-line.
require('tenv')
package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end

local common = require('Module:Infobox/common/sandbox')
common.processDate = function(d)
	if d ~= nil and (d:sub(1, 2) == 'c.' or d:sub(-1) == 's') then return nil end
	return d
end

local Typed = dofile('new_typed.lua')

-- Map with heroUnit on angle/g-force; height/speed/length inherit (no heroUnit);
-- a synthetic 'drop' candidate carries heroUnit='' to prove force-suppression.
local TIER = { heroSlots = 4, hero = {
	{ key = 'height',     icon = 'TI-Mountain.svg',          alt = 'Height',        suffix = 'tall' },
	{ key = 'speed',      icon = 'TI-Gauge.svg',             alt = 'Speed' },
	{ key = 'length',     icon = 'TI-Arrows-horizontal.svg', alt = 'Length',        suffix = 'long' },
	{ key = 'inversions', icon = 'TI-Rotate.svg',            alt = 'Inversions',    suffix = 'inversions' },
	{ key = 'angle',      icon = 'TI-Angle.svg',             alt = 'Steepest drop', heroUnit = 'drop', valueSuffix = '°' },
	{ key = 'g-force',    icon = 'TI-Letter-g.svg',          alt = 'G-Force',       heroUnit = 'G-Force' },
	{ key = 'drop',       icon = 'TI-Mountain.svg',          alt = 'Drop',          heroUnit = '', suffix = '' },
} }

local function build(args, tier)
	local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = tier or TIER })
	ib:renderSection({ title = 'SPECS', content = {
		ib:renderLength({ param = 'height', metric = true }),
		ib:renderSpeed({ param = 'speed', metric = true }),
		ib:renderLength({ param = 'length', metric = true }),
		ib:renderInteger({ param = 'inversions', allowZero = true }),
		ib:renderFloat({ param = 'angle', unit = '°' }),
		ib:renderFloat({ param = 'g-force', unit = " ''g''" }),
		ib:renderFloat({ param = 'drop', unit = '°' }),
	} })
	return ib:renderInfobox()
end

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function idx(h, s) return (h:find(s, 1, true)) end
-- The hero root is appended first, so it renders BEFORE the SPECS section: split
-- the document on the section title. hero = everything before "SPECS"; grid =
-- everything from "SPECS" on.
local function heroOf(h) return (h:match('(.-)SPECS') or h) end
local function gridOf(h) return (h:match('SPECS(.*)') or '') end

-- ── Angle + g-force promoted to the hero (only height present before them) ───
do
	local h = build({ height = '30', angle = '50', ['g-force'] = '4.5' })
	local hero, grid = heroOf(h), gridOf(h)
	check('angle hero VALUE shows "50°"',          idx(hero, '>50°<') ~= nil)
	check('angle hero sub-line is "drop"',         idx(hero, '>drop<') ~= nil)
	check('angle hero sub-line is NOT "degrees"',  idx(hero, 'degrees') == nil)
	check('g-force hero sub-line is "G-Force"',    idx(hero, 'G-Force') ~= nil)
	check('g-force hero sub-line is NOT " g "',    idx(hero, "''g''") == nil)
	check('height hero inherits "metres tall"',    idx(hero, 'metres tall') ~= nil)
	-- promoted stats are deduped from the grid; the grid keeps its own unit form
	-- only for NON-promoted stats. Here angle/g-force ARE promoted -> grid drops
	-- them, so "50°" / " g " do not appear in the grid at all.
	check('promoted angle row deduped from grid',  idx(grid, '50°') == nil)
	check('promoted g-force row deduped from grid', idx(grid, "4.5 ''g''") == nil)
end

-- ── Specs-vs-hero split: with inversions present, angle is NOT promoted, so it
--    lives in the grid as "50°" and the hero never shows "degrees" ────────────
do
	local h = build({ height = '30', speed = '85', length = '1170', inversions = '14',
		angle = '50', ['g-force'] = '4.5' })
	local hero, grid = heroOf(h), gridOf(h)
	check('non-promoted angle: grid shows "50°"',  idx(grid, '50°') ~= nil)
	check('non-promoted g-force: grid shows " g "', idx(grid, "4.5 ''g''") ~= nil)
	check('hero shows no angle "drop" (angle not up)', idx(hero, '>drop<') == nil)
	check('hero shows no "G-Force" (gforce not up)', idx(hero, 'G-Force') == nil)
end

-- ── Imperial: inherited units still flip; overrides are unit-system-invariant ─
do
	local h = build({ units = 'imperial', height = '30', angle = '50', ['g-force'] = '4.5' })
	local hero = heroOf(h)
	check('imperial height hero "feet tall" (inherit)', idx(hero, 'feet tall') ~= nil)
	check('imperial angle hero still "50°"/"drop"',     idx(hero, '>50°<') ~= nil and idx(hero, '>drop<') ~= nil)
	check('imperial g-force hero still "G-Force"',       idx(hero, 'G-Force') ~= nil)
end

-- ── heroUnit='' force-suppresses the sub-line (drop promoted, empty sub-line) ─
do
	-- Only height + drop present, so drop (candidate 7) fills a slot.
	local h = build({ height = '30', drop = '48' })
	local hero = heroOf(h)
	check('drop value present in hero',            idx(hero, '>48<') ~= nil)
	-- drop's only unit source is heroUnit='' -> suppressed; no "°", no stray unit
	check('drop hero sub-line suppressed (no "°")', idx(hero, '°') == nil)
end

print(string.format('\n=== heroUnit: %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
