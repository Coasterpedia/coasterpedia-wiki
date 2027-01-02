--[[
    Module:Product variant table — {{Product variant table}} (§5.2 of the project
    2 design).

    Reads the variant rows this page declared and renders them as one comparison.
    The nameless base row is skipped: it is not a configuration an editor chose.

    One template for all three classes: unlike the variant infoboxes, this declares
    no Cargo table, so nothing here has to be tripled. The class is detected from
    which variant table holds this page's rows; |class= overrides it.

    Layout flips on variant count — transposed at three or fewer, variants as rows
    above — because a wide table cannot sit beside the infobox float column.
    |layout=rows or |layout=transposed overrides it.

    Each variant also shows its units on Coasterpedia, from Module:VariantTally,
    split into the product infobox's buckets so the figures add up to its own.
    Installations recording no variant, or one no block declares, get rows of
    their own for the same reason.
]]

require('strict')

local Table   = {}
local common  = require('Module:Infobox/common')
local schema  = require('Module:ProductSchema')
local schemaState = require('Module:SchemaState')
local fuzzyDate = require('Module:FuzzyDate')
local hatnote = require('Module:Hatnote')._hatnote
local cargoUtils   = require('Module:CargoUtils')
local Counts       = require('Module:Counts')
local Scope        = require('Module:Scope')
local VariantTally = require('Module:VariantTally')
local productCommon = require('Module:Infobox/product/common')
local cargo   = mw.ext.cargo

local TRANSPOSE_LIMIT = 3

local UNSAVED_MESSAGE = 'Variants appear here once the page is saved.'

local UNITS_NOTE = 'The unit columns count the articles whose Product field links to this'
    .. ' page, by the variant each records. Unknown counts those that record none.'
    .. ' To correct a count, edit that article\'s infobox.'

-- kind drives both the Cargo fields requested and how a cell renders.
local COLUMN = {
    Height           = { label = 'Height',              kind = 'length'  },
    Drop_Height      = { label = 'Tallest drop',        kind = 'length'  },
    Track_Length     = { label = 'Track length',        kind = 'length'  },
    Length           = { label = 'Length',              kind = 'length'  },
    Diameter         = { label = 'Diameter',            kind = 'length'  },
    Diff_Elevation   = { label = 'Elevation difference', kind = 'length' },
    Speed            = { label = 'Speed',               kind = 'speed'   },
    Max_Weight       = { label = 'Maximum weight',      kind = 'weight'  },
    Max_Weight_Per_Tube = { label = 'Max weight per tube', kind = 'weight' },
    Angle            = { label = 'Steepest drop',       kind = 'scalar', unit = '°' },
    Bank_Angle       = { label = 'Bank angle',          kind = 'scalar', unit = '°' },
    GForce           = { label = 'G-Force',             kind = 'scalar', unit = " ''g''" },
    Sweep            = { label = 'Sweep',               kind = 'scalar' },
    Track_Inversions = { label = 'Track inversions',    kind = 'scalar' },
    Rider_Inversions = { label = 'Rider inversions',    kind = 'scalar' },
    Number_Of_Slides = { label = 'Slides',              kind = 'scalar' },
    Riders_Train     = { label = 'Riders per train',    kind = 'scalar' },
    Riders_Hour      = { label = 'Riders per hour',     kind = 'scalar' },
    Riders_Tube      = { label = 'Riders per tube',     kind = 'list'    },
    Cabins           = { label = 'Cabins',              kind = 'scalar' },
    Capacity         = { label = 'Capacity',            kind = 'text'    },
    Duration         = { label = 'Duration',            kind = 'text'    },
    Cost             = { label = 'Cost',                kind = 'text'    },
    Power            = { label = 'Power',               kind = 'text'    },
    Introduced       = { label = 'Introduced',          kind = 'date'    },
    Discontinued     = { label = 'Discontinued',        kind = 'date'    },
    Area             = { label = 'Area',                kind = 'dimensions',
                         fields = { 'Dimension1', 'Dimension2' } },
}

local ORDER = {
    coaster = {
        'Height', 'Drop_Height', 'Speed', 'Track_Length', 'Track_Inversions',
        'Rider_Inversions', 'Angle', 'Bank_Angle', 'GForce', 'Riders_Train',
        'Riders_Hour', 'Capacity', 'Duration', 'Area', 'Cost', 'Power',
        'Introduced', 'Discontinued',
    },
    ride = {
        'Height', 'Diameter', 'Speed', 'Sweep', 'Cabins', 'Riders_Train',
        'Riders_Hour', 'Capacity', 'Duration', 'Area', 'Cost', 'Power',
        'Introduced', 'Discontinued',
    },
    ['water slide'] = {
        'Number_Of_Slides', 'Diameter', 'Length', 'Height', 'Drop_Height', 'Diff_Elevation',
        'Angle', 'Max_Weight', 'Max_Weight_Per_Tube', 'Riders_Tube', 'Riders_Hour', 'Capacity',
        'Duration', 'Area', 'Cost', 'Power', 'Introduced', 'Discontinued',
    },
}

-- ── Cells ────────────────────────────────────────────────────────────────────

local UNITS = {
    length = { metric = 'm', imperial = 'ft' },
    speed  = { metric = 'km/h', imperial = 'mph' },
    weight = { metric = 'kg', imperial = 'lb' },
}

local function unitFor(kind, system)
    local entry = UNITS[kind]
    return entry and entry[system] or nil
end

local function nonEmpty(v)
    if v == nil or v == '' then return nil end
    return v
end

--- The date as the reader should see it, and an ISO day to sort it by. The
--- EDTF column, where the table has one, also holds the uncertain dates the
--- Date column leaves empty.
local function dateCell(field, row)
    local edtf = nonEmpty(row[field .. '_EDTF'])
        or fuzzyDate.fromCargo(row[field], row[field .. '__precision'])
    local text = edtf and fuzzyDate.format(edtf)
    if not text then return nil end
    return text, nonEmpty(row[field .. '_Earliest']) or nonEmpty(row[field .. '_Latest'])
        or nonEmpty(row[field])
end

--- nil when the variant has no value for this column; otherwise the cell's
--- wikitext and, for a date or a count, its sort key. A count of none is nil,
--- as the infobox leaves an empty bucket blank.
local function cell(col, row, system)
    if col.kind == 'count' then
        local n = row.tally and Counts.sum(row.tally, col.statuses) or 0
        if n == 0 then return nil end
        return mw.language.getContentLanguage():formatNum(n), n
    end
    if col.kind == 'opened' then
        local date = row.tally and row.tally.firstOpened
        if date == nil then return nil end
        return date:sub(1, 4), date
    end
    if col.kind == 'date' then return dateCell(col.field, row) end
    if col.kind == 'list' then
        -- A list field reads back joined by its declared delimiter.
        local values = cargoUtils.splitList(row[col.field], '#')
        if #values == 0 then return nil end
        table.sort(values, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
        return table.concat(values, ', '), tonumber(values[1])
    end
    if col.kind == 'dimensions' then
        return common.get_dimensions(row.Dimension1, row.Dimension2,
            system == 'imperial')
    end
    local value = row[col.field]
    if value == nil or value == '' then return nil end
    if col.kind == 'length' then return common.get_length(value, unitFor('length', system)) end
    if col.kind == 'speed'  then return common.get_speed(value, unitFor('speed', system)) end
    if col.kind == 'weight' then return common.get_weight(value, unitFor('weight', system)) end
    if col.kind == 'scalar' then return common.get_scalar(value, col.unit) end
    return value
end

-- ── Query ────────────────────────────────────────────────────────────────────

--- A date column reads its precision too, and its EDTF and bounds once
--- Module:SchemaState lists them and the table holding them is live. Asked for
--- any earlier, the unknown field kills the whole query.
local function dateFields(tbl, field)
    local fields = { field, field .. '__precision' }
    if schemaState.isAdded(tbl, field .. '_EDTF') and schemaState.readsNew(tbl, field .. '_EDTF') then
        table.insert(fields, field .. '_EDTF')
        table.insert(fields, field .. '_Earliest')
        table.insert(fields, field .. '_Latest')
    end
    return fields
end

local function columnsFor(class)
    local cols = {}
    for _, field in ipairs(ORDER[class]) do
        local def = COLUMN[field]
        if def then
            local col = { field = field, label = def.label, kind = def.kind,
                unit = def.unit, fields = def.fields }
            if def.kind == 'date' then
                col.fields = dateFields(schema.CLASSES[class].variant, field)
            end
            table.insert(cols, col)
        end
    end
    return cols
end

--- After the specifications: what was built, not what was offered.
local function statColumns()
    local cols = {}
    for _, bucket in ipairs(productCommon.UNIT_BUCKETS) do
        table.insert(cols, { label = bucket.label, kind = 'count', statuses = bucket.statuses })
    end
    table.insert(cols, { label = 'First opened', kind = 'opened' })
    return cols
end

--- Each declared variant's units, and rows for the installations built to a
--- value no block declares or to none, so every unit is counted somewhere.
local function attachTallies(class, rows)
    local page = mw.title.getCurrentTitle().text
    local titles = cargoUtils.findAllTitlesForPage(page)
    if not titles or #titles == 0 then titles = { page } end
    local scope = Scope.new({ product = page }):withTitles(page, titles)
    local tally = VariantTally.forProduct(schema.CLASSES[class].attraction, scope, titles)

    local declared = {}
    for _, row in ipairs(rows) do
        declared[row.Variant_Name] = true
        row.tally = tally[row.Variant_Name]
    end
    local extras = {}
    for value in pairs(tally) do
        if value ~= '' and not declared[value] then table.insert(extras, value) end
    end
    table.sort(extras)
    for _, value in ipairs(extras) do
        table.insert(rows, { Variant_Name = value, tally = tally[value], recorded = true })
    end
    if tally[''] then
        table.insert(rows, { Variant_Name = "''Unknown''", tally = tally[''], recorded = true })
    end
end

local CLASS_ORDER = { 'coaster', 'ride', 'water slide' }

local WHERE = ' AND Variant_Name IS NOT NULL'

--- The first variant table holding a named row. Three COUNT(*) probes at worst.
local function detectClass(id)
    for _, class in ipairs(CLASS_ORDER) do
        local result = cargo.query(schema.CLASSES[class].variant, 'COUNT(*)=N', {
            where = '_pageID = ' .. id .. WHERE,
        })
        if (tonumber(result[1] and result[1].N) or 0) > 0 then return class end
    end
end

local function fetch(class, columns, id)
    local fields = { 'Variant_Name', 'Variant_Group', 'Units' }
    for _, col in ipairs(columns) do
        for _, f in ipairs(col.fields or { col.field }) do
            table.insert(fields, f)
        end
    end
    return cargo.query(schema.CLASSES[class].variant, table.concat(fields, ','), {
        where   = '_pageID = ' .. id .. WHERE,
        orderBy = 'Variant_Group, Variant_Name',
        limit   = 100,
    })
end

--- §5.2: a column renders only if some variant populates it. Never a coverage
--- threshold — this table is the only place the figure exists.
local function populated(columns, rows)
    local kept = {}
    for _, col in ipairs(columns) do
        for _, row in ipairs(rows) do
            local system = row.Units == 'imperial' and 'imperial' or 'metric'
            if cell(col, row, system) ~= nil then
                table.insert(kept, col)
                break
            end
        end
    end
    return kept
end

-- ── Render ───────────────────────────────────────────────────────────────────

--- A recorded value is not a variant row, so nothing links to it.
local function nameCell(node, row)
    if not row.recorded then node:attr('id', mw.uri.anchorEncode(row.Variant_Name)) end
    node:wikitext(row.Variant_Name)
end

local function caption(html, group)
    if group ~= nil and group ~= '' then
        html:tag('caption'):addClass('variantTable__group'):wikitext(group)
    end
end

--- Variants as rows, sortable within the group.
local function renderRows(columns, rows, group)
    local html = mw.html.create('table'):addClass('wikitable sortable variantTable')
    caption(html, group)
    local head = html:tag('tr')
    head:tag('th'):wikitext('Variant')
    for _, col in ipairs(columns) do head:tag('th'):wikitext(col.label) end

    for _, row in ipairs(rows) do
        local tr = html:tag('tr')
        nameCell(tr:tag('th'):attr('scope', 'row'), row)
        local system = row.Units == 'imperial' and 'imperial' or 'metric'
        for _, col in ipairs(columns) do
            local text, sortKey = cell(col, row, system)
            local td = tr:tag('td'):wikitext(text or '—')
            if sortKey then td:attr('data-sort-value', sortKey) end
            if col.kind == 'count' then td:addClass('variantTable__count') end
        end
    end
    return html
end

--- Fields as rows, variants as columns. Not sortable — there is nothing to sort.
local function renderTransposed(columns, rows, group)
    local html = mw.html.create('table'):addClass('wikitable variantTable')
    caption(html, group)
    local head = html:tag('tr')
    head:tag('th'):wikitext('')
    for _, row in ipairs(rows) do nameCell(head:tag('th'), row) end

    for _, col in ipairs(columns) do
        local tr = html:tag('tr')
        tr:tag('th'):attr('scope', 'row'):wikitext(col.label)
        for _, row in ipairs(rows) do
            local system = row.Units == 'imperial' and 'imperial' or 'metric'
            tr:tag('td'):wikitext((cell(col, row, system)) or '—')
        end
    end
    return html
end

--- One block per group; ungrouped variants form an unlabelled block.
local function blocks(rows)
    local out, index = {}, {}
    for _, row in ipairs(rows) do
        local group = row.Variant_Group or ''
        if index[group] == nil then
            table.insert(out, { group = group, rows = {} })
            index[group] = out[#out]
        end
        table.insert(index[group].rows, row)
    end
    return out
end

function Table.main(frame)
    local args = require('Module:Arguments').getArgs(frame)

    -- No _pageID before the first save, so the rows do not exist yet (§7).
    local id = mw.title.getCurrentTitle().id
    if id == 0 then
        return hatnote(UNSAVED_MESSAGE, { icon = 'WikimediaUI-Notice.svg' })
    end

    local class = args.class
    if class == nil or schema.CLASSES[class] == nil then class = detectClass(id) end
    if class == nil then return '' end

    local columns = columnsFor(class)
    local rows    = fetch(class, columns, id)
    if #rows == 0 then return '' end

    attachTallies(class, rows)
    for _, col in ipairs(statColumns()) do table.insert(columns, col) end

    -- Chosen across every variant, so the blocks stay comparable.
    columns = populated(columns, rows)
    local showsUnits = false
    for _, col in ipairs(columns) do
        if col.kind == 'count' then showsUnits = true end
    end

    -- One decision for the page: blocks that flipped apart would look unrelated.
    local layout = args.layout
    if layout ~= 'rows' and layout ~= 'transposed' then
        layout = #rows <= TRANSPOSE_LIMIT and 'transposed' or 'rows'
    end

    local parts = {}
    for _, block in ipairs(blocks(rows)) do
        local html = layout == 'transposed'
            and renderTransposed(columns, block.rows, block.group)
            or renderRows(columns, block.rows, block.group)
        table.insert(parts, tostring(html))
    end

    if showsUnits then table.insert(parts, hatnote(UNITS_NOTE)) end

    return frame:extensionTag({
        name = 'templatestyles',
        args = { src = 'Module:Product variant table/styles.css' },
    }) .. table.concat(parts)
end

return Table
