--[[
	Module:Infobox/tiered — primacy-zone (hero) composition.

	A render-only view over values already stored, validated and resolved by the
	ordinary Module:Infobox/typed field calls (read back from infobox._resolved).
	It adds no Cargo and no TemplateData and changes no stored value; it only
	re-presents what the field calls already produced, which makes tiering safely
	opt-in and fully reversible. It reads Cargo twice over: Coaster_Distribution
	for priority, and Module:Records.standing for record badges.

	The primacy zone is content-agnostic: selectHero receives already-typed
	candidate cells carrying a priority and does only the generic work (stable
	order, cap, render). Which fields become cells and how they are prioritised is
	a per-type FILL POLICY behind that boundary — currently the coaster magnitude
	scorer. Degrade floor: fewer than two promotable items produce no grid and the
	item stays in its original reference-grid place (an empty _heroShown is
	published so the /typed dedupe suppresses nothing).
]]

require('strict')

local p = {}

local function selectHero(candidates, cap, promotions)
	local ordered = {}
	for i = 1, #candidates do ordered[i] = { c = candidates[i], ord = i } end
	table.sort(ordered, function(a, b)
		local pa, pb = a.c.priority or 0, b.c.priority or 0
		if pa ~= pb then return pa > pb end
		return a.ord < b.ord
	end)
	local picked = {}
	for _, o in ipairs(ordered) do
		if #picked >= cap then break end
		picked[#picked + 1] = o.c
	end
	return picked
end
p._selectHero = selectHero

-- The sub-line's two halves, kept apart because only the first may ever be
-- rewritten by the UnitSelect gadget: the unit itself, and the words that
-- qualify it ('tall', 'long', 'inversions'). A cell takes the row's LONG unit
-- — "metres tall" reads as a caption where the inline item's "30.5 m" reads as
-- a figure — unless the declaration pins a heroUnit of its own, which is a
-- label ('drop', 'tracks') rather than a unit and is never converted.
local function sublineParts(r, cand)
	local unit = cand.heroUnit
	if unit == nil then unit = r.unitLong or r.unit end
	if unit == '' then unit = nil end
	local suffix = cand.suffix
	if suffix == '' then suffix = nil end
	return unit, suffix
end
p._sublineParts = sublineParts

-- The joined form. renderStat now does its own joining so it can tag the unit
-- half; this stays as the single-string view of the same two parts.
local function subline(r, cand)
	local unit, suffix = sublineParts(r, cand)
	local parts = {}
	if unit ~= nil then parts[#parts + 1] = unit end
	if suffix ~= nil then parts[#parts + 1] = suffix end
	return table.concat(parts, ' ')
end
p._subline = subline

local FOOT        = 90
local RAMP_MAX    = 1000
local ANCHOR_BASE = 1e6
local RECENCY_N   = 1

local function ramp(pct)
	if pct == nil or pct < FOOT then return 0 end
	return (pct - FOOT) / (100 - FOOT) * RAMP_MAX
end

local function currentYear() return tonumber(os.date('%Y')) end
p._currentYear = currentYear

local distCache
local distLoaded = false
local function loadDistribution()
	if distLoaded then return distCache end
	distLoaded = true
	distCache  = {}
	local ok, rows = pcall(function()
		return mw.ext.cargo.query('Coaster_Distribution', 'axis,direction,pct,value',
			{ limit = 5000, orderBy = 'axis,pct' })
	end)
	if not ok or type(rows) ~= 'table' then return distCache end
	for _, row in ipairs(rows) do
		local axis = row.axis
		if axis ~= nil and axis ~= '' then
			local e = distCache[axis]
			if e == nil then
				e = { direction = row.direction or 'up', points = {} }
				distCache[axis] = e
			end
			local v, pct = tonumber(row.value), tonumber(row.pct)
			if v ~= nil and pct ~= nil then e.points[#e.points + 1] = { value = v, pct = pct } end
		end
	end
	for _, e in pairs(distCache) do
		table.sort(e.points, function(a, b) return a.pct < b.pct end)
	end
	return distCache
end

p._resetDistribution = function() distLoaded = false; distCache = nil end

local function percentileOf(entry, value)
	if entry == nil or value == nil then return nil end
	local pts = entry.points
	local n = #pts
	if n == 0 then return nil end
	local up = entry.direction ~= 'down'
	local function meets(pv) if up then return value >= pv else return value <= pv end end
	if not meets(pts[1].value) then return nil end
	if meets(pts[n].value) then return pts[n].pct end
	for i = 1, n - 1 do
		if meets(pts[i].value) and not meets(pts[i + 1].value) then
			local lo, hi = pts[i], pts[i + 1]
			local span  = up and (hi.value - lo.value) or (lo.value - hi.value)
			local frac  = span ~= 0 and ((up and (value - lo.value) or (lo.value - value)) / span) or 0
			return lo.pct + frac * (hi.pct - lo.pct)
		end
	end
	return pts[1].pct
end
p._percentileOf = percentileOf

--------------------------------------------------------------------------------
-- Record badges
--------------------------------------------------------------------------------

-- A place is worth naming down to one rank in ten of what it holds, and never
-- past tenth: 10th of 11 is no distinction, and a place holding fewer than ten
-- has no rank worth naming. World and continent pages show at least ten, so a
-- badge there is always on the page it links to.
local BADGE_SHARE = 10
local BADGE_DEPTH = 10

-- Above every percentile ramp and pinned score, below an anchor: a record
-- always earns its stat a hero slot.
local RECORD_BASE = 2 * RAMP_MAX

-- Widest first, which is also the tie-break between two equal shares.
local PLACES = { 'world', 'continent', 'country', 'state' }

-- Short enough to keep a quarter-width cell's badge on one line. Anything else
-- uses its full name and wraps.
local SHORT_REGION = { ['north-america'] = 'N. America', ['south-america'] = 'S. America' }
local SHORT_COUNTRY = { USA = 'US', UK = 'UK', UAE = 'UAE' }

local function badgeDepth(pool)
	return math.min(BADGE_DEPTH, math.floor(pool / BADGE_SHARE))
end
p._badgeDepth = badgeDepth

-- What the badge says and where it goes, for one place. nil when that place has
-- nowhere to send the reader. The stat above already says what is measured, so
-- the badge names only the place, and the caller adds the rank: "World #3".
local function placeBadge(place, standing, recordKey, Registry)
	local words, link
	if place == 'world' then
		words, link = 'World', Registry.pageFor(recordKey)
	elseif place == 'continent' then
		local region = Registry.region(standing.continent)
		link = Registry.pageFor(recordKey, standing.continent)
		words = SHORT_REGION[standing.continent] or (region and region.label)
	elseif place == 'country' then
		local name = require('Module:Country handler').country(standing.country)
		link = (name:gsub('^the ', ''))
		words = SHORT_COUNTRY[standing.country] or link
	elseif place == 'state' then
		words, link = standing.state, require('Module:Country handler').statePage(standing.state)
	end
	if not words or not link then return nil end
	return words, link
end

-- The one badge each record-bearing stat earns, keyed by hero key:
-- `{ text, link, priority }`. Empty when nothing qualifies, the page is not an
-- article, or the lookup fails -- a badge is never worth a broken infobox.
--
-- Only a plain record (Registry source 'measure') is badged, ranked over its
-- table's baseline set, the same set its page ranks.
local function recordBadges(tiers)
	local title = mw.title.getCurrentTitle()
	if not title or title.namespace ~= 0 then return {} end

	local byMeasure, measures = {}, {}
	local Registry = require('Module:RankingsRegistry')
	local tableName
	for _, cand in ipairs(tiers.hero) do
		local record = cand.record and Registry.record(cand.record)
		if record and record.source == 'measure' then
			tableName = tableName or record.table
			if record.table == tableName then
				byMeasure[record.measure] = { cand = cand, record = record }
				measures[#measures + 1] = record.measure
			end
		end
	end
	if #measures == 0 then return {} end

	local ok, standing = pcall(function()
		local dimensions = {}
		for name, choice in pairs(Registry.baselineFor(tableName)) do
			local target, dimension, value = Registry.applyQualifier(name, choice)
			if target == 'scope' then dimensions[dimension] = value end
		end
		return require('Module:Records').standing(require('Module:Scope').new(dimensions), {
			table = tableName, page = title.prefixedText, measures = measures,
		})
	end)
	if not ok or not standing then return {} end

	local out = {}
	for measure, places in pairs(standing.measures) do
		local entry = byMeasure[measure]
		local key = entry.record.key
		local best
		for _, place in ipairs(PLACES) do
			local at = places[place]
			-- A ranking known to be short at its top cannot name a rank.
			local region = place ~= 'world' and standing.continent or nil
			if at and at.rank <= badgeDepth(at.pool)
					and not Registry.incompleteIn(key, region) then
				local share = at.rank / at.pool
				if not best or share < best.share then
					local words, link = placeBadge(place, standing, key, Registry)
					if words then
						best = { share = share, rank = at.rank, place = words, link = link }
					end
				end
			end
		end
		if best then
			out[entry.cand.key] = {
				rank = best.rank,
				place = best.place,
				link = best.link,
				priority = RECORD_BASE + (1 - best.share) * RAMP_MAX,
			}
		end
	end
	return out
end
p._recordBadges = recordBadges

-- The top three in any place wear a medal tint. The rank beside it says the
-- same thing in words, so the tint only draws the eye (decided 2026-10-31).
local MEDALS = { 'gold', 'silver', 'bronze' }

-- Trophy and rank, then the place, as two pieces the stylesheet can wrap apart:
-- one line when they fit, the place underneath when it would overflow a
-- quarter-width cell ("Netherlands"). The trophy is drawn here because
-- Module:Badge can only put an icon before all of its text. renderStat carries
-- Module:Icon's styles.
local function renderBadge(badge)
	local trophy = require('Module:Icon').render({
		icon  = 'TI-Trophy.svg',
		size  = '13px',
		mask  = true,
		class = 't-badge__icon',
	})
	local rank = mw.html.create('span'):addClass('infobox__record__rank')
		:wikitext(trophy .. '#' .. badge.rank)
	local place = mw.html.create('span'):addClass('infobox__record__place')
		:wikitext(badge.place)
	local medal = MEDALS[badge.rank]
	return require('Module:Badge').render({
		text  = tostring(rank) .. tostring(place),
		class = medal and ('infobox__record--' .. medal) or nil,
		link  = badge.link,
	})
end
p._renderBadge = renderBadge

-- Two optional knobs a candidate declaration may carry, both inert when absent:
--   minValue — promotion floor. The resolved canonical number must reach it or
--              the field is not a candidate at all (a one-track coaster has no
--              business spending a hero slot on "1 track").
--   score    — a pinned priority, for fields whose interest is categorical
--              rather than distributional and so have no Coaster_Distribution
--              axis to be ranked against.
-- A third, `record`, names the field's Module:RankingsRegistry record. Where the
-- page ranks well enough in some place, the cell gains a badge saying where,
-- and the field is promoted over any percentile or eligibility rule.
local function coasterCandidates(infobox, tiers)
	local resolved = infobox._resolved or {}
	local base     = infobox._base
	local dist     = loadDistribution()
	local badges   = recordBadges(tiers)
	local out = {}
	for _, cand in ipairs(tiers.hero) do
		local r = resolved[cand.key]
		if r ~= nil and r.number ~= nil and r.number ~= '' then
			local eligible, priority = true, nil
			if cand.minValue ~= nil and (r.canonical or 0) < cand.minValue then
				eligible = false
			elseif cand.anchor then
				priority = ANCHOR_BASE
			elseif cand.score ~= nil then
				priority = cand.score
			-- elseif cand.key == 'inversions' then

				-- if (r.canonical or 0) < 1 then eligible = false
				-- else priority = ramp(percentileOf(dist[cand.key], r.canonical)) end
			elseif cand.key == 'opened' then

				local statusR  = resolved[tiers.statusKey or 'status']
				local operating = statusR ~= nil and type(statusR.raw) == 'string'
				                  and statusR.raw:lower() == 'operating'
				local year = r.canonical
				if not operating or year == nil then
					eligible = false
				else
					local recent   = (p._currentYear() - year) <= RECENCY_N
					local historic = ramp(percentileOf(dist[cand.key], year))
					local score    = math.max(recent and RAMP_MAX or 0, historic)
					if score <= 0 then eligible = false else priority = score end
				end
			else
				priority = ramp(percentileOf(dist[cand.key], r.canonical))
			end

			-- A badge makes the field eligible whatever its percentile: the
			-- oldest coaster in Florida opened long after the age ramp starts.
			local badge = badges[cand.key]
			if badge then
				eligible = true
				priority = math.max(priority or 0, badge.priority)
			end

			if eligible then
				local c, rr = cand, r
				out[#out + 1] = {
					key      = c.key,
					priority = priority,

					cell = function()
						local value = tostring(rr.number)
						local vs = c.valueSuffix
						local hasVs = vs ~= nil and vs ~= ''
						if hasVs then value = value .. vs end
						local unit, suffix = sublineParts(rr, c)
						return base:renderStat({
							icon   = c.icon,
							value  = value,
							unit   = unit,
							suffix = suffix,
							-- Convertable only when the cell shows the row's
							-- own measurement unit untouched: a pinned
							-- heroUnit is a label, not a unit, and a
							-- valueSuffix ('°') would be lost in the rewrite.
							convertable = rr.convertable == true
								and c.heroUnit == nil and not hasVs,
							alt    = c.alt,
							badge  = badge and renderBadge(badge) or nil,
						})
					end,
				}
			end
		end
	end
	return out
end

function p.buildHeroTier(infobox, tiers)
	if type(tiers) ~= 'table' or type(tiers.hero) ~= 'table' then return '' end
	local cap        = tiers.heroSlots or 4
	local candidates = coasterCandidates(infobox, tiers)
	local picked     = selectHero(candidates, cap, tiers.promotions)

	if #picked < 2 then
		infobox._heroShown = {}
		return ''
	end

	local shown = {}
	for _, c in ipairs(picked) do shown[c.key] = true end
	infobox._heroShown = shown

	local base  = infobox._base
	local cells = {}
	for _, c in ipairs(picked) do cells[#cells + 1] = c.cell() end

	return base:renderSection({
		col     = math.min(cap, #cells),
		content = table.concat(cells),
		class   = 'infobox__heroTier',
	}, true)
end

return p
