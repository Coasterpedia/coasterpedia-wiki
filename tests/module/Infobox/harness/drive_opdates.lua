-- renderOperatingDates proof: the composite operating-window date line.
-- Covers the full 4-flag (opened/closed/opening/closing) presence model — the six
-- display rules, empty, and the two data-issue classes — plus Cargo/TemplateData
-- preservation (same four separate Date fields + params as the prior renderDates)
-- and the Node-2 hero seam (leaf keyed 'opened' still feeds the opened axis).
require('tenv')
package.preload['Module:Infobox/tiered/sandbox'] =
	function() return dofile('Module_Infobox_tiered.lua') end
require('Module:Infobox/tiered/sandbox')._currentYear = function() return 2019 end

package.preload['Module:List'] = function()
	return { makeList = function(mode, args)
		local lis = {}
		for _, v in ipairs(args) do lis[#lis + 1] = '<li>' .. tostring(v) .. '</li>' end
		return '<div class="hlist" data-mode="' .. tostring(mode) .. '"><ul>'
			.. table.concat(lis) .. '</ul></div>'
	end }
end

-- processDate: nilify fuzzy forms (c.1998 / 1990s) as a Cargo store guard, mirroring
-- the live module, so the "fuzzy opened -> no hero year" path is exercised.
local common = require('Module:Infobox/common/sandbox')
common.processDate = function(d)
	if d ~= nil and (d:sub(1, 2) == 'c.' or d:sub(-1) == 's') then return nil end
	return d
end

local Typed = dofile('new_typed.lua')

local DASH = ' \226\128\147 '   -- spaced U+2013, as the module emits for R3

-- Standard four-slot spec, matching the coaster consumer's date wiring 1:1
-- (labels drive Cargo derivation; closing overrides cargoField to 'Closing').
local function opSpec(extra)
	local s = {
		opened  = { param = 'opened',  label = 'Opened',
			description = 'Date the coaster first opened to the public.',
			example = 'May 5, 2018', suggested = true },
		closed  = { param = 'closed',  label = 'Closed',
			description = 'Final date the coaster operated.',
			example = 'October 28, 2018', suggested = true },
		opening = { param = 'opening', label = 'Opening',
			description = 'Planned opening date for a coaster under construction.' },
		closing = { param = 'closing', label = 'Expected closing', cargoField = 'Closing',
			description = 'Date this coaster is expected to close permanently.' },
	}
	if extra then for k, v in pairs(extra) do s[k] = v end end
	return s
end

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function idx(h, s) return (h:find(s, 1, true)) end
local function count(h, s) return select(2, h:gsub(s, '')) end

-- Build an infobox with the renderOperatingDates leaf placed in a run (the real
-- deployment context; a bare _ibDeferLeaf handle is placed=false and only renders
-- when a section/run resolves it). Returns HTML + captured Cargo row + the param
-- list + the declared field/type schema.
local function build(args, opInner)
	_G.__CARGO_ROWS = {}
	local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC_Sandbox' } })
	ib:renderInline({ content = { ib:renderOperatingDates(opInner or opSpec()) } })
	local html = ib:renderInfobox()
	local cargo = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do
		for k, v in pairs(r.data) do cargo[k] = { v = tostring(v) } end
	end
	local fields = {}
	for _, f in ipairs(ib._fields) do fields[f.field] = f.type end
	return html, cargo, ib._params, fields
end
local function hasParam(params, name)
	for _, prm in ipairs(params) do if prm.param == name then return prm end end
	return nil
end

-- ── The six display rules ────────────────────────────────────────────────────
do
	local h = build({ opened = 'May 5, 2018' })
	check('R1 opened-only  -> "Opened <o>"', idx(h, 'Opened May 5, 2018') ~= nil)
	check('R1 no stray verb',                idx(h, 'Operated') == nil and idx(h, 'Closing') == nil)
end
do
	local h = build({ closed = 'October 28, 2018' })
	check('R2 closed-only  -> "Closed <c>"', idx(h, 'Closed October 28, 2018') ~= nil)
end
do
	local h = build({ opened = '1999', closed = '2005' })
	check('R3 opened+closed -> "Operated <o> en-dash <c>"',
		idx(h, 'Operated 1999' .. DASH .. '2005') ~= nil)
	check('R3 uses en dash (U+2013), not hyphen/em', idx(h, 'Operated 1999-2005') == nil)
end
do
	local h = build({ opening = 'March 2027' })
	check('R4 opening-only -> "Opening <p>"', idx(h, 'Opening March 2027') ~= nil)
end
do
	local h = build({ closing = 'End of 2026' })
	check('R5 closing-only -> "Closing <g>"', idx(h, 'Closing End of 2026') ~= nil)
end
do
	local h = build({ opened = '2010', closing = '2026' })
	check('R6 opened+closing -> "Opened <o>, Closing <g>"',
		idx(h, 'Opened 2010, Closing 2026') ~= nil)
end

-- ── Empty: no dates at all -> the line renders nothing ───────────────────────
do
	local h = build({})
	check('empty: no verb rendered', idx(h, 'Opened') == nil and idx(h, 'Closed') == nil
		and idx(h, 'Operated') == nil and idx(h, 'Opening') == nil and idx(h, 'Closing') == nil)
	check('empty: no infobox item emitted', count(h, 'infobox__item') == 0)
end

-- ── Data issue 1: opening mixed with any other date (all variants) ───────────
local function issuesOnOpeningMix(argset, tag)
	local h, cargo = build(argset)
	check(tag .. ' opening-mix -> error surfaced', idx(h, 'planned') ~= nil or idx(h, 'infobox__error') ~= nil or idx(h, 'error') ~= nil)
	check(tag .. ' opening-mix -> no composed verb line',
		idx(h, 'Operated') == nil and idx(h, 'Opening ') == nil)
end
issuesOnOpeningMix({ opening = '2027', opened  = '2020' }, 'opening+opened')
issuesOnOpeningMix({ opening = '2027', closed  = '2020' }, 'opening+closed')
issuesOnOpeningMix({ opening = '2027', closing = '2028' }, 'opening+closing')
issuesOnOpeningMix({ opening = '2027', opened = '2020', closed = '2025' }, 'opening+opened+closed')

-- ── Data issue 2: closed AND closing both present ────────────────────────────
do
	local h = build({ closed = '2005', closing = '2026' })
	check('closed+closing -> error surfaced', idx(h, 'expected to close') ~= nil or idx(h, 'error') ~= nil)
	check('closed+closing -> no composed verb line',
		idx(h, 'Closed 2005') == nil and idx(h, 'Closing 2026') == nil and idx(h, 'Operated') == nil)
end

-- ── Cargo: same four SEPARATE Date fields, stored regardless of display ───────
do
	local _, cargo, _, fields = build({ opened = '1999', closed = '2005' })
	check('Cargo Opened stored',  cargo['Opened']  and cargo['Opened'].v == '1999')
	check('Cargo Closed stored',  cargo['Closed']  and cargo['Closed'].v == '2005')
	-- absent dates aren't in the stored row (nil), but the columns are still
	-- DECLARED as Date in the schema — exactly as the prior four renderDate calls.
	check('Schema declares Opened as Date',  fields['Opened']  == 'Date')
	check('Schema declares Closed as Date',  fields['Closed']  == 'Date')
	check('Schema declares Opening as Date', fields['Opening'] == 'Date')
	check('Schema declares Closing as Date', fields['Closing'] == 'Date')
end
do
	-- override cargoField preserved: closing -> 'Closing' (not 'Expected_Closing')
	local _, cargo, _, fields = build({ closing = '2026' })
	check('Cargo Closing uses override field (not Expected_Closing)',
		cargo['Closing'] and cargo['Closing'].v == '2026' and cargo['Expected_Closing'] == nil)
	check('Schema has no Expected_Closing column', fields['Expected_Closing'] == nil)
end
do
	-- data issue still stores every field (store half runs before the gate)
	local _, cargo = build({ opening = '2027', opened = '2020' })
	check('data-issue still stores Opened',  cargo['Opened']  and cargo['Opened'].v == '2020')
	check('data-issue still stores Opening', cargo['Opening'] and cargo['Opening'].v == '2027')
end

-- ── TemplateData: all four params registered, with labels/examples intact ────
do
	local _, _, params = build({ opened = '1999' })
	check('TD param opened',  hasParam(params, 'opened') ~= nil)
	check('TD param closed',  hasParam(params, 'closed') ~= nil)
	check('TD param opening', hasParam(params, 'opening') ~= nil)
	check('TD param closing', hasParam(params, 'closing') ~= nil)
	local closing = hasParam(params, 'closing')
	check('TD closing label preserved', closing and closing.label == 'Expected closing')
	local opened = hasParam(params, 'opened')
	check('TD opened tdType is date', opened and opened.tdType == 'date')
	check('TD opened example preserved', opened and opened.example == 'May 5, 2018')
end

-- ── Label handling: opts.label -> section label; absent -> run (verb-only) ────
do
	local h = build({ opened = '1999' }, opSpec({ label = 'Operating dates' }))
	check('label present -> label rendered in item', idx(h, 'Operating dates') ~= nil)
	check('label present -> verb still leads value',  idx(h, 'Opened 1999') ~= nil)
end
do
	local h = build({ opened = '1999' })   -- no outer label (run use)
	check('no label -> verb-only value, no "Operating dates" label',
		idx(h, 'Operating dates') == nil and idx(h, 'Opened 1999') ~= nil)
end

-- ── Sanitize error path: a bad field errors, doesn't compose garbage ─────────
do
	local h = build({ opened = 'UNIQ--ref-00000-QINU' })   -- reference sentinel
	check('sanitize error surfaced', idx(h, 'References') ~= nil or idx(h, 'error') ~= nil)
end

-- ── Hero seam: the leaf keys 'opened' and still feeds the opened axis ─────────
local TIER = { heroSlots = 4, hero = {
	{ key = 'height', icon = 'TI-Mountain.svg', alt = 'Height', suffix = 'tall' },
	{ key = 'opened', icon = 'TI-Calendar.svg', alt = 'Opened' },
} }
-- Operating + recent opened -> opened qualifies for the hero (year only), while
-- the composed line lives in the run (dedupe-exempt) with the full date.
do
	_G.__CARGO_ROWS = {}
	local ib = Typed:new({ frame = { args = { height = '30', status = 'operating',
		opened = 'May 5, 2018' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER })
	ib:renderSection({ title = 'SPECS', content = {
		ib:renderLength({ param = 'height', metric = true }),   -- height = 2nd promotable, clears the floor
	} })
	ib:renderInline({ content = {
		ib:renderStatus({ param = 'status' }),
		ib:renderOperatingDates(opSpec()),
	} })
	local h = ib:renderInfobox()
	check('hero shows opened YEAR 2018 (via number)', idx(h, '>2018<') ~= nil)
	check('run keeps composed FULL-date line',        idx(h, 'Opened May 5, 2018') ~= nil)
	check('run still emits (inRun exemption)',        idx(h, 'infobox__inlineRun') ~= nil)
end
-- Defunct: opened gated OUT of the hero, and the run shows "Operated <o> – <c>".
do
	local ib = Typed:new({ frame = { args = { height = '30', status = 'defunct',
		opened = '1999', closed = '2005' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER })
	ib:renderInline({ content = {
		ib:renderStatus({ param = 'status' }),
		ib:renderOperatingDates(opSpec()),
	} })
	local h = ib:renderInfobox()
	check('defunct: opened NOT in hero (year absent)', idx(h, '>1999<') == nil)
	check('defunct: run shows Operated range',         idx(h, 'Operated 1999' .. DASH .. '2005') ~= nil)
end
-- Fuzzy opened: composed line shows cleaned value, but no hero year (processDate nils it).
do
	local ib = Typed:new({ frame = { args = { height = '30', status = 'operating',
		opened = 'c.1998' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderHeroTier({ tiers = TIER })
	ib:renderInline({ content = { ib:renderOperatingDates(opSpec()) } })
	local h = ib:renderInfobox()
	check('fuzzy opened: line shows "Opened c.1998"', idx(h, 'Opened c.1998') ~= nil)
	check('fuzzy opened: no hero year (processDate nil)', idx(h, '>1998<') == nil)
end

print(string.format('\n=== renderOperatingDates: %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
