require( 'strict' )

local Resort = {}

local cargo      = mw.ext.cargo
local cargoUtils = require( 'Module:CargoUtils' )

local metatable = {}
local methodtable = {}

metatable.__index = methodtable

local CARGO_TABLE = 'Resorts'

--- The one page carrying the #cargo_declare. Rows are written from the wrapper
--- templates ({{Alton Towers Resort}} and the like), not from the article, so
--- the resort is named once -- in the template that defines it -- and no park
--- page ever spells it out. Nothing has to be kept in alignment because nothing
--- is repeated.
---
--- Every wrapper transcludes this page, and MediaWiki records that in
--- templatelinks, so Cargo's Recreate data re-parses the wrappers and their rows
--- survive a rebuild. That is what an explicit #cargo_attach would otherwise be
--- for. (verify on deploy)
local DECLARE_PAGE = 'Template:Resort side box'

--- One row per member park.
---
--- Park is a Page holding the bare, redirect-resolved title, so it resolves
--- straight against Amusement_Parks._pageName; the wrapper writes wikilinks with
--- arbitrary display text, so the target is parsed out before it is stored.
--- Display keeps that wrapper label ([[Disney's Animal Kingdom|Animal Kingdom]]),
--- which a query-rendered list would otherwise flatten back to the full title.
local CARGO_FIELDS = {
	{ field = 'Resort',   type = 'Wikitext string' },
	{ field = 'Park',     type = 'Page' },
	{ field = 'Display',  type = 'String' },
	{ field = 'Ordering', type = 'Integer' },
}

--- Splits a wrapper's parks_list into one entry per bullet, in wrapper order.
---
--- A line is a list marker and a wikilink, optionally piped. Anything the line
--- carries beyond the link stays with the display text, where it renders as it
--- does today; a line with no link at all keeps its text and stores no target.
---
--- @param parks string|nil  Raw parks_list wikitext.
--- @return table[]  { target = string|nil, display = string|nil }
local function parseParksList( parks )
	local entries = {}
	if parks == nil then return entries end

	for line in ( parks .. '\n' ):gmatch( '([^\n]*)\n' ) do
		local item = line:match( '^%s*[%*#:;]*%s*(.-)%s*$' )
		if item ~= '' then
			local target  = cargoUtils.extractLinkTarget( item )
			local display = cargoUtils.stripLink( item )
			if display == target or display == '' then display = nil end
			table.insert( entries, { target = target, display = display } )
		end
	end

	return entries
end

--- Renders parsed entries back to the bullet list the infobox expects, so the
--- queried path and the parks_list path hand renderInfobox the same thing.
---
--- @param rows table[]  Cargo rows, or parseParksList entries.
--- @return string
local function renderParksList( rows )
	local items = {}

	for _, row in ipairs( rows ) do
		local park    = row.Park or row.target
		local display = row.Display or row.display
		if display == '' then display = nil end

		if park ~= nil and park ~= '' then
			table.insert( items, display
				and ( '* [[' .. park .. '|' .. display .. ']]' )
				or  ( '* [[' .. park .. ']]' ) )
		elseif display ~= nil then
			table.insert( items, '* ' .. display )
		end
	end

	return table.concat( items, '\n' )
end

--- Every row the wrapper that names this page wrote, in wrapper order.
---
--- Two reads rather than a self-join: the first finds the wrapper page that
--- named this park, the second reads the rows it wrote. Grouping is by
--- _pageName, so sibling parks are found through the wrapper page itself and
--- never by comparing the resort's name as text.
---
--- findAllTitlesForPage covers the stored title going stale: after a move the
--- old title redirects to this page, so it is still in the set being matched.
---
--- @return table[]|nil  nil when this page is in no resort.
local function queryResort()
	local titles = cargoUtils.findAllTitlesForPage( mw.title.getCurrentTitle().text )

	local mine = cargo.query( CARGO_TABLE, '_pageName=Source', {
		where = 'Park IN (' .. cargoUtils.quoteList( titles ) .. ')',
		limit = 1,
	} )
	if #mine == 0 or mine[ 1 ].Source == nil then return nil end

	local rows = cargo.query( CARGO_TABLE, 'Resort,Park,Display,Ordering', {
		where   = '_pageName = "' .. cargoUtils.escapeSql( mine[ 1 ].Source ) .. '"',
		orderBy = 'Ordering',
		limit   = 50,
	} )

	return #rows > 0 and rows or nil
end

--- Writes one row per member park. Called from the wrapper's own page, which is
--- where the list is authored; an article transcluding the wrapper stores
--- nothing, or every resort would be recorded once per member park.
---
--- @param resortName string
--- @param entries table[]  parseParksList output.
function methodtable.storeParks( self, resortName, entries )
	local targets = {}
	for _, entry in ipairs( entries ) do
		if entry.target then table.insert( targets, entry.target ) end
	end

	-- One read for the whole list. Resolving at write time is what lets Park
	-- meet Amusement_Parks._pageName without a redirect hop on every query.
	local resolved = cargoUtils.resolvePageTitles( targets )

	-- Resolving can collapse two entries onto one park: a wrapper that lists a
	-- redirect beside its own target names the same page twice. The rendered
	-- list still shows both, because that comes from parks_list, but the table
	-- says a park is in a resort once.
	local seen, ordering = {}, 0

	for _, entry in ipairs( entries ) do
		local park = entry.target and ( resolved[ entry.target ] or entry.target ) or ''
		if park == '' or not seen[ park ] then
			if park ~= '' then seen[ park ] = true end
			ordering = ordering + 1
			cargo.store( CARGO_TABLE, {
				Resort   = resortName,
				Park     = park,
				Display  = entry.display or '',
				Ordering = ordering,
			} )
		end
	end
end

--- Creates the infobox
function methodtable.getInfobox( self )
	local title = mw.title.getCurrentTitle()

	-- The declaring page renders no box: Cargo's own output is the whole point
	-- of it, and it is what reports the table as declared but not yet created.
	if title.fullText == DECLARE_PAGE then
		return require( 'Module:Infobox/typed' ).declareTable(
			self.currentFrame, CARGO_TABLE, CARGO_FIELDS )
	end

	local infobox = require( 'Module:Infobox' ):new()
	local name  = self.frameArgs[ 'resort_name' ]
	local parks = self.frameArgs[ 'parks_list' ]

	if parks ~= nil and parks ~= '' then
		-- Only the wrapper's own page writes. An article transcluding it renders
		-- from these same args and stores nothing, so it never parses either.
		if title.namespace == 10 then
			local entries = parseParksList( parks )
			if #entries > 0 then self:storeParks( name or '', entries ) end
		end
	elseif title.namespace == 0 then
		-- No list given: the page is a member, and the rows say which.
		local rows = queryResort()
		if rows then
			name  = name or rows[ 1 ].Resort
			parks = renderParksList( rows )
		end
	end

	if name == nil or name == '' then name = 'unknown' end
	parks = parks or ''

	infobox:renderHeader( {
		title = 'Part of ' .. name
	} )

	infobox:renderSection( {
		content = {
			infobox:renderItem( {
				data = tostring(mw.html.create( 'div' ):addClass('hlist'):wikitext('\n' .. parks))
			} ),
		}
	} )

	return infobox:renderInfobox( )
end

--- Set the frame and load args
--- @param frame table
function methodtable.setFrame( self, frame )
	self.currentFrame = frame
	self.frameArgs = require( 'Module:Arguments' ).getArgs( frame )
end


--- New Instance
function Resort.new( self )
    local instance = {}

    setmetatable( instance, metatable )

    return instance
end

--- "Main" entry point for templates that saves the API Data and outputs the infobox
---
--- @param frame table Invocation frame
--- @return string
function Resort.main( frame )
	local instance = Resort:new()
	instance:setFrame( frame )
	return instance:getInfobox()
end

--- TemplateData for {{Resort side box}} and the wrappers that transclude it.
---
--- The box itself renders through Module:Infobox rather than the typed one, so
--- there is no param registry to serialise; the two params are declared here
--- instead. Registering them is enough -- templatedata() walks the registry and
--- writes no Cargo.
---
--- @param frame table Invocation frame
--- @return string
function Resort.templatedata( frame )
	local infobox = require( 'Module:Infobox/typed' ):new( {
		frame       = frame,
		description = 'A side box naming the resort a park belongs to, and its sibling parks.',
	} )
	infobox:storeField( {
		param       = 'resort_name',
		label       = 'Resort name',
		cargoField  = 'Resort',
		suggested   = true,
		description = 'Name of the resort, without a wikilink. Set it on the wrapper'
			.. ' template only. A park article takes it from there.',
		example     = 'Alton Towers Resort',
	} )
	infobox:storeField( {
		param       = 'parks_list',
		label       = 'Parks list',
		cargoField  = 'Park',
		suggested   = true,
		description = 'Bullet list of the member parks, one wikilink per line. Set it on'
			.. ' the wrapper template only.',
		example     = '* [[Alton Towers]]',
	} )
	return frame:extensionTag( { name = 'templatedata',
		content = infobox:templatedata() } )
end

Resort._parseParksList = parseParksList
Resort._renderParksList = renderParksList

return Resort
