-- lua5.4 tests.lua — every notation the 2026-10-11 infobox scan found.
require( 'env' )
local FD = dofile( '../FuzzyDate.lua' )

local pass, fail = 0, 0
local function eq( name, got, want )
	if got == want then pass = pass + 1
	else fail = fail + 1; print( 'FAIL  ' .. name .. '  got: ' .. tostring( got ) .. '  want: ' .. tostring( want ) ) end
end

-- { input, edtf, earliest, latest, cargo (exact only), advised }
local CASES = {
	-- exact
	{ '1996', '1996', '1996-01-01', '1996-12-31', '1996' },
	{ "''1996''", '1996', '1996-01-01', '1996-12-31', '1996' },
	{ 'May 1996', '1996-05', '1996-05-01', '1996-05-31', 'May 1996' },
	{ 'February 2024', '2024-02', '2024-02-01', '2024-02-29', 'February 2024' },
	{ 'Sept. 1990', '1990-09', '1990-09-01', '1990-09-30', 'September 1990' },
	{ '4 May 1996', '1996-05-04', '1996-05-04', '1996-05-04', '1996-05-04' },
	{ '4th May 1996', '1996-05-04', '1996-05-04', '1996-05-04', '1996-05-04' },
	{ 'September 12, 1971', '1971-09-12', '1971-09-12', '1971-09-12', '1971-09-12' },
	{ 'Aug 17, 1979', '1979-08-17', '1979-08-17', '1979-08-17', '1979-08-17' },
	{ '2005-05-21', '2005-05-21', '2005-05-21', '2005-05-21', '2005-05-21' },
	{ '29 November 2023.', '2023-11-29', '2023-11-29', '2023-11-29', '2023-11-29' },
	{ '29&nbsp;November 2023', '2023-11-29', '2023-11-29', '2023-11-29', '2023-11-29' },
	-- Manual of Style relative forms
	{ "''1989 or earlier''", '[..1989]', nil, '1989-12-31' },
	{ 'July 1978 or earlier', '[..1978-07]', nil, '1978-07-31' },
	{ '27 July 2004 or earlier', '[..2004-07-27]', nil, '2004-07-27' },
	{ '1982 or later', '[1982..]', '1982-01-01', nil },
	{ '1950s or earlier', '[..195X]', nil, '1959-12-31' },
	{ '1920s or later', '[192X..]', '1920-01-01', nil },
	{ 'Early 1900s or later', '[1900..]', '1900-01-01', nil },
	-- readable, but not how the Manual of Style writes them
	{ '≤ 1961', '[..1961]', nil, '1961-12-31', nil, '1961 or earlier' },
	{ '≥ 1979', '[1979..]', '1979-01-01', nil, nil, '1979 or later' },
	{ 'Before 2016', '[..2015]', nil, '2015-12-31', nil, '2015 or earlier' },
	{ 'earlier than 2026', '[..2025]', nil, '2025-12-31', nil, '2025 or earlier' },
	{ '<2003', '[..2002]', nil, '2002-12-31', nil, '2002 or earlier' },
	{ 'by 1990', '[..1990]', nil, '1990-12-31', nil, '1990 or earlier' },
	{ 'after 1990', '[1991..]', '1991-01-01', nil, nil, '1991 or later' },
	{ 'before March 1990', '[..1990-02]', nil, '1990-02-28', nil, '<date> or earlier' },
	{ '1990 or before', '[..1990]', nil, '1990-12-31', nil, '1990 or earlier' },
	-- approximate and uncertain
	{ 'c. 1950', '1950~', '1950-01-01', '1950-12-31' },
	{ 'c.1950', '1950~', '1950-01-01', '1950-12-31' },
	{ 'c1964', '1964~', '1964-01-01', '1964-12-31' },
	{ 'circa 1990s', '199X~', '1990-01-01', '1999-12-31' },
	{ 'c. Apr 2004', '2004-04~', '2004-04-01', '2004-04-30' },
	{ 'May 1993?', '1993-05?', '1993-05-01', '1993-05-31' },
	-- decades, parts, seasons
	{ '1990s', '199X', '1990-01-01', '1999-12-31' },
	{ "''1990s''", '199X', '1990-01-01', '1999-12-31' },
	{ "1970's", '197X', '1970-01-01', '1979-12-31' },
	{ 'the 1980s', '198X', '1980-01-01', '1989-12-31' },
	{ 'early 1980s', '[1980..1983]', '1980-01-01', '1983-12-31' },
	{ 'mid-1980s', '[1984..1986]', '1984-01-01', '1986-12-31' },
	{ 'Late 1980s', '[1987..1989]', '1987-01-01', '1989-12-31' },
	{ 'Summer 2022', '2022-22', '2022-01-01', '2022-12-31' },
	{ 'Early 2000', '2000-37', '2000-01-01', '2000-04-30' },
	{ 'Mid-1999', '1999-38', '1999-05-01', '1999-08-31' },
	{ 'Late 2027', '2027-39', '2027-09-01', '2027-12-31' },
	{ 'End of 2018', '2018-39', '2018-09-01', '2018-12-31' },
	{ '201?', '201X', '2010-01-01', '2019-12-31' },
	{ '20??', '20XX', '2000-01-01', '2099-12-31' },
	-- approximate inside a relative date or a range
	{ 'c1906 or later', '[1906~..]', '1906-01-01', nil },
	{ 'c1906 or earlier', '[..1906~]', nil, '1906-12-31' },
	{ 'c.1966-68', '[1966~..1968~]', '1966-01-01', '1968-12-31' },
	{ 'c.2016/7', '[2016~..2017~]', '2016-01-01', '2017-12-31' },
	-- ranges
	{ '1997-98', '[1997..1998]', '1997-01-01', '1998-12-31' },
	{ '2000/1', '[2000..2001]', '2000-01-01', '2001-12-31' },
	{ '1991-2', '[1991..1992]', '1991-01-01', '1992-12-31' },
	{ '1996 - 99', '[1996..1999]', '1996-01-01', '1999-12-31' },
	{ '2022–2025', '[2022..2025]', '2022-01-01', '2025-12-31' },
	{ 'April–August 2000', '[2000-04..2000-08]', '2000-04-01', '2000-08-31' },
	{ '1880s-1890s', '[188X..189X]', '1880-01-01', '1899-12-31' },
	{ 'between 1990 and 1993', '[1990..1993]', '1990-01-01', '1993-12-31' },
	{ '1997 or 1998', '[1997,1998]', '1997-01-01', '1998-12-31' },
	{ '2009-10', '[2009..2010]', '2009-01-01', '2010-12-31' },
}

for _, c in ipairs( CASES ) do
	local r, problem, readable = FD.parse( c[1] )
	local name = c[1]
	if not r then
		eq( name .. ' parses', problem, nil )
	else
		eq( name .. ' edtf', r.edtf, c[2] )
		eq( name .. ' earliest', r.earliest, c[3] )
		eq( name .. ' latest', r.latest, c[4] )
		eq( name .. ' exact', r.exact, c[5] ~= nil )
		eq( name .. ' cargo', r.cargo, c[5] )
		if c[6] then
			eq( name .. ' advice', problem and problem:match( '"(.-)"' ), c[6] )
			eq( name .. ' still read', readable, true )
		else
			eq( name .. ' no advice', problem, nil )
		end
	end
end

-- no date, no problem
for _, s in ipairs( { '', '   ', 'unknown', "''unknown''", '?', 'TBA', 'n/a' } ) do
	local r, problem = FD.parse( s )
	eq( "'" .. s .. "' is no date", r, nil )
	eq( "'" .. s .. "' raises nothing", problem, nil )
end
eq( 'nil is no date', FD.parse( nil ), nil )
for _, s in ipairs( { 'present', 'Present', "''PRESENT''" } ) do
	local r, problem = FD.parse( s )
	eq( "'" .. s .. "' stores nothing", r, nil )
	eq( "'" .. s .. "' says why", problem, FD.PRESENT )
end

-- unreadable: no data, and the problem says so
for _, s in ipairs( {
	'2006 of earlier', '12 Febuary 2023', '2002, 2016', '2003 (or earlier)',
	'Opened July 26, 2005 or later', '1952 (museum, original) 1972 (museum, current)',
	'unkown', '31 February 2000', '1998-97', 'During', '04/05/1996',
	'Non-working day', 'Seotember 2025', '2004 or ealier',
} ) do
	local r, problem, readable = FD.parse( s )
	eq( "'" .. s .. "' stores nothing", r, nil )
	eq( "'" .. s .. "' is unreadable", problem, FD.UNREADABLE )
	eq( "'" .. s .. "' not read", readable, nil )
end

-- format: what a reader sees for each EDTF, in the Manual of Style's spelling
for _, c in ipairs( {
	{ '1996', '1996', false },
	{ '1996-05', 'May 1996', false },
	{ '1996-05-04', '4 May 1996', false },
	{ '[..1989]', '1989 or earlier', true },
	{ '[..1978-07]', 'July 1978 or earlier', true },
	{ '[1982..]', '1982 or later', true },
	{ '[..195X]', '1950s or earlier', true },
	{ '[1997..1998]', '1997–1998', true },
	{ '[2000-04..2000-08]', 'April–August 2000', true },
	{ '[1999-11..2000-02]', 'November 1999 – February 2000', true },
	{ '[188X..189X]', '1880s–1890s', true },
	{ '[1997,1998]', '1997 or 1998', true },
	{ '1950~', 'c. 1950', true },
	{ '199X~', 'c. 1990s', true },
	{ '1993-05?', 'May 1993?', true },
	{ '[1966~..1968~]', 'c. 1966–1968', true },
	{ '[1906~..]', 'c. 1906 or later', true },
	{ '199X', '1990s', true },
	{ '2022-22', 'Summer 2022', true },
	{ '2000-37', 'Early 2000', true },
	{ '1999-38', 'Mid-1999', true },
	{ '2018-39', 'Late 2018', true },
	{ '20XX', '2000–2099', true },
} ) do
	local text, uncertain = FD.format( c[1] )
	eq( c[1] .. ' formats', text, c[2] )
	eq( c[1] .. ' uncertain', uncertain, c[3] )
end
for _, s in ipairs( { 'nonsense', '1996-13', '[..]', '{1997,1998}', '96' } ) do
	eq( "'" .. s .. "' formats to nothing", FD.format( s ), nil )
end
eq( 'nil formats to nothing', FD.format( nil ), nil )
eq( "'' formats to nothing", FD.format( '' ), nil )

-- every EDTF parse() writes comes back out as text that parse() reads to the
-- same EDTF, with no Manual of Style advice. 20XX has no plain spelling, so
-- only its bounds survive.
for _, c in ipairs( CASES ) do
	local text = FD.format( c[2] )
	local r, problem = FD.parse( text or '' )
	if c[2] == '20XX' then
		eq( c[2] .. ' round trip bounds', r and ( r.earliest .. '/' .. r.latest ), c[3] .. '/' .. c[4] )
	else
		eq( c[2] .. ' round trips via "' .. tostring( text ) .. '"', r and r.edtf, c[2] )
	end
	eq( c[2] .. ' is written the standard way', problem, nil )
end

-- fromCargo: a Date column at its precision
eq( 'year precision', FD.fromCargo( '2011-01-01', '3' ), '2011' )
eq( 'month precision', FD.fromCargo( '2011-05-01', 2 ), '2011-05' )
eq( 'day precision', FD.fromCargo( '2011-05-04', '1' ), '2011-05-04' )
eq( 'no precision is a day', FD.fromCargo( '2011-05-04', nil ), '2011-05-04' )
eq( 'empty is nothing', FD.fromCargo( '', '3' ), nil )
eq( 'year precision formats', FD.format( FD.fromCargo( '2011-01-01', '3' ) ), '2011' )

-- format at year precision: what a span of years shows
for _, c in ipairs( {
	{ '1996-05-04', '1996' },
	{ '1996-05', '1996' },
	{ '2000-37', '2000' },
	{ '2022-22', '2022' },
	{ '[..1978-07]', '1978 or earlier' },
	{ '[2000-04..2000-08]', '2000' },
	{ '[1999-11..2000-02]', '1999–2000' },
	{ '[1966~..1968~]', 'c. 1966–1968' },
	{ '1993-05?', '1993?' },
	{ '199X', '1990s' },
} ) do
	eq( c[1] .. ' as a year', FD.format( c[1], { year = true } ), c[2] )
end

-- stack: an uncertain date in a narrow column, as above / year / below
for _, c in ipairs( {
	{ '2028-39', 'Late|2028|' }, { '2027-38', 'Mid|2027|' }, { '2027-21', 'Spring|2027|' },
	{ '[2026..]', '|2026|or later' }, { '[2026-05..]', '|2026|or later' }, { '[..2026]', '|2026|or earlier' },
	{ '[2027..2029]', '|2027|to 2029' }, { '[2027-04..2027-08]', '|2027|' },
	{ '2028~', 'c.|2028|' }, { '2028?', '|2028?|' }, { '202X', '||2020s' },
	{ '2028', '||' }, { '2028-05', '||' }, { '2028-05-04', '||' }, { '', '||' }, { 'nonsense', '||' },
} ) do
	local a, y, b = FD.stack( c[1] )
	eq( c[1] .. ' stacked', ( a or '' ) .. '|' .. ( y or '' ) .. '|' .. ( b or '' ), c[2] )
end
eq( 'nothing stacked', FD.stack( nil ), nil )

-- span: a stint's years, or an attraction's in a disambiguator
eq( 'span both exact', FD.span( '1989-05-04', '1997' ), '1989–1997' )
eq( 'span uncertain start', FD.span( '[..1989]', '1997' ), '1989 or earlier – 1997' )
eq( 'span uncertain end', FD.span( '1950~', '196X' ), 'c. 1950 – 1960s' )
eq( 'span open', FD.span( '1989', nil ), '1989–' )
eq( 'span open, uncertain', FD.span( '[..1989]', nil ), '1989 or earlier –' )
eq( 'span no start', FD.span( nil, '1997' ), '–1997' )
eq( 'span no start, uncertain end', FD.span( nil, '[1997..1998]' ), '– 1997–1998' )
eq( 'span nothing', FD.span( nil, nil ), nil )
eq( 'span unreadable end ignored', FD.span( '1989', 'nonsense' ), '1989–' )
eq( 'fromCargo passes a bare year', FD.fromCargo( '1989' ), '1989' )
eq( 'fromCargo takes a number', FD.fromCargo( 1989 ), '1989' )

print( string.format( '\n=== FuzzyDate: %d passed, %d failed ===', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
