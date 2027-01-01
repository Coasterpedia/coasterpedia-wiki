--[[
    Module:ProductsByManufacturer — {{Products by manufacturer}}.

    How a manufacturer page shows its range. The renderer only: the rows are
    Module:ProductRoster's, the cards Module:PhotoGrid's (DR-004 §11).

    One section per class. A short range is one grid of cards, ordered by name.
    A long one would be a wall of them, so past SPLIT_ABOVE it becomes the
    most-built products as cards, then every product in a sortable table. Both
    end with the products installations link to that have no article yet.

    The class heading carries the class, so a card's subtitle is Type, the
    variant count and the years the product was made.
]]

require('strict')

local Products      = {}
local Scope         = require('Module:Scope')
local ProductRoster = require('Module:ProductRoster')
local PhotoGrid     = require('Module:PhotoGrid')
local schema        = require('Module:ProductSchema')
local cargoUtils    = require('Module:CargoUtils')
local hatnote       = require('Module:Hatnote')._hatnote
local FuzzyDate     = require('Module:FuzzyDate')

local NOTICE = 'This list shows every product article whose Manufacturer field '
    .. 'links to this page. If something is missing, '
    .. '[[Coasterpedia:CreateArticleProduct|create the article]] and it will '
    .. 'appear here.'

--- In render order. `fallback` is the class-shaped field a card's subtitle drops
--- to when the product declares no Type — better a material or a slide class
--- than a bare card — and the table's extra column, headed `fallbackLabel` as
--- the infobox labels it. Ride products have nothing to drop to: Type is their
--- only descriptive axis and it is single-valued (§3.3). `noun` and `nouns` name
--- the installations in the note on unwritten products.
local SECTIONS = {
    { class = 'coaster', heading = 'Coaster products', noun = 'roller coaster',
      nouns = 'roller coasters', fallback = 'Track_Material', fallbackLabel = 'Track material' },
    { class = 'ride', heading = 'Ride products', noun = 'ride', nouns = 'rides' },
    { class = 'water slide', heading = 'Water slide products', noun = 'water slide',
      nouns = 'water slides', fallback = 'Class', fallbackLabel = 'Class' },
}

--- Past this many products a class splits into cards and a table. A grid this
--- long still fits a screen or two; WhiteWater West's 56 slides ran to 3,750px.
local SPLIT_ABOVE = 16

--- Cards above the table: two rows at the grid's usual four across.
local MOST_BUILT = 8

--- §3.1 restricts Status to these two plus `in production`, which needs no pill —
--- a product in production is the unremarkable case.
local RETIRED = { discontinued = true, cancelled = true }

-- ── Cards ────────────────────────────────────────────────────────────────────

--- The years the product was made: "1984–2003", or one end in words when the
--- other is not recorded. A bare "1984–" would read as still made, which a
--- discontinued product with no end date is not. Uncertain dates as written:
--- "1989 or earlier – 2003".
local function years(row)
    local from = row.introducedEdtf or FuzzyDate.fromCargo(row.introduced)
    local to = row.discontinuedEdtf or FuzzyDate.fromCargo(row.discontinued)
    local a = from and FuzzyDate.format(from, { year = true })
    local b = to and FuzzyDate.format(to, { year = true })
    if a and b then return FuzzyDate.span(from, to) end
    if a then return 'Introduced ' .. a end
    if b then return 'Discontinued ' .. b end
    return nil
end

--- Type values, the variant count, then the years it was made. The class is the
--- section heading and is never repeated here. nil when the product says
--- nothing worth a line.
local function subtitle(row)
    local values = #row.types > 0 and row.types or row.fallback
    local parts = {}
    if #values > 0 then table.insert(parts, table.concat(values, ', ')) end
    if row.variants > 0 then
        table.insert(parts, row.variants .. (row.variants == 1 and ' variant' or ' variants'))
    end
    local made = years(row)
    if made then table.insert(parts, made) end
    if #parts == 0 then return nil end
    return table.concat(parts, ' · ')
end

--- Links into the product page's Installations section when there is something to
--- see there; plain text otherwise, because a link to an empty table is a
--- disappointment rather than a shortcut.
local function installations(page, count)
    if count == 0 then return '<span class="cp-pgrid__quiet">No installations listed</span>' end
    local label = mw.language.getContentLanguage():formatNum(count)
        .. (count == 1 and ' installation' or ' installations')
    return '[[' .. page .. '#Installations|' .. label .. ']]'
end

--- A product setting no |image= of its own borrows one from an installation, on
--- exactly the terms its own infobox does — Module:ProductImage decides, so the
--- card and the product page show the same photo. One batched lookup for the
--- whole section, and none at all for a section whose products all have images.
---
--- Asked under every title reaching each product, as the infobox asks: a moved
--- product's installations still cite the old title.
---
--- @return table<string, string>  page title → bare filename
local function borrowedImages(section, rows)
    local missing = {}
    for _, row in ipairs(rows) do
        if row.image == nil or row.image == '' then table.insert(missing, row.page) end
    end
    if #missing == 0 then return {} end

    -- A borrowed photo is decoration; a failure in the images pipeline must not
    -- take the manufacturer page down with it.
    local ok, productImage = pcall(require, 'Module:ProductImage')
    if not ok then return {} end
    local gotTitles, titlesFor = pcall(cargoUtils.findAllTitlesForPages, missing)
    if not gotTitles or type(titlesFor) ~= 'table' then return {} end

    local titles = {}
    for _, page in ipairs(missing) do
        for _, title in ipairs(titlesFor[page] or { page }) do table.insert(titles, title) end
    end
    local got, found = pcall(productImage.forProducts, {
        titles = titles,
        tables = { schema.CLASSES[section.class].attraction },
    })
    if not got or type(found) ~= 'table' then return {} end

    -- The page's own title first, then its redirects: the infobox's order, so
    -- both surfaces settle on the same photo.
    local files = {}
    for _, page in ipairs(missing) do
        for _, title in ipairs(titlesFor[page] or { page }) do
            if found[title] ~= nil then files[page] = found[title].file break end
        end
    end
    return files
end

-- ── Table ────────────────────────────────────────────────────────────────────

--- The table's Made cell. A retired product with no end date says so in words,
--- since a lone "Introduced 1984" would read as still made.
local function made(row)
    local text = years(row)
    local status = row.status or ''
    if not RETIRED[mw.language.getContentLanguage():lc(status)] then return text end
    if row.discontinued or row.discontinuedEdtf then return text end
    local lang = mw.language.getContentLanguage()
    return text and (text .. ', ' .. lang:lc(status)) or lang:ucfirst(status)
end

--- The year to sort Made by: the start, where one is recorded.
local function startYear(row)
    local from = row.introducedEdtf or row.introduced
    return from and from:match('%d%d%d%d') or nil
end

--- Every product in the class, one row each, in the roster's name order.
local function rangeTable(sec, rows, counts)
    local lang = mw.language.getContentLanguage()
    local tbl = mw.html.create('table'):addClass('wikitable sortable')
    local head = tbl:tag('tr')
    head:tag('th'):wikitext('Product')
    head:tag('th'):wikitext('Type')
    if sec.fallback then head:tag('th'):wikitext(sec.fallbackLabel) end
    head:tag('th'):attr('data-sort-type', 'number'):wikitext('Installations')
    head:tag('th'):wikitext('Made')

    for _, row in ipairs(rows) do
        local tr = tbl:tag('tr')
        tr:tag('td'):wikitext('[[' .. row.page .. '|' .. row.name .. ']]')
        tr:tag('td'):wikitext(table.concat(row.types, ', '))
        if sec.fallback then tr:tag('td'):wikitext(table.concat(row.fallback, ', ')) end

        local n = counts[row.page] or 0
        tr:tag('td'):attr('data-sort-value', tostring(n))
            :wikitext(n == 0 and '0'
                or ('[[' .. row.page .. '#Installations|' .. lang:formatNum(n) .. ']]'))

        local cell = tr:tag('td'):wikitext(made(row) or '')
        local year = startYear(row)
        if year then cell:attr('data-sort-value', year) end
    end
    return '\n' .. tostring(tbl)
end

-- ── Unwritten products ───────────────────────────────────────────────────────

--- A title without its trailing "(…)", lowercased for comparing.
local function baseName(title)
    return mw.language.getContentLanguage():lc((title:gsub('%s*%b()$', '')))
end

--- "28 rides", linking to the pages that link the title, so an editor can see
--- which attractions to open.
local function citedBy(sec, target, n)
    return '[[Special:WhatLinksHere/' .. target .. '|'
        .. mw.language.getContentLanguage():formatNum(n) .. ' '
        .. (n == 1 and sec.noun or sec.nouns) .. ']]'
end

--- Titles this class's installations link to that have no article. A title
--- whose name matches a written product is a wrong link, not a missing article:
--- it is listed as a link to fix, one sentence each ("14 rides link to … instead
--- of <the product's title>"), with the bad title as text so the page never
--- offers a duplicate article.
---
--- The rest are products with no article. Titles that shorten to one name
--- ("Top Dancer", "Top Dancer (SBF Visa product)") are one product, so they
--- are one entry, ranked by their combined count, with a line per title: the
--- editor picks the title to create, and the others then show as links to fix.
--- A product under one title is a red link with its disambiguator dropped.
---
--- Both are lists, the unwritten one in columns: it runs to about 50 names.
local function unwrittenNote(frame, sec, entries, rows)
    if #entries == 0 then return '' end
    local byName = {}
    for _, row in ipairs(rows) do
        byName[baseName(row.name)] = byName[baseName(row.name)] or row
        byName[baseName(row.page)] = byName[baseName(row.page)] or row
    end

    local function short(target)
        local label = (target:gsub('%s*%([^()]*product%)$', ''))
        return label ~= '' and label or target
    end
    local function linksTo(entry)
        return citedBy(sec, entry.target, entry.total)
            .. (entry.total == 1 and ' links to ' or ' link to ')
    end

    local wrong, groups, byKey = {}, {}, {}
    for _, entry in ipairs(entries) do
        local meant = byName[baseName(entry.target)]
        if meant then
            table.insert(wrong, '* ' .. linksTo(entry) .. entry.target
                .. ' instead of [[' .. meant.page .. ']]')
        else
            local key = mw.language.getContentLanguage():lc(short(entry.target))
            local group = byKey[key]
            if not group then
                group = { name = short(entry.target), total = 0, titles = {} }
                byKey[key] = group
                table.insert(groups, group)
            end
            group.total = group.total + entry.total
            table.insert(group.titles, entry)
        end
    end

    -- Entries arrive most-cited first, so titles within a group already are;
    -- the groups re-rank on their sums. Ties by name, for a stable parse.
    table.sort(groups, function(x, y)
        if x.total ~= y.total then return x.total > y.total end
        return x.name < y.name
    end)

    local missing = {}
    for _, group in ipairs(groups) do
        if #group.titles == 1 then
            local entry = group.titles[1]
            table.insert(missing, '* [[' .. entry.target .. '|' .. group.name .. ']] ('
                .. citedBy(sec, entry.target, entry.total) .. ')')
        else
            local lang = mw.language.getContentLanguage()
            table.insert(missing, '* ' .. group.name .. ' (' .. lang:formatNum(group.total)
                .. ' ' .. sec.nouns .. ')')
            for _, entry in ipairs(group.titles) do
                table.insert(missing, '** ' .. linksTo(entry) .. '[[' .. entry.target .. ']]')
            end
        end
    end

    local out = ''
    if #wrong > 0 then out = out .. '\n\nLinks to fix:\n' .. table.concat(wrong, '\n') end
    if #missing > 0 then
        local styles = frame and frame:extensionTag{ name = 'templatestyles',
            args = { src = 'Module:ProductsByManufacturer/styles.css' } } or ''
        out = out .. '\n\nNo article yet:\n' .. styles .. '<div class="cp-products__unwritten">\n'
            .. table.concat(missing, '\n') .. '\n</div>'
    end
    return out .. '\n'
end

-- ── Render ───────────────────────────────────────────────────────────────────

--- Cards for `rows`, which may be the whole class or only its most built.
local function cards(frame, sec, rows, counts)
    local borrowed = borrowedImages(sec, rows)
    local grid     = PhotoGrid.new()
    for _, row in ipairs(rows) do
        -- The page title carries a disambiguator the product name does not
        -- ("Disk'O (Zamperla product)"), so the card is titled by Name.
        local retired = RETIRED[mw.language.getContentLanguage():lc(row.status or '')]
        grid:add{
            page   = row.page,
            title  = row.name,
            image  = (row.image ~= nil and row.image ~= '') and row.image or borrowed[row.page],
            meta   = subtitle(row),
            foot   = installations(row.page, counts[row.page] or 0),
            status = retired and row.status or nil,
            muted  = retired or nil,
        }
    end
    return grid:render(frame)
end

--- The MOST_BUILT products with the most installations, ties by name.
local function mostBuilt(rows, counts)
    local sorted = {}
    for i, row in ipairs(rows) do sorted[i] = row end
    table.sort(sorted, function(a, b)
        local na, nb = counts[a.page] or 0, counts[b.page] or 0
        if na ~= nb then return na > nb end
        return a.name < b.name
    end)
    local top = {}
    for i = 1, math.min(MOST_BUILT, #sorted) do top[i] = sorted[i] end
    return top
end

--- `lead` is rendered between the heading and the grid. Only the first section
--- that actually renders is given one; see Products.main.
local function section(frame, sec, scope, manufacturer, lead)
    local rows = ProductRoster.forScope(scope, { class = sec.class, fallback = sec.fallback })
    if #rows == 0 then return nil end

    local counts = ProductRoster.installations(rows, sec.class)
    local out = { '\n== ' .. sec.heading .. ' ==\n', lead or '' }
    if #rows > SPLIT_ABOVE then
        table.insert(out, '\n=== Most built ===\n')
        table.insert(out, cards(frame, sec, mostBuilt(rows, counts), counts))
        table.insert(out, '\n=== Full range ===\n')
        table.insert(out, rangeTable(sec, rows, counts))
    else
        table.insert(out, cards(frame, sec, rows, counts))
    end
    table.insert(out, unwrittenNote(frame, sec, ProductRoster.unwritten(scope, rows, sec.class, manufacturer), rows))
    return table.concat(out)
end

function Products.main(frame)
    local args = require('Module:Arguments').getArgs(frame)

    -- A manufacturer scope matches every title reaching the page: a company that
    -- has been renamed or absorbed leaves products behind under the old link.
    local manufacturer = args.manufacturer or mw.title.getCurrentTitle().text
    local scope = Scope.new({ manufacturer = manufacturer })

    -- Under the first heading rather than above it: sitting above, the notice
    -- reads as an aside on the article lead rather than as a note about the
    -- lists it describes.
    local notice = hatnote(NOTICE, { icon = 'WikimediaUI-Notice.svg' })

    local parts = {}
    for _, sec in ipairs(SECTIONS) do
        local rendered = section(frame, sec, scope, manufacturer, #parts == 0 and notice or nil)
        if rendered ~= nil then table.insert(parts, rendered) end
    end

    -- No products credit this manufacturer: render nothing rather than an
    -- empty grid and its notice.
    return table.concat(parts)
end

return Products
