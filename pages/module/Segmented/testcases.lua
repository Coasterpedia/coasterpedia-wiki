-- Module:Segmented/testcases
-- ScribuntoUnit test suite for Module:Segmented.
-- Run: python3 tools/test_lua.py Segmented

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Segmented		= require("Module:Segmented")

local TWO = {
	{ label = 'Coasters', content = 'coaster grid' },
	{ label = 'Rides', content = 'ride grid' },
}

local function count(haystack, needle)
	local n, from = 0, 1
	while true do
		local i = haystack:find(needle, from, true)
		if not i then return n end
		n, from = n + 1, i + 1
	end
end

function suite:testEmptyRendersNothing()
	self:assertEquals('', Segmented.render({}))
	self:assertEquals('', Segmented.render({ { content = 'no label' } }))
end

function suite:testEveryPanelUnderItsLabel()
	local out = Segmented.render(TWO)
	self:assertEquals(2, count(out, 'class="cp-segmented__panel"'))
	self:assertStringContains('>Coasters</div>', out, true)
	self:assertStringContains('coaster grid', out, true)
	self:assertStringContains('ride grid', out, true)
end

function suite:testNoControlInMarkup()
	-- The tablist is the gadget's; the sanitiser would strip a <button> anyway.
	local out = Segmented.render(TWO)
	self:assertNotStringContains('role="tab', out, true)
	self:assertNotStringContains('<button', out, true)
end

function suite:testLabelsAreHeadingsAtRequestedLevel()
	self:assertStringContains('aria-level="3"', Segmented.render(TWO), true)
	self:assertStringContains('aria-level="4"', Segmented.render(TWO, { headingLevel = 4 }), true)
	self:assertStringContains('aria-level="3"', Segmented.render(TWO, { headingLevel = 9 }), true)
end

function suite:testCategoryOnlyWhenThereIsAChoice()
	self:assertStringContains('[[Category:Pages with segmented tabs]]', Segmented.render(TWO), true)
	local one = Segmented.render({ TWO[1] })
	self:assertStringContains('coaster grid', one, true)
	self:assertNotStringContains('Category:', one, true)
end

function suite:testSetLabelAndClass()
	local out = Segmented.render(TWO, { label = 'Record type', class = 'cp-country__switch' })
	self:assertStringContains('data-label="Record type"', out, true)
	self:assertStringContains('cp-country__switch', out, true)
end

function suite:testSlot()
	self:assertStringContains('data-slot="1"', Segmented.render(TWO, { slot = true }), true)
	self:assertNotStringContains('data-slot', Segmented.render(TWO), true)
	self:assertEquals('<div class="cp-segmented__slot"></div>', Segmented.slot())
end

function suite:testStylesheetIncluded()
	-- MediaWiki swaps the tag for a marker, so the name never shows in the output.
	-- Look at what was asked for.
	local asked
	local original = mw.getCurrentFrame
	mw.getCurrentFrame = function()
		return { extensionTag = function(_, tag) asked = tag; return '' end }
	end
	local ok, err = pcall(Segmented.render, TWO)
	mw.getCurrentFrame = original
	self:assertTrue(ok, err)
	self:assertEquals('templatestyles', asked.name)
	self:assertEquals('Module:Segmented/styles.css', asked.args.src)
end

return suite
