require("strict");
local tables = require('Module:Tables')
local getArgs = require('Module:Arguments').getArgs
local hatnote = require( 'Module:Hatnote' )._hatnote
local cargoUtils = require('Module:CargoUtils')
local fuzzyDate = require('Module:FuzzyDate')
local tableUtils = require( 'Module:TableUtils' )
local getStatus = require( 'Module:Status' )
local Scope = require( 'Module:Scope' )
local ValueTally = require( 'Module:ValueTally' )
local VariantTally = require( 'Module:VariantTally' )
local cargo = mw.ext.cargo

local p = {}

-- ── Offered vs as-built strip (§5.3) ─────────────────────────────────────────

-- An axis needs the same fact on both sides: a capability list on the product,
-- a single realised value on the attraction. `field` is the shorthand for the
-- two sharing a name; `offered`/`built` spell them out where they differ.
--
-- `key` names both the pill's data-facet and the matching data-<key> on every
-- row, so it is an attribute suffix, not a Cargo field: hyphens, never the
-- field's underscores.
--
-- Coaster type and material stay out until their categoryN pass gives them a
-- clean as-built column. Lift_Launch stays out for a different reason: it is
-- free wikitext, not a vocabulary — Boomerang's installations spell one fact
-- four ways, links and <br> included, and a pill renders its label as wikitext.
-- It becomes an axis when it becomes a closed set, not before.
local FACETS = {
	Coaster        = { product = 'Roller_Coaster_Products', variants = 'Roller_Coaster_Product_Variants',
	                   axes = {
	                       { key = 'restraints', label = 'Restraints', field = 'Restraints' },
	                   } },
	Ride           = { product = 'Ride_Products',           variants = 'Ride_Product_Variants',
	                   axes = {
	                       { key = 'type', label = 'Type', offered = 'Type', built = 'Category1' },
	                   } },
	['Water Slide'] = { product = 'Water_Slide_Products',   variants = 'Water_Slide_Product_Variants',
	                   axes = {
	                       { key = 'class',       label = 'Class',       field = 'Class' },
	                       { key = 'containment', label = 'Containment', field = 'Containment' },
	                   } },
}

local function offeredField(axis) return axis.offered or axis.field end
local function builtField(axis)   return axis.built   or axis.field end

--- The first product table holding a row is the answer.
local function detectType(id)
	if id == 0 then return nil end
	for _, type in ipairs({ 'Coaster', 'Ride', 'Water Slide' }) do
		local rows = cargo.query(FACETS[type].product, 'Name',
			{ where = '_pageID = ' .. id })
		if rows[1] ~= nil then return type end
	end
end

--- Installations per stored value of one column. Raw values, not folded, and
--- blanks kept: the pills filter table rows on exactly what is stored.
local function countBy(scope, attractionTable, column)
	local out = {}
	for _, row in ipairs(ValueTally.forScope(scope, column, {
		tables = { attractionTable }, blank = true, fold = false, order = 'value',
	})) do
		table.insert(out, { value = row.raw or '', count = row.total })
	end
	return out
end

--- What the product advertises on each axis, as a lowercased set. One query for
--- every axis: the fields all sit on the one product row.
local function offeredSets(cfg, id)
	local fields, sets = {}, {}
	for i, axis in ipairs(cfg.axes or {}) do
		table.insert(fields, offeredField(axis) .. '=Offered' .. i)
	end
	if #fields == 0 then return sets end

	local row = cargo.query(cfg.product, table.concat(fields, ','),
		{ where = '_pageID = ' .. id })[1] or {}
	for i, axis in ipairs(cfg.axes) do
		local set, n = {}, 0
		for value in string.gmatch(row['Offered' .. i] or '', '[^#]+') do
			value = mw.text.trim(value)
			if value ~= '' then set[value:lower()] = true; n = n + 1 end
		end
		sets[axis.key] = { set = set, count = n }
	end
	return sets
end

--- An axis earns its row only when it can actually partition the installations:
--- two or more distinct values, at least one of them recorded. A single value
--- filters nothing, and an all-blank axis says nothing. Same test the Variant
--- row has always applied to itself, now applied to every axis — a product whose
--- installations are all Body should not carry a one-pill Class row.
local function axisIsInformative(facets)
	if #facets < 2 then return false end
	for _, entry in ipairs(facets) do
		if entry.value ~= '' then return true end
	end
	return false
end

local ATTRACTION_TABLES = { Coaster = 'Roller_Coasters', Ride = 'Rides',
	['Water Slide'] = 'Water_Slides' }

--- This product's variant on each installation in scope, paired as
--- Module:VariantTally pairs it.
local function pairedVariants(type, scope, titles)
	local attractionTable = ATTRACTION_TABLES[type]
	-- An unknown |Type= is get_table's error to raise, in its own words.
	if attractionTable == nil then return {} end
	return VariantTally.byPage(attractionTable, scope, titles)
end

--- One installation's variant for this product, '#'-joined as the gadget splits it.
local function variantOf(row, byPage)
	return table.concat(byPage[tostring(row._pageID)] or {}, '#')
end

--- countBy's shape for the paired variants: one count per value, blank
--- included, ordered by value. A slide with two variants counts under each.
local function countPairedVariants(byPage)
	local totals, order = {}, {}
	for _, values in pairs(byPage) do
		if #values == 0 then values = { '' } end
		for _, value in ipairs(values) do
			if totals[value] == nil then
				totals[value] = 0
				table.insert(order, value)
			end
			totals[value] = totals[value] + 1
		end
	end
	table.sort(order)
	local out = {}
	for _, value in ipairs(order) do
		table.insert(out, { value = value, count = totals[value] })
	end
	return out
end

--- `dashed` marks a value built but never advertised — a signal, not a fault.
---
--- t-chip, not t-facet: server-side this is a value you read, and Gadget:
--- ProductFacets swaps the class when it makes the pill a control you press.
--- The module cannot know whether the gadget will load, so it renders the
--- honest half. productFacets__pill stays as the gadget's query hook and the
--- surface's own modifier root.
local function facetPill(parent, label, count, opts)
	opts = opts or {}
	local pill = parent:tag('span')
		:addClass('t-chip')
		:addClass('productFacets__pill')
		:attr('data-facet', opts.facet or '')
		:attr('data-value', opts.value or label)
	if opts.dashed then pill:addClass('productFacets__pill--unadvertised') end
	pill:tag('span'):addClass('productFacets__label'):wikitext(label)
	if count ~= nil then
		pill:tag('span'):addClass('productFacets__count'):wikitext(count)
	end
	return pill
end

local function facetRow(strip, label, build)
	local row = strip:tag('div'):addClass('productFacets__row')
	row:tag('div'):addClass('productFacets__rowLabel'):wikitext(label)
	build(row:tag('div'):addClass('productFacets__pills'))
end

--- nil when this page has no product row, so a page that only cites products
--- still renders its plain installations table.
--- `scope` is this product's Module:Scope -- see render_table.
local function strip(type, scope, id, variantsByPage)
	local cfg = FACETS[type]
	if cfg == nil or id == 0 then return nil end

	local productRow = cargo.query(cfg.product, 'Name', { where = '_pageID = ' .. id })[1]
	if productRow == nil then return nil end

	local variantRows = cargo.query(cfg.variants, 'COUNT(*)=N', {
		where = '_pageID = ' .. id .. ' AND Variant_Name IS NOT NULL',
	})
	local variantCount = tonumber(variantRows[1] and variantRows[1].N) or 0

	local attractionTable = ATTRACTION_TABLES[type]

	local html = mw.html.create('div'):addClass('productFacets')
	local rows = 0
	-- Only the axes that rendered a row: stamping a data- attribute no pill can
	-- filter on is dead weight on every row of the table.
	local stamped = {}

	local offered = offeredSets(cfg, id)
	for _, axis in ipairs(cfg.axes or {}) do
		local facets = countBy(scope, attractionTable, builtField(axis))
		if axisIsInformative(facets) then
			rows = rows + 1
			table.insert(stamped, axis)
			-- Offered values are the infobox's pills; here they only decide dashing.
			local claim = offered[axis.key] or { set = {}, count = 0 }
			facetRow(html, axis.label, function(pills)
				for _, entry in ipairs(facets) do
					local label = entry.value ~= '' and entry.value or 'Unrecorded'
					facetPill(pills, label, entry.count, {
						facet = axis.key, value = entry.value,
						-- A product with no capability list advertised nothing, so
						-- it contradicts nothing: never dash against silence.
						dashed = claim.count > 0 and entry.value ~= ''
							and not claim.set[entry.value:lower()],
					})
				end
			end)
		end
	end

	-- §4.4: the blank facet reads Base when the product declares no variants and
	-- Unknown when it does — a display label, never a stored value.
	local variantFacets = countPairedVariants(variantsByPage)
	local variantRow = function(pills)
		for _, entry in ipairs(variantFacets) do
			local label = entry.value
			if label == '' then label = variantCount == 0 and 'Base' or 'Unknown' end
			facetPill(pills, label, entry.count,
				{ facet = 'variant', value = entry.value })
		end
	end

	-- Worth showing only once the values differ, or one is real.
	local informative = #variantFacets > 1
		or (variantFacets[1] ~= nil and variantFacets[1].value ~= '')
	if informative then
		rows = rows + 1
		facetRow(html, 'Variant', variantRow)
	end

	-- Nothing to say: render nothing rather than an empty control.
	if rows == 0 then return nil, variantCount, informative end

	return tostring(html), variantCount, informative, stamped
end

local function get_table(args)
	local tables
	if (args.type == 'Coaster') then
		tables = 'Roller_Coasters'
	elseif (args.type == 'Ride') then
		tables = 'Rides'
	elseif (args.type == 'Water Slide') then
		tables = 'Water_Slides'
	else
		error("expected 'type' argument to be one of 'Coaster', 'Ride', or 'Water Slide', instead got '" .. args.type .. "'")
	end

    local fields = '_pageTitle,Name,Park,Country,YEAR(Opening)=Opening,YEAR(Opened)=Opened,Opened__precision,Status,YEAR(Closed)=Closed,Closed__precision,'
		.. 'Opened_EDTF,Opened_Earliest,Opened_Latest,Closed_EDTF'
	if (args.type ~= 'Water Slide') then
		fields = fields .. ',Owner'
	end
	if (args.Variant ~= nil) then
		fields = fields .. ',_pageID'
	end
	if (args.Inversions ~= nil) then
		fields = fields .. ',Track_Inversions'
	end
	-- Extra columns requested with |ExtraField1=, |ExtraField2=, ...
	for i, field in ipairs(args.extras or {}) do
		fields = fields .. ',' .. field .. '=Extra' .. i
	end
	for i, axis in ipairs(args.axes or {}) do
		fields = fields .. ',' .. builtField(axis) .. '=Facet' .. i
	end
	local where = args.scope:filter(tables)
	local orderBy = 'Name ASC,Park ASC'
	local groupBy = '_pageTitle'

	local tableargs = {
		where = where,
		limit = 5000,
		orderBy = orderBy,
		groupBy = groupBy
	}
	return cargo.query( tables, fields, tableargs )
end

--- Titles per past-locations query. A product can have hundreds of
--- installations; chunking keeps each IN list a sane length.
local PAST_LOCATION_CHUNK = 200

--- Every installation's past locations, in one query per chunk of titles rather
--- than one per table row.
--- @param rows table[]  installation rows carrying _pageTitle
--- @return table<string, table[]>  page title -> its stints in Ordering order
local function get_past_locations(rows)
	local byPage, titles = {}, {}
	for _, row in ipairs(rows) do
		if row._pageTitle and not byPage[row._pageTitle] then
			byPage[row._pageTitle] = {}
			table.insert(titles, row._pageTitle)
		end
	end

	for first = 1, #titles, PAST_LOCATION_CHUNK do
		local chunk = {}
		for i = first, math.min(first + PAST_LOCATION_CHUNK - 1, #titles) do
			table.insert(chunk, titles[i])
		end
		local stints = cargo.query('Roller_Coaster_Past_Locations',
			'_pageTitle=Page,Name,Park,Owner,Country,YEAR(Opened)=Opened,YEAR(Closed)=Closed,'
				.. 'Opened_EDTF=OpenedEdtf,Closed_EDTF=ClosedEdtf', {
				where = '_pageTitle IN (' .. cargoUtils.quoteList(chunk) .. ') AND _pageNamespace = 0',
				limit = 5000,
				orderBy = '_pageTitle ASC, Ordering ASC',
				groupBy = '_pageTitle,Park,Opened,Closed',
			})
		for _, stint in ipairs(stints) do
			-- The IN is collation-blind; only an exact title is an answer.
			local list = byPage[stint.Page]
			if list then table.insert(list, stint) end
		end
	end
	return byPage
end

--- A date as a year, or as written when it is uncertain ("1989 or earlier").
--- The EDTF holds the uncertain ones, which leave YEAR() empty.
local function yearOf(edtf, year)
	local from = edtf or (year ~= nil and tostring(year)) or nil
	return from and fuzzyDate.format(from, { year = true }) or nil
end

local function create_table( args )
	local mwtable = mw.html.create('table'):addClass('wikitable sortable')
	local tabledata = get_table(args)

	if (#tabledata == 0) then
		return hatnote(	"Nothing here yet. If you know of one, [[Coasterpedia:Article_Creator|create its article]] and it will appear here. If an article you expect is missing, check that the Product field in its infobox links straight to this page.", { icon='WikimediaUI-Notice.svg' } )
	end
	local data = {{}}

	-- Build header row
	table.insert(data[1], {text = 'Name', tag = 'th'})
	table.insert(data[1], {text = 'Park', tag = 'th'})
	table.insert(data[1], {text = 'Country', tag = 'th'})
	if (args.Variant ~= nil) then
		table.insert(data[1], {text = 'Variant', tag = 'th'})
	end
	if (args.Inversions ~= nil) then
		table.insert(data[1], {text = 'Inversions', tag = 'th'})
	end
	for _, field in ipairs(args.extras or {}) do
		table.insert(data[1], {text = (field:gsub('_', ' ')), tag = 'th'})
	end
	table.insert(data[1], {text = 'Opened', tag = 'th'})
	table.insert(data[1], {text = 'Status', tag = 'th'})

	-- Build table body from Cargo query results
	local pastByPage = get_past_locations(tabledata)
	for i=1,#tabledata do
		data[i+1] = {}
		local pastLocations = pastByPage[tabledata[i]._pageTitle] or {}

		local name = '[[' .. tabledata[i]._pageTitle .. '|'
			.. (tabledata[i].Name ~= nil and tabledata[i].Name ~= '' and tabledata[i].Name or tabledata[i]._pageTitle) .. ']]'

		local park
		if (tabledata[i].Park == nil and tabledata[i].Owner == nil) then
			park = "Unknown"
		elseif (tabledata[i].Park == nil and tabledata[i].Owner ~= nil) then
			park = tabledata[i].Owner
		else
			park = tabledata[i].Park
		end

		local country
		if (tabledata[i].Country ~= nil) then
			country = '<div class="flag-icon" style="display:inline-block; padding:0">[[File:'.. tabledata[i].Country .. '.svg|link='.. tabledata[i].Country .. '|27px]] '.. tabledata[i].Country .. '</div>'
		else
			country = "Unknown"
		end

		-- §5.3: printed verbatim. The empty string is the one substitution, and
		-- which label it takes depends on whether the product declares variants.
		local variant, variantRaw
		if (args.Variant ~= nil) then
			variantRaw = variantOf(tabledata[i], args.variantsByPage)
			variant = variantRaw:gsub('#', ', ')
			if variant == '' then
				variant = (args.variantCount or 0) == 0 and 'Base' or 'Unknown'
			end
		end

		local inversions
		if (args.Inversions ~= nil) then
			if (tabledata[i].Inversions ~= nil) then
				inversions = tabledata[i].Inversions
			else
				inversions = "Unknown"
			end
		end

		local opened = yearOf(tabledata[i].Opened_EDTF, tabledata[i].Opened) or "Unknown"
		-- Sorts by the earliest day it can be, else the latest ("1989 or
		-- earlier"). An unknown date keeps its text, so it still sorts last.
		local openedSort = tabledata[i].Opened_Earliest or tabledata[i].Opened_Latest
		local closedText = yearOf(tabledata[i].Closed_EDTF, tabledata[i].Closed)

		local status
		if (tabledata[i].Status ~= nil) then
			if (tabledata[i].Status:lower() == "operating") then
				status = getStatus.get_status(tabledata[i].Status)
			elseif (tabledata[i].Status:lower() == "under construction") then
				if (tabledata[i].Opening ~= nil) then
					status = "[[Under construction]], expected to open " .. tabledata[i].Opening
				else
					status = "[[Under construction]]"
				end
			elseif (tabledata[i].Status:lower() == "planned") then
				if (tabledata[i].Opening ~= nil) then
					status = "[[Planned]], expected to open " .. tabledata[i].Opening
				else
					status = "[[Planned]]"
				end
			elseif (tabledata[i].Status:lower() == "standing but not operating") then
				if (closedText ~= nil) then
					status = "[[Standing but not operating]], closed " .. closedText
				else
					status = "[[Standing but not operating]]"
				end
			elseif (tabledata[i].Status:lower() == "in storage") then
				if (closedText ~= nil) then
					status = "[[In storage]], closed " .. closedText
				else
					status = "[[In storage]]"
				end
			elseif (tabledata[i].Status:lower() == "defunct") then
				if (closedText ~= nil) then
					status = "Closed " .. closedText
				else
					status = "Closed"
				end
			elseif (tabledata[i].Status:lower() == "unknown") then
				if (closedText ~= nil) then
					status = "Unknown, closed " .. closedText
				else
					status = "Unknown"
				end
			else -- catchall for unrecognised status values to prevent a crash
				if (closedText ~= nil) then
					status = "Unknown, closed " .. closedText
				else
					status = "Unknown"
				end
			end
		else
			status = "Unknown"
		end

		for i=1,#pastLocations do
			if pastLocations[i].Name ~= nil then
				name = name ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext("Formerly " .. pastLocations[i].Name))
			else
				name = name ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext("Formerly"))
			end

			if pastLocations[i].Park ~= nil then
				park = park ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext(pastLocations[i].Park))
			elseif pastLocations[i].Owner ~= nil then
				park = park ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext(pastLocations[i].Owner))
			else
				park = park ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext('Unknown'))
			end

			if pastLocations[i].Country ~= nil then
				country = country ..'<br><div class="flag-icon" style="display:inline-block; padding:0">[[File:'.. pastLocations[i].Country .. '.svg|link='.. pastLocations[i].Country .. '|27px]] '.. pastLocations[i].Country .. '</div>'
			else
				country = country ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext('Unknown'))
			end

			local pastOpened = yearOf(pastLocations[i].OpenedEdtf, pastLocations[i].Opened)
			if pastOpened ~= nil then
				opened = opened ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext(pastOpened))
			else
				opened = opened ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext('Unknown'))
			end

			local pastClosed = yearOf(pastLocations[i].ClosedEdtf, pastLocations[i].Closed)
			if pastClosed ~= nil then
				status = status ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext('Closed ' .. pastClosed))
			else
				status = status ..'<br>' .. tostring(mw.html.create():tag('small'):wikitext('Closed'))
			end
		end

		table.insert(data[i+1], {text = name})
		table.insert(data[i+1], {text = park})
		table.insert(data[i+1], {text = country})
		if (args.Variant ~= nil) then
			table.insert(data[i+1], {text = variant})
		end
		if (args.Inversions ~= nil) then
			table.insert(data[i+1], {text = inversions})
		end
		for j = 1, #(args.extras or {}) do
			local value = tabledata[i]['Extra' .. j]
			table.insert(data[i+1], {text = (value ~= nil and value ~= '') and value or 'Unknown'})
		end
		table.insert(data[i+1], {text = opened,
			attr = openedSort and { ['data-sort-value'] = openedSort } or nil})
		table.insert(data[i+1], {text = status})

		-- Raw stored values, not display labels: the strip filters on these.
		local rowAttr = {}
		if (args.Variant ~= nil) then
			rowAttr['data-variant'] = variantRaw
		end
		for j, axis in ipairs(args.axes or {}) do
			rowAttr['data-' .. axis.key] = tabledata[i]['Facet' .. j] or ''
		end
		-- One marker for the gadget to select rows on, whatever the axes are.
		if next(rowAttr) ~= nil then
			rowAttr['data-facets'] = ''
			data[i+1].attr = rowAttr
		end
	end

	tables._table(mwtable, data)
	return tostring(mwtable)
end

function p.render_table( frame )
	local args = getArgs(frame)

	local title    = mw.title.getCurrentTitle()
	local pageName = title.text

	-- |Type= is an override; otherwise the product tables answer.
	local type = args.Type or detectType(title.id)
	if type == nil then
		-- Almost always a page being created, whose row lands on save.
		return hatnote('Installations appear here once this page is saved. If they '
			.. 'don’t, add an infobox, or pass |Type=Coaster, |Type=Ride or '
			.. '|Type=Water Slide.', { icon = 'WikimediaUI-Notice.svg' })
	end

	-- Every title that reaches this page. An attraction built to a product that
	-- has since been renamed still cites the old title in its Product field, so
	-- the table lists nothing at all when it asks under the new one alone.
	--
	-- The product scope matches the whole link target, not a prefix of one:
	-- "Volare" must not pull in the attractions citing "Volare II". Same scope
	-- the infobox's unit counts use.
	local titles = cargoUtils.findAllTitlesForPage(pageName)
	local scope = Scope.new({ product = pageName }):withTitles(pageName, titles)

	local variantsByPage = pairedVariants(type, scope, titles)
	local facets, variantCount, variantIsInformative, axes =
		strip(type, scope, title.id, variantsByPage)

	-- |Variant=yes/no overrides; a page with no facets stays opt-in.
	local showVariant = require('Module:Yesno')(args.Variant, variantIsInformative or false)

	-- |ExtraField1=, |ExtraField2=, ...: extra Cargo columns, shown after
	-- Variant/Inversions. Names go straight into the query, so they must look
	-- like a Cargo field name.
	local extras = {}
	local n = 1
	while args['ExtraField' .. n] ~= nil do
		local field = args['ExtraField' .. n]
		if not field:match('^[%a_][%w_]*$') then
			error("ExtraField" .. n .. " must be a Cargo field name, got '" .. field .. "'")
		end
		table.insert(extras, field)
		n = n + 1
	end

	local htmlOutput = mw.html.create('div')
	htmlOutput:wikitext(hatnote("This table lists every article whose Product field links to this page. If something is missing, [[Coasterpedia:Article_Creator|create the article]] or leave a note on the talk page."))
	htmlOutput:newline()
	if facets ~= nil then
		htmlOutput:wikitext(mw.getCurrentFrame():extensionTag({
			name = 'templatestyles',
			args = { src = 'Module:AttractionsByProduct/styles.css' },
		}))
		htmlOutput:wikitext(facets)
	end
	htmlOutput:wikitext(create_table({ type = type, scope = scope,
		Inversions = args.Inversions, Variant = showVariant or nil,
		variantCount = variantCount, variantsByPage = variantsByPage,
		axes = axes, extras = extras }))
	return htmlOutput
end

return p
