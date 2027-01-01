-- Certain dates in the browser (decided 2026-10-18): a date range keeps a row
-- only when its date certainly falls inside, an approximate one never; the
-- oldest-first sort takes an uncertain opening at the latest it can be; and a
-- row with no exact year still shows its date as written.
--
-- Run from the harness root:  lua5.4 tests/browser_date_tests.lua
local H = require('bootstrap')
local cargo = H.cargo

package.preload['Module:AttractionBrowser'] = function()
	return assert(loadfile('../AttractionBrowser.lua'))()
end
for _, name in ipairs({ 'WaterSlides', 'Coasters', 'Rides', 'Parks' }) do
	package.preload['Module:AttractionBrowser/' .. name] = function()
		return assert(loadfile('../AttractionBrowser/' .. name .. '.lua'))()
	end
end

local AB = require('Module:AttractionBrowser')

local passed, failed = 0, 0
local function ok(cond, msg)
	if cond then passed = passed + 1 else failed = failed + 1; print('  FAIL: ' .. tostring(msg)) end
end
local function has(s, needle, msg)
	ok(s and s:find(needle, 1, true) ~= nil, msg .. '\n    looked for: ' .. needle .. '\n    in: ' .. tostring(s))
end
local function hasNot(s, needle, msg)
	ok(not (s and s:find(needle, 1, true)), msg .. '\n    should not contain: ' .. needle .. '\n    in: ' .. tostring(s))
end
local function battery(name, fn)
	print('== ' .. name)
	cargo.reset()
	fn()
end

--- The main results query: the one ordered and paged over the table itself.
local function mainCall(tableName)
	for _, c in ipairs(cargo.calls) do
		if c.tables == tableName and c.args.orderBy and c.fields:find('_pageTitle', 1, true) then return c end
	end
end

--------------------------------------------------------------------------------

battery('a date range keeps only dates certainly inside it', function()
	AB._query({ config_name = 'coasters', opened_min = '1990', opened_max = '1999' })
	local c = mainCall('Roller_Coasters') or { args = {}, fields = '' }
	has(c.args.where, 'YEAR(Opened_Earliest) >= 1990', 'the earliest it can be is in the range')
	has(c.args.where, 'YEAR(Opened_Latest) <= 1999', 'and so is the latest')
	has(c.args.where, 'Opened_EDTF NOT LIKE "%~%"', 'an approximate date is in no range')
	hasNot(c.args.where, 'YEAR(Opened) >= 1990', 'the exact year alone no longer decides')
	has(c.fields, 'Opened_EDTF', 'the date as written comes back for the card')
end)

battery('a range on a column without bounds is unchanged', function()
	AB._query({ config_name = 'coasters', opening_min = '2027' })
	local c = mainCall('Roller_Coasters') or { args = {} }
	has(c.args.where, 'YEAR(Opening) >= 2027', 'Opening is still read by its year')
end)

battery('oldest first ranks an uncertain opening at its latest', function()
	AB._query({ config_name = 'coasters', sort = 'opened' })
	local c = mainCall('Roller_Coasters') or { args = {} }
	has(c.args.orderBy, 'MIN(IF(Opened_EDTF LIKE "%~%" OR Opened_EDTF LIKE "%?%", NULL, COALESCE(Opened, Opened_Latest)))',
		'oldest first by the latest it can be')
	cargo.reset()
	AB._query({ config_name = 'coasters', sort = 'opened', dir = 'desc' })
	c = mainCall('Roller_Coasters') or { args = {} }
	has(c.args.orderBy, 'COALESCE(Opened, Opened_Earliest)', 'newest first by the earliest')
	cargo.reset()
	AB._query({ config_name = 'coasters', sort = 'closed' })
	c = mainCall('Roller_Coasters') or { args = {} }
	has(c.args.orderBy, 'COALESCE(Closed, Closed_Latest)', 'closed sorts the same way')
end)

battery('a row with no exact year shows its date as written', function()
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters' and args.orderBy and fields:find('_pageTitle', 1, true) then
			return {
				{ _pageTitle = 'Uncertain', Name = 'Uncertain', Status = 'operating', Opened_EDTF = '[..1971]' },
				{ _pageTitle = 'Exact', Name = 'Exact', Status = 'operating', OpenedYear = '1912', Opened_EDTF = '1912-12-13' },
			}
		end
		return {}
	end)
	local json = tostring(AB._query({ config_name = 'coasters' }))
	has(json, '"opened":"1971 or earlier"', 'the uncertain one says so')
	has(json, '"opened":"1912"', 'the exact one keeps its year')
end)

battery('the histogram draws a date only in a bucket it certainly falls in', function()
	cargo.setResponder(function(tables, fields)
		if fields:find('Min_Opened', 1, true) then
			return { { Total = '10', Min_Opened = '1900', Max_Opened = '2025', Frac_Opened = '0' } }
		end
		return {}
	end)
	AB._options({ config_name = 'coasters' })
	local bounds, hist
	for _, c in ipairs(cargo.calls) do
		if c.fields:find('Min_Opened', 1, true) then bounds = c end
		if c.fields:find('=Bucket', 1, true) and c.fields:find('Opened_Earliest', 1, true) then hist = c end
	end
	has(bounds and bounds.fields, 'MIN(YEAR(Opened_Earliest))=Min_Opened', 'the slider starts at the earliest year')
	has(bounds and bounds.fields, 'MAX(YEAR(Opened_Latest))=Max_Opened', 'and ends at the latest')
	ok(hist ~= nil, 'the opened histogram buckets by the earliest year')
	has(hist and hist.args.where, 'Opened_EDTF NOT LIKE "%?%"', 'an approximate date is in no bucket')
	has(hist and hist.args.where, '= FLOOR(YEAR(Opened_Latest)/', 'and a range spanning two buckets is in neither')
end)

battery('a past location gives its years as written', function()
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters' and args.orderBy and fields:find('_pageTitle', 1, true) then
			return { { _pageTitle = 'Mover', Name = 'Mover', Status = 'operating', OpenedYear = '2001' } }
		end
		if tables == 'Roller_Coaster_Past_Locations' and fields:find('Ordering', 1, true) then
			return { { _pageTitle = 'Mover', Name = 'Old Mover', Park = '[[Old Park]]', Country = 'UK',
				Ordering = '1', Closed = '1997', Opened_EDTF = '[..1989]', Closed_EDTF = '1997' } }
		end
		return {}
	end)
	local json = tostring(AB._query({ config_name = 'coasters', q = 'Old Mover' }))
	local stints
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Roller_Coaster_Past_Locations' and c.fields:find('Ordering', 1, true) then stints = c end
	end
	has(stints and stints.fields, 'Opened_EDTF,Closed_EDTF', 'the stint read asks for the dates as written')
	has(json, '(1989 or earlier – 1997)', 'and the spell reads as written')
end)

print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
