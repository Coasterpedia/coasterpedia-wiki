-- Renders a real year page offline, from Cargo answers cached in live-cache.lua.
--
--   lua5.4 live.lua 2023 rides
--
-- A query with no cached answer is printed as `MISSING <json>`, to be run
-- through the MediaWiki MCP server's cargo-query and added with
-- live-add.py. Once nothing is missing, the page's text lines are printed
-- and the rendered body is written to live-out.html.

require('env')
local here = '../'
for name, file in pairs{
	['Module:Scope'] = 'Scope.lua', ['Module:CargoUtils'] = 'CargoUtils.lua',
	['Module:Travelling'] = 'Travelling.lua', ['Module:ProductSchema'] = 'ProductSchema.lua',
	['Module:Records'] = 'Records.lua', ['Module:Status'] = 'Status.lua',
	['Module:RankingsFormat'] = 'RankingsFormat.lua', ['Module:Milestones'] = 'Milestones.lua',
	['Module:Provenance'] = 'Provenance.lua', ['Module:YearInReview'] = 'YearInReview.lua',
	['Module:Infobox/values'] = 'Infobox/values.lua', ['Module:Details'] = 'Details.lua',
} do package.preload[name] = function() return dofile(here .. file) end end

local ok, cache = pcall(dofile, 'live-cache.lua')
if not ok then cache = {} end
local pools = dofile('live-pools.lua')

local function key(tables, fields, args)
	args = args or {}
	return table.concat({ tables, fields, args.where or '', args.join or '', args.groupBy or '',
		args.orderBy or '', tostring(args.limit or '') }, '\1')
end

local function json(s)
	return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
end

local missing = 0
_G.CARGO_DRIVER = function(tables, fields, args)
	args = args or {}
	local k = key(tables, fields, args)
	if cache[k] then return cache[k] end
	-- Lookups answered from a pooled query, filtered here exactly as the
	-- IN list would filter it: stints of the year's pages, the year's parks
	-- (only a park opened that year can share a ride's opening date), and the
	-- rename lookups by page ID.
	local where = args.where or ''
	if tables == 'Roller_Coaster_Past_Locations' then
		local out = {}
		for _, r in ipairs(pools.stints) do
			local quoted = "'" .. r.Page:gsub("'", "\\'") .. "'"
			if where:find(quoted, 1, true) then table.insert(out, r) end
		end
		return out
	end
	if tables == 'Amusement_Parks' and fields:find('^_pageTitle=PageTitle,Opened=SortDate') then
		local out = {}
		for _, r in ipairs(pools.parks) do
			if where:find("'" .. r.PageTitle:gsub("'", "\\'") .. "'", 1, true) then table.insert(out, r) end
		end
		return out
	end
	if tables == 'History' and where:find('Position = 2', 1, true) then return pools.historyBefore end
	if tables == 'Rides' and fields:find('^_pageID=ID') then return pools.renamedRides end
	missing = missing + 1
	print('MISSING {' .. table.concat({
		'"tables":' .. json(tables), '"fields":' .. json(fields),
		'"where":' .. json(args.where or ''), '"joinOn":' .. json(args.join or ''),
		'"groupBy":' .. json(args.groupBy or ''), '"orderBy":' .. json(args.orderBy or ''),
		'"limit":' .. json(args.limit or ''),
	}, ',') .. '}')
	return {}
end

_G.TITLE_EXISTS = function() return true end

-- Photos resolve without asking Cargo: an Image= is taken as its file.
package.preload['Module:LeadImage'] = function()
	return { forRows = function(rows)
		local out = {}
		for _, r in ipairs(rows) do
			if r.image and r.image ~= '' then out[r.page] = 'File:' .. r.image:gsub('^File:', '') end
		end
		return out
	end }
end

local YIR = require('Module:YearInReview')
local year, typeKey = tonumber(arg[1] or '2023'), arg[2] or 'rides'
local m = YIR.model(year, typeKey)
local html = YIR.render(m)
if missing > 0 then
	print(missing .. ' queries missing')
	os.exit(2)
end

local c = m.counts
print(('opened %d (parks %d, travelling %d, alone %d) moved %d (park %d, road %d) closed %d renames %d')
	:format(c.opened, c.atParks, c.travelling, c.alone, c.moved, c.movedToPark, c.movedOnRoad,
		c.closed, #m.renames))
local f = io.open('live-out.html', 'w')
f:write(html)
f:close()

local picks = {}
for _, item in ipairs(m.strip) do table.insert(picks, item.page .. ' (' .. item.date .. ')') end
print('strip: ' .. table.concat(picks, '; '))
print('photographed ' .. #m.photographed .. ', rest ' .. #m.stripRest)
local months = {}
for i = 1, 12 do months[i] = m.months[i] end
print('months ' .. table.concat(months, ' ') .. ' | year only ' .. m.yearOnly)
