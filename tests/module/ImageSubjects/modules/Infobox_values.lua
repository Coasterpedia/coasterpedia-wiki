-- Module:Infobox/values (vendored copy for the offline harness).
--[[
    Module:Infobox/values — shared vocabulary for the infobox family.

    Both halves of what used to be Module:TemplateData/values and
    Module:Infobox/vocabulary: TemplateData suggestedvalues lists, and value →
    wikilink display maps. Centralised so the lists are not copied into every
    module, and so the coaster, multitrack and product infoboxes cannot drift.

    Cargo always stores the raw value; the link maps are display only.
]]

require('strict')

local Values = {}


Values.country = {
    'Afghanistan','Albania','Algeria','Andorra','Angola',
    'Antigua and Barbuda','Argentina','Armenia','Australia','Austria',
    'Azerbaijan','Bahamas','Bahrain','Bangladesh','Barbados','Belarus',
    'Belgium','Belize','Benin','Bhutan','Bolivia',
    'Bosnia and Herzegovina','Botswana','Brazil','Brunei','Bulgaria',
    'Burkina Faso','Burundi','Cambodia','Cameroon','Canada',
    'Cape Verde','Central African Republic','Chad','Chile','China',
    'Colombia','Comoros','Congo','Congo (Democratic Republic)',
    'Costa Rica','Croatia','Cuba','Cyprus','Czech Republic',
    'Denmark','Djibouti','Dominica','Dominican Republic','East Timor',
    'Ecuador','Egypt','El Salvador','Equatorial Guinea','Eritrea',
    'Estonia','Eswatini','Ethiopia','Fiji','Finland','France',
    'Gabon','Gambia','Georgia','Germany','Ghana','Greece',
    'Grenada','Guatemala','Guinea','Guinea-Bissau','Guyana','Haiti',
    'Honduras','Hungary','Iceland','India','Indonesia','Iran','Iraq',
    'Ireland','Israel','Italy','Ivory Coast','Jamaica','Japan',
    'Jordan','Kazakhstan','Kenya','Kiribati','Kosovo','Kuwait',
    'Kyrgyzstan','Laos','Latvia','Lebanon','Lesotho','Liberia',
    'Libya','Liechtenstein','Lithuania','Luxembourg','Madagascar',
    'Malawi','Malaysia','Maldives','Mali','Malta','Marshall Islands',
    'Mauritania','Mauritius','Mexico','Micronesia','Moldova','Monaco',
    'Mongolia','Montenegro','Morocco','Mozambique','Myanmar (Burma)',
    'Namibia','Nauru','Nepal','Netherlands','New Zealand','Nicaragua',
    'Niger','Nigeria','North Korea','North Macedonia','Norway','Oman',
    'Pakistan','Palau','Panama','Papua New Guinea','Paraguay','Peru',
    'Philippines','Poland','Portugal','Qatar','Romania','Russia',
    'Rwanda','Samoa','San Marino','Sao Tome and Principe','Saudi Arabia',
    'Senegal','Serbia','Seychelles','Sierra Leone','Singapore',
    'Slovakia','Slovenia','Solomon Islands','Somalia','South Africa',
    'South Korea','South Sudan','Spain','Sri Lanka',
    'St Kitts and Nevis','St Lucia','St Vincent','Sudan','Suriname',
    'Sweden','Switzerland','Syria','Tajikistan','Tanzania','Thailand',
    'Togo','Tonga','Trinidad and Tobago','Tunisia','Turkey',
    'Turkmenistan','Tuvalu','Uganda','Ukraine','UAE','UK','USA',
    'Uruguay','Uzbekistan','Vanuatu','Vatican City','Venezuela',
    'Vietnam','Yemen','Zambia','Zimbabwe','ship',
}

Values.state = {
    'Alabama','Alaska','Arizona','Arkansas','California','Colorado',
    'Connecticut','Delaware','Florida','Georgia','Hawaii','Idaho',
    'Illinois','Indiana','Iowa','Kansas','Kentucky','Louisiana',
    'Maine','Maryland','Massachusetts','Michigan','Minnesota',
    'Mississippi','Missouri','Montana','Nebraska','Nevada',
    'New Hampshire','New Jersey','New Mexico','New York',
    'North Carolina','North Dakota','Ohio','Oklahoma','Oregon',
    'Pennsylvania','Rhode Island','South Carolina','South Dakota',
    'Tennessee','Texas','Utah','Vermont','Virginia','Washington',
    'West Virginia','Wisconsin','Wyoming',
}

Values.units = { 'metric', 'imperial' }
Values.yesno = { 'yes', 'no' }


-- A value absent from this map displays as typed: renderItem falls back to the
-- raw param when `value` resolves to nil. (Module:Infobox/coaster claims absent
-- values are suppressed; they are not.)
Values.layoutLinks = {
    ['Accelerator']              = '[[Accelerator (layout)|Accelerator]]',
    ['Boomerang']                = '[[Boomerang (layout)|Boomerang]]',
    ['Cyclone']                  = '[[Cyclone (layout)|Cyclone]]',
    ['Double Figure-8']          = '[[Double Figure Eight]]',
    ['Double Loop and Corkscrew']= '[[Double Loop and Corkscrew]]',
    ['Double Out and Back']      = '[[Out and back roller coaster|Double Out and Back]]',
    ['Figure-8']                 = '[[Figure-8 roller coaster|Figure-8]]',
    ['L-Shaped Out and Back']    = '[[Out and Back|L-Shaped Out and Back]]',
    ['Looping Zyklon']           = '[[Looping Zyklon]]',
    ['Out and Back']             = '[[Out and Back]]',
    ['Oval']                     = '[[Oval]]',
    ['Single Helix Back']        = '[[Single helix]]',
    ['Single Helix Left']        = '[[Single helix]]',
    ['Single Helix Middle']      = '[[Single helix]]',
    ['Single Helix Right']       = '[[Single helix]]',
    ['Shuttle Loop']             = '[[Shuttle Loop]]',
    ['SkyLoop']                  = '[[SkyLoop]]',
    ['Triangle']                 = '[[Triangle]]',
    ['U-Shuttle']                = '[[U-Shuttle]]',
    ['Wacky Worm']               = '[[Wacky Worm]]',
    ['Zyklon 40']                = '[[Zyklon 40m layout]]',
}


Values.coasterClassLinks = {
    roller  = '[[Roller coaster]]',
    powered = '[[Powered coaster]]',
    alpine  = '[[Alpine coaster]]',
}

--- Every mapped layout, sorted — the dropdown offers the full set.
Values.layoutValues = {}
for name in pairs(Values.layoutLinks) do
    table.insert(Values.layoutValues, name)
end
table.sort(Values.layoutValues)

return Values
