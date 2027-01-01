-- Shared render driver. Same call sequence is run against the original and the
-- refactored Typed module; identical output = 2A is neutral.
-- Deliberately exercises: header with derived subtitle, image WITH caption
-- (separate table.insert side channel), coord (setCoordIndicator side channel),
-- and a multi-leaf section (length/speed/status/date/item/bool) plus categories.

local M = {}

function M.build( Typed )
	local box = Typed:new( {
		cargo = { table = 'Roller_Coasters' },
		description = 'A roller coaster.',
		frame = { args = {
			name        = 'The Smiler',
			park        = '[[Alton Towers]]',
			location    = 'Staffordshire',
			country     = 'UK',
			image       = 'Smiler.jpg',
			caption     = 'The Smiler in 2013',
			lat         = '52.987',
			long        = '-1.896',
			height      = '30',
			speed       = '85',
			status      = '[[Operating]]',
			opened      = '2013',
			manufacturer= '[[Gerstlauer]]',
			inversions_bool = 'yes',
			category1   = 'Steel',
			category2   = 'Launched',
			units       = 'metric',
		} },
	} )

	box:renderHeader{
		param = 'name', label = 'Name',
		park_param = 'park', location_param = 'location', country_param = 'country',
	}
	box:renderImage{ param = 'image', caption_param = 'caption' }
	box:renderCoord{ lat_param = 'lat', long_param = 'long' }

	box:renderSection{
		title = 'Specifications',
		content = {
			box:renderLength{ param = 'height', label = 'Height' },
			box:renderSpeed{ param = 'speed', label = 'Speed' },
			box:renderStatus{ param = 'status' },
			box:renderDate{ param = 'opened', label = 'Opened' },
			box:renderItem{ param = 'manufacturer', label = 'Manufacturer' },
			box:renderBool{ param = 'inversions_bool', label = 'Has inversions' },
		},
	}
	box:renderSection{
		title = 'Classification',
		content = {
			box:renderCategories{ paramBase = 'category', count = 2, label = 'Type' },
		},
	}
	return box
end

function M.render( Typed )
	return M.build( Typed ):renderInfobox()
end

function M.templatedata( Typed )
	return M.build( Typed ):templatedata()
end

-- Horizontal (Product-shaped) build: header captured and composed by hand into
-- columns, noInsert sections, a narrow map column, storeField + logo. Returns
-- the box plus the two column results. The ONLY divergence between the eager
-- and refactored consumer is how these two are combined at the end — `..`
-- (strings, orig) vs `{ }` (handles, new).
--
-- Horizontal mode has had no production consumer since the old product infobox
-- was retired; this build is the only thing still exercising it.
function M.buildHorizontal( Typed )
	local box = Typed:new( {
		cargo = { table = 'Roller_Coaster_Products' },
		horizontal = true,
		description = 'A product.',
		frame = { args = {
			name         = 'Infinity Coaster',
			image        = 'Infinity.jpg',
			status       = '[[In production]]',
			manufacturer = '[[Gerstlauer]]',
			debut        = '2013',
			logo         = 'GerstlauerLogo.png',
			track        = 'Steel',
			mapdata      = '<coordinates/>',
		} },
	} )

	box:storeField{ param = 'track', cargoField = 'Track_Type' }

	local hdr = box:renderHeader{
		param = 'name', label = 'Name',
		image_param = 'image', status_param = 'status',
	}
	box:renderLogo{ param = 'logo' }

	local detailItems = {
		box:renderItem{ param = 'manufacturer', label = 'Manufacturer' },
		box:renderDate{ param = 'debut', label = 'Debut' },
	}
	local sec = box:renderSection( { title = 'Details', content = detailItems }, true )

	local contentColumn = box:renderColumn{ content = { hdr, sec } }
	local mapColumn     = box:renderColumn{
		content = box:renderMap{ content = box:getParam( 'mapdata' ) },   -- bare handle, as live Product
		narrow  = true,
	}

	return box, contentColumn, mapColumn
end

function M.renderHorizontalConcat( Typed )   -- eager consumer: strings, `..`
	local box, c, m = M.buildHorizontal( Typed )
	return box:renderInfobox( c .. m )
end

function M.renderHorizontalList( Typed )      -- refactored consumer: handles, `{ }`
	local box, c, m = M.buildHorizontal( Typed )
	return box:renderInfobox( { c, m } )
end

-- Edge battery: triggers an error (drives the error section, appended last),
-- inserting + noInsert renderMessage, renderIndicator, renderFooter, a stored
-- video + renderVideoSection, a collapsible section, and renderRestrictions
-- (composite). Exercises every side channel and dual-mode path.
function M.buildEdge( Typed )
	local box = Typed:new( {
		cargo = { table = 'Rides' },
		description = 'A ride.',
		frame = { args = {
			name      = 'Test Ride',
			badheight = 'abc',          -- invalid numeric -> error
			x         = 'ex value',
			vid       = 'dQw4w9WgXcQ',
			min_height = '120',
			min_age    = '8',
			units      = 'metric',
		} },
	} )

	box:renderHeader{ param = 'name', label = 'Name' }
	box:renderMessage{ title = 'Heads up', desc = 'A top-level message.' }
	box:renderIndicator{ data = 'NEW', color = 'green' }

	box:renderSection{
		title = 'Specs',
		content = {
			box:renderLength{ param = 'badheight', label = 'Height' },   -- errors
			box:renderMessage( { title = 'Inline note' }, true ),        -- noInsert/composing
		},
	}

	box:renderSection{ title = 'More', collapsible = true, open = false, content = {
		box:renderItem{ param = 'x', label = 'X' },
	} }

	-- section whose content is a single bare handle (not a list) — mirrors the
	-- renderColumn bare-handle path, on the section container.
	box:renderSection{ title = 'Wrapped', content = box:renderColumn{ content = {
		box:renderItem{ param = 'x', label = 'X2' },
	} } }

	box:renderRestrictions{}

	box:renderVideo{ param = 'vid' }
	box:renderVideoSection()

	box:renderFooter{ content = 'Footer text' }

	return box
end

function M.renderEdge( Typed )      return M.buildEdge( Typed ):renderInfobox() end
function M.templatedataEdge( Typed ) return M.buildEdge( Typed ):templatedata() end

-- Coverage fixture: exercises the converted leaves the vertical/horizontal/edge
-- fixtures don't reach standalone -- renderInteger, renderFloat (renderScalar),
-- renderProduct, renderDimensions, renderParkSection, and renderCategories in
-- values mode. Header (the only registrar) leads, so every composing leaf
-- registers after it: natural ordering => full byte-identical parity on all four
-- surfaces (render / cargo store / cargo declare / templatedata).
function M.buildCoverage( Typed )
	local box = Typed:new( {
		cargo = { table = 'Roller_Coasters' },
		description = 'A roller coaster.',
		frame = { args = {
			name       = 'Coverage Test',
			inversions = '3',
			gforce     = '4.5',
			model      = '[[Wing Coaster]]',
			variant    = 'Deluxe',
			length     = '100',
			width      = '50',
			area       = 'Wonderland',
			land       = 'Kids Area',
			units      = 'metric',
		} },
	} )

	box:renderHeader{ param = 'name', label = 'Name' }

	box:renderSection{
		title = 'Coverage',
		content = {
			box:renderInteger{ param = 'inversions', label = 'Inversions' },
			box:renderFloat{ param = 'gforce', label = 'G-force', unit = ' G' },
			box:renderProduct{ product_param = 'model', variant_param = 'variant', label = 'Model' },
			box:renderDimensions{ param1 = 'length', param2 = 'width', label = 'Footprint' },
			box:renderParkSection{ section_param = 'area', subsection_param = 'land', label = 'Location area' },
			box:renderCategories{ values = { 'Wood', 'Hybrid' }, label = 'Materials' },
		},
	}
	return box
end

function M.renderCoverage( Typed )      return M.buildCoverage( Typed ):renderInfobox() end
function M.templatedataCoverage( Typed ) return M.buildCoverage( Typed ):templatedata() end

return M
