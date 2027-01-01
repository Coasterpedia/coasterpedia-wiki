-- Module:CoasterTracks, offline: lua5.4 run.lua (from this folder).
package.preload['strict'] = function() return {} end
package.preload['libraryUtil'] = function()
	return { checkType = function(name, n, v, t, nilOk)
		if v == nil and nilOk then return end
		if type(v) ~= t then error(name .. ': argument ' .. n .. ' must be ' .. t) end
	end }
end
package.preload['Module:CargoUtils'] = function() return dofile('../CargoUtils.lua') end

local queries = {}
_G.mw = {
	ustring = { lower = string.lower, len = function(s) return #s end },
	text = { trim = function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end },
	ext = { cargo = { query = function(t, f, o)
		table.insert(queries, { table = t, fields = f, where = o.where, limit = o.limit })
		if _G.FAIL then error('Cargo down') end
		local out = {}
		for _, row in ipairs(_G.ROWS or {}) do
			if o.where:find("'" .. row.Page .. "'", 1, true) then table.insert(out, row) end
		end
		return out
	end } },
}

local T = dofile('../CoasterTracks.lua')
local pass, fail = 0, 0
local function ok(c, w) if c then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. w) end end

_G.ROWS = {
	-- Winja's as stored: Force is shorter, and both tracks share a height.
	{ Page = "Winjas", Ordering = '2', Name = 'Fear', Track_Length = '465', Track_Length_Metric = '465', Height_Metric = '17.4', Track_Inversions = '0' },
	{ Page = "Winjas", Ordering = '1', Name = 'Force', Track_Length = '410', Track_Length_Metric = '410', Height_Metric = '17.4', Track_Inversions = '0', Rider_Inversions = '2' },
	{ Page = 'Monstre', Ordering = '1', Name = '', Track_Length_Metric = '1218' },
	{ Page = 'Monstre', Ordering = '3', Name = '', Track_Length_Metric = '1227' },
	-- One row alone is not a multitrack answer.
	{ Page = 'Lonely', Ordering = '1', Name = 'Only', Track_Length_Metric = '300' },
	{ Page = 'Named', Ordering = '1', Name = "[[Lightning Racer|''Thunder'' track]]", Speed_Metric = '80' },
	{ Page = 'Named', Ordering = '2', Name = 'Lightning', Speed_Metric = '82' },
}

local by = T.forPages({ 'Winjas', 'Monstre', 'Lonely', 'Named', 'Winjas', '', 'Absent' })
ok(#queries == 1, 'one read for every page')
ok(queries[1].where:find("'Winjas'", 1, true) and select(2, queries[1].where:gsub("'Winjas'", '')) == 1, 'each page asked for once')
ok(by.Winjas and #by.Winjas == 2 and by.Winjas[1].name == 'Force' or false, "Winja's tracks, as the infobox numbers them")
ok(by.Lonely == nil, 'a page with one track row has no tracks')
ok(by.Absent == nil, 'a page with none has none')
ok(by.Monstre[1].name == nil, 'a blank name is no name')

local fear = T.holder(by.Winjas, 'Track_Length_Metric', 465)
ok(fear and fear.name == 'Fear', 'the longer figure is the Fear track')
ok(T.holder(by.Winjas, 'Height_Metric', 17.4) == nil, 'a height both tracks share is neither track')
ok(T.holder(by.Winjas, 'Track_Length_Metric', 500) == nil, 'a figure no track has is nobody')
ok(T.holder(nil, 'Track_Length_Metric', 465) == nil, 'no tracks, no holder')
local rider = T.holder(by.Winjas, { 'Rider_Inversions', 'Track_Inversions' }, 2)
ok(rider and rider.name == 'Force', 'rider inversions fall back to the track count, per track')

ok(T.lowest(by.Winjas, 'Track_Length') == 410, 'the shorter track, in the article units')
ok(T.lowest(by.Winjas, 'Height_Metric') == nil, 'no range when the tracks agree')
ok(T.lowest(by.Monstre, 'Height_Metric') == nil, 'no range when no track records it')
ok(T.lowest(nil, 'Track_Length') == nil, 'no tracks, no range')

ok(T.label(fear) == 'Fear track', 'a named track: its name, then "track"')
ok(T.label(by.Monstre[2]) == 'Track 3', 'an unnamed one: its number on the page')
ok(T.label(by.Named[1]) == 'Thunder track', 'link and italics stripped, and no "track track"')

_G.FAIL = true
local down = T.forPages({ 'Winjas' })
ok(type(down) == 'table' and next(down) == nil, 'a failed read costs the labels, never the page')

print(string.format('%d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
