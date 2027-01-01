-- Module:Travelling/testcases
-- The executable form of design-system/DR-006-travelling-rule.md. Each fixture
-- is the shape of live rows; the comment says which.

local ScribuntoUnit = require('Module:ScribuntoUnit')
local suite			= ScribuntoUnit.new()
local Travelling	= require('Module:Travelling')

local function classify(park, owner, location)
	return Travelling.classify(park, owner, location)
end

-- ---------------------------------------------------------------------------
-- Rule 1: a travel marker wins over everything
-- ---------------------------------------------------------------------------

function suite:testTravellingLocation()
	local where = classify('Joe White (UK)', '', 'Travelling')
	self:assertEquals('travelling', where.kind)
	self:assertEquals('Joe White (UK)', where.owner)
end

function suite:testLinkedCompanyWithTravelMarkerIsTheShowman()
	-- Rides: [[Gillette Shows]] with Traveling on 37 rows, [[Dreamland Amusements]] on 26.
	local where = classify('[[Gillette Shows]]', '', 'Traveling')
	self:assertEquals('travelling', where.kind)
	self:assertEquals(nil, where.park)
	self:assertEquals('Gillette Shows', where.owner)
end

function suite:testOwnerWinsOverParkTextForTheShowman()
	local where = classify('Joe White (UK)', '[[Jonathan Wheatley]]', 'Travelling')
	self:assertEquals('Jonathan Wheatley', where.owner)
end

function suite:testQualifiersAndTyposStillTravel()
	for _, loc in ipairs({ 'Travelling UK', 'Traveling, Ohio', 'Travelling (stored 1995)',
			'Travelling since 2021', 'Travellng', 'Travellling', 'traveling' }) do
		self:assertEquals('travelling', classify('', 'X', loc).kind, loc)
	end
end

function suite:testCompoundLocationIsNotATravelMarker()
	-- "Motherwell, Scotland / Travelling UK" is a data fix, not a value to match.
	self:assertEquals('park',
		classify("[[M&D's Scotland's Theme Park]]", '', 'Motherwell, Scotland / Travelling UK').kind)
end

function suite:testPlaceholderShowmanIsDropped()
	-- The live Mauritius row: Park = "Owner unknown", Location = Travelling.
	local where = classify('Owner unknown', nil, 'Travelling')
	self:assertEquals('travelling', where.kind)
	self:assertEquals(nil, where.owner)
end

function suite:testTravelMarkerInParkNamesNobody()
	-- Roller_Coasters: Park = "Travelling", nothing else.
	local where = classify('Travelling', nil, nil)
	self:assertEquals('travelling', where.kind)
	self:assertEquals(nil, where.owner)
end

function suite:testLinkedParkBesideATravelMarkerIsNotALoan()
	local where = classify('[[Gillette Shows]]', 'Someone', 'Traveling')
	self:assertEquals('travelling', where.kind)
	self:assertEquals(nil, where.onLoan)
end

-- ---------------------------------------------------------------------------
-- Rule 2: storage is its own state
-- ---------------------------------------------------------------------------

function suite:testStorageWithAShowman()
	-- Rides: Duncan Milner (UK) / In Storage.
	local where = classify('Duncan Milner (UK)', '', 'In Storage')
	self:assertEquals('storage', where.kind)
	self:assertEquals(nil, where.park)
	self:assertEquals('Duncan Milner (UK)', where.owner)
end

function suite:testStorageAtAPark()
	-- A ride bought and stored at a park before it was assembled.
	local where = classify('[[Flamingo Land]]', nil, 'In storage')
	self:assertEquals('storage', where.kind)
	self:assertEquals('Flamingo Land', where.park)
	self:assertEquals(nil, where.owner)
end

function suite:testStorageAtAParkWithAnOwnerIsNotALoan()
	-- Storage keeps precedence; the owner is carried, not read as a loan.
	local where = classify('[[Flamingo Land]]', 'Joe White', 'In storage')
	self:assertEquals('storage', where.kind)
	self:assertEquals('Flamingo Land', where.park)
	self:assertEquals('Joe White', where.owner)
	self:assertEquals(nil, where.onLoan)
end

function suite:testStorageNamesAPlaceAfterAComma()
	self:assertEquals('Middle East', classify('', 'X', 'In storage, Middle East').place)
	self:assertEquals(nil, classify('', 'X', 'In storage - restoration').place)
	self:assertEquals('storage', classify('', 'X', 'Stored').kind)
end

-- ---------------------------------------------------------------------------
-- Rule 3: at a park, and on loan to one
-- ---------------------------------------------------------------------------

function suite:testLinkedParkWithoutLocation()
	-- 37 coasters, 18 rides and 11 past locations have no Location.
	local where = classify('[[Alton Towers]]', nil, nil)
	self:assertEquals('park', where.kind)
	self:assertEquals('Alton Towers', where.park)
	self:assertEquals(nil, where.owner)
	self:assertEquals(false, where.onLoan)
end

function suite:testLinkedParkWithAnOwnerIsOnLoan()
	-- Rides: a showman's ride stationed at a park, Darran Church on 6 rows.
	local where = classify('[[Pleasurewood Hills]]', 'Darran Church', nil)
	self:assertEquals('park', where.kind)
	self:assertEquals('Pleasurewood Hills', where.park)
	self:assertEquals('Darran Church', where.owner)
	self:assertEquals(true, where.onLoan)
	self:assertEquals(true, classify('[[Clarence Pier]]', '[[Parkware Limited|Bembom Rides]]', 'Southsea').onLoan)
end

function suite:testParkNamingItselfIsNotALoan()
	self:assertEquals(false, classify('[[Flamingo Land]]', '[[Flamingo Land|Flamingo Land Resort]]', nil).onLoan)
	self:assertEquals(false, classify('[[Flamingo Land]]', 'Flamingo Land', nil).onLoan)
end

function suite:testPlaceholderOwnerIsNotALoan()
	local where = classify('[[Alton Towers]]', 'Owner unknown', nil)
	self:assertEquals(nil, where.owner)
	self:assertEquals(false, where.onLoan)
end

-- ---------------------------------------------------------------------------
-- Rules 4-5: standalone
-- ---------------------------------------------------------------------------

function suite:testStandaloneKeywordWinsOverAnEmptyLocation()
	local where = classify('Standalone', nil, nil)
	self:assertEquals('standalone', where.kind)
	self:assertEquals('standalone', classify('stand alone', nil, 'Las Vegas').kind)
	self:assertEquals('Las Vegas', classify('Stand alone', nil, 'Las Vegas').place)
end

function suite:testUnlinkedVenueWithAPlace()
	-- Roller_Coasters: Llandudno Snowsports Centre / Great Orme, Llandudno, Wales.
	local where = classify('Llandudno Snowsports Centre', nil, 'Great Orme, Llandudno, Wales')
	self:assertEquals('standalone', where.kind)
	self:assertEquals('Llandudno Snowsports Centre', where.venue)
	self:assertEquals('Great Orme, Llandudno, Wales', where.place)
	self:assertEquals(nil, where.owner)
end

-- ---------------------------------------------------------------------------
-- Rules 6-7 and placeholders
-- ---------------------------------------------------------------------------

function suite:testShowmanWithNoLocationTravels()
	-- Rides: Malcolm Dixon (UK) with no Location; coasters: Guevar.
	self:assertEquals('travelling', classify('Malcolm Dixon (UK)', '', '').kind)
	self:assertEquals('travelling', classify('', '[[Iconic Midway Rides]]', '').kind)
end

function suite:testACountryAloneIsNotAPlace()
	-- Roller_Coasters: Owner [[Oscar Bruch]], Location Germany.
	local where = classify('', '[[Oscar Bruch]]', 'Germany')
	self:assertEquals('travelling', where.kind)
	self:assertEquals('Oscar Bruch', where.owner)
end

function suite:testPlaceholdersAreUnknown()
	-- Past locations: ''unknown'' / ''unknown'' on 120 rows, ''unknown'' / USA on
	-- 51, USA / USA on 32.
	self:assertEquals('unknown', classify("''unknown''", '', "''unknown''").kind)
	self:assertEquals('unknown', classify("''unknown''", '', 'USA').kind)
	self:assertEquals('unknown', classify('USA', '', 'USA').kind)
	self:assertEquals('unknown', classify('France', nil, nil).kind)
end

function suite:testShipIsAPlace()
	self:assertEquals('standalone', classify('Carnival Dream', nil, 'ship').kind)
end

function suite:testNothingIsUnknown()
	self:assertEquals('unknown', classify(nil, nil, nil).kind)
	self:assertEquals('unknown', classify('', '', '').kind)
end

-- ---------------------------------------------------------------------------
-- Projections
-- ---------------------------------------------------------------------------

function suite:testSpellIsParkOrOwnerNeverBoth()
	-- A loaned ride's photos file under the park it stands at.
	local park, owner = Travelling.spell('[[Pleasurewood Hills]]', 'Darran Church', nil)
	self:assertEquals('Pleasurewood Hills', park)
	self:assertEquals(nil, owner)
	park, owner = Travelling.spell('[[Gillette Shows]]', '', 'Traveling')
	self:assertEquals(nil, park)
	self:assertEquals('Gillette Shows', owner)
	park, owner = Travelling.spell('Llandudno Snowsports Centre', nil, 'Llandudno')
	self:assertEquals(nil, park)
	self:assertEquals(nil, owner)
end

function suite:testLabels()
	self:assertEquals('Travelling (Billy Irvin)',
		Travelling.label('', '[[Billy Irvin (UK)|Billy Irvin]]', '', 'UK'))
	self:assertEquals('Traveling (Some Company)', Travelling.label('', 'Some Company', '', 'USA'))
	self:assertEquals('Travelling', Travelling.label('Owner unknown', nil, 'Travelling', 'Mauritius'))
	self:assertEquals('In storage at Flamingo Land',
		Travelling.label('[[Flamingo Land]]', nil, 'In storage', 'UK'))
	self:assertEquals('In storage in Middle East (X)', Travelling.label('', 'X', 'In storage, Middle East'))
	self:assertEquals('In storage (Duncan Milner (UK))', Travelling.label('Duncan Milner (UK)', '', 'In Storage'))
	self:assertEquals('Alton', Travelling.label('[[Alton Towers|Alton]]', nil, nil, 'UK'))
	self:assertEquals('Pleasurewood Hills (on loan from Darran Church)',
		Travelling.label('[[Pleasurewood Hills]]', 'Darran Church', nil, 'UK'))
	self:assertEquals('Brighton Pier (Some Company)', Travelling.label('', 'Some Company', 'Brighton Pier', 'UK'))
	self:assertEquals('Kuta, Bali', Travelling.label('Standalone', nil, 'Kuta, Bali'))
	self:assertEquals(nil, Travelling.label('', '', '', 'UK'))
end

-- ---------------------------------------------------------------------------
-- The SQL twin
-- ---------------------------------------------------------------------------

function suite:testClauseOnlyForTablesThatCanExpressIt()
	self:assertEquals(nil, Travelling.clause('Water_Slides'))
	self:assertEquals(nil, Travelling.clause('Amusement_Parks'))
	self:assertEquals(true, Travelling.supports('Rides'))
end

function suite:testClauseMatchesAPrefixAndReadsPlaceholdersAsEmpty()
	local where = Travelling.clause('Rides')
	self:assertStringContains('Location LIKE "travel%"', where, true)
	self:assertNotStringContains('"%travel%"', where, true)
	-- Listed lower-cased; the collation ignores case.
	self:assertStringContains("'germany'", where, true)
	self:assertStringContains("'\\'\\'unknown\\'\\''", where, true)
	self:assertNotStringContains("'ship'", where, true)
end

function suite:testClauseReadsTheOwnerColumn()
	local where = Travelling.clause('Roller_Coasters')
	self:assertStringContains('Owner IS NULL', where, true)
	self:assertNotStringContains('Operator', where, true)
end

function suite:testClauseIsStableBetweenCalls()
	self:assertEquals(Travelling.clause('Rides'), Travelling.clause('Rides'))
end

return suite
