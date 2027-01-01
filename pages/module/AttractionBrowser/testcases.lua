-- Unit tests for [[Module:AttractionBrowser]]
-- Run via: {{#invoke:AttractionBrowser/testcases|run}}
-- or (compact): {{#invoke:AttractionBrowser/testcases|run|displayMode=short}}
--
-- Note: functions that call cargo.query() cannot be tested here as they require
-- a live Cargo environment. This suite covers all pure Lua logic: config resolution,
-- sanitisation, SQL escaping, field/sort map building, WHERE clause generation,
-- stored unit resolution, subtitle strategy, and result row assembly helpers.
--
-- This suite calls the module's actual internal functions via p._internal
-- rather than maintaining hand-copied stub reimplementations. Stubs can
-- silently drift from the real behaviour as the module changes -- a
-- previous version of this suite had exactly that problem: its stripLinks
-- stub stripped HTML tags (which the real function does not) and didn't
-- strip Cargo's UNIQ template-marker artifacts (which the real function
-- does), so a test could pass while asserting behaviour the production
-- code didn't actually have. Calling through p._internal makes that
-- impossible: a passing test here is a passing test against the real code.

local ScribuntoUnit = require('Module:ScribuntoUnit')
local suite = ScribuntoUnit:new()

local p = require('Module:AttractionBrowser')
local internal = p._internal

-- ---------------------------------------------------------------------------
-- Config parsing and getConfig
-- ---------------------------------------------------------------------------

--[[
    parseConfig — submodule loading
]]--

function suite:testConfigNameCoastersResolves()
    -- Module:AttractionBrowser/Coasters must exist and return a table.
    -- _query will fail with a Cargo error (no live DB) but not a config error.
    local ok, err = pcall(p._query, { config_name = 'coasters', limit = '1', offset = '0' })
    if not ok then
        self:assertNotStringContains('could not load config', tostring(err), true,
            'Known config_name should not produce a load error')
        self:assertNotStringContains('no config_name', tostring(err), true,
            'Known config_name should not produce a missing config error')
    end
end

function suite:testConfigNameUnknownThrows()
    -- A submodule that does not exist should produce a clear error.
    local ok, err = pcall(p._query, { config_name = 'doesnotexist', limit = '1' })
    self:assertFalse(ok, 'Unknown config_name should throw')
    self:assertStringContains('could not load config', tostring(err), true,
        'Error should mention the failed config load')
    self:assertStringContains('doesnotexist', tostring(err), true,
        'Error should include the bad config name')
end

function suite:testConfigNameEmptyThrows()
    local ok, err = pcall(p._query, { config_name = '', limit = '1' })
    self:assertFalse(ok)
    self:assertStringContains('no config_name', tostring(err), true)
end

function suite:testConfigNameMissingThrows()
    local ok, err = pcall(p._query, { limit = '1' })
    self:assertFalse(ok)
    self:assertStringContains('no config_name', tostring(err), true)
end

--[[
    p.getConfig
]]--

function suite:testGetConfigKnownName()
    local ok, result = pcall(p.getConfig, mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = { config_name = 'coasters' }
    })
    self:assertTrue(ok, 'getConfig with known name should not throw')
    self:assertStringContains('ab-data', result, true,
        'getConfig should return the ab-data wrapper div')
    self:assertNotStringContains('"error"', result, true,
        'getConfig with known name should not return an error')
end

function suite:testGetConfigUnknownName()
    local ok, result = pcall(p.getConfig, mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = { config_name = 'doesnotexist' }
    })
    self:assertTrue(ok, 'getConfig wraps errors so Lua itself should not throw')
    self:assertStringContains('"error"', result, true,
        'Unknown submodule should produce an error in the JSON response')
    self:assertStringContains('doesnotexist', result, true,
        'Error should mention the bad config name')
end

function suite:testGetConfigMissingName()
    local ok, result = pcall(p.getConfig, mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = {}
    })
    self:assertTrue(ok, 'getConfig with no name should wrap error not throw')
    self:assertStringContains('"error"', result, true)
end

function suite:testGetConfigPositionalArg()
    local ok, result = pcall(p.getConfig, mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = { 'coasters' }
    })
    self:assertTrue(ok)
    self:assertNotStringContains('"error"', result, true,
        'Positional config name should resolve correctly')
end

--[[
    Coasters config shape — verify key fields are populated correctly
    We call getConfig and check the JSON output contains expected values.
]]--

function suite:testCoastersConfigMainTable()
    local result = p.getConfig(mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = { config_name = 'coasters' }
    })
    self:assertStringContains('Roller_Coasters', result, true,
        'Coasters config should reference Roller_Coasters table')
end

function suite:testCoastersConfigHasPastLocation()
    local result = p.getConfig(mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = { config_name = 'coasters' }
    })
    self:assertStringContains('attraction', result, true,
        'Coasters config should have pastLocation mode = attraction')
end

function suite:testCoastersConfigHasFilters()
    local result = p.getConfig(mw.getCurrentFrame():newChild{
        title = 'Module:AttractionBrowser',
        args  = { config_name = 'coasters' }
    })
    self:assertStringContains('Manufacturer', result, true)
    self:assertStringContains('Height', result, true)
    self:assertStringContains('Opened', result, true)
end

-- ---------------------------------------------------------------------------
-- Sanitisation
-- ---------------------------------------------------------------------------

function suite:testSanitiseNil()
    self:assertEquals('', internal.sanitiseInput(nil))
end

function suite:testSanitiseCleanInput()
    self:assertEquals('Vekoma', internal.sanitiseInput('Vekoma'))
end

function suite:testSanitiseSqlCommentDashes()
    local result = internal.sanitiseInput('Vekoma--drop table')
    self:assertNotStringContains('--', result, true,
        'SQL comment marker -- should be stripped')
    self:assertStringContains('Vekoma', result, true,
        'Text before the marker should be preserved')
end

function suite:testSanitiseSqlCommentBlock()
    local result = internal.sanitiseInput('Vekoma/* comment */')
    self:assertNotStringContains('/*', result, true,
        'Block comment opener /* should be stripped')
    self:assertNotStringContains('*/', result, true,
        'Block comment closer */ should be stripped')
    self:assertStringContains('Vekoma', result, true,
        'Text before the comment should be preserved')
end

function suite:testSanitiseSemicolon()
    local result = internal.sanitiseInput('Vekoma;')
    self:assertNotStringContains(';', result, true,
        'Semicolon should be stripped')
    self:assertStringContains('Vekoma', result, true)
end

function suite:testSanitiseCombinedAttack()
    -- The dangerous syntax characters are stripped here; the guard against
    -- a quote breaking out of its literal comes from escapeSql.
    local result = internal.sanitiseInput("'; DROP TABLE Roller_Coasters; --")
    self:assertNotStringContains('--', result, true,
        'SQL comment marker should be stripped')
    self:assertNotStringContains(';',  result, true,
        'Semicolons should be stripped')
end

function suite:testSanitiseTruncatesLongInput()
    local result = internal.sanitiseInput(string.rep('a', 300))
    self:assertEquals(200, #result)
end

function suite:testSanitiseControlCharacters()
    self:assertEquals('VekomaRides', internal.sanitiseInput('Vekoma\t\nRides'))
end

-- ---------------------------------------------------------------------------
-- escapeSql
--
-- This delegates to Module:CargoUtils.escapeSql; the tests below confirm the
-- consolidated behaviour, including that sanitiseInput's stripping still runs
-- first. (IN-list quoting moved to Module:CargoUtils.quoteList -- tested in
-- Module:CargoUtils/testcases -- so the former escapeSqlSingle tests are gone.)
-- ---------------------------------------------------------------------------

function suite:testEscapeSqlEscapesDoubleQuote()
    self:assertEquals('Vekoma\\"Rides', internal.escapeSql('Vekoma"Rides'),
        'escapeSql operates in double-quote mode, so a literal " should be backslash-escaped')
end

function suite:testEscapeSqlLeavesApostropheUnescaped()
    -- Apostrophes are harmless inside a double-quoted literal, so escapeSql
    -- (double-quote mode) should not touch them.
    self:assertEquals("O'Brien", internal.escapeSql("O'Brien"))
end

function suite:testEscapeSqlBackslash()
    self:assertEquals('foo\\\\bar', internal.escapeSql('foo\\bar'))
end

function suite:testEscapeSqlCleanString()
    self:assertEquals('Vekoma', internal.escapeSql('Vekoma'))
end

function suite:testEscapeSqlRunsSanitiseInputFirst()
    local result = internal.escapeSql('Vekoma--drop table;')
    self:assertNotStringContains('--', result, true)
    self:assertNotStringContains(';', result, true)
end

-- ---------------------------------------------------------------------------
-- splitArg
-- ---------------------------------------------------------------------------

function suite:testSplitArgNil()
    self:assertEquals(0, #internal.splitArg(nil))
end

function suite:testSplitArgEmpty()
    self:assertEquals(0, #internal.splitArg(''))
end

function suite:testSplitArgSingle()
    local r = internal.splitArg('USA')
    self:assertEquals(1, #r)
    self:assertEquals('USA', r[1])
end

function suite:testSplitArgMultiple()
    local r = internal.splitArg('USA,UK,France')
    self:assertEquals(3, #r)
    self:assertEquals('USA',    r[1])
    self:assertEquals('UK',     r[2])
    self:assertEquals('France', r[3])
end

function suite:testSplitArgTrimsWhitespace()
    local r = internal.splitArg(' USA , UK , France ')
    self:assertEquals('USA',    r[1])
    self:assertEquals('UK',     r[2])
    self:assertEquals('France', r[3])
end

function suite:testSplitArgSanitisesEachPart()
    local r = internal.splitArg('USA; DROP TABLE,UK--')
    self:assertEquals('USA DROP TABLE', r[1])
    self:assertEquals('UK',            r[2])
end

function suite:testSplitArgIgnoresBlankParts()
    local r = internal.splitArg('USA,,France')
    self:assertEquals(2, #r)
    self:assertEquals('USA',    r[1])
    self:assertEquals('France', r[2])
end

-- ---------------------------------------------------------------------------
-- buildSelectFields
-- ---------------------------------------------------------------------------

local function baseConfig()
    return {
        mainTable    = 'Test_Table',
        sortKeyField = 'Name_sortKey',
        pastLocation = { mode = false },
        subtitle     = { strategy = 'attraction_location' },
        filters      = {},
        enrichers    = {},
    }
end

function suite:testSelectAlwaysIncludesCoreFields()
    local sel = internal.buildSelectFields(baseConfig())
    self:assertStringContains('_pageTitle', sel, true)
    self:assertStringContains('Name',       sel, true)
    self:assertStringContains('Country',    sel, true)
    self:assertStringContains('State',      sel, true)
    self:assertStringContains('Status',     sel, true)
end

function suite:testSelectIncludesSortKeyField()
    local cfg = baseConfig()
    cfg.sortKeyField = 'Name_sortKey'
    self:assertStringContains('Name_sortKey', internal.buildSelectFields(cfg), true)
end

function suite:testSelectOmitsSortKeyFieldWhenAbsent()
    local cfg = baseConfig()
    cfg.sortKeyField = nil
    self:assertNotStringContains('Name_sortKey', internal.buildSelectFields(cfg), true)
end

function suite:testSelectIncludesImageColumn()
    local cfg = baseConfig()
    cfg.image = { column = 'Image' }
    self:assertStringContains('Image', internal.buildSelectFields(cfg), true)
end

function suite:testSelectOmitsImageWhenFalse()
    local cfg = baseConfig()
    cfg.image = false
    self:assertNotStringContains(',Image,', internal.buildSelectFields(cfg), true)
end

function suite:testSelectAttractionLocationAddsSubtitleFields()
    local cfg = baseConfig()
    cfg.subtitle = { strategy = 'attraction_location' }
    local sel = internal.buildSelectFields(cfg)
    self:assertStringContains('Park',     sel, true)
    self:assertStringContains('Owner', sel, true)
    self:assertStringContains('Location', sel, true)
end

function suite:testSelectDateFieldUsesYearAlias()
    local cfg = baseConfig()
    cfg.filters = { { type = 'range', column = 'Opened', fieldType = 'date' } }
    local sel = internal.buildSelectFields(cfg)
    self:assertStringContains('YEAR(Opened)=OpenedYear', sel, true)
    self:assertNotStringContains(',Opened,', sel, true)
end

function suite:testSelectDeduplicatesColumns()
    local cfg = baseConfig()
    cfg.subtitle = { 'Park', 'Country', 'State' }
    local sel = internal.buildSelectFields(cfg)
    local _, nc = sel:gsub('Country', 'Country')
    self:assertEquals(1, nc, 'Country should appear exactly once')
    local _, ns = sel:gsub('State', 'State')
    self:assertEquals(1, ns, 'State should appear exactly once')
end

function suite:testSelectListColumnsIncluded()
    local cfg = baseConfig()
    cfg.filters = {
        { type = 'list', columns = { 'Category1', 'Category2', 'Category3' }, label = 'Type', pill = true }
    }
    local sel = internal.buildSelectFields(cfg)
    self:assertStringContains('Category1', sel, true)
    self:assertStringContains('Category2', sel, true)
    self:assertStringContains('Category3', sel, true)
end

-- ---------------------------------------------------------------------------
-- buildSortMap
-- ---------------------------------------------------------------------------

function suite:testSortMapAlwaysHasName()
    self:assertStringContains('Name', internal.buildSortMap(baseConfig()).name, true)
end

function suite:testSortMapUsesNameSortKey()
    local cfg = baseConfig()
    cfg.sortKeyField = 'Name_sortKey'
    self:assertStringContains('Name_sortKey', internal.buildSortMap(cfg).name, true)
end

function suite:testSortMapFallsBackToNameWhenNoSortKey()
    local cfg = baseConfig()
    cfg.sortKeyField = nil
    self:assertEquals('Name, Name', internal.buildSortMap(cfg).name)
end

function suite:testSortMapIncludesRangeFiltersWithSort()
    local cfg = baseConfig()
    cfg.filters = {
        { type = 'range', column = 'Height', sort = { asc = 'Shortest', desc = 'Tallest' } },
        { type = 'range', column = 'Speed',  sort = { asc = 'Slowest',  desc = 'Fastest' } },
        { type = 'range', column = 'Opened', fieldType = 'date' },
    }
    local m = internal.buildSortMap(cfg)
    self:assertEquals('Height', m.height)
    self:assertEquals('Speed',  m.speed)
    self:assertFalse(m.opened ~= nil, 'Opened has no sort so should not be in map')
end

-- ---------------------------------------------------------------------------
-- getStoredUnits
-- ---------------------------------------------------------------------------

function suite:testStoredUnitsNoConfigDefaultsMetric()
    local cfg = baseConfig(); cfg.storedUnit = nil
    self:assertEquals('metric', internal.getStoredUnits(cfg, {}))
end

function suite:testStoredUnitsStringConfig()
    local cfg = baseConfig(); cfg.storedUnit = 'imperial'
    self:assertEquals('imperial', internal.getStoredUnits(cfg, {}))
end

function suite:testStoredUnitsImperialRow()
    local cfg = baseConfig()
    cfg.storedUnit = { column = 'Units', imperialValue = 'imperial' }
    self:assertEquals('imperial', internal.getStoredUnits(cfg, { Units = 'imperial' }))
end

function suite:testStoredUnitsBlankTreatedAsMetric()
    local cfg = baseConfig()
    cfg.storedUnit = { column = 'Units', imperialValue = 'imperial' }
    self:assertEquals('metric', internal.getStoredUnits(cfg, { Units = '' }))
end

function suite:testStoredUnitsNilTreatedAsMetric()
    local cfg = baseConfig()
    cfg.storedUnit = { column = 'Units', imperialValue = 'imperial' }
    self:assertEquals('metric', internal.getStoredUnits(cfg, { Units = nil }))
end

-- ---------------------------------------------------------------------------
-- getUnitSuffix
-- ---------------------------------------------------------------------------

function suite:testUnitSuffixNilWhenAbsent()
    self:assertEquals(nil, internal.getUnitSuffix({}, 'metric'))
end

function suite:testUnitSuffixStringIsFixed()
    local f = { unitSuffix = '°' }
    self:assertEquals('°', internal.getUnitSuffix(f, 'metric'))
    self:assertEquals('°', internal.getUnitSuffix(f, 'imperial'))
end

function suite:testUnitSuffixObjectMetric()
    self:assertEquals('m',    internal.getUnitSuffix({ unitSuffix = { imperial = 'ft',  metric = 'm'    } }, 'metric'))
    self:assertEquals('km/h', internal.getUnitSuffix({ unitSuffix = { imperial = 'mph', metric = 'km/h' } }, 'metric'))
end

function suite:testUnitSuffixObjectImperial()
    self:assertEquals('ft',  internal.getUnitSuffix({ unitSuffix = { imperial = 'ft',  metric = 'm'    } }, 'imperial'))
    self:assertEquals('mph', internal.getUnitSuffix({ unitSuffix = { imperial = 'mph', metric = 'km/h' } }, 'imperial'))
end

-- ---------------------------------------------------------------------------
-- resolveAttractionLocation (the real subtitle-strategy function, replacing
-- the old displayParkStub which approximated similar but not identical logic)
-- ---------------------------------------------------------------------------

function suite:testResolveAttractionLocationWithPark()
    self:assertEquals('Alton Towers', internal.resolveAttractionLocation('[[Alton Towers]]', nil, nil, 'UK'))
end

function suite:testResolveAttractionLocationStripsWikilinks()
    self:assertEquals('Alton Towers', internal.resolveAttractionLocation('[[Alton Towers]]', nil, nil, 'UK'))
end

function suite:testResolveAttractionLocationStripsWikilinkWithLabel()
    self:assertEquals('Alton', internal.resolveAttractionLocation('[[Alton Towers|Alton]]', nil, nil, 'UK'))
end

function suite:testResolveAttractionLocationOwnerOnlyIsTravellingWithShowman()
    -- The showman is named in brackets: the row's heading is the attraction's
    -- Name, so two same-named travelling rides are otherwise indistinguishable,
    -- and the owner is a search column whose hits must explain themselves.
    self:assertEquals('Travelling (Some Company)',
        internal.resolveAttractionLocation('', 'Some Company', '', 'UK'))
end

function suite:testResolveAttractionLocationOwnerOnlyIsTravelingForUSA()
    -- US spelling is used when the row's country is USA.
    self:assertEquals('Traveling (Some Company)',
        internal.resolveAttractionLocation('', 'Some Company', '', 'USA'))
end

function suite:testResolveAttractionLocationOwnerWithLocation()
    self:assertEquals('Brighton Pier (Some Company)',
        internal.resolveAttractionLocation('', 'Some Company', 'Brighton Pier', 'UK'))
end

function suite:testResolveAttractionLocationOwnerStripsWikilinks()
    self:assertEquals('Travelling (Billy Irvin)',
        internal.resolveAttractionLocation('', '[[Billy Irvin (UK)|Billy Irvin]]', '', 'UK'))
end

function suite:testResolveAttractionLocationParkAlone()
    self:assertEquals('Alton Towers',
        internal.resolveAttractionLocation('[[Alton Towers]]', nil, nil, 'UK'))
end

function suite:testResolveAttractionLocationOwnerAtAParkIsOnLoan()
    -- An owner beside a linked park is who the park has it on loan from (DR-006).
    self:assertEquals('Pleasurewood Hills (on loan from Darran Church)',
        internal.resolveAttractionLocation('[[Pleasurewood Hills]]', 'Darran Church', nil, 'UK'))
end

function suite:testResolveAttractionLocationStandalone()
    self:assertEquals('Brighton Pier', internal.resolveAttractionLocation('', '', 'Brighton Pier', 'UK'))
end

function suite:testResolveAttractionLocationAllBlankReturnsNil()
    self:assertEquals(nil, internal.resolveAttractionLocation('', '', '', 'UK'))
end

function suite:testResolveAttractionLocationNilArgs()
    self:assertEquals(nil, internal.resolveAttractionLocation(nil, nil, nil, nil))
end

function suite:testResolveAttractionLocationTravelLocationOverridesPark()
    -- A travel marker wins over the park, and the Park text becomes the showman
    -- (DR-006 rule 1): older articles write him there.
    self:assertEquals('Travelling (Some Park)', internal.resolveAttractionLocation('Some Park', nil, 'Travelling fair', 'UK'))
    self:assertEquals('Travelling (Gillette Shows)',
        internal.resolveAttractionLocation('[[Gillette Shows]]', nil, 'Traveling', 'UK'))
end

function suite:testResolveAttractionLocationUnlinkedParkWithoutLocationTravels()
    self:assertEquals('Travelling (Malcolm Dixon (UK))',
        internal.resolveAttractionLocation('Malcolm Dixon (UK)', nil, nil, 'UK'))
end

function suite:testResolveAttractionLocationStorage()
    self:assertEquals('In storage at Flamingo Land',
        internal.resolveAttractionLocation('[[Flamingo Land]]', nil, 'In storage', 'UK'))
end

-- ---------------------------------------------------------------------------
-- formatPastLocation -- one past spell as it appears in the "Formerly:" line.
-- Owner is matched by the free-text search, so a spell that records one has
-- to name it; a spell with no Park at all used to render as a bare country.
-- ---------------------------------------------------------------------------

function suite:testFormatPastLocationParkOnly()
    self:assertEquals('Alton Towers, UK (1995\226\128\1471998)',
        internal.formatPastLocation({ park = '[[Alton Towers]]', country = 'UK',
            opened = '1995', closed = '1998' }))
end

function suite:testFormatPastLocationParkWithOwner()
    self:assertEquals("M&D's Scotland's Theme Park with Mitchell Wilmot, UK",
        internal.formatPastLocation({ park = "[[M&D's Scotland's Theme Park]]",
            owner = 'Mitchell Wilmot', country = 'UK' }))
end

function suite:testFormatPastLocationOwnerOnlyFillsTheParkSlot()
    self:assertEquals('John-Jordon Bills, UK (2010\226\128\1472012)',
        internal.formatPastLocation({ owner = 'John-Jordon Bills', country = 'UK',
            opened = '2010', closed = '2012' }))
end

function suite:testFormatPastLocationStripsOwnerWikilinks()
    self:assertEquals('S.J. Entertainment, Texas, USA',
        internal.formatPastLocation({ owner = '[[S.J. Entertainment]]',
            state = 'Texas', country = 'USA' }))
end

-- The names it carried there, oldest first. Appended rather than woven in so a
-- spell with no park -- where "at Wild Izzy" would not parse -- still reads.
function suite:testFormatPastLocationNamesWhatItWasCalled()
    self:assertEquals('Busch Gardens Williamsburg, Virginia, USA (1996\226\128\1472003)'
        .. ' as Wild Izzy, then Wild Maus',
        internal.formatPastLocation({ park = '[[Busch Gardens Williamsburg]]',
            state = 'Virginia', country = 'USA', opened = '1996', closed = '2003' },
            { 'Wild Izzy', 'Wild Maus' }))
end

function suite:testFormatPastLocationNoNamesReadsAsBefore()
    self:assertEquals('Alton Towers, UK',
        internal.formatPastLocation({ park = '[[Alton Towers]]', country = 'UK' }, {}))
end

-- ---------------------------------------------------------------------------
-- fold -- shared with Module:ImageSubjects via Module:CargoUtils.
--
-- The database folds and Lua does not: the wiki's collation is
-- accent-insensitive, so `Name LIKE "%muhle%"` returns Rattenmühle. Every
-- Lua-side re-test of a search hit goes through here, or it is stricter than the
-- SQL that produced the row and disagrees with it.
-- ---------------------------------------------------------------------------

function suite:testFoldStripsAccents()
    self:assertEquals('rattenmuhle', internal.fold('Rattenm\195\188hle'))
end

function suite:testFoldStripsALeadingAccent()
    -- A byte-wise :lower() cannot touch a multibyte 'Ö', which is the whole point.
    self:assertEquals('oversnurra', internal.fold('\195\150versnurra'))
end

function suite:testFoldExpandsEszett()
    self:assertEquals('grusse', internal.fold('Gr\195\188\195\159e'))
end

function suite:testFoldLowerCasesPlainAscii()
    self:assertEquals('alton towers', internal.fold('ALTON Towers'))
end

function suite:testFoldHandlesNil()
    self:assertEquals('', internal.fold(nil))
end

-- ---------------------------------------------------------------------------
-- charLen / isSubstringQuery
-- ---------------------------------------------------------------------------

function suite:testCharLenCountsCharactersNotBytes()
    self:assertEquals(3, internal.charLen('abc'))
    self:assertEquals(1, internal.charLen('\195\182'))   -- ö is two bytes, one character
    self:assertEquals(0, internal.charLen(''))
end

function suite:testOneCharacterQueryIsMatchedExactly()
    -- '%a%' is an unindexable scan of every searched column and narrows nothing,
    -- but a one-character query must still reach "X (Särkänniemi)" -- a ride
    -- called X -- so it is compared exactly instead of dropped.
    self:assertFalse(internal.isSubstringQuery('X'))
    self:assertFalse(internal.isSubstringQuery('\195\182'), 'a multibyte character is still one')
end

function suite:testTwoCharacterQueryIsASubstringSearch()
    self:assertTrue(internal.isSubstringQuery('XY'))
    self:assertTrue(internal.isSubstringQuery('Nemesis'))
end

-- ---------------------------------------------------------------------------
-- buildRelevanceOrder
-- ---------------------------------------------------------------------------

function suite:testRelevanceOrderRanksExactBeforePrefix()
    local order = internal.buildRelevanceOrder('Twist')
    self:assertStringContains('(_pageTitle = "Twist") DESC', order, true)
    self:assertStringContains('(Name = "Twist") DESC', order, true)
    self:assertStringContains('(Name LIKE "Twist%") DESC', order, true)
    self:assertStringContains('(_pageTitle LIKE "Twist%") DESC', order, true)
end

function suite:testRelevanceOrderPutsTheExactPageFirst()
    local order = internal.buildRelevanceOrder('Twist')
    local page  = order:find('(_pageTitle = "Twist")', 1, true)
    local name  = order:find('(Name = "Twist")', 1, true)
    self:assertTrue(page < name, 'the exact page title outranks the exact name')
end

function suite:testRelevanceOrderEscapesWildcards()
    -- The prefix pattern is a LIKE, so a literal % in the query must not become
    -- a wildcard -- the same protection the WHERE clause gets.
    self:assertStringContains('LIKE "100\\% Wooden%"',
        internal.buildRelevanceOrder('100% Wooden'), true)
end

function suite:testRelevanceOrderNilWithoutAQuery()
    -- Nothing to rank by: 'relevance' left selected after the box is cleared has
    -- to fall through to the name sort, not order every row by four comparisons
    -- against an empty string.
    self:assertEquals(nil, internal.buildRelevanceOrder(''))
    self:assertEquals(nil, internal.buildRelevanceOrder(nil))
end

-- ---------------------------------------------------------------------------
-- Search scope — whether a hit on what the attraction USED to be counts.
--
-- buildCurrentMatchExpr and buildCurrentMissExpr both consult canonicalTitle,
-- which is a live redirect lookup, so these assert the column predicates rather
-- than the whole string: the redirect arm is present or absent depending on the
-- wiki, and is not what is under test.
-- ---------------------------------------------------------------------------

local function searchConfig()
    local cfg = baseConfig()
    cfg.filters = { { type = 'search', columns = { 'Name', 'Park', 'Owner' } } }
    return cfg
end

function suite:testSearchScopeDefaultsToBoth()
    self:assertEquals('both', internal.searchScope({}))
    self:assertEquals('both', internal.searchScope({ q_scope = '' }))
    self:assertEquals('both', internal.searchScope({ q_scope = 'anything else' }))
    self:assertEquals('both', internal.searchScope(nil))
end

function suite:testSearchScopeAcceptsTheTwoNarrowings()
    self:assertEquals('current',  internal.searchScope({ q_scope = 'current' }))
    self:assertEquals('formerly', internal.searchScope({ q_scope = 'formerly' }))
end

function suite:testSearchColumnsComeFromTheConfig()
    local cols = internal.searchColumns(searchConfig())
    self:assertEquals('Name,Park,Owner', table.concat(cols, ','))
end

function suite:testSearchColumnsFallBackWithoutASearchFilter()
    self:assertEquals('Name,Park', table.concat(internal.searchColumns(baseConfig()), ','))
end

function suite:testCurrentMatchExprCoversEverySearchColumn()
    local expr = internal.buildCurrentMatchExpr('Twist', searchConfig())
    self:assertStringContains('Name LIKE "%Twist%"',     expr, true)
    self:assertStringContains('Park LIKE "%Twist%"',     expr, true)
    self:assertStringContains('Owner LIKE "%Twist%"',    expr, true)
end

function suite:testCurrentMatchExprNilWithoutAQuery()
    self:assertEquals(nil, internal.buildCurrentMatchExpr('', searchConfig()))
    self:assertEquals(nil, internal.buildCurrentMatchExpr(nil, searchConfig()))
end

function suite:testCurrentMissExprIsNullSafe()
    -- `NOT (Name LIKE ...)` is NULL, not true, on a row whose Name is NULL, so a
    -- bare NOT would drop exactly the sparse rows a past-only search exists to
    -- surface. Each column has to carry its own IS NULL arm.
    local expr = internal.buildCurrentMissExpr('Twist', searchConfig())
    self:assertStringContains('(Name IS NULL OR Name NOT LIKE "%Twist%")',         expr, true)
    self:assertStringContains('(Park IS NULL OR Park NOT LIKE "%Twist%")',         expr, true)
    self:assertStringContains('(Owner IS NULL OR Owner NOT LIKE "%Twist%")',       expr, true)
end

function suite:testCurrentMissExprIsAConjunction()
    -- Missing on every column, not on any one of them.
    local expr = internal.buildCurrentMissExpr('Twist', searchConfig())
    self:assertStringContains('") AND (', expr, true)
    self:assertNotStringContains('") OR (', expr, true,
        'the arms of the miss expression are ANDed, not ORed')
end

function suite:testCurrentMissExprEscapesWildcards()
    self:assertStringContains('NOT LIKE "%100\\% Wooden%"',
        internal.buildCurrentMissExpr('100% Wooden', searchConfig()), true)
end

function suite:testRelevanceOrderRanksStillMatchingFirst()
    -- The reported fault: "flamingo land" opened on four rides that had LEFT
    -- Flamingo Land, because a past-spell hit tied with everything else on all
    -- four name terms and the alphabet decided the top of the page.
    local order   = internal.buildRelevanceOrder('Twist', searchConfig())
    local current = order:find('Name LIKE "%Twist%"', 1, true)
    local exact   = order:find('(_pageTitle = "Twist")', 1, true)
    self:assertTrue(current ~= nil, 'the still-matching term is in the order')
    self:assertTrue(current < exact, 'it outranks every term that a past hit ties on')
end

function suite:testRelevanceOrderWithoutAConfigIsUnchanged()
    -- The four name terms are all a caller without a config can rank by; adding
    -- a current-match term built from default columns would rank by a question
    -- the WHERE never asked.
    local order = internal.buildRelevanceOrder('Twist')
    self:assertStringContains('(_pageTitle = "Twist") DESC', order, true)
    self:assertNotStringContains('Name LIKE "%Twist%"', order, true)
end

-- ---------------------------------------------------------------------------
-- normaliseName
-- ---------------------------------------------------------------------------

function suite:testNormaliseNameBasic()
    self:assertEquals('Nemesis', internal.normaliseName('Nemesis'))
end

function suite:testNormaliseNameStripsItalics()
    self:assertEquals('Nemesis', internal.normaliseName("''Nemesis''"))
end

function suite:testNormaliseNameNilReturnsUnknown()
    self:assertEquals('Unknown', internal.normaliseName(nil))
end

function suite:testNormaliseNameBlankReturnsUnknown()
    self:assertEquals('Unknown', internal.normaliseName(''))
end

function suite:testNormaliseNameUnknownStringReturnsUnknown()
    self:assertEquals('Unknown', internal.normaliseName('unknown'))
    self:assertEquals('Unknown', internal.normaliseName('UNKNOWN'))
end

function suite:testNormaliseNameTrimsWhitespace()
    self:assertEquals('Nemesis', internal.normaliseName('  Nemesis  '))
end

-- ---------------------------------------------------------------------------
-- stripLinks
--
-- Corrected versus the previous version of this suite: the real function
-- strips Cargo's UNIQ template-marker artifacts and does NOT strip HTML
-- tags. The previous stub had this backwards, so testStripLinksHtmlTags
-- below now asserts the real behaviour instead of the stub's incorrect
-- behaviour.
-- ---------------------------------------------------------------------------

function suite:testStripLinksPlainText()
    self:assertEquals('Vekoma', internal.stripLinks('Vekoma'))
end

function suite:testStripLinksSimpleWikilink()
    self:assertEquals('Vekoma', internal.stripLinks('[[Vekoma]]'))
end

function suite:testStripLinksWikilinkWithLabel()
    self:assertEquals('Vekoma Rides', internal.stripLinks('[[Vekoma|Vekoma Rides]]'))
end

function suite:testStripLinksDoesNotStripHtmlTags()
    -- The real function has no HTML-tag-stripping step; only wikitext
    -- link/bold/italic markup and UNIQ markers are removed.
    self:assertEquals('<i>Vekoma</i>', internal.stripLinks('<i>Vekoma</i>'))
end

function suite:testStripLinksStripsUniqMarkers()
    -- Cargo sometimes leaves UNIQ--templatestyles-...-QINU artifacts in
    -- field values; the real function strips these, quote-wrapping and all.
    local result = internal.stripLinks('Vekoma "" UNIQ--templatestyles-00000001-QINU ""')
    self:assertEquals('Vekoma', result)
end

function suite:testStripLinksStripsBoldItalic()
    self:assertEquals('Vekoma', internal.stripLinks("'''Vekoma'''"))
    self:assertEquals('Vekoma', internal.stripLinks("''Vekoma''"))
end

function suite:testStripLinksNilReturnsNil()
    self:assertEquals(nil, internal.stripLinks(nil))
end

function suite:testStripLinksEmptyReturnsNil()
    self:assertEquals(nil, internal.stripLinks(''))
end

-- ---------------------------------------------------------------------------
-- normaliseOptionValue
-- ---------------------------------------------------------------------------

function suite:testNormaliseOptionValuePlainText()
    self:assertDeepEquals({ 'Steel' }, internal.normaliseOptionValue('Steel'))
end

function suite:testNormaliseOptionValueSingleWikilink()
    -- A single bracketed link with no second link is treated as plain text
    -- (not split as a multi-value list), per the real function's linkCount
    -- >= 2 check.
    local result = internal.normaliseOptionValue('[[Steel (material)|Steel]]')
    self:assertEquals(1, #result)
end

function suite:testNormaliseOptionValueMultipleWikilinks()
    local result = internal.normaliseOptionValue('[[Steel]][[Wooden]]')
    self:assertDeepEquals({ 'Steel', 'Wooden' }, result)
end

function suite:testNormaliseOptionValueEmptyReturnsEmptyArray()
    self:assertDeepEquals({}, internal.normaliseOptionValue(''))
end

function suite:testNormaliseOptionValueNilReturnsEmptyArray()
    self:assertDeepEquals({}, internal.normaliseOptionValue(nil))
end

-- ---------------------------------------------------------------------------
-- ucfirst
-- ---------------------------------------------------------------------------

function suite:testUcfirstBasic()
    self:assertEquals('Steel', internal.ucfirst('steel'))
end

function suite:testUcfirstAlreadyCapitalised()
    self:assertEquals('Steel', internal.ucfirst('Steel'))
end

function suite:testUcfirstEmptyString()
    self:assertEquals('', internal.ucfirst(''))
end

function suite:testUcfirstNil()
    self:assertEquals(nil, internal.ucfirst(nil))
end

-- ---------------------------------------------------------------------------
-- isDefunctStatus
-- ---------------------------------------------------------------------------

function suite:testIsDefunctStatusTrue()
    self:assertTrue(internal.isDefunctStatus('defunct'))
    self:assertTrue(internal.isDefunctStatus('Defunct'))
    self:assertTrue(internal.isDefunctStatus('unknown'))
    self:assertTrue(internal.isDefunctStatus('cancelled'))
end

function suite:testIsDefunctStatusFalse()
    self:assertFalse(internal.isDefunctStatus('operating'))
    self:assertFalse(internal.isDefunctStatus('standing but not operating'))
end

function suite:testIsDefunctStatusEmptyOrNilIsDefunct()
    self:assertTrue(internal.isDefunctStatus(nil))
    self:assertTrue(internal.isDefunctStatus(''))
end

-- ---------------------------------------------------------------------------
-- argKey derivation
-- ---------------------------------------------------------------------------

function suite:testListArgKeyFromColumns()
    self:assertEquals('manufacturer', internal.listArgKey({ columns = { 'Manufacturer' } }))
end

function suite:testListArgKeyExplicit()
    self:assertEquals('type', internal.listArgKey({ columns = { 'Category1' }, argKey = 'type' }))
end

function suite:testRangeArgKeyLowercase()
    self:assertEquals('height',     internal.rangeArgKey({ column = 'Height' }))
    self:assertEquals('opened',     internal.rangeArgKey({ column = 'Opened' }))
    self:assertEquals('inversions', internal.rangeArgKey({ column = 'Inversions' }))
end

-- ---------------------------------------------------------------------------
-- filtersOfType
-- ---------------------------------------------------------------------------

function suite:testFiltersOfTypeReturnsOnlyMatching()
    local cfg = {
        filters = {
            { type = 'list',  columns = { 'Manufacturer' } },
            { type = 'range', column  = 'Height' },
            { type = 'list',  columns = { 'Category1' } },
        }
    }
    local result = internal.filtersOfType(cfg, 'list')
    self:assertEquals(2, #result)
end

function suite:testFiltersOfTypeEmptyWhenNoMatch()
    local cfg = { filters = { { type = 'range', column = 'Height' } } }
    self:assertEquals(0, #internal.filtersOfType(cfg, 'status'))
end

function suite:testFiltersOfTypeHandlesMissingFiltersKey()
    self:assertEquals(0, #internal.filtersOfType({}, 'list'))
end

-- ---------------------------------------------------------------------------
-- buildFormerStatusClause / buildColMatchClause
--
-- These build SQL fragments; tested for structural correctness (escaping,
-- termination of LIKE patterns) rather than against a live database.
-- ---------------------------------------------------------------------------

function suite:testBuildFormerStatusClauseNilWhenAbsent()
    self:assertEquals(nil, internal.buildFormerStatusClause({}))
end

function suite:testBuildFormerStatusClauseEscapesAndLowercases()
    local result = internal.buildFormerStatusClause({ formerStatuses = { 'Defunct' } })
    self:assertStringContains('defunct', result, true,
        'formerStatuses values should be lowercased before being placed in the clause')
end

function suite:testBuildColMatchClauseNilWhenEmpty()
    self:assertEquals(nil, internal.buildColMatchClause({}, {}))
    self:assertEquals(nil, internal.buildColMatchClause({ 'Manufacturer' }, {}))
    self:assertEquals(nil, internal.buildColMatchClause({}, { 'Vekoma' }))
end

function suite:testBuildColMatchClauseUsesCoalesce()
    local result = internal.buildColMatchClause({ 'Manufacturer' }, { 'Vekoma' })
    self:assertStringContains('COALESCE(Manufacturer', result, true,
        'buildColMatchClause should wrap the column in COALESCE for NULL-safety under NOT')
end

-- ---------------------------------------------------------------------------
-- escapeLikePattern
--
-- This module's filter values and search input ultimately reach several
-- LIKE clauses (buildColMatchClause, buildHistoryInList,
-- fetchPastLocationMatches, the status/list filters in buildWhere, and
-- the main search box). A value containing a literal % or _ -- e.g. a
-- ride named "100% Wooden" or "Go_Kart Track" -- must have that character
-- escaped so LIKE matches it literally rather than treating it as a
-- wildcard.
-- ---------------------------------------------------------------------------

function suite:testEscapeLikePatternEscapesPercent()
    self:assertEquals('100\\% Wooden', internal.escapeLikePattern('100% Wooden'))
end

function suite:testEscapeLikePatternEscapesUnderscore()
    self:assertEquals('Go\\_Kart Track', internal.escapeLikePattern('Go_Kart Track'))
end

function suite:testEscapeLikePatternAlsoRunsSanitiseInputAndEscapeSql()
    -- escapeLikePattern should still strip SQL comment markers/semicolons
    -- (via sanitiseInput) and escape quotes (via escapeSql), in addition
    -- to the new wildcard escaping -- it adds a capability, it doesn't
    -- replace the existing ones.
    local result = internal.escapeLikePattern('Vekoma"Rides--drop table;')
    self:assertNotStringContains('--', result, true)
    self:assertNotStringContains(';', result, true)
    self:assertStringContains('\\"', result, true,
        'double quotes should still be escaped')
end

function suite:testEscapeLikePatternPlainStringUnchanged()
    self:assertEquals('Vekoma', internal.escapeLikePattern('Vekoma'))
end

-- ---------------------------------------------------------------------------
-- Wildcard escaping must not leak into exact-match positions
--
-- buildFormerStatusClause and buildColMatchClause each build a clause
-- containing BOTH an exact-match comparison (Column = "value") and one
-- or more LIKE patterns from the SAME input value. These two positions
-- need different escaping: the exact-match side must not have % or _
-- escaped (MySQL does not interpret \% specially outside a LIKE pattern,
-- so escaping it there would compare against the wrong literal string),
-- while the LIKE side must. These tests confirm both sides are escaped
-- correctly and independently, since this is the kind of distinction
-- that's easy to lose if a future edit collapses back to one shared
-- escaped variable for both positions.
-- ---------------------------------------------------------------------------

function suite:testBuildFormerStatusClauseExactMatchSideIsNotWildcardEscaped()
    local result = internal.buildFormerStatusClause({ formerStatuses = { '100% Defunct' } })
    self:assertStringContains('Status = "100% defunct"', result, true,
        'the exact-match comparison should contain the literal %, not an escaped \\%')
end

function suite:testBuildFormerStatusClauseLikeSideIsWildcardEscaped()
    local result = internal.buildFormerStatusClause({ formerStatuses = { '100% Defunct' } })
    self:assertStringContains('LIKE "[[100\\% defunct|%"', result, true,
        'the LIKE comparison should contain an escaped \\%, not the bare wildcard-interpreted %')
end

function suite:testBuildColMatchClauseExactMatchSideIsNotWildcardEscaped()
    local result = internal.buildColMatchClause({ 'Manufacturer' }, { '100% Wooden' })
    self:assertStringContains('COALESCE(Manufacturer,"") = "100% Wooden"', result, true,
        'the exact-match comparison should contain the literal %, not an escaped \\%')
end

function suite:testBuildColMatchClauseLikeSideIsWildcardEscaped()
    local result = internal.buildColMatchClause({ 'Manufacturer' }, { '100% Wooden' })
    self:assertStringContains('LIKE "%[[100\\% Wooden]]%"', result, true,
        'the LIKE comparison should contain an escaped \\%, not the bare wildcard-interpreted %')
end

-- ---------------------------------------------------------------------------
-- Row thumbnails: article image, then the documented lead photo, then the
-- placeholder. The batched lookup itself needs Cargo and so is not tested here;
-- these cover which of the three a row ends up with.
-- ---------------------------------------------------------------------------

local function imageConfig()
    local cfg = baseConfig()
    cfg.image = { column = 'Image', fallback = 'File:WikimediaUI-Image-ltr.svg' }
    return cfg
end

function suite:testMissingImageTitlesListsOnlyImagelessRows()
    local rows = {
        { _pageTitle = 'Has One',  Image = 'Has one.jpg' },
        { _pageTitle = 'Has None', Image = '' },
        { _pageTitle = 'Also None' },
    }
    local missing = internal.missingImageTitles(rows, imageConfig())
    self:assertEquals(2, #missing, 'only the rows with no Image= need looking up')
    self:assertEquals('Has None', missing[1])
    self:assertEquals('Also None', missing[2])
end

function suite:testMissingImageTitlesEmptyWhenBrowserHasNoImageColumn()
    local cfg = baseConfig()
    cfg.image = false
    local missing = internal.missingImageTitles({ { _pageTitle = 'Any', Image = '' } }, cfg)
    self:assertEquals(0, #missing, 'no image column, nothing to look up')
end

function suite:testRowImagePrefersTheArticlesOwnImage()
    local image, placeholder = internal.resolveRowImage(
        { _pageTitle = 'Nemesis', Image = 'Nemesis 2019.jpg' },
        imageConfig(),
        { Nemesis = 'File:Nemesis documented.jpg' })
    self:assertEquals('Nemesis 2019.jpg', image, 'a hand-picked image always wins')
    self:assertFalse(placeholder)
end

function suite:testRowImageFallsBackToTheDocumentedPhoto()
    local image, placeholder = internal.resolveRowImage(
        { _pageTitle = 'Nemesis', Image = '' },
        imageConfig(),
        { Nemesis = 'File:Nemesis documented.jpg' })
    self:assertEquals('File:Nemesis documented.jpg', image,
        'no Image= on the article: the Images table supplies one')
    self:assertFalse(placeholder,
        'a real photo must not be flagged as the placeholder')
end

function suite:testRowImageFallsThroughToPlaceholder()
    local image, placeholder = internal.resolveRowImage(
        { _pageTitle = 'Undocumented', Image = '' },
        imageConfig(),
        {})
    self:assertEquals('File:WikimediaUI-Image-ltr.svg', image)
    self:assertTrue(placeholder, 'nothing to show: the stand-in is flagged as such')
end

function suite:testRowImageNilWhenBrowserHasNoImageColumn()
    local cfg = baseConfig()
    cfg.image = false
    local image, placeholder = internal.resolveRowImage(
        { _pageTitle = 'Any', Image = 'Any.jpg' }, cfg, {})
    self:assertTrue(image == nil, 'no image column, no image')
    self:assertFalse(placeholder)
end

-- splitList and quoteList moved to Module:CargoUtils; their tests live in
-- Module:CargoUtils/testcases.

return suite
