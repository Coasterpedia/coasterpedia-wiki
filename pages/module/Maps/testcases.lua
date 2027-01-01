-- Module:Maps/testcases
-- ScribuntoUnit test suite for Module:Maps.
-- Run via [[Special:BlankPage/ScribuntoConsole]] or the ScribuntoUnit test runner.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite         = ScribuntoUnit.new()
local maps          = require("Module:Maps")

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function base3()
	return { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } }
end

local function parkSpec()
	return {
		match = { { columns = { 'Park' }, values = { 'Alton Towers' } } },
		layers = {
			{
				tables = {
					{ name = 'Roller_Coasters', icon = 'Coaster Map Pin.png' },
					{ name = 'Rides',           icon = 'Ride Map Icon.png' },
					{ name = 'Water_Slides',    icon = 'Slide Map Icon.png' },
				},
				statusIn = { 'under construction', 'operating', 'standing but not operating' },
			},
			{ tables = base3(), statusIn = { 'defunct', 'in storage' }, icon = 'Grey-Marker-Icon-2x.png' },
			{ tables = { { name = 'Roller_Coaster_Past_Locations' } }, icon = 'Grey-Marker-Icon-2x.png' },
		},
	}
end

local function manufacturerSpec()
	return {
		match = { { columns = { 'Manufacturer', 'Builder', 'Designer' }, values = { 'Vekoma' } } },
		layers = {
			{ tables = base3(), statusIn = { 'operating' }, icon = 'Map icon green.png' },
			{ tables = base3(), statusIn = { 'unknown', 'defunct' }, icon = 'Map icon red.png' },
			{ tables = base3(), statusIn = { 'under construction', 'standing but not operating', 'planned', 'in storage', 'under refurbishment' }, icon = 'Map icon amber.png' },
			{ tables = base3(), icon = 'Map icon amber.png', pastLocation = true },
		},
	}
end

local function productSpec()
	return {
		match = { { columns = { 'Product' }, values = { 'SLC' } } },
		layers = {
			{ tables = base3(), statusIn = { 'under construction', 'operating', 'standing but not operating' }, icon = 'Map icon green.png' },
			{ tables = base3(), statusIn = { 'defunct', 'in storage' }, icon = 'Map icon red.png' },
			{ tables = base3(), icon = 'Map icon red.png', pastLocation = true },
		},
	}
end

local function countrySpec(state)
	local match = { { columns = { 'Country' }, values = { 'USA' } } }
	if state then
		table.insert(match, { columns = { 'State' }, values = { state } })
	end
	return {
		match = match,
		layers = {
			{
				tables = {
					{ name = 'Roller_Coasters', icon = 'Coaster Map Pin.png' },
					{ name = 'Rides',           icon = 'Ride Map Icon.png' },
					{ name = 'Water_Slides',    icon = 'Slide Map Icon.png' },
					{ name = 'Amusement_Parks', icon = 'Park Map Icon.png' },
				},
				statusIn = { 'operating' },
			},
		},
	}
end

-- Synthetic fixture: exercises multi-column OR matching plus a per-layer join
-- override. The Owner/Operator column pair is real on Amusement_Parks only —
-- attraction tables store a single Owner — so don't copy this as a live spec.
local function companySpec()
	return {
		match = { { columns = { 'Owner', 'Operator' }, values = { 'Six Flags' } } },
		layers = {
			{
				tables = { { name = 'Amusement_Parks', icon = 'Map icon green.png' } },
				statusIn = { 'operating' },
				join = {
					table = 'History',
					match = {
						{ columns = { 'Type' }, values = { 'owner', 'operator' } },
						{ columns = { 'Position' }, values = { '1' } },
					},
				},
			},
			{ tables = { { name = 'Roller_Coasters', icon = 'Map icon green.png' } }, statusIn = { 'operating' } },
		},
	}
end

local function makeMockFrame()
	local calls = {}
	local frame = {}
	function frame:callParserFunction(name, args)
		table.insert(calls, { name = name, args = args })
		return 'RESULT_OF_' .. name
	end
	return frame, calls
end

-- ---------------------------------------------------------------------------
-- 1. buildSegments — input validation
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_specNotATable_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: spec must be a table',
		'a non-table spec should raise a clear error',
		'not a table')
end

function suite:test_buildSegments_missingMatch_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: spec.match is required and must be a non-empty array',
		'a spec with no match at all should raise a clear error',
		{ layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_emptyMatch_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: spec.match is required and must be a non-empty array',
		'an empty match array should raise the same error as a missing one',
		{ match = {}, layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_matchEntryMissingColumns_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every spec.match entry needs non-empty columns',
		'a match entry with no columns should raise a clear error',
		{ match = { { values = { 'X' } } }, layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_matchEntryEmptyColumns_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every spec.match entry needs non-empty columns',
		'a match entry with an empty columns array should raise the same error as a missing one',
		{ match = { { columns = {}, values = { 'X' } } }, layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_matchEntryMissingValuesAndIsNull_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every spec.match entry needs values or isNull',
		'a match entry with neither values nor isNull should raise a clear error',
		{ match = { { columns = { 'Park' } } }, layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_matchEntryEmptyValues_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every spec.match entry needs values or isNull',
		'a match entry with an empty values array (and no isNull) should raise the same error',
		{ match = { { columns = { 'Park' }, values = {} } }, layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_isNullEntry_doesNotRequireValues()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, isNull = true } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertEquals(1, #segments, 'an isNull-only match entry should be accepted')
end

function suite:test_buildSegments_secondMatchEntryMissingValues_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every spec.match entry needs values or isNull',
		'a second match entry with neither values nor isNull should raise a clear error too',
		{ match = { { columns = { 'Country' }, values = { 'USA' } }, { columns = { 'State' } } }, layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } } })
end

function suite:test_buildSegments_missingLayers_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: spec.layers is required and must be non-empty',
		'a spec with no layers should raise a clear error',
		{ match = { { columns = { 'Park' }, values = { 'X' } } } })
end

function suite:test_buildSegments_layerWithNoTables_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every layer needs at least one entry in tables',
		'a layer with an empty tables list should raise a clear error',
		{ match = { { columns = { 'Park' }, values = { 'X' } } }, layers = { { tables = {} } } })
end

function suite:test_buildSegments_tableEntryMissingName_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every table entry needs a name',
		'a table entry with no name should raise a clear error',
		{ match = { { columns = { 'Park' }, values = { 'X' } } }, layers = { { tables = { { icon = 'X.png' } } } } })
end

function suite:test_buildSegments_noIconResolvable_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps: no icon specified for table "Roller_Coasters" (set it on the table entry or the layer)',
		'a table entry with no icon, and no layer-level fallback, should raise a clear error',
		{ match = { { columns = { 'Park' }, values = { 'X' } } }, layers = { { tables = { { name = 'Roller_Coasters' } } } } })
end

function suite:test_buildSegments_pastLocationAndJoinTogether_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: a layer cannot set both pastLocation and join',
		'a layer with both pastLocation and join should raise a clear error',
		{
			match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
			layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } }, pastLocation = true, join = { table = 'History', match = { { columns = { 'Type' }, values = { 'owner' } } } } } },
		})
end

function suite:test_buildSegments_joinMissingTable_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: layer.join needs a table',
		'a join with no table should raise a clear error',
		{
			match = { { columns = { 'Owner' }, values = { 'X' } } },
			layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { match = { { columns = { 'Type' }, values = { 'owner' } } } } } },
		})
end

function suite:test_buildSegments_joinMissingMatch_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: layer.join needs a non-empty match',
		'a join with no match should raise a clear error',
		{
			match = { { columns = { 'Owner' }, values = { 'X' } } },
			layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { table = 'History' } } },
		})
end

function suite:test_buildSegments_joinMatchEntryMissingColumns_throws()
	self:assertThrows(maps.buildSegments,
		'Module:Maps.buildSegments: every layer.join.match entry needs non-empty columns',
		'a join match entry with no columns should raise a clear error',
		{
			match = { { columns = { 'Owner' }, values = { 'X' } } },
			layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { table = 'History', match = { { values = { 'owner' } } } } } },
		})
end

-- ---------------------------------------------------------------------------
-- 2. buildSegments — match clause (values, multiple columns, negate, isNull)
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_singleColumnSingleValue()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'Alton Towers' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains(
		'(Park = "Alton Towers" OR Park LIKE "%[[Alton Towers]]%" OR Park LIKE "%[[Alton Towers|%")',
		segments[1], true,
		'a single column and value should produce one three-way OR clause'
	)
end

function suite:test_buildSegments_multiColumnSingleValue_orsAllColumns()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer', 'Builder', 'Designer' }, values = { 'Vekoma' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains('Manufacturer = "Vekoma"', segments[1], true, 'should match on Manufacturer')
	self:assertStringContains('Builder = "Vekoma"', segments[1], true, 'should match on Builder')
	self:assertStringContains('Designer = "Vekoma"', segments[1], true, 'should match on Designer')
end

function suite:test_buildSegments_singleColumnMultipleValues_orsAllValues()
	local segments = maps.buildSegments({
		match = { { columns = { 'Type' }, values = { 'owner', 'operator' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains(
		'(Type = "owner" OR Type LIKE "%[[owner]]%" OR Type LIKE "%[[owner|%" OR Type = "operator" OR Type LIKE "%[[operator]]%" OR Type LIKE "%[[operator|%")',
		segments[1], true,
		'multiple values for one column should be ORed together'
	)
end

function suite:test_buildSegments_multipleMatchEntries_andsThemTogether()
	local segments = maps.buildSegments({
		match = { { columns = { 'Country' }, values = { 'USA' } }, { columns = { 'State' }, values = { 'California' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains(
		'(Country = "USA" OR Country LIKE "%[[USA]]%" OR Country LIKE "%[[USA|%") AND (State = "California" OR State LIKE "%[[California]]%" OR State LIKE "%[[California|%")',
		segments[1], true,
		'multiple match entries should each get their own clause, ANDed together'
	)
end

function suite:test_buildSegments_negate_wrapsClauseInNot()
	local segments = maps.buildSegments({
		match = { { columns = { 'Position' }, values = { '1' }, negate = true } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains(
		'NOT (Position = "1" OR Position LIKE "%[[1]]%" OR Position LIKE "%[[1|%")',
		segments[1], true,
		'negate should wrap the whole entry clause in NOT (...)'
	)
end

function suite:test_buildSegments_isNull_singleColumn()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, isNull = true } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains('(Park IS NULL)', segments[1], true,
		'isNull should produce an IS NULL check, not a value comparison')
end

function suite:test_buildSegments_isNull_negate_meansIsNotNull()
	local segments = maps.buildSegments({
		match = { { columns = { 'Owner' }, isNull = true, negate = true } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains('NOT (Owner IS NULL)', segments[1], true,
		'isNull + negate should produce NOT (column IS NULL), i.e. IS NOT NULL')
end

function suite:test_buildSegments_isNull_multipleColumns_orsThem()
	local segments = maps.buildSegments({
		match = { { columns = { 'Owner', 'Operator' }, isNull = true } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains('(Owner IS NULL OR Operator IS NULL)', segments[1], true,
		'multiple columns in an isNull entry should be ORed together')
end

function suite:test_buildSegments_escapesQuoteAndBackslash_leavesApostropheAlone()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { "O'Brien's \"100%\" Wooden_Coaster \\test" } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains(
		"Park = \"O'Brien's \\\"100%\\\" Wooden_Coaster \\\\test\"",
		segments[1], true,
		"the exact-match branch should escape the quote and backslash, but leave the apostrophe untouched"
	)
end

function suite:test_buildSegments_likeBranchEscapesPercentAndUnderscore()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { "O'Brien's \"100%\" Wooden_Coaster \\test" } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains(
		"Park LIKE \"%[[O'Brien's \\\"100\\%\\\" Wooden\\_Coaster \\\\test]]%\"",
		segments[1], true,
		"the LIKE branches should additionally escape % and _"
	)
end

-- ---------------------------------------------------------------------------
-- 3. buildSegments — status filtering
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_statusInPresent_addsStatusFilter()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } }, statusIn = { 'operating', 'defunct' } } },
	})
	self:assertStringContains('(Status = "operating" OR Status = "defunct")', segments[1], true,
		"multiple statusIn values should be OR'd together")
end

function suite:test_buildSegments_statusInOmitted_noStatusFilter()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertNotStringContains('Status =', segments[1], true,
		'a layer with no statusIn should not filter by status at all')
end

-- ---------------------------------------------------------------------------
-- 4. buildSegments — per-table schema
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_regularTable_usesCoordAndIncludesStatus()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertStringContains('Coord__lat IS NOT NULL', segments[1], true,
		'Roller_Coasters should filter on Coord, not PastCoord')
	self:assertStringContains('fields=_pageName,Status,Opened,Closed,Coord', segments[1], true,
		'Roller_Coasters has a Status column, so it should appear in the field list')
end

function suite:test_buildSegments_pastLocationsTableDirect_usesPastCoordAndOmitsStatus()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coaster_Past_Locations', icon = 'X.png' } } } },
	})
	self:assertStringContains('PastCoord__lat IS NOT NULL', segments[1], true,
		'Roller_Coaster_Past_Locations should filter on PastCoord, not Coord')
	self:assertStringContains('fields=_pageName,Opened,Closed,PastCoord', segments[1], true,
		'Roller_Coaster_Past_Locations has no Status column, so it should be omitted from the field list')
end

function suite:test_buildSegments_amusementParksTable_usesCoordinatesColumn()
	local segments = maps.buildSegments({
		match = { { columns = { 'Country' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } } } },
	})
	self:assertStringContains('Coordinates__lat IS NOT NULL', segments[1], true,
		'Amusement_Parks should filter on Coordinates, not Coord')
	self:assertStringContains('fields=_pageName,Status,Opened,Closed,Coordinates', segments[1], true,
		'Amusement_Parks has a Status column and uses Coordinates as its coordinate field')
end

-- ---------------------------------------------------------------------------
-- 5. buildSegments — icon resolution
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_tableIconOverridesLayerIcon()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'Specific.png' } }, icon = 'Default.png' } },
	})
	self:assertStringContains('icon=Specific.png', segments[1], true,
		"a table entry's own icon should take priority over the layer's default")
end

function suite:test_buildSegments_layerIconUsedWhenTableHasNone()
	local segments = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'Default.png' } },
	})
	self:assertStringContains('icon=Default.png', segments[1], true,
		"a table entry with no icon of its own should fall back to the layer's icon")
end

-- ---------------------------------------------------------------------------
-- 6. buildSegments — pastLocation
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_pastLocation_oneJoinSegmentPerTable()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
		layers = { { tables = base3(), icon = 'X.png', pastLocation = true } },
	})
	self:assertEquals(3, #segments,
		'pastLocation = true should produce one joined segment per table in the layer')
end

function suite:test_buildSegments_pastLocation_joinsOnPageId()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true } },
	})
	self:assertStringContains(
		'join on=Roller_Coasters._pageID=Roller_Coaster_Past_Locations._pageID',
		segments[1], true,
		'the join should always key on _pageID, never _pageName'
	)
end

function suite:test_buildSegments_pastLocation_qualifiesEveryColumnInAnEntry()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer', 'Builder' }, values = { 'Vekoma' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true } },
	})
	self:assertStringContains('Roller_Coasters.Manufacturer = "Vekoma"', segments[1], true,
		'the match clause should be qualified against the joined base table')
	self:assertStringContains('Roller_Coasters.Builder = "Vekoma"', segments[1], true,
		'every column within a match entry should be qualified, not just the first')
end

function suite:test_buildSegments_pastLocation_qualifiesEveryMatchEntry()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'Vekoma' } }, { columns = { 'Country' }, values = { 'USA' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true } },
	})
	self:assertStringContains('Roller_Coasters.Manufacturer = "Vekoma"', segments[1], true,
		'the first match entry should be qualified against the joined base table')
	self:assertStringContains('Roller_Coasters.Country = "USA"', segments[1], true,
		'every match entry should be qualified, not just the first')
end

function suite:test_buildSegments_pastLocation_sourcesOpenedClosedCoordFromPastLocationsTable()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true } },
	})
	self:assertStringContains(
		'Roller_Coaster_Past_Locations.Opened,Roller_Coaster_Past_Locations.Closed,Roller_Coaster_Past_Locations.PastCoord',
		segments[1], true,
		'Opened, Closed, and the coordinate should be sourced from Roller_Coaster_Past_Locations itself'
	)
end

function suite:test_buildSegments_pastLocation_sourcesPageNameFromBaseTable()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true } },
	})
	self:assertStringContains('Roller_Coasters._pageName', segments[1], true,
		'_pageName should come from the joined base table')
end

function suite:test_buildSegments_pastLocation_statusIsFixedRelocatedLiteral()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true } },
	})
	self:assertStringContains("CONCAT('Relocated')=Status", segments[1], true,
		'Status should be the fixed literal Relocated, not the base table\'s actual Status column')
	self:assertNotStringContains('Roller_Coasters.Status', segments[1], true,
		'the base table\'s real Status column should never be queried for a pastLocation segment')
end

function suite:test_buildSegments_pastLocation_ignoresStatusIn()
	local segments = maps.buildSegments({
		match = { { columns = { 'Manufacturer' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters' } }, icon = 'X.png', pastLocation = true, statusIn = { 'operating' } } },
	})
	self:assertNotStringContains('Status = "operating"', segments[1], true,
		'pastLocation segments should never be status-filtered')
end

-- ---------------------------------------------------------------------------
-- 7. buildSegments — join
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_join_queriesBothTables()
	local segments = maps.buildSegments({
		match = { { columns = { 'Owner' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { table = 'History', match = { { columns = { 'Type' }, values = { 'owner' } } } } } },
	})
	self:assertStringContains('tables=Amusement_Parks,History', segments[1], true,
		'a join segment should list both the queried table and the joined table')
end

function suite:test_buildSegments_join_joinsOnPageId()
	local segments = maps.buildSegments({
		match = { { columns = { 'Owner' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { table = 'History', match = { { columns = { 'Type' }, values = { 'owner' } } } } } },
	})
	self:assertStringContains('join on=Amusement_Parks._pageID=History._pageID', segments[1], true,
		'the join should key on _pageID')
end

function suite:test_buildSegments_join_ignoresSpecMatch_usesOnlyJoinMatch()
	local segments = maps.buildSegments({
		match = { { columns = { 'Operator' }, values = { 'SpecMatchValue' } } },
		layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { table = 'History', match = { { columns = { 'Name' }, values = { 'JoinMatchValue' } } } } } },
	})
	self:assertNotStringContains('SpecMatchValue', segments[1], true,
		'spec.match should not be applied to a layer that has a join')
	self:assertStringContains('History.Name', segments[1], true,
		'layer.join.match should be qualified against the joined table')
	self:assertStringContains('JoinMatchValue', segments[1], true,
		'layer.join.match should be the condition actually applied')
end

function suite:test_buildSegments_join_qualifiesCoordCheckAndFields()
	local segments = maps.buildSegments({
		match = { { columns = { 'Owner' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, join = { table = 'History', match = { { columns = { 'Type' }, values = { 'owner' } } } } } },
	})
	self:assertStringContains('Amusement_Parks.Coordinates__lat IS NOT NULL', segments[1], true,
		'the coordinate not-null check should be qualified with the queried table name when joined')
	self:assertStringContains(
		'fields=Amusement_Parks._pageName,Amusement_Parks.Status,Amusement_Parks.Opened,Amusement_Parks.Closed,Amusement_Parks.Coordinates',
		segments[1], true,
		'every output field should be qualified with the queried table name when joined'
	)
end

function suite:test_buildSegments_join_outputFieldsAreNormal()
	local segments = maps.buildSegments({
		match = { { columns = { 'Owner' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Amusement_Parks', icon = 'X.png' } }, statusIn = { 'operating' }, join = { table = 'History', match = { { columns = { 'Type' }, values = { 'owner' } } } } } },
	})
	self:assertStringContains('(Amusement_Parks.Status = "operating")', segments[1], true,
		'statusIn should still apply normally to a join segment')
end

-- ---------------------------------------------------------------------------
-- 8. buildSegments — realistic specs
-- ---------------------------------------------------------------------------

function suite:test_buildSegments_parkSpec_sevenSegments()
	self:assertEquals(7, #maps.buildSegments(parkSpec()),
		'the Park spec should produce 7 segments')
end

function suite:test_buildSegments_manufacturerSpec_twelveSegments()
	self:assertEquals(12, #maps.buildSegments(manufacturerSpec()),
		'the Manufacturer spec should produce 12 segments')
end

function suite:test_buildSegments_productSpec_nineSegments()
	self:assertEquals(9, #maps.buildSegments(productSpec()),
		'the Product spec should produce 9 segments')
end

function suite:test_buildSegments_countrySpec_fourSegments()
	self:assertEquals(4, #maps.buildSegments(countrySpec()),
		'the Country spec (no state) should produce 4 segments, one per table')
end

function suite:test_buildSegments_companySpec_twoSegments()
	self:assertEquals(2, #maps.buildSegments(companySpec()),
		'the Company spec should produce one join segment and one regular segment')
end

function suite:test_buildSegments_parkSpec_firstSegmentExact()
	self:assertEquals(
		'tables=Roller_Coasters;where=Coord__lat IS NOT NULL AND Coord__lon IS NOT NULL AND (Park = "Alton Towers" OR Park LIKE "%[[Alton Towers]]%" OR Park LIKE "%[[Alton Towers|%") AND (Status = "under construction" OR Status = "operating" OR Status = "standing but not operating") AND _pageNamespace = 0;fields=_pageName,Status,Opened,Closed,Coord;icon=Coaster Map Pin.png;limit=5000',
		maps.buildSegments(parkSpec())[1],
		'the first Park segment should match exactly'
	)
end

function suite:test_buildSegments_parkSpec_pastLocationsSegmentExact()
	self:assertEquals(
		'tables=Roller_Coaster_Past_Locations;where=PastCoord__lat IS NOT NULL AND PastCoord__lon IS NOT NULL AND (Park = "Alton Towers" OR Park LIKE "%[[Alton Towers]]%" OR Park LIKE "%[[Alton Towers|%") AND _pageNamespace = 0;fields=_pageName,Opened,Closed,PastCoord;icon=Grey-Marker-Icon-2x.png;limit=5000',
		maps.buildSegments(parkSpec())[7],
		'the literal (non-join) Roller_Coaster_Past_Locations segment should match exactly'
	)
end

function suite:test_buildSegments_manufacturerSpec_pastLocationSegmentExact()
	self:assertEquals(
		"tables=Roller_Coaster_Past_Locations,Roller_Coasters;where=PastCoord__lat IS NOT NULL AND PastCoord__lon IS NOT NULL AND (Roller_Coasters.Manufacturer = \"Vekoma\" OR Roller_Coasters.Manufacturer LIKE \"%[[Vekoma]]%\" OR Roller_Coasters.Manufacturer LIKE \"%[[Vekoma|%\" OR Roller_Coasters.Builder = \"Vekoma\" OR Roller_Coasters.Builder LIKE \"%[[Vekoma]]%\" OR Roller_Coasters.Builder LIKE \"%[[Vekoma|%\" OR Roller_Coasters.Designer = \"Vekoma\" OR Roller_Coasters.Designer LIKE \"%[[Vekoma]]%\" OR Roller_Coasters.Designer LIKE \"%[[Vekoma|%\") AND Roller_Coaster_Past_Locations._pageNamespace = 0;fields=Roller_Coasters._pageName,CONCAT('Relocated')=Status,Roller_Coaster_Past_Locations.Opened,Roller_Coaster_Past_Locations.Closed,Roller_Coaster_Past_Locations.PastCoord;icon=Map icon amber.png;limit=5000;join on=Roller_Coasters._pageID=Roller_Coaster_Past_Locations._pageID",
		maps.buildSegments(manufacturerSpec())[10],
		'the first Manufacturer past-location join segment (Roller_Coasters) should match exactly'
	)
end

function suite:test_buildSegments_productSpec_pastLocationSegmentExact()
	self:assertEquals(
		"tables=Roller_Coaster_Past_Locations,Roller_Coasters;where=PastCoord__lat IS NOT NULL AND PastCoord__lon IS NOT NULL AND (Roller_Coasters.Product = \"SLC\" OR Roller_Coasters.Product LIKE \"%[[SLC]]%\" OR Roller_Coasters.Product LIKE \"%[[SLC|%\") AND Roller_Coaster_Past_Locations._pageNamespace = 0;fields=Roller_Coasters._pageName,CONCAT('Relocated')=Status,Roller_Coaster_Past_Locations.Opened,Roller_Coaster_Past_Locations.Closed,Roller_Coaster_Past_Locations.PastCoord;icon=Map icon red.png;limit=5000;join on=Roller_Coasters._pageID=Roller_Coaster_Past_Locations._pageID",
		maps.buildSegments(productSpec())[7],
		'the first Product past-location join segment (Roller_Coasters) should match exactly'
	)
end

function suite:test_buildSegments_countrySpec_amusementParksSegmentExact()
	self:assertEquals(
		'tables=Amusement_Parks;where=Coordinates__lat IS NOT NULL AND Coordinates__lon IS NOT NULL AND (Country = "USA" OR Country LIKE "%[[USA]]%" OR Country LIKE "%[[USA|%") AND (Status = "operating") AND _pageNamespace = 0;fields=_pageName,Status,Opened,Closed,Coordinates;icon=Park Map Icon.png;limit=5000',
		maps.buildSegments(countrySpec())[4],
		'the Amusement_Parks segment of the country-only spec should match exactly'
	)
end

function suite:test_buildSegments_countrySpec_withState_amusementParksSegmentExact()
	self:assertEquals(
		'tables=Amusement_Parks;where=Coordinates__lat IS NOT NULL AND Coordinates__lon IS NOT NULL AND (Country = "USA" OR Country LIKE "%[[USA]]%" OR Country LIKE "%[[USA|%") AND (State = "California" OR State LIKE "%[[California]]%" OR State LIKE "%[[California|%") AND (Status = "operating") AND _pageNamespace = 0;fields=_pageName,Status,Opened,Closed,Coordinates;icon=Park Map Icon.png;limit=5000',
		maps.buildSegments(countrySpec('California'))[4],
		'adding a state should AND a second match entry onto the country one'
	)
end

function suite:test_buildSegments_companySpec_joinSegmentExact()
	self:assertEquals(
		'tables=Amusement_Parks,History;where=Amusement_Parks.Coordinates__lat IS NOT NULL AND Amusement_Parks.Coordinates__lon IS NOT NULL AND (History.Type = "owner" OR History.Type LIKE "%[[owner]]%" OR History.Type LIKE "%[[owner|%" OR History.Type = "operator" OR History.Type LIKE "%[[operator]]%" OR History.Type LIKE "%[[operator|%") AND (History.Position = "1" OR History.Position LIKE "%[[1]]%" OR History.Position LIKE "%[[1|%") AND (Amusement_Parks.Status = "operating") AND Amusement_Parks._pageNamespace = 0;fields=Amusement_Parks._pageName,Amusement_Parks.Status,Amusement_Parks.Opened,Amusement_Parks.Closed,Amusement_Parks.Coordinates;icon=Map icon green.png;limit=5000;join on=Amusement_Parks._pageID=History._pageID',
		maps.buildSegments(companySpec())[1],
		'the Company spec join segment should match exactly'
	)
end

function suite:test_buildSegments_companySpec_regularSegmentUsesSpecMatch()
	self:assertEquals(
		'tables=Roller_Coasters;where=Coord__lat IS NOT NULL AND Coord__lon IS NOT NULL AND (Owner = "Six Flags" OR Owner LIKE "%[[Six Flags]]%" OR Owner LIKE "%[[Six Flags|%" OR Operator = "Six Flags" OR Operator LIKE "%[[Six Flags]]%" OR Operator LIKE "%[[Six Flags|%") AND (Status = "operating") AND _pageNamespace = 0;fields=_pageName,Status,Opened,Closed,Coord;icon=Map icon green.png;limit=5000',
		maps.buildSegments(companySpec())[2],
		'the Company spec non-join segment should fall back to spec.match as usual'
	)
end

-- ---------------------------------------------------------------------------
-- 9. render / renderSegments — parser function call structure (frame mocked)
-- ---------------------------------------------------------------------------

local function makeMockFrameWithError()
	local frame = {}
	function frame:callParserFunction(name, args)
		return '<div class="error">Cargo query failed</div>'
	end
	return frame
end

-- renderSegments

function suite:test_renderSegments_callsCompoundQuery()
	local frame, calls = makeMockFrame()
	maps.renderSegments(frame, maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	}))
	self:assertEquals(1, #calls, 'renderSegments should call exactly one parser function')
	self:assertEquals('#cargo_compound_query', calls[1].name, 'the call should be #cargo_compound_query')
end

function suite:test_renderSegments_passesFixedLeafletDisplayArgs()
	local frame, calls = makeMockFrame()
	maps.renderSegments(frame, maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	}))
	local args = calls[1].args
	self:assertEquals('leaflet', args.format, "format should always be 'leaflet'")
	self:assertEquals('no', args.cluster, "cluster should always be 'no'")
	self:assertEquals('100%', args.width, "width should always be '100%'")
	self:assertEquals('250', args.height, "height should always be '250'")
	self:assertEquals('', args.default, "default should always be an empty string")
end

function suite:test_renderSegments_passesSegmentsAsPositionalArgs()
	local frame, calls = makeMockFrame()
	maps.renderSegments(frame, maps.buildSegments(parkSpec()))
	self:assertEquals(7, #calls[1].args,
		'renderSegments should pass 7 positional segment args for the park spec')
end

function suite:test_renderSegments_returnsResultOnSuccess()
	local frame, calls = makeMockFrame()
	local result = maps.renderSegments(frame, maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	}))
	self:assertEquals('RESULT_OF_#cargo_compound_query', result,
		'renderSegments should return the cargo result when no error is present')
end

function suite:test_renderSegments_returnsEmptyStringOnError()
	local frame = makeMockFrameWithError()
	local result = maps.renderSegments(frame, maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	}))
	self:assertEquals('', result,
		'renderSegments should return empty string when cargo returns an error div')
end

function suite:test_renderSegments_acceptsPreBuiltSegments()
	-- The key use case: caller builds segments from two specs and merges them
	local s1 = maps.buildSegments({
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	local s2 = maps.buildSegments({
		match = { { columns = { 'Operator' }, values = { 'Y' } } },
		layers = { { tables = { { name = 'Rides', icon = 'Y.png' } } } },
	})
	local combined = {}
	for _, s in ipairs(s1) do table.insert(combined, s) end
	for _, s in ipairs(s2) do table.insert(combined, s) end
	local frame, calls = makeMockFrame()
	maps.renderSegments(frame, combined)
	self:assertEquals(2, #calls[1].args,
		'renderSegments should pass all combined segments as positional args')
end

-- render (delegates to renderSegments)

function suite:test_render_callsCompoundQuery()
	local frame, calls = makeMockFrame()
	maps.render(frame, {
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	self:assertEquals(1, #calls, 'render should call exactly one parser function')
	self:assertEquals('#cargo_compound_query', calls[1].name, 'the call should be #cargo_compound_query')
end

function suite:test_render_passesFixedLeafletDisplayArgs()
	local frame, calls = makeMockFrame()
	maps.render(frame, {
		match = { { columns = { 'Park' }, values = { 'X' } } },
		layers = { { tables = { { name = 'Roller_Coasters', icon = 'X.png' } } } },
	})
	local args = calls[1].args
	self:assertEquals('leaflet', args.format, "format should always be 'leaflet'")
	self:assertEquals('no', args.cluster, "cluster should always be 'no'")
	self:assertEquals('100%', args.width, "width should always be '100%'")
	self:assertEquals('250', args.height, "height should always be '250'")
	self:assertEquals('', args.default, "default should always be an empty string")
end

function suite:test_render_passesSegmentsAsPositionalArgs()
	local frame, calls = makeMockFrame()
	maps.render(frame, parkSpec())
	self:assertEquals(7, #calls[1].args,
		'the Park spec should produce 7 positional segment args to #cargo_compound_query')
end

function suite:test_render_producesIdenticalSegmentsToRenderSegments()
	local frame1, calls1 = makeMockFrame()
	local frame2, calls2 = makeMockFrame()
	maps.render(frame1, parkSpec())
	maps.renderSegments(frame2, maps.buildSegments(parkSpec()))
	self:assertEquals(#calls1[1].args, #calls2[1].args,
		'render and renderSegments(buildSegments()) should produce the same number of segments')
	self:assertEquals(calls1[1].args[1], calls2[1].args[1],
		'the first segment should be identical whether called via render or renderSegments')
end

return suite
