--[[
    Module:FuzzyDate — reads a date as editors write it, including the uncertain
    ones: "1989 or earlier", "1997-98", "1990s", "c. 1950", "April–August 2000".

    parse() answers with EDTF (ISO 8601-2) plus the earliest and latest day the
    date can be, which the infobox stores beside its Date column
    (migration/rebuild-2026-10.md A9). The Date column itself only ever gets an
    exact date: handed anything else, Cargo stores nothing or invents a day
    (`c1964` became 1964-09-14).

    Conventions the notation doesn't settle, fixed here:
      - early / mid / late a decade = years 0–3 / 4–6 / 7–9.
      - "c." keeps the stated date's own bounds; the ~ carries the doubt.
      - early / mid / late (or end of) a year = Jan–Apr / May–Aug / Sep–Dec,
        EDTF's quadrimesters (37–39).
      - A season keeps its year's bounds (hemispheres disagree on the months).
      - "201?" is the 2010s and "20??" the 2000s–2090s (EDTF's X digits).
      - "YYYY-YY" and "YYYY/Y" are ranges. No infobox uses ISO months.
      - "before", "earlier than", "<" exclude the date; "by", "or earlier",
        "≤" include it. Likewise for later.

    The Manual of Style spells a relative date "X or earlier" / "X or later" and
    bans ≤ and ≥. Every other wording is still read, so no data is lost, but
    parse() returns advice with the standard spelling for the infobox to raise.
]]

require('strict')

local checkType = require('libraryUtil').checkType

local FuzzyDate = {}

local MONTHS = {
	january = 1, jan = 1, february = 2, feb = 2, march = 3, mar = 3,
	april = 4, apr = 4, may = 5, june = 6, jun = 6, july = 7, jul = 7,
	august = 8, aug = 8, september = 9, sep = 9, sept = 9,
	october = 10, oct = 10, november = 11, nov = 11, december = 12, dec = 12,
}
local MONTH_NAMES = {
	'January', 'February', 'March', 'April', 'May', 'June', 'July',
	'August', 'September', 'October', 'November', 'December',
}
-- EDTF Level 1 seasons.
local SEASONS = { spring = 21, summer = 22, autumn = 23, fall = 23, winter = 24 }
local PARTS = { early = { 0, 3 }, mid = { 4, 6 }, late = { 7, 9 } }
-- Thirds of a year: EDTF quadrimester code, first and last month.
local YEAR_PARTS = {
	early = { 37, 1, 4 }, mid = { 38, 5, 8 }, late = { 39, 9, 12 }, ['end'] = { 39, 9, 12 },
}

local NO_DATE = {
	['unknown'] = true, ['?'] = true, ['??'] = true, ['n/a'] = true,
	['tba'] = true, ['tbc'] = true, ['tbd'] = true, ['none'] = true, ['-'] = true,
}

FuzzyDate.PRESENT = '"Present" isn\'t a date. Leave the field empty until there is one.'

FuzzyDate.UNREADABLE = 'This can\'t be read as a date, so it was left out of the page\'s data. '
	.. 'Write it like "4 May 1996", "May 1996", "1996", "1996 or earlier", '
	.. '"1996 or later", "1990s", "c. 1996" or "1996–1998".'

local function isLeap(y)
	return (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
end

local function daysIn(y, m)
	if m == 2 then return isLeap(y) and 29 or 28 end
	if m == 4 or m == 6 or m == 9 or m == 11 then return 30 end
	return 31
end

local function iso(d)
	return string.format('%04d-%02d-%02d', d[1], d[2], d[3])
end

local function dayBefore(d)
	local y, m, day = d[1], d[2], d[3] - 1
	if day < 1 then
		m = m - 1
		if m < 1 then y, m = y - 1, 12 end
		day = daysIn(y, m)
	end
	return { y, m, day }
end

local function dayAfter(d)
	local y, m, day = d[1], d[2], d[3] + 1
	if day > daysIn(y, m) then
		day, m = 1, m + 1
		if m > 12 then y, m = y + 1, 1 end
	end
	return { y, m, day }
end

local function validYear(y)
	return y ~= nil and y >= 1000 and y <= 2999
end

-- A point is one date at some precision: year, month, day, decade, part (of a
-- decade) or season. lo/hi are its first and last day; loEdtf/hiEdtf are what
-- it contributes as the near or far end of a set.
local function yearPoint(y)
	local e = string.format('%04d', y)
	return { prec = 'year', lo = { y, 1, 1 }, hi = { y, 12, 31 },
		edtf = e, loEdtf = e, hiEdtf = e, cargo = e, display = e }
end

local function monthPoint(y, m)
	local e = string.format('%04d-%02d', y, m)
	return { prec = 'month', lo = { y, m, 1 }, hi = { y, m, daysIn(y, m) },
		edtf = e, loEdtf = e, hiEdtf = e, cargo = MONTH_NAMES[m] .. ' ' .. y,
		display = MONTH_NAMES[m] .. ' ' .. y }
end

local function dayPoint(y, m, d)
	if d < 1 or d > daysIn(y, m) then return nil end
	local e = iso({ y, m, d })
	return { prec = 'day', lo = { y, m, d }, hi = { y, m, d },
		edtf = e, loEdtf = e, hiEdtf = e, cargo = e,
		display = d .. ' ' .. MONTH_NAMES[m] .. ' ' .. y }
end

local function decadePoint(stem)
	local e = stem .. 'X'
	local y = tonumber(stem) * 10
	return { prec = 'decade', lo = { y, 1, 1 }, hi = { y + 9, 12, 31 },
		edtf = e, loEdtf = e, hiEdtf = e, display = y .. 's' }
end

local function partPoint(part, stem)
	local base = tonumber(stem) * 10
	local a, b = base + PARTS[part][1], base + PARTS[part][2]
	return { prec = 'part', lo = { a, 1, 1 }, hi = { b, 12, 31 },
		edtf = string.format('[%04d..%04d]', a, b),
		loEdtf = string.format('%04d', a), hiEdtf = string.format('%04d', b),
		display = part .. ' ' .. base .. 's' }
end

local function yearPartPoint(part, y)
	local q = YEAR_PARTS[part]
	local e = string.format('%04d-%02d', y, q[1])
	return { prec = 'season', lo = { y, q[2], 1 }, hi = { y, q[3], daysIn(y, q[3]) },
		edtf = e, loEdtf = e, hiEdtf = e,
		display = part:sub(1, 1):upper() .. part:sub(2) .. ' ' .. y }
end

local function seasonPoint(season, y)
	local e = string.format('%04d-%02d', y, SEASONS[season])
	return { prec = 'season', lo = { y, 1, 1 }, hi = { y, 12, 31 },
		edtf = e, loEdtf = e, hiEdtf = e,
		display = season:sub(1, 1):upper() .. season:sub(2) .. ' ' .. y }
end

--- One date, exact or a span the notation names. nil if it isn't one.
local function parsePoint(s)
	local y = tonumber(s:match('^(%d%d%d%d)$'))
	if y then return validYear(y) and yearPoint(y) or nil end

	local iy, im, id = s:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
	if iy then
		iy, im, id = tonumber(iy), tonumber(im), tonumber(id)
		if validYear(iy) and im >= 1 and im <= 12 then return dayPoint(iy, im, id) end
		return nil
	end

	-- 4 May 1996, 4th May, 1996
	local d, mn, dy = s:match('^(%d%d?)%a*%s+(%a+)%.?,?%s+(%d%d%d%d)$')
	if not d then
		-- May 4, 1996
		mn, d, dy = s:match('^(%a+)%.?%s+(%d%d?)%a*,?%s+(%d%d%d%d)$')
	end
	if d and MONTHS[mn] and validYear(tonumber(dy)) then
		return dayPoint(tonumber(dy), MONTHS[mn], tonumber(d))
	end

	local word, wy = s:match('^(%a+)%.?,?%s+(%d%d%d%d)$')
	if word and validYear(tonumber(wy)) then
		if MONTHS[word] then return monthPoint(tonumber(wy), MONTHS[word]) end
		if SEASONS[word] then return seasonPoint(word, tonumber(wy)) end
	end

	local stem = s:match("^(%d%d%d)0'?s$") or s:match("^the (%d%d%d)0'?s$")
	if stem and validYear(tonumber(stem) * 10) then return decadePoint(stem) end

	local part, pstem = s:match("^(%a+)[%s%-]+(%d%d%d)0'?s$")
	if part and PARTS[part] and validYear(tonumber(pstem) * 10) then
		return partPoint(part, pstem)
	end

	local ypart, py = s:match('^(%a+)[%s%-]+o?f? ?(%d%d%d%d)$')
	if ypart and YEAR_PARTS[ypart] and validYear(tonumber(py)) then
		return yearPartPoint(ypart, tonumber(py))
	end

	local dstem = s:match('^(%d%d%d)%?$')
	if dstem and validYear(tonumber(dstem) * 10) then return decadePoint(dstem) end
	local cstem = s:match('^(%d%d)%?%?$')
	if cstem and validYear(tonumber(cstem) * 100) then
		local y = tonumber(cstem) * 100
		local e = cstem .. 'XX'
		return { prec = 'decade', lo = { y, 1, 1 }, hi = { y + 99, 12, 31 },
			edtf = e, loEdtf = e, hiEdtf = e, display = cstem .. '??' }
	end
	return nil
end

--- "April–August 2000": the bare month borrows the year from the far end.
local function parseRangeStart(a, b)
	local p = parsePoint(a)
	if p then return p end
	if MONTHS[a] and b.prec == 'month' then return monthPoint(b.lo[1], MONTHS[a]) end
	return nil
end

--- "1997-98", "2000/1": the far end's missing digits come from the near end.
local function parseRangeEnd(a, b)
	if a.prec == 'year' and b:match('^%d%d?$') then
		local ys = string.format('%04d', a.lo[1])
		return parsePoint(ys:sub(1, 4 - #b) .. b)
	end
	return parsePoint(b)
end

local function result(edtf, lo, hi, exact)
	return {
		exact = exact ~= nil,
		cargo = exact,
		edtf = edtf,
		earliest = lo and iso(lo) or nil,
		latest = hi and iso(hi) or nil,
	}
end

local function fromPoint(p)
	local exact = (p.prec == 'year' or p.prec == 'month' or p.prec == 'day') and p.cargo or nil
	return result(p.edtf, p.lo, p.hi, exact)
end

-- The last date before p, at p's own precision where EDTF can say it.
local function beforeEdtf(p)
	if p.prec == 'year' or p.prec == 'decade' or p.prec == 'part' then
		return string.format('%04d', p.lo[1] - 1)
	elseif p.prec == 'month' then
		local d = dayBefore(p.lo)
		return string.format('%04d-%02d', d[1], d[2])
	end
	return iso(dayBefore(p.lo))
end

local function afterEdtf(p)
	if p.prec == 'year' or p.prec == 'decade' or p.prec == 'part' then
		return string.format('%04d', p.hi[1] + 1)
	elseif p.prec == 'month' then
		local d = dayAfter(p.hi)
		return string.format('%04d-%02d', d[1], d[2])
	end
	return iso(dayAfter(p.hi))
end

-- Lower case, markup and typography out, so the patterns see one spelling.
local function normalise(text)
	local s = text
	s = s:gsub('<!%-%-.-%-%->', '')
	s = s:gsub('<[^>]*>', ' ')
	s = s:gsub("'''?", '')
	s = s:gsub('%[%[[^%]|]*|([^%]]*)%]%]', '%1')
	s = s:gsub('%[%[([^%]]*)%]%]', '%1')
	s = s:gsub('\194\160', ' ')                      -- nbsp
	s = s:gsub('&nbsp;', ' ')
	s = s:gsub('\226\128[\147\148]', '-')            -- en and em dash
	s = s:gsub('\226\136\146', '-')                  -- minus sign
	s = s:gsub('\226\137\164', '<=')                 -- ≤
	s = s:gsub('\226\137\165', '>=')                 -- ≥
	s = s:gsub('\226\128\153', "'")                  -- ’
	s = s:lower()
	s = s:gsub('%s+', ' ')
	s = mw.text.trim(s)
	s = s:gsub('(%d)%.$', '%1')                       -- "29 November 2023."
	return s
end

-- { pattern, what, standard } — the capture is the date inside; standard marks
-- the Manual of Style's own spelling.
local WRAPPERS = {
	{ '^(.-) or earlier$', 'earlier', true }, { '^(.-) or before$', 'earlier' },
	{ '^<= ?(.+)$', 'earlier' }, { '^by (.+)$', 'earlier' },
	{ '^on or before (.+)$', 'earlier' }, { '^no later than (.+)$', 'earlier' },
	{ '^before (.+)$', 'before' }, { '^earlier than (.+)$', 'before' },
	{ '^prior to (.+)$', 'before' }, { '^pre%-? ?(.+)$', 'before' }, { '^< ?(.+)$', 'before' },
	{ '^(.-) or later$', 'later', true }, { '^(.-) or after$', 'later' },
	{ '^>= ?(.+)$', 'later' }, { '^on or after (.+)$', 'later' },
	{ '^no earlier than (.+)$', 'later' },
	{ '^after (.+)$', 'after' }, { '^later than (.+)$', 'after' },
	{ '^post%-? ?(.+)$', 'after' }, { '^> ?(.+)$', 'after' },
	{ '^circa (.+)$', 'circa' }, { '^approx%.? ?(.+)$', 'circa' },
	{ '^approximately (.+)$', 'circa' }, { '^around (.+)$', 'circa' },
	{ '^about (.+)$', 'circa' }, { '^ca%.? ?(.+)$', 'circa' },
	{ '^c%.? ?(.+)$', 'circa' }, { '^~ ?(.+)$', 'circa' },
	{ '^(.-) ?%?$', 'uncertain', true },
}
for _, w in ipairs(WRAPPERS) do
	if w[2] == 'circa' then w[3] = true end
end

-- The standard spelling of a relative date, for the advice. Precise only for a
-- year, where moving past the date is arithmetic; otherwise the shape alone.
local function standardSpelling(what, p)
	if what == 'earlier' then return p.display .. ' or earlier' end
	if what == 'later' then return p.display .. ' or later' end
	if p.prec == 'year' then
		return what == 'before' and (p.lo[1] - 1) .. ' or earlier' or (p.hi[1] + 1) .. ' or later'
	end
	return what == 'before' and '<date> or earlier' or '<date> or later'
end

local function advise(spelling)
	return 'The Manual of Style writes this as "' .. spelling .. '". '
		.. 'We can still read it, but change it to match.'
end

-- Qualifiers EDTF can hang on a single date (not on a part-decade, whose
-- EDTF is already a set).
local QUALIFIABLE = { year = true, month = true, day = true, decade = true, season = true }

local CIRCA = { '^circa (.+)$', '^ca%.? ?(.+)$', '^c%.? ?(.+)$' }

--- "c1906", inside "c1906 or later": the point with ~ on what it contributes
--- to a set.
local function parseApproxPoint(s)
	local p = parsePoint(s)
	if p then return p end
	for _, pat in ipairs(CIRCA) do
		local inner = s:match(pat)
		p = inner and parsePoint(inner)
		if p and QUALIFIABLE[p.prec] then
			local q = {}
			for k, v in pairs(p) do q[k] = v end
			q.loEdtf, q.hiEdtf = p.loEdtf .. '~', p.hiEdtf .. '~'
			q.display = 'c. ' .. p.display
			return q
		end
	end
	return nil
end

local function parseWrapped(s)
	for _, w in ipairs(WRAPPERS) do
		local inner = s:match(w[1])
		local p = inner and (w[2] == 'circa' or w[2] == 'uncertain') and parsePoint(inner)
			or inner and parseApproxPoint(inner)
		if p then
			local what, r = w[2], nil
			if what == 'earlier' then
				r = result('[..' .. p.hiEdtf .. ']', nil, p.hi)
			elseif what == 'before' then
				r = result('[..' .. beforeEdtf(p) .. ']', nil, dayBefore(p.lo))
			elseif what == 'later' then
				r = result('[' .. p.loEdtf .. '..]', p.lo, nil)
			elseif what == 'after' then
				r = result('[' .. afterEdtf(p) .. '..]', dayAfter(p.hi), nil)
			elseif QUALIFIABLE[p.prec] then
				r = result(p.edtf .. (what == 'circa' and '~' or '?'), p.lo, p.hi)
			end
			if r then
				return r, (not w[3]) and advise(standardSpelling(what, p)) or nil
			end
		end
	end
	return nil
end

local SEPARATORS = { ' ?%- ?', ' ?/ ?', ' to ', ' or ' }

local function parseRange(s)
	local between = { s:match('^between (.+) and (.+)$') }
	local candidates = {}
	if between[1] then table.insert(candidates, { between[1], between[2], '..' }) end
	for _, sep in ipairs(SEPARATORS) do
		-- Every split point, so "mid-1990s - 2000" still finds its middle.
		local start = 1
		while true do
			local i, j = s:find(sep, start)
			if not i then break end
			table.insert(candidates, { s:sub(1, i - 1), s:sub(j + 1),
				sep == ' or ' and ',' or '..' })
			start = i + 1
		end
	end
	for _, c in ipairs(candidates) do
		local b = parseRangeEnd(parsePoint(c[1]) or { prec = '' }, c[2])
		local a = b and parseRangeStart(c[1], b)
		if a and b and iso(a.lo) < iso(b.lo) and iso(a.hi) <= iso(b.hi) then
			return result('[' .. a.loEdtf .. c[3] .. b.hiEdtf .. ']', a.lo, b.hi)
		end
	end
	return nil
end

--- Read one date as an editor wrote it.
---@param text string|nil
---@return table|nil result  { exact, cargo, edtf, earliest, latest }. `cargo` is
---  set only for an exact date (year, month or day), in a form Cargo's Date
---  parser reads; earliest/latest are ISO days, nil at an open end.
---@return string|nil problem  set when there is text but no date in it, or
---  when the date was read but the Manual of Style spells it differently
---@return boolean|nil readable  true with a problem when the date was still read
---  and stored (the problem is then style, not data)
function FuzzyDate.parse(text)
	checkType('Module:FuzzyDate.parse', 1, text, 'string', true)
	if text == nil then return nil, nil end
	local s = normalise(text)
	if s == '' or NO_DATE[s] then return nil, nil end

	local p = parsePoint(s)
	if p then return fromPoint(p), nil end
	if s == 'present' or s == 'now' or s == 'current' then return nil, FuzzyDate.PRESENT end
	local r, advice = parseWrapped(s)
	if r then return r, advice, advice ~= nil or nil end
	r = parseRange(s)
	if r then return r, nil end
	-- "c.1966-68": approximate at both ends.
	for _, pat in ipairs(CIRCA) do
		local inner = s:match(pat)
		r = inner and parseRange(inner)
		if r then
			r.edtf = r.edtf:gsub('%.%.', '~..'):gsub(',', '~,'):gsub('%]$', '~]')
			return r, nil
		end
	end
	return nil, FuzzyDate.UNREADABLE
end

-- ── Writing a date back out ──────────────────────────────────────────────────

local SEASON_NAMES = { [21] = 'Spring', [22] = 'Summer', [23] = 'Autumn', [24] = 'Winter' }
local YEAR_PART_NAMES = { [37] = 'Early', [38] = 'Mid-', [39] = 'Late' }

--- One EDTF date, no set. Returns its text and whether it is plain (a year,
--- month or day with no qualifier). `yearOnly` writes a month, day, season or
--- third of a year as its year.
local function formatPoint(e, yearOnly)
	local base, q = e:match('^(.-)([~?%%]?)$')
	if yearOnly then base = base:match('^(%d%d%d%d)%-') or base end
	local text, plain
	local y = base:match('^(%d%d%d%d)$')
	if y then text, plain = y, true end
	local my, mm = base:match('^(%d%d%d%d)%-(%d%d)$')
	if my then
		local n = tonumber(mm)
		if MONTH_NAMES[n] then
			text, plain = MONTH_NAMES[n] .. ' ' .. my, true
		elseif SEASON_NAMES[n] then
			text = SEASON_NAMES[n] .. ' ' .. my
		elseif YEAR_PART_NAMES[n] then
			local w = YEAR_PART_NAMES[n]
			text = w .. (w:sub(-1) == '-' and '' or ' ') .. my
		end
	end
	local dy, dm, dd = base:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
	if dy and MONTH_NAMES[tonumber(dm)] then
		text, plain = tonumber(dd) .. ' ' .. MONTH_NAMES[tonumber(dm)] .. ' ' .. dy, true
	end
	local stem = base:match('^(%d%d%d)X$')
	if stem then text = stem .. '0s' end
	local cstem = base:match('^(%d%d)XX$')
	if cstem then text = cstem .. '00–' .. cstem .. '99' end
	if not text then return nil end

	if q == '~' then return 'c. ' .. text, false end
	if q == '?' then return text .. '?', false end
	if q == '%' then return 'c. ' .. text .. '?', false end
	return text, plain
end

-- Spaced when either side has a space or a dash of its own.
local function compound(t) return t:find(' ') or t:find('–') end

local function dash(a, b)
	return a .. ((compound(a) or compound(b)) and ' – ' or '–') .. b
end

--- "[1997..1998]", "[1966~..1968~]", "[2000-04..2000-08]".
local function formatRange(a, b, yearOnly)
	if a:sub(-1) == '~' and b:sub(-1) == '~' then
		local inner = formatRange(a:sub(1, -2), b:sub(1, -2), yearOnly)
		return inner and 'c. ' .. inner
	end
	if yearOnly then
		local at, bt = formatPoint(a, true), formatPoint(b, true)
		if at and at == bt then return at end
		return at and bt and dash(at, bt)
	end
	local ay, am = a:match('^(%d%d%d%d)%-(%d%d)$')
	local by, bm = b:match('^(%d%d%d%d)%-(%d%d)$')
	if ay and ay == by and MONTH_NAMES[tonumber(am)] and MONTH_NAMES[tonumber(bm)] then
		return MONTH_NAMES[tonumber(am)] .. '–' .. MONTH_NAMES[tonumber(bm)] .. ' ' .. by
	end
	local at, bt = formatPoint(a), formatPoint(b)
	return at and bt and dash(at, bt)
end

--- Write an EDTF date the way the Manual of Style does, in a form parse() reads
--- back to the same EDTF: "[..1989]" is "1989 or earlier", "199X" is "1990s",
--- "1950~" is "c. 1950". `2000-37` and `20XX` come back as "Early 2000" and
--- "2000–2099". With `opts.year`, a month or day is written as its year, for
--- a span of years: "[..1978-07]" is "1978 or earlier".
---@param edtf string|nil
---@param opts table|nil  { year = true }
---@return string|nil text  nil for an empty or unrecognised value
---@return boolean|nil uncertain  true unless it is a plain year, month or day
function FuzzyDate.format(edtf, opts)
	checkType('Module:FuzzyDate.format', 1, edtf, 'string', true)
	checkType('Module:FuzzyDate.format', 2, opts, 'table', true)
	if edtf == nil or edtf == '' then return nil end
	local yearOnly = opts ~= nil and opts.year == true
	local inner = edtf:match('^%[(.*)%]$')
	if not inner then
		local text, plain = formatPoint(edtf, yearOnly)
		if text then return text, not plain end
		return nil
	end

	local text
	local hi = inner:match('^%.%.(.+)$')
	local lo = inner:match('^(.+)%.%.$')
	local a, b = inner:match('^(.+)%.%.(.+)$')
	if hi then
		text = formatPoint(hi, yearOnly)
		text = text and text .. ' or earlier'
	elseif lo then
		text = formatPoint(lo, yearOnly)
		text = text and text .. ' or later'
	elseif a then
		text = formatRange(a, b, yearOnly)
	else
		local items = {}
		for item in inner:gmatch('[^,]+') do
			local t = formatPoint(item, yearOnly)
			if not t then return nil end
			table.insert(items, t)
		end
		if #items >= 2 then
			text = table.concat(items, ', ', 1, #items - 1) .. ' or ' .. items[#items]
		end
	end
	if text then return text, true end
	return nil
end

--- An uncertain date for a column too narrow for it in one line: a year to set
--- large, and the small words that go over or under it. "Late" over "2028",
--- "2026" over "or later", "2027" over "to 2029". A month inside a wider date
--- is dropped to its year. nil for a plain date, which the caller stacks.
---@param edtf string|nil
---@return string|nil above
---@return string|nil year
---@return string|nil below
function FuzzyDate.stack(edtf)
	local _, uncertain = FuzzyDate.format(edtf)
	if not uncertain then return nil end
	local y, part = edtf:match('^(%d%d%d%d)%-(%d%d)$')
	if y then
		local word = SEASON_NAMES[tonumber(part)] or YEAR_PART_NAMES[tonumber(part)]
		return (word:gsub('%-$', '')), y, nil
	end
	local text = FuzzyDate.format(edtf, { year = true })
	local base, rest = text:match('^(.+) (or %a+)$')
	if base and not base:find(' ') then return nil, base, rest end
	local circa = text:match('^c%. (%d%d%d%d)$')
	if circa then return 'c.', circa, nil end
	local a, b = text:match('^(%d%d%d%d)–(%d%d%d%d)$')
	if a then return nil, a, 'to ' .. b end
	if text:match('^%d%d%d%d%??$') then return nil, text, nil end
	return nil, nil, text
end

--- A Cargo Date at its __precision (1 day, 2 month, 3 year), as EDTF, so an
--- exact date and an uncertain one go through format() alike. A bare year, as
--- YEAR(Opened) returns, passes through.
---@param value string|number|nil  the Date column, "2011-01-01"
---@param precision string|number|nil
---@return string|nil
function FuzzyDate.fromCargo(value, precision)
	if value == nil or value == '' then return nil end
	value = tostring(value)
	if value:match('^%d%d%d%d$') then return value end
	local y, m, d = value:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)')
	if not y then return nil end
	precision = tostring(precision)
	if precision == '3' then return y end
	if precision == '2' then return y .. '-' .. m end
	return y .. '-' .. m .. '-' .. d
end

--- Years from one date to another, for a stint or a disambiguator: "1989–1997",
--- "1989 or earlier – 1997", "1989–" while it lasts. Each end is EDTF, written
--- as its year. nil when neither end is known.
---@param from string|nil
---@param to string|nil
---@return string|nil
function FuzzyDate.span(from, to)
	local a = from and FuzzyDate.format(from, { year = true })
	local b = to and FuzzyDate.format(to, { year = true })
	if a and b then return dash(a, b) end
	if a then return a .. (compound(a) and ' –' or '–') end
	if b then return (compound(b) and '– ' or '–') .. b end
	return nil
end

return FuzzyDate
