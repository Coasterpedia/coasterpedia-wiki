-- Offline harness bootstrap. Provides just enough of the Scribunto
-- environment for Module:CargoUtils / ParkRoster / ImageSubjects to load and
-- run, plus a swappable mock for mw.ext.cargo.query.

local M = {}

-- require('strict') — no-op in the harness.
package.preload['strict'] = function() return {} end

-- libraryUtil.checkType — faithful enough to surface type errors.
package.preload['libraryUtil'] = function()
	local lu = {}
	function lu.checkType(name, argIdx, arg, expectType, nilOk)
		if arg == nil and nilOk then return end
		if type(arg) ~= expectType then
			error(string.format("bad argument #%d to '%s' (%s expected, got %s)",
				argIdx, name, expectType, type(arg)), 3)
		end
	end
	function lu.checkTypeForNamedArg(name, argName, arg, expectType, nilOk)
		if arg == nil and nilOk then return end
		if type(arg) ~= expectType then
			error(string.format("bad named argument %s to '%s' (%s expected, got %s)",
				argName, name, expectType, type(arg)), 3)
		end
	end
	return lu
end

-- Mock cargo. Records every call; delegates to a swappable responder.
local cargoMock = { calls = {} }
function cargoMock.setResponder(fn) cargoMock._responder = fn end
function cargoMock.reset()
	cargoMock.calls = {}
	cargoMock._responder = nil
end
-- The arg keys mw.ext.cargo.query actually accepts. Anything else is dropped
-- silently by the real library, which is how `joinOn` (the MCP tool's spelling
-- of `join`) reached the wiki and failed there with "join conditions must be
-- set for tables" — a mock that accepts any key cannot catch that, so it errors
-- instead.
local CARGO_ARG_KEYS = {
	where = true, join = true, groupBy = true, having = true,
	orderBy = true, limit = true, offset = true, noHTML = true,
}

--- The alias of each field, split at the commas outside any brackets, as Cargo
--- reads them. A field with no '=' at depth 0 has none.
local function fieldAliases(fields)
	local out, depth, quote, start = {}, 0, nil, 1
	local function take(piece)
		local d, q, at = 0, nil, nil
		for i = 1, #piece do
			local c = piece:sub(i, i)
			if q then if c == q then q = nil end
			elseif c == '"' or c == "'" then q = c
			elseif c == '(' then d = d + 1
			elseif c == ')' then d = d - 1
			elseif c == '=' and d == 0 then at = i end
		end
		if at then table.insert(out, (piece:sub(at + 1):gsub('^%s+', ''):gsub('%s+$', ''))) end
	end
	for i = 1, #fields do
		local c = fields:sub(i, i)
		if quote then if c == quote then quote = nil end
		elseif c == '"' or c == "'" then quote = c
		elseif c == '(' then depth = depth + 1
		elseif c == ')' then depth = depth - 1
		elseif c == ',' and depth == 0 then take(fields:sub(start, i - 1)); start = i + 1 end
	end
	take(fields:sub(start))
	return out
end

function cargoMock.query(tables, fields, args)
	-- Cargo refuses the whole query over one bad alias: "invalid field alias
	-- ...; aliases cannot contain dots or quotes". Module:Roster once built
	-- one from an expression (Wild Mouse (L&T Systems product), 2026-10-18).
	for _, alias in ipairs(fieldAliases(fields or '')) do
		if alias:find('[%.\'"]') then
			error(string.format('cargo.query: invalid field alias "%s"; aliases cannot contain dots or quotes', alias), 2)
		end
	end
	for k in pairs(args or {}) do
		if not CARGO_ARG_KEYS[k] then
			error(string.format(
				"cargo.query: unknown arg '%s' — the real library ignores it silently", k), 2)
		end
	end
	table.insert(cargoMock.calls, { tables = tables, fields = fields, args = args or {} })
	if cargoMock._responder then
		return cargoMock._responder(tables, fields, args or {}) or {}
	end
	return {}
end

-- Faithful-enough JSON encoder for the frame-API tests: contiguous 1..n keys
-- -> array (empty table -> []), otherwise object; nil-valued keys can't exist
-- in Lua tables so they're naturally omitted, matching mw.text.jsonEncode.
--
-- `seen` is CUMULATIVE — every table encoded during one call, not just those on
-- the current path. The Lua↔PHP bridge gives each table a reference id and errors
-- on any table it meets twice, because a PHP array is a value type and cannot
-- hold a shared reference: two SIBLINGS pointing at one table
-- (`locations[1].park == subject.park`) trip "Cannot pass circular reference to
-- PHP" just as a true cycle does. A path-only (clear-on-exit) check would miss
-- the sibling case and let a shared subtable sail through offline, only to error
-- once it renders live — so we never un-mark a table.
local function jsonEncode(v, seen)
	local t = type(v)
	if v == nil then return 'null'
	elseif t == 'boolean' then return v and 'true' or 'false'
	elseif t == 'number' then
		if math.type(v) == 'integer' then return tostring(v) end
		return string.format('%.14g', v)
	elseif t == 'string' then
		local s = v:gsub('[%z\1-\31\\"]', function(c)
			local map = { ['"'] = '\\"', ['\\'] = '\\\\',
				['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
			return map[c] or string.format('\\u%04x', string.byte(c))
		end)
		return '"' .. s .. '"'
	elseif t == 'table' then
		seen = seen or {}
		if seen[v] then
			error('jsonEncode: Cannot pass circular reference to PHP', 0)
		end
		seen[v] = true
		local n = 0
		for _ in pairs(v) do n = n + 1 end
		local isArray = true
		for i = 1, n do if v[i] == nil then isArray = false break end end
		local parts = {}
		if isArray then
			for i = 1, n do parts[i] = jsonEncode(v[i], seen) end
			return '[' .. table.concat(parts, ',') .. ']'
		end
		-- In key order: pairs() gives a different one each run, and a test that
		-- matches one field after another then passes only some of the time.
		local keys = {}
		for k in pairs(v) do keys[#keys + 1] = k end
		table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
		for _, k in ipairs(keys) do
			parts[#parts + 1] = jsonEncode(tostring(k)) .. ':' .. jsonEncode(v[k], seen)
		end
		return '{' .. table.concat(parts, ',') .. '}'
	end
	error('jsonEncode: cannot encode ' .. t)
end
M.jsonEncode = jsonEncode

-- lang:formatDate over an ISO date. Covers only the three formats
-- CargoUtils.format_date asks for, one per Cargo date precision — enough to
-- exercise precision handling rather than pass any string straight through.
local MONTHS = { 'January', 'February', 'March', 'April', 'May', 'June',
	'July', 'August', 'September', 'October', 'November', 'December' }
local function formatDate(_, fmt, val)
	local y, m, d = tostring(val):match('^(%d%d%d%d)-(%d%d)-(%d%d)')
	if not y then return tostring(val) end
	local month = MONTHS[tonumber(m)] or m
	if fmt == 'Y' then return y end
	if fmt == 'F Y' then return month .. ' ' .. y end
	if fmt == 'j F Y' then return tonumber(d) .. ' ' .. month .. ' ' .. y end
	return tostring(val)
end

-- mw.html builder. Structural only: it proves class placement, nesting and
-- param threading, not MediaWiki's exact serialisation. An element's tag lives
-- in `tagName` rather than `tag` so it can't shadow the :tag() method — the
-- same gotcha the real mw.html has.
local Html = {}
Html.__index = Html

local function createHtml(tag)
	return setmetatable(
		{ tagName = tag, classes = {}, attrs = {}, order = {}, children = {} }, Html)
end

function Html:addClass(c)
	if c ~= nil and c ~= '' then table.insert(self.classes, c) end
	return self
end
function Html:attr(k, v)
	if self.attrs[k] == nil then table.insert(self.order, k) end
	self.attrs[k] = v
	return self
end
function Html:wikitext(s)
	if s ~= nil then table.insert(self.children, tostring(s)) end
	return self
end
function Html:tag(t)
	local child = createHtml(t)
	child.parent = self
	table.insert(self.children, child)
	return child
end
function Html:node(n)
	if n ~= nil then
		if type(n) == 'table' then n.parent = self end
		table.insert(self.children, n)
	end
	return self
end
function Html:cssText(s)
	if s ~= nil then self.style = (self.style or '') .. tostring(s) end
	return self
end
-- Feeds the same accumulator as cssText, which is how real mw.html behaves:
-- the two are interchangeable ways of appending to one style attribute.
function Html:css(k, v)
	if k ~= nil and v ~= nil then
		self.style = (self.style or '') .. tostring(k) .. ':' .. tostring(v) .. ';'
	end
	return self
end
function Html:done() return self.parent or self end
function Html:allDone()
	local node = self
	while node.parent do node = node.parent end
	return node
end

local function escAttr(s)
	return (tostring(s):gsub('&', '&amp;'):gsub('"', '&quot;'))
end

Html.__tostring = function(self)
	local inner = {}
	for _, ch in ipairs(self.children) do inner[#inner + 1] = tostring(ch) end
	inner = table.concat(inner)
	if self.tagName == nil then return inner end   -- fragment: mw.html.create()
	local parts = {}
	if #self.classes > 0 then
		parts[#parts + 1] = string.format('class="%s"', escAttr(table.concat(self.classes, ' ')))
	end
	if self.style then
		parts[#parts + 1] = string.format('style="%s"', escAttr(self.style))
	end
	for _, k in ipairs(self.order) do
		parts[#parts + 1] = string.format('%s="%s"', k, escAttr(self.attrs[k]))
	end
	local attrStr = #parts > 0 and (' ' .. table.concat(parts, ' ')) or ''
	return string.format('<%s%s>%s</%s>', self.tagName, attrStr, inner, self.tagName)
end

-- Frame mock. extensionTag round-trips its input so tests can assert on what
-- was handed to <gallery> without a real parser.
local currentTitle = { text = 'Harness Test Page', prefixedText = 'Harness Test Page' }
M.setCurrentTitle = function(name)
	currentTitle = { text = name, prefixedText = name }
end

local frame = {
	-- Scribunto accepts both extensionTag('name', content, args) and
	-- extensionTag{ name =, content =, args = }; modules here use both forms,
	-- so the mock takes either.
	extensionTag = function(_, name, content, args)
		if type(name) == 'table' then
			name, content, args = name.name, name.content, name.args
		end
		local parts = {}
		for k, v in pairs(args or {}) do parts[#parts + 1] = k .. '=' .. tostring(v) end
		table.sort(parts)
		local attrStr = #parts > 0 and (' ' .. table.concat(parts, ' ')) or ''
		return string.format('<%s%s>%s</%s>', name, attrStr, content or '', name)
	end,
	-- Only {{filepath:}} is exercised, by Module:Icon resolving a mask URL.
	callParserFunction = function(_, fn, args)
		if fn == 'filepath' then
			return 'https://images.coasterpedia.net/mock/' .. tostring((args or {})[1])
		end
		return ''
	end,
}
M.frame = frame

_G.mw = {
	ext = { cargo = cargoMock },
	html = { create = createHtml },
	language = {
		getContentLanguage = function()
			return {
				formatDate = formatDate,
				-- Module:Status folds a status name before looking up its
				-- lifecycle group. ASCII-only, which every status value is.
				lc = function(_, s) return tostring(s):lower() end,
			}
		end,
	},
	log = function() end,
	text = {
		trim = function(s) return (s:gsub('^%s*(.-)%s*$', '%1')) end,
		jsonEncode = jsonEncode,
		-- ImageGallery escapes every JSON payload with this before :wikitext()
		-- hands it to the parser. Named entities where Scribunto emits them, a
		-- numeric reference otherwise; charset is a Lua character class, as in
		-- the real thing.
		encode = function(s, charset)
			local named = { ['<'] = '&lt;', ['>'] = '&gt;', ['&'] = '&amp;',
				['"'] = '&quot;', ["'"] = '&#039;', ['\194\160'] = '&nbsp;' }
			return (tostring(s):gsub('[' .. (charset or '<>&"\'') .. ']', function(c)
				return named[c] or ('&#' .. c:byte() .. ';')
			end))
		end,
		-- Module:Icon decodes the &#58; that {{filepath:|nowiki}} produces.
		decode = function(s)
			return (tostring(s):gsub('&#(%d+);', function(n) return string.char(tonumber(n)) end))
		end,
	},
	-- Enough of mw.ustring to keep codepoint-aware truncation honest. Real
	-- Scribunto's ustring is a full PCRE-backed library; this covers the
	-- length-and-slice case, which is where byte-based string would cut a
	-- multibyte character in half and emit invalid UTF-8.
	ustring = {
		len = function(s) return utf8.len(tostring(s)) end,
		sub = function(s, i, j)
			s = tostring(s)
			local n = utf8.len(s)
			if n == nil then return s:sub(i, j) end
			if j == nil or j > n then j = n end
			if i > j then return '' end
			local from = utf8.offset(s, i)
			local to   = (j < n) and (utf8.offset(s, j + 1) - 1) or #s
			return s:sub(from, to)
		end,
	},
	title = { getCurrentTitle = function() return currentTitle end },
	getCurrentFrame = function() return frame end,
}

-- Module:Arguments.getArgs — the harness passes frames as { args = {...} } with
-- already-trimmed string values, so returning frame.args is faithful enough.
package.preload['Module:Arguments'] = function()
	return { getArgs = function(frame) return (frame and frame.args) or {} end }
end

M.cargo = cargoMock

local selfSrc = debug.getinfo(1, 'S').source:gsub('^@', '')
local base = selfSrc:match('^(.*)/[^/]*$') or '.'
local function loader(path)
	return function() return assert(loadfile(base .. '/' .. path))() end
end
-- The mirrored source itself, not vendored copies: the copies drifted from the
-- mirror (CargoUtils by a whole escaping rule) and tested code nobody deploys.
package.preload['Module:CargoUtils']    = loader('../CargoUtils.lua')
package.preload['Module:ParkRoster']    = loader('../ParkRoster.lua')
package.preload['Module:ImageSubjects'] = loader('../ImageSubjects.lua')
package.preload['Module:ImageGallery']  = loader('../ImageGallery.lua')
package.preload['Module:ImageGallery/data'] = loader('../ImageGallery/data.lua')
package.preload['Module:Scope']         = loader('../Scope.lua')
package.preload['Module:SchemaState']   = loader('../SchemaState.lua')
package.preload['Module:FuzzyDate']     = loader('../FuzzyDate.lua')
package.preload['Module:CoasterTracks'] = loader('../CoasterTracks.lua')
package.preload['Module:Travelling']    = loader('../Travelling.lua')
package.preload['Module:ProductSchema'] = loader('../ProductSchema.lua')
-- The product gallery's installations, through the same layer-2 roster the
-- country pages read; Records only for its measure registry.
package.preload['Module:Roster']        = loader('../Roster.lua')
package.preload['Module:Records']       = loader('../Records.lua')
package.preload['Module:Continents']    = loader('../Continents.lua')
-- The featured card, which reads its photo through ImageGallery's batched lead
-- lookup — the same one the browsers use.
package.preload['Module:MainPage']     = loader('modules/MainPage.lua')
-- Real modules, not stubs: the tile's icon goes through the same Icon.render
-- path as every other icon on the wiki, so a change to its markup surfaces here.
package.preload['Module:Icon']         = loader('modules/Icon.lua')
-- Straight from the mirrored source, one directory up: Module:Status owns which
-- statuses are green, orange and red, and a stub here would be a second answer
-- free to drift from the one the wiki gives. Every AttractionBrowser test file
-- needs it, so it lives here rather than in each of them.
package.preload['Module:Status']       = loader('../Status.lua')
package.preload['Module:Yesno']        = loader('modules/Yesno.lua')
-- Real card/button chain, so the gallery's per-location cards go through the
-- same CollapsibleCard -> Card -> Details and Button paths as the wiki.
package.preload['Module:Card']            = loader('modules/Card.lua')
package.preload['Module:CollapsibleCard'] = loader('modules/CollapsibleCard.lua')
package.preload['Module:Details']         = loader('modules/Details.lua')
package.preload['Module:Button']          = loader('modules/Button.lua')
package.preload['Module:Infobox/values'] = loader('modules/Infobox_values.lua')
-- The main page's "what's new" band, alongside the featured card above.
package.preload['Module:NewAndUpcoming'] = loader('modules/NewAndUpcoming.lua')

return M
