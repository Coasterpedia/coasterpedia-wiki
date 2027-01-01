-- Surfaces 1 & 2 integration: the CURRENT Module:Infobox + Module:Infobox/typed
-- (not the frozen Project-1 snapshots in this dir) wired to a stub
-- Module:ImageGallery. Proves the render/aggregation seam:
--   * manual image= wins the slot and still gets the chip;
--   * with no manual image, a documented lead is auto-promoted;
--   * the Cargo store reflects the MANUAL param only, never the promoted lead;
--   * no manual + no lead falls through to the placeholder, with no chip;
--   * the whole thing is gated to the content namespace.
-- The domain rules (which photo leads, what the chip says) are proven against a
-- real gather in ../../ImageSubjects-harness/tests/run_tests.lua; here
-- ImageGallery is a stub so the test isolates the wiring.
--
-- Run from this directory: lua5.4 drive_imageslot.lua

require('tenv')   -- env.lua + typed's dependency stubs + mw extensions

local SRC = '../..'   -- Modules/

-- typed requires these by their live names; tenv predates both.
for _, name in ipairs({ 'SchemaState', 'FuzzyDate' }) do
	package.preload['Module:' .. name] = function() return dofile(SRC .. '/' .. name .. '.lua') end
end

-- Load the current source of record, overriding tenv's frozen snapshots.
package.preload['Module:Infobox']        = function() return dofile(SRC .. '/Infobox.lua') end
package.preload['Module:Infobox/common'] = package.preload['Module:Infobox/common/sandbox']
package.preload['Module:Infobox/tiered'] = function()
	return { buildHeroTier = function() return '' end }
end
package.preload['Module:List'] = function()
	return { makeList = function(_, parts) return table.concat(parts or {}, '') end }
end

-- Controllable images-pipeline stub. Records what it was asked about so we can
-- assert the namespace gate actually suppresses the call. subjectPayload and
-- uploadSubject return recognisable markers (the real payloads are proven
-- against a real gather in the ImageSubjects harness); here we only prove typed
-- emits them into the infobox, and — for uploadSubject — that it hands over the
-- page, kind and params the wizard needs to skip its Subject stage.
local imageGallery = {
	calls = {}, uploads = {}, logoCalls = {},
	slot = { leadFile = nil, chip = nil, total = 0 },
	logo = nil,
}
package.preload['Module:ImageGallery'] = function()
	return {
		-- Both take the article's own |image= now: a hand-set file that is not one
		-- of the subject's documented photos is adopted into the lightbox set, so
		-- the domain module has to be told what is actually on screen. Recorded
		-- here to prove typed threads it through.
		infoboxSlot = function(pageName, manualFile)
			table.insert(imageGallery.calls, { page = pageName, manual = manualFile })
			return imageGallery.slot
		end,
		subjectPayload = function(_, manualFile)
			imageGallery.payloadManual = manualFile
			return '<div class="imagelightbox-subject">STUB_PAYLOAD</div>'
		end,
		-- The shared |image= normaliser. The real one unwraps links and folds the
		-- first letter; the stub only needs the namespace rule the assertions read.
		fileTitle = function(raw)
			if raw == nil or raw == '' then return nil end
			return raw:match('^[Ff]ile:') and raw or ('File:' .. raw)
		end,
		uploadSubject = function(opts)
			table.insert(imageGallery.uploads, opts)
			return '<div class="imagewizard-subject">STUB_UPLOAD</div>'
		end,
		logoFor = function(pageName)
			table.insert(imageGallery.logoCalls, pageName)
			return imageGallery.logo
		end,
		uploadPrompt = function()
			return { class = 'imageWizardDrop', text = 'Add a photo',
				href = 'Coasterpedia:Image Wizard' }
		end,
	}
end

-- typed reads mw.title.getCurrentTitle().prefixedText; tenv's mock only carries
-- text + namespace, so widen it here (namespace stays settable via __HARNESS_NS).
mw.title.getCurrentTitle = function()
	return {
		text = 'Watubee',
		prefixedText = 'Watubee',
		namespace = _G.__HARNESS_NS,
	}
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

-- renderImage is wrapped in typed's deferred-insertion (_ibDrain) machinery, so
-- its own return is an internal handle — the image HTML only lands in the final
-- string at renderInfobox(). So each scenario renders the whole box, exactly the
-- way a live page does. The Cargo store (box._data) and the ImageGallery call
-- count are set synchronously during renderImage, so they read off `box`.
local function build(args, imageOpts)
	local box = Typed:new({ cargo = { table = 'Roller_Coasters' },
		frame = { args = args } })
	box:renderHeader({ param = 'name', label = 'Name' })   -- the registrar leads
	box:renderImage(imageOpts)
	return box, box:renderInfobox()
end

-- The primary image slot exactly as coaster.lua declares it.
local PRIMARY = { param = 'image', cargoField = 'Image', showPlaceholder = true,
	subject_kind = 'coaster', subject_name_param = 'name', subject_park_param = 'park' }

-- The same slot before the in-place upload wiring: proves the gap affordance is
-- opt-in per type module, not something every showPlaceholder slot inherits.
local PRIMARY_NO_SUBJECT = { param = 'image', cargoField = 'Image', showPlaceholder = true }

-- The primary slot of a type that declines the grey placeholder — coaster, ride
-- and water slide all declare it this way. It is still in the images pipeline:
-- subject_kind, not showPlaceholder, is what says a slot takes part.
local PRIMARY_NO_PLACEHOLDER = { param = 'image', cargoField = 'Image',
	showPlaceholder = false, subject_kind = 'coaster',
	subject_name_param = 'name', subject_park_param = 'park' }

local CHIP = { text = '5 photos', title = 'View all 5 photos',
	class = 'imageLightboxAll', count = 5 }

--------------------------------------------------------------------------------
-- 1. Manual image wins the slot AND carries the chip AND becomes a lightbox
--    trigger stamped with its own filename.
_G.__HARNESS_NS = 0
imageGallery.calls = {}
imageGallery.slot = { leadFile = 'File:Auto Lead.jpg', chip = CHIP, total = 5 }
local box, html = build({ name = 'Test', image = 'Manual.jpg' }, PRIMARY)
has(html, '[[File:Manual.jpg|400px|alt=', 'manual image= is what displays')
has(html, '[[File:Manual.jpg|400px|alt=Watubee]]', 'the photo is named after the page, so it is not a link with no name')
has(html, 'role="heading"', 'the title is a heading a screen reader can jump to')
hasNot(html, 'Auto Lead', 'the promoted lead never overrides a manual image')
has(html, 'infobox__image-chip', 'chip rides the manual image too')
has(html, 'imageLightboxAll', 'chip carries the whole-set grid hook')
has(html, '5 photos', 'chip label is the total')
has(html, 'imageLightboxLead', 'the image itself is a lightbox trigger')
has(html, 'data-lightbox-file="File:Manual.jpg"',
	'the displayed manual file is stamped so the gadget can place it')
has(html, 'imagelightbox-subject', 'whole-subject payload emitted so it needs no gallery')
ok(box._data.Image == 'Manual.jpg',
	'Cargo stores the manual value, not the promoted lead')
ok(imageGallery.calls[1].manual == 'Manual.jpg',
	'the manual value reaches the slot, so it can be adopted into the set')
ok(imageGallery.payloadManual == 'Manual.jpg',
	'and reaches the payload, which is where it actually joins')

-- A moved file: the page still displays the old name, and the trigger carries
-- the title the lightbox set lists it under.
imageGallery.slot = { leadFile = 'File:New Name.jpg', chip = nil, total = 1, manualTitle = 'File:New Name.jpg' }
box, html = build({ name = 'Test', image = 'Old Name.jpg' }, PRIMARY)
has(html, '[[File:Old Name.jpg|400px|alt=', 'the article’s own value is what displays')
has(html, 'data-lightbox-file="File:New Name.jpg"', 'the trigger finds the moved file in the set')
hasNot(html, 'infobox__image-chip', 'one photo, no chip')

--------------------------------------------------------------------------------
-- 2. No manual image: the documented lead is auto-promoted, chip + trigger ride it.
imageGallery.calls = {}
imageGallery.payloadManual = 'unset'
imageGallery.slot = { leadFile = 'File:Auto Lead.jpg', chip = CHIP, total = 5 }
box, html = build({ name = 'Test' }, PRIMARY)
has(html, '[[File:Auto Lead.jpg|400px|alt=', 'lead auto-promoted into an empty slot')
has(html, 'infobox__image-chip', 'chip present on the auto-lead')
has(html, 'data-lightbox-file="File:Auto Lead.jpg"', 'trigger stamped with the lead file')
has(html, 'imagewizard-subject',
	'the upload payload is emitted on every typed page now, not only photoless ones')
ok(box._data.Image == nil,
	'a derived lead is display-only — never written back to Cargo')
ok(#imageGallery.calls == 1 and imageGallery.calls[1].page == 'Watubee',
	'the current page is what gets looked up')
ok(imageGallery.calls[1].manual == nil and imageGallery.payloadManual == nil,
	'no manual image -> nothing to adopt, and the domain module is told so')

--------------------------------------------------------------------------------
-- 3. Exactly one documented photo: no chip, but the image is still a trigger.
imageGallery.calls = {}
imageGallery.slot = { leadFile = 'File:Only One.jpg', chip = nil, total = 1 }
box, html = build({ name = 'Test' }, PRIMARY)
has(html, '[[File:Only One.jpg|400px|alt=', 'the single photo leads')
hasNot(html, 'infobox__image-chip', 'no chip below two photos')
has(html, 'imageLightboxLead', 'one photo is still worth opening in the overlay')
has(html, 'imagelightbox-subject', 'payload emitted even for a single photo')

--------------------------------------------------------------------------------
-- 4. The gap. No manual image and no documented photo: the "add a photo" prompt
--    REPLACES the placeholder picture, and the wizard gets the subject it needs.
imageGallery.calls, imageGallery.uploads = {}, {}
imageGallery.slot = { leadFile = nil, chip = nil, total = 0 }
box, html = build({ name = 'Nemesis', park = '[[Alton Towers]]' }, PRIMARY)
has(html, 'infobox__image--prompt', 'the empty slot becomes the prompt')
has(html, 'imageWizardDrop', 'carrying the gadget hook that makes it a drop target')
has(html, 'ICON(TI-Camera-plus.svg)', 'the prompt shows the camera-plus icon')
has(html, 'Add a photo', 'and the invitation itself')
has(html, 'Coasterpedia:Image Wizard', 'still a working link with no gadget at all')
hasNot(html, 'Platzhalter', 'the stock silhouette is gone, not stacked above it')
hasNot(html, 'infobox__image-chip', 'no chip is drawn over an empty slot')
hasNot(html, 'imageLightboxLead', 'nothing to open -> not a trigger')
hasNot(html, 'imagelightbox-subject', 'no photos -> no lightbox payload')
has(html, 'imagewizard-subject', 'but the upload payload IS emitted')
ok(#imageGallery.uploads == 1, 'the subject is resolved once')
ok(imageGallery.uploads[1].page == 'Watubee', 'against the current page')
ok(imageGallery.uploads[1].kind == 'coaster', 'classified by the template that asked')
ok(imageGallery.uploads[1].name == 'Nemesis', 'display name threaded from the param')
ok(imageGallery.uploads[1].parkRaw == '[[Alton Towers]]',
	'park param handed over raw — unwrapping it is the domain module\'s job')

--------------------------------------------------------------------------------
-- 5. Manual image but zero documented photos: a plain image, MMV as before — and
--    NO prompt (the slot is full), but still a payload, because the gallery's own
--    empty prompt lower down the page is a trigger and needs one.
imageGallery.calls, imageGallery.uploads = {}, {}
imageGallery.slot = { leadFile = nil, chip = nil, total = 0 }
box, html = build({ name = 'Test', image = 'Manual.jpg' }, PRIMARY)
has(html, '[[File:Manual.jpg|400px|alt=', 'the manual image still shows')
hasNot(html, 'imageLightboxLead', 'no documented photos -> no lightbox, keep MMV')
hasNot(html, 'infobox__image-chip', 'and no chip')
hasNot(html, 'imagelightbox-subject', 'and no lightbox payload')
hasNot(html, 'infobox__image--prompt', 'a filled slot is not a gap')
has(html, 'imagewizard-subject', 'the upload payload rides along regardless')
ok(#imageGallery.uploads == 1, 'the subject is still resolved for other triggers')

--------------------------------------------------------------------------------
-- 5b. A type module that has not opted in keeps exactly the old placeholder.
imageGallery.calls, imageGallery.uploads = {}, {}
imageGallery.slot = { leadFile = nil, chip = nil, total = 0 }
box, html = build({ name = 'Test' }, PRIMARY_NO_SUBJECT)
has(html, 'infobox__image-upload', 'still the plain upload link')
hasNot(html, 'infobox__image--prompt', 'no prompt without a subject kind')
hasNot(html, 'imagewizard-subject', 'and no payload to open a wizard with')
ok(#imageGallery.uploads == 0, 'the domain module is not even asked')

--------------------------------------------------------------------------------
-- 6. Outside the content namespace the pipeline is not consulted at all.
_G.__HARNESS_NS = 10
imageGallery.calls = {}
imageGallery.slot = { leadFile = 'File:Auto Lead.jpg', chip = CHIP, total = 5 }
box, html = build({ name = 'Test' }, PRIMARY)
ok(#imageGallery.calls == 0, 'no ImageGallery read off content namespace')
hasNot(html, 'Auto Lead', 'no promotion off content namespace')
hasNot(html, 'imageLightboxLead', 'no trigger off content namespace')
_G.__HARNESS_NS = 0

--------------------------------------------------------------------------------
-- 7. Secondary image slots (image2/image3, no showPlaceholder) are untouched.
imageGallery.calls = {}
imageGallery.slot = { leadFile = 'File:Auto Lead.jpg', chip = CHIP, total = 5 }
box, html = build({ name = 'Test' }, { param = 'image2', cargoField = 'Image2' })
ok(#imageGallery.calls == 0, 'a non-primary slot does not consult the pipeline')
hasNot(html, 'Auto Lead', 'no promotion in a secondary slot')
hasNot(html, 'imageLightboxLead', 'and no trigger')

--------------------------------------------------------------------------------
-- 8. Declining the placeholder does not leave the pipeline. A type can want no
--    grey silhouette on a photoless page and still want its documented photo
--    promoted — which is what coaster, ride and water slide ask for. Gating the
--    whole block on showPlaceholder alone silently cost them the lead, the chip
--    and the payloads (Cuy Loco showed nothing in the infobox while its gallery
--    below showed the photo).
imageGallery.calls, imageGallery.uploads = {}, {}
imageGallery.slot = { leadFile = 'File:Auto Lead.jpg', chip = CHIP, total = 5 }
box, html = build({ name = 'Test' }, PRIMARY_NO_PLACEHOLDER)
ok(#imageGallery.calls == 1, 'a placeholder-less primary slot still consults the pipeline')
has(html, '[[File:Auto Lead.jpg|400px|alt=', 'and promotes the documented lead')
has(html, 'infobox__image-chip', 'chip rides it')
has(html, 'data-lightbox-file="File:Auto Lead.jpg"', 'and so does the lightbox trigger')
has(html, 'imagewizard-subject', 'the upload payload is emitted')
ok(box._data.Image == nil, 'still display-only — nothing written back to Cargo')

-- ...and with nothing documented it stays empty, which is the whole point of
-- showPlaceholder = false: no silhouette, no in-slot prompt, no chip.
imageGallery.calls, imageGallery.uploads = {}, {}
imageGallery.slot = { leadFile = nil, chip = nil, total = 0 }
box, html = build({ name = 'Test' }, PRIMARY_NO_PLACEHOLDER)
hasNot(html, 'infobox__image', 'no photo and no placeholder wanted -> no image slot at all')
hasNot(html, 'Platzhalter', 'and certainly no stock silhouette')
-- The payload is not part of the image, and must outlive a slot that renders
-- nothing: the gallery's empty-state prompt further down the page is a drop zone
-- reading it, and a photoless page is exactly where that prompt appears. This is
-- the case the early return used to swallow.
has(html, 'imagewizard-subject', 'the subject payload survives an empty slot')
ok(#imageGallery.uploads == 1, 'and the pipeline was asked for it exactly once')

--------------------------------------------------------------------------------
-- 9. The logo slot fills the way the image slot does: an article with no logo=
--    shows the logo documented for it, display only. A manual logo= wins and
--    costs no read.
local function buildLogo(args)
	local box = Typed:new({ cargo = { table = 'Roller_Coasters' },
		frame = { args = args } })
	box:renderHeader({ param = 'name', label = 'Name' })
	box:renderLogo({ param = 'logo' })
	return box, box:renderInfobox()
end

imageGallery.logoCalls = {}
imageGallery.logo = 'File:Watubee logo 01.png'
box, html = buildLogo({ name = 'Test' })
ok(#imageGallery.logoCalls == 1 and imageGallery.logoCalls[1] == 'Watubee',
	'no logo= asks for the documented logo of this page')
has(html, '[[File:Watubee logo 01.png|200px|center|class=infobox_logo]]', 'and shows it')
ok(box._data.Logo == nil, 'display only: the documented logo is not written to Cargo')

imageGallery.logoCalls = {}
box, html = buildLogo({ name = 'Test', logo = 'Hand set logo.png' })
ok(#imageGallery.logoCalls == 0, 'a manual logo= costs no read')
ok(box._data.Logo == 'Hand set logo.png', 'the manual logo is what Cargo stores')
has(html, '[[File:Hand set logo.png|', 'and wins the slot')
hasNot(html, 'Watubee logo 01', 'over the documented one')

imageGallery.logoCalls = {}
imageGallery.logo = nil
box, html = buildLogo({ name = 'Test' })
hasNot(html, 'infobox_logo', 'nothing documented: no logo at all')

_G.__HARNESS_NS = 10
imageGallery.logoCalls = {}
imageGallery.logo = 'File:Watubee logo 01.png'
box, html = buildLogo({ name = 'Test' })
ok(#imageGallery.logoCalls == 0, 'no logo read off the content namespace')
hasNot(html, 'Watubee logo 01', 'and no logo shown there')
_G.__HARNESS_NS = 0

--------------------------------------------------------------------------------
print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
