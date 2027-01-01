-- Real Cargo answers from 20 December 2026, through the MediaWiki MCP server's
-- cargo-query, keyed `table|field`. Countries and manufacturers hold each
-- table's largest rows only. 'Elsewhere 1' to 'Elsewhere 20' stand for the other
-- countries, so the totals are right but the number of countries is not.
local function rows(t)
	local out = {}
	for i = 1, #t, 2 do
		if t[i] == 'Elsewhere' then
			local n = t[i + 1]
			for j = 1, 20 do
				local part = math.floor(n / 20) + (j <= n % 20 and 1 or 0)
				table.insert(out, { Value = 'Elsewhere ' .. j, N = tostring(part) })
			end
		else
			table.insert(out, { Value = t[i], N = tostring(t[i + 1]) })
		end
	end
	return out
end
local function decades(t)
	local out = {}
	for i = 1, #t, 2 do table.insert(out, { Period = tostring(t[i]), N = tostring(t[i + 1]) }) end
	return out
end
-- Per quarter from Q3 2009.
local created = {}
for namespace, counts in pairs({
	['0'] = { 2, 0, 29, 118, 205, 49, 44, 84, 72, 96, 138, 101, 103, 105, 103, 10, 71, 87, 44, 80, 126, 78, 77, 64, 35, 14, 18, 34, 38, 73, 92, 26, 26, 25, 152, 586, 792, 841, 655, 196, 473, 236, 454, 1120, 631, 1200, 1613, 476, 695, 486, 383, 346, 286, 110, 100, 132, 446, 432, 532, 616, 717, 1291, 959, 899, 785, 638, 604, 1628, 2193, 2424 },
	['6'] = { 1, 0, 0, 0, 34, 21, 15, 19, 19, 28, 63, 103, 46, 80, 56, 6, 282, 260, 86, 263, 238, 75, 30, 43, 64, 28, 20, 76, 80, 86, 161, 69, 114, 70, 462, 426, 243, 118, 102, 197, 293, 138, 262, 993, 905, 1020, 1031, 1241, 781, 772, 554, 497, 721, 573, 127, 273, 471, 448, 718, 592, 557, 949, 1062, 663, 1437, 1114, 691, 1332, 7390, 5407 },
}) do
	for i, n in ipairs(counts) do
		local key = 2009 * 4 + 1 + i
		if n > 0 then
			table.insert(created, { Year = tostring(math.floor(key / 4)), Quarter = tostring(key % 4 + 1),
				Namespace = namespace, N = tostring(n) })
		end
	end
end

return {
	['_pageData|YEAR(_creationDate)'] = created,
	['Roller_Coasters|Status'] = rows{ 'cancelled', 7, 'defunct', 1203, 'in storage', 22, 'operating', 2936,
		'planned', 5, 'standing but not operating', 138, 'under construction', 90, 'under refurbishment', 12, 'unknown', 62 },
	['Rides|Status'] = rows{ '', 1, 'defunct', 3368, 'in storage', 211, 'operating', 10290, 'planned', 3,
		'standing but not operating', 261, 'under construction', 77, 'under refurbishment', 23, 'unknown', 128 },
	['Water_Slides|Status'] = rows{ 'cancelled', 2, 'defunct', 413, 'operating', 3078, 'planned', 1,
		'standing but not operating', 67, 'under construction', 19, 'under refurbishment', 1, 'unknown', 6 },
	['Amusement_Parks|Status'] = rows{ 'cancelled', 5, 'defunct', 531, 'operating', 1835, 'planned', 6,
		'standing but not operating', 54, 'under construction', 18, 'under refurbishment', 4, 'unknown', 1 },
	['Roller_Coaster_Products|Status'] = rows{ '', 272 },
	['Ride_Products|Status'] = rows{ '', 792 },
	['Water_Slide_Products|Status'] = rows{ '', 130 },
	['Manufacturers|Status'] = rows{ '', 274 },

	['Roller_Coasters|FLOOR(YEAR(Opened_Earliest)/10)*10'] = decades{ 1840, 2, 1880, 5, 1890, 14, 1900, 65, 1910, 45,
		1920, 88, 1930, 51, 1940, 19, 1950, 62, 1960, 72, 1970, 174, 1980, 285, 1990, 547, 2000, 790, 2010, 1045, 2020, 698 },
	['Rides|FLOOR(YEAR(Opened_Earliest)/10)*10'] = decades{ 1780, 1, 1880, 1, 1890, 7, 1900, 38, 1910, 23, 1920, 91,
		1930, 77, 1940, 72, 1950, 166, 1960, 377, 1970, 773, 1980, 1088, 1990, 1948, 2000, 2564, 2010, 3227, 2020, 1823 },
	['Water_Slides|FLOOR(YEAR(Opened_Earliest)/10)*10'] = decades{ 1930, 4, 1940, 1, 1970, 9, 1980, 196, 1990, 286,
		2000, 444, 2010, 1307, 2020, 788 },

	['Roller_Coasters|Country'] = rows{ 'USA', 1513, 'UK', 443, 'China', 310, 'France', 294, 'Germany', 276, 'Japan', 231,
		'Italy', 99, 'Canada', 85, 'Netherlands', 83, 'Denmark', 64, 'Spain', 63, 'Belgium', 60, 'Australia', 59,
		'Elsewhere', 893 },
	['Rides|Country'] = rows{ 'USA', 4720, 'UK', 3571, 'Germany', 906, 'France', 617, 'Japan', 513, 'Netherlands', 385,
		'Canada', 233, 'Ireland', 224, 'China', 220, 'Finland', 212, 'Belgium', 206, 'Spain', 204, 'Sweden', 181,
		'Italy', 157, 'Australia', 146, 'Elsewhere', 1865 },
	['Water_Slides|Country'] = rows{ 'USA', 815, 'UK', 623, 'Germany', 343, 'Australia', 139, 'Turkey', 120, 'Russia', 114,
		'Netherlands', 92, 'France', 77, 'Poland', 76, 'Belgium', 70, 'Spain', 59, 'Canada', 58, 'China', 46, 'Japan', 22,
		'Elsewhere', 933 },
	['Amusement_Parks|Country'] = rows{ 'USA', 748, 'UK', 501, 'Germany', 145, 'China', 108, 'Japan', 100, 'France', 90,
		'Australia', 61, 'Netherlands', 45, 'Italy', 39, 'Turkey', 38, 'Canada', 35, 'Spain', 33, 'Belgium', 29,
		'Russia', 28, 'ship', 22 },

	['Roller_Coasters|Manufacturer'] = rows{ '', 520, '[[Vekoma]]', 375, '[[SBF Visa Group]]', 256, '[[Zamperla]]', 225,
		'[[Intamin]]', 190, '[[Mack Rides]]', 182, '[[Zierer]]', 170, '[[Pinfari]]', 154, '[[Bolliger & Mabillard]]', 136,
		'[[Wiegand]]', 131, '[[Gerstlauer]]', 122, '[[Schwarzkopf]]', 115, '[[Arrow Dynamics]]', 55,
		'[[Arrow Dynamics|Arrow Development]]', 43 },
	['Rides|Manufacturer'] = rows{ '[[Zamperla]]', 1686, '', 1601, '[[SBF Visa Group]]', 526, '[[Chance Rides]]', 468,
		'[[HUSS Park Attractions|HUSS]]', 429, '[[Intamin]]', 383, '[[Zierer]]', 364, '[[Mack Rides]]', 351,
		'[[Metallbau Emmeln]]', 217, '[[Technical Park]]', 198, '[[KMG]]', 190, '[[Arrow Dynamics|Arrow Development]]', 129,
		'[[Schwarzkopf]]', 103 },
	['Water_Slides|Manufacturer'] = rows{ '', 968, '[[ProSlide]]', 570, '[[WhiteWater West]]', 538,
		'[[Polin Waterparks]]', 357, '[[Klarer Freizeitanlagen]]', 203, '[[Wiegand]]', 163, '[[Aquarena]]', 154 },

	['Roller_Coasters|Category1'] = rows{ 'Kiddie', 891, 'Spinning', 295, 'Launched', 241, 'Wild Mouse', 172,
		'Inverted', 147, 'Shuttle', 145, 'Bobsled', 90, 'Suspended', 74, 'Enclosed', 66, 'Indoor', 59 },
	['Roller_Coasters|Category2'] = rows{ 'Wild Mouse', 101, 'Kiddie', 87, 'Indoor', 53, 'Shuttle', 42, 'Launched', 33,
		'Enclosed', 29, 'Spinning', 25 },
	['Roller_Coasters|Category3'] = rows{ 'Shuttle', 22, 'Kiddie', 20, 'Indoor', 20, 'Enclosed', 6, 'Launched', 4,
		'Spinning', 4, 'Wild Mouse', 2 },
	['Roller_Coasters|Category4'] = rows{ 'Indoor', 5, 'Dark ride', 3, 'Shuttle', 1, 'Spinning', 1, 'Wild Mouse', 1 },
	['Rides|Category1'] = rows{ 'Dodgems', 517, 'Track Ride', 499, 'Carousel', 467, 'Ferris Wheel', 457, 'Scrambler', 375,
		'Tracked Dark Ride', 366, 'Frisbee', 355, 'Junior Drop Tower', 340, 'Pirate Ship', 329 },
	['Water_Slides|Category1'] = rows{ 'Racer', 303, 'Bowl', 216, 'Water Play Structure', 205, 'Kiddie Slide', 200,
		'Funnel', 176, 'Speed Slide', 157, 'Trapdoor', 133, 'Water Coaster', 123, 'Wall', 91 },
	['Water_Slides|Category2'] = rows{ 'Racer', 41, 'Looping', 37, 'Funnel', 27, 'Wall', 24, 'Speed Slide', 17,
		'Bowl', 15, 'Kiddie Slide', 13, 'Trapdoor', 7 },
	['Roller_Coasters|Class'] = rows{ 'roller', 4047, 'powered', 281, 'alpine', 147 },
	['Water_Slides,Water_Slides__Class|Water_Slides__Class._value'] = rows{ 'Body', 2281, 'Tube', 1120, 'Mat', 167,
		'Sled', 10, 'Multi', 2 },
	['Manufacturers|_pageName'] = { { Page = 'ProSlide', Name = 'ProSlide Technology', Country = 'Canada' } },
}
