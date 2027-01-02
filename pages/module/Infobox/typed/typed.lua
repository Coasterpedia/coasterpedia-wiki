--[[
	Module:Infobox/typed — typed infobox field engine.

	A deferred two-walk pipeline. Leaf field calls append declarations and return
	opaque handles; a single engine pass then handles all concerns in order (store
	walk: validation, resolution, Cargo, TemplateData; render walk: HTML). Append
	order equals call order throughout, which removes field-ordering permutation
	bugs. The engine has a dual terminal: the TemplateData path stops before the
	Cargo flush and render. A keyed projection (infobox._resolved) exposes resolved
	values (with unit-canonical numerics) for Module:Infobox/tiered to read back.
]]

require('strict')

local Typed       = {}
local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local cargo      = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local common     = require('Module:Infobox/common')
local unitConv   = require('Module:UnitConverter')
local yesno      = require('Module:Yesno')
local schemaState = require('Module:SchemaState')
local fuzzyDate  = require('Module:FuzzyDate')

local ibHandleMeta = {}

local function makeHandle(index)
    return setmetatable({ __ibHandle = index }, ibHandleMeta)
end

local function isHandle(v)
    return type(v) == 'table' and getmetatable(v) == ibHandleMeta
end
Typed._isHandle = isHandle

function methodtable._ibAppend(self, decl)
    local reg = self._registry
    reg[#reg + 1] = decl
    return makeHandle(#reg)
end

function methodtable._ibResolve(self, item)
    if isHandle(item) then
        return self:_ibRenderDecl(self._registry[item.__ibHandle])
    end
    if type(item) == 'table' then
        local parts = {}
        for _, sub in ipairs(item) do parts[#parts + 1] = self:_ibResolve(sub) end
        return table.concat(parts)
    end
    if item == nil then return '' end
    return tostring(item)
end

function methodtable._ibRenderDecl(self, decl)
    if decl._html ~= nil then return decl._html end
    local html
    if decl.render then
        html = decl.render(self, decl)
    elseif decl.kind == 'section' then
        html = self:_ibRenderSection(decl)
    elseif decl.kind == 'column' then
        html = self:_ibRenderColumn(decl)
    else
        html = decl.html or ''
    end
    decl._html = html
    return html
end

function methodtable._ibDrain(self, bodyFn)
    return self:_ibAppend({
        placed = true,
        store  = function(self, decl)
            local base = self._base
            local before = #base.entries
            bodyFn()
            local parts = {}
            for i = before + 1, #base.entries do
                parts[#parts + 1] = base.entries[i]
                base.entries[i] = nil
            end
            decl.drainedHtml = table.concat(parts)
        end,
        render = function(self, decl)
            return decl.drainedHtml or ''
        end,
    })
end

local function resolveChildren(self, children)
    local out = {}
    for _, item in ipairs(children) do out[#out + 1] = self:_ibResolve(item) end
    return out
end

function methodtable._ibRenderSection(self, decl)
    local opts = decl.opts
    local resolved = resolveChildren(self, decl.children)
    local newOpts = {}
    for k, v in pairs(opts) do
        if k ~= 'content' and k ~= 'autoColumns' then newOpts[k] = v end
    end
    if decl.autoColumns then
        local count = 0
        for _, s in ipairs(resolved) do if s ~= '' then count = count + 1 end end
        if     count == 1 then newOpts.col = 1
        elseif count == 2 then newOpts.col = 2
        elseif count == 4 then newOpts.col = 2
        else                    newOpts.col = opts.col or 3 end
    end
    newOpts.content = table.concat(resolved)
    return self._base:renderSection(newOpts, true)
end

function methodtable._ibRenderColumn(self, decl)
    local opts = decl.opts
    local resolved = resolveChildren(self, decl.children)
    return self._base:renderColumn({
        content = table.concat(resolved),
        class   = opts.class,
        narrow  = opts.narrow,
    })
end

function methodtable._ibDeferLeaf(self, buildFn)
    return self:_ibAppend({
        placed = false,
        store  = function(self, decl)
            local r = buildFn(self)
            for k, v in pairs(r) do decl[k] = v end

            if decl.key ~= nil then
                self._resolved[decl.key] = {
                    label   = decl.itemOpts and decl.itemOpts.label or nil,
                    number  = decl.number,
                    unit    = decl.unit,
                    unitLong    = decl.unitLong,
                    convertable = decl.convertable,
                    display = type(decl.data) == 'string' and decl.data or nil,
                    present = decl.present,

                    canonical = decl.canonical,
                    raw       = decl.raw,
                }
            end
        end,
        render = function(self, decl)
            if decl.suppressed then return '' end

            if not decl.inRun and decl.key ~= nil
                and self._heroShown and self._heroShown[decl.key] then
                return ''
            end
            local o = {}
            if decl.itemOpts then for k, v in pairs(decl.itemOpts) do o[k] = v end end
            local data = decl.data
            if decl.resolveData then data = self:_ibResolve(data) end
            o.data = data
            return self._base:renderItem(o)
        end,
    })
end

local function sanitize(value)
    if value == nil then return nil, nil end
    value = value:gsub('%c', '')
    if value:find('UNIQ%-%-%a+%-%x+%-QINU') then
        return nil,
            'Move citations to the article body. An infobox field can’t hold' ..
            ' a reference or some templates.'
    end
    value = mw.text.trim(value)
    return value ~= '' and value or nil, nil
end
Typed._sanitize = sanitize

-- Cargo list delimiter for renderCategories' list mode. Storage-only: numbered
-- params in, one list field out, so no editor ever types it.
local LIST_DELIM   = '#'
local DUP_CATEGORY = '[[Category:Pages with duplicate infobox values]]'
local UNREADABLE_DATE_CATEGORY  = '[[Category:Pages with unreadable infobox dates]]'
local NONSTANDARD_DATE_CATEGORY = '[[Category:Pages with non-standard infobox dates]]'
local DATES_OUT_OF_ORDER_CATEGORY = '[[Category:Pages with infobox dates out of order]]'

--- Idempotent — a maintenance category emitted from two slots lands once.
function methodtable._addCategory(self, cat)
    for _, existing in ipairs(self._categories) do
        if existing == cat then return end
    end
    table.insert(self._categories, cat)
end

local function deriveFieldName(label)
    label = label:gsub('<[^>]+>', '')
    label = label:gsub('(%a)([%a]*)', function(first, rest)
        return first:upper() .. rest:lower()
    end)
    label = label:gsub('[ %-]+', '_')
    label = label:gsub('[^%w_]', '')
    return label
end
Typed._deriveFieldName = deriveFieldName

-- Display units come in two registers, { short, long }. An inline item is
-- dense and reads as a figure — "30.5 m" — while a hero cell's sub-line is a
-- caption under a big number and reads as words — "metres tall". Same
-- measurement either way; only the wording differs, and the UnitSelect gadget
-- converts both (its table maps short to short and long to long, so a
-- conversion never switches register).
local DISPLAY_UNITS = {
    length       = { metric = { 'm',    'metres'       }, imperial = { 'ft',  'feet'   } },
    length_small = { metric = { 'cm',   'centimetres'  }, imperial = { 'in',  'inches' } },
    speed        = { metric = { 'km/h', 'km/h'         }, imperial = { 'mph', 'mph'    } },
    weight       = { metric = { 'kg',   'kg'           }, imperial = { 'lb',  'lb'     } },
}

---@return string|nil short  unit for inline display
---@return string|nil long   unit for a hero sub-line
local function resolveDisplayUnit(units, unitType)
    local entry = DISPLAY_UNITS[unitType]
    if entry == nil then return nil, nil end
    local pair = (units == 'imperial') and entry.imperial or entry.metric
    return pair[1], pair[2]
end

local function metricTarget(unitType)
    if unitType == 'length' or unitType == 'length_small' then return 'meters' end
    if unitType == 'speed'  then return 'km/h' end
    if unitType == 'weight' then return 'kg'   end
end

local function validateNumeric(value, label, allowNone, allowZero)
    if value == nil then return nil, nil end
    if allowNone and mw.ustring.lower(value) == 'none' then return '0', nil end
    local stripped = value:gsub('%s+', '')
    local num = tonumber(stripped)
    if num == nil then
        return nil, string.format('"%s" isn’t a number. Use numbers only.', value)
    end
    -- Reached only where "none" isn't accepted, so the hint never offers it.
    if num == 0 and not allowNone and not allowZero then
        return nil, 'This can’t be zero. If you don’t know the figure, or it doesn’t apply, leave it blank.'
    end
    return stripped, nil
end
Typed._validateNumeric = validateNumeric

-- Cargo stores these as VARCHAR($wgCargoDefaultStringBytes, 300 here). A longer
-- value does not truncate: it fails the INSERT, and the page loses its whole
-- row, silently, on every save (Walt Disney World Swan & Dolphin's three-link
-- website kept the park out of Amusement_Parks).
local VARCHAR_TYPES = {
    ['String'] = true, ['Wikitext string'] = true, ['Page'] = true,
    ['File'] = true, ['URL'] = true, ['Email'] = true,
}
local CARGO_STRING_LIMIT = 300

function methodtable._cargo(self, field, value, cargoType)
    if not self._cargoConfig then return end
    -- A column a table's rebuild adds stays out of #cargo_declare until that
    -- table is building (Module:SchemaState): cpCargoRebuild --create builds the
    -- replacement from the declaration exactly as it stands.
    local tbl = self._cargoConfig.table
    if schemaState.isAdded(tbl, field) and not schemaState.storesNew(tbl, field) then return end
    -- Too long for its column: report it and store the rest of the row without
    -- it, rather than lose the row. A list checks each member.
    if type(value) == 'string' then
        local typeName = cargoType or 'String'
        local delim, base = typeName:match('^List %((.-)%) of (.+)$')
        if VARCHAR_TYPES[base or typeName] then
            local parts = delim and cargoUtils.splitList(value, delim) or { value }
            for _, part in ipairs(parts) do
                if mw.ustring.len(part) > CARGO_STRING_LIMIT then
                    self:_error(field, string.format(
                        'Shorten this to %d characters or fewer. Anything longer is left '
                        .. 'out of the page\'s data.', CARGO_STRING_LIMIT))
                    value = nil
                    break
                end
            end
        end
    end
    if not self._fieldSeen[field] then
        table.insert(self._fields, { field = field, type = cargoType or 'String' })
        self._fieldSeen[field] = true
    end
    self._data[field] = value
end

function methodtable._error(self, label, message)
    table.insert(self._errors, { label = label, message = message })
end

--- Raise a data issue from a per-type module, for a rule no render option
--- carries.
function methodtable.addIssue(self, label, message)
    self:_error(label, message)
end

--- Returns Cargo's own output. It reports whether the table is declared and not
--- yet created, and rejects the whole declaration when a field name is invalid —
--- discarding it makes both invisible on the template page.
function methodtable._flushDeclare(self)
    local cfg = self._cargoConfig
    if cfg.noDeclare then return '' end

    local parts = { '{{#cargo_declare:_table=', cfg.table }
    if cfg.parent then
        table.insert(parts, '|_parentTables=')
        table.insert(parts, cfg.parent)
    end
    for _, entry in ipairs(self._fields) do
        table.insert(parts, '|')
        table.insert(parts, entry.field)
        table.insert(parts, '=')
        table.insert(parts, entry.type)
    end
    table.insert(parts, '}}')
    return mw.getCurrentFrame():preprocess(table.concat(parts))
end

function methodtable._flushStore(self)
    cargo.store(self._cargoConfig.table, self._data)
end

--- Attaches this instance to a child table it writes rows into (§10.3).
---
--- Cargo takes one #cargo_declare per template page, so a template that already
--- declares its own table cannot also declare the child's — the child is
--- declared by a template of its own and ATTACHED here. The attach is what makes
--- Recreate data walk this template's pages as well, so rows written from here
--- survive a rebuild even though the declaring template is never transcluded.
--- Registered whether or not the page contributes rows, so the attachment is
--- unconditional on the template page.
function methodtable._childTable(self, name)
    if not self._cargoConfig then return end
    if self._childTables[name] then return end
    self._childTables[name] = true
    table.insert(self._childTables, name)
end

--- Public form of _childTable, for a template that stores into a table another
--- template declares — the synthesised base-variant row (§4.3), or any noDeclare
--- instance. Call it on the instance whose render output REACHES THE PAGE: an
--- instance rendered only to flush its row discards its output, and the attach
--- with it.
function methodtable.attachTable(self, name)
    self:_childTable(name)
end

--- Public form of _childRow, for a module that fills a child table's rows
--- itself: pass the row as a render's childRow and the render writes its
--- validated value into it, beside or instead of the parent row. Stored only
--- on ns0, after every render has run.
function methodtable.addChildRow(self, name, data)
    self:_childRow(name, data)
end

--- The Water_Slide_Components schema (§10.3), shared by the infobox that writes
--- the rows and the template that declares the table, so the two cannot drift.
function Typed.componentFields(productField, variantField)
    return {
        { field = 'Ordering', type = 'Integer' },
        -- Wikitext string, matching every other Product column in the system, so
        -- one CargoUtils.buildWikilinkMatchClause serves them all. A Page field
        -- would query more cheaply but would make Product mean something
        -- different here than in Roller_Coasters / Rides / Water_Slides.
        { field = productField or 'Product', type = 'Wikitext string' },
        { field = variantField or 'Product_Variant', type = 'String' },
    }
end

--- Declare-only output for a child table's own template page: the
--- #cargo_declare and nothing else. No infobox is rendered and no row is ever
--- stored — the template exists solely to give the table a declaration site,
--- and is never transcluded in an article.
function Typed.declareTable(frame, name, fields)
    if mw.title.getCurrentTitle().namespace ~= 10 then return '' end
    local box = Typed:new({ frame = frame, cargo = { table = name } })
    for _, entry in ipairs(fields) do
        box:_cargo(entry.field, nil, entry.type)
    end
    return box:_flushDeclare() or ''
end

--- One row for a child table, held until the render flushes. A single #invoke
--- writes its own row plus N children this way; each child row is its own
--- cargo.store call against the same table.
function methodtable._childRow(self, name, data)
    if not self._cargoConfig then return end
    table.insert(self._childRows, { table = name, data = data })
end

function methodtable._flushChildAttaches(self)
    local out = {}
    for _, name in ipairs(self._childTables) do
        table.insert(out, mw.getCurrentFrame():preprocess(
            '{{#cargo_attach:_table=' .. name .. '}}'))
    end
    return table.concat(out)
end

function methodtable._flushChildStores(self)
    for _, row in ipairs(self._childRows) do
        cargo.store(row.table, row.data)
    end
end

function methodtable._renderErrorSection(self)
    local items = {}
    for _, err in ipairs(self._errors) do
        table.insert(items, self._base:renderItem({
            label = err.label, data = err.message,
            class = 'infobox__item--warning',
        }))
    end
    table.insert(self._categories, '[[Category:Pages with infobox data issues]]')
    -- A mask in currentColor, so it takes the section title's warning colour.
    local icon = require('Module:Icon').render({
        icon = 'WikimediaUI-Alert.svg', size = '16px', mask = true,
        class = 'infobox__alert-icon',
    })
    self._base:renderSection({
        title = icon .. 'Data issues', content = table.concat(items),
        class = 'infobox__section--warning', collapsible = true, open = true,
    })
end

function methodtable._registerParam(self, opts)
    if not opts.param then return end
    for _, existing in ipairs(self._params) do
        if existing.param == opts.param then return end
    end
    local sv = nil
    if opts.suggestedvalues then
        sv = {}
        for i, v in ipairs(opts.suggestedvalues) do sv[i] = v end
    end
    local aliases = nil
    if opts.aliases then
        aliases = {}
        for i, v in ipairs(opts.aliases) do aliases[i] = v end
    end
    table.insert(self._params, {
        param = opts.param, label = opts.label, description = opts.description,
        tdType = opts.tdType or 'line', required = opts.required or false,
        suggested = opts.suggested or false, deprecated = opts.deprecated,
        aliases = aliases, example = opts.example, suggestedvalues = sv,
        default = opts.default,
    })
end

local function deriveLabel(opts)
    if opts.label then return opts.label end
    if opts.param then
        local l = opts.param:gsub('_', ' ')
        return l:sub(1, 1):upper() .. l:sub(2)
    end
    return nil
end

--- The first of `param` and its aliases the invocation actually supplied — the
--- same precedence resolveValue applies, for callers that need a raw arg without
--- rendering it (the upload-subject payload).
local function firstArg(args, param, aliases)
    if not args then return nil end
    if param and args[param] ~= nil then return args[param] end
    for _, alias in ipairs(aliases or {}) do
        if args[alias] ~= nil then return args[alias] end
    end
    return nil
end

local function resolveValue(self, opts, tdType)
    if opts.param ~= nil then
        local label = deriveLabel(opts)
        self:_registerParam({
            param = opts.param, label = label, description = opts.description,
            tdType = tdType or 'line', required = opts.required,
            suggested = opts.suggested, deprecated = opts.deprecated,
            aliases = opts.aliases, example = opts.example,
            suggestedvalues = opts.suggestedvalues,
            default = opts.default,
        })
        local raw = self._frameArgs and self._frameArgs[opts.param] or nil

        if raw == nil and opts.aliases then
            for _, alias in ipairs(opts.aliases) do
                raw = self._frameArgs and self._frameArgs[alias] or nil
                if raw ~= nil then break end
            end
        end

        local fromDefault = false
        if raw == nil and opts.default ~= nil then
            raw = tostring(opts.default)
            fromDefault = true
        end
        if opts.required and raw == nil
                and mw.title.getCurrentTitle().namespace == 0 then
            self:_error(label or opts.param, '|' .. opts.param .. '= is required')
        end

        if opts.strictValues and opts.suggestedvalues and raw ~= nil
                and not fromDefault then
            local rawLower = mw.ustring.lower(mw.text.trim(raw))
            local found = false
            for _, sv in ipairs(opts.suggestedvalues) do
                if mw.ustring.lower(sv) == rawLower then found = true; break end
            end
            if not found then
                local msg
                if #opts.suggestedvalues <= 10 then
                    msg = string.format('"%s" is not a recognised value. Expected one of: %s.',
                        raw, table.concat(opts.suggestedvalues, ', '))
                else
                    msg = string.format('"%s" is not a recognised value.', raw)
                end
                self:_error(label or opts.param, msg)
            end
        end
        return raw
    end
    return opts.value
end

function methodtable.getParam(self, key)
    return self._frameArgs and self._frameArgs[key] or nil
end

function methodtable.templatedata(self)

    for _, decl in ipairs(self._registry) do
        if decl.store then decl.store(self, decl) end
    end
    local params, paramOrder = {}, {}
    for _, p in ipairs(self._params) do
        table.insert(paramOrder, p.param)
        local entry = { type = p.tdType or 'unknown' }
        if p.label       then entry.label       = p.label       end
        if p.description then entry.description = p.description end
        if p.required    then entry.required    = true          end
        if p.suggested   then entry.suggested   = true          end
        if p.deprecated  then entry.deprecated  = p.deprecated  end
        if p.aliases and #p.aliases > 0 then entry.aliases = p.aliases end
        if p.example then entry.example = p.example end
        if p.default ~= nil then entry.default = tostring(p.default) end
        if p.suggestedvalues and #p.suggestedvalues > 0 then
            entry.suggestedvalues = p.suggestedvalues
        end
        params[p.param] = entry
    end
    local td = {}
    if self._description then td.description = self._description end
    td.format = '{{_\n|____________ = _\n}}\n'
    td.params = params; td.paramOrder = paramOrder
    return mw.text.jsonEncode(td, mw.text.JSON_PRETTY)
end

function methodtable.renderInfobox(self, explicitContent)

    for _, decl in ipairs(self._registry) do
        if decl.store then decl.store(self, decl) end
    end

    local output
    if explicitContent ~= nil then

        self._base.entries = {}
        if #self._errors > 0 then self:_renderErrorSection() end
        local errHtml = table.concat(self._base.entries)
        self._base.entries = {}
        output = self._base:renderInfobox(errHtml .. self:_ibResolve(explicitContent))
    else

        local parts = {}
        for _, decl in ipairs(self._registry) do
            if decl.placed then parts[#parts + 1] = self:_ibRenderDecl(decl) end
        end
        local rootsHtml = table.concat(parts)
        self._base.entries = {}
        if #self._errors > 0 then self:_renderErrorSection() end
        local errHtml = table.concat(self._base.entries)
        self._base.entries = {}
        output = self._base:renderInfobox(rootsHtml .. errHtml)
    end
    if self._logo then
        output = output .. string.format('[[File:%s|200px|center|class=infobox_logo]]', self._logo)
    end
    if #self._categories > 0 then output = output .. table.concat(self._categories) end
    if self._cargoConfig then
        local ns = mw.title.getCurrentTitle().namespace
        if ns == 10 then
            output = output .. (self:_flushDeclare() or '') .. (self:_flushChildAttaches() or '')
        elseif ns == 0 then
            self:_flushStore()
            self:_flushChildStores()
        end
    end
    return output
end

function methodtable.renderVideoSection(self)
    if #self._videos == 0 then return end
    local frame = mw.getCurrentFrame()
    local title = #self._videos == 1 and 'Video' or 'Videos'
    local videoHtml = ''
    for _, v in ipairs(self._videos) do
        videoHtml = videoHtml .. frame:callParserFunction(
            '#ev', { 'youtube', id = v, width = '100%', autoResize = 'true' })
    end
    self._base:renderSection({
        title = title,
        class = 'infobox__section--actions infobox__section--hasBackground infobox__video',
        collapsible = true, open = false, content = videoHtml,
    })
end

local passthroughCompose = {
    'renderLinkButton', 'formatRange', 'tableToCommaList', 'addUnitIfExists',
}
for _, name in ipairs(passthroughCompose) do
    methodtable[name] = function(self, ...)
        return self._base[name](self._base, ...)
    end
end

local passthroughInsert = {
    'renderMap', 'renderIndicator', 'renderFooter', 'renderFooterButton',
}
for _, name in ipairs(passthroughInsert) do
    methodtable[name] = function(self, ...)
        return self._base[name](self._base, ...)
    end
end

function methodtable.renderColumn(self, data)
    local content
    if type(data) == 'table' and not isHandle(data) then
        content = data.content
    else
        content = data
    end
    local children
    if isHandle(content) then
        children = { content }
    elseif type(content) == 'table' then
        children = content
    elseif content ~= nil then
        children = { content }
    else
        children = {}
    end
    local opts = (type(data) == 'table' and not isHandle(data)) and data or {}
    return self:_ibAppend({
        kind     = 'column',
        opts     = { class = opts.class, narrow = opts.narrow },
        children = children,
        placed   = false,
    })
end

function methodtable.renderMessage(self, data, noInsert)
    if noInsert then
        return self._base:renderMessage(data, true)
    end
    return self:_ibDrain(function() self._base:renderMessage(data) end)
end

function methodtable.renderSection(self, opts, bypass)
    local content = (type(opts) == 'table') and opts.content or nil
    local contentIsList = (type(content) == 'table') and not isHandle(content)
    local children
    if contentIsList then
        children = content
    elseif content ~= nil then
        children = { content }
    else
        children = {}
    end
    return self:_ibAppend({
        kind        = 'section',
        opts        = opts,
        children    = children,
        autoColumns = (type(opts) == 'table' and opts.autoColumns and contentIsList) or false,
        placed      = not bypass,
    })
end

function methodtable.renderItem(self, opts, content)
    if type(opts) == 'string' then
        opts = { label = opts, data = content }; content = nil
    end
    return self:_ibDeferLeaf(function(self)
        local label = deriveLabel(opts)

        local displayData = opts.value ~= nil and opts.value or opts.data
        if opts.storeCargo ~= false then
            local cargoField = opts.cargoField or (label and deriveFieldName(label))
            if cargoField then
                local rawValue = resolveValue(self, opts, opts.tdType or 'line')
                local cargoValue = nil
                if rawValue ~= nil then
                    local cleaned, err = sanitize(rawValue)
                    if err then self:_error(label or '', err)
                    else
                        cargoValue = cleaned

                        if opts.value == nil then displayData = cleaned end
                    end
                elseif opts.storeCargo == true and opts.data ~= nil then
                    cargoValue = opts.data
                end
                self:_cargo(cargoField, cargoValue, opts.cargoType or 'Wikitext string')
                if opts.childRow then opts.childRow[cargoField] = cargoValue end
            end
        elseif opts.childRow then
            -- Stored only in the child row: no parent column, so no issue of
            -- its own to raise either; a value that fails sanitising is left out.
            local cargoField = opts.cargoField or (label and deriveFieldName(label))
            local rawValue = resolveValue(self, opts, opts.tdType or 'line')
            if cargoField and rawValue ~= nil then
                local cleaned, err = sanitize(rawValue)
                if not err then opts.childRow[cargoField] = cleaned end
            end
        end

        local resolveData = isHandle(displayData)
            or (type(displayData) == 'table' and not isHandle(displayData))
        return {
            itemOpts = {
                label = label, desc = opts.desc, class = opts.class,
                tooltip = opts.tooltip, icon = opts.icon, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan,
                link = opts.link, page = opts.page,
            },
            data = displayData, resolveData = resolveData,
            key = opts.key or opts.param,
        }
    end)
end

function methodtable.renderImage(self, opts)
    if type(opts) == 'string' then return self._base:renderImage(opts) end
    local file
    if opts.param ~= nil then
        self:_registerParam({
            param = opts.param, label = opts.label or 'Image',
            description = opts.description, tdType = 'wiki-file-name',
            required = opts.required, suggested = opts.suggested, example = opts.example,
        })
        file = self._frameArgs and self._frameArgs[opts.param] or nil
    else
        file = opts.file
    end
    if opts.cargoField then
        local cleaned, err = sanitize(file)
        if err then self:_error(opts.cargoField, err)
        else self:_cargo(opts.cargoField, cleaned, 'File') end
    end

    local captionDisplay = nil
    if not self._captionStored then
        local captionValue
        if opts.caption_param ~= nil then
            self:_registerParam({
                param = opts.caption_param, label = opts.caption_label or 'Image caption',
                description = opts.caption_description, tdType = 'line',
                suggested = opts.caption_suggested, example = opts.caption_example,
            })
            captionValue = self._frameArgs and self._frameArgs[opts.caption_param] or nil
        else
            captionValue = opts.caption
        end
        local cleaned, err = sanitize(captionValue)
        if err then self:_error('Caption', err)
        else self:_cargo('Caption', cleaned, 'Wikitext string'); captionDisplay = cleaned end
        self._captionStored = true
    end
    -- Surfaces 1 & 2: the primary image slot auto-promotes a documented photo
    -- when the article carries no manual image=, rides the "+N photos" lightbox
    -- chip, and becomes a lightbox trigger itself (clicking it opens the overlay
    -- on that photo rather than MediaWiki's MultimediaViewer). Promotion and the
    -- overlay hooks are display-only — the Cargo store above wrote the MANUAL
    -- value only, so a derived lead is never fed back into the record. Content
    -- namespace only; the gather is the same memoised read
    -- Module:ImageGallery.gallery uses.
    -- Which slot is "the primary one" is subject_kind or showPlaceholder, NOT
    -- showPlaceholder alone: a type can decline the grey placeholder and still
    -- belong to the images pipeline (coaster, ride and water slide all do), and
    -- gating on the placeholder alone silently took promotion, the chip and the
    -- upload payload down with it. subject_kind marks exactly the slots that
    -- take part; image2/image3 never carry either flag.
    local displayFile, imageOpts, subjectPayload = file, {}, nil
    local uploadPayload = nil
    if (opts.showPlaceholder or opts.subject_kind)
            and mw.title.getCurrentTitle().namespace == 0 then
        local imageGallery = require('Module:ImageGallery')
        local page = mw.title.getCurrentTitle().prefixedText
        -- The manual value goes in, not the resolved one: the slot has to know
        -- whether the image on screen is a hand-set file that is not among the
        -- subject's own documented photos, because it then joins the lightbox set
        -- and the chip's count. A park showing a photo of one of its rides is the
        -- case this exists for.
        local slot = imageGallery.infoboxSlot(page, file)
        if displayFile == nil then displayFile = slot.leadFile end
        if opts.subject_kind then
            -- The upload-subject payload is emitted on EVERY typed page now, not
            -- only photoless ones. It does double duty:
            --   • it threads the clean subject name to the gallery (Surface 3),
            --     which shows "Boomerang" rather than the page title;
            --   • it is what the gallery's "Upload a photo" header button reads
            --     to open the in-place wizard on a page that already has photos.
            -- Emitting it costs a park resolve; the trigger gadget simply finds
            -- no triggers to bind on a page that has none.
            uploadPayload = imageGallery.uploadSubject({
                page    = page,
                kind    = opts.subject_kind,
                -- A literal for a type whose display name is not a plain param
                -- (a park's comes off its name history); a param name otherwise.
                name    = opts.subject_name
                    or (opts.subject_name_param
                        and (self._frameArgs and self._frameArgs[opts.subject_name_param]))
                    or nil,
                parkRaw = opts.subject_park_param
                    and (self._frameArgs and self._frameArgs[opts.subject_park_param]) or nil,
                -- The showman/owner of a travelling or standalone attraction, from
                -- the type's own owner param (|operator= is its deprecated alias,
                -- and the two store one value). Threaded so an in-place upload
                -- records the photo's `operator=` exactly as the full wizard's
                -- no-park search does; ImageGallery decides whether it applies.
                ownerRaw = opts.subject_owner_param
                    and firstArg(self._frameArgs, opts.subject_owner_param,
                        opts.subject_owner_aliases) or nil,
                -- |location=, which is what tells an unlinked park param apart from
                -- a showman written into it ("Travelling").
                locationRaw = opts.subject_location_param
                    and (self._frameArgs and self._frameArgs[opts.subject_location_param])
                    or nil,
            })
            -- The in-slot PROMPT stays the rare case: only when the subject has
            -- no documented photo AND the slot itself is empty. That is what
            -- keeps the affordance meaningful rather than on every infobox.
            if slot.total == 0 and displayFile == nil then
                imageOpts.prompt = imageGallery.uploadPrompt()
            end
        end
        if displayFile ~= nil and slot.total >= 1 then
            imageOpts.chip = slot.chip
            -- Mark the displayed image a lightbox trigger. The gadget resolves
            -- this file to its place in the set, and a hand-set image has been
            -- adopted into that set precisely so it has one. Normalised through
            -- ImageGallery rather than prefixed here: manual params are bare
            -- names, may be underscored or wikilinked, and the payload's title
            -- has to match this one exactly or the lookup misses. A moved file's
            -- old name would miss, so the set's own title for it comes first.
            local leadTitle = (file ~= nil and slot.manualTitle)
                or imageGallery.fileTitle(displayFile) or displayFile
            imageOpts.class = 'imageLightboxLead'
            imageOpts.attrs = { ['data-lightbox-file'] = leadTitle }
            -- Emit the whole-subject payload alongside, so the chip and lead
            -- trigger open the lightbox even with no {{Image gallery}} on the
            -- page. '' after the first infobox on the page has claimed it.
            subjectPayload = imageGallery.subjectPayload(page, file)
        end
    end

    -- Nothing set by hand and nothing documented against this page: a type may
    -- still know where to borrow a photo from (a product takes one from an
    -- installation built to it — Module:ProductImage). A function, so the lookup
    -- it costs is only paid by a page that has no image of its own; it returns
    -- the file and, optionally, a caption saying what the borrowed photo shows.
    -- Display-only, like the promotion above: the Cargo store wrote the manual
    -- value, so a borrowed file never becomes the page's own record.
    if displayFile == nil and opts.fallback ~= nil then
        local borrowed, borrowedCaption = opts.fallback()
        if borrowed ~= nil then
            displayFile = borrowed
            if captionDisplay == nil then captionDisplay = borrowedCaption end
        end
    end

    -- A slot with nothing to show still has to leave the payload on the page.
    -- It is not part of the image: it describes the SUBJECT, and every upload
    -- trigger on the page reads it — including the gallery's empty-state prompt
    -- lower down, which is the one surface that exists precisely because there is
    -- no photo to put here. Returning before this is what left the in-place
    -- wizard with no subject on exactly the pages that most need it: the types
    -- that decline the grey placeholder (coaster, ride, water slide) and have no
    -- photo yet.
    if displayFile == nil and not opts.showPlaceholder then
        if uploadPayload and uploadPayload ~= '' then
            table.insert(self._base.entries, uploadPayload)
        end
        return ''
    end
    -- Alt text names what the photo is of. The caption, shown just below,
    -- says what it shows, so the alt doesn't repeat it.
    imageOpts.alt = opts.alt or mw.title.getCurrentTitle().text
    local result = self._base:renderImage(displayFile, imageOpts)
    if subjectPayload and subjectPayload ~= '' then
        table.insert(self._base.entries, subjectPayload)
    end
    -- Read page-wide by the wizard's trigger gadget, so it rides along with the
    -- infobox rather than with any one trigger — the empty gallery prompt lower
    -- down reads the same copy.
    if uploadPayload and uploadPayload ~= '' then
        table.insert(self._base.entries, uploadPayload)
    end
    if captionDisplay ~= nil then
        local captionEl = tostring(
            mw.html.create('div')
                :addClass('infobox__caption')
                :wikitext(captionDisplay))
        table.insert(self._base.entries, captionEl)
    end
    return result
end

-- The tables that store Module:Travelling's answer as LocationKind / OnLoan
-- (migration/rebuild-2026-10.md A1).
local LOCATION_KIND_TABLES = {
    Roller_Coasters = true, Rides = true, Water_Slides = true,
    Roller_Coaster_Past_Locations = true,
}

function methodtable.renderHeader(self, opts)
    local title
    if opts.param ~= nil then
        local label = deriveLabel(opts) or 'Name'
        self:_registerParam({
            param = opts.param, label = label, description = opts.description,
            tdType = 'line', required = opts.required,
            suggested = opts.suggested, example = opts.example,
        })
        title = self._frameArgs and self._frameArgs[opts.param] or nil
        if opts.required and title == nil
                and mw.title.getCurrentTitle().namespace == 0 then
            self:_error(label, '|' .. opts.param .. '= is required')
        end
    else
        -- title path: the caller resolved the name itself (an attraction reads
        -- it off the name history, where the current name is the
        -- highest-numbered param, not a single |name=). registerHistory owns
        -- the TemplateData, so only the runtime required check belongs here.
        title = opts.title
        if opts.required and title == nil
                and mw.title.getCurrentTitle().namespace == 0 then
            self:_error(opts.label or 'Name',
                '|' .. (opts.requiredParam or 'name') .. '= is required')
        end
    end

    local storedName = nil
    if title then
        local cleaned, err = sanitize(title)
        if err then self:_error('Name', err) else storedName = cleaned end
    end
    self:_cargo('Name', storedName, 'String')

    local nameSortKey = storedName
        and (storedName:match('^[Tt]he%s+(.+)') or storedName)
        or nil
    self:_cargo('Name_sortKey', nameSortKey, 'String')

    if opts.park_param or opts.location_param or opts.country_param then
        local tdV = require('Module:Infobox/values')

        local function storeLocParam(paramName, field, label, desc, sv, suggested)
            if paramName == nil then return end
            self:_registerParam({
                param = paramName, label = label, description = desc,
                tdType = 'line', suggested = suggested or false, suggestedvalues = sv,
            })
            local raw = self._frameArgs and self._frameArgs[paramName] or nil
            if raw ~= nil then
                local cleaned, err = sanitize(raw)
                if err then self:_error(label, err); cleaned = nil end
                self:_cargo(field, cleaned, 'Wikitext string')
            else
                self:_cargo(field, nil, 'Wikitext string')
            end
        end

        storeLocParam(opts.park_param,     'Park',     'Park',
            'Amusement park where this attraction is located. Include a wikilink.', nil, true)
        storeLocParam(opts.location_param, 'Location', 'Location',
            'Location of the attraction, excluding state (US) and country.', nil, true)
        storeLocParam(opts.state_param,    'State',    'State',
            'US state where the park is located.', tdV.state, true)
        storeLocParam(opts.country_param,  'Country',  'Country',
            'Country where the park is located. Drives location categories and the flag icon.',
            tdV.country, true)

        -- Where it is, decided once by Module:Travelling (DR-006) and stored, so
        -- a query reads the answer instead of restating the rule in SQL.
        -- Attraction tables only: a park's header passes the same params, and
        -- Amusement_Parks has no such column.
        if self._cargoConfig and LOCATION_KIND_TABLES[self._cargoConfig.table] then
            local args  = self._frameArgs or {}
            local owner = opts.owner_param and args[opts.owner_param] or nil
            for _, alias in ipairs(opts.owner_aliases or {}) do
                if owner == nil then owner = args[alias] end
            end
            local where = require('Module:Travelling').classify(
                opts.park_param and args[opts.park_param] or nil, owner,
                opts.location_param and args[opts.location_param] or nil)
            self:_cargo('LocationKind', where.kind, 'String')
            self:_cargo('OnLoan', where.onLoan and '1' or '0', 'Boolean')
        end
    end

    local headerImage = nil
    if opts.image_param ~= nil then
        self:_registerParam({
            param = opts.image_param, label = 'Image',
            description = 'Lead image for this page. Filename only, no File: prefix.',
            tdType = 'wiki-file-name', suggested = true,
        })
        local raw = self._frameArgs and self._frameArgs[opts.image_param] or nil
        if raw ~= nil then
            local cleaned, err = sanitize(raw)
            if err then self:_error('Image', err) else headerImage = cleaned end
        end
        self:_cargo('Image', headerImage, 'File')
    end

    local subtitle
    if opts.subtitle == false then
        subtitle = nil
    elseif opts.subtitle ~= nil then
        subtitle = opts.subtitle
    elseif opts.park_param ~= nil then
        local park     = self._frameArgs and self._frameArgs[opts.park_param]     or nil
        -- The travelling showman standing in for a park, or who a park has it on
        -- loan from. owner_aliases carries the deprecated names (|operator=).
        local owner = opts.owner_param
            and firstArg(self._frameArgs, opts.owner_param, opts.owner_aliases) or nil
        local location = opts.location_param
            and (self._frameArgs and self._frameArgs[opts.location_param] or nil) or nil
        local state    = opts.state_param
            and (self._frameArgs and self._frameArgs[opts.state_param]    or nil) or nil
        local country  = opts.country_param
            and (self._frameArgs and self._frameArgs[opts.country_param]  or nil) or nil
        -- A park-less ride that travels or is stored still names its showman.
        -- Which it is comes from Module:Travelling (DR-006).
        local parkless = park == nil
            and require('Module:Travelling').classify(nil, owner, location).kind or nil
        if park ~= nil or parkless == 'travelling' or parkless == 'storage' then
            subtitle = common.get_attraction_subheading(park, owner, location, state, country)
        else
            local parts = {}
            if location then table.insert(parts, location) end
            if state    then table.insert(parts, require('Module:Country handler').stateLink(state)) end
            if country  then table.insert(parts, '[[' .. country .. ']]') end
            subtitle = #parts > 0 and table.concat(parts, ', ') or nil
        end
    end

    local badge = opts.badge
    if badge == nil and opts.country_param ~= nil then
        local country = self._frameArgs and self._frameArgs[opts.country_param] or nil
        if country then
            badge = '[[File:' .. country .. '.svg|link=' .. country .. '|alt=' .. country .. '|45px]]'
        end
    end

    local headerStatus = opts.status
    if opts.status_param ~= nil then
        local statusRaw = resolveValue(self, {
            param           = opts.status_param,
            label           = 'Status',
            description     = opts.status_description,
            required        = opts.status_required,
            suggested       = opts.status_suggested,
            suggestedvalues = opts.status_suggestedvalues,
            strictValues    = opts.status_strictValues,
        }, 'line')
        local cleaned, serr = sanitize(statusRaw)
        if serr then self:_error('Status', serr) end
        local storeVal = cleaned
        if storeVal ~= nil then
            storeVal = cargoUtils.extractLinkTarget(storeVal) or storeVal
        end
        self:_cargo('Status', storeVal, 'String')
        -- The hero tier reads status here to decide whether an opening year is
        -- worth a slot. Without it every coaster read as not operating.
        self._resolved.status = { raw = storeVal, present = storeVal ~= nil }
        if cleaned ~= nil then
            headerStatus = require('Module:Status').get_pill(cleaned)
        end
    end

    return self._base:renderHeader({
        title    = title,
        subtitle = subtitle,
        badge    = badge,
        status   = headerStatus,
    })
end

local function numFrom(v)
    if v == nil then return nil end
    return tonumber((tostring(v):gsub(',', '')):match('%-?%d+%.?%d*') or '')
end

--- Store one date (migration/rebuild-2026-10.md A9). The Date column takes only
--- an exact date, or for now a certain year of Opening; anything else would reach
--- Cargo's own parser, which stores nothing or invents a day. Where
--- Module:SchemaState lists `<field>_EDTF` for this table, the EDTF and its
--- bounds go beside it, so "1989 or earlier" is kept too. A date the Manual of
--- Style spells differently is stored and raised; one that can't be read is
--- raised and left out.
---@return table|nil  Module:FuzzyDate's result
--- The date pairs that must run in order: an attraction or park's opening and
--- closing, a product or variant's introduction and discontinuation.
local DATE_ORDER = {
    Opened = { 'start', 'Closed' }, Closed = { 'end', 'Opened' },
    Introduced = { 'start', 'Discontinued' }, Discontinued = { 'end', 'Introduced' },
}
local DATE_WORDS = {
    Opened = 'opening', Closed = 'closing',
    Introduced = 'introduction', Discontinued = 'discontinued',
}

--- Raise an end date that is certainly before its start: the latest the end
--- can be is earlier than the earliest the start can be. "Closed 1997" on
--- "Opened c. 2004" is wrong; "Closed 1990s" on "Opened 1995" may not be, so
--- it is left alone. Runs when the second of a pair is stored.
function methodtable._checkDateOrder(self, field, label, parsed)
    local pair = DATE_ORDER[field]
    if not pair then return end
    self._runDates = self._runDates or {}
    self._runDates[field] = { parsed = parsed, label = label }
    local other = self._runDates[pair[2]]
    if not other then return end
    local start, finish = other, self._runDates[field]
    local startField, endField = pair[2], field
    if pair[1] == 'start' then
        start, finish = finish, other
        startField, endField = field, pair[2]
    end
    local from, to = start.parsed.earliest, finish.parsed.latest
    if from and to and to < from then
        self:_error(finish.label, string.format(
            'The %s date (%s) is before the %s date (%s). Check both against '
            .. 'the sources and correct the one that is wrong.',
            DATE_WORDS[endField], fuzzyDate.format(finish.parsed.edtf) or finish.parsed.edtf,
            DATE_WORDS[startField], fuzzyDate.format(start.parsed.edtf) or start.parsed.edtf))
        self:_addCategory(DATES_OUT_OF_ORDER_CATEGORY)
    end
end

--- The year a planned opening certainly falls in, when its month isn't known:
--- "Late 2028" is 2028. Used only until Opening has its EDTF beside it to keep
--- the whole date (Module:SchemaState): without the year the article is listed
--- as having no date at all. nil for "2026 or later", "2027-2029" and an
--- approximate date.
local function certainYear(parsed)
    if not (parsed.earliest and parsed.latest) or parsed.edtf:find('[~?]') then return nil end
    local year = parsed.earliest:sub(1, 4)
    return year == parsed.latest:sub(1, 4) and year or nil
end

function methodtable._storeDate(self, label, field, cleaned)
    local parsed, problem, readable = fuzzyDate.parse(cleaned)
    if problem then
        self:_error(label, problem)
        self:_addCategory(readable and NONSTANDARD_DATE_CATEGORY or UNREADABLE_DATE_CATEGORY)
    end
    if not field then return parsed end
    if parsed then self:_checkDateOrder(field, label, parsed) end
    local tbl = self._cargoConfig and self._cargoConfig.table
    local exact = parsed and parsed.cargo or nil
    if parsed and not exact and field == 'Opening'
        and not (tbl and schemaState.isAdded(tbl, 'Opening_EDTF')
            and schemaState.storesNew(tbl, 'Opening_EDTF')) then
        exact = certainYear(parsed)
    end
    self:_cargo(field, exact, 'Date')
    if tbl and schemaState.isAdded(tbl, field .. '_EDTF') then
        self:_cargo(field .. '_EDTF', parsed and parsed.edtf or nil, 'String')
        self:_cargo(field .. '_Earliest', parsed and parsed.earliest or nil, 'Date')
        self:_cargo(field .. '_Latest', parsed and parsed.latest or nil, 'Date')
    end
    return parsed
end

function methodtable.renderDate(self, opts)
    return self:_ibDeferLeaf(function(self)
        local label = deriveLabel(opts)
        local value = resolveValue(self, opts, 'date')
        local field = opts.cargoField or (label and deriveFieldName(label))
        local itemOpts = { label = label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        local cleaned, err = sanitize(value)
        if err then
            self:_error(label, err); self:_cargo(field, nil, 'Date')
            return { itemOpts = itemOpts, data = nil, present = false,
                key = opts.key or opts.param }
        end
        local parsed = self:_storeDate(label, field, cleaned)
        local stored = parsed and parsed.cargo or nil

        local year = stored ~= nil and stored:match('(%d%d%d%d)') or nil
        return { itemOpts = itemOpts, data = cleaned, present = cleaned ~= nil,
            key = opts.key or opts.param, number = year,

            canonical = numFrom(year) }
    end)
end

local function formatWithCommas(s)
    return s:gsub('(%d+)(%.?%d*)', function(int, dec)
        return int:reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '') .. dec
    end)
end

local function renderNumericCore(self, opts, unitType, displayFn)
    return self:_ibDeferLeaf(function(self)
        local label = deriveLabel(opts)
        local field = opts.cargoField or (label and deriveFieldName(label))
        local units = opts.units or (self._frameArgs and self._frameArgs['units'])
        local value = resolveValue(self, opts, 'number')
        local stored, display, number, unit, unitLong = nil, nil, nil, nil, nil
        local cleaned, sanErr = sanitize(value)
        if sanErr then
            self:_error(label, sanErr)
        elseif cleaned ~= nil then
            local valErr
            stored, valErr = validateNumeric(cleaned, label, opts.allowNone)
            if valErr then self:_error(label, valErr); stored = nil
            elseif opts.allowNone and stored == '0' then display = 'None'
            else
                unit, unitLong = resolveDisplayUnit(units, unitType)
                number  = formatWithCommas(cleaned)
                -- Group the number before it is wrapped, never after: the
                -- display string is markup now, and formatWithCommas would
                -- happily "group" digits inside an attribute.
                display = displayFn(number, unit)
            end
        end
        local store = opts.storeCargo ~= false
        if store then self:_cargo(field, stored, 'Float') end
        if opts.childRow then opts.childRow[field] = stored end
        local metricVal
        if opts.metric then
            metricVal = stored ~= nil
                and unitConv.switchUnit(stored, units, metricTarget(unitType), true) or nil
            if store then self:_cargo(field .. '_Metric', metricVal, 'Float') end
            if opts.childRow then opts.childRow[field .. '_Metric'] = metricVal end
        end
        return {
            itemOpts = { label = label, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
            data = display, number = number, unit = unit, unitLong = unitLong,
            present = display ~= nil,
            -- A real measurement in a unit the gadget knows how to switch —
            -- the flag a hero cell checks before offering itself for
            -- conversion. renderScalar's units ('°', "''g''") never set it.
            convertable = unit ~= nil,
            key = opts.key or opts.param,

            canonical = numFrom(metricVal) or numFrom(stored),
        }
    end)
end

local function renderScalar(self, opts, cargoType)
    return self:_ibDeferLeaf(function(self)
        local label = deriveLabel(opts)
        local field = opts.cargoField or (label and deriveFieldName(label))
        local value = resolveValue(self, opts, 'number')
        local itemOpts = { label = label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        local store = opts.storeCargo ~= false
        local cleaned, sanErr = sanitize(value)
        if sanErr then
            self:_error(label, sanErr)
            if store then self:_cargo(field, nil, cargoType) end
            return { itemOpts = itemOpts, data = nil, present = false }
        end
        local stored, valErr = validateNumeric(cleaned, label, false, opts.allowZero)
        if valErr then self:_error(label, valErr); stored = nil end
        if stored ~= nil and cargoType == 'Integer' then
            local n = tonumber(stored)
            if n % 1 ~= 0 then
                self:_error(label, string.format('"%s" must be a whole number.', stored))
                stored = nil
            else
                stored = tostring(math.floor(n))
            end
        end
        if store then self:_cargo(field, stored, cargoType) end
        if opts.childRow then opts.childRow[field] = stored end
        local display = cleaned ~= nil
            and common.get_scalar(formatWithCommas(cleaned), opts.unit) or nil
        return {
            itemOpts = itemOpts, data = display, present = display ~= nil,
            number = cleaned ~= nil and formatWithCommas(cleaned) or nil, unit = opts.unit,
            key = opts.key or opts.param,

            canonical = numFrom(stored),
        }
    end)
end

function methodtable.renderInteger(self, opts) return renderScalar(self, opts, 'Integer') end
function methodtable.renderFloat(self, opts)   return renderScalar(self, opts, 'Float')   end

function methodtable.renderLength(self, opts)
    local unitType = (opts.small or opts.unitType == 'length_small')
        and 'length_small' or 'length'
    return renderNumericCore(self, opts, unitType, common.get_length)
end

function methodtable.renderSpeed(self, opts)
    return renderNumericCore(self, opts, 'speed', common.get_speed)
end

function methodtable.renderWeight(self, opts)
    return renderNumericCore(self, opts, 'weight', common.get_weight)
end

function methodtable.renderStatus(self, opts)
    return self:_ibDeferLeaf(function(self)
        local field = opts.cargoField or 'Status'
        local value = resolveValue(self, opts, 'line')
        local itemOpts = { label = opts.label or 'Status', row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        local cleaned, err = sanitize(value)
        if err then
            self:_error(opts.label or 'Status', err); self:_cargo(field, nil, 'String')
            return { itemOpts = itemOpts, data = nil, present = false,
                key = opts.key or opts.param }
        end
        local stored = cleaned
        if stored ~= nil then stored = cargoUtils.extractLinkTarget(stored) or stored end
        self:_cargo(field, stored, 'String')
        local display = cleaned and require('Module:Status').get_status(cleaned) or nil
        return { itemOpts = itemOpts, data = display, present = display ~= nil,
            key = opts.key or opts.param,

            raw = stored }
    end)
end

function methodtable.renderBool(self, opts)
    return self:_ibDeferLeaf(function(self)
        local label = deriveLabel(opts)
        local field = opts.cargoField or (label and deriveFieldName(label))
        local itemOpts = { label = label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        local value
        if opts.param ~= nil then
            self:_registerParam({
                param = opts.param, label = opts.label, description = opts.description,
                tdType = 'line', required = opts.required, suggested = opts.suggested,
                deprecated = opts.deprecated, aliases = opts.aliases, example = opts.example,
                suggestedvalues = opts.suggestedvalues or { 'yes', 'no' },
            })
            value = self._frameArgs and self._frameArgs[opts.param] or nil
            if opts.required and value == nil
                    and mw.title.getCurrentTitle().namespace == 0 then
                self:_error(label or opts.param, '|' .. opts.param .. '= is required')
            end
        else
            value = opts.value
        end
        local cleaned, err = sanitize(value)
        if err then self:_error(label, err); self:_cargo(field, nil, 'Boolean')
            return { suppressed = true, present = false } end
        if cleaned == nil then self:_cargo(field, nil, 'Boolean')
            return { suppressed = true, present = false } end
        local result = yesno(cleaned, 'invalid')
        if result == 'invalid' then
            self:_error(label, 'Expected "yes" or "no".')
            self:_cargo(field, nil, 'Boolean')
            return { suppressed = true, present = false }
        end
        self:_cargo(field, cleaned, 'Boolean')
        if result == true then
            return { itemOpts = itemOpts, data = 'Yes', present = true }
        end
        return { suppressed = true, present = false }
    end)
end

function methodtable.renderCoord(self, opts)
    local field = opts.cargoField or 'Coord'
    local lat, long
    if opts.lat_param ~= nil then
        self:_registerParam({
            param = opts.lat_param, label = opts.lat_label or 'Coordinates (latitude)',
            description = opts.lat_description
                or 'Latitude in decimal degrees, e.g. 51.3906. Negative south of the equator.',
            tdType = 'line', suggested = opts.suggested,
        })
        lat = self._frameArgs and self._frameArgs[opts.lat_param] or nil
    else lat = opts.lat end
    if opts.long_param ~= nil then
        self:_registerParam({
            param = opts.long_param, label = opts.long_label or 'Coordinates (longitude)',
            description = opts.long_description
                or 'Longitude in decimal degrees, e.g. -0.7186. Negative west of Greenwich.',
            tdType = 'line', suggested = opts.suggested,
        })
        long = self._frameArgs and self._frameArgs[opts.long_param] or nil
    else long = opts.long end
    self:_cargo(field, common.processCoord(lat, long), 'Coordinates')
    if opts.primary ~= false and lat ~= nil and long ~= nil then
        common.setCoordIndicator(lat, long, self._base)
    elseif opts.primary ~= false and opts.mapGap and self._frameArgs then
        -- No coordinate: the chip's slot holds Add coordinates instead, when
        -- the park's "missing coordinates" line would list this attraction.
        common.setCoordGap(self._frameArgs, opts.mapGap, self._base)
    end
    if opts.additional then
        for i, pair in ipairs(opts.additional) do
            local addField = field .. (i + 1)
            local addLat, addLong
            if pair.lat_param ~= nil then
                -- The extra pairs are real parameters, so they are registered
                -- like the primary one: without this they store to Cargo but
                -- never reach TemplateData or paramOrder.
                self:_registerParam({
                    param = pair.lat_param,
                    label = pair.lat_label or string.format('Coordinates %d (latitude)', i + 1),
                    description = pair.lat_description or opts.additional_lat_description,
                    tdType = 'line', suggested = pair.suggested,
                })
                self:_registerParam({
                    param = pair.long_param,
                    label = pair.long_label or string.format('Coordinates %d (longitude)', i + 1),
                    description = pair.long_description or opts.additional_long_description,
                    tdType = 'line', suggested = pair.suggested,
                })
                addLat  = self._frameArgs and self._frameArgs[pair.lat_param]  or nil
                addLong = self._frameArgs and self._frameArgs[pair.long_param] or nil
            else addLat = pair[1]; addLong = pair[2] end
            if addLat ~= nil and addLong ~= nil then
                self:_cargo(addField, common.processCoord(addLat, addLong), 'Coordinates')
            else self:_cargo(addField, nil, 'Coordinates') end
        end
    end
    return ''
end

function methodtable.renderParkSection(self, opts)
    return self:_ibDeferLeaf(function(self)
        local label = opts.label or 'Section'
        local section, subsection
        if opts.section_param ~= nil then
            self:_registerParam({
                param = opts.section_param, label = opts.section_label or label,
                description = opts.section_description, tdType = 'line',
                suggested = opts.section_suggested, example = opts.section_example,
            })
            section = self._frameArgs and self._frameArgs[opts.section_param] or nil
        else section = opts.section end
        if opts.subsection_param ~= nil then
            self:_registerParam({
                param = opts.subsection_param, label = opts.subsection_label or 'Subsection',
                description = opts.subsection_description, tdType = 'line',
                suggested = opts.subsection_suggested,
            })
            subsection = self._frameArgs and self._frameArgs[opts.subsection_param] or nil
        else subsection = opts.subsection end
        local secClean, secErr = sanitize(section)
        local subClean, subErr = sanitize(subsection)
        if secErr then self:_error(label, secErr) end
        if subErr then self:_error(label, subErr) end
        self:_cargo('Section', secClean, 'Wikitext string')
        self:_cargo('Subsection', subClean, 'Wikitext string')
        local display = common.get_section(secClean, subClean)
        return {
            itemOpts = { label = label, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
            data = display, present = display ~= nil,
        }
    end)
end

--- One slot of a list-mode renderCategories field: validate, then accumulate.
--- Returns the value to render (nil to drop it) and whether it was a duplicate.
--- Closed sets validate; open vocabularies don't — a `type` nobody has used
--- before is not an error, so strictValues is what gates the check.
function methodtable._listSlot(self, opts, label, cleaned, vals, seen)
    if cleaned:find(LIST_DELIM, 1, true) then
        self:_error(label, string.format(
            '"%s" can’t contain "%s", because that character separates the items in a list.', cleaned, LIST_DELIM))
        return nil, false
    end
    local key = mw.ustring.lower(cleaned)
    if opts.strictValues and opts.suggestedvalues then
        local found = false
        for _, sv in ipairs(opts.suggestedvalues) do
            if mw.ustring.lower(sv) == key then found = true; break end
        end
        if not found then
            if #opts.suggestedvalues <= 10 then
                self:_error(label, string.format(
                    '"%s" is not a recognised value. Expected one of: %s.',
                    cleaned, table.concat(opts.suggestedvalues, ', ')))
            else
                self:_error(label, string.format(
                    '"%s" is not a recognised value.', cleaned))
            end
        end
    end
    -- A repeat is an authoring slip, not a second value: flag it, store one.
    if seen[key] then return nil, true end
    seen[key] = true
    table.insert(vals, cleaned)
    return cleaned, false
end

function methodtable.renderCategories(self, opts)
    return self:_ibDeferLeaf(function(self)
        local label = opts.label or 'Type'
        local itemOpts = { label = label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        if opts.paramBase ~= nil then
            local count = opts.count or 1
            -- List mode: numbered slots in, one Cargo list field out. Opt-in on
            -- cargoField — without it the branch keeps writing Category1..N, so
            -- the attraction infoboxes are untouched until their own passes run.
            local listMode = opts.cargoField ~= nil
            local shown, vals, seen = {}, {}, {}
            local dup = false
            for i = 1, count do
                local param   = opts.paramBase .. i
                local tdLabel = i == 1 and label or (label .. ' ' .. i)
                -- only slot 1 shows by default, so a 6-slot field doesn't swamp
                -- the VE dialog; the rest sit under "Add more information"
                local suggested = opts.suggested
                if listMode and i > 1 then suggested = false end
                self:_registerParam({
                    param = param, label = tdLabel, description = opts.description,
                    tdType = 'line',
                    suggested = suggested,
                    -- bare name = slot 1: |class= is what hand-written wikitext
                    -- and every single-value page reads as
                    aliases = (listMode and i == 1) and { opts.paramBase } or nil,
                    -- Both modes: a dropdown is an editing hint, independent of
                    -- whether the slots store as a list or as Category1..N.
                    -- Only strictValues validates, and that is list-mode only.
                    suggestedvalues = opts.suggestedvalues,
                })
                local raw = self._frameArgs and self._frameArgs[param] or nil
                if raw == nil and listMode and i == 1 then
                    raw = self._frameArgs and self._frameArgs[opts.paramBase] or nil
                end
                if raw ~= nil then
                    local cleaned, err = sanitize(raw)
                    if err then self:_error(label, err)
                    elseif cleaned ~= nil then
                        if listMode then
                            local isDup
                            cleaned, isDup = self:_listSlot(opts, tdLabel, cleaned, vals, seen)
                            dup = dup or isDup
                        else
                            self:_cargo('Category' .. i, cleaned, 'Wikitext string')
                        end
                        if cleaned ~= nil then
                            -- Display only: Cargo keeps the raw value.
                            local display = cleaned
                            if opts.linkValues and not display:find('[[', 1, true) then
                                display = '[[' .. display .. ']]'
                            end
                            table.insert(shown, display)
                        end
                    end
                elseif not listMode then
                    self:_cargo('Category' .. i, nil, 'Wikitext string')
                end
            end
            if listMode then
                -- unconditional, and once: an empty product still has to carry the
                -- field into #cargo_declare with its list type, or HOLDS is unusable
                self:_cargo(opts.cargoField,
                    #vals > 0 and table.concat(vals, LIST_DELIM) or nil,
                    opts.cargoType or ('List (' .. LIST_DELIM .. ') of String'))
                if dup then self:_addCategory(opts.dupCategory or DUP_CATEGORY) end
            end
            local list = common.get_list(shown)
            if list == nil then return { suppressed = true, present = false } end
            return { itemOpts = itemOpts, present = true, data = list }
        end
        local values, indices = opts.values or {}, {}
        for i in pairs(values) do if type(i) == 'number' then table.insert(indices, i) end end
        table.sort(indices)
        local shown = {}
        for _, i in ipairs(indices) do
            local val = values[i]
            if val ~= nil then
                local cleaned, err = sanitize(val)
                if err then self:_error(label, err)
                elseif cleaned ~= nil then
                    if opts.storeCargo ~= false then
                        self:_cargo('Category' .. i, cleaned, 'Wikitext string')
                    end
                    table.insert(shown, cleaned)
                end
            end
        end
        local list = common.get_list(shown)
        if list == nil then return { suppressed = true, present = false } end
        return { itemOpts = itemOpts, present = true, data = list }
    end)
end

--- Slot mode (§10.2): numbered product/variant param PAIRS in, two parent list
--- fields plus one child row per component out. A water slide is commonly
--- assembled from several products, each with its own variant, and one
--- product/product_variant pair cannot express that.
---
--- Pairing is by slot index — |product2= and |product_variant2= are one
--- component — never by splitting a string or aligning two list fields
--- positionally, which §3.5's gap-collapse rule would desynchronise. The parent
--- lists deliberately carry no pairing (§10.4): Product keeps slot order for
--- display, Product_Variant is an unordered set for the facet strip, and
--- anything needing the pair joins the child table.
local function renderProductSlots(self, opts)
    local label        = opts.label        or 'Product'
    local productField = opts.productField or 'Product'
    local variantField = opts.variantField or 'Product_Variant'
    local pBase, vBase = opts.product_param, opts.variant_param
    local vLabelBase   = opts.variant_label or 'Product variant'
    local pLabelBase   = opts.product_label or label

    local componentFields = Typed.componentFields(productField, variantField)
    if opts.componentTable then self:_childTable(opts.componentTable) end

    local products, variants, shown = {}, {}, {}
    local seenPair, seenProduct, seenVariant = {}, {}, {}
    local dup, n = false, 0

    for i = 1, opts.count do
        local pParam = pBase .. i
        local vParam = vBase .. i
        local pLabel = i == 1 and pLabelBase or (pLabelBase .. ' ' .. i)
        local vLabel = i == 1 and vLabelBase or (vLabelBase .. ' ' .. i)

        -- Slot 1 alone is suggested and aliased to the bare name, so a
        -- single-product slide reads and authors exactly as it does today.
        self:_registerParam({
            param = pParam, label = pLabel, description = opts.product_description,
            tdType = 'line', example = i == 1 and opts.product_example or nil,
            suggested = i == 1 and opts.product_suggested or false,
            aliases = i == 1 and { pBase } or nil,
        })
        self:_registerParam({
            param = vParam, label = vLabel, description = opts.variant_description,
            tdType = 'line', example = i == 1 and opts.variant_example or nil,
            suggested = i == 1 and opts.variant_suggested or false,
            aliases = i == 1 and { vBase } or nil,
        })

        local rawP = self._frameArgs and self._frameArgs[pParam] or nil
        local rawV = self._frameArgs and self._frameArgs[vParam] or nil
        if i == 1 then
            if rawP == nil then rawP = self._frameArgs and self._frameArgs[pBase] or nil end
            if rawV == nil then rawV = self._frameArgs and self._frameArgs[vBase] or nil end
        end

        local cleanP, pErr = sanitize(rawP)
        local cleanV, vErr = sanitize(rawV)
        if pErr then self:_error(pLabel, pErr); cleanP = nil end
        if vErr then self:_error(vLabel, vErr); cleanV = nil end

        local function rejectDelim(slotLabel, value)
            if value == nil or not value:find(LIST_DELIM, 1, true) then return value end
            self:_error(slotLabel, string.format(
                '"%s" can’t contain "%s", because that character separates the items in a list.',
                value, LIST_DELIM))
            return nil
        end
        cleanP = rejectDelim(pLabel, cleanP)
        cleanV = rejectDelim(vLabel, cleanV)

        if cleanP == nil and cleanV ~= nil then
            -- A variant qualifies a product; with the slot's product missing it
            -- has nothing to attach to and would silently vanish.
            self:_error(vLabel, string.format(
                'Variant "%s" has no product in slot %d. Set |%s=, or move the'
                .. ' variant to the slot holding its product.', cleanV, i, pParam))
        elseif cleanP ~= nil then
            local pairKey = mw.ustring.lower(cleanP) .. '\0' .. mw.ustring.lower(cleanV or '')
            if seenPair[pairKey] then
                -- The same product twice with DIFFERENT variants is a real dual
                -- installation; the same pair twice is an authoring slip.
                dup = true
            else
                seenPair[pairKey] = true
                n = n + 1
                table.insert(shown, { product = cleanP, variant = cleanV })
                local pKey = mw.ustring.lower(cleanP)
                if not seenProduct[pKey] then
                    seenProduct[pKey] = true
                    table.insert(products, cleanP)
                end
                if cleanV ~= nil then
                    local vKey = mw.ustring.lower(cleanV)
                    if not seenVariant[vKey] then
                        seenVariant[vKey] = true
                        table.insert(variants, cleanV)
                    end
                end
                if opts.componentTable then
                    -- The component row carries the editor's own wikitext, the
                    -- same value the parent list and the display hold. keyed off
                    -- the shared schema, so a row can never carry a field name
                    -- the declaration does not have.
                    self:_childRow(opts.componentTable, {
                        [componentFields[1].field] = n,
                        [componentFields[2].field] = cleanP,
                        [componentFields[3].field] = cleanV,
                    })
                end
            end
        end
    end

    -- Unconditional, and once: an empty product still has to carry both fields
    -- into #cargo_declare with their list types, or HOLDS is unusable.
    self:_cargo(productField, #products > 0 and table.concat(products, LIST_DELIM) or nil,
        opts.productType or ('List (' .. LIST_DELIM .. ') of Wikitext string'))
    self:_cargo(variantField, #variants > 0 and table.concat(variants, LIST_DELIM) or nil,
        opts.variantType or ('List (' .. LIST_DELIM .. ') of String'))
    if dup then self:_addCategory(opts.dupCategory or DUP_CATEGORY) end

    local display = common.get_products(shown)
    return {
        itemOpts = { label = label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
        data = display, present = display ~= nil,
        key = opts.key or opts.product_param,
    }
end

function methodtable.renderProduct(self, opts)
    return self:_ibDeferLeaf(function(self)
        -- Opt-in on `count`: without it the single-pair path below is unchanged,
        -- so the coaster and ride callers are untouched.
        if opts.count ~= nil then return renderProductSlots(self, opts) end
        local productField = opts.productField or 'Product'
        local variantField = opts.variantField or 'Product_Variant'
        local label        = opts.label        or 'Product'
        local product, variant
        if opts.product_param ~= nil then
            self:_registerParam({
                param = opts.product_param, label = opts.product_label or label,
                description = opts.product_description, tdType = 'line',
                suggested = opts.product_suggested, example = opts.product_example,
            })
            product = self._frameArgs and self._frameArgs[opts.product_param] or nil
        else product = opts.product end
        if opts.variant_param ~= nil then
            self:_registerParam({
                param = opts.variant_param, label = opts.variant_label or 'Product variant',
                description = opts.variant_description, tdType = 'line',
                suggested = opts.variant_suggested, example = opts.variant_example,
            })
            variant = self._frameArgs and self._frameArgs[opts.variant_param] or nil
        else variant = opts.variant end
        local cleanProduct, pErr = sanitize(product)
        local cleanVariant, vErr = sanitize(variant)
        if pErr then self:_error(label, pErr) end
        if vErr then self:_error(label, vErr) end
        if self._cargoConfig and require('Module:ProductSchema').productIsList(self._cargoConfig.table) then
            -- Product is a list: one member per link, so HOLDS LIKE "%[[X]]%"
            -- matches X and not a product whose name starts with X. Text with
            -- no link is one member.
            local members = {}
            for link in (cleanProduct or ''):gmatch('%[%[.-%]%]') do
                table.insert(members, link)
            end
            if #members == 0 and cleanProduct ~= nil then members = { cleanProduct } end
            self:_cargo(productField, #members > 0 and table.concat(members, LIST_DELIM) or nil,
                'List (' .. LIST_DELIM .. ') of Wikitext string')
            self:_cargo(variantField, cleanVariant,
                'List (' .. LIST_DELIM .. ') of String')
        else
            self:_cargo(productField, cleanProduct, 'Wikitext string')
            self:_cargo(variantField, cleanVariant, 'Wikitext string')
        end
        local display = common.get_product(cleanProduct, cleanVariant)
        return {
            itemOpts = { label = label, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
            data = display, present = display ~= nil,
            key = opts.key or opts.product_param,
        }
    end)
end

function methodtable.renderDimensions(self, opts)
    return self:_ibDeferLeaf(function(self)
        local label  = opts.label or 'Area'
        local field1 = opts.field1 or (deriveFieldName(label) .. '1')
        local field2 = opts.field2 or (deriveFieldName(label) .. '2')
        local units  = opts.units or (self._frameArgs and self._frameArgs['units'])
        local value1, value2
        if opts.param1 ~= nil then
            self:_registerParam({
                param = opts.param1, label = opts.label1 or (label .. ' 1'),
                description = opts.description1, tdType = 'number',
                suggested = opts.suggested1, example = opts.example1,
            })
            value1 = self._frameArgs and self._frameArgs[opts.param1] or nil
        else value1 = opts.value1 end
        if opts.param2 ~= nil then
            self:_registerParam({
                param = opts.param2, label = opts.label2 or (label .. ' 2'),
                description = opts.description2, tdType = 'number',
                suggested = opts.suggested2, example = opts.example2,
            })
            value2 = self._frameArgs and self._frameArgs[opts.param2] or nil
        else value2 = opts.value2 end
        local cleaned1, err1 = sanitize(value1)
        local cleaned2, err2 = sanitize(value2)
        if err1 then self:_error(label, err1) end
        if err2 then self:_error(label, err2) end
        local stored1, vErr1 = validateNumeric(cleaned1, label, false)
        local stored2, vErr2 = validateNumeric(cleaned2, label, false)
        if vErr1 then self:_error(label, vErr1); stored1 = nil end
        if vErr2 then self:_error(label, vErr2); stored2 = nil end
        if opts.storeCargo ~= false then
            self:_cargo(field1, stored1, 'Float'); self:_cargo(field2, stored2, 'Float')
        end
        local display = common.get_dimensions(cleaned1, cleaned2, (units == 'imperial'))
        return {
            itemOpts = { label = label, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
            data = display, present = display ~= nil,
        }
    end)
end

local function resolveDateSlot(self, spec)
    if type(spec) ~= 'table' then return { present = false } end
    local label = deriveLabel(spec)
    local field = spec.cargoField or (label and deriveFieldName(label))
    local value = resolveValue(self, spec, 'date')
    local cleaned, err = sanitize(value)
    if err then
        self:_error(label or spec.param, err)
        if field then self:_cargo(field, nil, 'Date') end
        return { present = false }
    end

    local parsed = self:_storeDate(label or spec.param, field, cleaned)
    local stored = parsed and parsed.cargo or nil
    local year = stored ~= nil and stored:match('(%d%d%d%d)') or nil
    return { display = cleaned, present = cleaned ~= nil, year = year }
end

function methodtable.renderOperatingDates(self, opts)
    opts = opts or {}
    return self:_ibDeferLeaf(function(self)

        local o = resolveDateSlot(self, opts.opened)
        local c = resolveDateSlot(self, opts.closed)
        local p = resolveDateSlot(self, opts.opening)
        local g = resolveDateSlot(self, opts.closing)

        local itemOpts = { label = opts.label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }

        local function proj(extra)
            local r = { key = 'opened', number = o.year,
                canonical = numFrom(o.year), present = o.present, itemOpts = itemOpts }
            if extra then for k, v in pairs(extra) do r[k] = v end end
            return r
        end

        local issueLabel = opts.label or 'Operating dates'
        if p.present and (o.present or c.present or g.present) then
            self:_error(issueLabel,
                'A planned "opening" date cannot be combined with opened, closed, or '
                .. 'closing dates. Use "opened" once the attraction has opened.')
            return proj({ suppressed = true })
        end
        if c.present and g.present then
            self:_error(issueLabel,
                'Use either "closed" or "closing", not both. "Closed" is for a date that '
                .. 'has passed, and "closing" is for one that is still to come.')
            return proj({ suppressed = true })
        end

        local display
        if o.present and c.present then
            display = 'Operated ' .. o.display .. ' to ' .. c.display
        elseif o.present and g.present then
            display = 'Opened ' .. o.display .. ', Closing ' .. g.display
        elseif o.present then
            display = 'Opened ' .. o.display
        elseif c.present then
            display = 'Closed ' .. c.display
        elseif p.present then
            display = 'Opening ' .. p.display
        elseif g.present then
            display = 'Closing ' .. g.display
        end

        if display == nil then return proj({ suppressed = true }) end
        return proj({ data = display })
    end)
end

local function registerHistoryParams(self, paramBase, maxCount, example, lastLabel, required)
    local label = paramBase:sub(1, 1):upper() .. paramBase:sub(2)
    -- What the highest-numbered slot means. 'the current one' is right for a
    -- subject that still exists; a past location overrides it, since the last
    -- name used there is not the one the ride carries now.
    lastLabel = lastLabel or 'the current one'
    for i = 1, maxCount do
        -- Numbered oldest first, so slot 1 is the value on opening and the
        -- highest-numbered slot in use is the current one. Only slot 1 is
        -- required/suggested: an unchanged subject fills it and stops.
        -- required = false keeps slot 1 suggested only (park owner/operator).
        self:_registerParam({
            param       = paramBase .. i,
            label       = label .. ' ' .. i,
            description = (i == 1)
                and ('First ' .. paramBase .. ', the one used from opening.')
                or  ('Later ' .. paramBase .. ' ' .. i .. '. Numbered oldest '
                     .. 'first, so the highest-numbered is ' .. lastLabel .. '.'),
            required  = (i == 1) and required ~= false,
            suggested = (i == 1),
            aliases   = (i == 1) and { paramBase } or nil,
            example   = (i == 1) and example or nil,
        })
        self:_registerParam({
            param       = paramBase .. i .. 'From',
            label       = label .. ' ' .. i .. ' from',
            description = 'Year ' .. paramBase .. ' ' .. i .. ' started.',
        })
        self:_registerParam({
            param       = paramBase .. i .. 'To',
            label       = label .. ' ' .. i .. ' to',
            description = 'Year ' .. paramBase .. ' ' .. i
                .. ' ended. Use present if still in use.',
        })
    end
end

function methodtable.registerHistory(self, opts)
    if opts.paramBase then
        registerHistoryParams(self, opts.paramBase, opts.maxCount or 5,
            opts.example, opts.lastLabel, opts.required)
    end
    if opts.cargoField then
        self:_cargo(opts.cargoField, opts.value, 'Wikitext string')
    end
end

function methodtable.renderHistory(self, opts)
    local history = opts.history or {}
    if #history == 0 then return nil end

    local label = opts.label or opts.type or 'History'
    local cleaned = {}
    for i, entry in ipairs(history) do
        local name, nameErr = sanitize(entry.name)
        local from, fromErr = sanitize(entry.from)
        local to,   toErr   = sanitize(entry.to)
        if nameErr then self:_error(label, nameErr) end
        if fromErr then self:_error(label, fromErr) end
        if toErr   then self:_error(label, toErr)   end
        cleaned[i] = { name = name, from = from, to = to }
    end

    local ns = mw.title.getCurrentTitle().namespace
    if ns == 0 then
        for i, entry in ipairs(cleaned) do
            cargo.store('History', {
                Type = opts.type, Name = entry.name,
                Start = entry.from, ['End'] = entry.to, Position = i,
                -- Which location this spell belongs to: 0 for the attraction's
                -- current location, N to match Roller_Coaster_Past_Locations
                -- .Ordering on the same page. nil on a park or company page,
                -- where the column is meaningless and stays unset.
                LocationOrdering = opts.locationOrdering,
            })
        end
    end

    if #cleaned <= 1 then return nil end

    local items = {}
    for _, entry in ipairs(cleaned) do
        local dateStr = (entry.from == entry.to)
            and (entry.from or 'unknown')
            or  ((entry.from or 'unknown') .. ' \226\128\147 ' .. (entry.to or 'unknown'))
        table.insert(items, self._base:renderItem({
            label = entry.name, data = dateStr, row = true, spacebetween = true,
        }))
    end
    -- 'items' returns the bare rows. A caller that supplies its own section --
    -- the attraction infobox's collapsible History block, or the past-location
    -- infobox, which is itself already collapsed -- would otherwise nest a
    -- section inside a section. The default stays wrapped for the park, whose
    -- wrapper becomes one tab's content inside mw.ext.tabber.
    if opts.layout == 'items' then return table.concat(items) end
    return self._base:renderSection({ content = table.concat(items) }, true)
end

function methodtable.renderVideo(self, opts)
    local field = opts.cargoField or 'Video'
    self:_cargo(field, nil, 'Wikitext string')
    local value = resolveValue(self, opts, 'line')
    if value == nil or value == '' then return '' end
    local cleaned, err = sanitize(value)
    if err then self:_error('Video', err); return '' end
    if cleaned == nil then return '' end
    if #cleaned ~= 11 or cleaned:find('[^A-Za-z0-9%-_]') then
        self:_error(opts.label or 'Video', string.format(
            '"%s" doesn’t look like a YouTube video ID. '
            .. 'Enter only the 11-character ID (e.g. "dQw4w9WgXcQ"), '
            .. 'not the full URL.', cleaned))
        return ''
    end
    self:_cargo(field, cleaned, 'Wikitext string')
    table.insert(self._videos, cleaned)
    return ''
end

function methodtable.renderLogo(self, opts)
    local value = resolveValue(self, opts, 'wiki-file-name')
    local cleaned, err = sanitize(value)
    if err then self:_error('Logo', err); return end
    self:_cargo('Logo', cleaned, 'File')
    self._logo = cleaned
    -- No logo= on the article: show the logo documented for the page, as the
    -- image slot does with photos. Display only, so the Cargo store above keeps
    -- the manual value. A logo is decoration, so a failed read shows none.
    if cleaned == nil and mw.title.getCurrentTitle().namespace == 0 then
        local ok, file = pcall(function()
            return require('Module:ImageGallery').logoFor(mw.title.getCurrentTitle().prefixedText)
        end)
        if ok and file then self._logo = (file:gsub('^File:', '')) end
    end
end

function methodtable.storeField(self, opts)
    local tdType = opts.tdType or (opts.cargoType == 'Date' and 'date' or 'line')
    local value = resolveValue(self, opts, tdType)
    local cleaned, err = sanitize(value)
    if err then self:_error(opts.cargoField or opts.param or '', err); return end
    local storeLabel = deriveLabel(opts)
    local cargoField = opts.cargoField or (storeLabel and deriveFieldName(storeLabel))
    if cargoField then self:_cargo(cargoField, cleaned, opts.cargoType or 'Wikitext string') end
end

function methodtable.renderRestrictions(self, opts)
    opts = opts or {}
    local additional = opts.additional or {}
    local units = self._frameArgs and self._frameArgs['units']
    local L = { row = true, spacebetween = true }
    local function getArg(key) return self._frameArgs and self._frameArgs[key] or nil end

    self:_ibAppend({ placed = false, store = function(self, decl)
        local function regH(p, l, d, s) self:_registerParam({param=p,label=l,description=d,tdType='number',suggested=s or false}) end
        local function regA(p, l, d, s) self:_registerParam({param=p,label=l,description=d,tdType='number',suggested=s or false}) end
        local function regW(p, l, d, s) self:_registerParam({param=p,label=l,description=d,tdType='number',suggested=s or false}) end

        regH('min_height','Minimum rider height','Minimum rider height in inches (US) or centimetres. Number only, or "none" if no restriction.',true)
        regH('min_height_driver','Minimum driver height','Minimum height required to drive. Omit if the same as minimum rider height.',false)
        regH('min_height_standing','Minimum standing rider height','Minimum height when riding standing up. Omit if the same as minimum rider height.',false)
        regH('min_height_upside_down','Minimum height for inversions','Minimum height to experience inversions. Omit if the same as minimum rider height.',false)
        regH('min_height_unaccompanied','Minimum unaccompanied rider height','Minimum height to ride without an adult. Omit if the same as minimum rider height.',true)
        regH('max_height_without_child','Maximum rider height without child','Maximum height to ride without being accompanied by a child.',false)
        regH('max_height','Maximum rider height','Maximum rider height in inches (US) or centimetres.',false)
        regA('min_age','Minimum rider age','Minimum age to ride, in years.',true)
        regA('min_age_driver','Minimum driver age','Minimum age to drive. Omit if the same as minimum rider age.',false)
        regA('min_age_unaccompanied','Minimum unaccompanied rider age','Minimum age to ride without an adult.',true)
        regA('max_age_without_child','Maximum age without child','Maximum age to ride without being accompanied by a child.',false)
        regA('max_age','Maximum rider age','Maximum age to ride, in years.',true)
        self:_registerParam({param='children_only',label='Only children allowed',
            description='Set to "yes" if adults are not permitted to ride.',
            tdType='line',suggestedvalues={'yes','no'}})
        self:_registerParam({param='adult_only_with_child',label='Adults only with children',
            description='Set to "yes" if adults may only ride when accompanying a child.',
            tdType='line',suggestedvalues={'yes','no'}})
        regW('min_weight','Minimum rider weight','Minimum rider weight in pounds (US) or kilograms.',false)
        regW('max_weight','Maximum rider weight','Maximum rider weight in pounds (US) or kilograms.',false)
        for _, p in ipairs(additional.height or {}) do
            self:_registerParam({param=p.param,label=p.label,description=p.description,
                tdType='number',suggested=p.suggested or false})
        end
        for _, p in ipairs(additional.age or {}) do
            self:_registerParam({param=p.param,label=p.label,description=p.description,
                tdType=p.bool and 'line' or 'number',
                suggestedvalues=p.bool and {'yes','no'} or nil,
                suggested=p.suggested or false})
        end
        for _, p in ipairs(additional.weight or {}) do
            self:_registerParam({param=p.param,label=p.label,description=p.description,
                tdType='number',suggested=p.suggested or false})
        end
    end })
    local heightItems = {
        self:renderLength({value=getArg('min_height'),label='Minimum',units=units,cargoField='Min_Height',allowNone=true,small=true,row=L.row,spacebetween=L.spacebetween}),
        self:renderLength({value=getArg('min_height_driver'),label='Min Driver',units=units,cargoField='Min_Height_Driver',allowNone=true,small=true,row=L.row,spacebetween=L.spacebetween}),
        self:renderLength({value=getArg('min_height_standing'),label='Min Standing',units=units,cargoField='Min_Height_Standing',allowNone=true,small=true,row=L.row,spacebetween=L.spacebetween}),
        self:renderLength({value=getArg('min_height_upside_down'),label='Min Upside-down',units=units,cargoField='Min_Height_Upside_Down',allowNone=true,small=true,row=L.row,spacebetween=L.spacebetween}),
        self:renderLength({value=getArg('min_height_unaccompanied'),label='Min unaccompanied',units=units,cargoField='Min_Unaccompanied_Height',allowNone=true,small=true,row=L.row,spacebetween=L.spacebetween}),
        self:renderLength({value=getArg('max_height_without_child'),label='Max unaccompanied',units=units,cargoField='Max_Height_Without_Child',small=true,row=L.row,spacebetween=L.spacebetween}),
        self:renderLength({value=getArg('max_height'),label='Maximum',units=units,cargoField='Max_Height',small=true,row=L.row,spacebetween=L.spacebetween}),
    }
    for _, p in ipairs(additional.height or {}) do
        table.insert(heightItems, self:renderLength({
            value=getArg(p.param),label=p.label,units=units,
            cargoField=p.cargoField,allowNone=p.allowNone,
            row=L.row,spacebetween=L.spacebetween}))
    end
    local ageItems = {
        self:renderInteger({value=getArg('min_age'),label='Minimum',unit=' years',cargoField='Min_Age',row=L.row,spacebetween=L.spacebetween}),
        self:renderInteger({value=getArg('min_age_driver'),label='Min Driver',unit=' years',cargoField='Min_Age_Driver',row=L.row,spacebetween=L.spacebetween}),
        self:renderInteger({value=getArg('min_age_unaccompanied'),label='Min unaccompanied',unit=' years',cargoField='Min_Unaccompanied_Age',row=L.row,spacebetween=L.spacebetween}),
        self:renderInteger({value=getArg('max_age_without_child'),label='Max unaccompanied',unit=' years',cargoField='Max_Age_Without_Child',row=L.row,spacebetween=L.spacebetween}),
        self:renderInteger({value=getArg('max_age'),label='Maximum',unit=' years',cargoField='Max_Age',row=L.row,spacebetween=L.spacebetween}),
        self:renderBool({value=getArg('children_only'),label='Children only',cargoField='Children_Only',row=L.row,spacebetween=L.spacebetween}),
        self:renderBool({value=getArg('adult_only_with_child'),label='Adults only with child',cargoField='Adult_Only_With_Child',row=L.row,spacebetween=L.spacebetween}),
    }
    for _, p in ipairs(additional.age or {}) do
        if p.bool then
            table.insert(ageItems, self:renderBool({value=getArg(p.param),label=p.label,cargoField=p.cargoField,row=L.row,spacebetween=L.spacebetween}))
        else
            table.insert(ageItems, self:renderInteger({value=getArg(p.param),label=p.label,unit=' years',cargoField=p.cargoField,row=L.row,spacebetween=L.spacebetween}))
        end
    end
    local weightItems = {
        self:renderWeight({value=getArg('min_weight'),label='Minimum',units=units,cargoField='Min_Weight',row=L.row,spacebetween=L.spacebetween}),
        self:renderWeight({value=getArg('max_weight'),label='Maximum',units=units,cargoField='Max_Weight',row=L.row,spacebetween=L.spacebetween}),
    }
    for _, p in ipairs(additional.weight or {}) do
        table.insert(weightItems, self:renderWeight({
            value=getArg(p.param),label=p.label,units=units,
            cargoField=p.cargoField,row=L.row,spacebetween=L.spacebetween}))
    end

    self:renderSection({
        title = 'Restrictions',
        content = {
            self:renderItem({label='Height',data=heightItems,storeCargo=false}),
            self:renderItem({label='Age',   data=ageItems,   storeCargo=false}),
            self:renderItem({label='Weight',data=weightItems,storeCargo=false}),
        },
    })
end

local ibInserting = {
    'renderImage', 'renderHeader', 'renderCoord', 'renderVideoSection',
    'renderMap', 'renderIndicator', 'renderFooter', 'renderFooterButton',
}
for _, name in ipairs(ibInserting) do
    local body = methodtable[name]
    methodtable[name] = function(self, opts)
        return self:_ibDrain(function() return body(self, opts) end)
    end
end

local ibStoreOnly = { 'renderVideo', 'renderLogo', 'storeField' }
for _, name in ipairs(ibStoreOnly) do
    local body = methodtable[name]
    methodtable[name] = function(self, opts)
        self:_ibAppend({ placed = false, store = function(s) body(s, opts) end })
        return ''
    end
end

function methodtable.renderHeroTier(self, opts)
    local tiers = opts and (opts.tiers or opts) or {}
    return self:_ibAppend({
        placed = true,
        render = function(self, decl)
            return require('Module:Infobox/tiered').buildHeroTier(self, tiers)
        end,
    })
end

local function markInRun(self, item)
    if isHandle(item) then
        local decl = self._registry[item.__ibHandle]
        if decl then decl.inRun = true end
    elseif type(item) == 'table' then
        if item.class ~= nil or item.handle ~= nil then
            markInRun(self, item.handle or item[1])
        else
            for _, sub in ipairs(item) do markInRun(self, sub) end
        end
    end
end

function methodtable.renderInline(self, opts, bypass)
    local content = (type(opts) == 'table') and opts.content or nil
    local children
    if type(content) == 'table' and not isHandle(content) then children = content
    elseif content ~= nil then children = { content }
    else children = {} end
    for _, item in ipairs(children) do markInRun(self, item) end
    return self:_ibAppend({
        placed   = not bypass,
        kind     = 'inline',
        opts     = opts or {},
        children = children,
        render   = function(self, decl)
            local parts = {}
            for _, item in ipairs(decl.children) do
                local cls, target = nil, item
                if type(item) == 'table' and not isHandle(item) and item.class ~= nil then
                    cls, target = item.class, (item.handle or item[1])
                end
                local h = self:_ibResolve(target)
                if h ~= nil and h ~= '' then
                    if cls then
                        h = tostring(mw.html.create('span'):addClass(cls):wikitext(h))
                    end
                    parts[#parts + 1] = h
                end
            end
            if #parts == 0 then return '' end
            local list = require('Module:List').makeList('horizontal', parts)
            return self._base:renderSection({
                title   = decl.opts.title,
                content = list,
                class   = decl.opts.class or 'infobox__inlineRun',
            }, true)
        end,
    })
end

function Typed.new(self, config)
    local excluded = { cargo = true, frame = true, description = true }
    local baseConfig = {}
    for k, v in pairs(config or {}) do
        if not excluded[k] then baseConfig[k] = v end
    end
    local frameArgs = nil
    if config and config.frame then
        frameArgs = require('Module:Arguments').getArgs(config.frame)
    end
    local instance = {
        _base          = require('Module:Infobox'):new(baseConfig),
        _cargoConfig   = config and config.cargo or nil,
        _fields        = {},
        _fieldSeen     = {},
        _data          = {},
        _errors        = {},
        _categories    = {},
        _logo          = nil,
        _captionStored = false,
        _frameArgs     = frameArgs,
        _params        = {},
        _videos        = {},
        _registry      = {},
        _resolved      = {},
        _childTables   = {},
        _childRows     = {},

        _description   = config and config.description or nil,
    }
    setmetatable(instance, metatable)
    return instance
end

return Typed
