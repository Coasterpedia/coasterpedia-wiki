-- The type mark + the status pill, against the CURRENT Module:Infobox and
-- Module:Infobox/typed. Proves the seam the five type modules now use:
--   * typeMark on new() draws a --t-type-* rule, keyed to the type;
--   * the rule rides the HEADER's top edge, so it lands under the photo (and
--     under its caption) where there is one and on the card's top edge where
--     there is not — immediately above the name either way;
--   * it is full-bleed: emitted beside .infobox__header, never inside it;
--   * status_param on renderHeader gives the outline PILL, not coloured text,
--     which is what keeps the two colour systems apart on one card;
--   * no typeMark -> no rule. Absence is not a claim.
--
-- Run from this directory: lua5.4 drive_typerule.lua

require('tenv')

-- Status.lua reads mw.language.getContentLanguage():lc(); env.lua only carries
-- mw.getContentLanguage (formatNum). Supply the lowercase the real one gives.
mw.language = mw.language or {}
mw.language.getContentLanguage = function()
	return { lc = function( _, s ) return tostring( s ):lower() end }
end

local SRC = '../..'   -- Modules/

for _, name in ipairs({ 'SchemaState', 'FuzzyDate' }) do
	package.preload['Module:' .. name] = function() return dofile(SRC .. '/' .. name .. '.lua') end
end

package.preload['Module:Infobox']        = function() return dofile(SRC .. '/Infobox.lua') end
package.preload['Module:Infobox/common'] = package.preload['Module:Infobox/common/sandbox']
package.preload['Module:Infobox/tiered'] = function()
	return { buildHeroTier = function() return '' end }
end
package.preload['Module:List'] = function()
	return { makeList = function(_, parts) return table.concat(parts or {}, '') end }
end
-- The REAL status module: the pill's classes are the thing under test.
package.preload['Module:Status'] = function() return dofile(SRC .. '/Status.lua') end

local gallery = { slot = { leadFile = nil, chip = nil, total = 0 } }
package.preload['Module:ImageGallery'] = function()
	return {
		infoboxSlot   = function() return gallery.slot end,
		subjectPayload = function() return '' end,
		fileTitle     = function(raw) return raw end,
		uploadSubject = function() return '' end,
		uploadPrompt  = function()
			return { class = 'imageWizardDrop', text = 'Add a photo',
				href = 'Coasterpedia:Image Wizard' }
		end,
	}
end

mw.title.getCurrentTitle = function()
	return { text = 'Test', prefixedText = 'Test', namespace = 0 }
end

local Typed = dofile(SRC .. '/Infobox/typed.lua')

--------------------------------------------------------------------------------
local passed, failed = 0, 0
local function ok(cond, msg)
	if cond then passed = passed + 1
	else failed = failed + 1; print('  FAIL: ' .. tostring(msg)) end
end
local function has(hay, needle, msg)
	ok(tostring(hay):find(needle, 1, true) ~= nil, msg)
end
local function hasNot(hay, needle, msg)
	ok(tostring(hay):find(needle, 1, true) == nil, msg)
end
local function before(hay, first, second, msg)
	local a = tostring(hay):find(first, 1, true)
	local b = tostring(hay):find(second, 1, true)
	ok(a ~= nil and b ~= nil and a < b, msg)
end

-- A type module's own slot, reduced to the parts this test is about.
local function build(opts)
	local box = Typed:new({
		typeMark = opts.typeMark,
		cargo    = { table = 'Roller_Coasters' },
		frame    = { args = opts.args or {} },
	})
	if opts.image ~= false then
		box:renderImage({
			param = 'image', caption_param = 'caption', cargoField = 'Image',
			showPlaceholder = false, subject_kind = 'coaster',
		})
	end
	-- The same declaration the five type modules now pass.
	box:renderHeader({
		title    = 'Test Ride',
		subtitle = 'Somewhere',
		status_param           = 'status',
		status_required        = true,
		status_suggested       = true,
		status_description     = 'Current status.',
		status_suggestedvalues = { 'operating', 'defunct',
			'standing but not operating' },
	})
	return box, box:renderInfobox()
end

local RULE = 'class="infobox__typeRule'

--------------------------------------------------------------------------------
-- 1. A coaster with a photo: the rule is the photo's bottom edge, and the
--    status is the pill.
gallery.slot = { leadFile = 'File:Lead.jpg', chip = nil, total = 1 }
local _, html = build({ typeMark = 'coaster', args = { status = 'operating' } })
has(html, 'infobox__typeRule--coaster', 'the coaster rule is drawn')
before(html, '[[File:Lead.jpg|400px|alt=Test]]', RULE, 'photo first, rule under it')
before(html, RULE, 'infobox__header', 'and the rule immediately above the header')
hasNot(html, '<div class="infobox__header"><div class="infobox__typeRule',
	'the rule is never inside the padded header')
has(html, 't-status t-status--live', 'status is the live pill')
hasNot(html, 't-status--text', 'and NOT the coloured-text variant')

--------------------------------------------------------------------------------
-- 2. A caption belongs to its picture, so the rule goes ABOVE it: the rule is
--    the photo's own bottom edge, not a divider between picture and words. A
--    rule under the caption strands it on the card ground, reading as a first
--    line of body text rather than as part of the photo.
gallery.slot = { leadFile = 'File:Lead.jpg', chip = nil, total = 1 }
_, html = build({ typeMark = 'coaster',
	args = { status = 'operating', caption = 'A caption' } })
before(html, '[[File:Lead.jpg|400px|alt=Test]]', RULE, 'the rule closes the picture')
before(html, RULE, 'infobox__caption', 'and sits above the caption')
before(html, 'infobox__caption', 'infobox__header', 'the caption still leads the header')
local n = select(2, html:gsub('infobox__typeRule infobox__typeRule', ''))
ok(n == 1, 'drawn exactly once, not once per image slot and again at the header')

--------------------------------------------------------------------------------
-- 3. No photo at all (showPlaceholder = false, nothing documented): the rule
--    becomes the card's own top edge.
gallery.slot = { leadFile = nil, chip = nil, total = 0 }
_, html = build({ typeMark = 'coaster', args = { status = 'defunct' } })
hasNot(html, 'infobox__image', 'no photo and no placeholder -> no image slot')
before(html, 'infobox__content', RULE, 'the rule opens the content box')
before(html, RULE, 'infobox__header', 'directly above the header')
has(html, 't-status t-status--ended', 'an ended coaster still wears the outline pill')
has(html, 'infobox__typeRule--coaster',
	'and the rule keeps the type hue: a fill and an outline, not one channel')

--------------------------------------------------------------------------------
-- 4. The vocabulary, one modifier per type.
for mark, status, group in ('coaster operating live/ride standing but not operating transit/'
		.. 'slide defunct ended/park operating live'):gmatch('(%a+) ([%a ]+) (%a+)') do
	gallery.slot = { leadFile = nil, chip = nil, total = 0 }
	_, html = build({ typeMark = mark, args = { status = status } })
	has(html, 'infobox__typeRule--' .. mark, mark .. ' draws its own rule')
	has(html, 't-status--' .. group, mark .. ' status is the ' .. group .. ' pill')
end

--------------------------------------------------------------------------------
-- 5. An SBNO ride: orange rule, orange pill, and they are still two different
--    objects — one a fill class, one an outline class.
gallery.slot = { leadFile = nil, chip = nil, total = 0 }
_, html = build({ typeMark = 'ride',
	args = { status = 'standing but not operating' } })
has(html, 'infobox__typeRule--ride', 'the fill')
has(html, 't-status t-status--transit', 'the outline')
hasNot(html, 't-status--text', 'never the bare coloured word')

--------------------------------------------------------------------------------
-- 6. No typeMark: no rule. Manufacturer, person, park company and past
--    location are outside the three-colour vocabulary and stay unmarked.
gallery.slot = { leadFile = nil, chip = nil, total = 0 }
_, html = build({ typeMark = nil, args = { status = 'operating' } })
hasNot(html, 'infobox__typeRule', 'an unmarked infobox draws no rule at all')
has(html, 'infobox__header', 'but is otherwise unchanged')

--------------------------------------------------------------------------------
-- 7. A status outside the vocabulary gets the neutral pill: shape and label,
--    no colour claim — so it can never be mistaken for the type hue.
gallery.slot = { leadFile = nil, chip = nil, total = 0 }
_, html = build({ typeMark = 'coaster', args = { status = 'mothballed' } })
has(html, 'class="t-status"', 'unknown status -> the neutral pill')
hasNot(html, 't-status--live', 'and no lifecycle colour is claimed')

--------------------------------------------------------------------------------
-- 8. Moving the declaration to the header must not move the DATA. Same Cargo
--    field, same type, and one TemplateData registration — the param is simply
--    declared earlier in the file now, which is where it sorts in paramOrder.
gallery.slot = { leadFile = nil, chip = nil, total = 0 }
local box
box, html = build({ typeMark = 'coaster', args = { status = 'operating' } })
ok(box._data.Status == 'operating', 'Cargo still stores Status, unchanged')
local seen = 0
local decl
for _, p in ipairs(box._params) do
	if p.param == 'status' then seen = seen + 1; decl = p end
end
ok(seen == 1, 'the status param is registered exactly once')
ok(decl ~= nil and decl.label == 'Status', 'under the same TemplateData label')
ok(decl ~= nil and decl.required == true, 'and keeps required')
ok(decl ~= nil and decl.suggestedvalues ~= nil and #decl.suggestedvalues == 3,
	'suggestedvalues ride along when the type module passes them')

--------------------------------------------------------------------------------
-- 9. Several image slots: the rule closes the FIRST picture and is not redrawn
--    under image2/image3, nor again at the header.
gallery.slot = { leadFile = 'File:Lead.jpg', chip = nil, total = 1 }
box = Typed:new({ typeMark = 'ride', cargo = { table = 'Rides' },
	frame = { args = { status = 'operating', image2 = 'Second.jpg' } } })
box:renderImage({ param = 'image', cargoField = 'Image',
	showPlaceholder = false, subject_kind = 'ride' })
box:renderImage({ param = 'image2', cargoField = 'Image2', label = 'Image 2' })
box:renderHeader({ title = 'Test', status_param = 'status' })
html = box:renderInfobox()
ok(select(2, html:gsub('infobox__typeRule infobox__typeRule', '')) == 1,
	'one rule for the whole card, however many slots fill')
before(html, '[[File:Lead.jpg|400px|alt=Test]]', RULE, 'it closes the first picture')
before(html, RULE, '[[File:Second.jpg|400px|alt=', 'and image2 sits below it')

--------------------------------------------------------------------------------
print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
