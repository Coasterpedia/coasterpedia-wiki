-- renderCategories list mode — Project 2 §3.5 (numbered params in, one Cargo
-- list field out) plus regression cover for the three existing paramBase/values
-- callers, whose output must not move.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

local CLASS = { 'Body', 'Mat', 'Tube', 'Sled' }

--- Render one infobox carrying a single renderCategories field.
-- ns 0 stores, ns 10 declares.
local function run( args, catOpts, ns )
	_G.__HARNESS_NS = ns or 0
	local ib = H.instance( args )
	local field = ib:renderCategories( catOpts )
	local html = ib:renderInfobox( ib:renderSection( { title = 'Details', content = { field } } ) )
	return html, H.row(), ib
end

local LIST = { label = 'Class', paramBase = 'class', count = 4,
	cargoField = 'Class', suggestedvalues = CLASS, strictValues = true,
	description = 'Rider vehicle offered.', suggested = true }

-- ── §3.5 storage ────────────────────────────────────────────────────────────

local html, row = run( { class1 = 'Body', class2 = 'Tube' }, LIST )
check( 'two slots join on #', row.Class == 'Body#Tube', row.Class )
check( 'no Category1 written in list mode', row.Category1 == nil, row.Category1 )
check( 'one list item per value', select( 2, html:gsub( '<li>', '' ) ) == 2 )
check( 'values render as an hlist, not chips', html:find( 'class="hlist"', 1, true ) ~= nil )

html, row = run( { class1 = 'Body' }, LIST )
check( 'single value stores bare', row.Class == 'Body', row.Class )

-- bare name = slot 1
html, row = run( { class = 'Tube' }, LIST )
check( 'bare param reads as slot 1', row.Class == 'Tube', row.Class )
html, row = run( { class = 'Body', class1 = 'Mat' }, LIST )
check( 'numbered slot wins over bare', row.Class == 'Mat', row.Class )

-- gaps collapse, no renumbering, no error
html, row = run( { class2 = 'Tube', class4 = 'Sled' }, LIST )
check( 'gaps collapse to a dense list', row.Class == 'Tube#Sled', row.Class )
check( 'gaps raise no data issue', not html:find( 'Data issues', 1, true ) )

-- slot order, not sorted
html, row = run( { class1 = 'Tube', class2 = 'Body' }, LIST )
check( 'values keep slot order', row.Class == 'Tube#Body', row.Class )

-- empty field still declares
_G.__HARNESS_NS = 10
local ib = H.instance( {} )
local f = ib:renderCategories( LIST )
ib:renderInfobox( ib:renderSection( { title = 'Details', content = { f } } ) )
check( 'declares as a Cargo list field', H.declaredType( 'Class' ) == 'List (#) of String',
	H.declaredType( 'Class' ) )

_G.__HARNESS_NS = 10
ib = H.instance( {} )
f = ib:renderCategories( { label = 'Riders per tube', paramBase = 'riders/tube', count = 3,
	cargoField = 'Riders_Tube', cargoType = 'List (#) of Integer' } )
ib:renderInfobox( ib:renderSection( { title = 'Details', content = { f } } ) )
check( 'cargoType override reaches the declare',
	H.declaredType( 'Riders_Tube' ) == 'List (#) of Integer', H.declaredType( 'Riders_Tube' ) )

html, row = run( {}, LIST )
check( 'no values stores nil, field still registered',
	row.Class == nil and row ~= nil )
check( 'no values suppresses the row', not html:find( 'hlist', 1, true ) )

-- ── §3.5 validation ─────────────────────────────────────────────────────────

html, row = run( { class1 = 'Body', class2 = 'Banana' }, LIST )
check( 'strict slot flags an unknown value', html:find( 'not a recognised value', 1, true ) ~= nil )
check( 'flagged value is still stored', row.Class == 'Body#Banana', row.Class )
check( 'error names the slot', html:find( 'Class 2', 1, true ) ~= nil )

html, row = run( { class1 = 'body' }, LIST )
check( 'strict check is case-insensitive', not html:find( 'not a recognised value', 1, true ) )
check( 'stored value keeps the editor\'s casing', row.Class == 'body', row.Class )

local OPEN = { label = 'Type', paramBase = 'type', count = 6, cargoField = 'Type',
	suggestedvalues = { 'Bowl', 'Racer' } }
html, row = run( { type1 = 'Something New' }, OPEN )
check( 'open vocabulary does not validate', not html:find( 'not a recognised value', 1, true ) )
check( 'open vocabulary stores the value', row.Type == 'Something New', row.Type )

html, row = run( { class1 = 'Bo#dy' }, LIST )
check( 'delimiter in a value is rejected', html:find( 'separates the items in a list', 1, true ) ~= nil )
check( 'rejected value is not stored', row.Class == nil, row.Class )

-- ── §3.5 duplicates ─────────────────────────────────────────────────────────

html, row = run( { class1 = 'Body', class2 = 'Body', class3 = 'Tube' }, LIST )
check( 'duplicate stores once', row.Class == 'Body#Tube', row.Class )
check( 'duplicate is flagged as maintenance', html:find( 'Pages with duplicate infobox values', 1, true ) ~= nil )
check( 'duplicate value is dropped', select( 2, html:gsub( '<li>', '' ) ) == 2 )
check( 'duplicate is not a data issue', not html:find( 'not a recognised value', 1, true ) )

html, row = run( { class1 = 'Body', class2 = 'body', class3 = 'Tube', class4 = 'tube' }, LIST )
check( 'duplicate check is case-insensitive', row.Class == 'Body#Tube', row.Class )
check( 'maintenance category lands once',
	select( 2, html:gsub( 'Pages with duplicate infobox values', '' ) ) == 1 )

-- ── TemplateData ────────────────────────────────────────────────────────────

-- Read the registrations directly: the harness's jsonEncode has no stable key
-- order, so matching across a serialised param object is unreliable.
local function paramOf( ibx, name )
	for _, p in ipairs( ibx._params ) do
		if p.param == name then return p end
	end
end
local function countParams( ibx, fn )
	local n = 0
	for _, p in ipairs( ibx._params ) do if fn( p ) then n = n + 1 end end
	return n
end

_G.__HARNESS_NS = 10
ib = H.instance( {} )
ib:renderCategories( LIST )
local td = ib:templatedata()  -- runs the store walk, which is what registers the params
check( 'slot 1 aliases the bare name',
	paramOf( ib, 'class1' ).aliases and paramOf( ib, 'class1' ).aliases[ 1 ] == 'class' )
check( 'slot 1 is suggested', paramOf( ib, 'class1' ).suggested == true )
check( 'slot 2 is not suggested', paramOf( ib, 'class2' ).suggested == false )
check( 'every slot carries suggestedvalues',
	countParams( ib, function( p ) return p.suggestedvalues ~= nil end ) == 4 )
check( 'slots 2+ take no alias',
	countParams( ib, function( p ) return p.aliases ~= nil end ) == 1 )
check( 'slot 4 registered with the plural label', paramOf( ib, 'class4' ).label == 'Class 4' )
check( 'templatedata still serialises', td:find( '"class1"' ) ~= nil )

-- ── regression: the three existing callers are untouched ────────────────────

local OLD = { label = 'Category', paramBase = 'category', count = 6,
	description = 'Generic type of the product.', suggested = true }

html, row = run( { category1 = 'Bowl', category2 = 'Racer' }, OLD )
check( 'old mode still writes Category1..N',
	row.Category1 == 'Bowl' and row.Category2 == 'Racer', tostring( row.Category1 ) )
check( 'old mode registers empty slots for the declare',
	row.Category3 == nil and row.Category6 == nil )
check( 'old mode ignores the bare param', ( run( { category = 'Bowl' }, OLD ) ) and true )
local _, r2 = run( { category = 'Bowl' }, OLD )
check( 'old mode does not read the bare param', r2.Category1 == nil, r2.Category1 )
check( 'old mode stores duplicates as-is',
	( select( 2, run( { category1 = 'Bowl', category2 = 'Bowl' }, OLD ) ) ).Category2 == 'Bowl' )

_G.__HARNESS_NS = 10
ib = H.instance( {} )
ib:renderCategories( OLD )
ib:templatedata()
check( 'old mode keeps every slot suggested',
	countParams( ib, function( p ) return p.suggested == true end ) == 6 )
check( 'old mode takes no aliases',
	countParams( ib, function( p ) return p.aliases ~= nil end ) == 0 )
check( 'old mode forwards no suggestedvalues',
	countParams( ib, function( p ) return p.suggestedvalues ~= nil end ) == 0 )
check( 'old mode declares Wikitext string slots', ( function()
	_G.__HARNESS_NS = 10
	local i2 = H.instance( {} )
	local h2 = i2:renderCategories( OLD )
	i2:renderInfobox( i2:renderSection( { title = 'D', content = { h2 } } ) )
	return H.declaredType( 'Category1' ) == 'Wikitext string'
end )() )

-- the values= branch (coaster, multitrack, ride) is untouched by all of this
_G.__HARNESS_NS = 0
ib = H.instance( {} )
f = ib:renderCategories( { label = 'Type', values = { 'Steel', 'Sit-down' }, storeCargo = false } )
html = ib:renderInfobox( ib:renderSection( { title = 'D', content = { f } } ) )
check( 'values branch still renders one item per value', select( 2, html:gsub( '<li>', '' ) ) == 2 )
check( 'values branch still honours storeCargo=false', H.row().Category1 == nil )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
