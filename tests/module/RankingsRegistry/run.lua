require('env')
package.preload['Module:Continents'] = function() return dofile('Continents.lua') end
local C = dofile('Continents.lua')
local R = dofile('RankingsRegistry.lua')

local pass, fail = 0, 0
local function ok(c, w) if c then pass=pass+1 else fail=fail+1; print('  FAIL: '..w) end end

---------------------------------------------------------------- Continents
ok(#C.all() == 6, 'six continents')
for _, k in ipairs{'africa','asia','europe','north-america','oceania','south-america'} do
	ok(C.get(k) ~= nil, 'get ' .. k)
	ok(#C.countriesIn(k) > 0, k .. ' has countries')
end
ok(C.get('atlantis') == nil, 'unknown continent')
ok(C.countriesIn('atlantis') == nil, 'countriesIn unknown is nil, not empty')

-- the seven transcontinental countries, exactly
local both = {}
for _, cont in ipairs(C.all()) do
	for _, country in ipairs(cont.countries) do
		if C.isTranscontinental(country) then both[country] = true end
	end
end
local n = 0; for _ in pairs(both) do n = n + 1 end
ok(n == 7, 'seven transcontinental countries, got ' .. n)
for _, c in ipairs{'Armenia','Azerbaijan','Cyprus','Georgia','Kazakhstan','Russia','Turkey'} do
	ok(both[c], c .. ' is transcontinental')
	ok(#C.of(c) == 2, c .. ' is in exactly two')
end

-- unambiguous countries
ok(C.primaryOf('USA') == 'north-america', 'USA primary')
ok(C.primaryOf('UK') == 'europe', 'UK primary')
ok(#C.of('Japan') == 1, 'Japan in one')
ok(C.primaryOf('Narnia') == nil, 'unknown country')
ok(#C.of('Narnia') == 0, 'of unknown is empty')
ok(not C.isTranscontinental('Narnia'), 'unknown is not transcontinental')

-- primaryOnly partitions: every country appears exactly once across the six
local seen, dupes = {}, {}
for _, cont in ipairs(C.all()) do
	for _, country in ipairs(C.countriesIn(cont.key, { primaryOnly = true })) do
		if seen[country] then table.insert(dupes, country) end
		seen[country] = cont.key
	end
end
ok(#dupes == 0, 'primaryOnly partitions (dupes: ' .. table.concat(dupes, ', ') .. ')')

-- and loses nobody: every country in the overlapping lists survives somewhere
local missing = {}
for _, cont in ipairs(C.all()) do
	for _, country in ipairs(cont.countries) do
		if not seen[country] then table.insert(missing, country) end
	end
end
ok(#missing == 0, 'primaryOnly drops nobody (missing: ' .. table.concat(missing, ', ') .. ')')

-- primary is always one of the country's own continents
for country in pairs(both) do
	local p, ours = C.primaryOf(country), false
	for _, k in ipairs(C.of(country)) do if k == p then ours = true end end
	ok(ours, country .. ' primary is one of its continents')
end

-- overlapping list is strictly bigger for Europe and Asia, same elsewhere
ok(#C.countriesIn('europe') > #C.countriesIn('europe', { primaryOnly = true }), 'europe overlaps')
ok(#C.countriesIn('africa') == #C.countriesIn('africa', { primaryOnly = true }), 'africa does not')

---------------------------------------------------------------- Registry
ok(#R.REGIONS == 6, 'registry sees six regions')
ok(R.pageFor('coaster-height', 'north-america') == 'Tallest roller coasters (North America)', 'regional title')
ok(R.pageFor('coaster-height', 'europe') == 'Tallest roller coasters (Europe)', 'europe title')
ok(R.countriesIn('europe') ~= nil and #R.countriesIn('europe') > 40, 'registry delegates countriesIn')
ok(R.countriesIn('atlantis') == nil, 'registry unknown region')

local seenKey, VALID = {}, { measure=1, preset=1, tally=1, declared=1 }
for _, r in ipairs(R.RECORDS) do
	ok(r.key and not seenKey[r.key], 'unique key ' .. tostring(r.key)); seenKey[r.key] = true
	ok(VALID[r.source], r.key .. ' source')
	if r.source == 'preset' then
		local parent = R.resolve(r.key)
		ok(parent and parent.source == 'measure', r.key .. ' resolves to a measure')
	end
end
ok(R.qualifiersFor('coaster-length')[1].dimension == 'propulsion', 'propulsion not class')
ok(#R.qualifiersFor('coaster-loop-height') == 0, 'declared has no qualifiers')

-- "Roller coasters" is Class = roller; a preset sets its own class over that.
local _, q = R.resolve('coaster-length')
ok(q.propulsion == 'roller', 'a plain coaster record is roller coasters')
_, q = R.resolve('coaster-length-wooden')
ok(q.propulsion == 'roller' and q.material == 'wooden', 'a preset keeps the baseline under its own')
_, q = R.resolve('coaster-length-alpine')
ok(q.propulsion == 'alpine', 'the alpine preset overrides it')
_, q = R.resolve('slide-height')
ok(next(q) == nil, 'water slides have no baseline')
q = R.baselineFor('Roller_Coasters'); q.propulsion = 'x'
ok(R.baselineFor('Roller_Coasters').propulsion == 'roller', 'baselineFor hands out a copy')
ok(R.record('coaster-length-alpine').page == 'Longest alpine coasters', 'alpine page title')
ok(R.record('coaster-length-powered').page == 'Longest powered coasters', 'powered page title')

-- On a Draft: page every ranking link points at the Draft: sibling.
_G.CURRENT_NS = 'Draft'
ok(R.pageFor('coaster-height') == 'Draft:Tallest roller coasters', 'draft worldwide title')
ok(R.pageFor('coaster-height', 'europe') == 'Draft:Tallest roller coasters (Europe)', 'draft regional title')
ok(R.portalPageFor('europe') == 'Draft:Rankings portal (Europe)', 'draft regional portal')
ok(R.titleFor(R.PORTAL_PAGE) == 'Draft:Rankings portal', 'draft portal')
ok(R.titleFor(nil) == nil, 'titleFor nil')
_G.CURRENT_NS = nil
ok(R.titleFor(R.PORTAL_PAGE) == 'Rankings portal', 'main namespace untouched')

-- Absent sets: dated reasons, inherited by nothing that is not a subset.
ok((R.absentIn('coaster-height-wooden', 'africa') or ''):find('No wooden roller coasters standing in Africa', 1, true),
	'wooden is absent in Africa')
ok(R.absentIn('coaster-height-wooden', 'europe') == nil, 'not in Europe')
ok(R.absentIn('coaster-height', 'africa') == nil, 'roller coasters as a whole are not absent')
ok(R.absentIn('coaster-height-wooden', nil) == nil, 'worldwide is never absent')
ok(R.absentIn('coaster-inversions-wooden', 'south-america') ~= nil, 'no inverting wooden coaster in South America')
local dated, plain = true, true
for _, r in ipairs(R.RECORDS) do
	for _, reason in pairs(r.absent or {}) do
		if not reason:find('as of %d+ %a+ %d%d%d%d$') then dated = false end
		if reason:lower():find('rcdb', 1, true) then plain = false end
	end
end
ok(dated, 'every absence is dated')
ok(plain, 'and names no outside source')

-- Known-incomplete coverage: record '*' everywhere, the table's for a continent.
ok(R.incompleteIn('coaster-length-alpine', nil) ~= nil, 'alpine is incomplete worldwide')
ok(R.incompleteIn('coaster-length-alpine', 'europe') ~= nil, 'and in every continent')
ok(R.incompleteIn('coaster-height', nil) == nil, 'tallest worldwide is not flagged')
ok(R.incompleteIn('coaster-height', 'europe') == nil, 'nor in Europe')
ok(R.incompleteIn('coaster-height', 'africa') == nil, 'Tallest (Africa) is checked complete, overriding the table')
ok((R.incompleteIn('coaster-drop', 'africa') or ''):find('Africa', 1, true), 'other Africa rankings keep the table\'s gap')
ok(R.incompleteIn('coaster-height-inverting', 'africa') ~= nil, 'a preset does not inherit its parent\'s opt-out')
ok(R.incompleteIn('coaster-height-wooden', 'africa') ~= nil, 'a preset takes the table\'s continent gap')
ok(R.incompleteIn('coaster-height-duelling', 'asia') ~= nil, 'duelling is incomplete in Asia')
local datedI, plainI = true, true
for _, r in ipairs(R.RECORDS) do
	for _, reason in pairs(r.incomplete or {}) do
		-- false is an opt-out ("checked, not incomplete here"), not a reason
		if reason ~= false and not reason:find('as of %d+ %a+ %d%d%d%d$') then datedI = false end
		if reason ~= false and reason:lower():find('rcdb', 1, true) then plainI = false end
	end
end
ok(datedI and plainI, 'every incomplete reason is dated and names no outside source')
ok(R.createPageFor('Roller_Coasters', { propulsion = 'alpine' }) == 'Coasterpedia:CreateArticleAlpineCoaster', 'alpine creator')
ok(R.createPageFor('Roller_Coasters', { propulsion = 'roller' }) == 'Coasterpedia:CreateArticleRollerCoaster', 'roller creator')
ok(R.createPageFor('Water_Slides', {}) == 'Coasterpedia:CreateArticleWaterSlide', 'water slide creator')
ok(R.createPageFor(nil, nil) == 'Coasterpedia:Article Creator', 'anything else: the general one')

print(string.format('%d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
