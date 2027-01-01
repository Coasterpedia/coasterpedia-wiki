-- Module:NeedsWork
--
-- Renders a {{Needs work}} note on a talk page and, while it is open, files
-- the talk page in the hidden category Articles needing work plus one hidden
-- subcategory per reason. The patrol tool writes these notes, Gadget:NeedsWork
-- shows them on the article, and "Mark done" adds |done= and |doneby=, which
-- takes the page out of the categories and leaves the note as a record. An
-- editor's "I've fixed it" adds |fixed= and |fixedby=: still open, but filed
-- under Being reviewed until a patroller marks it done or sends it back.
--
-- The reason vocabulary is MediaWiki:Gadget-patrol-reasons.json, the same page
-- the gadgets bundle, so a label can only ever be changed in one place.

local p = {}

local VOCAB_PAGE = 'MediaWiki:Gadget-patrol-reasons.json'
local FALLBACK = { category = 'Articles needing work', reviewing = 'Being reviewed', reasons = {} }

local function vocab()
	local ok, data = pcall( mw.loadJsonData, VOCAB_PAGE )
	if ok and type( data ) == 'table' and data.category then
		return data
	end
	return FALLBACK
end

local function trim( s )
	return mw.text.trim( s or '' )
end

-- "citation, Source" -> { 'citation', 'source' }
local function reasonKeys( value )
	local out = {}
	for _, piece in ipairs( mw.text.split( value or '', ',', true ) ) do
		local k = mw.ustring.lower( trim( piece ) )
		if k ~= '' then
			out[ #out + 1 ] = k
		end
	end
	return out
end

-- The label for a key; an unknown key reads as Other, so a typo still lands
-- in a category somebody looks at.
local function labelFor( data, key )
	local other = 'Other'
	for _, r in ipairs( data.reasons or {} ) do
		if r.key == key then
			return r.label
		end
		if r.key == 'other' then
			other = r.label
		end
	end
	return other
end

local function longDate( iso )
	iso = trim( iso )
	if iso:match( '^%d%d%d%d%-%d%d%-%d%d$' ) then
		return mw.getContentLanguage():formatDate( 'j F Y', iso )
	end
	return iso
end

local function userLink( name )
	name = trim( name )
	if name == '' then
		return nil
	end
	return '[[User:' .. name .. '|' .. name .. ']]'
end

-- "450259-465427" -> a link to the diff, or to the page as created ("0-…").
local function revsLink( revs, label )
	local from, to = trim( revs ):match( '^(%d+)%-(%d+)$' )
	if not from then
		return label
	end
	if from == '0' then
		return '[[Special:PermanentLink/' .. to .. '|' .. label .. ']]'
	end
	return '[[Special:Diff/' .. from .. '/' .. to .. '|' .. label .. ']]'
end

--- Render one note. `title` is the page it sits on (for the category rule).
function p._render( args, title )
	local data = vocab()
	local keys = reasonKeys( args.reason )
	local done = trim( args.done ) ~= ''
	local reviewing = not done and trim( args.fixed ) ~= ''
	local reviewLabel = data.reviewing or FALLBACK.reviewing
	local date = trim( args.date )

	local root = mw.html.create( 'div' ):addClass( 'cp-needs-work' )
	if done then
		root:addClass( 'cp-needs-work--done' )
	elseif reviewing then
		root:addClass( 'cp-needs-work--reviewing' )
	end

	local head = root:tag( 'div' ):addClass( 'cp-needs-work__head' )
	head:tag( 'span' ):addClass( 'cp-needs-work__title' )
		:wikitext( done and 'Needs work: done' or reviewing and reviewLabel or 'Needs work' )
	local labels = {}
	for _, k in ipairs( keys ) do
		local label = labelFor( data, k )
		labels[ #labels + 1 ] = label
		head:tag( 'span' ):addClass( 't-chip' ):wikitext( label )
	end

	local note = trim( args.note )
	if note ~= '' then
		root:tag( 'div' ):addClass( 'cp-needs-work__note' ):wikitext( note )
	end

	local meta = {}
	local by = userLink( args.by )
	if by then
		meta[ #meta + 1 ] = by
	end
	if date ~= '' then
		meta[ #meta + 1 ] = longDate( date )
	end
	local user = trim( args.user )
	if user ~= '' then
		meta[ #meta + 1 ] = 'from [[Special:Contributions/' .. user .. '|' .. user .. ']]\'s ' ..
			revsLink( args.revs, trim( args.revs ):match( '^0%-' ) and 'page' or 'edits' )
	end
	if #meta > 0 then
		root:tag( 'div' ):addClass( 'cp-needs-work__meta' ):wikitext( table.concat( meta, ' · ' ) )
	end

	if reviewing then
		local fixedBy = userLink( args.fixedby )
		root:tag( 'div' ):addClass( 'cp-needs-work__review' )
			:wikitext( 'Fixed' .. ( fixedBy and ( ' by ' .. fixedBy ) or '' ) .. ' on ' .. longDate( args.fixed ) ..
				'. A patroller will check it and mark it done.' )
	end

	if done then
		local doneBy = userLink( args.doneby )
		root:tag( 'div' ):addClass( 'cp-needs-work__done' )
			:wikitext( 'Done ' .. longDate( args.done ) .. ( doneBy and ( ' by ' .. doneBy ) or '' ) )
	end

	local out = tostring( root )

	-- Only an open note on a talk page files anything: the list is of articles,
	-- and a note copied onto a sandbox or a help page must not join it.
	if not done and title and title.isTalkPage then
		local cats = { '[[Category:' .. data.category .. '|' .. date .. ']]' }
		local seen = {}
		for _, label in ipairs( labels ) do
			if not seen[ label ] then
				seen[ label ] = true
				cats[ #cats + 1 ] = '[[Category:' .. data.category .. ': ' .. label .. '|' .. date .. ']]'
			end
		end
		if reviewing then
			cats[ #cats + 1 ] = '[[Category:' .. data.category .. ': ' .. reviewLabel .. '|' .. trim( args.fixed ) .. ']]'
		end
		out = out .. table.concat( cats )
	end
	return out
end

function p.main( frame )
	local args = frame:getParent().args
	local styles = frame:extensionTag( 'templatestyles', '', { src = 'Module:NeedsWork/styles.css' } )
	return styles .. p._render( args, mw.title.getCurrentTitle() )
end

return p
