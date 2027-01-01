-- Records.standing and the infobox's record-badge policy, against a mocked
-- Cargo. Loads the edited modules from Modules/, not this folder's copies.
--
--   cd Modules/RankingsRegistry-harness && lua5.4 drive_standing.lua
require('env')

local calls, answer = {}, nil
mw.text = { trim = function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end }
mw.ustring = { lower = string.lower }
mw.ext = { cargo = { query = function(tables, fields, args)
	table.insert(calls, { tables = tables, fields = fields, args = args })
	return answer(tables, fields, args) or {}
end } }
mw.language = { getContentLanguage = function() return { formatNum = function(_, n) return tostring(n) end, lc = function(_, s) return s:lower() end, ucfirst = function(_, s) return (s:gsub("^%l", string.upper)) end } end }
mw.logObject = function() end
local currentTitle = { namespace = 0, nsText = '', prefixedText = 'Jurassic World VelociCoaster' }
mw.title.getCurrentTitle = function() return currentTitle end

local function from(name, file)
	package.preload['Module:' .. name] = function() return dofile('../' .. (file or name) .. '.lua') end
end
for _, m in ipairs{ 'Records', 'Scope', 'Status', 'CargoUtils', 'Continents', 'Travelling', 'ProductSchema',
		'SchemaState', 'FuzzyDate', 'CoasterTracks', 'RankingsRegistry' } do from(m) end
from('Country handler')
from('Infobox/tiered', 'Infobox/tiered')
package.preload['Module:Arguments'] = function() return { getArgs = function() return {} end } end
package.preload['Module:Badge'] = function() return { render = function(p)
	return '[[' .. p.link .. '|BADGE:' .. p.text .. ']]'
end } end

local pass, fail = 0, 0
local function ok(c, w) if c then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. w) end end

local STATUSES = { { Value = 'operating' }, { Value = 'closed' }, { Value = 'under construction' }, { Value = 'cancelled' } }
local OWN = { Country = 'USA', State = 'Florida', v1 = '47.243998488192', v2 = '112.65411485248', v3 = '1912',
	Category1 = 'Launched', Category2 = '' }
local GROUPS = {
	{ Country = 'USA', State = 'Florida', pool1 = '40', above1 = '3', pool2 = '42', above2 = '4', pool3 = '41', above3 = '0' },
	{ Country = '[[USA]]', State = 'Ohio', pool1 = '30', above1 = '9', pool2 = '30', above2 = '9', pool3 = '30', above3 = '1' },
	{ Country = 'Canada', State = '', pool1 = '43', above1 = '2', pool2 = '40', above2 = '1', pool3 = '40', above3 = '0' },
	{ Country = 'UK', State = '', pool1 = '200', above1 = '20', pool2 = '200', above2 = '10', pool3 = '200', above3 = '3' },
}
answer = function(tables, fields, args)
	if fields == 'Status=Value' then return STATUSES end
	if args.groupBy == 'Country, State' then return GROUPS end
	if args.where:find('_pageName = ', 1, true) then return { OWN } end
end

local Records = require('Module:Records')
local Scope = require('Module:Scope')
local scope = Scope.new{ propulsion = 'roller' }

-------------------------------------------------------------- Records.standing
local s = Records.standing(scope, { table = 'Roller_Coasters', page = 'Jurassic World VelociCoaster',
	measures = { 'height', 'speed', 'opened' } })
ok(s ~= nil, 'standing returned')
ok(s.country == 'USA' and s.state == 'Florida' and s.continent == 'north-america', 'places of the page')
local h = s.measures.height
ok(h.world.pool == 313 and h.world.rank == 35, 'height world: pool 313 rank 35, got '
	.. h.world.pool .. '/' .. h.world.rank)
ok(h.continent.pool == 113 and h.continent.rank == 15, 'height continent sums USA (both spellings) + Canada')
ok(h.country.pool == 70 and h.country.rank == 13, '[[USA]] and USA are one country')
ok(h.state.pool == 40 and h.state.rank == 4, 'height state rank 4 of 40')
ok(s.measures.speed.state.rank == 5, 'speed state rank 5')
ok(s.measures.opened and s.measures.opened.world.rank == 5 and s.measures.opened.state.rank == 1,
	'opened ranks oldest first: world 5th, state 1st')

local own, grouped = calls[#calls - 1], calls[#calls]
ok(own.args.where:find('_pageName = "Jurassic World VelociCoaster"', 1, true), 'own row by page name')
ok(own.args.where:find('Class = "roller"', 1, true), 'own row inside the baseline scope')
ok(own.args.where:find('Status IN ("operating")', 1, true), 'own row must be operating')
ok(own.fields:find('Category1 = Category1', 1, true), 'own row fetches the exclusion columns')
ok(grouped.fields:find('SUM(Height_Metric >= 47.25 AND', 1, true), 'height threshold is half a printed step up')
ok(grouped.fields:find('SUM(Speed_Metric >= 112.75)', 1, true), 'speed has no exclusion arm')
ok(grouped.fields:find(' <= 1911.95) = above3', 1, true), 'a year is ahead only when it prints older')
ok(own.fields:find('YEAR(', 1, true), 'own row reads the year the page orders by')
ok(grouped.fields:find('NOT LIKE "%Shuttle%"', 1, true), 'height carries the shuttle exclusion')
ok(not grouped.args.where:find('_pageName =', 1, true), 'grouped query is the whole set')
ok(grouped.args.orderBy == 'Country, State', 'grouped query orders by its groups')

-- A shuttle's height has no standing; its speed still does.
OWN.Category2 = 'Shuttle'
s = Records.standing(scope, { table = 'Roller_Coasters', page = 'X', measures = { 'height', 'speed' } })
ok(s.measures.height == nil and s.measures.speed ~= nil, 'shuttle loses height, keeps speed')
ok(not calls[#calls].fields:find('Height_Metric', 1, true), 'no height columns asked for a shuttle')
OWN.Category2 = ''

-- Not in the set: no row back.
local saved = answer
answer = function(t, f, a) if a.where and a.where:find('_pageName', 1, true) then return {} end return saved(t, f, a) end
ok(Records.standing(scope, { table = 'Roller_Coasters', page = 'X', measures = { 'height' } }) == nil,
	'no own row, no standing')
answer = saved

-------------------------------------------------------------- badge policy
local T = require('Module:Infobox/tiered')
ok(T._badgeDepth(9) == 0 and T._badgeDepth(11) == 1 and T._badgeDepth(45) == 4
	and T._badgeDepth(80) == 8 and T._badgeDepth(2500) == 10, 'depth scales with pool, capped at 10')

local fake
package.loaded['Module:Records'] = { standing = function() return fake end }
local TIERS = { hero = {
	{ key = 'height', record = 'coaster-height' },
	{ key = 'speed', record = 'coaster-speed' },
	{ key = 'g-force', record = 'coaster-gforce' },
	{ key = 'inversions', record = 'coaster-inversions' },
	{ key = 'length', record = 'coaster-length' },
	{ key = 'opened' },
} }
fake = { country = 'USA', state = 'Florida', continent = 'north-america', measures = {
	-- world 3rd of 1727 beats 1st of 40 in the state
	height = { world = { rank = 3, pool = 1727 }, state = { rank = 1, pool = 40 } },
	-- 5th of 40 is past the state's depth of 4; 6th of 566 is inside the country's 10
	speed = { world = { rank = 52, pool = 1727 }, country = { rank = 6, pool = 566 }, state = { rank = 5, pool = 40 } },
	-- g-force has no continent pages, so the continent is skipped for the country
	gforce = { world = { rank = 40, pool = 900 }, continent = { rank = 1, pool = 300 }, country = { rank = 2, pool = 250 } },
	-- a state of nine has nothing worth naming, and 10th of 11 is not a badge
	inversions = { world = { rank = 500, pool = 1727 }, state = { rank = 1, pool = 9 } },
	length = { world = { rank = 500, pool = 1727 }, country = { rank = 10, pool = 11 } },
} }
local b = T._recordBadges(TIERS)
ok(b.height and b.height.place == 'World' and b.height.rank == 3 and b.height.link == 'Tallest roller coasters',
	'height: World #3, got ' .. tostring(b.height and b.height.place))
ok(b.speed and b.speed.place == 'US' and b.speed.rank == 6 and b.speed.link == 'United States',
	'speed: US #6, got ' .. tostring(b.speed and b.speed.place))
ok(b['g-force'] and b['g-force'].place == 'US' and b['g-force'].rank == 2, 'g-force skips the continent it has no page for, got '
	.. tostring(b['g-force'] and b['g-force'].place))
ok(b.inversions == nil, 'nine in the state is too few')
ok(b.length == nil, '10th of 11 is no badge')
ok(b.height.priority > b.speed.priority and b.speed.priority > 2000, 'records outrank percentiles, smaller share first')

fake.measures = { height = { continent = { rank = 2, pool = 600 } } }
b = T._recordBadges(TIERS)
ok(b.height.place == 'N. America' and b.height.rank == 2 and b.height.link == 'Tallest roller coasters (North America)',
	'continent badge: short label, regional page')

fake = { country = 'UK', continent = 'europe', measures = { height = { country = { rank = 1, pool = 200 } } } }
b = T._recordBadges(TIERS)
ok(b.height.place == 'UK' and b.height.link == 'United Kingdom', 'UK short form, full-name link')
fake = { country = 'Netherlands', continent = 'europe', measures = { height = { country = { rank = 1, pool = 40 } } } }
b = T._recordBadges(TIERS)
ok(b.height.place == 'Netherlands' and b.height.link == 'Netherlands', 'other countries drop the article')

fake = { country = 'USA', state = 'Georgia', continent = 'north-america', measures = { height = { state = { rank = 1, pool = 40 } } } }
b = T._recordBadges(TIERS)
ok(b.height.place == 'Georgia' and b.height.link == 'Georgia (state)', 'Georgia the state: its own page, not the country')

currentTitle.namespace = 2
ok(next(T._recordBadges(TIERS)) == nil, 'no badges outside articles')
currentTitle.namespace = 0

package.loaded['Module:Records'] = { standing = function() error('Cargo is down') end }
ok(next(T._recordBadges(TIERS)) == nil, 'a failed lookup gives no badges, not an error')

-------------------------------------------------------------- badge markup
local icons = {}
package.loaded['Module:Icon'] = { render = function(p) table.insert(icons, p); return '<i/>' end }
local badgeProps
package.loaded['Module:Badge'] = { render = function(p) badgeProps = p; return 'BADGE' end }
mw.html = { create = function(tag)
	local e = { classes = {}, text = '' }
	function e:addClass(c) table.insert(self.classes, c); return self end
	function e:wikitext(t) self.text = self.text .. t; return self end
	return setmetatable(e, { __tostring = function(self)
		return '<' .. tag .. ' class="' .. table.concat(self.classes, ' ') .. '">' .. self.text .. '</' .. tag .. '>'
	end })
end }
T._renderBadge({ rank = 1, place = 'Netherlands', link = 'Netherlands' })
ok(badgeProps.text == '<span class="infobox__record__rank"><i/>#1</span><span class="infobox__record__place">Netherlands</span>',
	'trophy and rank, then place: ' .. badgeProps.text)
ok(badgeProps.class == 'infobox__record--gold' and badgeProps.link == 'Netherlands', '#1 is gold and linked')
ok(badgeProps.icon == nil and icons[1].icon == 'TI-Trophy.svg' and icons[1].size == '13px'
	and icons[1].class == 't-badge__icon', 'trophy drawn in the rank line, not by Badge')
T._renderBadge({ rank = 2, place = 'World', link = 'X' })
ok(badgeProps.class == 'infobox__record--silver', '#2 is silver')
T._renderBadge({ rank = 3, place = 'World', link = 'X' })
ok(badgeProps.class == 'infobox__record--bronze', '#3 is bronze')
T._renderBadge({ rank = 4, place = 'World', link = 'X' })
ok(badgeProps.class == nil, '#4 has no medal')

print(string.format('%d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
