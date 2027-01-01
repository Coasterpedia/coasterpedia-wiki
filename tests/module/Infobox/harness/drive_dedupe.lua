-- Stage 3B proof: hero <-> reference-grid dedupe in Module:Infobox/typed.
-- A stat placed in the hero suppresses its Specifications-grid ROW (HTML only —
-- store/Cargo untouched). Run members are exempt (inRun), so a run keeps its own
-- copy (e.g. full-date opened). Non-tiered infoboxes are unaffected.
require('tenv')
package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end
-- Node 2: pin "current year" so scenario C's operating 2018 opened qualifies via
-- recency deterministically (year-stable regardless of when the suite runs).
require('Module:Infobox/tiered/sandbox')._currentYear = function() return 2019 end

-- Deterministic Module:List stub (real "·" is Hlist/styles.css, not HTML).
package.preload['Module:List'] = function()
	return { makeList = function(mode, args)
		local lis = {}
		for _, v in ipairs(args) do lis[#lis + 1] = '<li>' .. tostring(v) .. '</li>' end
		return '<div class="hlist" data-mode="' .. tostring(mode) .. '"><ul>'
			.. table.concat(lis) .. '</ul></div>'
	end }
end

local common = require('Module:Infobox/common/sandbox')
common.processDate = function(d)
	if d ~= nil and (d:sub(1, 2) == 'c.' or d:sub(-1) == 's') then return nil end
	return d
end

local Typed = dofile('new_typed.lua')

local TIER = { heroSlots = 4, hero = {
	{ key = 'height',     icon = 'TI-Mountain.svg',          alt = 'Height',        suffix = 'tall' },
	{ key = 'speed',      icon = 'TI-Gauge.svg',             alt = 'Speed' },
	{ key = 'length',     icon = 'TI-Arrows-horizontal.svg', alt = 'Length',        suffix = 'long' },
	{ key = 'inversions', icon = 'TI-Rotate.svg',            alt = 'Inversions',    suffix = 'inversions' },
	{ key = 'angle',      icon = 'TI-Angle.svg',             alt = 'Steepest drop', heroUnit = 'degrees' },
	{ key = 'g-force',    icon = 'TI-Letter-g.svg',          alt = 'G-Force',       heroUnit = 'G-Force' },
	{ key = 'opened',     icon = 'TI-Calendar.svg',          alt = 'Opened' },
} }

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function idx(h, s) return (h:find(s, 1, true)) end
local function count(h, s) return select(2, h:gsub(s, '')) end
local function gridOf(h) return (h:match('SPECS(.*)') or '') end

-- ── A. Core dedupe: 4 primaries hero'd, angle/g-force stay in the grid ───────
_G.__CARGO_ROWS = {}
do
	local ib = Typed:new({ frame = { args = { height = '30', speed = '85', length = '1170',
		inversions = '14', angle = '50', ['g-force'] = '4.5' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER })
	ib:renderSection({ title = 'SPECS', content = {
		ib:renderLength({ param = 'height', metric = true }),
		ib:renderSpeed({ param = 'speed', metric = true }),
		ib:renderLength({ param = 'length', metric = true }),
		ib:renderInteger({ param = 'inversions', allowZero = true }),
		ib:renderFloat({ param = 'angle', unit = '°' }),
		ib:renderFloat({ param = 'g-force', unit = " ''g''" }),
	} })
	local h = ib:renderInfobox()
	local grid = gridOf(h)
	check('A grid keeps exactly the 2 non-hero rows', count(grid, 'infobox__item') == 2)
	check('A grid has Angle row',                    idx(grid, '50°') ~= nil)
	check('A grid has G-force row',                  idx(grid, "4.5 ''g''") ~= nil)
	check('A hero-shown height row suppressed',      idx(grid, 'metres tall') == nil and count(grid, 'Height') == 0)
	check('A hero-shown inversions row suppressed',  count(grid, '>Inversions<') == 0)
	-- store intact: every suppressed stat still writes Cargo
	local cargo = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do for k, v in pairs(r.data) do cargo[k] = tostring(v) end end
	check('A Cargo Height stored despite suppress',  cargo['Height'] == '30')
	check('A Cargo Speed stored despite suppress',   cargo['Speed'] == '85')
	check('A Cargo Length stored despite suppress',  cargo['Length'] == '1170')
	check('A Cargo Inversions stored despite suppress', cargo['Inversions'] == '14')
end

-- ── B. Promoted angle: its grid row is also suppressed ──────────────────────
do
	local ib = Typed:new({ frame = { args = { height = '30', speed = '85', length = '1170',
		angle = '50', ['g-force'] = '4.5' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER })                     -- inversions absent -> angle fills slot 4
	ib:renderSection({ title = 'SPECS', content = {
		ib:renderLength({ param = 'height', metric = true }),
		ib:renderSpeed({ param = 'speed', metric = true }),
		ib:renderLength({ param = 'length', metric = true }),
		ib:renderFloat({ param = 'angle', unit = '°' }),
		ib:renderFloat({ param = 'g-force', unit = " ''g''" }),
	} })
	local grid = gridOf(ib:renderInfobox())
	check('B promoted angle row suppressed in grid',  idx(grid, '50°') == nil)
	check('B non-promoted g-force row remains',        idx(grid, "4.5 ''g''") ~= nil)
	check('B only 1 grid row left (g-force)',          count(grid, 'infobox__item') == 1)
end

-- ── C. Run-member exemption: opened in the hero (year) AND a run (full date) ─
-- height + opened both promote (2-item hero clears the Node-1b floor); opened is
-- ALSO a run member, so it is dedupe-exempt and keeps its full date in the run.
_G.__CARGO_ROWS = {}
do
	local ib = Typed:new({ frame = { args = { height = '30', status = 'operating',
		opened = 'May 5, 2018' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER })                     -- height + opened present -> both hero'd
	ib:renderSection({ title = 'SPECS', content = {
		ib:renderLength({ param = 'height', metric = true }),   -- resolves height as 2nd promotable
	} })
	ib:renderInline({ content = {
		ib:renderStatus({ param = 'status' }),
		{ handle = ib:renderDate({ param = 'opened', label = 'Opened' }), class = 'infobox__runMember--opened' },
	} })
	local h = ib:renderInfobox()
	check('C hero shows opened YEAR 2018',   idx(h, '>2018<') ~= nil)
	check('C run keeps FULL-date opened',     idx(h, 'May 5, 2018') ~= nil)   -- exempt, not deduped
	check('C run still emits (not empty)',    idx(h, 'infobox__inlineRun') ~= nil)
end

-- ── D. Non-tiered infobox: no hero, so NOTHING is suppressed ────────────────
do
	local ib = Typed:new({ frame = { args = { height = '30', speed = '85' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderSection({ title = 'SPECS', content = {   -- no renderHeroTier at all
		ib:renderLength({ param = 'height', metric = true }),
		ib:renderSpeed({ param = 'speed', metric = true }),
	} })
	local grid = gridOf(ib:renderInfobox())
	check('D non-tiered: both grid rows present',  count(grid, 'infobox__item') == 2)
end

print(string.format('\n=== dedupe: %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
