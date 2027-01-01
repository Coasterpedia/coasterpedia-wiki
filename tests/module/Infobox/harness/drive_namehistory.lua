-- Name-history proof: the numbered nameN/nameNFrom/nameNTo family that gives
-- attractions past names, per location.
--
-- Covers Module:Infobox/common.getHistoryData's ordering contract (params
-- ascending-oldest, list descending-newest), renderHistory's Cargo writes
-- (Position, and the new LocationOrdering that ties a spell to one past
-- location), the 'items' layout that keeps the attraction and past-location
-- infoboxes from nesting a section inside a section, and renderHeader's
-- required check surviving the move from the param path to the title path.
require('tenv')
package.preload['Module:Common'] = function() return dofile('../../Common.lua') end
package.preload['Module:Infobox']        = function() return dofile('Module_Infobox.lua') end
package.preload['Module:Infobox/common'] = function() return dofile('Module_Infobox_common_current.lua') end

local common = require('Module:Infobox/common')
local Typed  = dofile('Module_Infobox_typed_current.lua')

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name .. (extra and ('  << ' .. tostring(extra)) or '')) end
end
local function has(h, s) return type(h) == 'string' and h:find(s, 1, true) ~= nil end

-- ── getHistoryData ordering ────────────────────────────────────────────────
-- The real Adventure Coast Southport params, which are the reference case for
-- the whole convention: name1 is 1913, name4 is today.
local ACS = {
	name1 = 'Pleasureland Southport',      name1From = '1913', name1To = '2006',
	name2 = 'New Pleasureland Southport',  name2From = '2007', name2To = '2008',
	name3 = 'Southport Pleasureland',      name3From = '2009', name3To = '2024',
	name4 = 'Adventure Coast Southport',   name4From = '2025', name4To = 'present',
}
local h = common.getHistoryData(ACS, 'name')
check('getHistoryData returns one entry per numbered slot', #h == 4, #h)
check('list is newest-first: [1] is the current name',
	h[1].name == 'Adventure Coast Southport', h[1].name)
check('list is newest-first: [4] is the opening name',
	h[4].name == 'Pleasureland Southport', h[4].name)
check('currentHistoryValue reads the current name',
	common.currentHistoryValue(h) == 'Adventure Coast Southport')
check('From/To ride along with their slot',
	h[4].from == '1913' and h[4].to == '2006')

-- Undated slots fall back to 'unknown', not nil, so the display never gaps.
local u = common.getHistoryData({ name1 = 'A', name2 = 'B' }, 'name')
check('missing dates become "unknown"', u[1].from == 'unknown' and u[1].to == 'unknown')

-- The compatibility case: every article that predates the numbered params.
local bare = common.getHistoryData({ name = 'Mean Streak' }, 'name')
check('bare |name= yields one dateless spell',
	#bare == 1 and bare[1].name == 'Mean Streak' and bare[1].from == nil)
check('bare |name= is the current value',
	common.currentHistoryValue(bare) == 'Mean Streak')
-- A numbered slot present means the bare param is an alias for slot 1, never an extra.
local mixed = common.getHistoryData({ name = 'X', name1 = 'A', name2 = 'B' }, 'name')
check('numbered slots suppress the bare-param fallback', #mixed == 2, #mixed)

-- Medusa (Six Flags Great Adventure): the alias names slot 1 while only its
-- dates are numbered, so the bare param has to BE slot 1, not be dropped.
local medusa = common.getHistoryData({
	name = 'Medusa',   name1From = '1999', name1To = '2008',
	name2 = 'Bizarro', name2From = '2009', name2To = '2021',
	name3 = 'Medusa',  name3From = '2022', name3To = 'present',
}, 'name')
check('the bare alias fills an unnamed slot 1', #medusa == 3, #medusa)
check('the aliased slot keeps its own dates',
	medusa[3].name == 'Medusa' and medusa[3].from == '1999' and medusa[3].to == '2008',
	medusa[3] and medusa[3].from)
check('the alias does not displace the current name',
	common.currentHistoryValue(medusa) == 'Medusa' and medusa[1].from == '2022')
-- Slot 1 missing entirely, dates and all: the alias still opens the list.
local gap = common.getHistoryData({ name = 'X', name2 = 'B' }, 'name')
check('the alias opens the list when slot 1 is absent',
	#gap == 2 and gap[2].name == 'X' and gap[2].from == 'unknown', #gap)

-- The reader is uncapped -- it reads the slots that are filled, via
-- Module:Common.getArgNums -- which is what lets TemplateData stop at 5.
local deep = {}
for i = 1, 60 do deep['name' .. i] = 'N' .. i end
local d = common.getHistoryData(deep, 'name')
check('reader is uncapped', #d == 60 and d[1].name == 'N60', #d)

-- Sparse numbering must not truncate at the first gap: an editor who deletes a
-- middle spell leaves name1/name2/name5, and all three are still real.
local sparse = common.getHistoryData(
	{ name1 = 'A', name2 = 'B', name5 = 'E', name5From = '2020' }, 'name')
check('sparse slots are all read, newest first',
	#sparse == 3 and sparse[1].name == 'E' and sparse[3].name == 'A', #sparse)
check('a sparse slot keeps its own dates', sparse[1].from == '2020')

-- getArgNums anchors its pattern, so the From/To siblings must never be
-- mistaken for spells of their own.
local sibs = common.getHistoryData(
	{ name1 = 'A', name1From = '1990', name1To = '1999' }, 'name')
check('From/To params are not counted as slots', #sibs == 1, #sibs)

-- ── renderHistory: Cargo writes ────────────────────────────────────────────
local function build(history, opts)
	_G.__CARGO_ROWS = {}
	local ib = Typed:new({ frame = { args = {} }, cargo = { table = 'X' } })
	local out = ib:renderHistory((function()
		local o = { history = history, type = 'name' }
		for k, v in pairs(opts or {}) do o[k] = v end
		return o
	end)())
	local rows = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do
		if r.table == 'History' then rows[#rows + 1] = r.data end
	end
	return out, rows, ib
end

local _, rows = build(h, { locationOrdering = 0 })
check('one History row per spell', #rows == 4, #rows)
check('Position 1 is the current name',
	rows[1].Position == 1 and rows[1].Name == 'Adventure Coast Southport')
check('Position ascends into the past',
	rows[4].Position == 4 and rows[4].Name == 'Pleasureland Southport')
check('Start/End carry the spell dates',
	rows[4].Start == '1913' and rows[4]['End'] == '2006')
check('Type is stored', rows[1].Type == 'name')
local allZero = true
for _, r in ipairs(rows) do if r.LocationOrdering ~= 0 then allZero = false end end
check('LocationOrdering 0 marks the current location', allZero)

-- A past location stamps its own Ordering on every one of its spells, which is
-- the whole join key back to Roller_Coaster_Past_Locations.
local _, pastRows = build(h, { locationOrdering = 3 })
local allThree = true
for _, r in ipairs(pastRows) do if r.LocationOrdering ~= 3 then allThree = false end end
check('LocationOrdering N marks past location N', allThree)

-- A park passes no ordering: the column must stay unset, not become 0, or a
-- park row would read as an attraction's current location.
local _, parkRows = build(h, {})
check('park rows leave LocationOrdering unset', parkRows[1].LocationOrdering == nil)

-- A single name still stores — that row is what the picker searches on — even
-- though nothing renders.
local single, singleRows = build(bare, { locationOrdering = 0 })
check('single name stores its row', #singleRows == 1 and singleRows[1].Name == 'Mean Streak')
check('single name renders nothing', single == nil)

-- Namespace guard: a template page must declare without writing rows.
_G.__HARNESS_NS = 10
local _, tplRows = build(h, { locationOrdering = 0 })
check('no Cargo rows outside main namespace', #tplRows == 0, #tplRows)
_G.__HARNESS_NS = 0

-- ── renderHistory: layouts ─────────────────────────────────────────────────
local wrapped = build(h, {})
local items   = build(h, { layout = 'items' })
check('default layout keeps the section wrapper (park/tabber)',
	has(wrapped, 'infobox__sectionContent'), wrapped and wrapped:sub(1, 60))
check('items layout drops the section wrapper',
	items ~= nil and not has(items, 'infobox__sectionContent'), items and items:sub(1, 60))
check('items layout still renders every name',
	has(items, 'Adventure Coast Southport') and has(items, 'Pleasureland Southport'))
check('a single-year spell renders one year, not a range',
	has(build({ { name = 'N', from = '2013', to = '2013' } , { name = 'M' } },
		{ layout = 'items' }), '2013')) 
local dashed = build(h, { layout = 'items' })
check('a real spell renders as from – to', has(dashed, '1913 \226\128\147 2006'))

-- ── renderHeader: required survives on the title path ──────────────────────
local function header(opts)
	local ib = Typed:new({ frame = { args = {} }, cargo = { table = 'X' } })
	ib:renderHeader(opts)
	ib:renderInfobox()
	return ib._errors
end
local errs = header({ title = nil, required = true })
check('missing name still raises on the title path', #errs == 1, #errs)
check('the error names the param a contributor types',
	errs[1] and has(errs[1].message, '|name= is required'), errs[1] and errs[1].message)
check('a resolved name raises nothing',
	#header({ title = 'Steel Vengeance', required = true }) == 0)
check('title path without required stays silent (park)',
	#header({ title = nil }) == 0)

-- Name/Name_sortKey still come off the title path, as String, so the attraction
-- tables keep their declared type.
local ib = Typed:new({ frame = { args = {} }, cargo = { table = 'X' } })
ib:renderHeader({ title = 'The Big One' })
ib:renderInfobox()   -- the store walk is deferred; fields land on the render pass
local fields = {}
for _, f in ipairs(ib._fields) do fields[f.field] = f.type end
check('Name is stored as String, not Wikitext string', fields.Name == 'String', fields.Name)
check('Name_sortKey drops a leading "The"', ib._data.Name_sortKey == 'Big One', ib._data.Name_sortKey)

-- ── TemplateData ───────────────────────────────────────────────────────────
local tdIb = Typed:new({ frame = { args = {} } })
tdIb:registerHistory({ paramBase = 'name', maxCount = 5, example = 'Steel Vengeance' })
local params = {}
for _, p in ipairs(tdIb._params) do params[p.param] = p end
check('5 numbered slots registered', params.name5 ~= nil and params.name6 == nil)
check('each slot gets From/To', params.name3From ~= nil and params.name3To ~= nil)
check('|name= is an alias of |name1=',
	params.name1.aliases and params.name1.aliases[1] == 'name')
check('only slot 1 is required', params.name1.required == true and params.name2.required == false)
check('the example lands on slot 1 only',
	params.name1.example == 'Steel Vengeance' and params.name2.example == nil)
check('slot 1 and later slots describe themselves differently',
	params.name1.description ~= params.name2.description)
check('the later-slot description says the highest number is current',
	has(params.name2.description, 'the current one'), params.name2.description)

-- A past location's last name is not the ride's current name, so the wording
-- has to be overridable or the TemplateData tells editors the wrong thing.
local pastIb = Typed:new({ frame = { args = {} } })
pastIb:registerHistory({ paramBase = 'name', maxCount = 5,
	lastLabel = 'the name it left here with' })
local pastParams = {}
for _, p in ipairs(pastIb._params) do pastParams[p.param] = p end
check('lastLabel rewords the later-slot description',
	has(pastParams.name2.description, 'the name it left here with')
		and not has(pastParams.name2.description, 'the current one'),
	pastParams.name2.description)

print(string.format('\n%d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
