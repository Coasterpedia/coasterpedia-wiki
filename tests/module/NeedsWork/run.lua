require( 'env' )
local M = dofile( '../NeedsWork.lua' )

local pass, fail = 0, 0
local function t( name, fn )
	local ok, err = pcall( fn )
	if ok then pass = pass + 1 else fail = fail + 1; print( 'FAIL ' .. name .. '\n  ' .. tostring( err ) ) end
end
local function has( s, needle ) return string.find( s, needle, 1, true ) ~= nil end

local TALK = { isTalkPage = true }
local ARTICLE = { isTalkPage = false }

local open = M._render( {
	reason = 'citation, Source', note = 'Uses a references group', user = 'ExampleBirch',
	revs = '450259-465427', by = 'ExampleAdmin', date = '2026-09-22'
}, TALK )

t( 'labels come from the shared vocabulary', function()
	assert( has( open, '<span class="t-chip">Citation formatting</span>' ), open )
	assert( has( open, '<span class="t-chip">No source or poor-quality source</span>' ) )
end )
t( 'an open note on a talk page files the parent and one subcategory per reason', function()
	assert( has( open, '[[Category:Articles needing work|2026-09-22]]' ) )
	assert( has( open, '[[Category:Articles needing work: Citation formatting|2026-09-22]]' ) )
	assert( has( open, '[[Category:Articles needing work: No source or poor-quality source|2026-09-22]]' ) )
end )
t( 'meta line links the patroller and the run', function()
	assert( has( open, '[[User:ExampleAdmin|ExampleAdmin]] · 22 September 2026' ) )
	assert( has( open, '[[Special:Diff/450259/465427|edits]]' ) )
end )
t( 'a new page links the page as created', function()
	local s = M._render( { reason = 'other', user = 'A', revs = '0-99', date = '2026-09-22' }, TALK )
	assert( has( s, '[[Special:PermanentLink/99|page]]' ), s )
end )
t( 'a done note files nothing and says who closed it', function()
	local s = M._render( { reason = 'wikitext', by = 'ExampleCedar', date = '2026-08-01', done = '2026-08-02', doneby = 'ExampleAdmin' }, TALK )
	assert( not has( s, '[[Category:' ) )
	assert( has( s, 'cp-needs-work--done' ) )
	assert( has( s, 'Done 2 August 2026 by [[User:ExampleAdmin|ExampleAdmin]]' ) )
end )
t( 'off a talk page it files nothing', function()
	local s = M._render( { reason = 'citation', date = '2026-09-22' }, ARTICLE )
	assert( not has( s, '[[Category:' ) )
end )
t( 'an unknown key reads as Other', function()
	local s = M._render( { reason = 'citatoin', date = '2026-09-22' }, TALK )
	assert( has( s, '[[Category:Articles needing work: Other|2026-09-22]]' ), s )
end )
t( 'a repeated reason files once', function()
	local s = M._render( { reason = 'citation, citation', date = '2026-09-22' }, TALK )
	local _, n = s:gsub( 'needing work: Citation formatting', '' )
	assert( n == 1, n )
end )
t( 'no vocabulary page falls back without an error', function()
	local real = mw.loadJsonData
	mw.loadJsonData = function() error( 'missing' ) end
	local s = M._render( { reason = 'citation', date = '2026-09-22' }, TALK )
	mw.loadJsonData = real
	assert( has( s, '[[Category:Articles needing work|2026-09-22]]' ), s )
end )

t( 'a fixed note is being reviewed: still listed, plus the review subcategory', function()
	local s = M._render( { reason = 'source', by = 'ExampleAdmin', date = '2026-09-23', fixed = '2026-09-24', fixedby = 'ExampleMaple' }, TALK )
	assert( has( s, '>Being reviewed<' ), s )
	assert( has( s, 'Fixed by [[User:ExampleMaple|ExampleMaple]] on 24 September 2026' ) )
	assert( has( s, '[[Category:Articles needing work|2026-09-23]]' ) )
	assert( has( s, '[[Category:Articles needing work: Being reviewed|2026-09-24]]' ) )
end )
t( 'done wins over fixed', function()
	local s = M._render( { reason = 'source', date = '2026-09-23', fixed = '2026-09-24', fixedby = 'M', done = '2026-09-25', doneby = 'ExampleAdmin' }, TALK )
	assert( not has( s, 'Being reviewed' ) )
	assert( not has( s, '[[Category:' ) )
end )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
