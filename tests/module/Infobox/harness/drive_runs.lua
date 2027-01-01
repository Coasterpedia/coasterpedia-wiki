-- renderInline proof: a structural sibling of renderSection, with NO tiering
-- involved (no renderHeroTier, no tier map) — proving it works on a plain infobox.
require('tenv')

-- Module:List is not in the shared harness; stub makeList deterministically so we
-- can assert on member order/content (the real "·" is Hlist/styles.css, not HTML).
package.preload['Module:List'] = function()
	return { makeList = function(mode, args)
		local lis = {}
		for _, v in ipairs(args) do lis[#lis + 1] = '<li>' .. tostring(v) .. '</li>' end
		return '<div class="hlist" data-mode="' .. tostring(mode) .. '"><ul>'
			.. table.concat(lis) .. '</ul></div>'
	end }
end

local Typed = dofile('new_typed.lua')

local function build(args)
	local ib = Typed:new({ frame = { args = args }, cargo = { table = 'RC_Sandbox' } })
	-- Two runs, declared as ordinary field calls INSIDE renderInline. No tiering.
	ib:renderInline({ content = {
		ib:renderStatus({ param = 'status' }),
		ib:renderDate({ param = 'opened', label = 'Opened' }),
		ib:renderItem({ param = 'cost', label = 'Cost' }),
	} })
	ib:renderInline({ content = {
		ib:renderItem({ param = 'manufacturer', label = 'Manufacturer' }),
		ib:renderProduct({ product_param = 'product', variant_param = 'product_variant' }),
		ib:renderItem({ param = 'designer', label = 'Designer' }),
	} })
	return ib:renderInfobox()
end

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
local function idx(h, s) return (h:find(s, 1, true)) end
local function order(h, a, b) local ia, ib = idx(h, a), idx(h, b) return ia and ib and ia < ib end
local function count(h, s) return select(2, h:gsub(s, '')) end

-- ── Scenario 1: both runs populated ─────────────────────────────────────────
_G.__CARGO_ROWS = {}
do
	local h = build({ status = 'operating', opened = 'May 5, 2018', cost = '£18M',
		manufacturer = '[[Gerstlauer]]', product = '[[Infinity Coaster]]', designer = '[[John Wardley]]' })
	print('\n--- run HTML (first hlist) ---')
	print((h:match('(<div class="hlist".-</ul></div>)') or h:sub(1, 400)))
	print('---')
	check('two hlist runs emitted',          count(h, 'data%-mode="horizontal"') == 2)
	check('run1 status get_status display',  idx(h, 'STATUS(operating)') ~= nil)
	check('run1 opened full date',           idx(h, 'May 5, 2018') ~= nil)
	check('run1 cost value',                 idx(h, '£18M') ~= nil)
	check('run1 order status<opened<cost',   order(h, 'STATUS(operating)', 'May 5, 2018') and order(h, 'May 5, 2018', '£18M'))
	check('run2 manufacturer',               idx(h, '[[Gerstlauer]]') ~= nil)
	check('run2 product (get_product)',      idx(h, '[[Infinity Coaster]]') ~= nil)
	check('run2 designer',                   idx(h, '[[John Wardley]]') ~= nil)
	check('run2 order mfr<product<designer', order(h, 'Gerstlauer', 'Infinity Coaster') and order(h, 'Infinity Coaster', 'John Wardley'))
	check('run wrapped in section w/ class',  idx(h, 'infobox__inlineRun') ~= nil)
end

-- ── Members own Cargo even though declared in a run (ns 0) ───────────────────
do
	local rows = {}
	for _, r in ipairs(_G.__CARGO_ROWS) do
		for k, v in pairs(r.data) do rows[k] = tostring(v) end
	end
	check('Cargo Status stored',        rows['Status'] == 'operating')
	check('Cargo Opened stored',        rows['Opened'] == 'May 5, 2018')
	check('Cargo Cost stored',          rows['Cost'] == '£18M')
	check('Cargo Manufacturer stored',  rows['Manufacturer'] == '[[Gerstlauer]]')
	check('Cargo Product stored',       rows['Product'] == '[[Infinity Coaster]]')
	check('Cargo Designer stored',      rows['Designer'] == '[[John Wardley]]')
end

-- ── Absent member dropped (no dangling), empty run vanishes ──────────────────
_G.__CARGO_ROWS = {}
do
	local h = build({ status = 'operating', cost = '£18M' })   -- opened + all run2 absent
	check('present-only: 2 items in run1', count(h, '<li>') == 2)
	check('run2 all-absent -> only 1 run',  count(h, 'data%-mode="horizontal"') == 1)
end

print(string.format('\n=== renderInline: %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
