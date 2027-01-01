-- <nowiki>
require( 'strict' )

--- @module Documentation
--- The header at the top of a module's or template's documentation, then one
--- folded box with the technical details. {{Documentation}} calls doc().
---
--- The header is adapted from Module:Documentation on the Star Citizen Wiki.
--- Copyright (c) 2026 StarCitizen.tools, MIT licence:
--- https://github.com/StarCitizenTools/wiki-tools/blob/main/LICENSE

local button = require( 'Module:Button' )
local icon = require( 'Module:Icon' )
local yesno = require( 'Module:Yesno' )

local p = {}

local NS_TEMPLATE = 10
local NS_MODULE = 828

-- {{Documentation|<param>=true}}: where a page came from.
local ORIGINS = {
	{
		param = 'fromWikipedia',
		url = 'https://en.wikipedia.org/wiki/',
		fact = 'from Wikipedia',
		source = 'Imported from [%s %s] on Wikipedia, which has the full documentation.',
		category = '%s imported from Wikipedia'
	},
	{
		param = 'fromStarCitizen',
		url = 'https://starcitizen.tools/',
		fact = 'from the Star Citizen Wiki',
		source = 'Imported from [%s %s] on the Star Citizen Wiki. Either copy may have changed since.',
		category = '%s imported from the Star Citizen Wiki'
	}
}

--- @param label string
--- @param iconFile string
--- @param link string
--- @return string
local function action( label, iconFile, link )
	return button.render{ label = label, icon = iconFile, link = link, weight = 'quiet' }
end

--- @param heading string
--- @param subtitle string wikitext
--- @param actions string[]
--- @return string
local function header( heading, subtitle, actions )
	local root = mw.html.create( 'div' ):addClass( 'documentation-header' )
	root:tag( 'span' )
		:addClass( 'documentation-header__icon' )
		:wikitext( icon.render{ icon = 'WikimediaUI-Article-ltr.svg', mask = true, size = '1.25rem' } )
	local text = root:tag( 'div' ):addClass( 'documentation-header__text' )
	-- Not a real heading: Parsoid ends its section at the wrapper.
	text:tag( 'div' )
		:addClass( 'documentation-header__title' )
		:attr( 'role', 'heading' )
		:attr( 'aria-level', '2' )
		:wikitext( heading )
	text:tag( 'div' ):addClass( 'documentation-header__subtitle' ):wikitext( subtitle )
	if #actions > 0 then
		root:tag( 'div' ):addClass( 'documentation-header__actions' ):wikitext( table.concat( actions ) )
	end
	return tostring( root )
end

--- Where the page came from, for the Source row of the technical details.
--- @param args table
--- @param page string the documented page
--- @return table[] { fact, text }
local function sources( args, page )
	local list = {}
	for _, origin in ipairs( ORIGINS ) do
		if yesno( args[ origin.param ] ) then
			table.insert( list, {
				fact = origin.fact,
				text = string.format( origin.source, origin.url .. mw.uri.encode( page, 'WIKI' ), page )
			} )
		end
	end
	return list
end

--- An error in Module:DependencyList, or anything it requires, prints in place
--- of the box. Without the pcall it would take every documentation page down.
local function technicalDetails( args, page )
	local ok, result = pcall( function()
		return require( 'Module:DependencyList' )._main( nil, args.category, args.isUsed, sources( args, page ) )
	end )
	return ok and result or '<strong class="error">' .. mw.text.nowiki( tostring( result ) ) .. '</strong>'
end

--- {{#invoke:Documentation|doc}}, from Template:Documentation.
function p.doc( frame )
	local title = mw.title.getCurrentTitle()
	local args = frame:getParent().args
	local isModule = title.namespace == NS_MODULE
	local kind = isModule and 'Module' or 'Template'
	local page = args[ 1 ]
	if not page or page == '' then
		page = title.fullText:gsub( '/[Dd]oc$', '' )
	end

	local out = {
		frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:Documentation/styles.css' } },
		frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:Icon/styles.css' } }
	}
	local function add( wikitext )
		out[ #out + 1 ] = wikitext
	end

	-- On the /doc page itself.
	if title.subpageText == 'doc' then
		add( header( kind .. ' documentation', 'Shown on [[' .. page .. ']]', {} ) )
		if isModule or title.namespace == NS_TEMPLATE then
			add( string.format( '[[Category:%s documentation|%s]]', kind, title.baseText ) )
		end
		return table.concat( out )
	end

	local doc = page .. '/doc'
	add( header( kind .. ' documentation', 'From [[' .. doc .. ']]', {
		action( 'Edit', 'CdxIconEdit.svg', 'Special:EditPage/' .. doc ),
		action( 'History', 'CdxIconHistory.svg', 'Special:PageHistory/' .. doc ),
		action( 'Purge', 'CdxIconReload.svg', 'Special:Purge/' .. title.fullText )
	} ) )

	if isModule and title.subpageText == 'testcases' then
		add( '<p>These are the test cases for [[Module:' .. title.baseText .. ']].</p>' )
	end

	-- {{No documentation}} sets DependencyList=No, because it adds its own.
	if yesno( args.DependencyList ) ~= false then
		add( technicalDetails( args, page ) )
	end

	for _, origin in ipairs( ORIGINS ) do
		if yesno( args[ origin.param ] ) then
			add( '[[Category:' .. string.format( origin.category, kind .. 's' ) .. ']]' )
		end
	end

	if isModule then
		local testcases = title.baseText .. '/testcases'
		local testcasesTitle = mw.title.new( 'Module:' .. testcases )
		if testcasesTitle and testcasesTitle.exists then
			add( frame:preprocess( '{{#invoke:' .. testcases .. '|run}}' ) )
		end
	end

	return table.concat( out )
end

return p
-- </nowiki>
