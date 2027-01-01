-- imported from https://starcitizen.tools/Module:InfoboxNeue

local Infobox = {}

local metatable = {}
local methodtable = {}

local libraryUtil = require( 'libraryUtil' )
local checkType = libraryUtil.checkType
local checkTypeMulti = libraryUtil.checkTypeMulti

metatable.__index = methodtable

metatable.__tostring = function ( self )
	return tostring( self:renderInfobox() )
end

--- Helper function to restore underscore from space
--- so that it does not screw up the external link wikitext syntax
--- For some reason SMW property converts underscore into space
--- mw.uri.encode can't be used on full URL
local function restoreUnderscore( s )
	return s:gsub( ' ', '%%5F' )
end

--- Helper function to format string to number with separators
--- It is usually use to re-format raw number from SMW into more readable format
local function formatNumber( s )
	local lang = mw.getContentLanguage()
	if s == nil then
		return
	end

	if type( s ) ~= 'number' then
		s = tonumber( s )
	end

	if type( s ) == 'number' then
		return lang:formatNum( s )
	end

	return s
end

local function getDetailsHTML( data, frame )
	local summary = frame:extensionTag {
		name = 'summary',
		content = data.summary.content,
		args = {
			class = data.summary.class
		}
	}
	
	local detailArgs = {
		class = data.details.class,
	}
	
	if data.details.open == true then
		detailArgs.open = true
	end
	
	local details = frame:extensionTag {
		name = 'details',
		content = summary .. data.details.content,
		args = detailArgs
	}

	return details
end


--- Put table values into a comma-separated list
---
--- @param data table
--- @return string
function methodtable.tableToCommaList( data )
	if type( data ) == 'table' then
		return table.concat( data, ', ' )
	else
		return data
	end
end

--- Show range if value1 and value2 are different
---
--- @param s1 string|nil
--- @param s2 string|nil
--- @return string|nil
function methodtable.formatRange( s1, s2, formatNum )
	if s1 == nil and s2 == nil then
		return
	end

	formatNum = formatNum or false

	if formatNum then
		if s1 then
			s1 = formatNumber( s1 )
		end
		if s2 then
			s2 = formatNumber( s2 )
		end
	end

	if s1 and s2 and s1 ~= s2 then
		return s1 .. ' – ' .. s2
	end

	return s1 or s2
end

--- Append unit to the value if exists
---
--- @param s string
--- @param unit string
--- @return string|nil
function methodtable.addUnitIfExists( s, unit )
	if s == nil then
		return
	end

	return s .. ' ' .. unit
end

--- Shortcut to return the HTML of the infobox message component as string
---
--- @param data table {title, desc)
--- @return string html
function methodtable.renderMessage( self, data, noInsert )
	checkType( 'Module:Infobox.renderMessage', 1, self, 'table' )
	checkType( 'Module:Infobox.renderMessage', 2, data, 'table' )
	checkType( 'Module:Infobox.renderMessage', 3, noInsert, 'boolean', true )

	noInsert = noInsert or false

	local item = self:renderSection( { content = self:renderItem( { data = data.title, desc = data.desc } ) }, noInsert )

	if not noInsert then
		table.insert( self.entries, item )
	end

	return item
end

--- The type mark: a solid --t-type-* fill running the card's full width.
---
--- Round means state, square means thing. Status wears the outline pill in the
--- same header, so the two colour systems — which share their hue families —
--- stay apart by shape. The colours live in MediaWiki:Common.css.
---
--- Drawn once per infobox, at the first of these to render: the bottom edge of
--- the photo, or the top edge of the header. A caption belongs to its picture,
--- so the rule goes ABOVE it — the rule is the photo's own edge, not a divider
--- between the picture and the words.
---
--- @param self table
--- @return string html  '' with no typeMark, or once the rule is already drawn
local function renderTypeRule( self )
	local mark = self.config.typeMark
	if mark == nil or self.typeRuleDrawn == true then return '' end
	self.typeRuleDrawn = true
	return tostring(
		mw.html.create( 'div' )
			:addClass( 'infobox__typeRule' )
			:addClass( 'infobox__typeRule--' .. mark )
	)
end

--- Return the HTML of the infobox image component as string
---
--- @param filename string
--- @param opts? table  Optional extras, all caller-owned so Infobox stays
---   ignorant of the images pipeline:
---     chip  = { text, class?, title? } — an overlay chip pinned to the image's
---             bottom-right (mirrors the top-right coordinate indicator).
---     class = string  — extra class(es) for the image container (e.g. a JS hook
---             that turns the image into a lightbox trigger).
---     attrs = table   — extra attributes for the image container (e.g. the file
---             the trigger should open). Both are ignored for the placeholder.
---     prompt = { text, href, class? } — an empty-slot invitation that REPLACES
---             the placeholder picture (e.g. the images pipeline's "add a photo"
---             drop target). Ignored whenever there is a real image to show.
---     alt   = string  — the image's alt text. Without one the photo is a link
---             with no name, and screen readers read out the file URL. The
---             placeholder always gets alt="" (it shows that there is no photo).
--- @return string html
function methodtable.renderImage( self, filename, opts )
	checkType( 'Module:Infobox.renderImage', 1, self, 'table' )
	checkType( 'Module:Infobox.renderImage', 2, opts, 'table', true )
	opts = opts or {}

	local hasPlaceholderImage = false

	if type( filename ) ~= 'string' and self.config.displayPlaceholder == true then
		hasPlaceholderImage = true
		filename = self.config.placeholderImage
		-- Add tracking category for infoboxes using placeholder image
		table.insert( self.categories,
			string.format( '[[Category:%s]]', 'Infoboxes using placeholder image' )
		)
	end

	if type( filename ) ~= 'string' then
		return ''
	end

	-- An empty slot with a prompt renders the prompt INSTEAD of the placeholder
	-- picture: the slot is the first step of an upload, and a stock silhouette
	-- above the ask only makes it quieter. Still a plain wikitext link, because
	-- the sanitiser strips a raw <a> and because the link — not the enhancement
	-- an outside gadget may add to it — is what has to work on its own.
	if hasPlaceholderImage == true and opts.prompt then
		local iconMarkup = require( 'Module:Icon' ).render( {
			icon = 'TI-Camera-plus.svg', size = '20px', mask = true, link = '',
		} )
		local prompt = mw.html.create( 'div' )
			:addClass( 'infobox__image' )
			:addClass( 'infobox__image--prompt' )
		local inner = prompt:tag( 'div' ):addClass( 'infobox__image-upload' )
		if opts.prompt.class then inner:addClass( opts.prompt.class ) end
		inner:wikitext( string.format( '[[%s|%s]]',
			opts.prompt.href or 'Coasterpedia:Image Wizard',
			iconMarkup .. ( opts.prompt.text or 'Add a photo' ) ) )

		-- Icon.render is a bare currentColor mask; its stylesheet is only loaded
		-- on demand elsewhere, so inject it here (MediaWiki dedupes the tag).
		local promptItem = mw.getCurrentFrame():extensionTag( {
			name = 'templatestyles', args = { src = 'Module:Icon/styles.css' },
		} ) .. tostring( prompt )
		table.insert( self.entries, promptItem )
		return promptItem
	end

	local parts = mw.text.split( filename, ':', true )
	if #parts > 1 then
		table.remove( parts, 1 )
		filename = table.concat( parts, ':' )
	end

	-- alt= ends at the next | or ]], so those can't appear in it.
	local alt = ''
	if hasPlaceholderImage ~= true and type( opts.alt ) == 'string' then
		alt = mw.text.trim( ( opts.alt:gsub( '[%[%]|{}<>]', '' ) ) )
	end
	local html = mw.html.create( 'div' )
		:addClass( 'infobox__image' )
		:wikitext( string.format( '[[File:%s|400px|alt=%s]]', filename, alt ) )

	-- Caller-supplied hooks on the image container — e.g. the class and
	-- data-attribute that let the lightbox gadget open this image. Never applied
	-- to the placeholder, which is not a real image to open.
	if hasPlaceholderImage ~= true then
		if opts.class then html:addClass( opts.class ) end
		if opts.attrs then
			for k, v in pairs( opts.attrs ) do html:attr( k, v ) end
		end
	end

	-- Bottom-right overlay chip (e.g. the images pipeline's "+N photos" lightbox
	-- trigger). Never drawn over the empty-slot placeholder, where it would label
	-- a picture that is not there. Rendered as a role=button div because the
	-- wikitext sanitiser strips a raw <a>/<button>; the enhancing gadget adds the
	-- click behaviour via the caller-supplied class.
	if opts.chip and hasPlaceholderImage ~= true then
		local chip = html:tag( 'div' ):addClass( 'infobox__image-chip' )
		if opts.chip.class then chip:addClass( opts.chip.class ) end
		if opts.chip.title then chip:attr( 'title', opts.chip.title ) end
		chip:attr( 'role', 'button' )
			:attr( 'tabindex', '0' )
			:wikitext( opts.chip.text or '' )
	end

	if hasPlaceholderImage == true then
		local iconMarkup = require( 'Module:Icon' ).render( {
			icon = 'TI-Camera-plus.svg', size = '20px', mask = true, link = '',
		} )
		-- Icon.render is a bare mask; load its stylesheet here (MW dedupes).
		html:wikitext( mw.getCurrentFrame():extensionTag( {
			name = 'templatestyles', args = { src = 'Module:Icon/styles.css' },
		} ) )
		-- TODO: Point the Upload link to a specific file name
		html:tag( 'div' ):addClass( 'infobox__image-upload' )
			:wikitext( string.format( '[[%s|%s]]', 'Coasterpedia:Image Wizard',
				iconMarkup .. 'Upload image') )
	end

	-- The rule closes the picture. Above any caption, because a caption is part
	-- of the photo, not the first line of the data. The prompt path returns
	-- before this: a drop zone is not a picture and takes no edge.
	local item = tostring( html ) .. renderTypeRule( self )

	table.insert( self.entries, item )

	return item
end

--- Return the HTML of the infobox image component as string
---
--- @param filename string
--- @return string html
function methodtable.renderMap( self, data )
	checkType( 'Module:Infobox.renderMap', 1, self, 'table' )
	checkType( 'Module:Infobox.renderMap', 2, data, 'table' )

	if data == nil then return '' end

	-- Checks if an input is of type 'table' or 'string' and if it is not empty
	local function isNonEmpty( input )
		return (type( input ) == 'table' and next( input ) ~= nil) or (type( input ) == 'string' and #input > 0)
	end

	local hasContent = isNonEmpty( data[ 'content' ] )
	if not hasContent then return '' end
	
	local content = data[ 'content' ]
	if type( content ) == 'table' then content = table.concat( content ) end

	local html = mw.html.create( 'div' ):addClass( 'infobox__map' ):wikitext( content )

	local item = tostring( html )

	table.insert( self.entries, item )

	return item
end

--- Return the HTML of the infobox indicator component as string
---
--- @param data table {data, class, color, nopadding)
--- @return string html
function methodtable.renderIndicator( self, data )
	checkType( 'Module:Infobox.renderIndicator', 1, self, 'table' )
	checkType( 'Module:Infobox.renderIndicator', 2, data, 'table' )

	if data == nil or data[ 'data' ] == nil or data[ 'data' ] == '' then return '' end

	local html = mw.html.create( 'div' ):addClass( 'infobox__indicators' )

	local htmlClasses = {
		'infobox__indicator'
	}

	if data[ 'class' ] then
		table.insert( htmlClasses, data[ 'class' ] )
	end

	if data[ 'color' ] then
		table.insert( htmlClasses, 'infobox__indicator--' .. data[ 'color' ] )
	end

	if data[ 'nopadding' ] == true then
		table.insert( htmlClasses, 'infobox__indicator--nopadding' )
	end

	html:wikitext(
		self:renderItem(
			{
				[ 'data' ] = data[ 'data' ],
				[ 'class' ] = table.concat( htmlClasses, ' ' ),
				row = true,
				spacebetween = true
			}
		)
	)

	local item = tostring( html )

	table.insert( self.entries, item )

	return item
end

--- Return the HTML of the infobox header component as string.
---
--- data: {title, subtitle, badge, status}
---   badge  is the flag/image parameter.
---   status is a coloured pill displayed below the subtitle.
---
--- @param data table|string
--- @return string html
function methodtable.renderHeader( self, data )
	checkType( 'Module:Infobox.renderHeader', 1, self, 'table' )
	checkTypeMulti( 'Module:Infobox.renderHeader', 2, data, { 'table', 'string' } )

	if type( data ) == 'string' then
		data = { title = data }
	end

	if data == nil or data[ 'title' ] == nil then return '' end

	local html = mw.html.create( 'div' ):addClass( 'infobox__header' )

	local titleItem = mw.html.create( 'div' )
		:addClass( 'infobox__item' )
		:addClass( 'infobox__headerText' )

	-- role=heading, not <h2>: a heading tag in module output joins the TOC.
	-- The heading lets a screen reader jump to the infobox, or past it.
	titleItem:tag( 'div' )
		:addClass( 'infobox__title' )
		:attr( 'role', 'heading' )
		:attr( 'aria-level', '2' )
		:wikitext( data[ 'title' ] )

	if data[ 'subtitle' ] then
		titleItem:tag( 'div' )
			:addClass( 'infobox__subtitle infobox__data' )
			:wikitext( data[ 'subtitle' ] )
	end

	if data[ 'status' ] then
		titleItem:tag( 'div' )
			:addClass( 'infobox__status' )
			:wikitext( data[ 'status' ] )
	end

	html:node( titleItem )
	
	if data[ 'badge' ] then
		html:tag( 'div' )
			:addClass( 'infobox__item infobox__badge' )
			:wikitext( data[ 'badge' ] )
	end

	-- With no picture above it the rule becomes the card's own top edge, so the
	-- header is its fallback home. Emitted beside the header rather than inside
	-- it: the header is padded, the rule is full-bleed. Returns '' when
	-- renderImage already drew it.
	local item = renderTypeRule( self ) .. tostring( html )
	table.insert( self.entries, item )
	return item
end

--- Return the HTML of an infobox column as string.
---
--- An unstyled grouping wrapper — a product with nothing mapped loses the
--- map panel outright rather than emitting an empty box.
---
--- @param data table|string  {content, class, narrow}
---   content  string|table  inner HTML (string or table of strings)
---   class    string        extra CSS class
---   narrow   boolean       adds infobox__column--narrow (no styles attached)
--- @return string html
function methodtable.renderColumn( self, data )
	checkType( 'Module:Infobox.renderColumn', 1, self, 'table' )
	checkTypeMulti( 'Module:Infobox.renderColumn', 2, data, { 'table', 'string' } )
 
	if type( data ) == 'string' then
		data = { content = data }
	end
	if type( data.content ) == 'table' then
		data.content = table.concat( data.content )
	end
	if data.content == nil or data.content == '' then return '' end
 
	local html = mw.html.create( 'div' ):addClass( 'infobox__column' )
	if data[ 'class' ] then html:addClass( data[ 'class' ] ) end
	if data[ 'narrow' ] == true then html:addClass( 'infobox__column--narrow' ) end
	html:wikitext( data.content )
 
	return tostring( html )
end

--- Return the HTML of a single hero stat cell as a string.
---
--- A stat cell is icon-on-top, big value, small unit sub-line, centred. It is
--- the marquee-tier counterpart to renderItem: several are composed N-up by
--- dropping them into an existing renderSection{ col = N } — there is no
--- bespoke grid. Like renderColumn, this returns a string for composition and
--- never inserts into self.entries itself.
---
--- The value is always emphasized (--color-emphasized) in every cell, including
--- highlighted ones. highlight is the single colour knob: when set it recolours
--- the icon and the unit sub-line only, never the value.
---
--- Icon rendering is delegated wholesale to Module:Icon, which owns the recolour
--- (via CSS filter) and the closed colour palette. highlight is passed through
--- to Module:Icon untranslated because it shares that palette's exact
--- vocabulary — nil yields Module:Icon's theme-adaptive base icon.
---
--- @param data table {icon, value, unit, suffix, convertable, highlight, alt}
---   icon       string|nil   Module:Icon filename; omitted → no icon element
---   value      string|number required; nil/'' → returns '' (like renderItem).
---                            Passed through display-ready; renderStat does not
---                            number-format.
---   unit       string|nil   the unit alone (e.g. 'km/h', 'metres'); omitted for
---                            unit-less stats such as inversions / g-force
---   suffix     string|nil   words qualifying the unit ('tall', 'long'). Kept
---                            apart from unit so a conversion can rewrite the
---                            unit without disturbing them — the sub-line is
---                            joined here, not by the caller.
---   convertable boolean|nil true when unit is a real measurement unit the
---                            UnitSelect gadget can switch. The cell is then
---                            wrapped in .convertable-length with its two
---                            halves tagged .cp-value/.cp-unit — the same
---                            contract Module:Infobox/common emits inline —
---                            and the gadget rewrites them in place. Never set
---                            it for a cell whose value carries a suffix of
---                            its own ('50°'): the rewrite would drop it.
---   highlight  string|nil   one of HIGHLIGHTS below; nil = neutral. An unknown
---                            value is a hard error (see note above the set).
---   alt        string|nil   the cell's name (e.g. 'Height'): the icon's tooltip,
---                            and words before the value that only screen
---                            readers hear.
---   badge      string|nil   wikitext of one badge (Module:Badge), set under the
---                            sub-line. Outside the convertable wrapper, so a
---                            unit switch never touches it.
--- @return string html
function methodtable.renderStat( self, data )
	checkType( 'Module:Infobox.renderStat', 1, self, 'table' )
	checkType( 'Module:Infobox.renderStat', 2, data, 'table' )

	-- value is the reason the cell exists; guard like renderItem guards data.
	local value = data[ 'value' ]
	if value == nil or value == '' then return '' end
	value = tostring( value )

	-- Closed highlight set, kept in lockstep with Module:Icon's PALETTE.
	-- Adding a colour later is a deliberate three-touch change: (1) add it to
	-- Module:Icon's PALETTE, (2) add it here, (3) add one
	-- infobox__stat__unit--<colour> rule to Module:Infobox/styles.css. Nothing
	-- else needs to change. We validate here — rather than leaning on
	-- Module:Icon's own hard error — so a bad highlight fails loudly and
	-- identically whether or not an icon is present (an icon-less cell would
	-- otherwise silently emit a dead unit class).
	local HIGHLIGHTS = {
		red    = true,
		orange = true,
		green  = true,
	}
	local highlight = data[ 'highlight' ]
	if highlight ~= nil and not HIGHLIGHTS[ highlight ] then
		error( 'Module:Infobox.renderStat: unknown highlight "' .. tostring( highlight ) .. '"', 2 )
	end

	local html = mw.html.create( 'div' ):addClass( 'infobox__stat' )

	-- The icon is a CSS mask, so its title is the only name it has, and screen
	-- readers don't read a title on a span. Say the name in words instead,
	-- hidden from sight ("Speed 80.5 km/h").
	if type( data[ 'alt' ] ) == 'string' and data[ 'alt' ] ~= '' then
		html:tag( 'span' ):addClass( 't-visually-hidden' ):wikitext( data[ 'alt' ] .. ' ' )
	end

	-- Icon (optional). The wrapper is layout-only and must NOT apply any
	-- filter/opacity of its own — Module:Icon already applies the recolour
	-- filter to the .cp-icon it emits, and a second filter here would
	-- double-invert. highlight maps 1:1 to Module:Icon's palette, so it is
	-- forwarded as-is; nil is safe and yields the neutral theme-adaptive icon.
	local icon = data[ 'icon' ]
	if type( icon ) == 'string' and icon ~= '' then
		local iconTag = html:tag( 'div' ):addClass( 'infobox__stat__icon' )
		if highlight then
			iconTag:addClass( 'infobox__stat__unit--' .. highlight )
		end
		iconTag:wikitext( require( 'Module:Icon' ).render( {
			icon     = icon,
			size     = '17px',
			mask     = true,
			title    = data[ 'alt' ],
		} ) )
	end

	-- A convertable cell puts its number and sub-line inside one
	-- .convertable-length wrapper with the two halves tagged .cp-value and
	-- .cp-unit — the markup contract described in Module:Infobox/common, which
	-- the UnitSelect gadget rewrites in place when the reader switches units.
	-- The wrapper starts below the icon so the gadget's reset never has to
	-- re-parse it.
	local convertable = data[ 'convertable' ] == true
	local measure = html
	if convertable then
		measure = html:tag( 'div' )
			:addClass( 'infobox__stat__measure convertable-length' )
	end

	-- Value — always emphasized, never recoloured by highlight.
	local valueTag = measure:tag( 'div' ):addClass( 'infobox__stat__value' )
	if convertable then
		valueTag:addClass( 'cp-value' )
	end
	valueTag:wikitext( value )

	-- Unit sub-line (optional): the unit, then any words qualifying it. Gains
	-- the highlight colour class when set. Only the unit half is tagged, so a
	-- conversion turns "metres tall" into "feet tall" and leaves the rest.
	local unit = data[ 'unit' ]
	local suffix = data[ 'suffix' ]
	local hasUnit = unit ~= nil and unit ~= ''
	local hasSuffix = suffix ~= nil and suffix ~= ''
	if hasUnit or hasSuffix then
		local unitTag = measure:tag( 'div' ):addClass( 'infobox__stat__unit' )
		if highlight then
			unitTag:addClass( 'infobox__stat__unit--' .. highlight )
		end
		if hasUnit then
			if convertable then
				unitTag:tag( 'span' ):addClass( 'cp-unit' ):wikitext( unit )
			else
				unitTag:wikitext( unit )
			end
		end
		if hasSuffix then
			unitTag:wikitext( hasUnit and ( ' ' .. suffix ) or suffix )
		end
	end

	local badge = data[ 'badge' ]
	if badge ~= nil and badge ~= '' then
		html:tag( 'div' ):addClass( 'infobox__stat__badge' ):wikitext( badge )
	end

	return tostring( html ) .. mw.getCurrentFrame():extensionTag({
		name = 'templatestyles',
		args = { src = 'Module:Icon/styles.css' },
	})
end

--- Wrap the HTML into an infobox section
---
--- @param data table {title, subtitle, content, border, col, class}
--- @param noInsert boolean whether to insert this section into the internal table table
--- @return string html
function methodtable.renderSection( self, data, noInsert )
	checkType( 'Module:Infobox.renderSection', 1, self, 'table' )
	checkType( 'Module:Infobox.renderSection', 2, data, 'table' )
	checkType( 'Module:Infobox.renderSection', 3, noInsert, 'boolean', true )

	noInsert = noInsert or false

	if type( data.content ) == 'table' then
		data.content = table.concat( data.content )
	end

	if data == nil or data[ 'content' ] == nil or data[ 'content' ] == '' then return '' end

	local header = mw.html.create( 'div' ):addClass( 'infobox__sectionHeader' )
	if data[ 'collapsible' ] == true then header:tag('span'):addClass('citizen-ui-icon mw-ui-icon-wikimedia-collapse'):done() end
	if data[ 'title' ] then
		local titleTag = header:tag( 'div' )
			:addClass( 'infobox__sectionTitle' )
			:wikitext( data[ 'title' ] )
		-- A heading under the infobox's own. Not in a collapsible section: there
		-- the title sits inside <summary>, which is already announced as the
		-- control, and a heading inside it loses the button role.
		if data[ 'collapsible' ] ~= true then
			titleTag:attr( 'role', 'heading' ):attr( 'aria-level', '3' )
		end
		if data[ 'subtitle' ] then
			header:tag( 'div' )
				:addClass( 'infobox__sectionSubtitle' )
				:wikitext( data[ 'subtitle' ] )
		end
	end

	local content = mw.html.create( 'div' ):addClass( 'infobox__sectionContent' )
	if data[ 'collapsible' ] == true then content:addClass ('infobox__collapsible_content') end
	
	content:wikitext( data[ 'content' ] )

	local html = mw.html.create( 'div' ):addClass( 'infobox__section' )
	
	if data[ 'collapsible' ] == true then html:addClass ('infobox__collapsible') end
	if data[ 'border' ] == false then html:addClass( 'infobox__section--noborder' ) end
	if data[ 'col' ] then content:addClass( 'infobox__grid--cols-' .. data[ 'col' ] ) end
	if data[ 'class' ] then html:addClass( data[ 'class' ] ) end
	local open = true;
	if data[ 'open' ] ~= nil then open = data[ 'open' ] end
	
	if (data[ 'collapsible' ] == true) then
		local frame =  mw.getCurrentFrame()
		html:wikitext(getDetailsHTML( {
			summary = {
				class = 'infobox__sectionHeader infobox__snippet',
				content = tostring(header)
			},
			details = {
				class = 'infobox__sectionContent',
				content = tostring(content),
				open = open
			}
		}, frame ))
	else
		html:node(header):node(content)
	end

	local item = tostring( html )

	if not noInsert then
		table.insert( self.entries, item )
	end

	return item
end

--- Return the HTML of the infobox link button component as string
---
--- @param data table {label, link, page}
--- @return string html
function methodtable.renderLinkButton( self, data )
	checkType( 'Module:Infobox.renderLinkButton', 1, self, 'table' )
	checkType( 'Module:Infobox.renderLinkButton', 2, data, 'table' )

	if data == nil or data[ 'label' ] == nil or (data[ 'link' ] == nil and data[ 'page' ] == nil) then return '' end

	--- Render multiple linkButton when link is a table
	if type( data[ 'link' ] ) == 'table' then
		local htmls = {}

		for i, url in ipairs( data[ 'link' ] ) do
			table.insert( htmls,
				self:renderLinkButton( {
					label = string.format( '%s %d', data[ 'label' ], i ),
					link = url
				} )
			)
		end

		return table.concat( htmls )
	end

	local html = mw.html.create( 'div' ):addClass( 'infobox__linkButton' )

	if data[ 'link' ] then
		html:wikitext( string.format( '[%s %s]', restoreUnderscore( data[ 'link' ] ), data[ 'label' ] ) )
	elseif data[ 'page' ] then
		html:wikitext( string.format( '[[%s|%s]]', data[ 'page' ], data[ 'label' ] ) )
	end

	return tostring( html )
end

--- Return the HTML of the infobox footer component as string
---
--- @param data table {content, button}
--- @return string html
function methodtable.renderFooter( self, data )
	checkType( 'Module:Infobox.renderFooter', 1, self, 'table' )
	checkType( 'Module:Infobox.renderFooter', 2, data, 'table' )

	if data == nil then return '' end

	-- Checks if an input is of type 'table' or 'string' and if it is not empty
	local function isNonEmpty( input )
		return (type( input ) == 'table' and next( input ) ~= nil) or (type( input ) == 'string' and #input > 0)
	end

	local hasContent = isNonEmpty( data[ 'content' ] )
	local hasButton = isNonEmpty( data[ 'button' ] ) and isNonEmpty( data[ 'button' ][ 'content' ] ) and
		isNonEmpty( data[ 'button' ][ 'label' ] )

	if not hasContent and not hasButton then return '' end

	local html = mw.html.create( 'div' ):addClass( 'infobox__footer' )

	if hasContent then
		local content = data[ 'content' ]
		if type( content ) == 'table' then content = table.concat( content ) end

		html:addClass( 'infobox__footer--has-content' )
		html:tag( 'div' )
			:addClass( 'infobox__section' )
			:wikitext( content )
	end

	if hasButton then
		html:addClass( 'infobox__footer--has-button' )
		local buttonData = data[ 'button' ]
		local button = html:tag( 'div' ):addClass( 'infobox__button' )
		local label = button:tag( 'div' ):addClass( 'infobox__buttonLabel' )

		if buttonData[ 'icon' ] ~= nil then
			label:wikitext( string.format( '[[File:%s|16px|link=]]%s', buttonData[ 'icon' ], buttonData[ 'label' ] ) )
		else
			label:wikitext( buttonData[ 'label' ] )
		end

		if buttonData[ 'type' ] == 'link' then
			button:tag( 'div' )
				:addClass( 'infobox__buttonLink' )
				:wikitext( buttonData[ 'content' ] )
		elseif buttonData[ 'type' ] == 'popup' then
			button:tag( 'div' )
				:addClass( 'infobox__buttonCard' )
				:wikitext( buttonData[ 'content' ] )
		end
	end

	local item = tostring( html )

	table.insert( self.entries, item )

	return item
end

--- Return the HTML of the infobox footer button component as string
---
--- @param data table {icon, label, type, content}
--- @return string html
function methodtable.renderFooterButton( self, data )
	checkType( 'Module:Infobox.renderFooterButton', 1, self, 'table' )
	checkType( 'Module:Infobox.renderFooterButton', 2, data, 'table' )

	if data == nil then return '' end

	return self:renderFooter( { button = data } )
end

--- Return the HTML of the infobox item component as string
---
--- @param data table {label, data, desc, class, tooltip, icon, row, spacebetween, colspan)
--- @param content string|number|nil optional
--- @return string html
function methodtable.renderItem( self, data, content )
	checkType( 'Module:Infobox.renderItem', 1, self, 'table' )
	checkTypeMulti( 'Module:Infobox.renderItem', 2, data, { 'table', 'string' } )
	checkTypeMulti( 'Module:Infobox.renderItem', 3, content, { 'string', 'number', 'nil' } )

	-- The arguments are not passed as a table
	-- Allows to call this as box:renderItem( 'Label', 'Data' )
	if content ~= nil then
		data = {
			label = data,
			data = content
		}
	end

	if data == nil or data[ 'data' ] == nil or data[ 'data' ] == '' then return '' end

	if self.config.removeEmpty == true and data[ 'data' ] == self.config.emptyString then
		return ''
	end

	local html = mw.html.create( 'div' ):addClass( 'infobox__item' )

	if data[ 'class' ] then html:addClass( data[ 'class' ] ) end
	if data[ 'tooltip' ] then html:attr( 'title', data[ 'tooltip' ] ) end
	if data[ 'row' ] == true then html:addClass( 'infobox__grid--row' ) end
	if data[ 'spacebetween' ] == true then html:addClass( 'infobox__grid--space-between' ) end
	if data[ 'colspan' ] then html:addClass( 'infobox__grid--col-span-' .. data[ 'colspan' ] ) end

	local textWrapper = html

	if data[ 'link' ] then
		html:addClass( 'infobox__itemButton' )
		html:tag( 'div' )
			:addClass( 'infobox__itemButtonLink' )
			:wikitext( string.format( '[%s]', data[ 'link' ] ) )
	elseif data[ 'page' ] then
		html:addClass( 'infobox__itemButton' )
		html:tag( 'div' )
			:addClass( 'infobox__itemButtonLink' )
			:wikitext( string.format( '[[%s]]', data[ 'link' ] ) )
	end

	if data[ 'icon' ] then
		html:addClass( 'infobox__item--hasIcon' )
		html:tag( 'div' )
			:addClass( 'infobox__icon' )
			:wikitext( string.format( '[[File:%s|16px|link=]]', data[ 'icon' ] ) )
		-- Create wrapper for text to align with icon
		textWrapper = html:tag( 'div' ):addClass( 'infobox__text' )
	end

	local dataOrder = { 'label', 'data', 'desc' }

	for _, key in ipairs( dataOrder ) do
		if data[ key ] then
			if type( data[ key ] ) == 'table' then
				data[ key ] = table.concat( data[ key ], ', ' )
			end

			textWrapper:tag( 'div' )
				:addClass( 'infobox__' .. key )
				:wikitext( data[ key ] )
		end
	end

	-- Add arrow indicator as affordnance
	if data[ 'link' ] or data[ 'page' ] then
		html:tag( 'div' ):addClass( 'infobox__itemButtonArrow citizen-ui-icon mw-ui-icon-wikimedia-collapse' )
	end

	return tostring( html )
end

--- Wrap the infobox HTML
---
--- @param innerHtml string inner html of the infobox
--- @param snippetText string text used in snippet in mobile view
--- @return string html infobox html with templatestyles
function methodtable.renderInfobox( self, innerHtml )
	checkType( 'Module:Infobox.renderInfobox', 1, self, 'table' )
	checkTypeMulti( 'Module:Infobox.renderInfobox', 2, innerHtml, { 'table', 'string', 'nil' } )

	innerHtml = innerHtml or self.entries
	if type( innerHtml ) == 'table' then
		innerHtml = table.concat( self.entries )
	end
	
	local function renderContent()
		local html = mw.html.create( 'div' )
			:addClass( 'infobox__content' )
			:wikitext( innerHtml )
		return tostring( html )
	end
	
	local function renderSnippet()
		local html = mw.html.create()

		html:tag( 'div' )
			:addClass( 'citizen-ui-icon mw-ui-icon-wikimedia-collapse' )
			:done()
			:tag( 'div' )
			:addClass( 'infobox__data' )
			:wikitext( self.config.title )
			:done()

		return tostring( html )
	end

	local frame =  mw.getCurrentFrame()
	-- searchaux files the infobox under CirrusSearch's auxiliary text, as a
	-- table-based infobox would be: still searchable, but at low weight and not
	-- quoted as the result snippet ahead of the article's opening prose.
	local rootClass = 'infobox floatright searchaux'

	local output
	if self.config.collapsible then
		output = getDetailsHTML( {
			details = {
				class = rootClass,
				content = renderContent()
			},
			summary = {
				class = 'infobox__snippet',
				content = renderSnippet()
			}
		}, frame )
	else
		output = mw.html.create( 'div' )
			:addClass( rootClass )
			:tag( 'div' )
				:addClass( 'infobox__content' )
				:wikitext( innerHtml )
			:done()
	end

	return frame:extensionTag {
		name = 'templatestyles', args = { src = 'Module:Infobox/styles.css' }
	} .. tostring(output) .. table.concat( self.categories )
end

--- Just an accessor for the class method
function methodtable.showDescIfDiff( s1, s2 )
	return Infobox.showDescIfDiff( s1, s2 )
end

--- Format text to show comparison as desc text if two strings are different
---
--- @param s1 string|nil base
--- @param s2 string|nil comparsion
--- @return string|nil html
function Infobox.showDescIfDiff( s1, s2 )
	if s1 == nil or s2 == nil or s1 == s2 then return s1 end
	return string.format( '%s <span class="infobox__desc">(%s)</span>', s1, s2 )
end

--- New Instance
---
--- @return table Infobox
function Infobox.new( self, config )
	local baseConfig = {
		-- Flag to discard empty rows
		removeEmpty = false,
		-- Optional string which is valued as empty
		emptyString = nil,
		-- Display a placeholder image if addImage does not find an image
		displayPlaceholder = true,
		-- Placeholder Image
		placeholderImage = 'Platzhalter.webp',
		-- Type mark: 'coaster' | 'ride' | 'slide' | 'park'. Draws a solid
		-- --t-type-* rule on the header's top edge. Nil outside that
		-- vocabulary: an absent mark is not a claim.
		typeMark = nil,
		-- Collapsible
		collapsible = false,
		-- Title name
		title = mw.title.getCurrentTitle().text,
	}

	for k, v in pairs( config or {} ) do
		baseConfig[ k ] = v
	end

	local instance = {
		categories = {},
		config = baseConfig,
		entries = {}
	}

	setmetatable( instance, metatable )

	return instance
end

--- Create an Infobox from args
---
--- @param frame table
--- @return string
function Infobox.fromArgs( frame )
	local instance = Infobox:new()
	local args = require( 'Module:Arguments' ).getArgs( frame )

	local sections = {
		{ content = {}, col = args[ 'col' ] or 2 }
	}

	local sectionMap = { default = 1 }

	local currentSection

	if args[ 'image' ] then
		instance:renderImage( args[ 'image' ] )
	end

	if args[ 'indicator' ] then
		instance:renderIndicator( {
			data = args[ 'indicator' ],
			class = args[ 'indicatorClass' ]
		} )
	end

	if args[ 'title' ] then
		instance:renderHeader( {
			title = args[ 'title' ],
			subtitle = args[ 'subtitle' ],
		} )
	end

	for i = 1, 50, 1 do
		if args[ 'section' .. i ] then
			currentSection = args[ 'section' .. i ]

			table.insert( sections, {
				title = currentSection,
				subtitle = args[ 'section-subtitle' .. i ],
				col = args[ 'section-col' .. i ] or args[ 'col' ] or 2,
				content = {}
			} )

			sectionMap[ currentSection ] = #sections
		end

		if args[ 'label' .. i ] and args[ 'content' .. i ] then
			table.insert( sections[ sectionMap[ (currentSection or 'default') ] ].content,
				instance:renderItem( args[ 'label' .. i ], args[ 'content' .. i ] ) )
		end
	end

	for _, section in ipairs( sections ) do
		instance:renderSection( {
			title = section.title,
			subtitle = section.subtitle,
			col = section.col,
			content = section.content,
		} )
	end

	return instance:renderInfobox( nil )
end

return Infobox
