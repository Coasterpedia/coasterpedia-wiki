-- Module:ElementBox, offline: lua5.4 run.lua [boxes.tsv] (from this folder).
-- With a file of real boxes (one per line, fields escaped as \n), it also
-- prints every stored row so the whole wiki can be eyeballed.
package.preload['strict'] = function() return {} end
package.preload['Module:CollapsibleCard'] = function() return { render = function() return '' end } end
package.preload['Module:Arguments'] = function() return { getArgs = function(f) return f.args end } end

local stored = {}
_G.mw = {
	text = {
		trim = function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end,
		-- Scribunto's strip markers: "\127'\"`UNIQ-...-QINU`\"'\127".
		killMarkers = function(s) return (s:gsub('\127[^\127]*\127', '')) end,
		decode = function(s)
			return (s:gsub('&#160;', '\194\160'):gsub('&nbsp;', '\194\160'):gsub('&lt;', '<'):gsub('&gt;', '>')
				:gsub('&quot;', '"'):gsub('&#39;', "'"):gsub('&amp;', '&'))
		end,
	},
	ext = { cargo = { store = function(t, v) stored[#stored + 1] = { table = t, values = v } end } },
}

local E = dofile('../ElementBox.lua')
local I = E._internal
local pass, fail = 0, 0
local function eq(a, b, w)
	if a == b then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. w .. '\n    got:  ' .. tostring(a) .. '\n    want: ' .. tostring(b)) end
end

-- bulletText
eq(I.bulletText('[[Corkscrew (element)|Corkscrew]]'), 'Corkscrew', 'piped link becomes its label')
eq(I.bulletText('Vertical [[chain lift]] hill'), 'Vertical chain lift hill', 'plain link keeps its words')
eq(I.bulletText(' [[Elevator lift]] (\'\'Rail Chase\'\')'), 'Elevator lift (Rail Chase)', 'italics go')
eq(I.bulletText('<span class="convertable-length">88 foot</span> tall [[vertical loop]]'), '88 foot tall vertical loop', 'unit span goes')
eq(I.bulletText('[[Chain lift]] hill\127\'"`UNIQ--ref-00000001-QINU`"\'\127'), 'Chain lift hill', 'a reference goes')
eq(I.bulletText('[[File:X.png|20px]] [[Hill]]'), 'Hill', 'a file link goes')
eq(I.bulletText('Rock &amp; roll  [[hill]]'), 'Rock & roll hill', 'entities decode and spaces collapse')
eq(I.bulletText(''), '', 'an empty bullet is empty')
eq(I.bulletText('Formerly: [[Flywheel launch]]<br />Presently: [[LSM]] launch'), 'Formerly: Flywheel launch Presently: LSM launch', 'a line break becomes a space')

-- collectRows
local rows = {}
I.collectRows('*[[Heartline roll]]\n*[[Chain lift]] hill\n*[[Dive loop]]\n*[[Dive loop]]\n*Bridge over highway\n*\n*[[LSM]] [[lift hill]]', 0, rows)
eq(#rows, 6, 'six rows: repeats kept, empty bullet left out')
eq(rows[1], '0\tHeartline roll\tHeartline roll', 'row 1')
eq(rows[3], '0\tDive loop\tDive loop', 'a repeat')
eq(rows[4], '0\tDive loop\tDive loop', 'its repeat')
eq(rows[5], '0\t\tBridge over highway', 'a bullet with no link')
eq(rows[6], '0\tLSM\tLSM lift hill', 'the first link names the element')

-- p.store
stored = {}
E.store({ [1] = '*[[Chain lift]] hill\n*[[Hill]]\n*[[Hill]]' })
eq(stored[1].values.Element, 'Chain lift#Hill', 'Element stays distinct')
eq(stored[1].values.Element_Rows, '0\tChain lift\tChain lift hill\n0\tHill\tHill\n0\tHill\tHill', 'Element_Rows keeps repeats')

stored = {}
E.store({ [1] = "'''Ignored''':\n*[[Tunnel]]", track1 = "'''Red''':\n*[[Chain lift]] hill", track2 = "'''Blue''':\n*[[Hill]]" })
eq(stored[1].values.Element_Rows, '1\tChain lift\tChain lift hill\n2\tHill\tHill', 'a twin box stores its tracks only')
eq(stored[1].values.Element, 'Tunnel#Chain lift#Hill', 'Element is unchanged for a twin box')

stored = {}
E.store({ [1] = 'No bullets here' })
eq(#stored, 0, 'nothing to store, no row')

print(('%d passed, %d failed'):format(pass, fail))

-- Real boxes: "page<TAB>param<TAB>value" lines, value with \n escaped.
local path = arg[1]
if path then
	local boxes, order = {}, {}
	for line in io.lines(path) do
		local page, param, value = line:match('^([^\t]*)\t([^\t]*)\t(.*)$')
		value = value:gsub('\\n', '\n')
		if not boxes[page] then boxes[page] = {}; order[#order + 1] = page end
		boxes[page][tonumber(param) or param] = value
	end
	local out = io.open(path .. '.rows', 'w')
	for _, page in ipairs(order) do
		stored = {}
		E.store(boxes[page])
		local v = stored[1] and stored[1].values.Element_Rows or ''
		for row in v:gmatch('[^\n]+') do out:write(page, '\t', row, '\n') end
	end
	out:close()
	print('wrote ' .. path .. '.rows')
end
os.exit(fail == 0 and 0 or 1)
