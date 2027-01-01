--[[
	Module:ImageGallery

	Draws a subject's documented photos: the infobox image slot and its payloads,
	the in-place upload hooks, the per-location gallery, a park page's gallery of
	everything photographed there ({{Park footer}}), and a product page's gallery
	of its installations ({{Product footer}}). What the photos are
	and which one leads is Module:ImageGallery/data, re-exported below so existing
	callers keep one require.
]]

require('strict')

local libraryUtil = require('libraryUtil')
local checkType   = libraryUtil.checkType

local cargoUtils      = require('Module:CargoUtils')
local fuzzyDate       = require('Module:FuzzyDate')
local Travelling      = require('Module:Travelling')
local data            = require('Module:ImageGallery/data')
local icon            = require('Module:Icon')
local collapsibleCard = require('Module:CollapsibleCard')
local button          = require('Module:Button')

local p = {}

p.imagesFor          = data.imagesFor
p.leadFilesFor       = data.leadFilesFor
p.photographedPageIds = data.photographedPageIds
p.logoFor            = data.logoFor
p.displayNameFor     = data.displayNameFor
p.fileTitle          = data.fileTitle
p._listHoldsTitle    = data._listHoldsTitle
p._resetCache        = data._resetCache
p._resetSubjectNames = data._resetSubjectNames
p._resetDisplayNames = data._resetDisplayNames

local plainText = data.plainText

local function emptyToNil(v)
	if v == nil then return nil end
	v = tostring(v)
	return v ~= '' and v or nil
end

--------------------------------------------------------------------------------
-- Infobox image slot (Surfaces 1 + 2)
--------------------------------------------------------------------------------

-- The class the lightbox gadget binds to for a whole-subject open. Lives here
-- because how the +N chip reaches the lightbox is image-domain knowledge;
-- Module:Infobox renders the hook it is handed. Matched document-wide, so the
-- chip works from the infobox even though the payloads sit in a gallery below.
local LIGHTBOX_ALL_CLASS = 'imageLightboxAll'

--- What the infobox image slot should show for pageName, as data for
--- Module:Infobox to render — never HTML. Does NOT take the render claim.
---
--- `manualFile` is the article's own |image=, passed in so the count can adopt
--- it (see Module:ImageGallery/data.adoptedTitle).
---
--- Returns { leadFile, chip, total, setTotal, manualTitle }:
---   leadFile : the auto-promotion candidate, cascading from the current park
---              back through past locations. nil only with no photo at all.
---   chip     : the +N descriptor { text, title, class, count }, or nil below two.
---   total    : every documented photo of the subject. Deliberately NOT the
---              adopted count: the caller shows the upload prompt at 0.
---   setTotal : what the lightbox will contain — total plus the adopted image.
---   manualTitle : manualFile's real title once a moved file is followed, as the
---              lightbox set lists it. nil with no set to open.
function p.infoboxSlot(pageName, manualFile)
	checkType('Module:ImageGallery.infoboxSlot', 1, pageName, 'string')
	checkType('Module:ImageGallery.infoboxSlot', 2, manualFile, 'string', true)
	local result = data.imagesFor(pageName)

	local leadFile = result.lead and result.lead.file or nil

	-- Only a subject with something documented adopts: a chip reading "1 photo"
	-- over a lone hand-set image would count a set that does not exist.
	local setTotal = result.total
	local manualTitle
	if result.total > 0 then
		local held
		manualTitle, held = data.manualTitle(result, manualFile)
		if manualTitle and not held then setTotal = setTotal + 1 end
	end

	local chip = nil
	if setTotal >= 2 then
		chip = {
			text  = setTotal .. ' photos',
			title = 'View all ' .. setTotal .. ' photos',
			class = LIGHTBOX_ALL_CLASS,
			count = setTotal,
		}
	end

	return {
		leadFile = leadFile,
		chip     = chip,
		total    = result.total,
		setTotal = setTotal,
		manualTitle = manualTitle,
	}
end

--------------------------------------------------------------------------------
-- Render
--------------------------------------------------------------------------------

-- Cells per location group, chosen to fill whole rows of the six-column desktop
-- grid. Counts are cells, not photos — an overflowing group spends its last cell
-- on the "view all" tile.
local CAP_SINGLE_LOCATION = 12
local CAP_PER_LOCATION    = 6

-- Cells display around 120px, so this is roughly 2x for dense screens.
local THUMB_PX = 250

local STYLES      = 'Module:ImageGallery/styles.css'
local ICON_STYLES = 'Module:Icon/styles.css'

-- Class the lightbox gadget mounts its overlay on. Matched by class, not id, so
-- a page with several galleries gets several independent overlays.
local MOUNT_CLASS = 'imageLightbox'

-- Wrapper for the JSON handoff to that gadget. Its own class so gadgets can
-- never cross-read payloads.
local DATA_CLASS = 'imagelightbox-data'

-- The element bounding ONE location: its grid and the payload that grid opens.
-- Part of the gadget's contract, not a styling hook — it resolves a clicked cell
-- with closest() on this class, which keeps one park's grid from paging into
-- another's photos.
local GROUP_CLASS = 'template-image-gallery__group'

-- Wrapper for the infobox's whole-subject payload, read by the chip and
-- lead-image trigger so they work with no gallery on the page.
local SUBJECT_CLASS = 'imagelightbox-subject'

-- Masked so it takes the tile's own text colour.
local MORE_ICON = 'TI-Layout-grid.svg'

-- The "add a photo" glyph, shared by the empty-state prompt, the header upload
-- button and the infobox's empty slot. Masked, as above.
local CAMERA_ICON = 'TI-Camera-plus.svg'

-- Whether a gallery has already claimed this page. Not folded into the data
-- memo: that is a read any caller may share, this is the render claim. Scribunto
-- keeps one Lua state per parse, so an inline {{Image gallery}} beats the
-- navplate's copy and the navplate stands itself down.
local renderClaimed = false

--- Reset the render claim. Tests only.
function p._resetRenderClaim()
	renderClaimed = false
end

--- The year span of a stint ("2006–2024", "2006–", "–2012"), or nil when neither
--- end is known.
--- The EDTF, where the row carries it, also holds an uncertain date
--- ("1989 or earlier") that leaves the Date column empty.
local function eraSpan(opened, closed, openedEdtf, closedEdtf)
	return fuzzyDate.span(openedEdtf or fuzzyDate.fromCargo(opened),
		closedEdtf or fuzzyDate.fromCargo(closed))
end

-- What the unplaced group says of itself. About the PHOTOS, not the subject, and
-- no span — supplying one would be the guess the group exists to avoid.
local UNKNOWN_ERA_LABEL = 'location not recorded'

local function eraLabel(group)
	if group.unknown then return UNKNOWN_ERA_LABEL end
	local span = eraSpan(group.opened, group.closed, group.openedEdtf, group.closedEdtf)
	local word = group.present and 'current' or 'former'
	return span and (word .. ' · ' .. span) or word
end

--- Alt text for one thumbnail. Visible captions were dropped as clutter; the
--- description survives here for screen readers.
local function altText(row, pageName)
	return plainText(row.description, 120) or ('Photo of ' .. pageName)
end

--- A group's thumbnails as a plain grid of fixed cells.
---
--- Not a native <gallery>: none of its modes produce aligned cells. Each cell
--- still links to its File page, so the no-JS path stays whole. `limit` counts
--- cells: an overflowing group's last cell is the view-all tile.
local function renderGrid(rows, limit, pageName, park)
	local grid = mw.html.create('div'):addClass('template-image-gallery__grid')
	local overflowing = #rows > limit
	local shown = overflowing and (limit - 1) or #rows

	for i = 1, shown do
		local row = rows[i]
		grid:tag('div')
			:addClass('template-image-gallery__cell')
			-- Position within this group's payload, so the gadget opens on the
			-- photo clicked.
			:attr('data-image-gallery-index', tostring(i - 1))
			:wikitext(string.format('[[%s|%dpx|link=%s|alt=%s]]',
				row.file, THUMB_PX, row.file, altText(row, pageName)))
	end

	if overflowing then
		-- Counts this location's photos, not the page's: the tile opens this
		-- location's overlay. The gadget tells it from a photo cell by the --more
		-- class alone.
		local tile = grid:tag('div')
			:addClass('template-image-gallery__cell')
			:addClass('template-image-gallery__cell--more')
			:attr('data-image-gallery-index', '0')
			:attr('data-image-gallery-park', park or '')
			:attr('data-image-gallery-count', tostring(#rows))
		tile:wikitext(icon.render({
			icon  = MORE_ICON,
			size  = '24px',
			mask  = true,
			link  = '',
			class = 'template-image-gallery__more-icon',
		}))
		tile:tag('span')
			:addClass('template-image-gallery__more-label')
			:wikitext('View all ' .. #rows)
	end

	return grid
end

--- One group's rows as the photo objects the gadget consumes.
---
--- `name` is the title minus its namespace, for a Special:FilePath URL. Derived
--- here because a filename may itself contain a colon.
local function buildPhotos(rows)
	local photos = {}
	for i, row in ipairs(rows) do
		photos[i] = {
			title   = row.file,
			name    = row.file:gsub('^[^:]*:', ''),
			caption = plainText(row.description, 300),
			-- Author frequently holds [[User:Foo|Foo]].
			author  = plainText(cargoUtils.cleanName(row.author or ''), 80),
			date    = row.date and cargoUtils.format_date(row.date, row.datePrecision) or nil,
		}
	end
	return photos
end

--- One JSON payload as text the parser cannot mistake for markup. :wikitext()
--- does not escape, so a < in the JSON would be parsed as a tag. The gadget reads
--- textContent, which decodes the entities back.
local function escapePayload(payload)
	return mw.text.encode(mw.text.jsonEncode(payload), '<>&')
end

-- CirrusSearch drops anything under this class from the indexed text. Without
-- it every payload is searchable prose: results quote raw JSON as their
-- snippet, and a page that merely lists a park outranks the park itself.
local NOT_SEARCHABLE_CLASS = 'navigation-not-searchable'

--- One hidden payload element, under `class`, for a gadget to read.
local function hiddenPayload(class, payload)
	return mw.html.create('div')
		:addClass(class)
		:addClass(NOT_SEARCHABLE_CLASS)
		:css('display', 'none')
		:wikitext(escapePayload(payload))
end

--- One group's photos as a JSON payload for the lightbox gadget.
---
--- Per group, never per gallery: an overlay a location's grid opens stays inside
--- that location. Carries every row, not just the rendered cells — the overflow
--- is the point of the tile.
local function renderData(group, pageName)
	return hiddenPayload(DATA_CLASS, {
		subject  = pageName,
		park     = group.park,
		-- Absent (not empty) on a park group, so the overlay tells "toured
		-- with X" from "stood at Y" without a second flag.
		operator = group.operator,
		era      = eraLabel(group),
		photos   = buildPhotos(group.rows),
	})
end

--- Whether the whole-subject payload has been emitted on this page.
local subjectClaimed = false

--- Reset the subject-payload claim. Tests only.
function p._resetSubjectClaim()
	subjectClaimed = false
end

--- The infobox's whole-subject payload: every documented photo of pageName,
--- sectioned by park (current first). Emitted by the infobox so its chip and
--- lead-image trigger work with no {{Image gallery}} on the page.
---
--- At most once per page and only when there is a photo. `manualFile` is adopted
--- into the set when not already documented, and leads the first section so the
--- trigger opens on the photo that was clicked.
function p.subjectPayload(pageName, manualFile)
	checkType('Module:ImageGallery.subjectPayload', 1, pageName, 'string')
	checkType('Module:ImageGallery.subjectPayload', 2, manualFile, 'string', true)
	if subjectClaimed then return '' end

	local result = data.imagesFor(pageName)
	if result.total == 0 then return '' end
	subjectClaimed = true

	local sections = {}
	for _, group in ipairs(result.groups) do
		sections[#sections + 1] = {
			park     = group.park,
			operator = group.operator,
			era      = eraLabel(group),
			photos   = buildPhotos(group.rows),
		}
	end

	-- Into the freshly built list, never into result.groups: that gather is
	-- memoised and shared.
	local adopted = data.adoptedTitle(result, manualFile)
	if adopted then
		table.insert(sections[1].photos, 1, buildPhotos({ data.adoptedRow(adopted) })[1])
	end

	return tostring(hiddenPayload(SUBJECT_CLASS, { subject = pageName, sections = sections }))
end

--------------------------------------------------------------------------------
-- Upload prompt (Phase 5 — the gap that advertises itself in place)
--------------------------------------------------------------------------------

-- Class the image-wizard trigger gadget binds to. Whatever carries it becomes a
-- drop target and click-to-pick for a user who can upload; for everyone else it
-- stays the plain link it was rendered as.
local UPLOAD_TRIGGER_CLASS = 'imageWizardDrop'

-- Wrapper for the page's upload-subject payload: what a photo dropped here
-- depicts, so the in-place journey can skip the Type → Park → Ride cascade.
local UPLOAD_SUBJECT_CLASS = 'imagewizard-subject'

local UPLOAD_FALLBACK = 'Coasterpedia:Image Wizard'

-- Subject types the wizard understands, keyed by what the infobox calls itself.
-- Anything else gets no payload and no prompt, rather than a guessed subject.
local SUBJECT_TYPES = {
	coaster        = true,
	ride           = true,
	['water slide'] = true,
	park           = true,
}

--- The fill-me descriptor for an empty image slot: data for Module:Infobox to
--- render, never HTML.
function p.uploadPrompt()
	return {
		class = UPLOAD_TRIGGER_CLASS,
		text  = 'Add a photo',
		href  = UPLOAD_FALLBACK,
	}
end

--- Whether the upload-subject payload has been emitted on this page.
local uploadClaimed = false

--- Reset the upload-payload claim. Tests only.
function p._resetUploadClaim()
	uploadClaimed = false
end

--- What a photo dropped on this page depicts, as a hidden payload for the image
--- wizard's in-place journey. At most once per page, read page-wide.
---
--- Classification is free: the infobox calling this IS the page's type.
---
---@param opts table { page (string), kind ('coaster'|'ride'|'water slide'|'park'),
---   name (string|nil, the display name), parkRaw (string|nil, the raw param),
---   ownerRaw, locationRaw (string|nil, the raw params) }
---@return string  hidden div, or '' when already claimed / the kind is unknown
function p.uploadSubject(opts)
	checkType('Module:ImageGallery.uploadSubject', 1, opts, 'table')
	if uploadClaimed then return '' end
	if not SUBJECT_TYPES[opts.kind or ''] then return '' end

	local page = emptyToNil(opts.page)
	if page == nil then return '' end
	uploadClaimed = true

	local name = plainText(opts.name, 200) or page

	-- Thread the clean name to the gallery, which renders later in the parse.
	data.threadSubjectName(page, name)

	local subject
	-- The parks this ride has been at, for the in-place location picker. Set only
	-- when there is a genuine choice.
	local locations
	if opts.kind == 'park' then
		-- The page itself is the subject: an establishing shot.
		subject = {
			type = 'park',
			park = { page = page, name = name },
		}
	else
		-- Park or showman by Module:Travelling's rule (DR-006), so a dropped photo
		-- records the same park= or operator= the wizard's own search would.
		local parkTarget, operatorName = Travelling.spell(opts.parkRaw, opts.ownerRaw, opts.locationRaw)
		local former, park = data.formerEras(page, parkTarget)
		local operator = plainText(operatorName, 200)
		subject = {
			type  = opts.kind,
			park  = park and { page = park, name = park } or nil,
			rides = { { page = page, name = name } },
			-- "No park" is the answer for a travelling or standalone ride, not a gap.
			parkNone = park == nil,
			operator = operator,
		}

		-- A relocated ride's photo must be filed against the park it was taken at:
		-- Images.Park is never re-tagged on a move and the gallery groups on it.
		-- rides[].PAGE stays the current article; rides[].NAME becomes the name
		-- borne at that location, so the file title reads as of the photo.
		local formerList = {}
		for key, era in pairs(former) do
			-- A showman's stint is a travelling spell: what moves is the operator.
			formerList[#formerList + 1] = {
				park       = era.park and { page = era.park, name = era.park } or nil,
				operator   = era.operator,
				sortKey    = key,
				rideName   = era.name or name,
				era        = eraSpan(era.opened, era.closed, era.openedEdtf, era.closedEdtf),
				openedSort = era.opened or '',
			}
		end
		-- Most-recently-opened stint first; the key keeps missing dates stable.
		table.sort(formerList, function(a, b)
			if a.openedSort ~= b.openedSort then return a.openedSort > b.openedSort end
			return a.sortKey < b.sortKey
		end)

		if #formerList > 0 then
			-- Current location leads: the default and the common answer. A FRESH
			-- park table — mw.text.jsonEncode rejects one table twice in a payload.
			locations = { {
				present  = true,
				park     = park and { page = park, name = park } or nil,
				parkNone = subject.parkNone,
				-- A photo has a park or an operator, never both: switching to a
				-- former PARK stint clears it, switching back restores it.
				operator = operator,
				rideName = name,
			} }
			for _, f in ipairs(formerList) do
				locations[#locations + 1] = {
					present  = false,
					park     = f.park,
					parkNone = f.park == nil,
					operator = f.operator,
					era      = f.era,
					rideName = f.rideName,
				}
			end
		end
	end

	return tostring(hiddenPayload(UPLOAD_SUBJECT_CLASS, {
		page      = page,
		label     = name,
		subject   = subject,
		locations = locations,
	}))
end

--- The "Upload a photo" affordance, as a Module:Button. Its no-JS/anon fallback
--- is a plain link to the wizard; `trigger` adds the gadget hook.
---
--- A card's button carries the hook itself; the empty-state button does NOT,
--- because its whole surrounding block is the drop zone and a second hook would
--- fire the picker twice.
---
--- `park` and `operator` ride on the WRAPPER, since Module:Button takes no
--- arbitrary attributes; the gadget preselects that stint in the picker.
local function uploadButton(opts)
	opts = opts or {}
	local markup = button.render({
		label  = 'Upload a photo',
		link   = UPLOAD_FALLBACK,
		weight = 'normal',
		action = 'progressive',
		size   = 'small',
		icon   = CAMERA_ICON,
	})
	if not opts.trigger then return markup end

	local wrapper = mw.html.create('span')
		:addClass('template-image-gallery__upload')
		:addClass(UPLOAD_TRIGGER_CLASS)
	-- '' is meaningful: the gadget tells "no park" from "no location given". Every
	-- travelling spell has an empty park, so the operator is what picks one out.
	if opts.park ~= nil then
		wrapper:attr('data-imagewizard-park', opts.park)
	end
	if opts.operator ~= nil then
		wrapper:attr('data-imagewizard-operator', opts.operator)
	end
	return tostring(wrapper:wikitext(markup))
end

--- The block that stands in for the grid when there is nothing worth gridding.
--- One dashed box, all of it the drop zone; the button inside is the no-JS
--- fallback and does NOT carry the hook itself.
---
--- A park with nothing photographed and nothing to ask for renders this too,
--- and renders it INSTEAD of a card: the box already has its own edge, and a
--- frame around it is the nested box the design standard forbids.
local function renderPrompt(root, title, sub)
	root:addClass('template-image-gallery--prompt')
		:addClass(UPLOAD_TRIGGER_CLASS)
	local prompt = root:tag('div'):addClass('template-image-gallery__prompt')
	prompt:wikitext(icon.render({
		icon  = CAMERA_ICON,
		size  = '28px',
		mask  = true,
		link  = '',
		class = 'template-image-gallery__prompt-icon',
	}))
	local text = prompt:tag('div'):addClass('template-image-gallery__prompt-text')
	text:tag('div'):addClass('template-image-gallery__prompt-title'):wikitext(title)
	text:tag('div'):addClass('template-image-gallery__prompt-sub'):wikitext(sub)
	prompt:wikitext(uploadButton({ trigger = false }))
	return tostring(root)
end

--- The heading for one location's card: "Flashback at [[Six Flags Over Texas]]".
---
--- The park is piped to its display name, because park titles carry
--- disambiguators and this heading is a sentence. For a travelling spell, the
--- showman instead — "Euro-Star with Oscar Bruch" — as plain text: Operator is a
--- String and many showmen have no article.
local function cardTitle(group, currentName)
	local name = group.name or currentName
	if group.park then
		local parkName = data.displayNameFor(group.park)
		if parkName == group.park then
			return name .. ' at [[' .. group.park .. ']]'
		end
		return name .. ' at [[' .. group.park .. '|' .. parkName .. ']]'
	end
	if group.operator then
		return name .. ' with ' .. group.operator
	end
	return name
end

-- Defined below, with the rest of the park gallery.
local renderParkGallery

--- The whole gallery block — a grid per location at two photos or more, an
--- upload prompt below that — or '' when this page already rendered one.
function p.gallery(frame)
	local args = (frame and frame.args) or {}
	local pageName = emptyToNil(args.page)
		or mw.title.getCurrentTitle().prefixedText

	if renderClaimed then return '' end
	renderClaimed = true

	local result = data.imagesFor(pageName)

	-- A park page gets the park gallery whichever template asked: its photos are
	-- the park's and every attraction's taken there, not only its own.
	if result.subjectKind ~= 'attraction' and data.isParkPage(pageName) then
		return renderParkGallery(frame, pageName)
	end

	-- Every name this block will show, in one query.
	local wanted = { pageName }
	for _, group in ipairs(result.groups) do
		wanted[#wanted + 1] = group.park
	end
	data.primeDisplayNames(wanted)
	local displayName = data.displayNameFor(pageName)

	local root = mw.html.create('div'):addClass('template-image-gallery')
	-- Icon.render leaves its stylesheet to the caller; Card and Button inject
	-- their own.
	root:wikitext(frame:extensionTag('templatestyles', '', { src = STYLES }))
	root:wikitext(frame:extensionTag('templatestyles', '', { src = ICON_STYLES }))

	-- Below two photos there is no grid worth drawing. At one, that photo is
	-- already the infobox's lead; what the page is short of is a second photo.
	if result.total < 2 then
		if result.total == 0 then
			return renderPrompt(root,
				'No photos of ' .. displayName .. ' yet',
				'If you have one, add it.')
		end
		return renderPrompt(root,
			'Only one photo of ' .. displayName .. ' so far',
			'If you have another, add it.')
	end

	-- Splitting across locations costs rows, so each gets less room.
	local cap = result.parkCount > 1 and CAP_PER_LOCATION or CAP_SINGLE_LOCATION

	-- Every location gets a CollapsibleCard carrying GROUP_CLASS, including a lone
	-- one. These cards are the only bordered boxes here, so they never nest.
	for _, group in ipairs(result.groups) do
		local body = tostring(renderGrid(group.rows, cap, pageName, group.park))
			.. tostring(renderData(group, pageName))

		-- Three states, three modifiers: the unplaced group must not default to
		-- --former, the one thing its photos are not known to be.
		local eraModifier = 'template-image-gallery__era--former'
		if group.unknown then
			eraModifier = 'template-image-gallery__era--unknown'
		elseif group.present then
			eraModifier = 'template-image-gallery__era--current'
		end
		local era = mw.html.create('span')
			:addClass('template-image-gallery__era')
			:addClass(eraModifier)
			:wikitext(eraLabel(group))

		root:wikitext(collapsibleCard.render({
			title       = cardTitle(group, displayName) .. ' ' .. tostring(era),
			-- Either field is nil for a spell not of that kind — pass '' so the
			-- gadget still knows a location was named.
			description = uploadButton({
				trigger  = true,
				park     = group.park or '',
				operator = group.operator or '',
			}),
			content     = body,
			open        = true,
			class       = 'template-image-gallery__card ' .. GROUP_CLASS,
		}))
	end

	-- The overlay's mount point, one per gallery. Empty and a sibling of the
	-- grids, because Vue replaces a mount element's contents.
	root:tag('div'):addClass(MOUNT_CLASS)

	return tostring(root)
end

--------------------------------------------------------------------------------
-- Park gallery
--------------------------------------------------------------------------------

-- Which statuses put an attraction in "here now", and which make its lack of a
-- photo a gap. Layer 2 returns statuses raw; this bundle answers "can I go and
-- photograph it", so it is the page's to pick (DR-004).
local PARK_NOW = {
	['operating']                  = true,
	['standing but not operating'] = true,
}
-- Here, but a photo is not something to ask for yet. Shown once it has one.
local PARK_NOW_IF_PHOTOGRAPHED = {
	['under construction']  = true,
	['under refurbishment'] = true,
	['planned']             = true,
}
-- Gone from here, and a photo of its time here is worth asking an archive for.
-- Cancelled and unknown are shown with a photo but never counted as a gap.
local PARK_FORMER_GAP = {
	['defunct']      = true,
	['discontinued'] = true,
	['in storage']   = true,
}

-- A park in either of these has no "here now": everything it held is the
-- archive, so the gallery is one open card rather than an empty present over a
-- collapsed past.
local PARK_CLOSED = {
	['defunct']   = true,
	['cancelled'] = true,
}

-- What the wizard calls each attraction table's rows.
local TABLE_KIND = {
	Roller_Coasters = 'coaster',
	Rides           = 'ride',
	Water_Slides    = 'water slide',
}

--- The wizard's subject type for a row of tableName, or nil for a table that
--- holds no attractions. For a list surface building its own upload subjects.
---@param tableName string
---@return string|nil
function p.uploadKindFor(tableName)
	return TABLE_KIND[tableName or '']
end

-- Tiles per card: two rows of the six-column grid, the last spent on "view all"
-- when it overflows.
local PARK_TILE_CAP = 12

--- Which card an attraction's own status puts it in, and whether having no
--- photo is a gap there. The product gallery asks the same question of each
--- installation, so the two pages bundle statuses alike.
---@return string 'now'|'former', boolean gap
local function statusBundle(status)
	status = (status or ''):lower()
	if PARK_NOW[status] then return 'now', true end
	if PARK_NOW_IF_PHOTOGRAPHED[status] then return 'now', false end
	return 'former', PARK_FORMER_GAP[status] == true
end

--- Which card an attraction goes in, and whether having no photo is a gap there.
---@return string 'now'|'former', boolean gap
local function parkBundle(entry)
	if entry.orphan then return 'former', false end
	-- A stint: it was here, and a photo from then is exactly what is wanted.
	if not entry.current then return 'former', true end
	return statusBundle(entry.status)
end

--- A–Z by name, a leading "The" ignored, the way the park's tables read.
local function byName(a, b)
	local ka = a.name:lower():gsub('^the%s+', '')
	local kb = b.name:lower():gsub('^the%s+', '')
	if ka ~= kb then return ka < kb end
	return a.page < b.page
end

local function photoCount(n)
	return n == 1 and '1 photo' or (n .. ' photos')
end

--- How many of a card's tiles each file sits under. One photo of five slides
--- is one photo, however many tiles it is filed beside.
local function tileCounts(items)
	local counts = {}
	for _, item in ipairs(items) do
		local seen = {}
		for _, row in ipairs(item.photos) do
			if row.file and not seen[row.file] then
				seen[row.file] = true
				counts[row.file] = (counts[row.file] or 0) + 1
			end
		end
	end
	return counts
end

--- Which of a tile's photos leads it: one that shows only this subject, else
--- one no earlier tile leads with, else the newest. Returns its position.
local function pickLead(photos, counts, used)
	for i, row in ipairs(photos) do
		if counts[row.file] == 1 then return i end
	end
	for i, row in ipairs(photos) do
		if not used[row.file] then return i end
	end
	return 1
end

--- Where a file sits in a list of photos, by `field` ('file' on a row, 'title'
--- on a built photo). nil when it is not there, or there is no file.
local function positionOf(list, field, file)
	if file == nil then return nil end
	for i, entry in ipairs(list) do
		if entry[field] == file then return i end
	end
	return nil
end

--- "View all" when tiles share photos: each tile's own photos, then every
--- shared one once, newest first, under one heading that the captions explain.
--- nil when nothing is shared, so the tile sections serve as they are.
local function viewAllSections(items, counts, subjectName)
	local sections, shared, seen = {}, {}, {}
	for _, item in ipairs(items) do
		local own = {}
		for _, row in ipairs(item.photos) do
			if counts[row.file] == 1 then
				own[#own + 1] = row
			elseif not seen[row.file] then
				seen[row.file] = true
				shared[#shared + 1] = row
			end
		end
		if #own > 0 then
			sections[#sections + 1] = {
				subject = item.name,
				park    = item.page and subjectName or nil,
				era     = item.era,
				photos  = buildPhotos(own),
			}
		end
	end
	if #shared == 0 then return nil end

	local position = {}
	for i, row in ipairs(shared) do position[row] = i end
	table.sort(shared, function(a, b)
		local da, db = a.date or '', b.date or ''
		if da ~= db then return da > db end
		return position[a] < position[b]
	end)
	sections[#sections + 1] = {
		subject = 'Several attractions',
		park    = subjectName,
		photos  = buildPhotos(shared),
	}
	return sections
end

--- The tiles of one card: one per subject, with its name and count under it.
--- Every tile's photos go in the card's one payload as a section, including the
--- ones the cap hides, so "view all" reaches them.
---
--- A tile's cell carries its section index and its lead's place in it; the
--- lightbox opens that section on that photo, and the whole set from the "view
--- all" tile. Where tiles share photos, "view all" has its own sections, so a
--- shared photo is in it once.
---
--- `placeholder` is the park's own tile when nothing shows the park itself. It
--- leads, spends a slot, and is NOT a section: it has no photo to open.
---
--- An item may bring its own `sections` — a product's installation, one per
--- place it has stood — and its tile opens the first of them. `photos` is then
--- every one of its rows, lead first, and that lead stands.
---
--- `manual` is the subject article's own |image=, as a File: title. Where it is
--- one of the tile's photos it leads, over every rule above: it is the photo
--- the article itself chose. One taken elsewhere is not adopted — a park tile
--- is the photos from here.
---@param items table[]  { name, page|nil, meta, era|nil, photos, sections|nil, manual|nil }
---@param subjectName string  the page's subject: the park a park tile stood at
---@param placeholder string|nil  rendered tile
---@return table grid, table sections, number photos, table|nil viewAll
local function renderTiles(items, subjectName, placeholder)
	local grid = mw.html.create('div')
		:addClass('template-image-gallery__grid')
		:addClass('template-image-gallery__grid--tiles')
	if placeholder then grid:wikitext(placeholder) end
	local slots = placeholder and (PARK_TILE_CAP - 1) or PARK_TILE_CAP
	local overflowing = #items > slots
	local shown = overflowing and (slots - 1) or #items

	local counts = tileCounts(items)
	local photos = 0
	for _ in pairs(counts) do photos = photos + 1 end

	local sections, used, ownSections = {}, {}, false
	for i, item in ipairs(items) do
		local first = #sections
		local leadSection, leadAt, lead = 0, 1, item.photos[1]
		if item.sections then
			ownSections = true
			for _, section in ipairs(item.sections) do sections[#sections + 1] = section end
			for k, section in ipairs(item.sections) do
				local at = positionOf(section.photos, 'title', item.manual)
				if at then
					leadSection, leadAt = k - 1, at
					lead = item.photos[positionOf(item.photos, 'file', item.manual)]
					break
				end
			end
		else
			sections[#sections + 1] = {
				subject = item.name,
				-- The park tile names itself; "Alton Towers at Alton Towers" does not.
				park    = item.page and subjectName or nil,
				era     = item.era,
				photos  = buildPhotos(item.photos),
			}
			leadAt = positionOf(item.photos, 'file', item.manual)
				or pickLead(item.photos, counts, used)
			lead = item.photos[leadAt]
		end

		if i <= shown then
			used[lead.file] = true
			local tile = grid:tag('div'):addClass('template-image-gallery__tile')
			tile:tag('div')
				:addClass('template-image-gallery__cell')
				:attr('data-image-gallery-index', tostring(leadAt - 1))
				:attr('data-image-gallery-section', tostring(first + leadSection))
				:wikitext(string.format('[[%s|%dpx|link=%s|alt=%s]]',
					lead.file, THUMB_PX, lead.file,
					plainText(lead.description, 120) or ('Photo of ' .. item.name)))
			local name = tile:tag('div'):addClass('template-image-gallery__tile-name')
			if item.page then
				name:wikitext('[[' .. item.page .. '|' .. item.name .. ']]')
			else
				name:wikitext(item.name)
			end
			tile:tag('div'):addClass('template-image-gallery__tile-meta'):wikitext(item.meta)
		end
	end

	if overflowing then
		local tile = grid:tag('div'):addClass('template-image-gallery__tile')
		local more = tile:tag('div')
			:addClass('template-image-gallery__cell')
			:addClass('template-image-gallery__cell--more')
			:attr('data-image-gallery-index', '0')
			:attr('data-image-gallery-count', tostring(photos))
		more:wikitext(icon.render({
			icon  = MORE_ICON,
			size  = '24px',
			mask  = true,
			link  = '',
			class = 'template-image-gallery__more-icon',
		}))
		more:tag('span')
			:addClass('template-image-gallery__more-label')
			:wikitext('View all ' .. photos)
	end

	local viewAll = not ownSections and viewAllSections(items, counts, subjectName) or nil
	return grid, sections, photos, viewAll
end

--- A card's lightbox payload: every tile as a section. `summary` is what the
--- overlay's bar says of the set as a whole, in place of "N locations".
--- `viewAll` is what the "view all" tile opens instead, when tiles share photos.
local function renderSections(subjectName, sections, summary, viewAll)
	return hiddenPayload(DATA_CLASS, {
		subject  = subjectName,
		summary  = summary,
		sections = sections,
		viewAll  = viewAll,
	})
end

--- One gap as a drop target: a photo dropped or picked here is filed against
--- this attraction at this park, with no Subject stage. It carries its own
--- subject, since the page's is the park itself. Without the wizard gadget it
--- is a plain link to the attraction, whose empty image slot asks for the same
--- photo.
---
--- `spell` files the photo somewhere other than `page`, which is then only
--- where the wizard reloads: a product page's chip names the unit's own park,
--- or its showman. { park = page|nil, operator = string|nil }
local function renderGapChip(entry, page, era, spell)
	local kind = TABLE_KIND[entry.table or '']
	local chip = mw.html.create('span'):addClass('template-image-gallery__gap')
	if kind then
		local subject = {
			type  = kind,
			-- The current article, with the name it had HERE, so the file
			-- title reads as of the photo.
			rides = { { page = entry.page, name = entry.name } },
		}
		if spell then
			subject.park     = spell.park and { page = spell.park, name = spell.park } or nil
			-- "No park" is the answer for a travelling or standalone ride, not a gap.
			subject.parkNone = spell.park == nil
			subject.operator = spell.operator
		else
			subject.park = { page = page, name = page }
		end
		chip:addClass(UPLOAD_TRIGGER_CLASS)
			:attr('data-imagewizard-subject', mw.text.jsonEncode({
				-- What the wizard purges and reloads onto afterwards: this page.
				page    = page,
				label   = entry.name,
				subject = subject,
			}))
	end
	chip:wikitext(icon.render({
		icon  = CAMERA_ICON,
		size  = '18px',
		mask  = true,
		link  = '',
		class = 'template-image-gallery__gap-icon',
	}))
	chip:wikitext('[[' .. entry.page .. '|' .. entry.name .. ']]')
	if era then
		chip:tag('span'):addClass('template-image-gallery__gap-era'):wikitext(era)
	end
	return tostring(chip)
end

--- One summary line under a card's tiles, disclosing its list.
---
--- MediaWiki's collapsible, not Extension:Details: the line sits inside the
--- card's <details>, and Parsoid ends that tag at the first </details> it
--- meets, so a nested one prints as text. The body sits in its own wrapper
--- because a collapsed [hidden=until-found] box keeps its padding.
local function renderGapLine(summary, content, open)
	local line = mw.html.create('div')
		:addClass('template-image-gallery__gapline mw-collapsible')
	if not open then line:addClass('mw-collapsed') end
	-- makeCollapsible adds the tabindex, the keys and aria-expanded.
	line:tag('div')
		:addClass('template-image-gallery__gapline-summary mw-collapsible-toggle')
		:attr('role', 'button')
		:wikitext(summary)
	line:tag('div')
		:addClass('mw-collapsible-content')
		:tag('div')
			:addClass('template-image-gallery__gapline-body')
			:wikitext(content)
	return tostring(line)
end

--- The gaps of one card, as a line: "6 of 30 attractions here now have no photo
--- yet", disclosing a chip per attraction. '' when nothing is missing.
local function gapLine(frame, gaps, of, noun, parkPage, withEra, open)
	if #gaps == 0 then return '' end
	local chips = mw.html.create('div'):addClass('template-image-gallery__gapchips')
	for _, entry in ipairs(gaps) do
		chips:wikitext(renderGapChip(entry, parkPage,
			withEra and eraSpan(entry.opened, entry.closed, entry.openedEdtf, entry.closedEdtf) or nil))
	end
	return renderGapLine(
		"'''" .. #gaps .. ' of ' .. of .. "''' " .. noun,
		tostring(chips), open)
end

--- Photos filed here that say neither which attraction they show nor that they
--- show the park. Plain links to their File pages, where the doc editor asks.
local function unplacedLine(frame, rows)
	if #rows == 0 then return '' end
	local grid = mw.html.create('div'):addClass('template-image-gallery__grid')
	for _, row in ipairs(rows) do
		-- Not a lightbox cell: this card's payload has no section for them, and
		-- the File page is where they get fixed.
		grid:tag('div')
			:addClass('template-image-gallery__unplaced')
			:wikitext(string.format('[[%s|%dpx|link=%s|alt=%s]]',
				row.file, THUMB_PX, row.file,
				plainText(row.description, 120) or 'Unidentified photo'))
	end
	local hint = mw.html.create('p')
		:addClass('template-image-gallery__hint')
		:wikitext('Open one and use Edit file details to say what it shows.')
	return renderGapLine(
		"'''" .. photoCount(#rows) .. "''' taken here "
			.. (#rows == 1 and "doesn't say what it shows" or "don't say what they show"),
		tostring(hint) .. tostring(grid), false)
end

--- The park's own tile, when nothing on the page shows the park itself.
---
--- The park leads the present card whether or not it has been photographed: a
--- park with a photo of every ride but none of its own entrance has a gap, and
--- the honest place to say so is the slot that photo would fill. So the cell
--- becomes the drop zone instead of the thumbnail — dashed like a gap chip,
--- and in the tile's own shape, so the row still scans.
---
--- It carries no subject of its own: a photo dropped here depicts the page, and
--- the page's payload (the park infobox's) already says so. Without the wizard
--- gadget it is the plain link to the wizard that every upload affordance falls
--- back to.
local function renderParkPlaceholder(parkName)
	local tile = mw.html.create('div'):addClass('template-image-gallery__tile')
	local cell = tile:tag('div')
		:addClass('template-image-gallery__cell')
		:addClass('template-image-gallery__cell--add')
		:addClass(UPLOAD_TRIGGER_CLASS)
	cell:wikitext(icon.render({
		icon  = CAMERA_ICON,
		size  = '24px',
		mask  = true,
		link  = '',
		class = 'template-image-gallery__add-icon',
	}))
	cell:tag('span')
		:addClass('template-image-gallery__add-label')
		:wikitext('[[' .. UPLOAD_FALLBACK .. '|Add a photo]]')
	tile:tag('div'):addClass('template-image-gallery__tile-name'):wikitext(parkName)
	tile:tag('div')
		:addClass('template-image-gallery__tile-meta')
		:wikitext('No photo of the park yet')
	return tostring(tile)
end

--- One card: tiles, then its summary lines. Empty string when it has neither —
--- the card is a frame around something, and nothing needs no frame.
local function renderParkCard(frame, opts)
	local grid, sections, photos, viewAll
	if #opts.items > 0 or opts.placeholder then
		grid, sections, photos, viewAll = renderTiles(opts.items, opts.subjectName, opts.placeholder)
	end
	local lines = table.concat(opts.lines or {})
	if grid == nil and lines == '' then return '' end

	local body = ''
	if grid then
		body = tostring(grid)
		-- A card holding nothing but the placeholder has no photo to open, so it
		-- gets no payload: an empty one would give the lightbox a group to page
		-- through that contains nothing.
		if #sections > 0 then
			body = body .. tostring(renderSections(opts.subjectName, sections,
				opts.summary(#sections), viewAll))
		end
	end
	if lines ~= '' then
		body = body .. tostring(mw.html.create('div')
			:addClass('template-image-gallery__gaps')
			:wikitext(lines))
	end

	local title = opts.title
	if photos and photos > 0 then
		title = title .. ' ' .. tostring(mw.html.create('span')
			:addClass('template-image-gallery__card-meta')
			:wikitext(photoCount(photos)))
	end

	return collapsibleCard.render({
		title       = title,
		description = opts.button,
		content     = body,
		open        = opts.open,
		-- The group the lightbox scopes a click to: this card's payload.
		class       = 'template-image-gallery__card ' .. GROUP_CLASS,
	})
end

--- The park's gallery: what it looks like now, and what used to be here.
function renderParkGallery(frame, pageName)
	local result = data.photosAtPark(pageName)
	data.primeDisplayNames({ pageName })
	local parkName = data.displayNameFor(pageName)
	local closed = PARK_CLOSED[(result.parkStatus or ''):lower()] == true

	local now, former = {}, {}
	local nowGaps, formerGaps = {}, {}
	local nowGapOf, formerGapOf = 0, 0
	for _, entry in ipairs(result.attractions) do
		local bundle, gapable = parkBundle(entry)
		-- Nothing is here now at a closed park, whatever an attraction's own
		-- status still says: every tile is a stint, with its years.
		if closed then bundle = 'former' end
		local era = bundle == 'former'
			and eraSpan(entry.opened, entry.closed, entry.openedEdtf, entry.closedEdtf) or nil
		if #entry.photos > 0 then
			table.insert(bundle == 'now' and now or former, {
				name   = entry.name,
				page   = entry.page,
				era    = era,
				meta   = era and (photoCount(#entry.photos) .. ' · ' .. era)
					or photoCount(#entry.photos),
				photos = entry.photos,
				manual = data.fileTitle(entry.image),
			})
		elseif gapable then
			table.insert(bundle == 'now' and nowGaps or formerGaps, entry)
		end
		if gapable then
			if bundle == 'now' then nowGapOf = nowGapOf + 1 else formerGapOf = formerGapOf + 1 end
		end
	end
	-- A closed park's archive is the one card, so it takes the present card's
	-- place — open, led by the park — rather than sitting collapsed under it.
	if closed then
		now, former = former, {}
		nowGaps, formerGaps = formerGaps, {}
		nowGapOf, formerGapOf = formerGapOf, 0
	end
	table.sort(now, byName)
	table.sort(former, byName)
	table.sort(nowGaps, byName)
	table.sort(formerGaps, byName)

	-- The park's own photos lead: it is the page's subject.
	--
	-- With none, the park still leads — as a placeholder tile, the drop zone for
	-- the photo it is missing. Only where the gallery has something else to draw:
	-- with nothing photographed and nothing to ask about, the whole block is
	-- already the prompt below, and a tile inside a card would be that prompt
	-- twice.
	local placeholder
	if #result.parkPhotos > 0 then
		table.insert(now, 1, {
			name   = parkName,
			meta   = photoCount(#result.parkPhotos) .. ' of the park',
			photos = result.parkPhotos,
			manual = data.fileTitle(result.parkImage),
		})
	elseif #now > 0 or #former > 0 or #nowGaps > 0 or #formerGaps > 0
		or #result.unplaced > 0 then
		placeholder = renderParkPlaceholder(parkName)
	end

	local root = mw.html.create('div')
		:addClass('template-image-gallery')
		:addClass('template-image-gallery--park')
	root:wikitext(frame:extensionTag('templatestyles', '', { src = STYLES }))
	root:wikitext(frame:extensionTag('templatestyles', '', { src = ICON_STYLES }))

	local function attractions(n)
		return n == 1 and '1 attraction' or (n .. ' attractions')
	end

	local nowCard = renderParkCard(frame, {
		title       = 'Photos at ' .. parkName,
		subjectName = parkName,
		items       = now,
		placeholder = placeholder,
		-- A photo dropped here defaults to the park itself; the wizard's "Not a
		-- photo of …?" reaches the ride picker.
		button      = uploadButton({ trigger = true, park = pageName }),
		lines       = {
			closed
				and gapLine(frame, nowGaps, nowGapOf,
					'attractions have no photo from their time here', pageName, true, true)
				or gapLine(frame, nowGaps, nowGapOf, 'attractions here now have no photo yet',
					pageName, false, true),
			unplacedLine(frame, result.unplaced),
		},
		summary     = function(n)
			return #result.parkPhotos > 0 and (attractions(n - 1) .. ' and the park')
				or attractions(n)
		end,
		open        = true,
	})

	local formerCard = renderParkCard(frame, {
		title    = 'Formerly at ' .. parkName,
		subjectName = parkName,
		items    = former,
		lines    = {
			gapLine(frame, formerGaps, formerGapOf,
				'former attractions have no photo from their time here',
				pageName, true, true),
		},
		summary  = attractions,
		-- Collapsed: the archive, below what a visitor can go and see.
		open     = false,
	})

	-- Nothing photographed here and nothing to ask for: the block IS the prompt,
	-- exactly as on an attraction with no photos. No card, because a card would
	-- be a frame drawn around a drop zone that already has its own edge.
	if nowCard == '' and formerCard == '' then
		return renderPrompt(root,
			'No photos taken at ' .. parkName .. ' yet',
			'If you have one, add it.')
	end

	root:wikitext(nowCard)
	root:wikitext(formerCard)

	root:tag('div'):addClass(MOUNT_CLASS)
	return tostring(root)
end

--- The park gallery, for {{Park footer}}. Stands down when this page already
--- rendered a gallery, as the attraction gallery does.
function p.parkGallery(frame)
	local args = (frame and frame.args) or {}
	local pageName = emptyToNil(args.page)
		or mw.title.getCurrentTitle().prefixedText

	if renderClaimed then return '' end
	renderClaimed = true

	return renderParkGallery(frame, pageName)
end


--------------------------------------------------------------------------------
-- Product gallery
--------------------------------------------------------------------------------

--- The product's name for the overlay's heading: its title less the "(Vekoma
--- product)" disambiguator. Costs no query, and the title already says it.
local function productName(pageName)
	local name = pageName:gsub('%s*%b()%s*$', '')
	return name ~= '' and name or pageName
end

--- Where a unit is and when, for its tile and its chip: "Worlds of Fun · 1989",
--- or the span for one that has gone. Either half may be missing.
local function unitMeta(unit, gone)
	local when
	if gone then
		when = eraSpan(unit.opened, unit.closed, unit.openedEdtf, unit.closedEdtf)
	elseif unit.opened then
		when = cargoUtils.format_date(unit.opened, '3')
	elseif unit.openedEdtf then
		when = fuzzyDate.format(unit.openedEdtf, { year = true })
	end
	if unit.place and when then return unit.place .. ' · ' .. when end
	return unit.place or when
end

--- A unit's photos as lightbox sections, one per place it has stood, in the
--- order its own page shows them; and every row, lead first, for its tile.
local function unitSections(unit, gone)
	local sections, rows = {}, {}
	for _, group in ipairs(unit.groups) do
		local era
		if group.unknown then
			era = UNKNOWN_ERA_LABEL
		elseif group.present then
			-- Its last home, for a unit that has gone; nothing for one still there.
			era = gone and eraSpan(unit.opened, unit.closed, unit.openedEdtf, unit.closedEdtf) or nil
		else
			era = eraSpan(group.opened, group.closed)
		end
		sections[#sections + 1] = {
			subject  = group.name or unit.name,
			park     = group.park and data.displayNameFor(group.park) or nil,
			operator = group.operator,
			era      = era,
			photos   = buildPhotos(group.rows),
		}
		for _, row in ipairs(group.rows) do rows[#rows + 1] = row end
	end
	return sections, rows
end

--- A–Z by where a unit is, the field every one of them has and the one that
--- tells them apart: on a product page most share a name. Unplaced last.
local function byPlace(a, b)
	local pa, pb = (a.place or ''):lower(), (b.place or ''):lower()
	if (pa == '') ~= (pb == '') then return pb == '' end
	if pa ~= pb then return pa < pb end
	return byName(a, b)
end

local function installations(n)
	return n == 1 and '1 installation' or (n .. ' installations')
end

--- The gaps of one card. Each chip files its photo against the unit where it
--- stands, not against the product: no photo is ever of a product.
local function productGapLine(frame, gaps, of, noun, productPage, gone)
	if #gaps == 0 then return '' end
	local chips = mw.html.create('div'):addClass('template-image-gallery__gapchips')
	for _, unit in ipairs(gaps) do
		chips:wikitext(renderGapChip(unit, productPage, unitMeta(unit, gone),
			{ park = unit.park, operator = unit.operator }))
	end
	-- Collapsed, unlike a park's: a product's gaps are spread over every place
	-- it was built, and a reader can photograph one of them at most. The count
	-- line still asks.
	return renderGapLine(
		"'''" .. #gaps .. ' of ' .. of .. "''' " .. noun,
		tostring(chips), false)
end

--- The product's gallery: one tile per installation, standing ones first.
---
--- A tile is a unit, not a photo. Photos run very unevenly across units, so a
--- grid of photos would be a few well-covered rides; a grid of units shows the
--- range the product was built in.
local function renderProductGallery(frame, pageName)
	local result = data.photosOfProduct(pageName)
	local name = productName(pageName)

	local parks = {}
	for _, unit in ipairs(result.units) do
		parks[#parks + 1] = unit.park
		for _, group in ipairs(unit.groups) do parks[#parks + 1] = group.park end
	end
	data.primeDisplayNames(parks)
	-- A unit standing at a park is named by that park's page, not by its Park
	-- wikitext: one Park cell can hold two piped links to the same resort.
	for _, unit in ipairs(result.units) do
		if unit.kind == 'park' and unit.park then
			unit.place = data.displayNameFor(unit.park)
		end
	end

	local now, former = {}, {}
	local nowGaps, formerGaps = {}, {}
	local nowGapOf, formerGapOf = 0, 0
	for _, unit in ipairs(result.units) do
		local bundle, gapable = statusBundle(unit.status)
		local gone = bundle == 'former'
		if unit.total > 0 then
			local sections, rows = unitSections(unit, gone)
			table.insert(gone and former or now, {
				name     = unit.name,
				page     = unit.page,
				place    = unit.place,
				meta     = unitMeta(unit, gone),
				photos   = rows,
				sections = sections,
				manual   = data.fileTitle(unit.image),
			})
		elseif gapable then
			table.insert(gone and formerGaps or nowGaps, unit)
		end
		if gapable then
			if gone then formerGapOf = formerGapOf + 1 else nowGapOf = nowGapOf + 1 end
		end
	end
	table.sort(now, byPlace)
	table.sort(former, byPlace)
	table.sort(nowGaps, byPlace)
	table.sort(formerGaps, byPlace)

	local root = mw.html.create('div')
		:addClass('template-image-gallery')
		:addClass('template-image-gallery--product')
	root:wikitext(frame:extensionTag('templatestyles', '', { src = STYLES }))
	root:wikitext(frame:extensionTag('templatestyles', '', { src = ICON_STYLES }))

	-- No header button: a photo is always of one unit, so the chips are the
	-- only way in.
	local nowCard = renderParkCard(frame, {
		title       = 'Installations today',
		subjectName = name,
		items       = now,
		lines       = {
			productGapLine(frame, nowGaps, nowGapOf,
				'installations today have no photo yet', pageName, false),
		},
		summary     = function() return installations(#now) end,
		open        = true,
	})

	local formerCard = renderParkCard(frame, {
		title       = 'Former installations',
		subjectName = name,
		items       = former,
		lines       = {
			productGapLine(frame, formerGaps, formerGapOf,
				'former installations have no photo yet', pageName, true),
		},
		summary     = function() return installations(#former) end,
		-- Collapsed below what can still be ridden; open when it is all there is.
		open        = nowCard == '',
	})

	-- Nothing photographed and nothing to ask for — no installations, or only
	-- planned ones. Unlike a park, there is no prompt: nothing here can be the
	-- subject of a photo.
	if nowCard == '' and formerCard == '' then return '' end

	root:wikitext(nowCard)
	root:wikitext(formerCard)

	root:tag('div'):addClass(MOUNT_CLASS)
	return tostring(root)
end

--- The product gallery, for {{Product footer}}. Stands down when this page
--- already rendered a gallery.
function p.productGallery(frame)
	local args = (frame and frame.args) or {}
	local pageName = emptyToNil(args.page)
		or mw.title.getCurrentTitle().prefixedText

	if renderClaimed then return '' end
	renderClaimed = true

	return renderProductGallery(frame, pageName)
end

return p
