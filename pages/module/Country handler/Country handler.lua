local p = {}
local getArgs = require('Module:Arguments').getArgs

function p.country(country)
	mw.logObject(country)
	if country == nil or country == '' then return nil
	elseif country == 'USA' then return 'the United States'
	elseif country == 'United States of America' then return 'the United States of America'
	elseif country == 'UAE' then return 'the United Arab Emirates'
	elseif country == 'UK' or country == 'United Kingdom' then return 'the United Kingdom'
	elseif country == 'Netherlands' or country == 'Philippines' or country == 'Czech Republic' or country == 'Dominican Republic' or country == 'Bahamas' then return string.format('the %s', country)
	else return country
	end
end

-- State values whose page has another title: [[Georgia]] is the country.
local STATE_PAGES = { Georgia = 'Georgia (state)' }

--- The title of a State value's page.
function p.statePage(state)
	return STATE_PAGES[state] or state
end

--- A State value linked to its page, showing the value.
function p.stateLink(state)
	local page = p.statePage(state)
	if page == state then return '[[' .. state .. ']]' end
	return '[[' .. page .. '|' .. state .. ']]'
end

function p.main(frame)
	local args = getArgs(frame)
	local country = args.country
	return p.country(country)
end

return p
