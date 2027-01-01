require("strict");

local p = {}

--------------------------------------------------------------------------------
-- Coordinate rendering
--------------------------------------------------------------------------------

function p.renderCoord( coordLat, coordLong )
	if (coordLat == nil or coordLong == nil) then
		return nil
	end
	return require( 'Module:Coordinates' )._coord({string.format("%.6f", coordLat), string.format("%.6f", coordLong)})
end
function p.setCoordIndicator (coordLat, coordLong, infobox)
	if (coordLat == nil or coordLong == nil) then
		return nil
	end
	infobox:renderIndicator( {
		data = require( 'Module:Coordinates' )._coord({string.format("%.6f", coordLat), string.format("%.6f", coordLong), primary=true})
	} )
end

--------------------------------------------------------------------------------
-- Attractions not on the map
--------------------------------------------------------------------------------

-- Which statuses make a missing coordinate a gap: something standing that a
-- satellite view shows. Layer 2 returns statuses raw; the bundle is the page's
-- (DR-004). A demolished ride is not something anyone can find in Google Maps.
local MAP_GAP_STATUS = {
	['operating']                  = true,
	['standing but not operating'] = true,
	['under refurbishment']        = true,
	['under construction']         = true,
}

function p.isMapGapStatus( status )
	return MAP_GAP_STATUS[ ( status or '' ):lower() ] == true
end

function p.isShip( value )
	return ( value or '' ):lower() == 'ship'
end

--- Whether an attraction belongs on the map: standing, at a park (Module:Travelling,
--- so not travelling or in storage), outdoors, and not on a ship. A satellite
--- view shows a roof, and a ship has no place to pin. The park's "missing
--- coordinates" line and the attraction's own Add coordinates both ask this,
--- so a page asks for its pin exactly when its park lists it.
---@param row table { status, park, owner, location, country, indoor }
---@return boolean
---@return string|nil park  the linked park, as linked (unresolved)
function p.wantsCoordinates( row )
	if row.indoor or p.isShip( row.country ) or not p.isMapGapStatus( row.status ) then
		return false
	end
	local where = require( 'Module:Travelling' ).classify( row.park, row.owner, row.location )
	if where.kind ~= 'park' then return false end
	return true, where.park
end

--- Whether the infobox says it is indoors, each type its own way, as
--- Module:ParkRoster reads the same columns: an Indoor category on a coaster,
--- indoor=yes on a ride, environment=Indoors on a water slide.
local function isIndoor( args, mark )
	if mark == 'coaster' then
		local cargoUtils = require( 'Module:CargoUtils' )
		for i = 1, 6 do
			local category = cargoUtils.cleanName( args[ 'category' .. i ] )
			if category and category:lower() == 'indoor' then return true end
		end
		return false
	elseif mark == 'slide' then
		return ( args.environment or '' ):lower() == 'indoors'
	end
	return require( 'Module:Yesno' )( args.indoor ) == true
end

--- Where the corner chip would be, on an attraction that has no coordinate and
--- should: a hidden Add coordinates link. Gadget:CoordPicker shows it to
--- someone who can edit the page and opens its map picker on it; without JS,
--- or to anyone else, nothing shows. The park's own payload (centre, pins
--- already placed) is read by the gadget at click time, so this costs no query.
---@param args table  the infobox's frame args
---@param gap table   { mark = 'coaster'|'ride'|'slide', word, name }
---@param infobox table
function p.setCoordGap( args, gap, infobox )
	local title = mw.title.getCurrentTitle()
	if title.namespace ~= 0 then return end
	local wanted, park = p.wantsCoordinates( {
		status   = args.status,
		park     = args.park,
		owner    = args.owner or args.operator,
		location = args.location,
		country  = args.country,
		indoor   = isIndoor( args, gap.mark ),
	} )
	if not wanted or not park then return end

	local cargoUtils = require( 'Module:CargoUtils' )
	local parkName = cargoUtils.cleanName( args.park ) or park
	-- The map's search when the park page has no centre to give.
	local query = { parkName }
	for _, key in ipairs( { 'location', 'country' } ) do
		local v = args[ key ] and cargoUtils.cleanName( args[ key ] )
		if v and v ~= '' and v ~= parkName then table.insert( query, v ) end
	end

	local link = mw.html.create( 'span' ):addClass( 'infobox__coordgap plainlinks' )
		:attr( 'data-page', title.prefixedText )
		:attr( 'data-name', gap.name or title.text )
		:attr( 'data-kind', gap.mark )
		:attr( 'data-word', gap.word )
		:attr( 'data-park', park )
		:attr( 'data-park-name', parkName )
		:attr( 'data-query', table.concat( query, ', ' ) )
		:wikitext( '[' .. title:fullUrl( 'action=edit' ) .. ' Add coordinates]' )
	infobox:renderIndicator( {
		data  = tostring( link ),
		class = 'infobox__indicator--coordgap infobox__indicator--pending',
	} )
end

--------------------------------------------------------------------------------
-- Cargo data helpers
--------------------------------------------------------------------------------

--- Filters a date parameter before Cargo storage. Returns nil if the value
--- uses an approximate notation: prefixed with "c." (circa) or ending in "s"
--- (indicating a decade such as "1980s"). All other values are returned
--- unchanged, including nil.
---@param date string|nil
---@return string|nil
function p.processDate(date)
	if date ~= nil and (string.sub(date, 1, 2) == 'c.' or string.sub(date, -1) == 's') then
		return nil
	end
	return date
end

--- Combines a coord_lat / coord_long pair into the "lat, long" string format
--- expected by Cargo coordinate fields. Returns nil if either component is nil.
---@param coordLat string|nil
---@param coordLong string|nil
---@return string|nil
function p.processCoord(coordLat, coordLong)
	if (coordLat ~= nil and coordLong ~= nil) then
		return string.format('%s, %s', coordLat, coordLong)
	end
	return nil
end

--------------------------------------------------------------------------------
-- Unit resolution
--------------------------------------------------------------------------------

--- Resolves the unit display strings from the |units| infobox parameter.
--- Returns a table with five fields: imperial (boolean), speed_units,
--- length_units, length_units_small, weight_units.
--- Consolidates the duplicated unit-resolution block from Infobox/coaster,
--- Infobox/ride, and Infobox/water slide (the second copy in coaster and
--- ride was dead code — it re-set the same variables without weight_units).
---@param frameArgs table  The infobox frame arguments (must contain 'units')
---@return table
function p.resolveUnits(frameArgs)
	local imperial = (frameArgs['units'] == 'imperial')
	return {
		imperial           = imperial,
		speed_units        = imperial and 'mph'    or 'km/h',
		length_units       = imperial and 'feet'   or 'metres',
		length_units_small = imperial and 'inches' or 'cm',
		weight_units       = imperial and 'lb'     or 'kg',
	}
end

--------------------------------------------------------------------------------
-- Category helpers
--------------------------------------------------------------------------------

--- Adds the appropriate status category for an attraction to the categories
--- table. The caller provides a map from lowercase status strings to category
--- names (without the Category: prefix or brackets), giving each consumer
--- full control over the exact wording. Silently does nothing if status is
--- nil or does not match any key in categoryMap.
---
--- Example:
---   common.addStatusCategories(self.categories, self.frameArgs['status'], {
---       operating                      = 'Operating rides',
---       ['under construction']         = 'Under construction rides',
---       ['standing but not operating'] = 'Standing but not operating rides',
---       defunct                        = 'Defunct rides',
---       unknown                        = 'Rides whose status is unknown',
---   })
---@param categories table   The categories array to insert into
---@param status string|nil  The raw status value from frameArgs
---@param categoryMap table  Map of lowercase status string → category name
function p.addStatusCategories(categories, status, categoryMap)
	if not status then return end
	local lcstatus = mw.language.getContentLanguage():lc(status)
	local cat = categoryMap[lcstatus]
	if cat then
		table.insert(categories, '[[Category:' .. cat .. ']]')
	end
end

--------------------------------------------------------------------------------
-- History params
--------------------------------------------------------------------------------

--- Collect a numbered `<base>N` / `<base>NFrom` / `<base>NTo` param family into
--- one list of spells.
---
--- The params are numbered **oldest first** — `name1` is the first name the
--- subject carried and the highest-numbered is the one it carries now — while
--- the returned list runs the other way, newest first. That is the order
--- Module:Infobox/typed's renderHistory both displays and stores as `Position`,
--- so `Position 1` is the current spell. Callers read the current value as
--- `[1].name`.
---
--- A bare `<base>=` is an alias of `<base>1=`: with no numbered entries at all
--- it becomes a single dateless spell, which is what keeps every article
--- predating the numbered params working, and alongside numbered entries it
--- fills slot 1 when `<base>1=` itself is absent — an article whose opening
--- name stayed in `|name=` while its dates went to `name1From`/`name1To` has a
--- first spell like any other, not a dropped one.
--- Any slot number is read; only how many TemplateData advertises is capped.
---@param frameArgs table   raw template args
---@param base string       param stem, e.g. 'name', 'owner', 'operator'
---@return table            array of { name = string, from = string, to = string }
function p.getHistoryData(frameArgs, base)
	-- getArgNums returns the slots that are actually filled, ascending, and its
	-- anchored pattern keeps <base>NFrom/<base>NTo out of the list. Walking it
	-- backwards is what flips oldest-first params into newest-first spells.
	local nums = require('Module:Common').getArgNums(base, frameArgs)
	-- Slot 1 named through the bare alias: getArgNums can only see <base>1, so
	-- without this the spell is invisible even when <base>1From/<base>1To are
	-- there, and the article silently loses its oldest name.
	if frameArgs[base] and frameArgs[base .. 1] == nil and #nums > 0 then
		table.insert(nums, 1, 1)
	end
	local data = {}
	for i = #nums, 1, -1 do
		local n = nums[i]
		table.insert(data, {
			name = frameArgs[base .. n] or frameArgs[base],
			from = frameArgs[base .. n .. 'From'] or 'unknown',
			to   = frameArgs[base .. n .. 'To']   or 'unknown',
		})
	end
	if #data == 0 and frameArgs[base] then
		table.insert(data, { name = frameArgs[base] })
	end
	return data
end

--- The value in force now: the highest-numbered spell, or nil if there are none.
---@param history table  as returned by getHistoryData
---@return string|nil
function p.currentHistoryValue(history)
	return history[1] ~= nil and history[1].name or nil
end

--------------------------------------------------------------------------------
-- Display helpers
--------------------------------------------------------------------------------

--- Split a value from its unit so the number can read loud and the unit quiet.
---
--- The markup is a contract with two consumers, and neither may be changed
--- without the other:
---   * Module:Infobox/styles.css sizes/colours .cp-value and .cp-unit;
---   * the UnitSelect gadget (Gadget:UnitSelect/unitselect.js) converts every
---     .convertable-length in place. When it finds this pair of spans it reads
---     the number and unit out of them and writes the converted pair straight
---     back in, so both the structure and the styling survive a unit switch.
---     Plain-text .convertable-length content (older page content, the
---     attraction browser) still works — the gadget falls back to its string
---     path for anything without .cp-value/.cp-unit.
---
--- The separating space lives INSIDE .cp-unit, not between the spans, so that
--- hiding a unit hides its space with it (see .cp-dimensions in styles.css)
--- while copied text still reads "35.5 m" rather than "35.5m".
---@param value string|number  the number, already display-formatted
---@param units string|nil     unit word, e.g. 'metres', 'km/h'
---@return string html
local function measurement( value, units )
	local html = '<span class="cp-value">' .. value .. '</span>'
	if units ~= nil and units ~= '' then
		html = html .. '<span class="cp-unit">&nbsp;' .. units .. '</span>'
	end
	return '<span class="convertable-length">' .. html .. '</span>'
end

function p.get_length ( length, units )
	if length == nil then return nil end
	return measurement( length, units )
end

function p.get_speed ( speed, units )
	if speed == nil then return nil end
	return measurement( speed, units )
end

function p.get_weight ( weight, units )
	if weight == nil then return nil end
	return measurement( weight, units )
end

--- A number whose unit is not convertable — degrees, g-force, years.
---
--- A unit written with a leading space (' years', " ''g''") is a separate word
--- and recedes like a measurement's unit; one written tight against the number
--- ('°', '%') belongs to the number and stays with it at full size.
---@param value string|number  the number, already display-formatted
---@param units string|nil     unit suffix exactly as authored, space and all
---@return string|nil html
function p.get_scalar( value, units )
	if value == nil then return nil end
	if units == nil or units == '' then
		return '<span class="cp-value">' .. value .. '</span>'
	end
	local word = units:match( '^%s+(.-)%s*$' )
	if word == nil or word == '' then
		return '<span class="cp-value">' .. value .. units .. '</span>'
	end
	return '<span class="cp-value">' .. value .. '</span>'
		.. '<span class="cp-unit">&nbsp;' .. word .. '</span>'
end

function p.get_dimensions( dimension1, dimension2, imperial )
	if (dimension1 == nil or dimension2 == nil) then return nil end
	-- Short register, matching the inline units Module:Infobox/typed resolves.
	local units
	if imperial == true then
		units = 'ft'
	else
		units = 'm'
	end
	-- Both halves keep their own unit so each stays independently convertable;
	-- styles.css hides the first one, leaving "88 × 30 metres" on screen.
	return '<span class="cp-dimensions">'
		.. p.get_length(dimension1,units)
		.. '<span class="cp-dimensions__x">×</span>'
		.. p.get_length(dimension2,units)
		.. '</span>'
end

function p.get_section( section, subsection )
	if section == nil then 
		return nil
	elseif subsection == nil then
		return section
	else
		return section .. ' — ' .. subsection
	end
end

--- The one way a multi-valued infobox field renders: Module:List's hlist, so
--- the values sit at data size in their own link colour, separated by the "·"
--- that Common.css already supplies site-wide. A chip demoted data to label
--- size and painted its links to look unclickable. DR-001 §2.1.
--- Returns nil for an empty list, so callers can pass the result straight to
--- renderItem's `data` and let it suppress the row.
function p.get_list(values)
	if values == nil or #values == 0 then
		return nil
	end
	return require('Module:List').makeList('horizontal', values)
end

--- The name a product link reads as, without its "(Maker product)"
--- disambiguator: [[Python (WhiteWater West product)|Python]] → "python".
local function productName(product)
	local name = mw.ustring.match(product, '^%[%[[^|%]]*|([^%]]+)%]%]$')
		or mw.ustring.match(product, '^%[%[([^|%]]+)%]%]$')
		or product
	name = mw.ustring.gsub(name, '%s*%b()%s*$', '')
	return mw.ustring.lower(mw.text.trim(name))
end

--- A variant named after its product (WhiteWater's Python beside Family
--- Python) shows as the product alone. The variant is still stored as written,
--- so the attraction still joins to that variant row.
function p.get_product(product, product_variant)
	if product_variant == nil
		or mw.ustring.lower(mw.text.trim(product_variant)) == productName(product) then
		return product
	end
	return product .. ' — ' .. product_variant
end

--- The components of a multi-product attraction (§10.2), in slot order. Each
--- entry is { product = ..., variant = ... }. One hlist item per component, so
--- several products read the same way as any other multi-valued field; the em
--- dash inside an item keeps a variant visibly attached to its own product,
--- which the "·" between items would not.
function p.get_products(components)
	if components == nil or #components == 0 then
		return nil
	end
	local parts = {}
	for _, c in ipairs(components) do
		table.insert(parts, p.get_product(c.product, c.variant))
	end
	return p.get_list(parts)
end

function p.get_min_height( min_height, length_units_small )
	if min_height == nil then
		return nil
	elseif min_height == 'none' then
		return 'None'
	else return p.get_length(min_height, length_units_small)
	end
end

function p.get_adult_and_child_restrictions( children_only, adult_only_with_child )
	if children_only == 'yes' then
		return 'Children only'
	elseif adult_only_with_child == 'yes' then
		return 'No adults unless accompanying a child'
	else
		return nil
	end
end

function p.render_restrictions( self, infobox ) 
	local length_units
	local weight_units
	if self.frameArgs[ 'units' ] == 'imperial' then
		length_units = 'inches'
		weight_units = 'lb'
	else
		length_units = 'cm'
		weight_units = 'kg'
	end
	
	local heightTable = {
		infobox:renderItem( {
			label = 'Minimum',
			data = p.get_min_height(self.frameArgs[ 'min_height' ], length_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Min Driver',
			data = p.get_min_height(self.frameArgs[ 'min_height_driver' ], length_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Min Standing',
			data = p.get_min_height(self.frameArgs[ 'min_height_standing' ], length_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Min Upside-down',
			data = p.get_min_height(self.frameArgs[ 'min_height_upside_down' ], length_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Min unaccompanied',
			data = p.get_length(self.frameArgs[ 'min_height_unaccompanied' ], length_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Max unaccompanied',
			data = p.get_length(self.frameArgs[ 'max_height_without_child' ], length_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Maximum',
			data = p.get_length(self.frameArgs[ 'max_height' ], length_units),
			row = true,
			spacebetween = true
		} )
	}
	
	local ageTable = {
		infobox:renderItem( {
			label = 'Minimum',
			data = p.years(self.frameArgs[ 'min_age' ]),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Min Driver',
			data = p.years(self.frameArgs[ 'min_age_driver' ]),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Min unaccompanied',
			data = p.years(self.frameArgs[ 'min_age_unaccompanied' ]),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Max unaccompanied',
			data = p.years(self.frameArgs[ 'max_age_without_child' ]),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Maximum',
			data = p.years(self.frameArgs[ 'max_age' ]),
			row = true,
			spacebetween = true
		} )
	}
	
	local weightTable = {
		infobox:renderItem( {
			label = 'Minimum',
			data = p.get_weight(self.frameArgs[ 'min_weight' ], weight_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Maximum weight per tube',
			data = p.get_weight(self.frameArgs[ 'max_weight_per_tube' ], weight_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Maximum',
			data = p.get_weight(self.frameArgs[ 'max_weight' ], weight_units),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Max unaccompanied',
			data = p.years(self.frameArgs[ 'max_age_without_child' ]),
			row = true,
			spacebetween = true
		} ),
		infobox:renderItem( {
			label = 'Maximum',
			data = p.years(self.frameArgs[ 'max_age' ]),
			row = true,
			spacebetween = true
		} )
	}
	local sectionTable = {
		infobox:renderItem( {
			label = 'Height',
			data = table.concat( heightTable )
		} ),
		infobox:renderItem( {
			label = 'Age',
			data = table.concat( ageTable )
		} ),
		infobox:renderItem( {
			label = 'Weight',
			data = table.concat( weightTable )
		} )
	}
	infobox:renderSection( {
		title = 'Restrictions',
		content = table.concat( sectionTable )
	} )
end

function p.get_attraction_subheading(park, owner, location, state, country)
	local cargoUtils = require('Module:CargoUtils')
	local name = 'unknown'

	if park ~= nil then
		name = park
	end

	-- Where it is: Module:Travelling's rule (DR-006). The owner is shown as
	-- written, links and all, less a trailing "(Country)" the flag already says.
	local where = require('Module:Travelling').classify(park, owner, location)
	local function showmanAsWritten()
		if where.owner == nil then return nil end
		local raw = park
		if owner ~= nil and cargoUtils.cleanName(owner) == where.owner then
			raw = owner
		end
		if raw ~= nil and country ~= nil then
			-- Off the words the reader sees, never a link's target: [[X (UK)]]
			-- becomes [[X (UK)|X]], not a link to a different page, [[X]].
			local suffix = ' %(' .. cargoUtils.escapePattern(country) .. '%)'
			local links = {}
			raw = raw:gsub('%[%[.-%]%]', function(link)
				table.insert(links, link)
				return '\1' .. #links .. '\2'
			end)
			raw = raw:gsub(suffix, '')
			raw = raw:gsub('\1(%d+)\2', function(i)
				local target, label = links[tonumber(i)]:match('^%[%[([^|%]]*)|?(.-)%]%]$')
				if not target then return links[tonumber(i)] end
				local shown = (label ~= '' and label or target):gsub(suffix, '')
				if shown == target then return '[[' .. target .. ']]' end
				return '[[' .. target .. '|' .. shown .. ']]'
			end)
		end
		return raw
	end

	if where.kind == 'travelling' then
		local who = showmanAsWritten()
		name = (country == 'USA' and 'Traveling' or 'Travelling') .. (who and (' with ' .. who) or '')
	elseif where.kind == 'storage' then
		if where.park ~= nil then
			name = 'In storage at ' .. park
		else
			local who = showmanAsWritten()
			name = 'In storage' .. (where.place and (' in ' .. where.place) or '')
				.. (who and (' with ' .. who) or '')
		end
	elseif where.onLoan then
		name = park .. ', on loan from ' .. showmanAsWritten()
	end
	
	if country == 'ship' then
		if park == nil then
			name = 'Put the ship’s name in the "park" field'
		else
			name = 'On board the ' .. park
		end
	end
	
	--- Start the subheading creation. Location holds neither the state nor
	--- the country (migration/rebuild-2026-10.md B1); both are added here.
	local subheading = location

	-- No location, no line to fold the state into: |state= alone says nothing
	-- the header can place.
	if state ~= nil and subheading ~= nil then
		subheading = subheading .. ', ' .. require('Module:Country handler').stateLink(state)
	end
	
	if country ~= nil and subheading ~= nil then
		subheading = subheading .. ', [[' .. country .. ']]'
	end
	
	if subheading == nil then
		return name
	end
	
	return string.format( '<div>%s</div> <div class="infobox__desc">%s</div>', name, subheading )
end
-- ── Coaster types ────────────────────────────────────────────────────────────
-- Material left a coaster's |category1..6= for |track_material= in the 2026-10
-- rebuild (migration/rebuild-2026-10.md A2), so the slots hold types only. A
-- material word in one is the old shape: left out and raised.
local COASTER_MATERIAL_WORDS = {
	steel = true, wooden = true, wood = true, hybrid = true, mixed = true,
}

--- A coaster's types from |category1..6=, packed in slot order, and the
--- material words found among them.
--- @param get function  param name -> raw value or nil
--- @return string[] types, table[] materials  each { slot = n, word = text }
function p.coasterTypeSlots(get)
	local cargoUtils = require('Module:CargoUtils')
	local types, materials = {}, {}
	for i = 1, 6 do
		local raw = get('category' .. i)
		local name = cargoUtils.cleanName(raw)
		if name and COASTER_MATERIAL_WORDS[mw.ustring.lower(name)] then
			table.insert(materials, { slot = i, word = name })
		elseif name then
			table.insert(types, mw.text.trim(raw))
		end
	end
	return types, materials
end

--- Register, store and check a coaster's type slots. Category1..6 hold the
--- packed types, so a query sees the same columns whichever slots the article
--- used.
--- @param infobox table  the typed infobox
--- @return string[]  the types, as coasterTypeSlots returns them
function p.storeCoasterTypes(infobox)
	local types, materials = p.coasterTypeSlots(function(k) return infobox:getParam(k) end)
	for i = 1, 6 do
		-- Registers the slot's TemplateData (and stores it as written, which the
		-- packed value below overwrites).
		infobox:storeField({ param = 'category' .. i, cargoField = 'Category' .. i,
			label = i == 1 and 'Type' or ('Type ' .. i),
			description = 'Type of coaster (e.g. Inverted, Launched, Kiddie). '
				.. 'Not its material: that is Track material.',
			suggested = i == 1 })
	end
	for i = 1, 6 do
		infobox:storeField({ value = types[i], cargoField = 'Category' .. i })
	end
	for _, m in ipairs(materials) do
		infobox:addIssue('Type', string.format(
			'%s is a material, not a type. Give it as Track material '
			.. '(|track_material=) and remove it from |category%d=.', m.word, m.slot))
	end
	return types
end

--- Material categories by name. Other has none: it is what is left, not a kind.
local COASTER_MATERIAL_CATEGORIES = { Steel = true, Wooden = true, Mixed = true }

--- A coaster's material and type categories: "Steel roller coasters" from
--- |track_material=, "Kiddie roller coasters" from each type slot.
--- @param categories table  the infobox's category list, appended to
--- @param args table  frame args
--- @param classKey string  'roller', 'powered' or 'alpine'
function p.addCoasterTypeCategories(categories, args, classKey)
	local cargoUtils = require('Module:CargoUtils')
	local track = cargoUtils.categoryText(args['track_material'])
	if track then track = track:sub(1, 1):upper() .. track:sub(2):lower() end
	if track == nil then
		table.insert(categories, string.format(
			'[[Category:%s coasters with no track material in the infobox]]', classKey))
	elseif COASTER_MATERIAL_CATEGORIES[track] then
		table.insert(categories, string.format('[[Category:%s %s coasters]]', track, classKey))
	end
	for _, v in ipairs((p.coasterTypeSlots(function(k) return args[k] end))) do
		local text = cargoUtils.categoryText(v)
		if text then
			table.insert(categories, string.format('[[Category:%s %s coasters]]', text, classKey))
		end
	end
end

return p
