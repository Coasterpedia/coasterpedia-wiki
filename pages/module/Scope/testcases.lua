-- Module:Scope/testcases
-- ScribuntoUnit test suite for Module:Scope.
-- Run: python3 tools/test_lua.py Scope

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Scope			= require("Module:Scope")

-- ---------------------------------------------------------------------------
-- Cargo mock
--
-- Only the page-valued dimensions (park, manufacturer) read Cargo, and only
-- to resolve redirects. Everything else must construct and emit SQL without
-- touching the database at all, which several tests below assert directly.
--
-- Module:Scope reaches Cargo through Module:CargoUtils, which calls
-- cargo.query(...) fresh each time, so replacing the .query FUNCTION on the
-- shared table is picked up by the module under test. Always restore, even on
-- the failure path, so a mock cannot leak between tests.
-- ---------------------------------------------------------------------------

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

--- Mock returning the given _pageData titles for any findAllTitlesForPage call,
--- and counting how many queries were made.
local function titlesMock(titles)
	local state = { count = 0 }
	state.fn = function()
		state.count = state.count + 1
		local rows = {}
		for _, t in ipairs(titles) do table.insert(rows, { PageTitle = t }) end
		return rows
	end
	return state
end

-- ---------------------------------------------------------------------------
-- The empty scope -- Coasterpedia:Statistics
-- ---------------------------------------------------------------------------

function suite:testEmptyScopeIsEmpty()
	self:assertEquals(true, Scope.new():isEmpty())
	self:assertEquals(true, Scope.new({}):isEmpty())
end

function suite:testEmptyScopeConstrainsNothing()
	local s = Scope.new()
	self:assertEquals(nil, s:where('Roller_Coasters'))
	self:assertEquals(nil, s:where('Rides'))
	self:assertEquals(nil, s:where('Water_Slides'))
	self:assertEquals(nil, s:where('Amusement_Parks'))
end

function suite:testEmptyScopeReachesEveryTable()
	self:assertEquals(4, #Scope.new():tables())
	self:assertEquals(3, #Scope.new():tables({ attractionsOnly = true }))
end

function suite:testEmptyScopeLabel()
	self:assertEquals('the wiki', Scope.new():label())
end

function suite:testEmptyScopeQueriesNothing()
	local mock = titlesMock({})
	runWithMock(mock.fn, function()
		local s = Scope.new()
		s:where('Roller_Coasters')
		s:tables()
		s:label()
	end)
	self:assertEquals(0, mock.count)
end

-- ---------------------------------------------------------------------------
-- Value-matched dimensions
-- ---------------------------------------------------------------------------

function suite:testCountryMatchesBareValueAndWikilink()
	-- Country is a Wikitext string and is stored both ways across the wiki, so
	-- all three arms have to be present or a page stored as [[Germany]] is lost.
	local where = Scope.new({ country = 'Germany' }):where('Roller_Coasters')
	self:assertStringContains('Country = "Germany"', where, true)
	self:assertStringContains('Country LIKE "[[Germany]]"', where, true)
	self:assertStringContains('Country LIKE "[[Germany|%"', where, true)
end

function suite:testCountryScopeAppliesToParks()
	self:assertEquals(true, Scope.new({ country = 'Germany' }):appliesTo('Amusement_Parks'))
end

function suite:testValueDimensionsQueryNothing()
	local mock = titlesMock({})
	runWithMock(mock.fn, function()
		Scope.new({ country = 'Germany', state = 'Bavaria' }):where('Rides')
	end)
	self:assertEquals(0, mock.count)
end

-- ---------------------------------------------------------------------------
-- Table applicability
-- ---------------------------------------------------------------------------

function suite:testManufacturerScopeExcludesParks()
	-- Amusement_Parks has no Manufacturer column, and an unknown field kills a
	-- whole Cargo query silently -- so this must be declared, never discovered.
	local mock = titlesMock({ 'Mack Rides' })
	runWithMock(mock.fn, function()
		local s = Scope.new({ manufacturer = 'Mack Rides' })
		self:assertEquals(false, s:appliesTo('Amusement_Parks'))
		self:assertEquals(nil, s:where('Amusement_Parks'))
		self:assertEquals(3, #s:tables())
	end)
end

function suite:testUnknownTableNeverApplies()
	local s = Scope.new({ country = 'Germany' })
	self:assertEquals(false, s:appliesTo('Nonsense'))
	self:assertEquals(nil, s:where('Nonsense'))
end

function suite:testTablesAreReturnedInVocabularyOrder()
	local names = {}
	for _, e in ipairs(Scope.new():tables()) do table.insert(names, e.name) end
	self:assertDeepEquals(
		{ 'Roller_Coasters', 'Rides', 'Water_Slides', 'Amusement_Parks' }, names)
end

-- ---------------------------------------------------------------------------
-- Page-valued dimensions
-- ---------------------------------------------------------------------------

function suite:testManufacturerMatchesEveryTitleThePageAnswersTo()
	-- A moved manufacturer is still cited under its old title by other
	-- articles; without redirect titles in the clause the tally reads zero.
	local mock = titlesMock({ 'Mack Rides', 'Mack Rides GmbH' })
	runWithMock(mock.fn, function()
		local where = Scope.new({ manufacturer = 'Mack Rides' }):where('Roller_Coasters')
		self:assertStringContains('[[Mack Rides]]', where, true)
		self:assertStringContains('[[Mack Rides GmbH]]', where, true)
		self:assertStringContains('COALESCE(Manufacturer,"")', where, true)
	end)
end

function suite:testTitlesAreResolvedOncePerScope()
	local mock = titlesMock({ 'Mack Rides' })
	runWithMock(mock.fn, function()
		local s = Scope.new({ manufacturer = 'Mack Rides' })
		s:where('Roller_Coasters')
		s:where('Rides')
		s:where('Water_Slides')
	end)
	self:assertEquals(1, mock.count)
end

function suite:testParkIsAWikilinkOnAttractionsAndATitleOnParks()
	local mock = titlesMock({ 'Europa-Park' })
	runWithMock(mock.fn, function()
		local s = Scope.new({ park = 'Europa-Park' })
		self:assertStringContains('COALESCE(Park,"")', s:where('Roller_Coasters'), true)
		self:assertEquals('_pageName = "Europa-Park"', s:where('Amusement_Parks'))
	end)
end

-- ---------------------------------------------------------------------------
-- Temporal dimension
-- ---------------------------------------------------------------------------

--- A year takes a row only when its whole range is inside the year, and never an
--- approximate date (Scope.dateInYears).
local IN_1975 = '(Opened_EDTF NOT LIKE "%~%" AND Opened_EDTF NOT LIKE "%?%")'
	.. ' AND YEAR(Opened_Earliest) >= 1975 AND YEAR(Opened_Latest) <= 1975'

function suite:testYearTakesOnlyDatesCertainlyInIt()
	self:assertEquals(IN_1975, Scope.new({ year = 1975 }):where('Rides'))
end

function suite:testYearCoercesAStringArgument()
	-- Page args arrive as strings from {{#invoke:}}.
	self:assertEquals(IN_1975, Scope.new({ year = '1975' }):where('Rides'))
end

function suite:testNonNumericYearIsDropped()
	self:assertEquals(nil, Scope.new({ year = 'soon' }):where('Rides'))
end

-- ---------------------------------------------------------------------------
-- Composition
-- ---------------------------------------------------------------------------

function suite:testEmptyStringIsNotADimension()
	-- An unsupplied template parameter arrives as '' rather than nil.
	self:assertEquals(true, Scope.new({ country = '' }):isEmpty())
end

function suite:testDimensionsAreAndJoinedInStableOrder()
	-- Stable order keeps the emitted SQL deterministic between parses.
	local where = Scope.new({ country = 'Germany', year = 1975 }):where('Roller_Coasters')
	self:assertStringContains(' AND ', where, true)
	local country = string.find(where, 'Country', 1, true)
	local year	  = string.find(where, 'YEAR(', 1, true)
	self:assertEquals(true, country < year)
end

function suite:testLabelReadsInOrder()
	self:assertEquals('Germany, 1975', Scope.new({ country = 'Germany', year = 1975 }):label())
end

-- ---------------------------------------------------------------------------
-- DR-004 §11: lists, products, families, the namespace guard
-- ---------------------------------------------------------------------------

function suite:testStatusListOrsItsValues()
	local w = Scope.new({ status = { 'operating', 'standing but not operating' } }):where('Rides')
	self:assertStringContains('(Status = "operating"', w, true)
	self:assertStringContains(' OR (Status = "standing but not operating"', w, true)
end

function suite:testProductIsAListOnEveryAttractionTable()
	local s = Scope.new({ product = 'Volare' }):withTitles('Volare', { 'Volare', 'Volare (Zamperla)' })
	for _, t in ipairs({ 'Roller_Coasters', 'Rides', 'Water_Slides' }) do
		self:assertStringContains('Product HOLDS LIKE "%[[Volare]]%"', s:where(t), true)
		self:assertStringContains('[[Volare (Zamperla)]]', s:where(t), true)
	end
	self:assertEquals(false, s:appliesTo('Amusement_Parks'))
end

function suite:testWithTitlesMeansNoLookup()
	local calls = 0
	runWithMock(function() calls = calls + 1; return {} end, function()
		Scope.new({ product = 'Volare' }):withTitles('Volare', { 'Volare' }):where('Rides')
	end)
	self:assertEquals(0, calls)
end

function suite:testManyPagesResolveInOneQuery()
	local calls = 0
	runWithMock(function()
		calls = calls + 1
		return {
			{ PageTitle = 'A', Target = 'A' },
			{ PageTitle = 'Old A', Target = 'A' },
			{ PageTitle = 'B', Target = 'B' },
		}
	end, function()
		local s = Scope.new({ product = { 'A', 'B', 'C' } })
		local w = s:where('Rides')
		self:assertStringContains('[[Old A]]', w, true)
		-- A page with no _pageData row still matches under its own name.
		self:assertStringContains('[[C]]', w, true)
	end)
	self:assertEquals(1, calls)
end

function suite:testFamiliesSelectOtherKindsOfRow()
	self:assertEquals(3, #Scope.new():tables({ families = { 'product' } }))
	self:assertEquals(1, #Scope.new():tables({ families = { 'stint' } }))
	self:assertEquals(1, #Scope.new():tables({ names = { 'Rides' } }))
	-- The defaults are unchanged by the new tables.
	self:assertEquals(4, #Scope.new():tables())
end

function suite:testFilterAlwaysCarriesTheGuard()
	self:assertEquals('_pageNamespace = 0', Scope.new():filter('Rides'))
	self:assertEquals('Rides._pageNamespace = 0', Scope.new():filter('Rides', 'Rides'))
	self:assertStringContains('AND _pageNamespace = 0', Scope.new({ country = 'Germany' }):filter('Rides'), true)
end

function suite:testManufacturersTakeACountryAndNoState()
	self:assertEquals(true, Scope.new({ country = 'Germany' }):appliesTo('Manufacturers'))
	self:assertEquals(false, Scope.new({ country = 'USA', state = 'Ohio' }):appliesTo('Manufacturers'))
end

function suite:testColumnsAreDeclaredPerTable()
	-- Naming a column a table lacks kills the query, so presence is declared.
	self:assertEquals(true, Scope.entry('Rides').columns.Owner)
	self:assertEquals(nil, Scope.entry('Rides').columns.Operator)
	self:assertEquals(nil, Scope.entry('Water_Slides').columns.Owner)
	self:assertEquals(true, Scope.entry('Water_Slides').columns.Location)
	self:assertEquals(nil, Scope.entry('Amusement_Parks').columns.Park)
	-- A table with nothing declared answers nil rather than raising.
	self:assertEquals(nil, Scope.entry('Manufacturers').columns.Operator)
end

function suite:testListLabel()
	self:assertEquals('operating or defunct', Scope.new({ status = { 'operating', 'defunct' } }):label())
end

-- ---------------------------------------------------------------------------
-- Past stints, joined to their attraction
-- ---------------------------------------------------------------------------

function suite:testStintWhereAndWhenComeFromTheStint()
	local w = Scope.new({ country = 'UK', year = 1991 }):stintFilter('P', 'Roller_Coasters', 'R')
	self:assertStringContains('P.Country = "UK"', w, true)
	self:assertStringContains('YEAR(P.Opened_Earliest) >= 1991', w, true)
	self:assertStringContains('YEAR(P.Opened_Latest) <= 1991', w, true)
	self:assertNotStringContains('R.Country', w, true)
	self:assertNotStringContains('R.Opened', w, true)
end

function suite:testStintWhatItIsComesFromTheAttraction()
	local w = Scope.new({ propulsion = 'alpine', material = 'Wooden', category = 'Kiddie' })
		:stintFilter('P', 'Roller_Coasters', 'R')
	self:assertStringContains('R.Class = "alpine"', w, true)
	self:assertStringContains('R.Track_Material = "Wooden"', w, true)
	self:assertStringContains('R.Category1 LIKE "%Kiddie%"', w, true)
end

function suite:testStintFilterGuardsBothSides()
	local w = Scope.new():stintFilter('P', 'Roller_Coasters', 'R')
	self:assertEquals('P._pageNamespace = 0 AND R._pageNamespace = 0', w)
end

function suite:testStatusAndTravellingCannotBeAskedOfAStint()
	self:assertEquals(false, Scope.new({ status = 'operating' }):appliesToStints('Roller_Coasters'))
	self:assertEquals(false, Scope.new({ travelling = 'yes' }):appliesToStints('Roller_Coasters'))
	self:assertEquals(nil, Scope.new({ status = 'operating' }):stintFilter('P', 'Roller_Coasters', 'R'))
end

function suite:testStintsJoinOnlyToAttractions()
	self:assertEquals(false, Scope.new():appliesToStints('Amusement_Parks'))
	self:assertEquals(true, Scope.new():appliesToStints('Water_Slides'))
	-- Water_Slides has no Class, so a propulsion scope cannot reach its stints.
	self:assertEquals(false, Scope.new({ propulsion = 'roller' }):appliesToStints('Water_Slides'))
end

function suite:testWhereIsUnqualifiedAsBefore()
	self:assertEquals('(Country = "UK" OR Country LIKE "[[UK]]" OR Country LIKE "[[UK|%")',
		Scope.new({ country = 'UK' }):where('Roller_Coasters'))
end

return suite
