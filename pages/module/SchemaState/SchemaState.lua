--[[
    Module:SchemaState — where each table is in a schema rebuild.

    A rebuild runs for hours or days (migration/rebuild-2026-10.md), one table
    at a time, and the infobox that stores a table and the modules that query it
    have to change at different moments:

      old       Today's schema everywhere.
      building  The infobox stores, and so declares, the new schema. Set this,
                purge the declaring template, then run cpCargoRebuild --create.
                Queries still read the old table, which receives no more saves.
      live      Set straight after Special:SwitchCargoTable. Queries read the
                new schema.

    Change one table's STATE by editing this page. Every module that cares asks
    here; none of them names a table's state itself.
]]

require('strict')

local SchemaState = {}

local STATE = {
	Roller_Coasters               = 'live',
	Rides                         = 'live',
	Water_Slides                  = 'live',
	Roller_Coaster_Past_Locations = 'live',
	Amusement_Parks               = 'live',
	-- Variant Introduced/Discontinued (A9's "not now"). Rebuilt like the
	-- others; the declaring templates are the three variant infoboxes.
	Roller_Coaster_Product_Variants = 'live',
	Ride_Product_Variants           = 'live',
	Water_Slide_Product_Variants    = 'live',
	-- Product Introduced/Discontinued, the same way. The declaring templates
	-- are the three product infoboxes.
	Roller_Coaster_Products = 'live',
	Ride_Products           = 'live',
	Water_Slide_Products    = 'live',
}

-- Uncertain dates (migration/rebuild-2026-10.md A9): the EDTF and its bounds
-- beside a Date column. Infobox/typed stores them wherever this lists
-- `<field>_EDTF`, so these entries stay after the rebuild is contracted.
local function datesFor(t, ...)
	for _, field in ipairs({ ... }) do
		t[field .. '_EDTF'], t[field .. '_Earliest'], t[field .. '_Latest'] = true, true, true
	end
	return t
end

--- Columns a rebuild adds. The infobox drops them while a table is `old`, so
--- its #cargo_declare cannot gain them before --create reads it. A contracted
--- rebuild's columns leave this list, except the date trios above.
local ADDED = {
	Roller_Coasters               = datesFor({}, 'Opened', 'Closed'),
	Rides                         = datesFor({}, 'Opened', 'Closed'),
	Water_Slides                  = datesFor({}, 'Opened', 'Closed'),
	Roller_Coaster_Past_Locations = datesFor({}, 'Opened', 'Closed'),
	Amusement_Parks               = datesFor({}, 'Opened', 'Closed'),
	Roller_Coaster_Product_Variants = datesFor({}, 'Introduced', 'Discontinued'),
	Ride_Product_Variants           = datesFor({}, 'Introduced', 'Discontinued'),
	Water_Slide_Product_Variants    = datesFor({}, 'Introduced', 'Discontinued'),
	Roller_Coaster_Products         = datesFor({}, 'Introduced', 'Discontinued'),
	Ride_Products                   = datesFor({}, 'Introduced', 'Discontinued'),
	Water_Slide_Products            = datesFor({}, 'Introduced', 'Discontinued'),
}

--- Columns the next rebuild adds to a table that is already live, with a state
--- of their own: moving the table itself back to `building` would switch off the
--- bounds its readers use today. While `old` the infobox neither declares nor
--- stores these, and nothing queries them. After each table's rebuild, set it to
--- `live`; once all are, move the columns into ADDED and empty this.
local PENDING_STATE = {
	Roller_Coasters = 'old',
	Rides           = 'old',
	Water_Slides    = 'old',
	Amusement_Parks = 'old',
}
local PENDING = {
	Roller_Coasters = datesFor({}, 'Opening', 'Closing'),
	Rides           = datesFor({}, 'Opening', 'Closing'),
	Water_Slides    = datesFor({}, 'Opening', 'Closing'),
	Amusement_Parks = datesFor({}, 'Opening', 'Closing'),
}

local function isPending(tableName, field)
	return field ~= nil and PENDING[tableName] ~= nil and PENDING[tableName][field] == true
end

local function stateOf(tableName, field)
	if isPending(tableName, field) then return PENDING_STATE[tableName] end
	return STATE[tableName]
end

--- @param tableName string
--- @return string 'old', 'building' or 'live'
function SchemaState.state(tableName)
	return STATE[tableName] or 'old'
end

--- Whether the infobox should store (and declare) the new schema. Name the
--- column where it may be one still waiting for its rebuild.
--- @param tableName string
--- @param field string|nil
function SchemaState.storesNew(tableName, field)
	local s = stateOf(tableName, field)
	return s == 'building' or s == 'live'
end

--- Whether queries may use the new schema: the new table is the live one.
--- @param tableName string
--- @param field string|nil  as for storesNew
function SchemaState.readsNew(tableName, field)
	return stateOf(tableName, field) == 'live'
end

--- Whether `field` is a column the new schema adds to `tableName`.
function SchemaState.isAdded(tableName, field)
	return isPending(tableName, field)
		or (ADDED[tableName] ~= nil and ADDED[tableName][field] == true)
end

-- For the harness: flip a table's state without editing the page.
SchemaState._STATE = STATE
SchemaState._PENDING_STATE = PENDING_STATE

return SchemaState
