require( 'strict' )

--[[
Module:Share

A part of a whole in the words a reader would say: "a fifth", "nearly a
third", "more than half", "nine in ten". The design standard's Writing rule
says a share is written this way, with the figure beside it, rather than as a
bare percentage.

Used by Module:SiteYear and Module:YearHub.
]]

local p = {}

-- The fractions words() may name, as a reader would say them.
local FRACTIONS = {
	{ 1 / 2, 'half' }, { 1 / 3, 'a third' }, { 1 / 4, 'a quarter' },
	{ 1 / 5, 'a fifth' }, { 1 / 6, 'one in six' }, { 1 / 7, 'one in seven' },
	{ 1 / 8, 'one in eight' }, { 1 / 10, 'one in ten' }, { 2 / 5, 'two in five' },
	{ 2 / 3, 'two thirds' }, { 3 / 4, 'three quarters' }, { 4 / 5, 'four in five' },
	{ 9 / 10, 'nine in ten' },
}

local lang = mw.language.getContentLanguage()

--[[
part out of whole in words. Plain when within 5% of the nearest fraction,
otherwise "nearly" or "more than". nil when there is nothing to divide by or
nothing to count.
]]
function p.words( part, whole )
	if not whole or whole <= 0 or not part or part <= 0 then
		return nil
	end
	local r = part / whole
	if r >= 0.97 then
		return r >= 1 and 'all' or 'nearly all'
	end
	-- Below one in ten no fraction reads naturally: say "one in 40".
	if r < 0.094 then
		return 'one in ' .. lang:formatNum( math.floor( 1 / r + 0.5 ) )
	end
	local best
	for _, f in ipairs( FRACTIONS ) do
		if not best or math.abs( r - f[ 1 ] ) < math.abs( r - best[ 1 ] ) then
			best = f
		end
	end
	local off = ( r - best[ 1 ] ) / best[ 1 ]
	if math.abs( off ) <= 0.05 then
		return best[ 2 ]
	end
	return ( off > 0 and 'more than ' or 'nearly ' ) .. best[ 2 ]
end

return p
