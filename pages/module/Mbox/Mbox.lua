require( 'strict' )

--- @module Mbox
--- The box behind page notices: a title, an optional body that opens in place
--- as a <details>, a type colour and an optional icon. Templates call main()
--- through #invoke; modules call render().
---
--- Ported from Module:Mbox on the Star Citizen Wiki, 2027-01-01.
--- Copyright (c) 2026 StarCitizen.tools, MIT licence:
--- https://github.com/StarCitizenTools/wiki-tools/blob/main/LICENSE

local libraryUtil = require( 'libraryUtil' )
local checkType = libraryUtil.checkType
local checkTypeForNamedArg = libraryUtil.checkTypeForNamedArg
local details = require( 'Module:Details' )
local icon = require( 'Module:Icon' )

local p = {}

local TYPES = { notice = true, warning = true, error = true }

--- @class MboxProps
--- @field title string         Headline wikitext.
--- @field text? string         Body wikitext. With it the box is a <details>; without, a plain box.
--- @field type? string         'notice' (default), 'warning' or 'error'; anything else is 'notice'.
--- @field icon? string         File name, without the File: prefix.
--- @field iconMask? boolean    Paint the icon in the type colour (default). false shows the file as it is.
--- @field placeholder? boolean Dashed box standing in for an empty section.
--- @field open? boolean        Body starts open. Defaults to false.
--- @field class? string        Extra classes on the root.

local function isNonEmptyString( value )
	return type( value ) == 'string' and value ~= ''
end

local function rootClass( props )
	-- TextExtracts drops divs but keeps <details>, so without noexcerpt the
	-- notice would become the page's preview and meta description.
	local classes = { 't-mbox', 't-mbox--' .. props.type, 'navigation-not-searchable', 'noexcerpt' }
	if props.placeholder then
		classes[ #classes + 1 ] = 't-mbox--placeholder'
	end
	if isNonEmptyString( props.class ) then
		classes[ #classes + 1 ] = props.class
	end
	return table.concat( classes, ' ' )
end

--- Icon, title and, when the box opens, the chevron.
local function headerContent( props, opens )
	local parts = {}
	if isNonEmptyString( props.icon ) then
		local mask = props.iconMask ~= false
		parts[ #parts + 1 ] = icon.render( {
			icon = props.icon,
			mask = mask,
			-- A [[File:]] size has to be in px.
			size = mask and '1em' or '16px',
			class = 't-mbox__icon'
		} )
	end
	-- <summary> takes only phrasing content.
	parts[ #parts + 1 ] = tostring( mw.html.create( opens and 'span' or 'div' )
		:addClass( 't-mbox__title' )
		:wikitext( props.title ) )
	if opens then
		-- Citizen's own collapse icon, as in Module:CollapsibleCard.
		parts[ #parts + 1 ] = tostring( mw.html.create( 'span' )
			:addClass( 'citizen-ui-icon mw-ui-icon-wikimedia-collapse t-mbox__indicator' ) )
	end
	return table.concat( parts )
end

local function renderStatic( props )
	local root = mw.html.create( 'div' ):addClass( rootClass( props ) )
	if not props.placeholder then
		root:attr( 'role', 'note' )
	end
	root:tag( 'div' ):addClass( 't-mbox__header' ):wikitext( headerContent( props, false ) )
	return tostring( root )
end

local function renderDisclosure( props )
	-- The newlines let a body that starts with a list or table parse as one.
	local body = mw.html.create( 'div' ):addClass( 't-mbox__text' ):newline():wikitext( props.text ):newline()
	return details.getWikitext( {
		details = { content = tostring( body ), class = rootClass( props ), open = props.open },
		summary = { content = headerContent( props, true ), class = 't-mbox__header' }
	} )
end

--- @param props MboxProps
--- @return string
function p.render( props )
	checkType( 'Module:Mbox.render', 1, props, 'table' )
	checkTypeForNamedArg( 'Module:Mbox.render', 'title', props.title, 'string' )

	local resolved = {
		title = props.title,
		text = isNonEmptyString( props.text ) and props.text or nil,
		type = TYPES[ props.type ] and props.type or 'notice',
		icon = props.icon,
		iconMask = props.iconMask,
		placeholder = props.placeholder == true,
		open = props.open == true,
		class = props.class
	}

	local frame = mw.getCurrentFrame()
	local styles = frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:Mbox/styles.css' } }
	if isNonEmptyString( resolved.icon ) then
		styles = styles .. frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:Icon/styles.css' } }
	end
	return styles .. ( resolved.text and renderDisclosure( resolved ) or renderStatic( resolved ) )
end

--- {{#invoke:Mbox|main|title=|text=|type=|icon=|open=}}. Reads only the
--- #invoke's own arguments, so a template's parameters never reach the box.
function p.main( frame )
	local args = require( 'Module:Arguments' ).getArgs( frame, { frameOnly = true } )
	local yesno = require( 'Module:Yesno' )
	local title = args.title or args[ 1 ]
	if not title then
		return require( 'Module:Error' ).error{ message = 'Error: this notice has no title.' }
	end
	return p.render( {
		title = title,
		text = args.text or args[ 2 ],
		type = args.type,
		icon = args.icon,
		iconMask = yesno( args.iconmask, true ),
		placeholder = yesno( args.placeholder, false ),
		open = yesno( args.open, false ),
		class = args.class
	} )
end

p.mbox = p.main

return p
