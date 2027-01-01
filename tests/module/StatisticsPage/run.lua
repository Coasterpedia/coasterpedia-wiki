-- lua5.4 run.lua   checks Module:StatisticsPage and writes out.html
local S = dofile('load.lua')

local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. what) end end
local function eq(a, b, what) ok(a == b, what .. ' -- got ' .. tostring(a) .. ', want ' .. tostring(b)) end
local function has(s, needle, what) ok(s:find(needle, 1, true) ~= nil, (what or '') .. ' -- missing ' .. needle) end
local function hasnt(s, needle, what) ok(s:find(needle, 1, true) == nil, (what or '') .. ' -- found ' .. needle) end

_G.FRAME.args = { year = '2026', month = '12', day = '20' }
local html = S.renderPage(_G.FRAME)
local f = io.open('out.html', 'w'); f:write(html); f:close()

-- Unanswered on purpose: type columns with nothing in them, and redirects.
for key in pairs(_G.MISSING) do
	ok(key:find('|Category[3-6]$') or key:find('^_pageData'), 'no fixture for ' .. key)
end
for _, q in ipairs(_G.ASKED) do
	ok(not (q.tables == 'Rides' and q.fields:find('Category[2-6]')), 'Rides has Category1 alone')
end

-- The opening figures.
has(html, '<span class="cp-stats__figure-number">28,390</span>')
has(html, 'A quarter were created in 2026: 6,849.', 'hero')
local at = 0
for _, n in ipairs({ '4,475', '14,362', '3,587', '2,454' }) do
	local i = html:find('cp-stats__tile-number">' .. n, 1, true)
	ok(i and i > at, 'tile ' .. n .. ' in canonical order'); at = i or at
end
has(html, 'Half of all articles')
has(html, 'One in 12 articles')
has(html, 'The other 3,512 articles include 1,194 [[:Category:Products|products]] and 274 [[:Category:Manufacturers|manufacturers]].')

-- Findings.
has(html, 'More articles and more files were added in 2026 than in any other year.')
has(html, 'More articles were added in Q4 2026 than in any other quarter. For files, it was Q3 2026.')
has(html, 'Q3 2009 2, Q4 2009 0, Q1 2010 29,', 'an empty quarter keeps its place')
has(html, '2024 3,156, 2025 3,281, 2026 6,849.', 'years are the sum of their quarters')
for _, q in ipairs(_G.ASKED) do ok(not q.fields:find('QUARTER(', 1, true), 'Cargo refuses QUARTER()') end
has(html, 'data-label="Show growth"')
has(html, 'Three quarters of the attractions and parks we document are operating: 18,139 of 24,878.')
has(html, 'More attractions opened in the 2010s than in any other decade: 5,579.')
has(html, '3,151 have no certain opening date and are left out.')
has(html, 'Five countries have two thirds of the attractions with a known country: 14,964 of 22,420.')
has(html, 'Zamperla built more of the attractions we document than anyone else: 1,911.')
has(html, 'Kiddie (998 coasters), Dodgems (517 rides) and Racer (344 water slides).')

-- Nothing lost: every status row sums to its tile, every decade is somewhere.
local m = S.model({ year = 2026, month = 12 })
eq(m.attractions, 22424, 'attractions')
hasnt(html, '[[Ship|', 'ships are not a country')
for _, row in ipairs(m.countries) do ok(row.value:lower() ~= 'ship', 'ship dropped in either case') end
eq(m.types.coaster[1].total, 998, 'kiddie across every type column')
has(html, 'before 1900 9,', 'rides before 1900 are in one column')
for url in html:gmatch('%[(https[^%]]*)%]') do ok(url:match('^%S+ %S'), 'a link has a URL and words: ' .. url) end
has(html, 'ProSlide Technology', 'a firm goes by its own name')
has(html, '[[USA|United States]]')
has(html, 'country=Germany&loc=current')
has(html, 'status=standing+but+not+operating%2Cin+storage%2Cunder+refurbishment')
has(html, 'class="cp-stats cp-module-page"')
hasnt(html, 'Pages with charts')
for title in html:gmatch('<div[^>]*>\n== ') do ok(false, 'a heading is wrapped: ' .. title) end

-- The first days of a year, and a wiki whose two peaks differ.
m.today.year, m.today.month = 2027, 1
m.created.years.articles[2027] = 1
m.created.years.files[2021] = 99999
local january = S.render(m)
has(january, '>2027 so far<', 'a first quarter still running keeps its year')
has(january, 'Q1 2027 0.', 'the running quarter has a column before anything is in it')
has(january, '1 was created in 2027.')
has(january, 'More articles were added in 2026 than in any other year. For files, it was 2021.')

-- An empty wiki says nothing rather than dividing by it.
_G.CARGO_DRIVER = function() return {} end
mw.site.stats = { pages = 0, articles = 0, files = 0, edits = 0, activeUsers = 0 }
ok(pcall(S.renderPage, _G.FRAME), 'empty wiki: ' .. tostring(select(2, pcall(S.renderPage, _G.FRAME))):sub(1, 200))

print(pass .. ' passed, ' .. fail .. ' failed')
os.exit(fail == 0 and 0 or 1)
