-- Module:Infobox/common.get_attraction_subheading, the line under an
-- attraction's name: the real module, not the sandbox copy henv serves.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end
local function has( s, needle ) return s ~= nil and s:find( needle, 1, true ) ~= nil end

local common = dofile( '../../Infobox/common.lua' )
local sub = common.get_attraction_subheading

-- Location holds neither state nor country (rebuild B1): both are added once,
-- and a place whose name starts with the country's is left as written.
local out = sub( '[[Movie Park Germany]]', nil, 'Bottrop', 'Nordrhein-Westfalen', 'Germany' )
check( 'state and country are added after the location', has( out, 'Bottrop, [[Nordrhein-Westfalen]], [[Germany]]' ), out )

out = sub( '[[Jerudong Park]]', nil, 'Bandar Seri Begawan, Brunei and Muara', nil, 'Brunei' )
check( 'a district named after the country is not cut',
	has( out, 'Bandar Seri Begawan, Brunei and Muara, [[Brunei]]' ), out )

out = sub( '[[Noah\'s Ark Waterpark]]', nil, 'Lake Delton, Wisconsin Dells', 'Wisconsin', 'USA' )
check( 'nor a place named after the state',
	has( out, 'Lake Delton, Wisconsin Dells, [[Wisconsin]], [[USA]]' ), out )

-- [[Georgia]] is the country, so the state links to its own page.
out = sub( '[[Six Flags Over Georgia]]', nil, 'Austell', 'Georgia', 'USA' )
check( 'Georgia the state links to the state page',
	has( out, 'Austell, [[Georgia (state)|Georgia]], [[USA]]' ), out )
out = sub( '[[Mtatsminda Park]]', nil, 'Tbilisi', nil, 'Georgia' )
check( 'Georgia the country keeps the plain title', has( out, 'Tbilisi, [[Georgia]]' ), out )

-- |state= with no |location= has nothing to fold into: the name alone.
local ok, res = pcall( sub, '[[Six Flags Great Adventure]]', nil, nil, 'New Jersey', 'USA' )
check( 'a state without a location does not error', ok, res )
check( 'and the header is the name alone', ok and res == '[[Six Flags Great Adventure]]', res )

-- A travelling showman's "(Country)" suffix comes off even when the country
-- holds a pattern character.
-- The suffix comes off the words, never the link target: [[X]] would be a
-- different page.
out = sub( '[[Schausteller Meier (Guinea-Bissau)]]', nil, 'Travelling', nil, 'Guinea-Bissau' )
check( 'a linked showman keeps the target and loses the suffix',
	has( out, 'with [[Schausteller Meier (Guinea-Bissau)|Schausteller Meier]]' ), out )
out = sub( '[[Funfair Co (UK)|Funfair Co (UK)]]', nil, 'Travelling', nil, 'UK' )
check( 'a piped showman too', has( out, 'with [[Funfair Co (UK)|Funfair Co]]' ), out )
out = sub( 'Funfair Co (UK)', nil, 'Travelling', nil, 'UK' )
check( 'an unlinked showman just loses the suffix', has( out, 'with Funfair Co<' ), out )
out = sub( '[[Funfair Co]]', nil, 'Travelling', nil, 'UK' )
check( 'a link with no suffix is left alone', has( out, 'with [[Funfair Co]]<' ), out )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
