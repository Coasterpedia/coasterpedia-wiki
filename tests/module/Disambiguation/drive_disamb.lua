-- Offline driver for Module:Disambiguation page's name-history reads.
-- Modules/, resolved from this file so the driver runs from any directory.
local ROOT = ((debug.getinfo(1, 'S').source:gsub('^@', '')
	:match('^(.*)/[^/]*$')) or '.') .. '/..'
local boot = assert(loadfile(ROOT .. '/ImageSubjects-harness/bootstrap.lua'))()

package.preload['Module:CargoUtils'] = function()
	return assert(loadfile(ROOT .. '/CargoUtils.lua'))()
end
-- Stub: Module:List needs TableTools, and only bulleted() matters here.
package.preload['Module:List'] = function()
	return { bulleted = function(items)
		if #items == 0 then return '' end
		local out = {}
		for _, it in ipairs(items) do out[#out+1] = '\n* ' .. it end
		return table.concat(out) .. '\n'
	end }
end

-- The bootstrap's mw.html has no :newline(); this module uses it.
do
	local mt = getmetatable(mw.html.create('div'))
	mt.newline = function(self) return self:wikitext('\n') end
end

boot.setCurrentTitle('Bizarro')

local function row(t)
	local defaults = {
		CurrentPark = '', CurrentOwner = '', CurrentLocation = '',
		PastName = '', PastPark = '', PastOwner = '', PastLocation = '',
	}
	for k, v in pairs(defaults) do if t[k] == nil then t[k] = v end end
	return t
end

-- Exact-name history rows, by attraction table.
local exactRows = {
	Roller_Coasters = {
		row{ -- renamed at its current park: the Medusa case, verified live
			FormerName = 'Bizarro', LocationOrdering = '0', CurrentName = 'Medusa',
			PageTitle = 'Medusa (Six Flags Great Adventure)',
			CurrentPark = '[[Six Flags Great Adventure]]', CurrentLocation = 'Jackson',
		},
		row{ -- an earlier name at a past location: park context comes from there
			FormerName = 'Bizarro', LocationOrdering = '2', CurrentName = 'Sea Serpent',
			PageTitle = 'Sea Serpent (Fun Spot America Atlanta)',
			CurrentPark = '[[Fun Spot America Atlanta]]', CurrentLocation = 'Atlanta',
			PastName = 'Python Pit', PastPark = '[[Jeepers! (Concord)|Jeepers!]] (Concord)',
			PastLocation = 'Concord',
		},
		row{ -- travelling, spelled the British way: the showman carries the entry
			FormerName = 'Bizarro', LocationOrdering = '0', CurrentName = 'Big Wheel',
			PageTitle = 'Big Wheel', CurrentOwner = '[[Some Showman]]',
			CurrentLocation = 'Travelling',
		},
		row{ -- and the American way, as stored on the live travelling rides
			FormerName = 'Bizarro', LocationOrdering = '0', CurrentName = 'Starship Exodus',
			PageTitle = 'Starship Exodus', CurrentPark = '[[Gillette Shows]]',
			CurrentLocation = 'Traveling',
		},
		row{ -- a regional qualifier still starts with "travel" (DR-006 rule 1)
			FormerName = 'Bizarro', LocationOrdering = '0', CurrentName = 'Waltzer',
			PageTitle = 'Waltzer (Smith)', CurrentPark = '[[John Smith]]',
			CurrentLocation = 'Travelling UK',
		},
		row{ -- A -> B -> A at one location: dropped, it is listed under A already
			FormerName = 'Bizarro', LocationOrdering = '0', CurrentName = 'Bizarro',
			PageTitle = 'Bizarro (Six Flags New England)',
			CurrentPark = '[[Six Flags New England]]', CurrentLocation = 'Agawam',
		},
	},
	Rides = {},
	Water_Slides = {
		row{ FormerName = 'The Bizarro', LocationOrdering = '0', CurrentName = 'Kamikaze',
			PageTitle = 'Kamikaze (Aqualand)', CurrentPark = '[[Aqualand]]',
			CurrentLocation = 'Fréjus' },
	},
}

local startsWithRows = {
	Roller_Coasters = {
		row{ FormerName = 'Bizarro Blast', LocationOrdering = '0', CurrentName = 'Gotham Gauntlet',
			PageTitle = 'Gotham Gauntlet', CurrentPark = '[[Six Flags America]]',
			CurrentLocation = 'Bowie' },
	},
	Rides = {}, Water_Slides = {},
}

local containsRows = {
	Roller_Coasters = {}, Water_Slides = {},
	Rides = {
		row{ FormerName = 'Return of Bizarro', LocationOrdering = '1', CurrentName = 'Twister',
			PageTitle = 'Twister (Fantasy Island)', CurrentPark = '[[Fantasy Island]]',
			CurrentLocation = 'Ingoldmells', PastName = 'Orbiter',
			PastPark = '[[Pleasure Beach]]', PastLocation = 'Blackpool' },
	},
}

-- Park name history, by section family.
local parkRows = {
	exact = {
		{ FormerName = 'Bizarro', CurrentName = 'Camelot Theme Park',
			PageTitle = 'Camelot Theme Park', Country = 'UK' },
		{ -- taken up again later: already listed under the name it goes by now
			FormerName = 'Bizarro', CurrentName = 'Bizarro',
			PageTitle = 'Bizarro (park)', Country = 'USA' },
		{ -- no country recorded: the entry drops "in <country>" rather than erroring
			FormerName = 'Bizarro', CurrentName = 'Wonderland',
			PageTitle = 'Wonderland (Kabul)', Country = '' },
	},
	startsWith = {
		{ FormerName = 'Bizarro Gardens', CurrentName = 'Elysium Park',
			PageTitle = 'Elysium Park', Country = 'Greece' },
	},
	contains = {
		{ FormerName = 'Parc Bizarro', CurrentName = 'Parc Astérix',
			PageTitle = 'Parc Astérix', Country = 'France' },
	},
}

local calls = {}
boot.cargo.setResponder(function(tables, fields, args)
	table.insert(calls, { tables = tables, fields = fields, args = args })
	local attractionTable = tables:match('^History,%s*([%w_]+)')
	if not attractionTable then return {} end
	local where = args.where
	local family = 'exact'
	if where:find('NOT LIKE', 1, true) then family = 'contains'
	elseif where:find('LIKE', 1, true) then family = 'startsWith' end
	if attractionTable == 'Amusement_Parks' then return parkRows[family] end
	local byFamily = { exact = exactRows, startsWith = startsWithRows, contains = containsRows }
	return byFamily[family][attractionTable] or {}
end)

local p = assert(loadfile(ROOT .. '/Disambiguation page.lua'))()
local out = tostring(p.disamb({ args = {},
	expandTemplate = function(_, t) return '{{' .. t.title .. '}}' end }))

print(out)

local historyCalls = 0
for _, c in ipairs(calls) do
	if c.tables:find('^History,') then historyCalls = historyCalls + 1 end
end

local failed = false
local function ok(cond, msg)
	print((cond and 'PASS  ' or 'FAIL  ') .. msg)
	if not cond then failed = true end
end

ok(out:find("''%[%[Medusa %(Six Flags Great Adventure%)|Bizarro%]%]'' at %[%[Six Flags Great Adventure%]%], now ''Medusa''"),
	'current-location rename uses the current park and says what it is now')
ok(out:find("|Bizarro%]%]'' at %[%[Jeepers! %(Concord%)|Jeepers!%]%] %(Concord%), now ''Sea Serpent''"),
	'past-location rename takes that location\'s park, not the current one')
ok(out:find("|Bizarro%]%]'', owned by %[%[Some Showman%]%], now ''Big Wheel''"),
	'"Travelling" is owned by, not at')
ok(out:find("|Bizarro%]%]'', owned by %[%[Gillette Shows%]%], now ''Starship Exodus''"),
	'"Traveling" -- the US spelling -- is owned by too')
ok(out:find("|Bizarro%]%]'', owned by %[%[John Smith%]%], now ''Waltzer''"),
	'"Travelling UK" starts with "travel", so it is owned by too (DR-006 rule 1)')
ok(not out:find('Bizarro %(Six Flags New England%)'),
	'a name reused at the same location is dropped as a duplicate')
ok(out:find("water slides formerly named ''Bizarro''"),
	'water slides get a formerly-named list too')
ok(out:find("|The Bizarro%]%]'' at %[%[Aqualand%]%], now ''Kamikaze''"),
	'the "The X" variant is matched')
ok(out:find("The following attractions start with ''Bizarro'':\n%* ''%[%[Gotham Gauntlet|Bizarro Blast%]%]'' at %[%[Six Flags America%]%], now ''Gotham Gauntlet''"),
	'a former name starting with the title reaches the see also list')
ok(out:find("contain the phrase ''Bizarro'':\n%* ''%[%[Twister %(Fantasy Island%)|Return of Bizarro%]%]'' at %[%[Pleasure Beach%]%], now ''Twister''"),
	'a former name containing the title reaches the contains list, with its past park')

ok(out:find("amusement parks formerly named ''Bizarro'':\n%* ''%[%[Camelot Theme Park|Bizarro%]%]'' in UK, now ''Camelot Theme Park''"),
	'a park renamed away from the title is listed, with its country and current name')
ok(not out:find('Bizarro %(park%)'),
	'a park name taken up again is dropped as a duplicate')
ok(out:find("''%[%[Wonderland %(Kabul%)|Bizarro%]%]'', now ''Wonderland''"),
	'a park with no country recorded still renders')
ok(out:find("amusement parks start with ''Bizarro'':\n%* ''%[%[Elysium Park|Bizarro Gardens%]%]'' in Greece, now ''Elysium Park''"),
	'a former park name starting with the title reaches the see also list')
ok(out:find("amusement parks contain the phrase ''Bizarro'':\n%* ''%[%[Parc Astérix|Parc Bizarro%]%]'' in France, now ''Parc Astérix''"),
	'a former park name containing the title reaches the contains list')

local slideCall
for _, c in ipairs(calls) do
	if c.tables:find('^History, Water_Slides') then slideCall = c end
end
ok(slideCall ~= nil and not slideCall.fields:find('Water_Slides.Owner'),
	'Water_Slides is queried without an Owner column')
ok(historyCalls == 12,
	'four name-history reads per section family -- three attraction tables plus parks (got '
		.. historyCalls .. ')')

-- A title with ’ finds a name typed with ', and the other way round.
calls = {}
boot.setCurrentTitle('Poseidon’s Revenge')
p.disamb({ args = {}, expandTemplate = function(_, t) return '{{' .. t.title .. '}}' end })
local everyCallBoth, slideExact = true, nil
for _, c in ipairs(calls) do
	local where = c.args.where or ''
	if not (where:find("Poseidon's", 1, true) and where:find('Poseidon’s', 1, true)) then
		everyCallBoth = false
	end
	if c.tables == 'Water_Slides' and not where:find('LIKE', 1, true) and slideExact == nil then
		slideExact = where
	end
end
ok(everyCallBoth, 'every query matches the name with either apostrophe')
ok(slideExact ~= nil and slideExact:find(
	'(Name="Poseidon\'s Revenge" OR Name="The Poseidon\'s Revenge" OR Name="Poseidon’s Revenge" OR Name="The Poseidon’s Revenge")', 1, true),
	'an exact match lists both forms, each with its "The" variant')
local before = #calls
calls = {}
boot.setCurrentTitle('Bizarro')
p.disamb({ args = {}, expandTemplate = function(_, t) return '{{' .. t.title .. '}}' end })
local anyCurly = false
for _, c in ipairs(calls) do
	if (c.args.where or ''):find('’', 1, true) then anyCurly = true end
end
ok(not anyCurly and #calls == before, 'a name with no apostrophe runs the same queries as before')

-- Every status lands in exactly one list. The responder evaluates the Status part
-- of the WHERE, so a status the module forgets drops out here as it would live.
local STATUSES = { 'operating', 'standing but not operating', 'under construction',
	'under refurbishment', 'in storage', 'planned', 'cancelled', 'defunct', 'unknown', false }
local FORMER = { defunct = true, unknown = true }
local function statusMatches(where, status)
	local expr = where:match('AND (%(Status.*)$')
	if not expr then return false end
	-- NULL matches neither = nor <>, only IS NULL.
	expr = expr:gsub('Status IS NULL', tostring(status == false))
	expr = expr:gsub('Status%s*<>%s*"([^"]*)"', function(v)
		return tostring(status ~= false and status ~= v)
	end)
	expr = expr:gsub('Status%s*=%s*"([^"]*)"', function(v) return tostring(status == v) end)
	expr = expr:gsub('OR', 'or'):gsub('AND', 'and')
	return assert(load('return ' .. expr))()
end
for _, tableName in ipairs{ 'Roller_Coasters', 'Rides', 'Water_Slides', 'Amusement_Parks' } do
	boot.cargo.setResponder(function(tables, _, args)
		local rows = {}
		if tables ~= tableName or args.where:find('LIKE', 1, true) then return rows end
		for _, status in ipairs(STATUSES) do
			if statusMatches(args.where, status) then
				rows[#rows + 1] = { Name = 'Bizarro', _pageTitle = 'Bizarro (' .. (status or 'blank') .. ')',
					Park = '[[Some Park]]', Country = 'UK' }
			end
		end
		return rows
	end)
	local text = tostring(p.disamb({ args = {}, expandTemplate = function() return '' end }))
	local split = text:find('formerly named', 1, true) or #text
	for _, status in ipairs(STATUSES) do
		local label = status or 'blank'
		local _, count = text:gsub('%[%[Bizarro %(' .. label .. '%)|', '')
		local at = text:find('[[Bizarro (' .. label .. ')|', 1, true)
		ok(count == 1 and (at > split) == (FORMER[status] == true),
			tableName .. ': ' .. label .. ' is listed once, as ' .. (FORMER[status] and 'former' or 'current'))
	end
end

os.exit(failed and 1 or 0)
