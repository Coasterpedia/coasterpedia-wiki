--[[
    Module:ProductImage — the photo a product borrows from its installations.

    A product is a range, not a thing anyone can photograph: what a reader wants
    to see is one of the units built from it. This picks which one, and picks the
    SAME one everywhere — the product infobox and the manufacturer card grid both
    come through here, so two surfaces cannot show two different photos of one
    product.

    Precedence:
      1. an installation's own |image=, best status first;
      2. the lead photo documented in the Images table, for an installation that
         carries no |image= of its own — Module:ImageGallery owns which photo.
    An editor's explicit choice on an article outranks a derived one, which is
    the same precedence Module:AttractionBrowser applies to a result row.

    Within a tier, status decides (an operating unit shows the product as it
    stands today) and page title breaks the tie — stable rather than meaningful,
    so the photo does not wander between edits.

    Everything here is display-only. Nothing is written back to Cargo: a product's
    Image field stays whatever its own |image= says, and an empty one stays empty,
    so a later manual image simply takes over.

    Products are matched by page title alone, exactly as the installation counts
    in Module:Infobox/product/common are — a product whose count and photo
    disagreed about which installations are its own would be worse than either.
]]

require('strict')

local p          = {}
local cargoUtils = require('Module:CargoUtils')
local schema     = require('Module:ProductSchema')
local cargo      = mw.ext.cargo

--- Installations carrying an |image=, across every product asked for at once.
local MANUAL_LIMIT = 2000
--- Installations considered for a documented photo. Only products that came out
--- of pass 1 empty reach here, so this is a much smaller set of products.
local CANDIDATE_LIMIT = 500
--- Per product, how many candidates are handed to Module:ImageGallery. The list
--- is already in precedence order, so this only bounds the batch — a product
--- whose best five installations have no documented photo either is a product
--- with no photo anywhere near it.
local LEAD_CANDIDATES = 5

--- Which installation best represents the product now. Anything unrecognised —
--- including a blank status — sorts last but still counts: a photo of an unknown
--- unit beats no photo.
local RANKS = {
    ['operating']                  = 1,
    ['standing but not operating'] = 2,
    ['under construction']         = 3,
    ['planned']                    = 4,
    ['in storage']                 = 5,
    ['defunct']                    = 6,
}
local RANK_OTHER = 7

local FIELDS = '_pageTitle=Title,Name=Name,Product=P,Image=Image,Status=Status,Park=Park'

local function emptyToNil(value)
    if value == nil or value == '' then return nil end
    return value
end

local function statusRank(status)
    if emptyToNil(status) == nil then return RANK_OTHER end
    return RANKS[mw.language.getContentLanguage():lc(status)] or RANK_OTHER
end

--- Bare filename, whichever form it arrived in: an article's |image= is bare,
--- Module:ImageGallery hands back a full 'File:' title.
local function bareFile(value)
    local file = emptyToNil(value)
    if file == nil then return nil end
    file = file:gsub('^%s*:?%s*[Ff]ile%s*:%s*', ''):match('^%s*(.-)%s*$')
    return emptyToNil(file)
end

local function candidate(row)
    return {
        title = row.Title,
        name  = emptyToNil(row.Name) or row.Title,
        park  = emptyToNil(row.Park),
        file  = bareFile(row.Image),
        rank  = statusRank(row.Status),
    }
end

local function betterThan(a, b)
    if b == nil then return true end
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.title < b.title
end

--- Rows are per attraction, and one row may answer for several of the products
--- asked about: coasters and rides slash-join their citations into one string
--- (§9 of the project 2 design), water slides hold a list of them (§10.4).
--- Either way only the titles asked for are collected -- the WHERE is a prefix
--- LIKE, so a link to "Volare II" comes back on a query for "Volare".
local function eachCitedProduct(row, wanted, fn)
    for _, target in ipairs(cargoUtils.extractLinkTargets(row.P or '')) do
        if wanted[target] then fn(target) end
    end
end

--- The product clause is rebuilt per table rather than once for the call: a
--- caller may span classes, and only water slides store Product as a list
--- (§10.4), where the operator is HOLDS LIKE and every other spelling is a
--- hard Cargo error rather than an empty result.
local function query(tables, titles, where, limit)
    local rows = {}
    for _, tbl in ipairs(tables) do
        local clause = schema.productMatchClause(tbl, titles)
        if clause ~= nil then
            local result = cargo.query(tbl, FIELDS, {
                where   = clause .. ' AND _pageNamespace = 0' .. (where or ''),
                orderBy = '_pageTitle ASC',
                limit   = limit,
            }) or {}
            for _, row in ipairs(result) do table.insert(rows, row) end
        end
    end
    return rows
end

--- Pass 1 — the best installation that sets its own |image=.
local function manualImages(tables, titles, wanted, found)
    local rows = query(tables, titles,
        ' AND Image IS NOT NULL AND Image != ""', MANUAL_LIMIT)
    for _, row in ipairs(rows) do
        local entry = candidate(row)
        if entry.file ~= nil then
            eachCitedProduct(row, wanted, function(title)
                if betterThan(entry, found[title]) then found[title] = entry end
            end)
        end
    end
end

--- Pass 2 — a documented photo, for the products pass 1 left empty. One Cargo
--- read for the candidates and one batched Module:ImageGallery call for all of
--- them, rather than a lead lookup per product.
local function documentedImages(tables, found, still)
    local stillWanted = {}
    for _, title in ipairs(still) do stillWanted[title] = true end

    local shortlist, names, seen = {}, {}, {}
    for _, row in ipairs(query(tables, still, nil, CANDIDATE_LIMIT)) do
        local entry = candidate(row)
        if entry.file == nil then
            eachCitedProduct(row, stillWanted, function(title)
                local list = shortlist[title] or {}
                shortlist[title] = list
                table.insert(list, entry)
            end)
        end
    end

    for title, list in pairs(shortlist) do
        table.sort(list, betterThan)
        for i = #list, LEAD_CANDIDATES + 1, -1 do list[i] = nil end
        for _, entry in ipairs(list) do
            if not seen[entry.title] then
                seen[entry.title] = true
                table.insert(names, entry.title)
            end
        end
    end
    if #names == 0 then return end

    -- A borrowed photo is decoration: a Cargo failure in the images pipeline must
    -- not take the product page down with it. Same treatment the browser gives
    -- its row thumbnails.
    local ok, imageGallery = pcall(require, 'Module:ImageGallery')
    if not ok then return end
    local gotLeads, leads = pcall(imageGallery.leadFilesFor, names, { kind = 'attraction' })
    if not gotLeads or type(leads) ~= 'table' then return end

    for title, list in pairs(shortlist) do
        for _, entry in ipairs(list) do
            local file = bareFile(leads[entry.title])
            if file ~= nil then
                entry.file = file
                found[title] = entry
                break
            end
        end
    end
end

--- The borrowed photo for many products at once.
---
--- @param opts table   { titles = string[], tables = string[] } — product page
---                     titles, and the attraction tables their installations live
---                     in. A list rather than one name, so a caller spanning more
---                     than one class can ask in a single call.
--- @return table       { [productTitle] = { file, title, name, park, rank } },
---                     absent for a product with no photographed installation.
---                     `file` is a bare filename, never a 'File:' title.
function p.forProducts(opts)
    local titles = opts and opts.titles or {}
    local tables = opts and opts.tables or {}
    if #titles == 0 or #tables == 0 then return {} end

    local wanted, unique = {}, {}
    for _, title in ipairs(titles) do
        if emptyToNil(title) ~= nil and not wanted[title] then
            wanted[title] = true
            table.insert(unique, title)
        end
    end
    if #unique == 0 then return {} end

    local found = {}
    manualImages(tables, unique, wanted, found)

    local still = {}
    for _, title in ipairs(unique) do
        if found[title] == nil then table.insert(still, title) end
    end
    if #still > 0 then documentedImages(tables, found, still) end

    return found
end

--- The borrowed photo for one product page.
--- @return table|nil  as one value of p.forProducts
function p.forProduct(title, tables)
    if emptyToNil(title) == nil then return nil end
    return p.forProducts({ titles = { title }, tables = tables })[title]
end

--- What the photo is of. A product's image slot shows a unit somewhere, and
--- saying which one is the difference between a photograph and a stock picture.
--- The park is the installation's own wikitext, already linked.
--- @return string|nil
function p.caption(entry)
    if entry == nil then return nil end
    local link = '[[' .. entry.title .. '|' .. entry.name .. ']]'
    if entry.park == nil then return link end
    return link .. ' at ' .. entry.park
end

return p
