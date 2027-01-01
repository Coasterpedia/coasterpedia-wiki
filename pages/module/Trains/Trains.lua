local p = {}

-- Trim a value and treat empty strings as nil (mirrors {{{param|}}} behaviour)
local function clean(v)
	if v == nil then return nil end
	v = mw.text.trim(tostring(v))
	if v == '' then return nil end
	return v
end

local ONES = {
	[0] = 'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine',
	'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
	'seventeen', 'eighteen', 'nineteen'
}
local TENS = {
	[2] = 'twenty', [3] = 'thirty', [4] = 'forty', [5] = 'fifty',
	[6] = 'sixty', [7] = 'seventy', [8] = 'eighty', [9] = 'ninety'
}

-- Spell out a whole number from 0 to 999. Anything else falls back to digits.
local function toWords(n)
	if n ~= math.floor(n) or n < 0 or n > 999 then
		return tostring(n)
	end
	if n < 20 then
		return ONES[n]
	end
	if n < 100 then
		local t, o = math.floor(n / 10), n % 10
		return TENS[t] .. (o > 0 and ('-' .. ONES[o]) or '')
	end
	local h, rest = math.floor(n / 100), n % 100
	return ONES[h] .. ' hundred' .. (rest > 0 and (' and ' .. toWords(rest)) or '')
end

-- Style rule: numerals under ten are spelled out, otherwise digits
local function fmt(n)
	if n == math.floor(n) and n >= 0 and n < 10 then
		return ONES[n]
	end
	return tostring(n)
end

-- Always spelled out, capitalised: for the start of a sentence
local function fmtStart(n)
	local w = toWords(n)
	return mw.ustring.upper(mw.ustring.sub(w, 1, 1)) .. mw.ustring.sub(w, 2)
end

-- "a single row" / "N rows"
local function describeRows(n)
	return n == 1 and 'a single row' or (fmt(n) .. ' rows')
end

-- "one car" / "six cars"
local function describeCars(n)
	return fmt(n) .. (n == 1 and ' [[car]]' or ' [[car]]s')
end

-- One Trains row per call, in articles only, so /doc examples and sandboxes
-- store nothing. Ordering comes from the template's #vardefineecho counter:
-- Lua state never crosses two #invokes.
-- For type=car, no/cars is the number of cars, so it lands in Vehicle_Count
-- and Cars_Per_Train stays empty.
local function store(frame, row)
	if mw.title.getCurrentTitle().namespace ~= 0 then
		return ''
	end
	-- callParserFunction refuses a call with no unnamed argument, so _table
	-- goes in as the text after the colon, as it would in wikitext.
	local args = { '_table=Trains' }
	for k, v in pairs(row) do
		args[k] = tostring(v)
	end
	return frame:callParserFunction('#cargo_store', args)
end

function p.main(frame)
	local args = frame:getParent().args

	local typ       = clean(args['type'])
	local nTrains   = tonumber(clean(args['no/trains']))
	local nCars     = tonumber(clean(args['no/cars']))
	local across    = tonumber(clean(args['across']))
	local rows      = tonumber(clean(args['rows']))
	local frontRows = tonumber(clean(args['front car rows']))
	local backRows  = tonumber(clean(args['back car rows']))

	-- Nothing supplied: show the placeholder note
	if not (typ or nTrains or nCars or across or rows) then
		return frame:expandTemplate{
			title = 'note',
			args = { 'This template describes the rolling stock for this coaster. Select it in the VisualEditor or add some values in the code editor to get started.' }
		}
	end

	typ = typ and mw.ustring.lower(typ) or ''

	-- VALIDATION
	local errors = {}

	if typ == 'train' and not nCars then
		table.insert(errors, 'When <code><nowiki>type=train</nowiki></code>, <code>no/cars</code> parameter must be set')
	end

	if typ == 'car' and (frontRows or backRows) then
		table.insert(errors, 'When <code><nowiki>type=car</nowiki></code>, <code>front car rows</code> and <code>back car rows</code> parameters must not be set')
	end

	if frontRows and backRows and nCars and nCars < 2 then
		table.insert(errors, 'When both <code>front car rows</code> and <code>back car rows</code> are set, <code>no/cars</code> must be at least two')
	end

	if #errors > 0 then
		local rendered = {}
		for _, msg in ipairs(errors) do
			table.insert(rendered, frame:expandTemplate{ title = 'error', args = { msg } })
		end
		return table.concat(rendered, ' ')
	end

	local out = {}

	-- FIRST HALF: trains / cars
	if typ == 'train' then
		if nTrains then
			-- Number opens the sentence, so it is always spelled out
			local trainPart = nTrains == 1 and 'Single [[train]]' or (fmtStart(nTrains) .. ' [[train]]s')
			local suffix = nTrains == 1 and '' or '&nbsp;per train'
			table.insert(out, string.format('%s with %s%s.', trainPart, describeCars(nCars), suffix))
		else
			table.insert(out, string.format('Each [[train]] has %s.', describeCars(nCars)))
		end
	elseif typ == 'car' then
		if nCars then
			if nCars == 1 then
				table.insert(out, 'Single [[car]].')
			else
				table.insert(out, fmtStart(nCars) .. ' [[car]]s.')
			end
		else
			table.insert(out, 'Single [[car]]s.')
		end
	end

	-- SECOND HALF: rider positions
	if across then
		local s = {}
		s[#s + 1] = (typ == 'train') and 'In each car, riders' or 'Riders'
		s[#s + 1] = ' are arranged '
		s[#s + 1] = (across == 1) and 'inline' or (fmt(across) .. ' across')

		if rows then
			s[#s + 1] = ' in ' .. describeRows(rows)
		end

		-- Exceptions for the front and/or back car
		local exceptions = {}
		if frontRows then
			table.insert(exceptions, 'the front car which has ' .. describeRows(frontRows))
		end
		if backRows then
			table.insert(exceptions, 'the back car which has ' .. describeRows(backRows))
		end
		if #exceptions > 0 then
			s[#s + 1] = ', except for ' .. table.concat(exceptions, ' and ')
		end

		-- Total riders per train/car
		if rows and (typ ~= 'train' or nCars) then
			local special = (frontRows and 1 or 0) + (backRows and 1 or 0)
			local total
			if typ == 'train' then
				total = (nCars - special) * across * rows
			else
				total = across * rows
			end
			total = total + (frontRows or 0) * across + (backRows or 0) * across
			s[#s + 1] = ', for a total of ' .. fmt(total) .. ' riders per ' .. (typ ~= '' and typ or 'vehicle')
		end

		s[#s + 1] = '.'
		table.insert(out, table.concat(s))
	end

	local function whole(n)
		return (n and n >= 0 and n == math.floor(n)) and n or nil
	end
	local vehicle = (typ == 'train' or typ == 'car') and typ or nil
	local stored = store(frame, {
		Ordering       = whole(tonumber(frame.args['Ordering'])),
		Vehicle        = vehicle,
		Vehicle_Count  = whole(vehicle == 'train' and nTrains or vehicle == 'car' and nCars or nil),
		Cars_Per_Train = whole(vehicle == 'train' and nCars or nil),
		Riders_Per_Row = whole(across),
		Rows_Per_Car   = whole(rows),
		Front_Car_Rows = whole(frontRows),
		Back_Car_Rows  = whole(backRows),
	})

	return table.concat(out, ' ') .. stored
end

return p
