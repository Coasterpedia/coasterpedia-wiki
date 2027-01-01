-- Loads Module:StatisticsPage and everything under it straight from Modules/,
-- with Cargo answered from fixtures.lua.

require('env')
for _, f in ipairs({ 'gsub', 'find', 'match', 'sub', 'gmatch' }) do
	mw.ustring[f] = mw.ustring[f] or string[f]
end
mw.loadData = function(name) return require(name) end
local here = '../'
for name, file in pairs{
	['Module:Scope'] = 'Scope.lua', ['Module:CargoUtils'] = 'CargoUtils.lua',
	['Module:SchemaState'] = 'SchemaState.lua', ['Module:FuzzyDate'] = 'FuzzyDate.lua',
	['Module:Travelling'] = 'Travelling.lua', ['Module:ProductSchema'] = 'ProductSchema.lua',
	['Module:Records'] = 'Records.lua', ['Module:Status'] = 'Status.lua',
	['Module:RankingsFormat'] = 'RankingsFormat.lua', ['Module:Milestones'] = 'Milestones.lua',
	['Module:Provenance'] = 'Provenance.lua', ['Module:YearInReview'] = 'YearInReview.lua',
	['Module:Share'] = 'Share.lua', ['Module:TimeSeries'] = 'TimeSeries.lua',
	['Module:Counts'] = 'Counts.lua', ['Module:ValueTally'] = 'ValueTally.lua',
	['Module:LinkTally'] = 'LinkTally.lua', ['Module:ManufacturerTally'] = 'ManufacturerTally.lua',
	['Module:Details'] = 'Details.lua', ['Module:LeadImage'] = 'LeadImage.lua',
	['Module:CoasterTracks'] = 'CoasterTracks.lua', ['Module:Continents'] = 'Continents.lua',
	['Module:Segmented'] = 'Segmented.lua', ['Module:Infobox/values'] = 'Infobox/values.lua',
	['Module:StatisticsPage'] = 'StatisticsPage.lua',
} do package.preload[name] = function() return dofile(here .. file) end end

local answers = dofile('fixtures.lua')

--- Every query asked, and those with no fixture, as `table|field`.
_G.ASKED, _G.MISSING = {}, {}
_G.CARGO_DRIVER = function(tables, fields, args)
	local key = tables .. '|' .. fields:match('^[^=]+')
	table.insert(_G.ASKED, { key = key, tables = tables, fields = fields, args = args or {} })
	if not answers[key] then _G.MISSING[key] = true end
	return answers[key] or {}
end

-- As MediaWiki builds it: encoded, so a link's URL never holds a space.
local function encode(s)
	return (tostring(s):gsub('[^%w%-_%.%*]', function(c) return c == ' ' and '+' or ('%%%02X'):format(c:byte()) end))
end
mw.uri.fullUrl = function(page, query)
	local keys, parts = {}, {}
	for k in pairs(query or {}) do table.insert(keys, k) end
	table.sort(keys)
	for _, k in ipairs(keys) do table.insert(parts, k .. '=' .. encode(query[k])) end
	return 'https://coasterpedia.net/wiki/' .. page .. (#parts > 0 and ('?' .. table.concat(parts, '&')) or '')
end

-- action=query&meta=siteinfo&siprop=statistics, 20 December 2026.
mw.site = { stats = { pages = 89012, articles = 28390, files = 37111, edits = 567922, activeUsers = 71 } }

return require('Module:StatisticsPage')
