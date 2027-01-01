--[[
	Module:Infobox/tiered — primacy-zone (hero) composition.

	A render-only view over values already stored, validated and resolved by the
	ordinary Module:Infobox/typed field calls (read back from infobox._resolved).
	It adds no Cargo and no TemplateData and changes no stored value; it only
	re-presents what the field calls already produced, which makes tiering safely
	opt-in and fully reversible.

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

local function subline(r, cand)
	local parts = {}
	local unit = cand.heroUnit
	if unit == nil then unit = r.unit end
	if unit ~= nil and unit ~= '' then parts[#parts + 1] = unit end
	if cand.suffix ~= nil and cand.suffix ~= '' then parts[#parts + 1] = cand.suffix end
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

local function coasterCandidates(infobox, tiers)
	local resolved = infobox._resolved or {}
	local base     = infobox._base
	local dist     = loadDistribution()
	local out = {}
	for _, cand in ipairs(tiers.hero) do
		local r = resolved[cand.key]
		if r ~= nil and r.number ~= nil and r.number ~= '' then
			local eligible, priority = true, nil
			if cand.anchor then
				priority = ANCHOR_BASE
			elseif cand.key == 'inversions' then

				if (r.canonical or 0) < 1 then eligible = false
				else priority = ramp(percentileOf(dist[cand.key], r.canonical)) end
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

			if eligible then
				local c, rr = cand, r
				out[#out + 1] = {
					key      = c.key,
					priority = priority,

					cell = function()
						local value = tostring(rr.number)
						local vs = c.valueSuffix
						if vs ~= nil and vs ~= '' then value = value .. vs end
						return base:renderStat({
							icon  = c.icon,
							value = value,
							unit  = subline(rr, c),
							alt   = c.alt,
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
