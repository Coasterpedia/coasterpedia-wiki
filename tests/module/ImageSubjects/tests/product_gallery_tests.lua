-- Offline battery for the product gallery: Module:ImageGallery/data.photosOfProduct
-- and Module:ImageGallery.productGallery. Run: lua5.4 tests/product_gallery_tests.lua
-- (from the harness root)
--
-- Structural, like the park battery: which units land in which card, which
-- count as gaps, what a chip files its photo against, and the markup contracts
-- the lightbox and wizard gadgets read. It does not prove Cargo accepts the SQL.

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
-- Fixture: a trimmed Vekoma Boomerang. Real titles; statuses and photos made up
-- where the real ones would not exercise a path.
--------------------------------------------------------------------------------

local PRODUCT = 'Boomerang (Vekoma product)'
-- The product's old title, still cited by some installations.
local OLD_TITLE = 'Boomerang (Vekoma model)'

local UNITS = {
	{ Page = 'Boomerang (Worlds of Fun)', Name = 'Boomerang', Park = '[[Worlds of Fun]]',
	  Status = 'operating', Opened = '1989-04-01' },
	-- Relocated: was Vampire at Kentucky Kingdom.
	{ Page = 'Flashback (Six Flags New England)', Name = 'Flashback',
	  Park = '[[Six Flags New England]]', Status = 'operating', Opened = '2000-05-01' },
	-- "1962 or earlier": no exact opening, only the date as written (A9).
	{ Page = 'Boomerang (Prater)', Name = 'Boomerang', Park = '[[Prater]]', Status = 'operating',
	  OpenedEdtf = '[..1962]' },
	-- Two piped links to one resort page, as Disney's Yacht and Beach Club stores it.
	{ Page = 'Kiddie Slide', Name = 'Kiddie Slide', Status = 'operating',
	  Park = "[[Beach Resort|Yacht Club]]<br />[[Beach Resort|Beach Club]]" },
	{ Page = 'Déjà Vu (Six Flags Over Georgia)', Name = 'Déjà Vu',
	  Park = '[[Six Flags Over Georgia]]', Status = 'Defunct',
	  Opened = '2001-01-01', Closed = '2007-01-01' },
	{ Page = 'Zydeco Scream', Name = 'Zydeco Scream', Park = '[[Zydeco Park]]',
	  Status = 'defunct', Opened = '1996-01-01', Closed = '2006-01-01' },
	{ Page = 'Boomerang (Mid America Adventure)', Name = 'Boomerang',
	  Park = '[[Mid America Adventure]]', Status = 'planned' },
	-- On the road with a showman: no park to file a photo under.
	{ Page = 'Boomerang Hyper Coaster', Name = 'Boomerang', Owner = 'Oscar Bruch',
	  Location = 'Travelling', Status = 'operating' },
}

local function photo(file, unit, park, date, extra)
	local row = {
		File = file, Park = park, Date = date, DatePrecision = '1',
		Attraction = unit, Via = unit, Target = unit,
	}
	for k, v in pairs(extra or {}) do row[k] = v end
	return row
end

-- Newest first, as the query orders them.
local PHOTOS = {
	-- Flashback's newest photo is from its old park: the cascade must still lead
	-- with the one from where it stands now.
	photo('File:Vampire 2021 scan.jpg', 'Flashback (Six Flags New England)', 'Kentucky Kingdom', '2021-01-01'),
	photo('File:Boomerang WoF 2019.jpg', 'Boomerang (Worlds of Fun)', 'Worlds of Fun', '2019-06-01'),
	photo('File:Flashback 2018.jpg', 'Flashback (Six Flags New England)', 'Six Flags New England', '2018-06-01'),
	-- The collation lets a case-twin through the IN; it is another page.
	photo('File:Twin.jpg', 'Boomerang (Worlds Of Fun)', 'Worlds of Fun', '2017-01-01',
		{ Target = 'Boomerang (Worlds Of Fun)', Via = 'Boomerang (Worlds Of Fun)' }),
	photo('File:Boomerang WoF 2010.jpg', 'Boomerang (Worlds of Fun)', 'Worlds of Fun', '2010-06-01'),
	-- Tagged with two units of the product and no park: it belongs to both,
	-- counted once, and says nothing of where it was taken.
	photo('File:Two Boomerangs.jpg', 'Boomerang (Worlds of Fun)#Déjà Vu (Six Flags Over Georgia)',
		nil, '2005-01-01',
		{ Via = 'Boomerang (Worlds of Fun)', Target = 'Boomerang (Worlds of Fun)' }),
	photo('File:Two Boomerangs.jpg', 'Boomerang (Worlds of Fun)#Déjà Vu (Six Flags Over Georgia)',
		nil, '2005-01-01',
		{ Via = 'Déjà Vu (Six Flags Over Georgia)', Target = 'Déjà Vu (Six Flags Over Georgia)' }),
	photo('File:Deja Vu 2004.jpg', 'Déjà Vu (Six Flags Over Georgia)', 'Six Flags Over Georgia', '2004-01-01'),
}

local STINTS = {
	{ PageName = 'Flashback (Six Flags New England)', Name = 'Vampire',
	  Park = '[[Kentucky Kingdom]]', Opened = '1990-01-01', Closed = '1999-01-01', Ordering = '1' },
}

local function responder(opts)
	opts = opts or {}
	return function(tables, fields, args)
		local where = whereOf(args)
		if tables == '_pageData' and where:find('_pageNameOrRedirect = "' .. PRODUCT .. '"', 1, true) then
			return { { PageTitle = PRODUCT }, { PageTitle = OLD_TITLE } }
		end
		if tables == 'Roller_Coasters' and fields:find('_pageName=Page', 1, true) then
			return opts.units or UNITS
		end
		if tables == 'Images=I,_pageData=PD' then return opts.photos or PHOTOS end
		if tables == 'Roller_Coaster_Past_Locations' then return STINTS end
		if tables:find('Amusement_Parks=PARK', 1, true) then
			return {
				{ Page = 'Six Flags New England', N_park = 'Six Flags New England' },
				{ Page = 'Kentucky Kingdom', N_park = 'Six Flags Kentucky Kingdom' },
			}
		end
		return {}
	end
end

local function unitFor(result, page)
	for _, u in ipairs(result.units) do
		if u.page == page then return u end
	end
end

local function between(out, from, to)
	local s = out:find(from, 1, true)
	local e = to and out:find(to, s, true) or #out
	return s and out:sub(s, e) or ''
end

--------------------------------------------------------------------------------
battery('photosOfProduct — every unit, its photos from every location', function()
	cargo.setResponder(responder())
	local r = data.photosOfProduct(PRODUCT)

	eq(#r.units, 8, 'every installation, photographed or not')

	local wof = unitFor(r, 'Boomerang (Worlds of Fun)')
	eq(wof.total, 3, 'Worlds of Fun: own two and the shared photo; the case-twin is dropped')
	eq(wof.groups[1].rows[1].file, 'File:Boomerang WoF 2019.jpg', 'newest first')
	eq(wof.place, 'Worlds of Fun', 'where it is, as plain text')
	eq(wof.park, 'Worlds of Fun', 'the spell a new photo files under')

	local flashback = unitFor(r, 'Flashback (Six Flags New England)')
	eq(#flashback.groups, 2, 'one group per place it has stood')
	eq(flashback.groups[1].rows[1].file, 'File:Flashback 2018.jpg',
		'current park leads, though the old-park scan is newer — the infobox lead')
	eq(flashback.groups[2].name, 'Vampire', 'the old park\'s group carries the name it had there')
	eq(flashback.groups[2].present, false, 'and is former')

	eq(unitFor(r, 'Déjà Vu (Six Flags Over Georgia)').total, 2, 'the shared photo is Déjà Vu\'s too')
	eq(unitFor(r, 'Déjà Vu (Six Flags Over Georgia)').closed, '2007-01-01', 'Closed carried through the roster')
	eq(unitFor(r, 'Boomerang (Prater)').total, 0, 'on the roster with none: a gap')

	local hyper = unitFor(r, 'Boomerang Hyper Coaster')
	eq(hyper.park, nil, 'a travelling unit has no park')
	eq(hyper.operator, 'Oscar Bruch', 'it has a showman')
	eq(hyper.place, 'Travelling (Oscar Bruch)', 'Module:Travelling\'s label')

	-- WoF 2019, 2010, shared, Flashback x2, Déjà Vu 2004.
	eq(r.total, 6, 'distinct files counted once')
end)

--------------------------------------------------------------------------------
battery('photosOfProduct — the queries', function()
	cargo.setResponder(responder())
	data.photosOfProduct(PRODUCT)
	local roster, images = {}, {}
	for _, call in ipairs(cargo.calls) do
		if call.fields:find('_pageName=Page,', 1, true) and not call.tables:find('_pageData', 1, true) then
			roster[#roster + 1] = call
		end
		if call.tables == 'Images=I,_pageData=PD' then images[#images + 1] = call end
	end
	eq(#roster, 3, 'one roster read per attraction table')
	has(roster[1].args.where, OLD_TITLE, 'a unit citing the product\'s old title still counts')
	has(roster[1].fields, 'Closed=Closed', 'Closed asked for')
	eq(#images, 1, 'every unit\'s photos in one read')
	has(images[1].args.where, 'PD._pageNameOrRedirect IN (', 'batched over the units')
	has(images[1].args.where, 'HOLDS NOT "Logo"', 'logos are not photos')
	has(images[1].args.where, 'I._pageName IS NOT NULL', 'phantom rows dropped')
	eq(images[1].args.join, 'I.Attraction HOLDS PD._pageName', 'the per-page gather\'s join')
end)

--------------------------------------------------------------------------------
battery('photosOfProduct — no installations: no photo read', function()
	cargo.setResponder(responder({ units = {} }))
	local r = data.photosOfProduct(PRODUCT)
	eq(#r.units, 0, 'nothing')
	for _, call in ipairs(cargo.calls) do
		ok(call.tables ~= 'Images=I,_pageData=PD', 'no Images query without units')
	end
end)

--------------------------------------------------------------------------------
battery('productGallery — two cards; today open, former collapsed', function()
	cargo.setResponder(responder())
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))

	has(out, 'template-image-gallery--product', 'its own modifier')
	eq(countOf(out, 'template-image-gallery__card template-image-gallery__group'), 2, 'two cards')
	eq(countOf(out, 'template-image-gallery__group'), 2, 'each card is one lightbox group')
	local today = out:find('Installations today', 1, true)
	local formerAt = out:find('Former installations', 1, true)
	ok(today and formerAt and today < formerAt, 'today first')
	has(out, 'open=yes', 'today open')
	has(out, 'open=no', 'former collapsed')
	eq(countOf(out, 'class="imageLightbox"'), 1, 'one overlay mount')
	hasNot(out, 'template-image-gallery__upload', 'no header upload: no photo is of a product')
end)

--------------------------------------------------------------------------------
battery('productGallery — one tile per unit, A–Z by where it is', function()
	cargo.setResponder(responder())
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	local today = between(out, 'Installations today', 'Former installations')
	local former = between(out, 'Former installations')

	local sfne = today:find('[[Flashback (Six Flags New England)|Flashback]]', 1, true)
	local wof = today:find('[[Boomerang (Worlds of Fun)|Boomerang]]', 1, true)
	ok(sfne and wof and sfne < wof, 'Six Flags New England before Worlds of Fun')
	has(today, 'Worlds of Fun · 1989', 'place and year opened')
	has(out, 'Prater · 1962 or earlier', 'an uncertain opening, as written')
	has(today, '5 photos', 'card counts its photos: Flashback two, Worlds of Fun three')
	eq(countOf(today, 'template-image-gallery__tile-name'), 2, 'two photographed units today')
	hasNot(today, 'Mid America', 'planned with no photo: nowhere')

	has(former, '[[Déjà Vu (Six Flags Over Georgia)|Déjà Vu]]', 'a defunct unit in the former card')
	has(former, 'Six Flags Over Georgia · 2001–2007', 'with its years')
	has(former, '[[File:Deja Vu 2004.jpg|', 'its placed photo leads; the unplaced shared one goes last')
	has(former, '"era":"location not recorded"', 'the shared photo, in its own section')
	hasNot(former, 'Worlds of Fun ·', 'standing units stay in today\'s card')
end)

--------------------------------------------------------------------------------
battery('productGallery — a relocated unit is one tile, sectioned by location', function()
	cargo.setResponder(responder())
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	local today = between(out, 'Installations today', 'Former installations')

	eq(countOf(today, 'Flashback (Six Flags New England)|'), 1, 'one tile for Flashback')
	-- Flashback (2 sections) then Worlds of Fun (1): WoF's tile opens section 2.
	has(today, 'data-image-gallery-section="0"', 'Flashback opens its first section')
	has(today, 'data-image-gallery-section="2"', 'the next tile skips Flashback\'s second')
	hasNot(today, 'data-image-gallery-section="1"', 'no tile opens a second section directly')
	has(today, '"subject":"Vampire"', 'the old-park section, under its name there')
	has(today, 'Six Flags Kentucky Kingdom', 'the old park by its display name')
	has(today, '1990–1999', 'with its years there')
	has(today, '[[File:Flashback 2018.jpg|', 'the tile shows the infobox lead')
	hasNot(today, '[[File:Vampire 2021 scan.jpg|', 'not the newer old-park scan')
	has(today, '"summary":"2 installations"', 'overlay counts units, not sections')
	has(today, '"subject":"Boomerang"', 'overlay heading: title less its disambiguator')
	hasNot(today, 'Vekoma product"', 'the disambiguator never reaches the overlay')
end)

--------------------------------------------------------------------------------
battery('productGallery — a unit\'s own |image= leads its tile, wherever it was taken', function()
	local units = {}
	for i, unit in ipairs(UNITS) do
		units[i] = setmetatable({ Image = unit.Page == 'Flashback (Six Flags New England)'
			and '[[File:Vampire 2021 scan.jpg]]' or nil }, { __index = unit })
	end
	cargo.setResponder(responder({ units = units }))
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	local today = between(out, 'Installations today', 'Former installations')

	eq(unitFor(data.photosOfProduct(PRODUCT), 'Flashback (Six Flags New England)').image,
		'[[File:Vampire 2021 scan.jpg]]', 'the raw value is carried')
	has(today, '[[File:Vampire 2021 scan.jpg|', 'the tile shows the article\'s own photo')
	hasNot(today, '[[File:Flashback 2018.jpg|', 'over the cascade\'s lead')
	-- Flashback's sections: Six Flags New England (0), then Vampire (1).
	has(today, 'data-image-gallery-index="0" data-image-gallery-section="1"',
		'and opens the old-park section on it')
	has(today, 'data-image-gallery-section="2"', 'the next tile\'s section is unmoved')
	has(today, '[[File:Boomerang WoF 2019.jpg|', 'a unit with no |image= keeps its usual lead')
end)

--------------------------------------------------------------------------------
battery('productGallery — gaps ask for the unit where it stands', function()
	cargo.setResponder(responder())
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	local today = between(out, 'Installations today', 'Former installations')
	local former = between(out, 'Former installations')

	-- Operating and SBNO count; planned does not.
	has(today, "'''3 of 5''' installations today have no photo yet", 'today\'s gap line')
	has(former, "'''1 of 2''' former installations have no photo yet", 'former gap line')

	local prater = between(today, 'data-imagewizard-subject', '[[Boomerang (Prater)|')
	has(today, '[[Boomerang (Prater)|Boomerang]]', 'the Prater chip')
	has(prater, '&quot;page&quot;:&quot;Prater&quot;', 'filed at the unit\'s park')
	ok(today:find('&quot;page&quot;:&quot;' .. PRODUCT .. '&quot;', 1, true) ~= nil, 'the wizard reloads onto this page')
	has(today, '&quot;operator&quot;:&quot;Oscar Bruch&quot;', 'a travelling unit files under its showman')
	has(today, '&quot;parkNone&quot;:true', 'with no park')
	ok(prater ~= '', 'chip present')

	-- A–Z by place: Prater before Travelling.
	local p1 = today:find('[[Boomerang (Prater)|Boomerang]]', 1, true)
	local p2 = today:find('[[Boomerang Hyper Coaster|Boomerang]]', 1, true)
	ok(p1 and p2 and p1 < p2, 'chips A–Z by place')
	has(former, 'Zydeco Park · 1996–2006', 'a former chip carries its years')
	ok(countOf(out, 'open=no') >= 1, 'the former card starts collapsed')
	eq(countOf(out, 'template-image-gallery__gapline mw-collapsible mw-collapsed'), 2,
		'and both gap lines')
	has(today, '[[Kiddie Slide|Kiddie Slide]]<span class="template-image-gallery__gap-era">Beach Resort</span>',
		'a unit at a park is named by the park page, not its Park wikitext')
end)

--------------------------------------------------------------------------------
battery('productGallery — nothing standing: the former card opens', function()
	local gone = {
		{ Page = 'Déjà Vu (Six Flags Over Georgia)', Name = 'Déjà Vu',
		  Park = '[[Six Flags Over Georgia]]', Status = 'defunct' },
	}
	cargo.setResponder(responder({ units = gone }))
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	hasNot(out, 'Installations today', 'no empty today card')
	has(out, 'Former installations', 'the archive')
	has(out, 'open=yes', 'open, since it is all there is')
end)

--------------------------------------------------------------------------------
battery('productGallery — no photos yet: cards of gaps only', function()
	cargo.setResponder(responder({ photos = {} }))
	local out = ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	has(out, "'''5 of 5''' installations today", 'every standing unit is a gap')
	hasNot(out, 'template-image-gallery__tile-name', 'no tiles')
	hasNot(out, 'imagelightbox-data', 'no payload with nothing to open')
end)

--------------------------------------------------------------------------------
battery('productGallery — nothing to show or ask for renders nothing', function()
	cargo.setResponder(responder({ units = {} }))
	eq(ImageGallery.productGallery(frameWith({ page = PRODUCT })), '', 'no installations')

	ImageGallery._resetRenderClaim(); ImageGallery._resetCache()
	cargo.setResponder(responder({ photos = {}, units = {
		{ Page = 'Boomerang (Mid America Adventure)', Name = 'Boomerang', Status = 'planned' },
	} }))
	eq(ImageGallery.productGallery(frameWith({ page = PRODUCT })), '', 'only a planned unit')
end)

--------------------------------------------------------------------------------
battery('productGallery — stands down when a gallery already rendered', function()
	cargo.setResponder(responder())
	ImageGallery.productGallery(frameWith({ page = PRODUCT }))
	eq(ImageGallery.productGallery(frameWith({ page = PRODUCT })), '', 'second call renders nothing')
end)

print(string.format('\n%d passed, %d failed', passed, failed))
if failed > 0 then os.exit(1) end
