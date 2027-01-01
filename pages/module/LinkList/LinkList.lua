local p = {}

-- Core, frame-free so it's testable in the offline harness.
local function renderLinks(input, delimiter)
	input = input or ''
	delimiter = delimiter or '#'
	local links = {}
	for _, item in ipairs(mw.text.split(input, delimiter, true)) do
		local title = mw.text.trim(item)
		if title ~= '' then
			links[#links + 1] = '[[' .. title .. ']]'
		end
	end
	return table.concat(links, ', ')
end

--- Render a delimited list of page titles as individual wikilinks.
-- Displays a Cargo "List of Page" field as real [[links]] so the targets
-- register in "What links here" (redirect-safety), without Page Forms.
function p.linkList(frame)
	return renderLinks(frame.args.input, frame.args.delimiter)
end

return p
