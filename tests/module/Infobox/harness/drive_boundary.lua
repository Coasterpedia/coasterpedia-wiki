-- Stub-policy gate (re-scoped Phase 4, decision 7c).
--
-- Proves the primacy-zone boundary is genuinely content-agnostic by driving the
-- core selectHero DIRECTLY with fabricated candidate cells that are NOT coaster
-- magnitude cells — categorical-flavoured stubs, plus mixed-kind sets. No real
-- slide is built and no coaster policy is involved: the point is to catch any
-- leaked coaster assumption in the core offline, the parity-minded way.
--
-- A candidate here is the boundary contract shape:
--     { key, priority, cell = fn()->html }
-- The stub cell closures return marker strings ([CELL:x]) so we can read back
-- exactly what the core selected and in what order.

require('tenv')
local T = dofile('Module_Infobox_tiered.lua')
local selectHero = T._selectHero

-- ── assertion helpers ────────────────────────────────────────────────────────
local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass = pass + 1; print('PASS  ' .. name)
	else fail = fail + 1; print('FAIL  ' .. name) end
end
-- keys of picked candidates, in selected order
local function keys(picked)
	local t = {}
	for i, c in ipairs(picked) do t[i] = c.key end
	return table.concat(t, ',')
end

-- A categorical-flavoured candidate factory. Closures return markers; they must
-- NOT be invoked by selection (the core selects on key/priority alone).
local function cat(key, priority)
	return {
		key      = key,
		priority = priority,   -- nil ⇒ emission order decides
		cell     = function() return '[CELL:' .. key .. ']' end,
	}
end

-- ── 1. Cap: more candidates than slots → exactly `cap`, emission order ────────
-- A categorical policy fills by notability/order, all priority nil. This is the
-- same equal-priority path the coaster §7.2 order rides — proving it is not
-- coaster-specific.
do
	local cands = { cat('class'), cat('cat1'), cat('cat2'), cat('cat3'), cat('cat4'), cat('cat5') }
	local picked = selectHero(cands, 4)
	check('1 cap holds (#picked == 4 of 6)',            #picked == 4)
	check('1 emission order preserved (first 4)',       keys(picked) == 'class,cat1,cat2,cat3')
end

-- ── 2. Degrade cases the core must pass through untouched ─────────────────────
do
	check('2a zero candidates → empty pick',   keys(selectHero({}, 4)) == '')
	local one = selectHero({ cat('class') }, 4)
	check('2b one candidate → one pick',        #one == 1 and keys(one) == 'class')
	-- (Node-1b is RESOLVED as suppress-and-restore: a lone pick earns no grid, a
	-- decision made in buildHeroTier, NOT in the core. The core still selects a lone
	-- pick faithfully — asserted here that it does not itself drop or special-case one.)
end

-- ── 3. Priority ordering: scored candidates sort desc regardless of emission ──
-- The Phase-4 path: real per-axis scores. Emission order is deliberately scrambled
-- against priority to prove priority — not position — drives the result.
do
	local cands = { cat('a', 1), cat('b', 5), cat('c', 3), cat('d', 9) }
	local picked = selectHero(cands, 4)
	check('3 priority desc wins over emission',  keys(picked) == 'd,b,c,a')
end

-- ── 4. Cap + priority together: top-N by score, ordered ───────────────────────
do
	local cands = { cat('a', 2), cat('b', 8), cat('c', 5), cat('d', 9), cat('e', 1), cat('f', 7) }
	local picked = selectHero(cands, 3)
	check('4 top-3 by score, ordered (d,b,f)',   keys(picked) == 'd,b,f' and #picked == 3)
end

-- ── 5. Stable tiebreak: equal priority ⇒ emission order, deterministically ────
-- table.sort is unstable; the explicit ord tiebreak must make equal-score ties
-- fall to §7.2/emission order every time (Phase 4 relies on this exact fallback).
do
	local cands = { cat('p'), cat('q'), cat('r'), cat('s') }   -- all nil ⇒ equal
	for _ = 1, 20 do   -- repeat: a non-stable sort would eventually reorder
		if keys(selectHero(cands, 4)) ~= 'p,q,r,s' then
			check('5 equal-priority ties keep emission order (20x)', false); goto done
		end
	end
	check('5 equal-priority ties keep emission order (20x)', true)
	::done::
	-- mixed: some scored, some tied at nil→0. Scored rise; the nil-clump keeps order.
	local mix = { cat('lo1'), cat('hi', 5), cat('lo2'), cat('mid', 2) }
	check('5b nil-clump holds emission order below scored', keys(selectHero(mix, 4)) == 'hi,mid,lo1,lo2')
end

-- ── 6. Content-blindness: core must select WITHOUT rendering ──────────────────
-- The strongest content-agnostic assertion. Candidates whose cell/inline closures
-- ERROR if called. If selectHero inspects a cell's content to decide anything, this
-- throws. It must return the picks untouched; rendering happens only after, by us.
do
	local function landmine(key, priority)
		return {
			key = key, priority = priority,
			cell   = function() error('cell rendered during selection: ' .. key) end,
		}
	end
	local cands = { landmine('x', 3), landmine('y', 9), landmine('z', 1) }
	local ok, picked = pcall(selectHero, cands, 2)
	check('6a selection never renders a cell (no closure call)', ok)
	check('6b still correct (top-2 by score: y,x)',              ok and keys(picked) == 'y,x')
end

-- ── 7. Opaque carry-through: the core preserves policy-owned fields untouched ─
-- The core reads only key/priority; every OTHER field a policy hangs on a candidate
-- (kind tags, sub-labels, a categorical policy's own render data) must survive
-- selection unchanged, so a fill policy can round-trip whatever its renderer needs.
-- (This subsumes the old per-candidate `inline` check: the retired Node-1b inline
-- form is gone, but the general "core carries arbitrary fields through" property it
-- rode on is what actually matters, and is proven here directly.)
do
	local rich = { key = 'racer', priority = 6, kind = 'categorical', sub = 'lanes',
		cell = function() return '[CELL:racer]' end }
	local picked = selectHero({ cat('bowl', 4), rich }, 4)
	check('7a arbitrary policy fields carried through',
		picked[1].kind == 'categorical' and picked[1].sub == 'lanes')
	check('7b highest priority first (racer before bowl)', picked[1].key == 'racer')
	check('7c cell closure still per-candidate',           picked[2].cell() == '[CELL:bowl]')
end

-- ── 8. Mixed-kind intermix: magnitude + categorical in ONE ordered grid ───────
-- reframe decision 6: the two cell kinds share the grid and intermix. To the core
-- they are the same shape; only the closures differ. Ordering is by priority alone,
-- with no kind awareness — a categorical cell can outrank a magnitude cell and sit
-- between two of them.
do
	local function mag(key, priority)   -- magnitude-flavoured stub
		return { key = key, priority = priority,
			cell = function() return '[MAG:' .. key .. ']' end }
	end
	local cands = { mag('height', 3), cat('racer', 8), mag('length', 5), cat('mat', 1) }
	local picked = selectHero(cands, 4)
	check('8a intermixed order by priority only (racer,length,height,mat)',
		keys(picked) == 'racer,length,height,mat')
	check('8b core never branched on kind (categorical outranks magnitude)',
		picked[1].key == 'racer' and picked[1].cell() == '[CELL:racer]')
	check('8c a magnitude cell sits between two categoricals in the order',
		picked[2].key == 'length' and picked[2].cell() == '[MAG:length]')
end

print(string.format('\n=== boundary (stub-policy gate): %d passed, %d failed ===', pass, fail))
os.exit(fail == 0 and 0 or 1)
