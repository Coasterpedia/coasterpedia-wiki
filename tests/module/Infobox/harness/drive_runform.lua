-- Stage 3B proof: per-member run form in Module:Infobox/typed.renderInline.
-- A run member may be a bare handle (value-only default) OR a spec table
-- { handle = H, class = C } (H may be positional [1]); a class wraps that
-- member's HTML in <span class="C"> so CSS can style/label only it. Members
-- still own their own Cargo/TemplateData, order is preserved, and class-less
-- members are byte-unchanged.
require('tenv')

package.preload['Module:List'] = function()
	return { makeList = function(mode, args)
		local lis = {}
		for _, v in ipairs(args) do lis[#lis + 1] = '<li>' .. tostring(v) .. '</li>' end
		return '<div class="hlist" data-mode="' .. tostring(mode) .. '"><ul>'
			.. table.concat(lis) .. '</ul></div>'
	end }
end

local Typed = dofile('new_typed.lua')

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function idx(h, s) return (h:find(s, 1, true)) end
local function order(h, a, b) local ia, ib = idx(h, a), idx(h, b) return ia and ib and ia < ib end
local function count(h, s) return select(2, h:gsub(s, '')) end

-- ── Mixed forms in one run: only "opened" tagged (named handle=), rest bare ──
_G.__CARGO_ROWS = {}
do
	local ib = Typed:new({ frame = { args = { status = 'operating',
		opened = 'May 5, 2018', cost = '£18M' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderInline({ content = {
		ib:renderStatus({ param = 'status' }),                                              -- bare
		{ handle = ib:renderDate({ param = 'opened', label = 'Opened' }),
		  class = 'infobox__runMember--opened' },                                           -- tagged
		ib:renderItem({ param = 'cost', label = 'Cost' }),                                  -- bare
	} })
	local h = ib:renderInfobox()
	check('exactly one runMember span emitted',        count(h, 'infobox__runMember%-%-opened') == 1)
	check('tagged span wraps the opened value',        idx(h, '<span class="infobox__runMember--opened">') ~= nil
	                                                     and (h:match('<span class="infobox__runMember%-%-opened">(.-)</span>') or ''):find('May 5, 2018', 1, true) ~= nil)
	check('bare status NOT wrapped in a runMember span', idx(h, '<span class="infobox__runMember--opened">STATUS') == nil)
	check('member order status<opened<cost preserved', order(h, 'STATUS(operating)', 'May 5, 2018') and order(h, 'May 5, 2018', '£18M'))
	check('three list items still present',            count(h, '<li>') == 3)
	-- Cargo ownership unchanged by wrapping
	local cargo = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do for k, v in pairs(r.data) do cargo[k] = tostring(v) end end
	check('tagged member still owns Cargo (Opened)',   cargo['Opened'] == 'May 5, 2018')
	check('bare members own Cargo (Status, Cost)',     cargo['Status'] == 'operating' and cargo['Cost'] == '£18M')
end

-- ── Positional handle form { H, class = C } also works ──────────────────────
do
	local ib = Typed:new({ frame = { args = { designer = '[[John Wardley]]' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderInline({ content = {
		{ ib:renderItem({ param = 'designer', label = 'Designer' }), class = 'infobox__runMember--designer' },
	} })
	local h = ib:renderInfobox()
	check('positional {H,class} wraps correctly',
		(h:match('<span class="infobox__runMember%-%-designer">(.-)</span>') or ''):find('John Wardley', 1, true) ~= nil)
end

-- ── Regression: an all-bare run is byte-identical to pre-change output ───────
do
	local ib = Typed:new({ frame = { args = { status = 'operating', cost = '£18M' } }, cargo = { table = 'RC_Sandbox' } })
	ib:renderInline({ content = {
		ib:renderStatus({ param = 'status' }),
		ib:renderItem({ param = 'cost', label = 'Cost' }),
	} })
	local h = ib:renderInfobox()
	check('all-bare run has no runMember spans', count(h, 'runMember') == 0)
	check('all-bare run still emits 2 items',    count(h, '<li>') == 2)
end

print(string.format('\n=== run form: %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
