-- Offline battery for the park gallery: Module:ImageGallery/data.photosAtPark
-- and Module:ImageGallery.parkGallery. Run: lua5.4 tests/park_gallery_tests.lua
-- (from the harness root)
--
-- Structural, like the rest of this harness: it proves which photos land where,
-- which attractions count as gaps, and the markup contracts the two gadgets
-- read. It does not prove Cargo accepts the SQL.

local H = require('bootstrap')
local cargo = H.cargo

local ImageGallery = require('Module:ImageGallery')
local data = require('Module:ImageGallery/data')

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
	ok(tostring(haystack):find(needle, 1, true) ~= nil, msg or needle)
end
local function hasNot(haystack, needle, msg)
	ok(tostring(haystack):find(needle, 1, true) == nil, msg or ('not: ' .. needle))
end
local function countOf(haystack, needle)
	local n, from = 0, 1
	while true do
		local s, e = tostring(haystack):find(needle, from, true)
		if not s then return n end
		n, from = n + 1, e + 1
	end
end
local function battery(name, fn)
	print('== ' .. name)
	cargo.reset(); ImageGallery._resetCache()
	ImageGallery._resetRenderClaim(); ImageGallery._resetSubjectClaim()
	ImageGallery._resetUploadClaim(); ImageGallery._resetSubjectNames()
	ImageGallery._resetDisplayNames()
	fn()
end
local function frameWith(args)
	return setmetatable({ args = args or {} }, { __index = H.frame })
end
local function whereOf(args) return (args or {}).where or '' end

--------------------------------------------------------------------------------
-- Fixture: a trimmed Alton Towers. Real titles and statuses; photo files made up.
--------------------------------------------------------------------------------

local PARK = 'Alton Towers'

local PARK_PHOTOS = {
	{ File = 'File:Alton Towers entrance 2019.jpg', Park = 'Alton Towers', Date = '2019-05-01', DatePrecision = '1' },
	-- The collation lets this through the IN; it is another page's photo.
	{ File = 'File:Some other park.jpg', Park = 'alton towers' },
}

local function other(file, attraction, date)
	return { File = file, Park = PARK, Attraction = attraction, Date = date or '2018-01-01', DatePrecision = '1' }
end

local OTHER_PHOTOS = {
	other('File:Galactica 2019.jpg', 'Galactica (Alton Towers)', '2019-06-01'),
	-- Filed under Galactica's old title: a redirect, resolved below.
	other('File:Air 2005.jpg', 'Air (Alton Towers)', '2005-06-01'),
	-- One photo, two attractions: it belongs to both, and counts once.
	other('File:Galactica and Rita.jpg', 'Galactica (Alton Towers)#Rita'),
	other('File:Corkscrew 1990.jpg', 'Corkscrew (Alton Towers)', '1990-01-01'),
	other('File:Thunderlooper 1992.jpg', 'Katapul', '1992-01-01'),
	-- Filed against an attraction the roster does not place here.
	other('File:Mystery 2001.jpg', 'Mystery Ride', '2001-01-01'),
	-- Names no attraction at all.
	other('File:Unknown at Alton Towers.jpg', '', '2015-01-01'),
}

local CURRENT = {
	Roller_Coasters = {
		{ _pageName = 'Galactica (Alton Towers)', Name = 'Galactica', Status = 'operating', Opened = '2002-03-16' },
		{ _pageName = 'Rita', Name = 'Rita', Status = 'operating' },
		{ _pageName = 'The Smiler', Name = 'The Smiler', Status = 'operating' },
		{ _pageName = 'Corkscrew (Alton Towers)', Name = 'Corkscrew', Status = 'defunct',
		  Opened = '1980-04-04', Closed = '2008-11-09' },
	},
	Rides = {
		{ _pageName = 'Skyride (Alton Towers)', Name = 'Skyride', Status = 'operating' },
		-- Status as the wiki stores it: capitalised.
		{ _pageName = 'Alton Towers Dungeon', Name = 'Alton Towers Dungeon', Status = 'Standing but not operating' },
		{ _pageName = 'New Ride', Name = 'New Ride', Status = 'under construction' },
		{ _pageName = 'Old Dodgems', Name = 'Old Dodgems', Status = 'cancelled' },
	},
	Water_Slides = {},
}

local STINTS = {
	{ _pageName = 'Katapul', Name = 'Thunderlooper', Park = '[[Alton Towers]]',
	  Opened = '1990-01-01', Closed = '1996-11-03' },
	{ _pageName = 'Dragon Challenge (Barry Island Pleasure Park)', Name = 'Beastie',
	  Park = '[[Alton Towers]]', Opened = '1983-01-01', Closed = '2010-01-01' },
}

local function altonResponder(opts)
	opts = opts or {}
	return function(tables, fields, args)
		local where = whereOf(args)
		if tables == '_pageData' and where:find('_pageNameOrRedirect = "' .. PARK .. '"', 1, true) then
			return { { PageTitle = PARK } }
		end
		if tables == '_pageData' and where:find('_pageTitle IN', 1, true) then
			return {
				{ Title = 'Air (Alton Towers)', PageName = 'Galactica (Alton Towers)' },
				{ Title = 'Galactica (Alton Towers)', PageName = 'Galactica (Alton Towers)' },
			}
		end
		if tables == 'Images=I' and where:find('HOLDS NOT "Park"', 1, true) then
			return opts.other or OTHER_PHOTOS
		end
		if tables == 'Images=I' and where:find('HOLDS "Park"', 1, true) then
			return opts.park or PARK_PHOTOS
		end
		if CURRENT[tables] and where:find('_pageName IN', 1, true) then
			-- The past-location attraction lookup.
			if tables == 'Roller_Coasters' then
				return {
					{ _pageName = 'Katapul', Name = 'Katapul' },
					{ _pageName = 'Dragon Challenge (Barry Island Pleasure Park)', Name = 'Dragon Challenge' },
				}
			end
			return {}
		end
		if CURRENT[tables] then
			if tables == 'Rides' and opts.rides then return opts.rides end
			return CURRENT[tables]
		end
		if tables == 'Roller_Coaster_Past_Locations' then return STINTS end
		if tables == 'Amusement_Parks' then
			return { { Page = PARK, Status = opts.parkStatus } }
		end
		if tables:find('Amusement_Parks=PARK', 1, true) then
			return { { Page = PARK, N_park = 'Alton Towers' } }
		end
		return {}
	end
end

local function entryFor(result, page)
	for _, e in ipairs(result.attractions) do
		if e.page == page then return e end
	end
end

--------------------------------------------------------------------------------
battery('photosAtPark — photos go to the attraction they show, at this park', function()
	cargo.setResponder(altonResponder())
	local r = data.photosAtPark(PARK)

	eq(#r.parkPhotos, 1, 'one park photo; the case-twin row is dropped')
	eq(r.parkPhotos[1].file, 'File:Alton Towers entrance 2019.jpg', 'the real one')

	local galactica = entryFor(r, 'Galactica (Alton Towers)')
	eq(#galactica.photos, 3, 'Galactica: own title, old title via redirect, shared photo')
	eq(galactica.photos[1].file, 'File:Galactica 2019.jpg', 'newest first, as queried')
	eq(galactica.current, true, 'from its own infobox')
	eq(galactica.status, 'operating', 'status raw')
	eq(galactica.table, 'Roller_Coasters', 'table carried for the wizard type')

	eq(#entryFor(r, 'Rita').photos, 1, 'the shared photo is Rita\'s too')
	eq(#entryFor(r, 'The Smiler').photos, 0, 'on the roster with none: a gap')

	local katapul = entryFor(r, 'Katapul')
	eq(katapul.current, false, 'a stint, not its own infobox')
	eq(katapul.name, 'Thunderlooper', 'named as it was here')
	eq(katapul.closed, '1996-11-03', 'stint dates carried')
	eq(katapul.table, 'Roller_Coasters', 'current table, for the wizard type')
	eq(#katapul.photos, 1, 'its photo from here')

	local corkscrew = entryFor(r, 'Corkscrew (Alton Towers)')
	eq(corkscrew.opened, '1980-04-04', 'current rows carry Opened now')
	eq(corkscrew.closed, '2008-11-09', 'and Closed')

	local mystery = entryFor(r, 'Mystery Ride')
	ok(mystery and mystery.orphan, 'a photo against an off-roster attraction stays, as an orphan')

	eq(#r.unplaced, 1, 'a photo naming no attraction is unplaced')
	-- 1 park + 6 attraction files + 1 unplaced; the shared photo once.
	eq(r.total, 8, 'distinct files counted once')
end)

--------------------------------------------------------------------------------
battery('photosAtPark — the queries', function()
	cargo.setResponder(altonResponder())
	data.photosAtPark(PARK)
	local images = {}
	for _, call in ipairs(cargo.calls) do
		if call.tables == 'Images=I' then images[#images + 1] = call end
	end
	eq(#images, 2, 'two Images reads: the park, then everything else')
	for _, call in ipairs(images) do
		has(call.args.where, "I.Park IN ('Alton Towers')", 'keyed on where it was taken')
		has(call.args.where, 'I._pageName IS NOT NULL', 'phantom rows dropped')
	end
	has(images[2].args.where, 'HOLDS NOT "Logo"', 'logos are not photos')
	has(images[2].fields, 'I.Attraction=Attraction', 'the attraction list asked for')
	eq(images[2].args.limit, 5000, 'the batch ceiling, not 500')
end)

--------------------------------------------------------------------------------
battery('parkGallery — two cards; now open, former collapsed', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))

	eq(countOf(out, 'template-image-gallery__card template-image-gallery__group'), 2, 'present and former cards')
	eq(countOf(out, 'template-image-gallery__group'), 2, 'each card is one lightbox group, nothing else is')
	has(out, 'Photos at Alton Towers', 'present card title')
	has(out, 'Formerly at Alton Towers', 'former card title')
	has(out, 'open=yes', 'the present card is open')
	has(out, 'open=no', 'the former card is collapsed')
	local nowAt = out:find('Photos at Alton Towers', 1, true)
	local formerAt = out:find('Formerly at Alton Towers', 1, true)
	ok(nowAt < formerAt, 'present first')
end)

--------------------------------------------------------------------------------
battery('parkGallery — tiles: park first, then A–Z, stint-only', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	local nowCard = out:sub(1, out:find('Formerly at Alton Towers', 1, true))
	local formerCard = out:sub((out:find('Formerly at Alton Towers', 1, true)))

	has(nowCard, '1 photo of the park', 'the park tile')
	local park = nowCard:find('1 photo of the park', 1, true)
	local galactica = nowCard:find('[[Galactica (Alton Towers)|Galactica]]', 1, true)
	local rita = nowCard:find('[[Rita|Rita]]', 1, true)
	ok(park and galactica and rita and park < galactica and galactica < rita,
		'park leads, then A–Z')
	has(nowCard, '3 photos', 'Galactica counts all three')
	hasNot(nowCard, 'New Ride', 'under construction with no photo: not shown, not a gap')
	hasNot(nowCard, 'Old Dodgems', 'cancelled with no photo: nowhere')

	has(formerCard, '[[Katapul|Thunderlooper]]', 'a relocated ride, under its name here')
	has(formerCard, '1 photo · 1990–1996', 'with its years here')
	has(formerCard, '[[Corkscrew (Alton Towers)|Corkscrew]]', 'a defunct ride still on its own page')
	has(formerCard, '[[Mystery Ride|Mystery Ride]]', 'the orphan, in the former card')
	hasNot(formerCard, 'Galactica', 'present rides stay in the present card')

	eq(countOf(nowCard, 'data-image-gallery-section'), 3, 'one section index per present tile')
	has(nowCard, 'data-image-gallery-section="0"', 'indices from 0')
	hasNot(out, 'template-image-gallery__cell--more', 'below the cap: no view-all tile')
end)

--------------------------------------------------------------------------------
battery('parkGallery — an uncertain date shows as written (A9)', function()
	local katapul, dragon = STINTS[1], STINTS[2]
	local saved = { katapul.Opened, dragon.Opened }
	-- "1990 or earlier" leaves Opened empty; only the EDTF holds it.
	katapul.Opened, katapul.Opened_EDTF, katapul.Closed_EDTF = nil, '[..1990]', '1996-11-03'
	dragon.Opened, dragon.Opened_EDTF, dragon.Closed_EDTF = nil, '198X', '2010-01-01'
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	katapul.Opened, dragon.Opened = saved[1], saved[2]
	katapul.Opened_EDTF, katapul.Closed_EDTF, dragon.Opened_EDTF, dragon.Closed_EDTF = nil, nil, nil, nil

	has(out, '1 photo · 1990 or earlier – 1996', 'a tile: the stint years in words')
	has(out, '1980s–2010', 'a gap chip: a decade')
	hasNot(out, '1 photo · –1996', 'not just the end')
end)

--------------------------------------------------------------------------------
battery('parkGallery — gap lines count only the bundled statuses', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	local nowCard = out:sub(1, out:find('Formerly at Alton Towers', 1, true))
	local formerCard = out:sub((out:find('Formerly at Alton Towers', 1, true)))

	-- Operating + SBNO: Galactica, Rita, The Smiler, Skyride, Dungeon. No photo:
	-- the last three.
	has(nowCard, "'''3 of 5''' attractions here now have no photo yet", 'present gap line')
	has(nowCard, '[[Alton Towers Dungeon|Alton Towers Dungeon]]', 'SBNO counts as here now')
	has(nowCard, '[[Skyride (Alton Towers)|Skyride]]', 'a gap chip per attraction')
	-- Former: Corkscrew (defunct), Katapul and Dragon Challenge (stints). The
	-- orphan is never a gap, cancelled never either.
	has(formerCard, "'''1 of 3''' former attractions have no photo from their time here",
		'former gap line')
	has(formerCard, '[[Dragon Challenge (Barry Island Pleasure Park)|Beastie]]',
		'the gap links the current page under its name here')
	has(formerCard, '1983–2010', 'with its years here')
	eq(countOf(out, 'template-image-gallery__gap '), 4, 'four chips in all')
end)

--------------------------------------------------------------------------------
battery('parkGallery — a defunct park is one open card of everything it held', function()
	cargo.setResponder(altonResponder({ parkStatus = 'Defunct' }))
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))

	eq(countOf(out, 'template-image-gallery__card template-image-gallery__group'), 1, 'one card')
	hasNot(out, 'Formerly at Alton Towers', 'no former card')
	has(out, 'Photos at Alton Towers', 'titled as the present card')
	has(out, 'open=yes', 'open')
	eq(countOf(out, 'open=no'), 0, 'the card is not collapsed')
	eq(countOf(out, 'mw-collapsible mw-collapsed'), 1, 'only the unplaced line is')

	local park = out:find('1 photo of the park', 1, true)
	local corkscrew = out:find('[[Corkscrew (Alton Towers)|Corkscrew]]', 1, true)
	local galactica = out:find('[[Galactica (Alton Towers)|Galactica]]', 1, true)
	local thunder = out:find('[[Katapul|Thunderlooper]]', 1, true)
	ok(park and corkscrew and galactica and thunder
		and park < corkscrew and corkscrew < galactica and galactica < thunder,
		'park leads, then every attraction A–Z, present and past together')
	has(out, '3 photos · 2002–', 'years on every tile, an attraction still marked operating included')
	has(out, '[[Mystery Ride|Mystery Ride]]', 'the orphan stays')

	-- Smiler, Skyride, Dungeon (statuses not yet updated) + Dragon Challenge, of
	-- five now-statuses and three former.
	has(out, "'''4 of 8''' attractions have no photo from their time here", 'one gap line')
	hasNot(out, 'here now', 'no present-tense wording')
	has(out, "doesn't say what it shows", 'unplaced line still there')
end)

--------------------------------------------------------------------------------
battery('photosAtPark — the park\'s own status', function()
	cargo.setResponder(altonResponder({ parkStatus = 'defunct' }))
	eq(data.photosAtPark(PARK).parkStatus, 'defunct', 'raw, for the renderer to bundle')
	cargo.reset(); cargo.setResponder(altonResponder())
	eq(data.photosAtPark(PARK).parkStatus, nil, 'nil when unset')
end)

--------------------------------------------------------------------------------
battery('parkGallery — a gap chip carries its own upload subject', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	local chip = out:match('<span class="template%-image%-gallery__gap imageWizardDrop"[^>]*Beastie[^>]*>')
	ok(chip ~= nil, 'the Beastie chip is a trigger')
	chip = chip or ''
	has(chip, 'imageWizardDrop', 'the gadget binds it')
	has(chip, 'data-imagewizard-subject=', 'its own subject, not the page\'s')
	has(chip, '&quot;type&quot;:&quot;coaster&quot;', 'type from its table')
	has(chip, '&quot;page&quot;:&quot;Dragon Challenge (Barry Island Pleasure Park)&quot;',
		'the attraction edge is the current page')
	has(chip, '&quot;name&quot;:&quot;Beastie&quot;', 'named as it was here')
	has(chip, '&quot;page&quot;:&quot;Alton Towers&quot;', 'the park, and the page to reload')
end)

--------------------------------------------------------------------------------
battery('parkGallery — unplaced photos link to their File page, outside the lightbox', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	has(out, "'''1 photo''' taken here doesn't say what it shows", 'the line, singular')
	has(out, 'link=File:Unknown at Alton Towers.jpg', 'linked to where it gets fixed')
	local at = out:find('File:Unknown at Alton Towers.jpg', 1, true)
	local cellOpen = out:sub(1, at):match('.*<div class="([^"]*)"')
	eq(cellOpen, 'template-image-gallery__unplaced', 'not a lightbox cell')
end)

--------------------------------------------------------------------------------
battery('parkGallery — a gap line is a core collapsible, never a nested <details>', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	-- The lines sit inside the card's <details>. Parsoid ends an Extension:Details
	-- tag at the first </details> it meets, so a second one inside prints as text.
	eq(countOf(out, '<details '), 2, 'only the two cards are <details>')
	eq(countOf(out, 'template-image-gallery__gapline mw-collapsible'), 3, 'three lines')
	eq(countOf(out, 'template-image-gallery__gapline-summary mw-collapsible-toggle'), 3,
		'each opens from its summary line')
	eq(countOf(out, '<div class="mw-collapsible-content"><div class="template-image-gallery__gapline-body">'), 3,
		'one body per line, padded inside the part that collapses')
	eq(countOf(out, 'mw-collapsible mw-collapsed'), 1, 'only the unplaced line starts collapsed')
	local unplaced = out:sub((out:find('template-image-gallery__hint', 1, true)))
	has(unplaced:sub(1, unplaced:find('</div>', 1, true) or #unplaced),
		'Open one and use Edit file details', 'the hint sits inside that body')
end)

--------------------------------------------------------------------------------
battery('parkGallery — lightbox payload: one section per tile, with a summary', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	local nowCard = out:sub(1, out:find('Formerly at Alton Towers', 1, true))
	has(nowCard, 'imagelightbox-data', 'the card carries a payload')
	has(nowCard, '"sections":', 'as sections')
	has(nowCard, '"summary":"2 attractions and the park"', 'summarised in words')
	has(nowCard, '"subject":"Galactica"', 'a section names its attraction')
end)

--------------------------------------------------------------------------------
battery('parkGallery — shared photos: counted once, varied leads, view all once', function()
	-- A water park: one shot takes in several slides.
	local rides = {}
	for _, page in ipairs({ 'Alpha', 'Bravo', 'Charlie', 'Delta' }) do
		rides[#rides + 1] = { _pageName = page, Name = page, Status = 'operating' }
	end
	cargo.setResponder(altonResponder({ rides = rides, park = {}, other = {
		other('File:All four.jpg', 'Alpha#Bravo#Charlie#Delta', '2020-01-01'),
		other('File:Bravo and Charlie.jpg', 'Bravo#Charlie', '2019-01-01'),
		other('File:Alpha.jpg', 'Alpha', '2015-01-01'),
	} }))
	local saved = CURRENT.Roller_Coasters
	CURRENT.Roller_Coasters = {}
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	CURRENT.Roller_Coasters = saved

	has(out, 'card-meta">3 photos', 'the card counts files, not tile entries')

	-- Alpha leads with its own photo; Bravo with the newest; Charlie with the
	-- one Bravo left; Delta has only the shared one.
	local leads = {}
	for index, file in out:gmatch('data%-image%-gallery%-index="(%d+)"[^>]*>%[%[(File:[^|]+)') do
		leads[#leads + 1] = file .. '@' .. index
	end
	eq(table.concat(leads, ', '),
		'File:Alpha.jpg@1, File:All four.jpg@0, File:Bravo and Charlie.jpg@1, File:All four.jpg@0',
		'solo first, then unused, then newest; the index is the lead\'s place')

	local payload = out:match('"viewAll":(%b[])')
	ok(payload ~= nil, 'view all has its own sections')
	payload = payload or ''
	has(payload, '"subject":"Alpha"', 'a tile with a photo of its own keeps a section')
	hasNot(payload, '"subject":"Bravo"', 'one with only shared photos does not')
	has(payload, '"subject":"Several attractions"', 'the shared ones go together')
	eq(countOf(payload, '"title":"File:All four.jpg"'), 1, 'each photo once')
	ok(payload:find('All four', 1, true) < payload:find('Bravo and Charlie', 1, true),
		'shared photos newest first')
end)

--------------------------------------------------------------------------------
battery('parkGallery — an article\'s own |image= leads its tile, when taken here', function()
	local function leadsOf(out)
		local leads = {}
		for index, file in out:gmatch('data%-image%-gallery%-index="(%d+)"[^>]*>%[%[(File:[^|]+)') do
			leads[file] = index
		end
		return leads
	end
	local function withImages(galactica, park, katapul)
		return function(tables, fields, args)
			local rows = altonResponder()(tables, fields, args)
			local where = whereOf(args)
			if tables == 'Roller_Coasters' and not where:find('_pageName IN', 1, true) then
				local copy = {}
				for i, row in ipairs(rows) do
					copy[i] = setmetatable({ Image = row._pageName == 'Galactica (Alton Towers)'
						and galactica or nil }, { __index = row })
				end
				return copy
			end
			if tables == 'Roller_Coasters' and where:find('_pageName IN', 1, true) then
				for _, row in ipairs(rows) do
					if row._pageName == 'Katapul' then row.Image = katapul end
				end
			end
			if tables == 'Amusement_Parks' then rows[1].Image = park end
			return rows
		end
	end

	-- Galactica's photos here, newest first: 2019, then Air 2005, then the shared one.
	cargo.setResponder(withImages('Air_2005.jpg', 'Alton Towers entrance 2019.jpg', 'Thunderlooper 1992.jpg'))
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	local leads = leadsOf(out)
	eq(leads['File:Air 2005.jpg'], '1', 'Galactica leads with its |image=, opening on it')
	eq(leads['File:Galactica 2019.jpg'], nil, 'not with its newest')
	eq(leads['File:Alton Towers entrance 2019.jpg'], '0', 'the park\'s own |image= leads its tile')
	eq(leads['File:Thunderlooper 1992.jpg'], '0', 'a stint reads its attraction\'s |image= too')

	local r = data.photosAtPark(PARK)
	eq(entryFor(r, 'Galactica (Alton Towers)').image, 'Air_2005.jpg', 'the raw value is carried')
	eq(r.parkImage, 'Alton Towers entrance 2019.jpg', 'and the park\'s')
	local asked = {}
	for _, call in ipairs(cargo.calls) do
		if call.tables == 'Amusement_Parks' then has(call.fields, 'Image=Image', 'the park image asked for') end
		if call.tables == 'Roller_Coasters' then asked[#asked + 1] = call.fields end
	end
	for _, fields in ipairs(asked) do has(fields, 'Image', 'every attraction read asks for Image') end

	-- An |image= taken somewhere else is not adopted: the tile is the photos from here.
	cargo.reset(); ImageGallery._resetCache(); ImageGallery._resetRenderClaim()
	cargo.setResponder(withImages('File:Galactica at Blackpool.jpg'))
	leads = leadsOf(ImageGallery.parkGallery(frameWith({ page = PARK })))
	eq(leads['File:Galactica 2019.jpg'], '0', 'an |image= from elsewhere: the usual lead')
	eq(leads['File:Galactica at Blackpool.jpg'], nil, 'and the other photo is not adopted')
end)

--------------------------------------------------------------------------------
battery('parkGallery — no shared photos: no viewAll', function()
	local rides = {}
	for _, page in ipairs({ 'Alpha', 'Bravo' }) do
		rides[#rides + 1] = { _pageName = page, Name = page, Status = 'operating' }
	end
	cargo.setResponder(altonResponder({ rides = rides, park = {}, other = {
		other('File:Alpha.jpg', 'Alpha'), other('File:Bravo.jpg', 'Bravo'),
	} }))
	local saved = CURRENT.Roller_Coasters
	CURRENT.Roller_Coasters = {}
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	CURRENT.Roller_Coasters = saved
	hasNot(out, '"viewAll"', 'the tile sections already hold each photo once')
end)

--------------------------------------------------------------------------------
battery('parkGallery — over the cap: the placeholder spends a slot too', function()
	local rides, photos = {}, {}
	for i = 1, 14 do
		local page = string.format('Ride %02d', i)
		rides[#rides + 1] = { _pageName = page, Name = page, Status = 'operating' }
		photos[#photos + 1] = other('File:' .. page .. '.jpg', page)
	end
	cargo.setResponder(altonResponder({ rides = rides, other = photos, park = {} }))
	local saved = CURRENT.Roller_Coasters
	CURRENT.Roller_Coasters = {}
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	CURRENT.Roller_Coasters = saved

	-- Twelve slots: the park placeholder, ten photo tiles, then view-all.
	has(out, 'template-image-gallery__cell--add', 'the park placeholder leads')
	eq(countOf(out, 'data-image-gallery-section'), 10, 'ten photo tiles')
	has(out, 'template-image-gallery__cell--more', 'then the view-all tile')
	has(out, 'View all 14', 'counting every photo in the card')
	hasNot(out, '[[Ride 14|Ride 14]]', 'the fourteenth has no tile')
	has(out, '"subject":"Ride 14"', 'but is in the payload view all opens')
end)

--------------------------------------------------------------------------------
battery('parkGallery — no photo of the park itself: a placeholder tile leads', function()
	cargo.setResponder(altonResponder({ park = {} }))
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	local nowCard = out:sub(1, out:find('Formerly at Alton Towers', 1, true))

	local cell = nowCard:match('<div class="template%-image%-gallery__cell [^"]*__cell%-%-add[^"]*"[^>]*>')
	ok(cell ~= nil, 'the cell is the drop zone')
	cell = cell or ''
	has(cell, 'imageWizardDrop', 'which the wizard binds')
	hasNot(cell, 'data-imagewizard-subject',
		'no subject of its own: the page payload already depicts the park')
	has(nowCard, 'No photo of the park yet', 'the tile says what is missing')
	has(nowCard, '[[Coasterpedia:Image Wizard|Add a photo]]',
		'and is a plain link without the gadget')
	has(nowCard, 'Alton Towers</div>', 'named, like every other tile')

	-- It leads, in the slot the park's own photo tile would have taken.
	local add = nowCard:find('template-image-gallery__cell--add', 1, true)
	local galactica = nowCard:find('[[Galactica (Alton Towers)|Galactica]]', 1, true)
	ok(add and galactica and add < galactica, 'ahead of the attractions')

	-- Not a section: there is no photo behind it to open.
	eq(countOf(nowCard, 'data-image-gallery-section'), 2, 'one section per PHOTO tile')
	has(nowCard, '"summary":"2 attractions"', 'and the summary counts those')
	hasNot(out, 'template-image-gallery--prompt', 'the whole-block prompt stays away')
end)

--------------------------------------------------------------------------------
battery('parkGallery — the park with a photo gets a tile, not a placeholder', function()
	cargo.setResponder(altonResponder())
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	hasNot(out, 'template-image-gallery__cell--add', 'nothing missing, nothing asked for')
end)

--------------------------------------------------------------------------------
battery('parkGallery — photos of none of it, but attractions to ask about', function()
	cargo.setResponder(altonResponder({ other = {}, park = {} }))
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	has(out, 'template-image-gallery__card', 'the card still frames the lines')
	has(out, 'attractions here now have no photo yet', 'which is what it has to say')
	has(out, 'template-image-gallery__cell--add', 'the park is a gap here too')
	hasNot(out, 'imagelightbox-data', 'no payload with nothing to show')
	-- The card is the frame; a dashed prompt inside it would be a box in a box.
	hasNot(out, 'template-image-gallery--prompt', 'and no prompt inside the card')
end)

--------------------------------------------------------------------------------
battery('parkGallery — nothing photographed and nothing to ask for: no card', function()
	-- A park with no attraction pages of its own: the block IS the prompt, the
	-- same one an attraction with no photos gets.
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coaster_Past_Locations' or CURRENT[tables] then return {} end
		return altonResponder({ other = {}, park = {} })(tables, fields, args)
	end)
	local out = ImageGallery.parkGallery(frameWith({ page = PARK }))
	has(out, 'template-image-gallery--prompt', 'the dashed drop zone')
	has(out, 'imageWizardDrop', 'all of it takes a dropped photo')
	has(out, 'No photos taken at Alton Towers yet', 'named')
	has(out, 'If you have one, add it.', 'in the gallery\'s own words')
	has(out, 'Upload a photo', 'with the button, since no card header carries one')
	hasNot(out, 'template-image-gallery__card', 'and no card around it')
	hasNot(out, 't-collapsible-card', 'nothing to collapse')
	hasNot(out, 'template-image-gallery__cell--add',
		'and no placeholder tile: this block already IS the drop zone')
end)

--------------------------------------------------------------------------------
battery('photosAtPark — an accented redirect does not cost the page its own title', function()
	-- Six Flags Mexico, live: the article is "Six Flags Mexico", the redirect
	-- "Six Flags México", and photos are filed under both. findAllTitlesForPage
	-- GROUPs BY title under Cargo's accent-blind collation, so the two share one
	-- group and the row that comes back is the redirect's spelling. The page's
	-- own title is added in Lua; without it every photo filed under the plain
	-- spelling failed the exact-title guard and every attraction read as a gap.
	local MX = 'Six Flags Mexico'
	cargo.setResponder(function(tables, fields, args)
		local where = whereOf(args)
		if tables == '_pageData' and where:find('_pageNameOrRedirect = "' .. MX .. '"', 1, true) then
			return { { PageTitle = 'Six Flags México' } }
		end
		if tables == '_pageData' and where:find('_pageTitle IN', 1, true) then
			return { { Title = 'Batman The Ride (Six Flags Mexico)',
			           PageName = 'Batman The Ride (Six Flags Mexico)' } }
		end
		if tables == 'Images=I' and where:find('HOLDS NOT "Park"', 1, true) then
			return {
				{ File = 'File:Batman The Ride (Six Flags Mexico) 2012 01.jpg',
				  Park = 'Six Flags Mexico', Attraction = 'Batman The Ride (Six Flags Mexico)',
				  Date = '2012-01-01', DatePrecision = '1' },
				{ File = 'File:Batman accented.jpg',
				  Park = 'Six Flags México', Attraction = 'Batman The Ride (Six Flags Mexico)',
				  Date = '2011-01-01', DatePrecision = '1' },
			}
		end
		if tables == 'Roller_Coasters' and not where:find('_pageName IN', 1, true) then
			return { { _pageName = 'Batman The Ride (Six Flags Mexico)',
			           Name = 'Batman The Ride', Status = 'operating' } }
		end
		if tables == 'Amusement_Parks' then return { { Page = MX } } end
		return {}
	end)

	local r = data.photosAtPark(MX)
	local batman = entryFor(r, 'Batman The Ride (Six Flags Mexico)')
	ok(batman ~= nil, 'the roster row is there')
	eq(#batman.photos, 2, 'both spellings of the park are this park')
	eq(r.total, 2, 'and both count')

	-- Both titles reach the photo query, the page's own first.
	for _, call in ipairs(cargo.calls) do
		if call.tables == 'Images=I' then
			has(call.args.where, "'Six Flags Mexico'", 'the article title is asked for')
			has(call.args.where, "'Six Flags México'", 'and the redirect')
		end
	end
end)

--------------------------------------------------------------------------------
battery('gallery — {{Image gallery}} on a park page draws the park gallery', function()
	cargo.setResponder(function(tables, fields, args)
		-- The attraction and park probes of imagesFor find nothing.
		if tables == 'Images=I,_pageData=PD' then return {} end
		return altonResponder()(tables, fields, args)
	end)
	local out = ImageGallery.gallery(frameWith({ page = PARK }))
	has(out, 'template-image-gallery--park', 'the park gallery')
	eq(ImageGallery.parkGallery(frameWith({ page = PARK })), '', 'and a later footer stands down')
end)

--------------------------------------------------------------------------------
print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
