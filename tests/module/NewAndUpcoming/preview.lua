require( 'env_extra' )
local M   = dofile( 'Module_NewAndUpcoming.lua' )
local FIX = dofile( 'fixtures.lua' )

LEAD_FILES = {}

local cards = {}
local function build( fn, fixture, args )
	SERVE( fixture )
	cards[ #cards + 1 ] = fn( { args = args } )
end

build( M.recently_opened,  FIX.opened,  { more = 'X', morelabel = 'View all' } )
build( M.opening_soon,     FIX.soon,    { more = 'X', morelabel = 'View all' } )
build( M.recently_created, FIX.created, { more = 'X', morelabel = 'View all' } )

-- A fourth card that exists only in the preview: the widest and narrowest the
-- date column ever gets, a title long enough to have to ellipsis, and the
-- subtitles that fall back — no country, no park, and a park that is a ship.
build( M.opening_soon, {
	Amusement_Parks = {
		{ PageTitle='Ship', Name='A park that is a cruise ship', Location='', State='', Country='ship', Image='', SortDate='2027-06-01', Prec='2' },
		{ PageTitle='NoCountry', Name='Park with no country recorded', Location='Blackpool', State='', Country='', Image='', SortDate='2026-09-09', Prec='1' },
	},
	Roller_Coasters = {
		{ PageTitle='Wide', Name='Day in a previous year', Park='[[A Park]]', Country='UK', Image='', SortDate='2025-09-30', Prec='1' },
		{ PageTitle='Wide2', Name='Month in a previous year', Park='[[A Park]]', Country='UK', Image='', SortDate='2028-11-01', Prec='2' },
		{ PageTitle='Narrow', Name='Single digit day', Park='[[A Park]]', Country='UK', Image='X.jpg', SortDate='2026-09-09', Prec='1' },
		{ PageTitle='Long', Name='Fast & Furious: Hollywood Drift at Universal Studios Hollywood', Park='[[Universal Studios Hollywood]]', Location='Universal City', State='California', Country='USA', Image='', SortDate='2026-11-04', Prec='1' },
		{ PageTitle='NoPark', Name='No park recorded', Park='', Location='Hamburg', State='', Country='Germany', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='NoPlace', Name='Nothing recorded at all', Park='', Location='', State='', Country='', Image='', SortDate='2026-12-01', Prec='2' },
	},
	parkDates = {},
}, { title = 'Edge cases (preview only)' } )

io.open( 'cards.html', 'w' ):write( table.concat( cards, '\n' ) )
print( 'wrote cards.html' )
