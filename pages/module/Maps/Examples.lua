-- Module:Maps/Examples
-- Live demos for Module:Maps/doc. Each function builds one of the example
-- specs shown there and renders it via Module:Maps, so the doc page can
-- show working output next to the spec code, not just the code on its own.
-- Invoked directly, e.g. {{#invoke:Maps/Examples|park}}.

local maps = require('Module:Maps')

local p = {}

local function base3()
	return { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } }
end

function p.park(frame)
	return maps.render(frame, {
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
			{
				tables = {
					{ name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' },
				},
				statusIn = { 'defunct', 'in storage' },
				icon = 'Grey-Marker-Icon-2x.png',
			},
			{
				tables = { { name = 'Roller_Coaster_Past_Locations' } },
				icon = 'Grey-Marker-Icon-2x.png',
			},
		},
	})
end

function p.manufacturer(frame)
	return maps.render(frame, {
		match = { { columns = { 'Manufacturer', 'Builder', 'Designer' }, values = { 'Vekoma' } } },
		layers = {
			{ tables = base3(), statusIn = { 'operating' }, icon = 'Map icon green.png' },
			{ tables = base3(), statusIn = { 'unknown', 'defunct' }, icon = 'Map icon red.png' },
			{ tables = base3(), statusIn = { 'under construction', 'standing but not operating', 'planned', 'in storage', 'under refurbishment' }, icon = 'Map icon amber.png' },
			{ tables = base3(), icon = 'Map icon amber.png', pastLocation = true },
		},
	})
end

function p.product(frame)
	return maps.render(frame, {
		match = { { columns = { 'Product' }, values = { 'Boomerang (Vekoma product)' } } },
		layers = {
			{ tables = base3(), statusIn = { 'under construction', 'operating', 'standing but not operating' }, icon = 'Map icon green.png' },
			{ tables = base3(), statusIn = { 'defunct', 'in storage' }, icon = 'Map icon red.png' },
			{ tables = base3(), icon = 'Map icon red.png', pastLocation = true },
		},
	})
end

function p.country(frame)
	return maps.render(frame, {
		match = { { columns = { 'Country' }, values = { 'USA' } }, { columns = { 'State' }, values = { 'California' } } },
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
	})
end

return p
