--[[
	Module:Continents

	Which continent a country is in. Data only -- no queries, no rendering.

	The wiki has needed this in several places and had it in none: the six
	regional ranking pages each carried their own inline country list inside
	Module:RecordsTable's if/elseif chain, 201 lines of `Country = "..."` that
	nothing else could read. Continent pages, country pages, the attraction
	browser and any future regional surface all want the same answer.

	A CONTINENT IS NOT A COLUMN. No attraction table has one, so asking for a
	continent means asking for its set of Country values:

		local Continents = require('Module:Continents')
		local scope = Scope.new{
			country = Continents.countriesIn('europe'),
			label   = Continents.get('europe').label,
		}

	The label matters -- without it Scope recites all fifty-one names.

	SEVEN COUNTRIES ARE IN TWO CONTINENTS. Armenia, Azerbaijan, Cyprus,
	Georgia, Kazakhstan, Russia and Turkey are listed under both Europe and
	Asia, which is how Module:RecordsTable had them.

	That overlap is right for one kind of question and wrong for the other:

	  * A RANKING may double-count. "The tallest roller coaster in Europe" can
	    reasonably include Sochi, and the same ride can also be the tallest in
	    Asia. countriesIn() returns the overlapping list, so rankings are
	    unchanged.
	  * A COUNT may not. If the continents are meant to partition the world --
	    "how many coasters per continent" -- a country in two of them is
	    counted twice and the parts no longer sum to the whole. For that,
	    countriesIn( key, { primaryOnly = true } ) drops the countries whose
	    primary continent is elsewhere.

	(verify) The primary assignments below are a judgement call and nothing on
	the wiki depended on one until now, because nothing counted by continent.
	They are contestable and easy to change; only primaryOnly callers see them.

	Values are the Country strings as the infoboxes enter them -- 'USA', 'UK',
	'Czech Republic' -- which is Values.country in Module:Infobox/values, not
	the formal names. RecordsTable used formal names (Czechia, Timor-Leste) no
	infobox enters, so until Sept 2026 Czech and Andorran rides were in no
	continent. A country absent from every list is simply never reached by a
	regional surface; the worldwide one still holds it.
]]

require('strict')

local checkType = require('libraryUtil').checkType

local Continents = {}

--- The six, in the order a switcher should offer them.
local CONTINENTS = {
	{
		key = 'africa',
		label = 'Africa',
		countries = {
			'Algeria', 'Angola', 'Benin', 'Botswana', 'Burkina Faso', 'Burundi', 'Cameroon',
			'Cape Verde', 'Central African Republic', 'Chad', 'Comoros',
			'Democratic Republic of the Congo', 'Djibouti', 'Egypt', 'Equatorial Guinea',
			'Eritrea', 'Eswatini', 'Ethiopia', 'Gabon', 'Gambia', 'Ghana', 'Guinea',
			'Guinea-Bissau', 'Ivory Coast', 'Kenya', 'Lesotho', 'Liberia', 'Libya',
			'Madagascar', 'Malawi', 'Mali', 'Mauritania', 'Mauritius', 'Morocco', 'Mozambique',
			'Namibia', 'Niger', 'Nigeria', 'Republic of the Congo', 'Rwanda',
			'São Tomé and Príncipe', 'Senegal', 'Seychelles', 'Sierra Leone', 'Somalia',
			'South Africa', 'South Sudan', 'Sudan', 'Tanzania', 'Togo', 'Tunisia', 'Uganda',
			'Zambia', 'Zimbabwe',
		},
	},
	{
		key = 'asia',
		label = 'Asia',
		countries = {
			'Afghanistan', 'Armenia', 'Azerbaijan', 'Bahrain', 'Bangladesh', 'Bhutan',
			'Brunei', 'Cambodia', 'China', 'Cyprus', 'East Timor', 'Georgia', 'India',
			'Indonesia', 'Iran',
			'Iraq', 'Israel', 'Japan', 'Jordan', 'Kazakhstan', 'Kuwait', 'Kyrgyzstan', 'Laos',
			'Lebanon', 'Malaysia', 'Maldives', 'Mongolia', 'Myanmar', 'Nepal', 'North Korea',
			'Oman', 'Pakistan', 'Palestine', 'Philippines', 'Qatar', 'Russia', 'Saudi Arabia',
			'Singapore', 'South Korea', 'Sri Lanka', 'Syria', 'Taiwan', 'Tajikistan',
			'Thailand', 'Turkey', 'Turkmenistan', 'UAE', 'Uzbekistan',
			'Vietnam', 'Yemen',
		},
	},
	{
		key = 'europe',
		label = 'Europe',
		countries = {
			'Albania', 'Andorra', 'Armenia', 'Austria', 'Azerbaijan', 'Belarus', 'Belgium',
			'Bosnia and Herzegovina', 'Bulgaria', 'Croatia', 'Cyprus', 'Czech Republic',
			'Denmark',
			'Estonia', 'Finland', 'France', 'Georgia', 'Germany', 'Greece', 'Hungary', 'Iceland',
			'Ireland', 'Italy', 'Kazakhstan', 'Kosovo', 'Latvia', 'Liechtenstein', 'Lithuania',
			'Luxembourg', 'Malta', 'Moldova', 'Monaco', 'Montenegro', 'Netherlands',
			'North Macedonia', 'Norway', 'Poland', 'Portugal', 'Romania', 'Russia',
			'San Marino', 'Serbia', 'Slovakia', 'Slovenia', 'Spain', 'Sweden', 'Switzerland',
			'Turkey', 'UK', 'Ukraine', 'Vatican City',
		},
	},
	{
		key = 'north-america',
		label = 'North America',
		countries = {
			'Antigua and Barbuda', 'Bahamas', 'Barbados', 'Belize', 'Canada', 'Costa Rica',
			'Cuba', 'Dominica', 'Dominican Republic', 'El Salvador', 'Grenada', 'Guatemala',
			'Haiti', 'Honduras', 'Jamaica', 'Mexico', 'Nicaragua', 'Panama',
			'Saint Kitts and Nevis', 'Saint Lucia', 'Saint Vincent and the Grenadines',
			'Trinidad and Tobago', 'USA',
		},
	},
	{
		key = 'oceania',
		label = 'Oceania',
		countries = {
			'Australia', 'Federated States of Micronesia', 'Fiji', 'Kiribati',
			'Marshall Islands', 'Nauru', 'New Zealand', 'Palau', 'Papua New Guinea', 'Samoa',
			'Solomon Islands', 'Tonga', 'Tuvalu', 'Vanuatu',
		},
	},
	{
		key = 'south-america',
		label = 'South America',
		countries = {
			'Argentina', 'Bolivia', 'Brazil', 'Chile', 'Colombia', 'Ecuador', 'Guyana',
			'Paraguay', 'Peru', 'Suriname', 'Uruguay', 'Venezuela',
		},
	},
}

--- For the seven countries in two continents, the one that gets them when a
--- caller needs the six to partition rather than overlap. See the header.
local PRIMARY = {
	['Armenia'] = 'asia',
	['Azerbaijan'] = 'asia',
	['Cyprus'] = 'europe',
	['Georgia'] = 'asia',
	['Kazakhstan'] = 'asia',
	['Russia'] = 'europe',
	['Turkey'] = 'asia',
}

--------------------------------------------------------------------------------
-- Lookups
--------------------------------------------------------------------------------

local BY_KEY, OF_COUNTRY = {}, {}
for _, continent in ipairs( CONTINENTS ) do
	BY_KEY[ continent.key ] = continent
	for _, country in ipairs( continent.countries ) do
		OF_COUNTRY[ country ] = OF_COUNTRY[ country ] or {}
		table.insert( OF_COUNTRY[ country ], continent.key )
	end
end

--- Every continent, in switcher order.
--- @return table[]  `{ key, label, countries }`
function Continents.all()
	return CONTINENTS
end

--- One continent, or nil for an unknown key.
--- @param key string
--- @return table|nil
function Continents.get( key )
	checkType( 'Module:Continents.get', 1, key, 'string' )
	return BY_KEY[ key ]
end

--- The Country values a continent covers.
---
--- @param key string
--- @param opts table|nil  `primaryOnly = true` drops countries whose primary
---		   continent is a different one, so the six lists partition the world
---		   instead of overlapping. Counts need this; rankings do not.
--- @return table[]|nil  nil for an unknown key, so a caller can tell "no such
---		   continent" from "a continent with nothing in it".
function Continents.countriesIn( key, opts )
	checkType( 'Module:Continents.countriesIn', 1, key, 'string' )
	checkType( 'Module:Continents.countriesIn', 2, opts, 'table', true )

	local continent = BY_KEY[ key ]
	if not continent then return nil end
	if not ( opts and opts.primaryOnly ) then return continent.countries end

	local out = {}
	for _, country in ipairs( continent.countries ) do
		local primary = PRIMARY[ country ]
		if primary == nil or primary == key then table.insert( out, country ) end
	end
	return out
end

--- Which continents a country is in.
---
--- Returns a list because seven countries are in two. A caller that can only
--- use one wants primaryOf().
---
--- @param country string
--- @return table[]  empty when the country is in no list, which is not an error
function Continents.of( country )
	checkType( 'Module:Continents.of', 1, country, 'string' )
	return OF_COUNTRY[ country ] or {}
end

--- The single continent a country counts towards.
--- @param country string
--- @return string|nil  continent key, or nil when the country is in no list
function Continents.primaryOf( country )
	checkType( 'Module:Continents.primaryOf', 1, country, 'string' )
	local keys = OF_COUNTRY[ country ]
	if not keys or #keys == 0 then return nil end
	if #keys == 1 then return keys[ 1 ] end
	return PRIMARY[ country ] or keys[ 1 ]
end

--- True when a country sits in more than one continent.
--- @param country string
--- @return boolean
function Continents.isTranscontinental( country )
	checkType( 'Module:Continents.isTranscontinental', 1, country, 'string' )
	return #( OF_COUNTRY[ country ] or {} ) > 1
end

Continents.CONTINENTS = CONTINENTS

return Continents
