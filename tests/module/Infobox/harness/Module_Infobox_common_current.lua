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

function p.get_product(product, product_variant)
	if product_variant == nil then
		return product
	else
		return product .. ' — ' .. product_variant
	end
end

--- The components of a multi-product attraction (§10.2), in slot order. Each
--- entry is { product = ..., variant = ... }. Slash-joined because that is what
--- editors already type for a multi-component slide; the em dash keeps a variant
--- visibly attached to its own product.
function p.get_products(components)
	if components == nil or #components == 0 then
		return nil
	end
	local parts = {}
	for _, c in ipairs(components) do
		table.insert(parts, p.get_product(c.product, c.variant))
	end
	return table.concat(parts, ' / ')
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
			label = 'Max per tube',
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

function p.get_attraction_subheading(park, operator, location, state, country)
	local name = 'unknown'
	
	if park ~= nil then
		name = park
	end
	
	if operator ~= nil and park == nil and location == nil then
		if country == 'USA' then
			name = 'Traveling with ' .. operator
		else
			name = 'Travelling with ' .. operator
		end
	end

	if location == 'Travelling' then
		if park ~= nil then
			--- If park parameter is in use for a travelling ride and has a country in brackets, remove the country
			if (country ~= nil) then
				park = string.gsub(park, ' %(' .. country .. '%)', '')
			end
			name = 'Travelling with ' .. park
		elseif operator ~= nil then
			name = 'Travelling with ' .. operator
		else
			name = 'Travelling'
		end
	end
	
	if country == 'ship' then
		if park == nil then
			name = 'Please enter ship name into the "park" parameter'
		else
			name = 'On board the ' .. park
		end
	end
	
	--- Start the subheading creation
	local subheading = location

	if (state ~= nil) then
		subheading = string.gsub(subheading, ', ' .. state, '')
		subheading = subheading .. ', [[' .. state .. ']]'	
	end
	
	if country ~= nil then
		if location ~= nil then
			subheading = string.gsub(subheading, ', ' .. country, '')
			subheading = subheading .. ', [[' .. country .. ']]'
		end
	end
	
	if subheading == nil then
		return name
	end
	
	return string.format( '<div>%s</div> <div class="infobox__desc">%s</div>', name, subheading )
end
return p
