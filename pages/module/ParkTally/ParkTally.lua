--[[
	Module:ParkTally

	The parks in a scope, ranked by how much they hold.

	Answers "which parks should a country page feature" without anybody curating
	a list: rank by total attractions, which is both automatic across 124
	countries and the number the reader came for. It also settles the waterpark
	problem on its own -- a row reading "17 water slides" and one reading "13
	roller coasters" are legible as different kinds of place without a park-type
	field, which Amusement_Parks does not have.

	Render-free, per the Module:ParkRoster contract. The grouping is
	Module:LinkTally; what is here is the part that is about parks.

	Counts the CURRENT Park field only, so give the scope a status. With the
	operating statuses it counts what is at the park now. Without a status it
	counts everything whose last park was this one: closed rides, but not those
	that moved away. That set means nothing. "Ever here" needs the past stints
	as well, as Module:Navplate/Park and Module:ParkRoster read them, and
	belongs here as an option once a counting surface asks for it.

	See design-system/DR-004-scoped-aggregates.md §4.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local LinkTally = require('Module:LinkTally')

local ParkTally = {}

local NAME_LIMIT = 60

--- Fill in `display` and `status` from each park's own article.
---
--- One query for the whole set, run after the limit so its cost is bounded by
--- what is shown rather than by the size of the scope. A park with no
--- Amusement_Parks row -- a redlink, or an article without the infobox -- keeps
--- its page title rather than vanishing from its own country.
local function enrich(rows)
	for _, row in ipairs(rows) do row.display = row.target end
	if #rows == 0 then return end

	local pages = {}
	for _, row in ipairs(rows) do table.insert(pages, row.target) end

	local found = cargo.query('Amusement_Parks',
		'_pageName=Page, Name=Name, Status=Status, Image=Image', {
		where = '_pageName IN (' .. cargoUtils.quoteList(pages) .. ')',
		limit = tostring(#pages),
	})

	local named, states, shots = {}, {}, {}
	for _, row in ipairs(found) do
		if row.Name and row.Name ~= '' then named[row.Page] = row.Name end
		if row.Status and row.Status ~= '' then states[row.Page] = row.Status end
		if row.Image and row.Image ~= '' then shots[row.Page] = row.Image end
	end

	for _, row in ipairs(rows) do
		row.display = named[row.target] or row.target
		row.status = states[row.target]
		row.image = shots[row.target]
	end
end

--- @param scope table	a Module:Scope instance
--- @param opts table|nil  `{ limit = 8 }` rows after merging; `{ names = false }`
---		   skips enrichment and the query it costs.
--- @return table[]	 `{ target, display, status, total, counts = { coaster,
---			ride, slide } }`, ordered by total descending then target ascending.
function ParkTally.forScope(scope, opts)
	checkType('Module:ParkTally.forScope', 1, scope, 'table')
	checkType('Module:ParkTally.forScope', 2, opts, 'table', true)
	opts = opts or {}

	-- Attractions only: Amusement_Parks has no Park column, and a park is not
	-- one of the things standing in it.
	local out = LinkTally.forScope(scope, 'Park', { limit = opts.limit })

	if opts.names ~= false and #out <= NAME_LIMIT then
		enrich(out)
	else
		for _, row in ipairs(out) do row.display = row.target end
	end

	return out
end

return ParkTally
