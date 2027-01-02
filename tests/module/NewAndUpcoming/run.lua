require( 'env_extra' )

local M   = dofile( '../NewAndUpcoming.lua' )
local FIX = dofile( 'fixtures.lua' )

local failures, checks = 0, 0
local function check( label, cond, detail )
	checks = checks + 1
	if not cond then
		failures = failures + 1
		print( 'FAIL  ' .. label .. ( detail and ( '\n      ' .. detail ) or '' ) )
	else
		print( 'ok    ' .. label )
	end
end

local function contains( haystack, needle )
	return haystack:find( needle, 1, true ) ~= nil
end

--- Every subtitle a card rendered, in order. Asserting on these rather than on
--- the whole card keeps a maker check from tripping over a page title like
--- "Unknown (Salitre Magico Vekoma Whirlwind)", which names a manufacturer in
--- the title itself.
local function subtitlesOf( card )
	local out = {}
	for text in card:gmatch( 'home%-list__subtitle">(.-)</div>' ) do
		out[ #out + 1 ] = text
	end
	return out
end

--------------------------------------------------------------------------------
-- Fixtures: the live rows from all three cards, plus the awkward cases. SERVE
-- (env_extra) answers each source table's query from the matching key, so a
-- card runs its real four-query shape rather than one call answered once.
--------------------------------------------------------------------------------

LEAD_FILES = {}
SERVE( FIX.opened )
local opened = M.recently_opened( { args = {} } )

SERVE( FIX.soon )
local soon = M.opening_soon( { args = {} } )

SERVE( FIX.created )
local created = M.recently_created( { args = {} } )

--------------------------------------------------------------------------------
-- 1. The date column, across every precision
--------------------------------------------------------------------------------

check( 'day precision splits into number over month',
	contains( opened, '<div class="home-list__date-primary">4</div><div class="home-list__date-secondary">Sep</div>' ),
	opened:match( '<div class="home%-list__date">.-</div></div>' ) )

check( 'a day in the current year does not repeat it',
	not contains( opened, 'Sep 2026' ) and not contains( opened, 'Jul 2026' ) )

check( 'month precision promotes the month',
	contains( soon, '<div class="home-list__date-primary">Dec</div>' ) )

check( 'a month in the current year needs no second line',
	contains( soon, '<div class="home-list__date-primary">Dec</div></div><div class="home-list__text">' ) )

check( 'year precision reads as the year, not 1 January',
	contains( soon, '<div class="home-list__date-primary">2027</div></div><div class="home-list__text">' )
		and not contains( soon, '>1</div><div class="home-list__date-secondary">Jan' ) )

check( 'a creation timestamp reads as a day',
	contains( created, '<div class="home-list__date-primary">8</div><div class="home-list__date-secondary">Sep</div>' ),
	created:match( '<div class="home%-list__date">.-</div></div>' ) )

-- The month in an earlier year, and a day in one, both against a fixture built
-- for exactly that: neither shape occurs in the live rows above.
SERVE( { Roller_Coasters = {
	{ PageTitle = 'Old Mill', Name = 'Old Mill', Park = '[[Somewhere]]', Country = 'UK',
	  Image = '', SortDate = '2025-07-31', Prec = '1' },
	{ PageTitle = 'Far Off', Name = 'Far Off', Park = '', Location = 'Hamburg',
	  State = '', Country = 'Germany', Image = '', SortDate = '2028-03-01', Prec = '2' },
} } )
local years = M.recently_opened( { args = {} } )

check( 'a day in an earlier year carries the year on the second line',
	contains( years, '<div class="home-list__date-primary">31</div><div class="home-list__date-secondary">Jul 2025</div>' ) )

check( 'a month in another year keeps the year under it',
	contains( years, '<div class="home-list__date-primary">Mar</div><div class="home-list__date-secondary">2028</div>' ) )

check( 'a month precision invents no day',
	not contains( years, '>1</div><div class="home-list__date-secondary">Mar' ) )

check( 'sentence case, never caps',
	not soon:find( 'DEC' ) and not opened:find( 'SEP' ) and not opened:find( 'JUL' ) )

--------------------------------------------------------------------------------
-- 2. Row order: date, then text, then photo
--------------------------------------------------------------------------------

local dateAt  = opened:find( 'home%-list__date' )
local textAt  = opened:find( 'home%-list__text' )
local thumbAt = opened:find( 'home%-list__thumb' )
check( 'the date leads the row', dateAt and textAt and dateAt < textAt )
check( 'the photo trails it', thumbAt and textAt < thumbAt )
check( 'the empty-thumb modifier is gone', not contains( opened, 'home-list__thumb--empty' ) )
check( 'the old right-hand date cell is gone', not contains( opened, 'home-list__meta' ) )

--------------------------------------------------------------------------------
-- 3. Parks in the list, and the attractions that opened with them
--------------------------------------------------------------------------------

check( 'the park that opened on 4 September is in the card',
	contains( opened, '[[Great Tides Waterpark|Great Tides Waterpark]]' ) )

local slides = { 'Whitewater Dash', 'Tropic Storm', 'Tropic Spiral', 'Rapid Mat Racers',
	'Breakwater Blaster', 'Splash Cay', 'Fearless Falls', 'The Great Slide' }
local leaked = {}
for _, title in ipairs( slides ) do
	if contains( opened, '[[' .. title .. '|' ) then leaked[ #leaked + 1 ] = title end
end
check( 'its eight slides are collapsed into it', #leaked == 0,
	'still listed: ' .. table.concat( leaked, ', ' ) )

check( 'an attraction whose park opened decades ago is untouched',
	contains( opened, '[[NightFlight Expedition|' ) )

check( 'the slides queued behind the waterpark now reach the card',
	contains( opened, '[[Rush (Mirador)|Rush]]' ) )

check( 'a park title that resolves to nothing suppresses nothing',
	contains( opened, '[[Rush (Mirador)|' ) )

check( 'the card still fills to ten rows',
	select( 2, opened:gsub( 'home%-list__row', '' ) ) == 10,
	'rows: ' .. select( 2, opened:gsub( 'home%-list__row', '' ) ) )

check( 'opening soon collapses a park and its slides the same way',
	contains( soon, '[[Liseberg Oceana|' )
		and not contains( soon, '[[Hydra (Liseberg Oceana)|' )
		and not contains( soon, '[[Rex|' ) )

-- Two parks opening the same day, each with its own rides, below the ten rows
-- the live fixture has room for.
SERVE( {
	Amusement_Parks = {
		{ PageTitle = 'Karls Erlebnis-Dorf Oberhausen', Name = 'Karls Erlebnis-Dorf Oberhausen',
		  Location = 'Oberhausen, North Rhine-Westphalia', State = '', Country = 'Germany',
		  Image = '', SortDate = '2026-07-22', Prec = '1' },
		{ PageTitle = 'Thrillz Indoor Adventure Amusement Park', Name = 'Thrillz Indoor Adventure Amusement Park',
		  Location = 'Doraville', State = 'Georgia', Country = 'USA',
		  Image = '', SortDate = '2026-07-22', Prec = '1' },
	},
	Roller_Coasters = {
		{ PageTitle = 'Erdbeer-Raupenbahn (Karls Erlebnis-Dorf Oberhausen)', Name = 'Erdbeer-Raupenbahn',
		  Park = '[[Karls Erlebnis-Dorf Oberhausen]]', Country = 'Germany', Image = '',
		  SortDate = '2026-07-22', Prec = '1' },
		{ PageTitle = 'Spinning Coaster (Thrillz Indoor Adventure Amusement Park)', Name = 'Spinning Coaster',
		  Park = '[[Thrillz Indoor Adventure Amusement Park]]', Country = 'USA', Image = '',
		  SortDate = '2026-07-22', Prec = '1' },
	},
	Rides = {
		{ PageTitle = 'Quatsch mit Soße im Curryversum', Name = 'Quatsch mit Soße im Curryversum',
		  Park = '[[Karls Erlebnis-Dorf Oberhausen]]', Country = 'Germany', Image = '',
		  SortDate = '2026-07-22', Prec = '1' },
		-- Same park, the day after: not the park's own opening.
		{ PageTitle = 'LPG Rote Rübe - Feldbahn', Name = 'LPG Rote Rübe - Feldbahn',
		  Park = '[[Karls Erlebnis-Dorf Oberhausen]]', Country = 'Germany', Image = '',
		  SortDate = '2026-07-23', Prec = '1' },
	},
	parkDates = {
		{ PageTitle = 'Karls Erlebnis-Dorf Oberhausen', SortDate = '2026-07-22', Prec = '1' },
		{ PageTitle = 'Thrillz Indoor Adventure Amusement Park', SortDate = '2026-07-22', Prec = '1' },
	},
} )
local sameDay = M.recently_opened( { args = {} } )

check( 'two parks opening the same day each suppress their own',
	contains( sameDay, '[[Karls Erlebnis-Dorf Oberhausen|' )
		and contains( sameDay, '[[Thrillz Indoor Adventure Amusement Park|' )
		and not contains( sameDay, '[[Erdbeer-Raupenbahn' )
		and not contains( sameDay, '[[Spinning Coaster' )
		and not contains( sameDay, '[[Quatsch mit Soße' ) )

check( 'an attraction opening the day after its park is not collapsed into it',
	contains( sameDay, '[[LPG Rote Rübe - Feldbahn|' ) )

-- A park whose own date is a year off its rides': one is December 2027, the
-- others are pencilled in for the year, and they are not one event.
SERVE( {
	Amusement_Parks = {
		{ PageTitle = 'Cacau Park', Name = 'Cacau Park', Location = 'Sorocaba, São Paulo',
		  State = '', Country = 'Brazil', Image = '', SortDate = '2027-12-01', Prec = '2' },
	},
	Rides = {
		{ PageTitle = 'Unknown Monorail (Cacau Park)', Name = 'Unknown', Park = '[[Cacau Park]]',
		  Country = 'Brazil', Image = '', SortDate = '2027-01-01', Prec = '3' },
	},
	parkDates = { { PageTitle = 'Cacau Park', SortDate = '2027-12-01', Prec = '2' } },
} )
local mixed = M.opening_soon( { args = {} } )

check( 'a park and its rides differing in date are both kept',
	contains( mixed, '[[Cacau Park|' ) and contains( mixed, '[[Unknown Monorail (Cacau Park)|' ) )

-- "Late 2028", once Water_Slides stores the bounds of its Opening.
local pending = require( 'Module:SchemaState' )._PENDING_STATE
pending.Water_Slides = 'live'
SERVE( { Water_Slides = { { PageTitle = 'Breitrutsche', Name = 'Breitrutsche', Country = 'Germany', Image = '',
	SortDate = '', Prec = '', Edtf = '2028-39', Earliest = '2028-09-01', Latest = '2028-12-31' } } } )
local vague = M.opening_soon( { args = {} } )
pending.Water_Slides = 'old'
check( 'a vague opening sets its year large, with its word above',
	contains( vague, 'home-list__date-secondary">Late</div><div class="home-list__date-primary">2028</div>' ), vague )

-- Same string, different precision: a park known only to the year and a coaster
-- known to that 1 January are stored alike and are not the same opening.
SERVE( {
	Amusement_Parks = { { PageTitle = 'Vague Park', Name = 'Vague Park', Country = 'UK',
		Image = '', SortDate = '2026-01-01', Prec = '3' } },
	Roller_Coasters = { { PageTitle = 'Firm Coaster', Name = 'Firm Coaster',
		Park = '[[Vague Park]]', Country = 'UK', Image = '', SortDate = '2026-01-01', Prec = '1' } },
	parkDates = { { PageTitle = 'Vague Park', SortDate = '2026-01-01', Prec = '3' } },
} )
local precisions = M.recently_opened( { args = {} } )
check( 'a year-only park does not suppress a genuine 1 January',
	contains( precisions, '[[Firm Coaster|' ) )

check( 'a new park article is its own row in the recently created card',
	contains( created, '[[Great Tides Waterpark|Great Tides Waterpark]]' )
		and contains( created, '<div class="home-list__subtitle">Park · Bahamas</div>' ) )

check( 'the slides created beside it are not folded into the park',
	contains( created, '[[Whitewater Dash|' ) and contains( created, '[[Tropic Spiral|' ) )

--------------------------------------------------------------------------------
-- 4. The subtitle: kind, then place
--------------------------------------------------------------------------------

check( 'a coaster names its kind, its park and its country',
	contains( opened, '<div class="home-list__subtitle">Coaster · Dollywood, USA</div>' ) )

check( 'a ride says ride', contains( opened, '<div class="home-list__subtitle">Ride · Kissel Entertainment, USA</div>' ) )

check( 'a water slide says water slide, in sentence case',
	contains( opened, '<div class="home-list__subtitle">Water slide · Mirador, Austria</div>' ) )

check( 'a park names only its country — its title is already the place',
	contains( opened, '<div class="home-list__subtitle">Park · Bahamas</div>' ) )

check( 'no country recorded leaves the park standing alone',
	contains( soon, '<div class="home-list__subtitle">Coaster · Salitre Magico</div>' ) )

check( 'no park falls back to the place fields',
	contains( years, '<div class="home-list__subtitle">Coaster · Hamburg, Germany</div>' ) )

-- The shapes of Park= and Country= that the live fixtures carry but that fall
-- below ten rows: a cruise ship, a piped link, and a park named in plain text.
SERVE( {
	Amusement_Parks = {
		{ PageTitle = 'Legend of the Seas', Name = 'Legend of the Seas', Location = '',
		  State = '', Country = 'ship', Image = '', SortDate = '2026-07-04', Prec = '1' },
	},
	Roller_Coasters = {
		{ PageTitle = 'Bud Worm', Name = 'Bud Worm', Park = '[[Joy Land (Iraq)|Joy Land]]',
		  Location = 'Baghdad', State = '', Country = 'Iraq', Image = '',
		  SortDate = '2026-07-03', Prec = '1' },
		{ PageTitle = 'Kuhnos Farm', Name = 'Kuhnos Farm', Park = 'Antonio Weber',
		  Location = 'Travelling', State = '', Country = 'Germany', Image = '',
		  SortDate = '2026-07-02', Prec = '1' },
	},
	parkDates = {},
} )
local places = M.recently_opened( { args = {} } )

check( "a park recorded as country 'ship' reads as a cruise ship",
	contains( places, '<div class="home-list__subtitle">Park · Cruise ship</div>' ) )

check( 'a piped park link shows its display text',
	contains( places, '<div class="home-list__subtitle">Coaster · Joy Land, Iraq</div>' ) )

check( 'a park written as plain text is shown as written',
	contains( places, '<div class="home-list__subtitle">Coaster · Antonio Weber, Germany</div>' ) )

check( 'every subtitle leads with its kind',
	( function()
		for _, card in ipairs( { opened, soon, created } ) do
			for _, text in ipairs( subtitlesOf( card ) ) do
				if not text:match( '^Park' ) and not text:match( '^Coaster' )
					and not text:match( '^Ride' ) and not text:match( '^Water slide' ) then
					return false, text
				end
			end
		end
		return true
	end )() )

check( 'no maker survives in any subtitle',
	( function()
		for _, card in ipairs( { opened, soon, created } ) do
			for _, text in ipairs( subtitlesOf( card ) ) do
				for _, maker in ipairs( { 'Mack Rides', 'Intamin', 'Vekoma', 'Zamperla',
					'Gerstlauer', 'KMG', 'SBF Visa Group' } ) do
					if contains( text, maker ) then return false end
				end
			end
		end
		return true
	end )() )

--------------------------------------------------------------------------------
-- 5. The queries each card actually sends
--------------------------------------------------------------------------------

SERVE( FIX.opened )
M.recently_opened( { args = {} } )

local byTable = {}
for _, call in ipairs( CARGO_CALLS ) do
	byTable[ call.tables ] = byTable[ call.tables ] or call
end

check( 'the park table is queried first, so its rows lead an equal date',
	CARGO_CALLS[ 1 ].tables == 'Amusement_Parks', CARGO_CALLS[ 1 ].tables )

check( 'all four source tables are asked',
	byTable[ 'Amusement_Parks' ] and byTable[ 'Roller_Coasters' ]
		and byTable[ 'Rides' ] and byTable[ 'Water_Slides' ] )

check( 'the park SELECT omits Park, which that table has no column for',
	not contains( byTable[ 'Amusement_Parks' ].fields, 'Amusement_Parks.Park' ),
	byTable[ 'Amusement_Parks' ].fields )

check( 'an attraction SELECT still asks for Park',
	contains( byTable[ 'Roller_Coasters' ].fields, 'Roller_Coasters.Park=Park' ),
	byTable[ 'Roller_Coasters' ].fields )

check( 'Manufacturer and Builder are off the SELECT',
	not contains( byTable[ 'Roller_Coasters' ].fields, 'Manufacturer' )
		and not contains( byTable[ 'Roller_Coasters' ].fields, 'Builder' ),
	byTable[ 'Roller_Coasters' ].fields )

check( 'Country is on it', contains( byTable[ 'Roller_Coasters' ].fields, 'Roller_Coasters.Country=Country' ) )

check( 'the card fetches past what it shows, because it drops rows after the merge',
	byTable[ 'Roller_Coasters' ].args.limit == 30, byTable[ 'Roller_Coasters' ].args.limit )

local lookup
for _, call in ipairs( CARGO_CALLS ) do
	if call.tables == 'Amusement_Parks' and not contains( call.fields, 'Amusement_Parks.Name' ) then
		lookup = call
	end
end
check( 'the suppression lookup asks the park table for the ranked column',
	lookup and contains( lookup.fields, 'Opened=SortDate' )
		and contains( lookup.fields, 'Opened__precision=Prec' ),
	lookup and lookup.fields )

check( 'it names the parks the fetched rows actually cite',
	lookup and contains( lookup.args.where, "'Great Tides Waterpark'" )
		and contains( lookup.args.where, "'Dollywood'" ),
	lookup and lookup.args.where )

check( 'it is one query, not one per park', lookup and lookup.args.limit > 1 )

SERVE( FIX.soon )
M.opening_soon( { args = {} } )
local soonLookup
for _, call in ipairs( CARGO_CALLS ) do
	if call.tables == 'Amusement_Parks' and not contains( call.fields, 'Amusement_Parks.Name' ) then
		soonLookup = call
	end
end
check( 'opening soon looks the parks up by Opening, not Opened',
	soonLookup and contains( soonLookup.fields, 'Opening=SortDate' )
		and not contains( soonLookup.fields, 'Opened=SortDate' ),
	soonLookup and soonLookup.fields )

SERVE( FIX.created )
M.recently_created( { args = {} } )
local createdTables = {}
for _, call in ipairs( CARGO_CALLS ) do createdTables[ call.tables ] = true end
check( 'recently created asks the park table and the attraction tables',
	createdTables[ 'Amusement_Parks,_pageData' ] and createdTables[ 'Roller_Coasters,_pageData' ] )

check( 'recently created sends no park-day lookup',
	not createdTables[ 'Amusement_Parks' ] )

check( 'the joined card qualifies its own title and takes the date from _pageData',
	contains( CARGO_CALLS[ 2 ].fields, 'Roller_Coasters._pageTitle=PageTitle' )
		and contains( CARGO_CALLS[ 2 ].fields, '_pageData._creationDate=SortDate' ),
	CARGO_CALLS[ 2 ].fields )

check( 'a card that drops nothing keeps the ordinary fetch depth',
	CARGO_CALLS[ 1 ].args.limit == 10, CARGO_CALLS[ 1 ].args.limit )

--------------------------------------------------------------------------------
-- 6. Thumbnails: parks are a different question for the lead cascade
--------------------------------------------------------------------------------

SERVE( {
	Amusement_Parks = {
		{ PageTitle = 'Universal Kids Resort', Name = 'Universal Kids Resort', Location = 'Frisco',
		  State = 'Texas', Country = 'USA', Image = '', SortDate = '2026-07-01', Prec = '1' },
	},
	Roller_Coasters = {
		{ PageTitle = 'Speedblaze', Name = 'Speedblaze', Park = '[[Dream Island]]',
		  Country = 'Russia', Image = '', SortDate = '2026-08-01', Prec = '1' },
	},
	parkDates = { { PageTitle = 'Dream Island', SortDate = '2020-02-29', Prec = '1' } },
} )
M.recently_opened( { args = {} } )

local kinds = {}
for _, call in ipairs( LEAD_CALLS ) do kinds[ call.kind ] = call.titles end
check( 'photoless attractions go to the cascade as attractions', kinds.attraction ~= nil )
check( 'photoless parks go as parks', kinds.park ~= nil )
check( 'and the two batches do not mix',
	kinds.park and kinds.attraction
		and table.concat( kinds.park, '|' ) == 'Universal Kids Resort'
		and table.concat( kinds.attraction, '|' ) == 'Speedblaze' )

check( 'a row with its own Image= never reaches the cascade',
	not contains( table.concat( kinds.attraction, '|' ), 'NightFlight Expedition' ) )

--------------------------------------------------------------------------------
-- 6b. Firms and products in "recently created"
--------------------------------------------------------------------------------

-- Real rows, pulled 2026-10-25.
LEAD_FILES = {}
SERVE( {
	Roller_Coasters = {
		{ PageTitle = 'Toboggan (The Big Banana Fun Park)', Name = 'Toboggan', Park = '[[The Big Banana Fun Park]]',
		  Location = 'Coffs Harbour', State = 'New South Wales', Country = 'Australia', Image = '', SortDate = '2026-10-25 17:53:26' },
	},
	Manufacturers = {
		{ PageTitle = 'D.P.V. Rides', Name = 'D.P.V. Rides', Country = 'Italy', Image = '', SortDate = '2026-10-21 22:33:27' },
	},
	Water_Slide_Products = {
		{ PageTitle = 'RideHOUSE (ProSlide product)', Name = 'RideHOUSE', Manufacturer = '[[ProSlide]]', Image = '', SortDate = '2026-10-25 16:04:16' },
	},
	Roller_Coaster_Products = {
		{ PageTitle = 'Boomerang (Vekoma product)', Name = 'Boomerang', Manufacturer = '[[Vekoma]]',
		  Image = 'Boomerang.jpg', SortDate = '2026-10-20 09:00:00' },
	},
} )
local mixed = M.recently_created( { args = {} } )
local mixedSubs = subtitlesOf( mixed )

check( 'recently created asks the manufacturer table and all three product tables', ( function()
	local asked = {}
	for _, call in ipairs( CARGO_CALLS ) do asked[ call.tables ] = call end
	return asked[ 'Manufacturers,_pageData' ] and asked[ 'Roller_Coaster_Products,_pageData' ]
		and asked[ 'Ride_Products,_pageData' ] and asked[ 'Water_Slide_Products,_pageData' ]
end )() )

check( 'no firm or product query names a column its table lacks', ( function()
	for _, call in ipairs( CARGO_CALLS ) do
		local t = call.tables:match( '^([^,]+),_pageData$' )
		if t == 'Manufacturers' and ( contains( call.fields, '.Park=' ) or contains( call.fields, '.Location=' )
			or contains( call.fields, '.State=' ) ) then return false end
		if t and t:find( '_Products$' ) and ( contains( call.fields, '.Park=' ) or contains( call.fields, '.Country=' )
			or contains( call.fields, '.Location=' ) or contains( call.fields, '.State=' ) ) then return false end
	end
	return true
end )() )

check( 'a product takes its own name, not its page title',
	contains( mixed, '[[RideHOUSE (ProSlide product)|RideHOUSE]]' ) )

check( 'a product says what it is and who makes it',
	mixedSubs[ 2 ] == 'Water slide product · ProSlide', mixedSubs[ 2 ] )

check( 'a coaster product is not called a coaster',
	mixedSubs[ 4 ] == 'Coaster product · Vekoma', mixedSubs[ 4 ] )

check( 'a manufacturer is placed by its country',
	mixedSubs[ 3 ] == 'Manufacturer · Italy', mixedSubs[ 3 ] )

check( 'attractions still read as before beside them',
	mixedSubs[ 1 ] == 'Coaster · The Big Banana Fun Park, Australia', mixedSubs[ 1 ] )

check( 'a firm or product with no Image= is not sent to the photo cascade', ( function()
	for _, call in ipairs( LEAD_CALLS ) do
		for _, title in ipairs( call.titles ) do
			if title == 'D.P.V. Rides' or title == 'RideHOUSE (ProSlide product)' then return false end
		end
	end
	return true
end )() )

check( 'a product with an Image= still shows it',
	contains( mixed, '[[File:Boomerang.jpg|120px|link=|alt=]]' ) )

--------------------------------------------------------------------------------
-- 7. Empty card
--------------------------------------------------------------------------------

SERVE( {} )
local empty = M.opening_soon( { args = {} } )
check( 'an empty card still renders its shell', contains( empty, 'home-list__empty' ) )

print( ( '\n%d checks, %d failures' ):format( checks, failures ) )
os.exit( failures == 0 and 0 or 1 )
