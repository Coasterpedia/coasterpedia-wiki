--[[
	Module:CoasterTracks

	Each track's own figures, for the coasters with two or more tracks that
	differ: duelling and racing coasters, and Möbius pairs.

	Roller_Coasters keeps each figure's largest across the tracks, so a duelling
	coaster ranks by its tallest, longest, fastest side, and its height and its
	speed can come from different tracks. Coaster_Tracks holds each track's own
	row. This module answers the two questions a surface asks of it: which track
	does a figure belong to, and how far does the other track differ.

	Coaster_Tracks is written by Module:Infobox/coaster multitrack only, and only
	when two or more track sections show. A coaster with identical tracks uses
	the ordinary infobox with |tracks=, and has no rows: its figures are the
	same on every track.

	Render-free. Never raises: a failed read costs a row its track label, never
	the page.

	See design-system/DR-004-scoped-aggregates.md §11, DR-010 §12.25.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

local CoasterTracks = {}

local TABLE = 'Coaster_Tracks'

--- The numeric columns, as Roller_Coasters names them. Duration is text and
--- Units is the page's, so neither is compared.
local NUMERIC = {
	'Height', 'Height_Metric', 'Diff_Elevation', 'Diff_Elevation_Metric',
	'Tallest_Drop', 'Tallest_Drop_Metric', 'Track_Length', 'Track_Length_Metric',
	'Speed', 'Speed_Metric', 'Track_Inversions', 'Rider_Inversions',
	'Angle', 'Bank_Angle', 'GForce',
}

--- The infobox stops at four track sections.
local MAX_TRACKS = 4

--- Pages per query: a ranking page over-fetches to about 200 rows.
local CHUNK = 200

--- Every track of each page that has two or more, in the page's numbering.
--- @param pages string[]  page names (_pageName); repeats and blanks are fine
--- @return table<string, table[]>  page -> `{ { index, name, Height, … }, … }`;
---		   a page with no tracks is absent
function CoasterTracks.forPages(pages)
	checkType('Module:CoasterTracks.forPages', 1, pages, 'table')

	local wanted, seen = {}, {}
	for _, page in ipairs(pages) do
		if type(page) == 'string' and page ~= '' and not seen[page] then
			seen[page] = true
			table.insert(wanted, page)
		end
	end

	local out = {}
	local fields = '_pageName=Page,Ordering,Name,' .. table.concat(NUMERIC, ',')
	for first = 1, #wanted, CHUNK do
		local chunk = {}
		for i = first, math.min(first + CHUNK - 1, #wanted) do table.insert(chunk, wanted[i]) end
		local ok, rows = pcall(cargo.query, TABLE, fields, {
			where = '_pageNamespace = 0 AND _pageName IN (' .. cargoUtils.quoteList(chunk) .. ')',
			orderBy = '_pageName, Ordering',
			limit = tostring(#chunk * MAX_TRACKS),
		})
		if ok and type(rows) == 'table' then
			for _, row in ipairs(rows) do
				local index = tonumber(row.Ordering)
				if row.Page and index then
					local track = { index = index, name = (row.Name ~= '' and row.Name) or nil }
					for _, column in ipairs(NUMERIC) do track[column] = tonumber(row[column]) end
					out[row.Page] = out[row.Page] or {}
					table.insert(out[row.Page], track)
				end
			end
		end
	end

	-- A page the infobox wrote one row for is not a multitrack answer.
	for page, tracks in pairs(out) do
		if #tracks < 2 then
			out[page] = nil
		else
			table.sort(tracks, function(a, b) return a.index < b.index end)
		end
	end
	return out
end

--- A track's figure in `column`. A list of columns takes the first one the
--- track records, as Records' rider-counted inversions fall back to the track
--- count.
--- @param track table
--- @param column string|string[]
--- @return number|nil
local function valueOf(track, column)
	if type(column) == 'table' then
		for _, c in ipairs(column) do
			if track[c] ~= nil then return track[c] end
		end
		return nil
	end
	return track[column]
end

local function same(a, b)
	return math.abs(a - b) <= 1e-6 * math.max(1, math.abs(a), math.abs(b))
end

--- The one track whose figure is `value`, or nil when none or several are:
--- a figure two tracks share belongs to the coaster, not a side.
--- @param tracks table[]|nil  one page's tracks, from forPages
--- @param column string|string[]
--- @param value number|nil
--- @return table|nil
function CoasterTracks.holder(tracks, column, value)
	if not tracks or #tracks < 2 or type(value) ~= 'number' then return nil end
	local found
	for _, track in ipairs(tracks) do
		local v = valueOf(track, column)
		if v ~= nil and same(v, value) then
			if found then return nil end
			found = track
		end
	end
	return found
end

--- The smallest figure in `column` across the tracks, when at least two record
--- one and they differ; nil otherwise. With the largest (the coaster's own
--- column), it makes the range a row shows.
--- @param tracks table[]|nil
--- @param column string
--- @return number|nil
function CoasterTracks.lowest(tracks, column)
	if not tracks then return nil end
	local low, high, n = nil, nil, 0
	for _, track in ipairs(tracks) do
		local v = valueOf(track, column)
		if v ~= nil then
			n = n + 1
			if low == nil or v < low then low = v end
			if high == nil or v > high then high = v end
		end
	end
	if n < 2 or same(low, high) then return nil end
	return low
end

--- What to call a track: its name, "Fear track", or its number, "Track 2".
--- A name the article gives that already says "track" is left as it is.
--- @param track table
--- @return string
function CoasterTracks.label(track)
	local name = track.name and cargoUtils.cleanName(track.name)
	if name and name ~= '' then
		if mw.ustring.lower(name):find('track', 1, true) then return name end
		return name .. ' track'
	end
	return 'Track ' .. tostring(track.index)
end

return CoasterTracks
