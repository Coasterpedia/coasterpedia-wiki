require( 'strict' )

--- @module Segmented
--- Switchable panels for module output: the t-segmented primitive, reachable
--- from Lua (DR-005).
---
--- Emits every panel under its own label and no control at all. Gadget:Segmented
--- turns the labels into a tablist and hides all but one panel. Without the
--- gadget the panels stay stacked under their labels -- the same content read
--- in order, which is correct rather than broken.
---
--- The control is built in JS because the sanitiser strips <button>, and the
--- ids are minted there because module state never crosses two #invokes, so
--- Lua cannot number instances on a page.

local checkType = require( 'libraryUtil' ).checkType

local p = {}

--- Hidden tracking category. The gadget line gates on it through categories=,
--- so the script loads only on pages that have a switcher. Display text with
--- spaces: that is what Gadgets matches against.
p.CATEGORY = 'Pages with segmented tabs'

--- @class SegmentedTab
--- @field label string    Option text; the panel's heading without JS. Plain text.
--- @field content string  Panel wikitext.

--- @class SegmentedOptions
--- @field label? string        Names the set for assistive tech, e.g. "Record type".
--- @field headingLevel? number 2-6: where the labels sit in the outline without JS. Default 3.
--- @field class? string        Extra class on the root.
--- @field slot? boolean         Put the control in the nearest p.slot() before the root -- beside a heading -- rather than above the panels.

--- @param tabs SegmentedTab[]  The shape mw.ext.tabber.render takes, so a call site swaps one for the other.
--- @param opts? SegmentedOptions
--- @return string  '' when no tab has a label.
function p.render( tabs, opts )
	checkType( 'Module:Segmented.render', 1, tabs, 'table' )
	checkType( 'Module:Segmented.render', 2, opts, 'table', true )
	opts = opts or {}

	local level = math.floor( tonumber( opts.headingLevel ) or 3 )
	if level < 2 or level > 6 then
		level = 3
	end

	local root = mw.html.create( 'div' ):addClass( 'cp-segmented' )
	if opts.class and opts.class ~= '' then
		root:addClass( opts.class )
	end
	if opts.label and opts.label ~= '' then
		root:attr( 'data-label', opts.label )
	end
	if opts.slot then
		root:attr( 'data-slot', '1' )
	end

	local count = 0
	for _, tab in ipairs( tabs ) do
		if tab.label and tab.label ~= '' then
			count = count + 1
			local panel = root:tag( 'div' ):addClass( 'cp-segmented__panel' )
			-- role=heading rather than <hN>: a literal heading tag in module
			-- output joins the TOC, and these are not sections of the article.
			panel:tag( 'div' ):addClass( 'cp-segmented__label' )
				:attr( 'role', 'heading' )
				:attr( 'aria-level', tostring( level ) )
				:wikitext( tab.label )
			-- Content starting with a table or list only parses at line start.
			panel:newline():wikitext( tab.content or '' ):newline()
		end
	end
	if count == 0 then
		return ''
	end

	local out = mw.getCurrentFrame():extensionTag{
		name = 'templatestyles',
		args = { src = 'Module:Segmented/styles.css' },
	} .. tostring( root )
	-- One panel is not a choice; the gadget has nothing to do there.
	if count > 1 then
		out = out .. '[[Category:' .. p.CATEGORY .. ']]'
	end
	return out
end

--- An empty place for a switcher's control, for a caller that wants it beside
--- a heading. Goes before the render( tabs, { slot = true } ) output, within
--- the three elements preceding it. Stays empty without JS, and with one panel.
--- @return string
function p.slot()
	return '<div class="cp-segmented__slot"></div>'
end

return p
