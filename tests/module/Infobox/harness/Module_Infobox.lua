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

local function restoreUnderscore( s )
	return s:gsub( ' ', '%%5F' )
end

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

function methodtable.tableToCommaList( data )
	if type( data ) == 'table' then
		return table.concat( data, ', ' )
	else
		return data
	end
end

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

function methodtable.addUnitIfExists( s, unit )
	if s == nil then
		return
	end

	return s .. ' ' .. unit
end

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

function methodtable.renderImage( self, filename )
	checkType( 'Module:Infobox.renderImage', 1, self, 'table' )

	local hasPlaceholderImage = false

	if type( filename ) ~= 'string' and self.config.displayPlaceholder == true then
		hasPlaceholderImage = true
		filename = self.config.placeholderImage
		table.insert( self.categories,
			string.format( '[[Category:%s]]', 'Infoboxes using placeholder image' )
		)
	end

	if type( filename ) ~= 'string' then
		return ''
	end

	local parts = mw.text.split( filename, ':', true )
	if #parts > 1 then
		table.remove( parts, 1 )
		filename = table.concat( parts, ':' )
	end

	local html = mw.html.create( 'div' )
		:addClass( 'infobox__image' )
		:wikitext( string.format( '[[File:%s|400px]]', filename ) )

	if hasPlaceholderImage == true then
		local icon = mw.html.create( 'span' ):addClass( 'citizen-ui-icon mw-ui-icon-wikimedia-upload' )
		html:tag( 'div' ):addClass( 'infobox__image-upload' )
			:wikitext( string.format( '[[%s|%s]]', 'Coasterpedia:Image Wizard',
				tostring( icon ) .. 'Upload image') )
	end

	local item = tostring( html )

	table.insert( self.entries, item )

	return item
end

function methodtable.renderMap( self, data )
	checkType( 'Module:Infobox.renderMap', 1, self, 'table' )
	checkType( 'Module:Infobox.renderMap', 2, data, 'table' )

	if data == nil then return '' end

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

function methodtable.renderHeader( self, data )
	checkType( 'Module:Infobox.renderHeader', 1, self, 'table' )
	checkTypeMulti( 'Module:Infobox.renderHeader', 2, data, { 'table', 'string' } )

	if type( data ) == 'string' then
		data = { title = data }
	end

	if data == nil or data[ 'title' ] == nil then return '' end

	local html = mw.html.create( 'div' ):addClass( 'infobox__header' )

	if self.config.horizontal then
		if data[ 'image' ] then
			local filename = data[ 'image' ]
			local parts = mw.text.split( filename, ':', true )
			if #parts > 1 then
				table.remove( parts, 1 )
				filename = table.concat( parts, ':' )
			end
			html:tag( 'div' )
				:addClass( 'infobox__headerImage' )
				:wikitext( string.format( '[[File:%s|120px]]', filename ) )
		end

		local meta = html:tag( 'div' ):addClass( 'infobox__headerMeta' )
		meta:tag( 'div' ):addClass( 'infobox__title' ):wikitext( data[ 'title' ] )
		if data[ 'subtitle' ] then
			meta:tag( 'div' ):addClass( 'infobox__subtitle' ):wikitext( data[ 'subtitle' ] )
		end
		if data[ 'status' ] then
			local statusColor = data[ 'statusColor' ] or 'grey'
			meta:tag( 'div' )
				:addClass( 'infobox__status' )
				:addClass( 'infobox__status--' .. statusColor )
				:wikitext( data[ 'status' ] )
		end

	else
		if data[ 'badge' ] then
			html:tag( 'div' )
				:addClass( 'infobox__item infobox__badge' )
				:wikitext( data[ 'badge' ] )
		end

		local titleItem = mw.html.create( 'div' ):addClass( 'infobox__item' )

		titleItem:tag( 'div' )
			:addClass( 'infobox__title' )
			:wikitext( data[ 'title' ] )

		if data[ 'subtitle' ] then
			titleItem:tag( 'div' )
				:addClass( 'infobox__subtitle infobox__data' )
				:wikitext( data[ 'subtitle' ] )
		end

		if data[ 'status' ] then
			local statusColor = data[ 'statusColor' ] or 'grey'
			titleItem:tag( 'div' )
				:addClass( 'infobox__status' )
				:addClass( 'infobox__status--' .. statusColor )
				:wikitext( data[ 'status' ] )
		end

		html:node( titleItem )
	end

	local item = tostring( html )
	table.insert( self.entries, item )
	return item
end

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

function methodtable.renderStat( self, data )
	checkType( 'Module:Infobox.renderStat', 1, self, 'table' )
	checkType( 'Module:Infobox.renderStat', 2, data, 'table' )

	local value = data[ 'value' ]
	if value == nil or value == '' then return '' end
	value = tostring( value )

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

	local icon = data[ 'icon' ]
	if type( icon ) == 'string' and icon ~= '' then
		html:tag( 'div' )
			:addClass( 'infobox__stat__icon' )
			:wikitext( require( 'Module:Icon' )._icon( {
				filename = icon,
				size     = 17,
				colour   = highlight,
				alt      = data[ 'alt' ],
			} ) )
	end

	html:tag( 'div' )
		:addClass( 'infobox__stat__value' )
		:wikitext( value )

	local unit = data[ 'unit' ]
	if unit ~= nil and unit ~= '' then
		local unitTag = html:tag( 'div' ):addClass( 'infobox__stat__unit' )
		if highlight then
			unitTag:addClass( 'infobox__stat__unit--' .. highlight )
		end
		unitTag:wikitext( unit )
	end

	return tostring( html )
end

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
		header:tag( 'div' )
			:addClass( 'infobox__sectionTitle' )
			:wikitext( data[ 'title' ] )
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

function methodtable.renderLinkButton( self, data )
	checkType( 'Module:Infobox.renderLinkButton', 1, self, 'table' )
	checkType( 'Module:Infobox.renderLinkButton', 2, data, 'table' )

	if data == nil or data[ 'label' ] == nil or (data[ 'link' ] == nil and data[ 'page' ] == nil) then return '' end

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

function methodtable.renderFooter( self, data )
	checkType( 'Module:Infobox.renderFooter', 1, self, 'table' )
	checkType( 'Module:Infobox.renderFooter', 2, data, 'table' )

	if data == nil then return '' end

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

function methodtable.renderFooterButton( self, data )
	checkType( 'Module:Infobox.renderFooterButton', 1, self, 'table' )
	checkType( 'Module:Infobox.renderFooterButton', 2, data, 'table' )

	if data == nil then return '' end

	return self:renderFooter( { button = data } )
end

function methodtable.renderItem( self, data, content )
	checkType( 'Module:Infobox.renderItem', 1, self, 'table' )
	checkTypeMulti( 'Module:Infobox.renderItem', 2, data, { 'table', 'string' } )
	checkTypeMulti( 'Module:Infobox.renderItem', 3, content, { 'string', 'number', 'nil' } )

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

	if data[ 'link' ] or data[ 'page' ] then
		html:tag( 'div' ):addClass( 'infobox__itemButtonArrow citizen-ui-icon mw-ui-icon-wikimedia-collapse' )
	end

	return tostring( html )
end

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
	local rootClass = 'infobox floatright'
	if self.config.horizontal then
		rootClass = rootClass .. ' infobox--horizontal'
	end
	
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

function methodtable.showDescIfDiff( s1, s2 )
	return Infobox.showDescIfDiff( s1, s2 )
end

function Infobox.showDescIfDiff( s1, s2 )
	if s1 == nil or s2 == nil or s1 == s2 then return s1 end
	return string.format( '%s <span class="infobox__desc">(%s)</span>', s1, s2 )
end

function Infobox.new( self, config )
	local baseConfig = {
		removeEmpty = false,
		emptyString = nil,
		displayPlaceholder = true,
		placeholderImage = 'Platzhalter.webp',
		collapsible = false,
		title = mw.title.getCurrentTitle().text,
		horizontal = false,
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
