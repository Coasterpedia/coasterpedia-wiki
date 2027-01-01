local mArguments --initialize lazily
local p = {}


-- Returns a table containing the numbers of the arguments that exist
-- for the specified prefix. For example, if the prefix was 'data', and
-- 'data1', 'data2', and 'data5' exist, it would return {1, 2, 5}.
local function getArgNums(prefix, args)
	local nums = {}
	for k, v in pairs(args) do
		local num = tostring(k):match('^' .. prefix .. '([1-9]%d*)$')
		if num then table.insert(nums, tonumber(num)) end
	end
	table.sort(nums)
	return nums
end


--Implements {{Navpills}} from the frame
function p.navpills( frame )
	mArguments = require( 'Module:Arguments' )
	return p._navpills( mArguments.getArgs( frame ) )
end

function p._navpills( args )
	if not args then
		return 'Missing arguments'
	end

	local html = mw.html.create( 'div' ):addClass( 'template-navpills' ):attr( 'role', 'navigation' )

	for i, _ in ipairs( getArgNums( 'page', args ) ) do
		if not args[ 'page' .. i ] then return end
		local num = tostring( i )
		local navpill = mw.html.create('div'):addClass('template-navpill')

		if args[ 'image' .. i ] then
			navpill:tag('div'):addClass('template-navpill-background')
				:wikitext( string.format( '[[File:%s|x48px|link=]]', args[ 'image' .. num ] ) )
		end

		navpill:wikitext( string.format( '[[%s|%s]]', args[ 'page' .. num ], args[ 'text' .. num ] or args[ 'page' .. num ] ) )
		html:node(navpill)
	end

	return mw.getCurrentFrame():extensionTag{
		name = 'templatestyles', args = { src = 'Module:Navpills/styles.css' }
	} .. tostring( html )
end

--- A row of links between sibling pages, with the page you are on marked:
--- Common.css's t-pagenav, as the ranking switchers, the rankings portal and
--- Year in review draw it. For a set of pages that each carry the row -- the
--- About, Guide and Browser boxes. Not for a menu of choices with no current
--- page, such as the Article Creator: that keeps the cards above.
---
--- {{#invoke:Navpills|pagenav|page1=…|text1=…|page2=…|…|label=…}}. The label
--- is optional.
function p.pagenav( frame )
	mArguments = require( 'Module:Arguments' )
	return p._pagenav( mArguments.getArgs( frame ) )
end

function p._pagenav( args )
	local here = mw.title.getCurrentTitle().prefixedText
	local root = mw.html.create( 'div' )
		:addClass( 't-pagenav cp-pagenav-box' )
		:attr( 'role', 'navigation' )
	if args.label then
		root:attr( 'aria-label', args.label )
		root:tag( 'span' ):addClass( 't-pagenav__label' ):wikitext( args.label )
	end
	local list = root:tag( 'span' ):addClass( 't-pagenav__list' )

	for _, i in ipairs( getArgNums( 'page', args ) ) do
		local page = args[ 'page' .. i ]
		local text = args[ 'text' .. i ] or page
		local title = mw.title.new( page )
		if title and title.prefixedText == here then
			-- The Sanitizer strips aria-current, so the hidden words are what a
			-- screen reader actually hears.
			list:tag( 'span' )
				:addClass( 't-pagenav__opt t-pagenav__opt--current' )
				:attr( 'aria-current', 'page' )
				:wikitext( text )
				:tag( 'span' ):addClass( 't-visually-hidden' ):wikitext( ' (current page)' )
		else
			list:tag( 'span' ):addClass( 't-pagenav__opt' )
				:wikitext( string.format( '[[%s|%s]]', page, text ) )
		end
	end

	return mw.getCurrentFrame():extensionTag{
		name = 'templatestyles', args = { src = 'Module:Navpills/styles.css' }
	} .. tostring( root )
end

return p
