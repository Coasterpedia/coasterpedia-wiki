-- Offline run of the row-thumbnail helpers the on-wiki testcases cover, so the
-- precedence order is proven before anything reaches the wiki.
--
-- The module is loaded from the mirrored source one directory up rather than
-- from modules/, so there is no vendored copy to drift.
local H = require('bootstrap')

local SRC = '../AttractionBrowser.lua'

package.preload['Module:AttractionBrowser'] = function()
	return assert(loadfile(SRC))()
end
local internal = require('Module:AttractionBrowser')._internal

local passed, failed = 0, 0
local function eq(a, b, msg)
	if a == b then passed = passed + 1 else failed = failed + 1
		print(string.format('  FAIL: %s\n    expected: %s\n    got: %s', msg, tostring(b), tostring(a)))
	end
end

local function cfg(withImage)
	local c = { mainTable = 'T', filters = {} }
	if withImage == false then c.image = false
	else c.image = { column = 'Image', fallback = 'File:WikimediaUI-Image-ltr.svg' } end
	return c
end

local missing = internal.missingImageTitles({
	{ _pageTitle = 'Has One',  Image = 'Has one.jpg' },
	{ _pageTitle = 'Has None', Image = '' },
	{ _pageTitle = 'Also None' },
}, cfg())
eq(#missing, 2, 'only imageless rows are looked up')
eq(missing[1], 'Has None', 'first imageless title')
eq(missing[2], 'Also None', 'nil image counts as missing')
eq(#internal.missingImageTitles({ { _pageTitle = 'Any', Image = '' } }, cfg(false)), 0,
	'no image column, nothing to look up')

local img, ph = internal.resolveRowImage({ _pageTitle = 'Nemesis', Image = 'Nemesis 2019.jpg' },
	cfg(), { Nemesis = 'File:Nemesis documented.jpg' })
eq(img, 'Nemesis 2019.jpg', 'manual image wins')
eq(ph, false, 'and is not a placeholder')

img, ph = internal.resolveRowImage({ _pageTitle = 'Nemesis', Image = '' },
	cfg(), { Nemesis = 'File:Nemesis documented.jpg' })
eq(img, 'File:Nemesis documented.jpg', 'documented photo fills the gap')
eq(ph, false, 'a real photo is not flagged as the placeholder')

img, ph = internal.resolveRowImage({ _pageTitle = 'Undocumented', Image = '' }, cfg(), {})
eq(img, 'File:WikimediaUI-Image-ltr.svg', 'placeholder when there is nothing')
eq(ph, true, 'flagged as the placeholder')

img, ph = internal.resolveRowImage({ _pageTitle = 'Any', Image = 'Any.jpg' }, cfg(false), {})
eq(img, nil, 'no image column, no image')
eq(ph, false, 'and no placeholder either')

-- The empty card's upload subject: where Module:Travelling says it is now.
local ATTRACTION = { mainTable = 'Roller_Coasters', subtitle = { strategy = 'attraction_location' } }
local up = internal.uploadFor({ _pageTitle = 'Fire Runner', Park = '[[Lost Island Theme Park]]' },
	ATTRACTION, 'Fire Runner')
eq(up.page, 'Fire Runner', 'the article is what the wizard purges')
eq(up.label, 'Fire Runner', 'and what the dialog title names')
eq(up.subject.type, 'coaster', 'the table says the type')
eq(up.subject.rides[1].page, 'Fire Runner', 'the ride is the row')
eq(up.subject.park and up.subject.park.page, 'Lost Island Theme Park', 'filed at its park')
eq(up.subject.parkNone, false, 'which is not "no park"')

up = internal.uploadFor({ _pageTitle = 'Wilde Maus (Bruch)', Park = 'Travelling', Owner = 'Oscar Bruch' },
	ATTRACTION, 'Wilde Maus')
eq(up.subject.park, nil, 'a travelling ride has no park')
eq(up.subject.parkNone, true, 'and says so')
eq(up.subject.operator, 'Oscar Bruch', 'it files under the showman')

up = internal.uploadFor({ _pageTitle = 'Some Slide', Park = '[[Aquaworld]]', Owner = 'Ignored' },
	{ mainTable = 'Water_Slides', subtitle = { strategy = 'attraction_location', ownerField = false } },
	'Some Slide')
eq(up.subject.type, 'water slide', 'a slide')
eq(up.subject.park and up.subject.park.page, 'Aquaworld', 'with its park')

up = internal.uploadFor({ _pageTitle = 'Gröna Lund' },
	{ mainTable = 'Amusement_Parks', image = { column = 'Image', subject = 'park' } }, 'Gröna Lund')
eq(up.subject.type, 'park', 'a park is its own subject')
eq(up.subject.park.page, 'Gröna Lund', 'the page itself')

eq(internal.uploadFor({ _pageTitle = 'X' }, { mainTable = 'Unknown_Table',
	subtitle = { strategy = 'attraction_location' } }, 'X'), nil, 'a table the wizard does not know')
eq(internal.uploadFor({ _pageTitle = 'X' }, { mainTable = 'Rides', subtitle = { 'Location' } }, 'X'),
	nil, 'no location fields read, no subject')

print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
