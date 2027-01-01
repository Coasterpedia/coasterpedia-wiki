require('strict')

--[[
	Module:Infobox/tiered  —  render-only hero-tier composition.

	Owns NO data. It is a view over values already stored, validated and resolved
	by the ordinary Module:Infobox/typed field calls, read back from the keyed
	projection map (infobox._resolved). This is what makes tiering safely opt-in
	and fully reversible: it adds no Cargo, no TemplateData, and changes no stored
	value — it only re-presents what the field calls already produced.

	The consumer declares a per-type tier map and calls infobox:renderHeroTier at
	the position it wants the tier to appear (typed appends it as a placed root and
	calls back into buildHeroTier during the render walk):

		infobox:renderHeroTier({ tiers = {
			heroSlots = 4,                       -- grid width; also the fill cap
			hero = {                             -- ordered = priority; longer than heroSlots
				{ key = 'height', icon = 'TI-Mountain.svg',          alt = 'Height', suffix = 'tall' },
				{ key = 'speed',  icon = 'TI-Gauge.svg',             alt = 'Speed' },
				...
			},
			-- promotions = { ... }               -- Project 2 seam (see selectHero); unused today
		} })

	key      — a registry stat key (defaults to the field's param).
	icon     — a Module:Icon filename for the cell.
	alt      — icon alt text.
	suffix   — optional word appended to the (hero)unit in the sub-line (see
	           subline): height -> "metres tall", length -> "metres long",
	           inversions -> "inversions" (no resolved unit). Omit for speed
	           ("km/h") and opened (year only, no sub-line).
	heroUnit — optional hero-only unit word that REPLACES the field's resolved unit
	           in the SUB-LINE, without touching what the Specifications grid shows.
	           Omit to inherit the dynamic resolved unit (this is what keeps
	           height/speed/length live across metric<->imperial). '' force-
	           suppresses the sub-line. suffix, if also given, still appends after it.
	valueSuffix — optional string appended DIRECTLY to the big number (inline with
	           it), for symbols that read better on the value than as a sub-line
	           word. Independent of heroUnit. angle: valueSuffix="°", heroUnit="drop"
	           -> value "50°" over sub-line "drop" (grid still shows its own "50°").
]]

local p = {}

-- The content-agnostic selection core — the primacy-zone boundary. It receives a
-- list of already-built CANDIDATE CELLS produced by a per-type FILL POLICY, and
-- does only the generic work: stable-order by priority, apply the slot cap. It
-- knows nothing about magnitude vs categorical — a candidate is opaque:
--     { key, priority, cell = fn()->html }
-- where `key` is the reference-grid dedupe key, `priority` the sort key (higher
-- wins; nil/equal ⇒ emission order decides), and `cell` is a DEFERRED renderer so
-- only the selected candidates are ever built. This is the seam that slides/rides
-- plug into: a different fill policy emits differently-filled candidates, and this
-- core is unchanged. (The two cell KINDS — magnitude and the Project-3 categorical
-- cell — live entirely inside the `cell` closure; the boundary deliberately carries
-- no unit/value/highlight, so it cannot impose magnitude semantics on a categorical
-- cell — cf. the categorical-cell contract, invariant 2.) The lone-candidate degrade
-- floor is the caller's (buildHeroTier's) concern, not the core's: the core selects
-- a lone candidate faithfully and buildHeroTier decides whether it earns a grid.
--
-- Ordering is a STABLE sort by (priority desc, emission index asc). The emission
-- tiebreak is what reproduces the fixed §7.2 hero order today — every coaster
-- candidate currently carries priority=nil, so emission order (the consumer's tier
-- map order) alone decides — while staying forward-compatible with Phase 4, where
-- real per-axis scores decide and §7.2 breaks ties. table.sort is not stable, hence
-- the explicit `ord` tiebreak carried alongside each candidate.
--
-- Project 2 seam: `promotions` is accepted as pure data and is presently unused;
-- the policy that COMPUTES promotions (a records engine) is a later concern this
-- core never sees. Keeping the parameter threaded here is the only P2 hook.
local function selectHero(candidates, cap, promotions)  -- luacheck: ignore promotions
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

-- Hero sub-line = the non-empty parts of { unit, per-entry suffix } joined by a
-- space, where `unit` is `cand.heroUnit` if the candidate declares one, else the
-- field's own resolved unit `r.unit`. Handles every case with one rule:
--   speed      -> unit "km/h",   no suffix           -> "km/h"
--   height     -> unit "metres", suffix "tall"       -> "metres tall"
--   inversions -> no unit,       suffix "inversions" -> "inversions"
--   opened     -> no unit,       no suffix           -> ""  (renderStat drops the line)
--   angle      -> heroUnit "drop"    (+ valueSuffix "°" on the value) -> "drop"
--   g-force    -> heroUnit "G-Force"                 -> "G-Force"  (Specs still shows " ''g''")
--
-- `heroUnit` semantics:
--   nil (absent) -> inherit the dynamic resolved unit r.unit. This is what keeps
--                   metric<->imperial live for height/speed/length (metres/feet,
--                   km/h/mph): those candidates set no heroUnit.
--   ''           -> force-suppress the unit line (escape hatch).
--   'word'       -> replace the resolved unit with a fixed hero word. Correct only
--                   for unit-system-invariant fields (angle=degrees, g-force=g),
--                   which is why the override, not a resolved-unit remap, suffices.
local function subline(r, cand)
	local parts = {}
	local unit = cand.heroUnit
	if unit == nil then unit = r.unit end
	if unit ~= nil and unit ~= '' then parts[#parts + 1] = unit end
	if cand.suffix ~= nil and cand.suffix ~= '' then parts[#parts + 1] = cand.suffix end
	return table.concat(parts, ' ')
end
p._subline = subline

-- ── Phase 4 coaster scorer (internal to the coaster fill policy) ──────────────
-- Everything below is coaster-magnitude-specific and lives BEHIND the content-
-- agnostic boundary: it produces the `priority` numbers selectHero orders on. A
-- slide/ride policy scores differently; the core never sees any of this.

-- The scoring bands. Anchors always outrank contest axes, so a present anchor
-- always takes a top slot (the guaranteed-presence half of the anchored model);
-- contest axes fill the rest by score, and the emission-order tiebreak in
-- selectHero fills any all-below-foot remainder in §7.2 order (== today's fixed
-- order). Values are arbitrary given ANCHOR_BASE ≫ RAMP_MAX ≥ 0.
local FOOT        = 90       -- notability foot: p90. Below it, an axis scores 0.
local RAMP_MAX    = 1000     -- top of the contest band (a p100 contest axis).
local ANCHOR_BASE = 1e6      -- anchor band floor; always above any contest score.
local RECENCY_N   = 1        -- "recent" opened window: currentYear - opened <= N.

-- Straight ramp, foot ≈ p90 (Phase-4 decision 7). Curvature is deliberately
-- omitted: the contest picks top-N by score and score climbs monotonically with
-- percentile, so any monotonic curve yields the identical order — the only
-- Phase-4-observable knob is FOOT. Below the foot every axis ties at 0.
local function ramp(pct)
	if pct == nil or pct < FOOT then return 0 end
	return (pct - FOOT) / (100 - FOOT) * RAMP_MAX
end

-- Current year for the opened recency check. A function (not a load-time const)
-- so it is fresh per page-parse; exposed so the harness can pin it.
local function currentYear() return tonumber(os.date('%Y')) end
p._currentYear = currentYear

-- Memoised, guarded world-distribution read (Phase-4 decision 6, HARD requirement).
-- One indexed Cargo query per PAGE-PARSE, shared across every infobox #invoke on
-- the page via Scribunto module state. The guard (`distLoaded`) is set BEFORE the
-- query, so a miss/empty/error memoises as "absent" and never re-queries — without
-- it, list/category pages would fire dozens of identical queries (the exact load
-- we are avoiding). Absent ⇒ every axis scores 0 ⇒ §7.2 fallback order.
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
	if not ok or type(rows) ~= 'table' then return distCache end   -- absent → empty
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
		table.sort(e.points, function(a, b) return a.pct < b.pct end)   -- pct ascending
	end
	return distCache
end
-- Test seam: let a harness reset the module-level memo between fabricated pages.
p._resetDistribution = function() distLoaded = false; distCache = nil end

-- Percentile of `value` on an axis, from that axis's baked tail breakpoints.
-- direction 'up' = bigger is more notable (points ascend in value with pct);
-- 'down' = smaller is more notable (opened: older year = higher pct, points
-- DESCEND in value with pct). Returns nil below the foot (the p90 threshold),
-- which ramp() maps to score 0. Linear interpolation between stored points — and
-- since only ORDER matters for Phase 4, the interpolation shape is immaterial to
-- selection; it exists so the score reads sensibly.
local function percentileOf(entry, value)
	if entry == nil or value == nil then return nil end
	local pts = entry.points
	local n = #pts
	if n == 0 then return nil end
	local up = entry.direction ~= 'down'
	local function meets(pv) if up then return value >= pv else return value <= pv end end
	if not meets(pts[1].value) then return nil end        -- below the foot → 0
	if meets(pts[n].value) then return pts[n].pct end      -- at/beyond the top point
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

-- The coaster fill policy. Turns the consumer's ordered tier map + the resolved
-- projections into content-agnostic candidate cells for selectHero. This is the
-- ONLY place that knows magnitude semantics: the resolved `number`, the sub-line
-- unit/suffix, the inline value symbol (valueSuffix), and the §7.2 emission order.
-- A slide or ride policy (Project 3) would produce candidates from its own fields;
-- selectHero above is untouched by that.
--
-- Each candidate is gated by a per-axis ELIGIBILITY predicate and carries a real
-- Phase-4 PRIORITY:
--   • presence — a field that resolved to a showable value (was the core's job).
--   • inversions floor — 0 inversions is disqualified from the hero (still Cargo +
--     reference grid); only >=1 is a candidate.
--   • opened gate — shown only when status is case-insensitively "operating" AND it
--     is notable (recent: currentYear-opened <= N; OR historic: old-tail pct>=foot).
--     Never a §7.2 filler: no candidate when it fails the gate.
--   • anchors (cand.anchor) — always eligible if present; priority = ANCHOR_BASE.
--   • other contest axes — priority = ramp(pct); emit even at 0 so they keep the
--     §7.2 fallback (this is what preserves "empty distribution ⇒ today's order"
--     for the physical axes).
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
				-- floor: only an inverting coaster (>=1) features; 0 disqualified.
				if (r.canonical or 0) < 1 then eligible = false
				else priority = ramp(percentileOf(dist[cand.key], r.canonical)) end
			elseif cand.key == 'opened' then
				-- operating-only, notable-only (recent OR historic), never a filler.
				-- Operating status lives in the STATUS projection (default key
				-- 'status'; override via tiers.statusKey), not on the opened field.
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
				local c, rr = cand, r      -- capture per iteration for the closures
				out[#out + 1] = {
					key      = c.key,
					priority = priority,
					-- Grid-cell (magnitude) form. valueSuffix is appended DIRECTLY to
					-- the big number (angle "50" + "°" -> "50°"); the sub-line is unit +
					-- per-entry suffix via `subline`. Independent of heroUnit, so angle
					-- can show "50°" over "drop". Opt-in; default none.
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

-- Compose the hero grid from a fill policy's candidate cells. Returns '' when the
-- tier map is empty or nothing is present, so the consumer can drop it in
-- unconditionally. Selects the coaster policy today; the policy choice is the only
-- per-type branch, and even that moves behind a registry when slides/rides land.
function p.buildHeroTier(infobox, tiers)
	if type(tiers) ~= 'table' or type(tiers.hero) ~= 'table' then return '' end
	local cap        = tiers.heroSlots or 4
	local candidates = coasterCandidates(infobox, tiers)
	local picked     = selectHero(candidates, cap, tiers.promotions)

	-- Degrade floor (Node 1b, suppress-and-restore fork). A lone promotable item
	-- does not earn the hero grid: one ornate cell re-manufactures the "ornate
	-- weight around nothing" problem. So fewer than 2 promotable ⇒ no tier, and the
	-- item renders in its ORIGINAL reference-grid place — which requires publishing
	-- an EMPTY shown-set so the /typed dedupe suppresses nothing. (0 promotable
	-- lands here too, same "nothing to promote" outcome.) 2+ ⇒ grid.
	if #picked < 2 then
		infobox._heroShown = {}
		return ''
	end

	-- Publish the shown-set for Module:Infobox/typed's reference-grid dedupe. Keys
	-- ACTUALLY placed in the hero (not merely candidates) suppress their grid row.
	-- Set unconditionally so a re-render never leaves a stale set. It carries no
	-- data — a transient render-coordination flag only, so /tiered stays free of
	-- Cargo/TemplateData/stored-value ownership.
	local shown = {}
	for _, c in ipairs(picked) do shown[c.key] = true end
	infobox._heroShown = shown

	local base  = infobox._base
	local cells = {}
	for _, c in ipairs(picked) do cells[#cells + 1] = c.cell() end

	-- Grid width = number actually filled (capped at cap), so a partial row (e.g.
	-- only 2 present) renders as a tidy 2-up rather than 2 cells floating in a
	-- 4-wide grid.
	return base:renderSection({
		col     = math.min(cap, #cells),
		content = table.concat(cells),
		class   = 'infobox__heroTier',
	}, true)
end

return p
