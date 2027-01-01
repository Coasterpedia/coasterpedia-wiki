-- A duelling coaster's row shows the range across its tracks (DR-010 §12.25):
-- the value stays the largest track's, which the list sorts and filters by, and
-- `low` carries the other track's, from Coaster_Tracks via Module:CoasterTracks.
--
-- Run from the harness root:  lua5.4 tests/browser_tracks_tests.lua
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

local function respond(tracks)
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters' and args.orderBy and fields:find('_pageTitle', 1, true) then
			return {
				{ _pageTitle = 'Winjas', Name = "Winja's Fear & Force", Status = 'operating', Units = 'metric',
				  Height = '17.4', Height_Metric = '17.4', Track_Length = '465', Track_Length_Metric = '465' },
				{ _pageTitle = 'Single', Name = 'Single', Status = 'operating', Units = 'metric',
				  Height = '30', Height_Metric = '30', Track_Length = '700', Track_Length_Metric = '700' },
			}
		end
		if tables == 'Coaster_Tracks' then return tracks end
		return {}
	end)
end

local WINJAS = {
	{ Page = 'Winjas', Ordering = '1', Name = 'Force', Height = '17.4', Height_Metric = '17.4', Track_Length = '410', Track_Length_Metric = '410' },
	{ Page = 'Winjas', Ordering = '2', Name = 'Fear', Height = '17.4', Height_Metric = '17.4', Track_Length = '465', Track_Length_Metric = '465' },
}

battery('a duelling coaster shows its shorter track beside the longer', function()
	respond(WINJAS)
	local json = tostring(AB._query({ config_name = 'coasters' }))
	has(json, '"low":410', 'the Force track is the low end')
	local winjas = json:match('"Winja\'s Fear & Force".-"stats":(%b[])') or json:match('"stats":(%b[])')
	ok(winjas and select(2, winjas:gsub('"low"', '')) == 1, 'only the length differs, so only it has a range')
	local read
	for _, c in ipairs(cargo.calls) do if c.tables == 'Coaster_Tracks' then read = c end end
	ok(read ~= nil, 'one read of Coaster_Tracks for the page of results')
	has(read and read.args.where, "'Single'", 'every row on the page is asked about at once')
end)

battery('a single-track coaster has no range', function()
	respond(WINJAS)
	local json = tostring(AB._query({ config_name = 'coasters' }))
	local single = json:match('"Single".-"stats":(%b[])')
	ok(single and not single:find('"low"', 1, true), 'Single has no low end')
end)

battery('a failed read costs the range, never the list', function()
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Coaster_Tracks' then error('Cargo down') end
		if tables == 'Roller_Coasters' and args.orderBy and fields:find('_pageTitle', 1, true) then
			return { { _pageTitle = 'Winjas', Name = 'Winjas', Status = 'operating', Units = 'metric', Track_Length = '465' } }
		end
		return {}
	end)
	local json = tostring(AB._query({ config_name = 'coasters' }))
	has(json, '"Winjas"', 'the row is still there')
	hasNot(json, '"low"', 'without a range')
end)

battery('rides are never asked about tracks', function()
	cargo.setResponder(function() return {} end)
	AB._query({ config_name = 'rides' })
	for _, c in ipairs(cargo.calls) do ok(c.tables ~= 'Coaster_Tracks', 'no Coaster_Tracks read for rides') end
end)

print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
