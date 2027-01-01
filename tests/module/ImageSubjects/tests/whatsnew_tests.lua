-- Offline battery for Module:NewAndUpcoming — the main page's "what's new"
-- band. Run: lua5.4 tests/whatsnew_tests.lua (from the harness root)
--
-- What this can and can't prove: the mock is structural, so it checks the
-- queries the module builds, the merge across the three attraction tables, and
-- the emitted class/markup shape. It does not prove Cargo accepts the SQL —
-- that was verified against the live wiki separately, and the shapes asserted
-- here are the ones those live queries returned.

local H = require('bootstrap')
local cargo = H.cargo

local NewAndUpcoming = require('Module:NewAndUpcoming')

local passed, failed = 0, 0
local function ok(cond, msg)
	if cond then passed = passed + 1
	else failed = failed + 1; print('  FAIL: ' .. tostring(msg)) end
end
local function eq(a, b, msg)
	if a == b then passed = passed + 1
	else failed = failed + 1
		print(string.format('  FAIL: %s\n    expected: %s\n    got:      %s',
			tostring(msg), tostring(b), tostring(a)))
	end
end
local function has(haystack, needle, msg)
	ok(tostring(haystack):find(needle, 1, true) ~= nil,
		(msg or needle) .. '\n    in: ' .. tostring(haystack))
end
local function hasNot(haystack, needle, msg)
	ok(tostring(haystack):find(needle, 1, true) == nil,
		(msg or needle) .. '\n    in: ' .. tostring(haystack))
end
local function battery(name, fn)
	print('== ' .. name)
	cargo.reset()
	fn()
end

--- Answer each of the three per-table queries with the rows keyed by table.
--- `_pageData` under its own key answers the thumbnail file lookup.
local function byTable(map)
	return function(tables)
		if tables == '_pageData' then return map._pageData or {} end
		local mainTable = tables:match('^([^,]+)')
		return map[mainTable] or {}
	end
end

--- Replace Module:ImageGallery for one battery. The real one is exercised by
--- run_tests.lua; what matters here is the contract between the two — which
--- pages get handed over, and that the answer becomes the thumbnail.
local function stubGallery(leadFn)
	local previous = package.loaded['Module:ImageGallery']
	package.loaded['Module:ImageGallery'] = { leadFilesFor = leadFn }
	return function() package.loaded['Module:ImageGallery'] = previous end
end

local function row(pageTitle, name, park, date, prec)
	return {
		PageTitle = pageTitle, Name = name, Park = park,
		SortDate = date, Prec = prec,
		Location = '', State = '', Country = '',
	}
end

--------------------------------------------------------------------------------
battery('recently_opened — merges three tables and keeps the newest overall', function()
	cargo.setResponder(byTable({
		Roller_Coasters = {
			row('NightFlight Expedition', 'NightFlight Expedition', '[[Dollywood]]', '2026-08-19', '1'),
			row('Valtor', 'Valtor', '[[Mandoria]]', '2026-07-10', '1'),
		},
		Rides = {
			row('Anarchy', 'Anarchy', '[[Kissel Entertainment]]', '2026-08-20', '1'),
		},
		Water_Slides = {
			row('Aspen Falls', 'Aspen Falls', '[[Water World Colorado]]', '2026-07-16', '1'),
		},
	}))

	local out = NewAndUpcoming.recently_opened({ args = {} })

	eq(cargo.calls[1].tables, 'Roller_Coasters', 'one query per attraction table, in order')
	eq(cargo.calls[2].tables, 'Rides', 'one query per attraction table, in order')
	eq(cargo.calls[3].tables, 'Water_Slides', 'one query per attraction table, in order')

	-- The merge is the whole point: the newest row comes from Rides, which was
	-- queried second, so table order must not survive into the output.
	local anarchy = out:find('Anarchy', 1, true)
	local nightflight = out:find('NightFlight Expedition', 1, true)
	ok(anarchy and nightflight and anarchy < nightflight,
		'20 August (Rides) outranks 19 August (Roller_Coasters)')

	has(out, 'class="home-card home-list-card"', 'card reuses the shared .home-card shell')
	has(out, 'Recently opened', 'default heading')
	has(out, '[[Anarchy|Anarchy]]', 'title links the page')
	has(out, 'Kissel Entertainment', 'park subtitle, wikilink stripped')
	has(out, '20 August 2026', 'day-precision date rendered in full')
end)

--------------------------------------------------------------------------------
battery('recently_opened — the query demands day precision and a past date', function()
	cargo.setResponder(byTable({}))
	NewAndUpcoming.recently_opened({ args = {} })

	local call = cargo.calls[1]
	eq(call.tables, 'Roller_Coasters', 'single table, no join')
	has(call.fields, 'Roller_Coasters._pageTitle=PageTitle', 'fields are table-qualified')
	-- Cargo rejects a table-qualified __precision in a SELECT list, so this one
	-- column must stay bare. Qualifying it fails on-wiki, not here.
	has(call.fields, ',Opened__precision=Prec', 'precision column selected unqualified')
	hasNot(call.fields, 'Roller_Coasters.Opened__precision', 'precision is never qualified in fields')
	has(call.args.where, 'Roller_Coasters.Opened__precision = 1',
		'year-only dates (stored as 1 January) are excluded')
	has(call.args.where, 'Roller_Coasters.Opened <= CURDATE()', 'future Opened values excluded')
	has(call.args.where, 'INTERVAL 2 YEAR', 'bounded window')
	eq(call.args.orderBy, 'Roller_Coasters.Opened DESC', 'newest first')
	eq(call.args.limit, 10, 'bounded fetch per table')
end)

--------------------------------------------------------------------------------
battery('opening_soon — soonest first, each date at its true precision', function()
	cargo.setResponder(byTable({
		Roller_Coasters = {
			row('Zéphyr', 'Zéphyr', '[[Parc Ange Michel]]', '2027-01-01', '3'),
			row('Bettys Beerchen Boomerang', 'Bettys Beerchen Boomerang',
				'[[Karls Erlebnis-Dorf Elstal]]', '2026-10-17', '1'),
		},
		Rides = {
			row('Unknown (Salitre Magico)', 'Unknown', '[[Salitre Magico]]', '2026-12-01', '2'),
		},
	}))

	local out = NewAndUpcoming.opening_soon({ args = {} })
	local call = cargo.calls[1]

	has(call.args.where, 'Roller_Coasters.Opening >= CURDATE()', 'future openings only')
	hasNot(call.args.where, 'precision', 'no precision filter: almost nothing has a firm date')
	has(call.args.orderBy, 'Roller_Coasters.Opening__precision ASC',
		'a firm date outranks a vague one on the same day')

	local oct = out:find('17 October 2026', 1, true)
	local dec = out:find('December 2026', 1, true)
	local year = out:find('>2027<', 1, true)
	ok(oct and dec and year and oct < dec and dec < year, 'ascending, soonest first')
	hasNot(out, '1 January 2027', 'a year-only date never claims a day')
end)

--------------------------------------------------------------------------------
battery('opening_soon — the merge breaks a tie on precision, not table order', function()
	-- Both sit on 1 January 2027, but only one of them means it. The SQL can
	-- only order within a table, so this ordering exists solely in the merge.
	cargo.setResponder(byTable({
		Roller_Coasters = { row('Vague', 'Vague', '[[A Park]]', '2027-01-01', '3') },
		Rides           = { row('Firm', 'Firm', '[[B Park]]', '2027-01-01', '1') },
	}))
	local out = NewAndUpcoming.opening_soon({ args = {} })
	local firm, vague = out:find('Firm', 1, true), out:find('Vague', 1, true)
	ok(firm and vague and firm < vague, 'the real 1 January date leads the year-only ones')
end)

--------------------------------------------------------------------------------
battery('recently_created — joins _pageData and dates to the day', function()
	cargo.setResponder(byTable({
		Water_Slides = {
			{ PageTitle = 'Pelikaanduik (Roompot De Parel)', Name = 'Pelikaanduik',
			  Park = 'Roompot De Parel', Location = 'Domburg', State = '',
			  Country = 'Netherlands', SortDate = '2026-08-29 17:10:15' },
		},
	}))

	local out = NewAndUpcoming.recently_created({ args = {} })
	local call = cargo.calls[1]

	eq(call.tables, 'Roller_Coasters,_pageData', 'joined query')
	-- The mock rejects any arg key the real library ignores, so a `joinOn` here
	-- (the MCP tool's spelling) would fail this battery rather than the wiki.
	eq(call.args.join, 'Roller_Coasters._pageID = _pageData._pageID', 'join on page id')
	eq(call.args.orderBy, '_pageData._creationDate DESC', 'newest article first')
	hasNot(call.fields, '__precision', 'a creation timestamp has no precision to select')

	has(out, 'Recently created', 'default heading')
	has(out, '29 August 2026', 'timestamp rendered to the day')
	has(out, 'Roompot De Parel', 'an unlinked Park value survives cleanName')
end)

--------------------------------------------------------------------------------
battery('a row with no park falls back to its place fields', function()
	cargo.setResponder(byTable({
		Rides = { {
			PageTitle = 'Rotor (Crealy Theme Park)', Name = 'Rotor', Park = '',
			Location = 'Exeter, Devon, England', State = '', Country = 'UK',
			SortDate = '2026-07-31', Prec = '1',
		} },
	}))
	local out = NewAndUpcoming.recently_opened({ args = {} })
	has(out, 'Exeter, Devon, England, UK', 'location and country, empty State dropped')
end)

--------------------------------------------------------------------------------
battery('an empty card still renders, so the grid keeps three columns', function()
	cargo.setResponder(byTable({}))
	local out = NewAndUpcoming.opening_soon({ args = {} })
	has(out, 'home-list__empty', 'empty state, not an empty string')
	has(out, 'No announced openings.', 'says so in words')
	has(out, 'home-card', 'the card shell is still there')
end)

--------------------------------------------------------------------------------
battery('a failing table contributes nothing and does not take the card down', function()
	cargo.setResponder(function(tables)
		if tables:match('^Rides') then error('Cargo exploded') end
		return { row('Valtor', 'Valtor', '[[Mandoria]]', '2026-07-10', '1') }
	end)
	local out = NewAndUpcoming.recently_opened({ args = {} })
	has(out, 'Valtor', 'the surviving tables still render')
end)

--------------------------------------------------------------------------------
battery('title and "view all" are overridable from the template', function()
	cargo.setResponder(byTable({
		Rides = { row('Anarchy', 'Anarchy', '[[Kissel Entertainment]]', '2026-08-20', '1') },
	}))
	local out = NewAndUpcoming.recently_opened({
		args = { title = 'New rides', more = 'Special:NewPages', morelabel = 'More' },
	})
	has(out, 'New rides', 'heading override')
	has(out, '[[Special:NewPages|More]]', 'view-all link with its own label')
end)

--------------------------------------------------------------------------------
battery('the title falls back to the page name when Name is blank', function()
	cargo.setResponder(byTable({
		Rides = { row('Unknown Minecraft Coaster', '', '[[Chessington]]', '2026-08-20', '1') },
	}))
	local out = NewAndUpcoming.recently_opened({ args = {} })
	has(out, '[[Unknown Minecraft Coaster|Unknown Minecraft Coaster]]', 'page title stands in')
end)

--------------------------------------------------------------------------------
battery('thumbnails — an Image= that resolves to a file becomes the picture', function()
	local restore = stubGallery(function() return {} end)
	cargo.setResponder(byTable({
		Rides = { {
			PageTitle = 'Anarchy', Name = 'Anarchy', Park = '[[Kissel Entertainment]]',
			Location = '', State = '', Country = '', Image = 'Anarchy 2026.jpg',
			SortDate = '2026-08-20', Prec = '1',
		} },
		_pageData = { { PageTitle = 'Anarchy 2026.jpg', PageName = 'File:Anarchy 2026.jpg' } },
	}))

	local out = NewAndUpcoming.recently_opened({ args = {} })
	has(out, '[[File:Anarchy 2026.jpg|120px|link=|alt=]]',
		'requested wider than the 44px tile, unlinked and decorative')
	hasNot(out, 'home-list__thumb--empty', 'no placeholder where a photo was found')

	-- The file lookup is one query for the whole card, not one per row.
	local pageDataCalls = 0
	for _, c in ipairs(cargo.calls) do
		if c.tables == '_pageData' then pageDataCalls = pageDataCalls + 1 end
	end
	eq(pageDataCalls, 1, 'file resolution is batched')
	restore()
end)

--------------------------------------------------------------------------------
battery('thumbnails — a row with no Image= goes to the lead cascade', function()
	local asked
	local restore = stubGallery(function(names)
		asked = names
		return { Valtor = 'File:Valtor lead.jpg' }
	end)
	cargo.setResponder(byTable({
		Roller_Coasters = { row('Valtor', 'Valtor', '[[Mandoria]]', '2026-07-10', '1') },
	}))

	local out = NewAndUpcoming.recently_opened({ args = {} })
	eq(#asked, 1, 'exactly the photoless pages are handed over')
	eq(asked[1], 'Valtor', 'by page title')
	has(out, '[[File:Valtor lead.jpg|120px|link=|alt=]]', 'the cascade answer is used')
	restore()
end)

--------------------------------------------------------------------------------
battery('thumbnails — an Image= that resolves to nothing keeps the placeholder', function()
	-- A logo, or a red link: _pageData returns no row for it. The cascade is
	-- deliberately not consulted as a second chance, so this must not silently
	-- fall through to it.
	local cascadeAsked = false
	local restore = stubGallery(function(names)
		if #names > 0 then cascadeAsked = true end
		return { Anarchy = 'File:Should not be used.jpg' }
	end)
	cargo.setResponder(byTable({
		Rides = { {
			PageTitle = 'Anarchy', Name = 'Anarchy', Park = '[[Kissel Entertainment]]',
			Location = '', State = '', Country = '', Image = 'Anarchy logo.svg',
			SortDate = '2026-08-20', Prec = '1',
		} },
		_pageData = {},
	}))

	local out = NewAndUpcoming.recently_opened({ args = {} })
	ok(cascadeAsked == false, 'a row with an Image= is never sent to the cascade')
	has(out, 'home-list__thumb--empty', 'placeholder tile, so the column stays aligned')
	hasNot(out, 'Should not be used', 'the cascade answer is not used as a fallback')
	restore()
end)

--------------------------------------------------------------------------------
battery('thumbnails — a failing cascade costs pictures, not the card', function()
	local restore = stubGallery(function() error('ImageGallery exploded') end)
	cargo.setResponder(byTable({
		Roller_Coasters = { row('Valtor', 'Valtor', '[[Mandoria]]', '2026-07-10', '1') },
	}))

	local out = NewAndUpcoming.recently_opened({ args = {} })
	has(out, 'Valtor', 'the row still renders')
	has(out, 'home-list__thumb--empty', 'with a placeholder')
	restore()
end)

--------------------------------------------------------------------------------
battery('thumbnails — the real Module:ImageGallery is reachable and survives', function()
	-- No stub: proves the require path and the pcall around it hold against the
	-- module that actually ships, whatever the mock answers its queries with.
	cargo.setResponder(byTable({
		Roller_Coasters = { row('Valtor', 'Valtor', '[[Mandoria]]', '2026-07-10', '1') },
	}))
	local out = NewAndUpcoming.recently_opened({ args = {} })
	has(out, 'Valtor', 'the card renders through the real lead-photo helper')
end)

--------------------------------------------------------------------------------
print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
