-- Extras this module needs on top of the shared env.lua mock.
require( 'env' )

local MONTHS = { 'January', 'February', 'March', 'April', 'May', 'June',
	'July', 'August', 'September', 'October', 'November', 'December' }

-- Frozen "now", so the current-year branch of dateParts is deterministic.
NOW_YEAR = '2026'

--- Enough of mw.language:formatDate for the formats this module asks for:
--- 'Y' (4-digit year), 'M' (3-letter month), 'j' (day, no leading zero).
--- A nil timestamp means "now", which the module relies on for the current year.
local function formatDate( _, format, timestamp )
	if timestamp == nil then
		if format ~= 'Y' then error( 'harness only mocks a bare Y for "now"' ) end
		return NOW_YEAR
	end
	local y, m, d = timestamp:match( '^(%d%d%d%d)%-(%d%d)%-(%d%d)' )
	if not y then error( 'harness got an unparseable date: ' .. tostring( timestamp ) ) end
	if format == 'Y' then return y end
	if format == 'M' then return MONTHS[ tonumber( m ) ]:sub( 1, 3 ) end
	if format == 'j' then return tostring( tonumber( d ) ) end
	error( 'harness does not mock format ' .. format )
end

mw.language = {
	getContentLanguage = function()
		return { formatDate = formatDate }
	end,
}

-- strict(): the real one only guards globals; a no-op is faithful enough here.
package.preload[ 'strict' ] = function() return function() end end

-- Cargo. Each test installs its own responder on CARGO_RESPONDER; every call is
-- recorded so the tests can assert on the SELECT list and the WHERE clause.
CARGO_CALLS = {}
CARGO_RESPONDER = function() return {} end
mw.ext = {
	cargo = {
		query = function( tables, fields, args )
			CARGO_CALLS[ #CARGO_CALLS + 1 ] = { tables = tables, fields = fields, args = args }
			return CARGO_RESPONDER( tables, fields, args )
		end,
	},
}

package.preload[ 'Module:CargoUtils' ]  = function() return dofile( '../CargoUtils.lua' ) end
package.preload[ 'Module:Scope' ]       = function() return dofile( '../Scope.lua' ) end
package.preload[ 'Module:SchemaState' ] = function() return dofile( '../SchemaState.lua' ) end
package.preload[ 'Module:Travelling' ]  = function() return dofile( '../Travelling.lua' ) end
package.preload[ 'Module:ProductSchema' ] = function() return dofile( '../ProductSchema.lua' ) end
package.preload[ 'Module:FuzzyDate' ]   = function() return dofile( '../FuzzyDate.lua' ) end
package.preload[ 'Module:Milestones' ]  = function() return dofile( '../Milestones.lua' ) end
package.preload[ 'Module:LeadImage' ]   = function() return dofile( '../LeadImage.lua' ) end
package.preload[ 'Module:Arguments' ]   = function()
	return { getArgs = function( frame ) return ( frame and frame.args ) or {} end }
end
-- ImageGallery. leadFilesFor is asked one batch per kind now — attractions and
-- parks are different questions for the lead cascade — so every call is
-- recorded for the tests to assert on.
LEAD_CALLS = {}
package.preload[ 'Module:ImageGallery/data' ] = function()
	return { leadFilesFor = function( titles, opts )
		LEAD_CALLS[ #LEAD_CALLS + 1 ] = { titles = titles, kind = opts and opts.kind }
		return LEAD_FILES or {}
	end }
end

--- Answer a whole card's queries from one fixture table, keyed by source table.
--- Three shapes reach the responder:
---   * `_pageData` — the manual-image lookup, answered from every Image= the
---     fixture carries;
---   * `Amusement_Parks` without `Amusement_Parks.Name` in the SELECT — the
---     park-day suppression lookup, answered from `fixture.parkDates`;
---   * anything else — a card's own query, keyed on the first table it names,
---     which is how the joined "recently created" query resolves too.
function SERVE( fixture )
	CARGO_CALLS = {}
	LEAD_CALLS = {}

	local images = {}
	for key, rows in pairs( fixture ) do
		if key ~= 'parkDates' then
			for _, row in ipairs( rows ) do
				if row.Image and row.Image ~= '' then images[ row.Image ] = true end
			end
		end
	end

	CARGO_RESPONDER = function( tables, fields )
		if tables == '_pageData' then
			local out = {}
			for image in pairs( images ) do
				out[ #out + 1 ] = { PageTitle = image, PageName = 'File:' .. image }
			end
			table.sort( out, function( a, b ) return a.PageTitle < b.PageTitle end )
			return out
		end
		if tables == 'Amusement_Parks'
			and not fields:find( 'Amusement_Parks.Name', 1, true ) then
			return fixture.parkDates or {}
		end
		return fixture[ tables:match( '^[^,]+' ) ] or {}
	end
end
