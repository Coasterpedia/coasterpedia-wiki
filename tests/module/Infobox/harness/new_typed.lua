require('strict')

local Typed       = {}
local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local cargo      = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local common     = require('Module:Infobox/common/sandbox')
local unitConv   = require('Module:UnitConverter')
local yesno      = require('Module:Yesno')

-- ============================================================
-- Deferred pipeline engine (Stage 2, complete through 2C)
--
-- Every method appends a declaration to an append-ordered registry at call time
-- and returns an opaque handle instead of writing HTML into base.entries, so
-- append order == call order. renderInfobox (and templatedata) then walk the
-- registry in two passes:
--   * store walk — runs each decl's store half (concerns 1–5: register / resolve
--     / sanitise / validate / Cargo). Because this runs in append==call order,
--     Cargo declare field order and TemplateData paramOrder match today's eager
--     order for the whole module.
--   * render walk — emits placed roots (concern 6) in append order.
-- Method shapes:
--   * composing leaves (renderItem, renderLength, …) — _ibDeferLeaf: store half
--     stashes the render inputs, render half builds the item (2B).
--   * inserting roots (renderImage/Header/Coord/Map/Indicator/Footer/
--     FooterButton/VideoSection, renderMessage) — _ibDrain: store half runs the
--     original body in the store walk and harvests base.entries (including the
--     image-caption and coord-indicator side channels) into decl.drainedHtml;
--     render half returns it (2C).
--   * store-only (renderVideo/renderLogo/storeField) — store half only, no HTML
--     (2C).
--   * containers (renderSection/renderColumn) — resolve children at render.
-- Output and Cargo/TemplateData are byte-identical to the pre-refactor eager
-- module (proven by the offline parity harness).
-- ============================================================

local ibHandleMeta = {}   -- private identity; makes handles distinguishable

local function makeHandle(index)
    return setmetatable({ __ibHandle = index }, ibHandleMeta)
end

local function isHandle(v)
    return type(v) == 'table' and getmetatable(v) == ibHandleMeta
end
Typed._isHandle = isHandle

-- Append a declaration to the registry; return its opaque handle.
function methodtable._ibAppend(self, decl)
    local reg = self._registry
    reg[#reg + 1] = decl
    return makeHandle(#reg)
end

-- Resolve a content item to an HTML string:
--   handle        -> render its declaration
--   { items... }  -> resolve each and concat (ordered handle/string list)
--   string/number -> tostring ; nil -> ''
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

-- Render a single declaration to HTML (memoised on _html).
function methodtable._ibRenderDecl(self, decl)
    if decl._html ~= nil then return decl._html end
    local html
    if decl.render then
        html = decl.render(self, decl)          -- per-kind render half (2B+)
    elseif decl.kind == 'section' then
        html = self:_ibRenderSection(decl)
    elseif decl.kind == 'column' then
        html = self:_ibRenderColumn(decl)
    else
        html = decl.html or ''                  -- 2A raw (drain-cached) root
    end
    decl._html = html
    return html
end

-- Deferred drain (2C). Append a placed root at call time (so append order = call
-- order) whose STORE half runs bodyFn in the store walk and harvests whatever it
-- appended to base.entries — including side-channel inserts such as the image
-- caption and coord indicator — caching the concatenated HTML on the decl; the
-- render half returns that cached HTML. Running the body in the store walk (not
-- at call time) is the 2C ordering fix: an inserting method's _registerParam /
-- _cargo now fire in append==call order, matching today's eager order, so declare
-- field order and paramOrder are position-stable even when a leaf precedes an
-- inserting method. The body is otherwise untouched, so both side channels are
-- reproduced byte-for-byte.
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

-- Container render halves. Children are resolved (handles -> HTML, strings
-- pass through) then handed to the untouched eager core primitive.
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

-- Deferred composing leaf (2B). A converted leaf appends a decl whose store
-- half runs concerns 1–5 (register / resolve / sanitise / validate / Cargo) at
-- store-walk time, stashing its result on the decl, and whose render half runs
-- concern 6 (build the item HTML) at render time. buildFn is the store half: it
-- executes today's per-kind value body and returns a table describing the
-- render, whose fields are copied onto the decl:
--   itemOpts   — the exact opts table for base:renderItem, minus data
--   data       — the display value (string | nil | handle | ordered list)
--   resolveData— true when data is a handle / handle-list to _ibResolve first
--   suppressed — true when today's body returned '' (no item emitted at all)
--   number/unit/present — resolved-value projection (§6; stashed, unread in 2B)
-- Append happens at call time, so append order = call order = today's eager
-- order; the store walk preserves Cargo field and TemplateData param order for
-- the converted set. placed=false: leaves compose into a section, never a root.
function methodtable._ibDeferLeaf(self, buildFn)
    return self:_ibAppend({
        placed = false,
        store  = function(self, decl)
            local r = buildFn(self)
            for k, v in pairs(r) do decl[k] = v end
            -- Stage 3: expose the resolved projection under its stat key so the
            -- (render-only) tiered layer can read it after the store walk. Pure
            -- side effect: no bearing on rendered/Cargo/TemplateData output.
            if decl.key ~= nil then
                self._resolved[decl.key] = {
                    label   = decl.itemOpts and decl.itemOpts.label or nil,
                    number  = decl.number,
                    unit    = decl.unit,
                    display = type(decl.data) == 'string' and decl.data or nil,
                    present = decl.present,
                    -- Node 2 (Phase 4 scorer) read-only seams. `canonical` is the
                    -- raw unit-canonical numeric on the axis (metric value for
                    -- metric leaves; the clean numeric for unit-invariant leaves;
                    -- the year for dates), used for the world-distribution
                    -- percentile lookup — NOT the display `number`, which is the
                    -- editor's input value in the input unit system. `raw` is the
                    -- raw stored value (used by the coaster policy's opened-date
                    -- operating gate). Both are inert to rendered/Cargo/TemplateData
                    -- output; a leaf that sets neither simply leaves them nil.
                    canonical = decl.canonical,
                    raw       = decl.raw,
                }
            end
        end,
        render = function(self, decl)
            if decl.suppressed then return '' end
            -- Stage 3 hero<->grid dedupe: a stat placed in the hero suppresses its
            -- reference-grid ROW only. Its store half already ran in the store
            -- walk, so Cargo/TemplateData are unaffected — this drops HTML alone.
            -- Run members are exempt (decl.inRun), so a run keeps e.g. the
            -- full-date "opened" while the hero shows the year. Correctness relies
            -- on the hero root being appended before the sections it dedupes: it
            -- renders first (renderInfobox emits placed roots in append order) and
            -- publishes self._heroShown before any grid leaf resolves.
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
            'References and certain templates are not permitted in infobox fields' ..
            ' move citations to the article body.'
    end
    value = mw.text.trim(value)
    return value ~= '' and value or nil, nil
end
Typed._sanitize = sanitize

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

local function resolveDisplayUnit(units, unitType)
    local imp = (units == 'imperial')
    if unitType == 'length'       then return imp and 'feet'   or 'metres' end
    if unitType == 'length_small' then return imp and 'inches' or 'cm'     end
    if unitType == 'speed'        then return imp and 'mph'    or 'km/h'   end
    if unitType == 'weight'       then return imp and 'lb'     or 'kg'     end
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
        return nil, string.format('"%s" is not valid, only use numbers', value)
    end
    if num == 0 and not allowNone and not allowZero then
        return nil, 'Value cannot be zero, use "none" if there is no restriction.'
    end
    return stripped, nil
end
Typed._validateNumeric = validateNumeric

function methodtable._cargo(self, field, value, cargoType)
    if not self._cargoConfig then return end
    if not self._fieldSeen[field] then
        table.insert(self._fields, { field = field, type = cargoType or 'String' })
        self._fieldSeen[field] = true
    end
    self._data[field] = value
end

function methodtable._error(self, label, message)
    table.insert(self._errors, { label = label, message = message })
end

function methodtable._flushDeclare(self)
    local cfg = self._cargoConfig
    if cfg.noDeclare then return end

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
    mw.getCurrentFrame():preprocess(table.concat(parts))
end

function methodtable._flushStore(self)
    cargo.store(self._cargoConfig.table, self._data)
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
    local icon = mw.getCurrentFrame():preprocess(
        '[[File:WikimediaUI-Alert.svg|16px|link=|class=infobox__alert-icon]]')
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
        -- Alias fallback: if main param resolves to nil, try each alias in order.
        if raw == nil and opts.aliases then
            for _, alias in ipairs(opts.aliases) do
                raw = self._frameArgs and self._frameArgs[alias] or nil
                if raw ~= nil then break end
            end
        end
        -- Default: applied when param and all aliases resolve to nil.
        -- This also suppresses the required error below, since the default
        -- provides a usable value even without explicit editor input.
        local fromDefault = false
        if raw == nil and opts.default ~= nil then
            raw = tostring(opts.default)
            fromDefault = true
        end
        if opts.required and raw == nil
                and mw.title.getCurrentTitle().namespace == 0 then
            self:_error(label or opts.param, '|' .. opts.param .. '= is required')
        end
        -- strictValues: validate user-supplied values only; defaults are
        -- developer-specified and assumed to be valid.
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
    -- TemplateData terminal (dual-terminal model): run the store walk so
    -- deferred leaves register their params (a converted leaf's _registerParam
    -- now lives in its store half), then stop before Cargo flush and render.
    -- Inserting/eager methods already registered at call time; the store walk
    -- adds the deferred leaves in append order.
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

-- ============================================================
-- renderInfobox
-- ============================================================

function methodtable.renderInfobox(self, explicitContent)
    -- Store pass: run any per-kind store halves in append order. None exist in
    -- 2A (store side effects still fire eagerly at call time); this is the hook
    -- 2B/2C populate as kinds are converted.
    for _, decl in ipairs(self._registry) do
        if decl.store then decl.store(self, decl) end
    end

    local output
    if explicitContent ~= nil then
        -- Horizontal terminal: roots are NOT emitted; explicitContent (a handle,
        -- an ordered handle/string list, or a string) is resolved and rendered.
        -- Store already fired eagerly, so Cargo/TemplateData are mode-invariant.
        self._base.entries = {}
        if #self._errors > 0 then self:_renderErrorSection() end
        local errHtml = table.concat(self._base.entries)
        self._base.entries = {}
        output = self._base:renderInfobox(errHtml .. self:_ibResolve(explicitContent))
    else
        -- Vertical terminal: emit placed roots in append order. The error
        -- section is appended last, via base.entries, exactly as before.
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
        if ns == 10 then self:_flushDeclare()
        elseif ns == 0 then self:_flushStore()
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

-- ============================================================
-- Pass-through methods — CHANGE 1: renderColumn added
-- ============================================================

-- Composing pass-throughs (return a string, never touch entries) + pure string
-- helpers — unchanged plain forwards to core.
local passthroughCompose = {
    'renderLinkButton', 'formatRange', 'tableToCommaList', 'addUnitIfExists',
}
for _, name in ipairs(passthroughCompose) do
    methodtable[name] = function(self, ...)
        return self._base[name](self._base, ...)
    end
end

-- Inserting pass-throughs — forward to core, which inserts into base.entries.
-- The drain-shell loop near the end of the file wraps these so their output is
-- harvested into registry roots.
local passthroughInsert = {
    'renderMap', 'renderIndicator', 'renderFooter', 'renderFooterButton',
}
for _, name in ipairs(passthroughInsert) do
    methodtable[name] = function(self, ...)
        return self._base[name](self._base, ...)
    end
end

-- renderColumn — deferred container. Composing (never a root); its handle is
-- placed via explicitContent. Children (handles/strings) resolve at render walk
-- and feed the untouched eager core renderColumn.
function methodtable.renderColumn(self, data)
    local content
    if type(data) == 'table' and not isHandle(data) then
        content = data.content
    else
        content = data   -- bare handle or string passed directly
    end
    local children
    if isHandle(content) then
        children = { content }               -- single deferred child
    elseif type(content) == 'table' then
        children = content                   -- ordered list of children
    elseif content ~= nil then
        children = { content }               -- string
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

-- renderMessage — dual mode. noInsert => composing (return string, no root);
-- default => inserting, harvested into a root via the drain.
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
        children = { content }               -- bare handle or string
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
        -- displayData priority: opts.value (explicit display override) > opts.data > resolved from param.
        -- When both param and value are provided, value is used for display while
        -- param drives TemplateData registration, Cargo storage, and validation.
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
                        -- Only fall back to the resolved value for display when the
                        -- caller has not provided an explicit display override via value=.
                        if opts.value == nil then displayData = cleaned end
                    end
                elseif opts.storeCargo == true and opts.data ~= nil then
                    cargoValue = opts.data
                end
                self:_cargo(cargoField, cargoValue, opts.cargoType or 'Wikitext string')
            end
        end
        -- displayData may be a handle or ordered handle/string list (e.g. the
        -- restrictions sub-item runs); resolve it at render, after the store walk.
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
    -- captionDisplay is saved here for the display step below.
    -- It is only populated on the first renderImage call (_captionStored gate)
    -- since that is the image the caption belongs to.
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
    if file == nil and not opts.showPlaceholder then return '' end
    local result = self._base:renderImage(file)
    if captionDisplay ~= nil then
        local captionEl = tostring(
            mw.html.create('div')
                :addClass('infobox__caption')
                :wikitext(captionDisplay))
        table.insert(self._base.entries, captionEl)
    end
    return result
end

-- ============================================================
-- 5.3  renderHeader
-- ============================================================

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
        title = opts.title
    end

    local storedName = nil
    if title then
        local cleaned, err = sanitize(title)
        if err then self:_error('Name', err) else storedName = cleaned end
    end
    self:_cargo('Name', storedName, 'String')
    -- Sort key: strip a leading "The " (case-insensitive) so that e.g.
    -- "The Smiler" sorts under S rather than T.
    local nameSortKey = storedName
        and (storedName:match('^[Tt]he%s+(.+)') or storedName)
        or nil
    self:_cargo('Name_sortKey', nameSortKey, 'String')

    -- ── Location params (park, location, state, country) ───────────────────
    if opts.park_param or opts.location_param or opts.country_param then
        local tdV = require('Module:TemplateData/values')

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
    end

    -- ── Header image param (horizontal / product mode) ─────────────────────
    -- Registers TemplateData, sanitises, stores Cargo as 'Image', and forwards
    -- the cleaned filename to the base header as  image = <filename>.
    local headerImage = nil
    if opts.image_param ~= nil then
        self:_registerParam({
            param = opts.image_param, label = 'Image',
            description = 'Image to display in the header. Filename only, no File: prefix.',
            tdType = 'wiki-file-name', suggested = true,
        })
        local raw = self._frameArgs and self._frameArgs[opts.image_param] or nil
        if raw ~= nil then
            local cleaned, err = sanitize(raw)
            if err then self:_error('Image', err) else headerImage = cleaned end
        end
        self:_cargo('Image', headerImage, 'File')
    end

    -- ── Subtitle ───────────────────────────────────────────────────────────
    local subtitle
    if opts.subtitle == false then
        subtitle = nil
    elseif opts.subtitle ~= nil then
        subtitle = opts.subtitle
    elseif opts.park_param ~= nil then
        local park     = self._frameArgs and self._frameArgs[opts.park_param]     or nil
        local owner    = opts.owner_param
            and (self._frameArgs and self._frameArgs[opts.owner_param]    or nil) or nil
        local location = opts.location_param
            and (self._frameArgs and self._frameArgs[opts.location_param] or nil) or nil
        local state    = opts.state_param
            and (self._frameArgs and self._frameArgs[opts.state_param]    or nil) or nil
        local country  = opts.country_param
            and (self._frameArgs and self._frameArgs[opts.country_param]  or nil) or nil
        if park ~= nil then
            subtitle = common.get_attraction_subheading(park, owner, location, state, country)
        else
            local parts = {}
            if location then table.insert(parts, location) end
            if state    then table.insert(parts, '[[' .. state   .. ']]') end
            if country  then table.insert(parts, '[[' .. country .. ']]') end
            subtitle = #parts > 0 and table.concat(parts, ', ') or nil
        end
    end

    -- ── Badge ──────────────────────────────────────────────────────────────
    local badge = opts.badge
    if badge == nil and opts.country_param ~= nil then
        local country = self._frameArgs and self._frameArgs[opts.country_param] or nil
        if country then
            badge = '[[File:' .. country .. '.svg|link=' .. country .. '|45px]]'
        end
    end

    -- ── Header status (horizontal / product mode) ─────────────────────────────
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
        if cleaned ~= nil then
            headerStatus = require('Module:Status').get_pill(cleaned)
        end
    end

    return self._base:renderHeader({
        title    = title,
        subtitle = subtitle,
        badge    = badge,
        image    = headerImage,
        status   = headerStatus,
    })
end

-- Node 2: pull a clean number out of a value that may be a number, a bare numeric
-- string, or a formatted one (commas, a trailing unit word). Used for the axis
-- `canonical` — robust to whatever form UnitConverter.switchUnit returns for the
-- metric-normalised value, so the percentile lookup never has to trust that shape.
local function numFrom(v)
    if v == nil then return nil end
    return tonumber((tostring(v):gsub(',', '')):match('%-?%d+%.?%d*') or '')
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
        local stored = common.processDate(cleaned)
        self:_cargo(field, stored, 'Date')
        -- Stage 3 hero year: processDate is a store guard, NOT year-leading, so
        -- take the first 4-digit run wherever it sits (e.g. "May 5, 2018" -> 2018;
        -- "c.1998"/"1990s" -> nil via processDate -> hero skips the slot). Floats
        -- over the same string Cargo stores, so hero year == Cargo year.
        local year = stored ~= nil and stored:match('(%d%d%d%d)') or nil
        return { itemOpts = itemOpts, data = cleaned, present = cleaned ~= nil,
            key = opts.key or opts.param, number = year,
            -- Node 2: the opened axis scores on its year (historic tail via the
            -- distribution; recency via a live current-year check in the policy).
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
        local stored, display, number, unit = nil, nil, nil, nil
        local cleaned, sanErr = sanitize(value)
        if sanErr then
            self:_error(label, sanErr)
        elseif cleaned ~= nil then
            local valErr
            stored, valErr = validateNumeric(cleaned, label, opts.allowNone)
            if valErr then self:_error(label, valErr); stored = nil
            elseif opts.allowNone and stored == '0' then display = 'None'
            else
                unit    = resolveDisplayUnit(units, unitType)
                number  = formatWithCommas(cleaned)
                display = formatWithCommas(displayFn(cleaned, unit))
            end
        end
        self:_cargo(field, stored, 'Float')
        local metricVal
        if opts.metric then
            metricVal = stored ~= nil
                and unitConv.switchUnit(stored, units, metricTarget(unitType), true) or nil
            self:_cargo(field .. '_Metric', metricVal, 'Float')
        end
        return {
            itemOpts = { label = label, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
            data = display, number = number, unit = unit, present = display ~= nil,
            key = opts.key or opts.param,
            -- Node 2: unit-canonical numeric for the percentile lookup. Prefer the
            -- metric value (unit-invariant across the metric/imperial selector);
            -- fall back to the clean stored numeric for non-metric numeric fields.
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
        local cleaned, sanErr = sanitize(value)
        if sanErr then
            self:_error(label, sanErr); self:_cargo(field, nil, cargoType)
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
        self:_cargo(field, stored, cargoType)
        local display = cleaned ~= nil
            and (formatWithCommas(cleaned) .. (opts.unit or '')) or nil
        return {
            itemOpts = itemOpts, data = display, present = display ~= nil,
            number = cleaned ~= nil and formatWithCommas(cleaned) or nil, unit = opts.unit,
            key = opts.key or opts.param,
            -- Node 2: these axes (inversions, angle, g-force) are unit-invariant,
            -- so the clean stored numeric IS the canonical value.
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
            -- Node 2: raw stored status for the coaster policy's opened-date gate
            -- (opened shows only when status is case-insensitively "operating").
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
            description = opts.lat_description, tdType = 'line', suggested = opts.suggested,
        })
        lat = self._frameArgs and self._frameArgs[opts.lat_param] or nil
    else lat = opts.lat end
    if opts.long_param ~= nil then
        self:_registerParam({
            param = opts.long_param, label = opts.long_label or 'Coordinates (longitude)',
            description = opts.long_description, tdType = 'line', suggested = opts.suggested,
        })
        long = self._frameArgs and self._frameArgs[opts.long_param] or nil
    else long = opts.long end
    self:_cargo(field, common.processCoord(lat, long), 'Coordinates')
    if opts.primary ~= false and lat ~= nil and long ~= nil then
        common.setCoordIndicator(lat, long, self._base)
    end
    if opts.additional then
        for i, pair in ipairs(opts.additional) do
            local addField = field .. (i + 1)
            local addLat, addLong
            if pair.lat_param ~= nil then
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

function methodtable.renderCategories(self, opts)
    return self:_ibDeferLeaf(function(self)
        local label = opts.label or 'Type'
        local itemOpts = { label = label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        if opts.paramBase ~= nil then
            local count = opts.count or 1
            local pills = {}
            for i = 1, count do
                local param   = opts.paramBase .. i
                local tdLabel = i == 1 and label or (label .. ' ' .. i)
                self:_registerParam({
                    param = param, label = tdLabel, description = opts.description,
                    tdType = 'line', suggested = opts.suggested,
                })
                local raw = self._frameArgs and self._frameArgs[param] or nil
                if raw ~= nil then
                    local cleaned, err = sanitize(raw)
                    if err then self:_error(label, err)
                    elseif cleaned ~= nil then
                        self:_cargo('Category' .. i, cleaned, 'Wikitext string')
                        table.insert(pills, tostring(
                            mw.html.create('span'):addClass('infobox__pill'):wikitext(cleaned)))
                    end
                else self:_cargo('Category' .. i, nil, 'Wikitext string') end
            end
            if #pills == 0 then return { suppressed = true, present = false } end
            return {
                itemOpts = itemOpts, present = true,
                data = tostring(mw.html.create('div'):addClass('infobox__pills'):wikitext(table.concat(pills))),
            }
        end
        local values, indices = opts.values or {}, {}
        for i in pairs(values) do if type(i) == 'number' then table.insert(indices, i) end end
        table.sort(indices)
        local pills = {}
        for _, i in ipairs(indices) do
            local val = values[i]
            if val ~= nil then
                local cleaned, err = sanitize(val)
                if err then self:_error(label, err)
                elseif cleaned ~= nil then
                    if opts.storeCargo ~= false then
                        self:_cargo('Category' .. i, cleaned, 'Wikitext string')
                    end
                    table.insert(pills, tostring(
                        mw.html.create('span'):addClass('infobox__pill'):wikitext(cleaned)))
                end
            end
        end
        if #pills == 0 then return { suppressed = true, present = false } end
        return {
            itemOpts = itemOpts, present = true,
            data = tostring(mw.html.create('div'):addClass('infobox__pills'):wikitext(table.concat(pills))),
        }
    end)
end

function methodtable.renderProduct(self, opts)
    return self:_ibDeferLeaf(function(self)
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
        self:_cargo(productField, cleanProduct, 'Wikitext string')
        self:_cargo(variantField, cleanVariant, 'Wikitext string')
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
        self:_cargo(field1, stored1, 'Float'); self:_cargo(field2, stored2, 'Float')
        local display = common.get_dimensions(cleaned1, cleaned2, (units == 'imperial'))
        return {
            itemOpts = { label = label, row = opts.row,
                spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class },
            data = display, present = display ~= nil,
        }
    end)
end

-- ============================================================
-- renderOperatingDates — composite operating-window dates.
--
-- Consolidates opened / closed / opening / closing into ONE verb-led line, so a
-- defunct coaster reads "Operated <opened> – <closed>" in the status run instead
-- of showing opened in the run and closed adrift down in the grid. Stores the
-- four dates as the SAME four separate Cargo fields (Opened / Closed / Opening /
-- Closing, all Date) and registers the SAME four TemplateData params as the prior
-- four renderDate calls — the only change is display: one composed value in place
-- of up to four labelled rows.
--
-- The value is verb-led on purpose. In an inline run the item label is CSS-hidden,
-- so the verb ("Opened", "Operated", …) is what carries the meaning. opts.label is
-- still honoured for a normal section placement (the verb then duplicates into the
-- value — accepted); pass no label for run use.
--
-- Display rules (presence of each date drives the branch):
--   opened only       -> "Opened <o>"
--   closed only       -> "Closed <c>"
--   opened + closed   -> "Operated <o> – <c>"          (spaced en dash)
--   opening only      -> "Opening <p>"
--   closing only      -> "Closing <g>"
--   opened + closing  -> "Opened <o>, Closing <g>"
-- Data issues (self:_error like renderVideo; the line renders nothing, Cargo is
-- still stored):
--   opening mixed with any other date  — a planned open is exclusive
--   closed AND closing together        — can't be both already- and expected-closed
--
-- Hero seam (Node 2): the leaf is keyed 'opened', so it publishes the opened-axis
-- projection (year `number` + `canonical`) exactly as the prior renderDate did —
-- /tiered's hero scorer is unchanged, and reads status from the STATUS projection,
-- not from here. Placed in a run it is dedupe-exempt (hero shows the year, the run
-- shows the full composed line); placed in a section it defers to the existing
-- hero<->grid dedupe like any other opened-keyed leaf.
-- ============================================================

-- Resolve one date slot: register its param, sanitise, processDate-guard, and
-- store its Cargo field — the exact renderDate store path, factored per slot.
-- `spec` is a per-date opts table: { param, label, description, example,
-- suggested, cargoField, value, aliases, required, default }. Returns
-- { display = <cleaned value for the composed line>, present, year }.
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
    -- processDate is a Cargo store guard only (nilifies fuzzy forms); the composed
    -- line shows the cleaned input, exactly as renderDate displays cleaned.
    local stored = common.processDate(cleaned)
    if field then self:_cargo(field, stored, 'Date') end
    local year = stored ~= nil and stored:match('(%d%d%d%d)') or nil
    return { display = cleaned, present = cleaned ~= nil, year = year }
end

function methodtable.renderOperatingDates(self, opts)
    opts = opts or {}
    return self:_ibDeferLeaf(function(self)
        -- Resolve + store all four slots up front, in a fixed logical order so
        -- TemplateData/Cargo registration order is stable regardless of presence.
        local o = resolveDateSlot(self, opts.opened)
        local c = resolveDateSlot(self, opts.closed)
        local p = resolveDateSlot(self, opts.opening)
        local g = resolveDateSlot(self, opts.closing)

        local itemOpts = { label = opts.label, row = opts.row,
            spacebetween = opts.spacebetween, colspan = opts.colspan, class = opts.class }
        -- The opened-axis projection for the hero, published under key 'opened'
        -- whatever becomes of the composed line, so hero scoring is independent of
        -- any operating-dates data issue. `present` = opened presence (NOT whether
        -- the line rendered), so a "Closing <g>"-only line never fakes an opened axis.
        local function proj(extra)
            local r = { key = 'opened', number = o.year,
                canonical = numFrom(o.year), present = o.present, itemOpts = itemOpts }
            if extra then for k, v in pairs(extra) do r[k] = v end end
            return r
        end

        -- Data-issue gates (rule 7). Stores already happened above; the line
        -- renders nothing and surfaces an editor-facing error, mirroring renderVideo.
        local issueLabel = opts.label or 'Operating dates'
        if p.present and (o.present or c.present or g.present) then
            self:_error(issueLabel,
                'A planned "opening" date cannot be combined with opened, closed, or '
                .. 'closing dates. Use "opened" once the attraction has opened.')
            return proj({ suppressed = true })
        end
        if c.present and g.present then
            self:_error(issueLabel,
                'A coaster cannot have both a "closed" date and an expected "closing" '
                .. 'date — it is either already closed or expected to close, not both.')
            return proj({ suppressed = true })
        end

        -- Compose the verb-led value. Spaced en dash (U+2013) for the range, the
        -- same date-range convention as renderHistory.
        local DASH = ' \226\128\147 '
        local display
        if o.present and c.present then
            display = 'Operated ' .. o.display .. DASH .. c.display        -- R3
        elseif o.present and g.present then
            display = 'Opened ' .. o.display .. ', Closing ' .. g.display  -- R6
        elseif o.present then
            display = 'Opened ' .. o.display                               -- R1
        elseif c.present then
            display = 'Closed ' .. c.display                               -- R2
        elseif p.present then
            display = 'Opening ' .. p.display                              -- R4
        elseif g.present then
            display = 'Closing ' .. g.display                              -- R5
        end

        if display == nil then return proj({ suppressed = true }) end     -- no dates
        return proj({ data = display })
    end)
end

-- ============================================================
-- registerHistory
-- ============================================================

local function registerHistoryParams(self, paramBase, maxCount)
    local label = paramBase:sub(1, 1):upper() .. paramBase:sub(2)
    for i = 1, maxCount do
        self:_registerParam({
            param       = paramBase .. i,
            label       = label .. ' ' .. i,
            description = 'First ' .. paramBase .. ' on opening.',
            required  = (i == 1),
            suggested = (i == 1),
            aliases   = (i == 1) and { paramBase } or nil,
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
                .. ' ended. Use present if still current.',
        })
    end
end

function methodtable.registerHistory(self, opts)
    if opts.paramBase then
        registerHistoryParams(self, opts.paramBase, opts.maxCount or 5)
    end
    if opts.cargoField then
        self:_cargo(opts.cargoField, opts.value, 'Wikitext string')
    end
end

-- ============================================================
-- renderHistory — display only.
-- ============================================================

function methodtable.renderHistory(self, opts)
    local history = opts.history or {}
    if #history == 0 then return nil end

    -- Sanitise each entry up front, so both the Cargo store and the display
    -- below use cleaned values. entry.name/from/to come from raw frame args
    -- (e.g. |owner1=, |owner1From=) and are the one store path in this module
    -- that otherwise bypasses sanitize().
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
            '"%s" does not look like a YouTube video ID. '
            .. 'Enter just the 11-character ID (e.g. "dQw4w9WgXcQ"), '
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
    -- 2C composite conversion: the ~18 restriction params previously registered
    -- directly at call time; defer them into a store-only decl so they register
    -- in the store walk. Appended BEFORE the numeric-leaf decls built below, so in
    -- the store walk params register first, then the leaves' Cargo — the same
    -- params-then-Cargo order as the eager path. The internal numeric leaves
    -- (renderLength/renderInteger/renderWeight/renderBool) already defer as of 2B.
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
    -- 2B: heightItems/ageItems/weightItems are now handle-lists (the numeric
    -- leaves defer and return handles), so they cannot be table.concat'd here.
    -- renderItem resolves a handle-list data field at render time; pass the
    -- lists through. Full renderRestrictions composite conversion remains 2C.
    self:renderSection({
        title = 'Restrictions',
        content = {
            self:renderItem({label='Height',data=heightItems,storeCargo=false}),
            self:renderItem({label='Age',   data=ageItems,   storeCargo=false}),
            self:renderItem({label='Weight',data=weightItems,storeCargo=false}),
        },
    })
end

-- ── Deferred drain shells for inserting methods ─────────────────────────────
-- Each method appends a placed root at call time (return value = handle) whose
-- store half runs the original body in the store walk; _ibDrain harvests whatever
-- the body appends to base.entries — including side-channel inserts (image
-- caption, coord indicator) — into the decl, and the render half emits it. This
-- retires base.entries as a root source: renderInfobox emits from the registry,
-- never from entries. Registration (params/Cargo) runs in the store walk, so
-- declare/paramOrder order = append order = call order. All listed methods take
-- (self, opts?) only.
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

-- ── Store-only deferral (2C task 1) ─────────────────────────────────────────
-- renderVideo/renderLogo/storeField emit no HTML — they only register params and
-- store Cargo (renderVideo/renderLogo also set _videos/_logo, both read after the
-- store walk). Defer each body into a store-only decl (placed=false, no render
-- half) so its registration runs in the store walk in append==call order, the
-- same order the eager path produced. They return '' — every call site ignores
-- the return, and _videos/_logo are consumed by renderVideoSection / renderInfobox
-- after the walk, so append order keeps producer before consumer.
local ibStoreOnly = { 'renderVideo', 'renderLogo', 'storeField' }
for _, name in ipairs(ibStoreOnly) do
    local body = methodtable[name]
    methodtable[name] = function(self, opts)
        self:_ibAppend({ placed = false, store = function(s) body(s, opts) end })
        return ''
    end
end

-- Stage 3: hero tier (render-only). Appends a placed root positioned by call
-- order like any other root; its render half runs AFTER the store walk has
-- populated self._resolved, and delegates to Module:Infobox/tiered to select the
-- present hero stats and compose the grid. Typed owns the data; /tiered owns none.
function methodtable.renderHeroTier(self, opts)
    local tiers = opts and (opts.tiers or opts) or {}
    return self:_ibAppend({
        placed = true,
        render = function(self, decl)
            return require('Module:Infobox/tiered/sandbox').buildHeroTier(self, tiers)
        end,
    })
end

-- Mark a run member's declaration(s) as in-run so the hero<->grid dedupe leaves
-- them alone (a run keeps its own copy of an also-hero'd field, e.g. full-date
-- opened vs the hero year). Recurses through the member shapes renderInline
-- accepts: a bare handle, a per-member spec { handle|[1] = H, class = C }, or a
-- nested ordered list. Runs synchronously at renderInline call time, so the flag
-- is set well before the render walk resolves any member.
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

-- Stage 3: inline run — a structural sibling of renderSection, decoupled from
-- tiering and usable on any infobox (tiered or not). Children are ordinary field
-- calls (renderStatus / renderDate / renderItem / renderProduct / …) that own
-- their Cargo/TemplateData exactly as in a section; renderInline just composes
-- them horizontally (Module:List 'horizontal' -> hlist, "·" separators from
-- Hlist/styles.css) instead of the vertical grid. placed = not bypass, so it is
-- a root at top level and a resolvable child when nested, mirroring renderSection.
--
-- Per-member form: a member may be a bare handle (value-only, the default) OR a
-- spec table { handle = H, class = C } (H may be positional as [1]). When class
-- is present the member's HTML is wrapped in <span class="C">…</span>, giving CSS
-- a per-member hook so mixed forms are possible (e.g. only "Opened" prefixed)
-- without a Module:List per-item change. class-less table members remain ordinary
-- ordered lists, unchanged.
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
        _base          = require('Module:Infobox/sandbox'):new(baseConfig),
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
        _resolved      = {},   -- Stage 3: keyed projection map ( statKey -> {label,number,unit,display,present} ), read by Module:Infobox/tiered
        -- _heroShown  : set lazily by Module:Infobox/tiered.buildHeroTier to the
        --   set of stat keys placed in the hero; read by the _ibDeferLeaf render
        --   half to dedupe those stats' reference-grid rows. Absent until a hero
        --   renders, so non-tiered infoboxes are unaffected.
        _description   = config and config.description or nil,
    }
    setmetatable(instance, metatable)
    return instance
end

return Typed
