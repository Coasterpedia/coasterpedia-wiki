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


-- Wikipedia's common name, except UK, USA and UAE. A territory is not a
-- country here: it goes in |location=, under its sovereign state. The US is
-- the exception: its territories and DC are a |state= (Values.state).
Values.country = {
    'Afghanistan','Albania','Algeria','Andorra','Angola',
    'Antigua and Barbuda','Argentina','Armenia','Australia','Austria',
    'Azerbaijan','Bahamas','Bahrain','Bangladesh','Barbados',
    'Belarus','Belgium','Belize','Benin','Bhutan','Bolivia',
    'Bosnia and Herzegovina','Botswana','Brazil','Brunei','Bulgaria',
    'Burkina Faso','Burundi','Cambodia','Cameroon','Canada',
    'Cape Verde','Central African Republic','Chad','Chile','China',
    'Colombia','Comoros','Costa Rica','Croatia','Cuba','Cyprus',
    'Czech Republic','Democratic Republic of the Congo','Denmark',
    'Djibouti','Dominica','Dominican Republic','East Timor','Ecuador',
    'Egypt','El Salvador','Equatorial Guinea','Eritrea','Estonia',
    'Eswatini','Ethiopia','Federated States of Micronesia','Fiji',
    'Finland','France','Gabon','Gambia','Georgia','Germany','Ghana',
    'Greece','Grenada','Guatemala','Guinea','Guinea-Bissau','Guyana',
    'Haiti','Honduras','Hungary','Iceland','India','Indonesia','Iran',
    'Iraq','Ireland','Israel','Italy','Ivory Coast','Jamaica','Japan',
    'Jordan','Kazakhstan','Kenya','Kiribati','Kosovo','Kuwait',
    'Kyrgyzstan','Laos','Latvia','Lebanon','Lesotho','Liberia',
    'Libya','Liechtenstein','Lithuania','Luxembourg','Madagascar',
    'Malawi','Malaysia','Maldives','Mali','Malta','Marshall Islands',
    'Mauritania','Mauritius','Mexico','Moldova','Monaco','Mongolia',
    'Montenegro','Morocco','Mozambique','Myanmar','Namibia','Nauru',
    'Nepal','Netherlands','New Zealand','Nicaragua','Niger','Nigeria',
    'North Korea','North Macedonia','Norway','Oman','Pakistan',
    'Palau','Panama','Papua New Guinea','Paraguay','Peru',
    'Philippines','Poland','Portugal','Qatar','Republic of the Congo',
    'Romania','Russia','Rwanda','Saint Kitts and Nevis','Saint Lucia',
    'Saint Vincent and the Grenadines','Samoa','San Marino',
    'São Tomé and Príncipe','Saudi Arabia','Senegal','Serbia',
    'Seychelles','Sierra Leone','Singapore','Slovakia','Slovenia',
    'Solomon Islands','Somalia','South Africa','South Korea',
    'South Sudan','Spain','Sri Lanka','Sudan','Suriname','Sweden',
    'Switzerland','Syria','Taiwan','Tajikistan','Tanzania','Thailand',
    'Togo','Tonga','Trinidad and Tobago','Tunisia','Turkey',
    'Turkmenistan','Tuvalu','UAE','UK','USA','Uganda','Ukraine',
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
    'Washington, D.C.','American Samoa','Guam','Northern Mariana Islands',
    'Puerto Rico','US Virgin Islands',
}

-- Restraint systems. Closed: every caller sets strictValues, so a value absent
-- here is a rendered error. One definition because it used to be five, and the
-- copies drifted — 'Back' existed only in the coaster module, which made
-- |restraints=Back correct on {{Infobox roller coaster}} and an error on the
-- multitrack, ride and product templates.
Values.restraints = {
    'Lap-bars', 'Shared lap-bars', 'Over-the-shoulder', 'Buzz bars',
    'Vest harness', 'Seatbelt only', 'Back', 'Hip', 'none',
}

-- A coaster's track and its supports, one value each. Mixed covers a mixed
-- track (Topper, Titan) or structure. Matches the coaster products' own values.
Values.material = { 'Steel', 'Wooden', 'Mixed', 'Other' }

Values.units = { 'metric', 'imperial' }
Values.yesno = { 'yes', 'no' }


-- Slide types. Open, not closed: a type nobody has used before is content, not
-- an error, so this only ever feeds suggestedvalues — never strictValues. Shared
-- by the water slide product infobox (|type1..6=) and the water slide infobox
-- (|category1..6=), which offer the same vocabulary and link it the same way.
-- Every member is a page or a redirect into Coasterpedia:Guide to water slides.
Values.waterSlideTypes = {
    'Bowl', 'Drop', 'Funnel', 'Half Pipe', 'Interactive', 'Kiddie Slide',
    'Launched Water Slide', 'Looping', 'Racer', 'Rapids', 'Speed Slide',
    'Sphere', 'Standing', 'Trapdoor', 'Virtual Reality Slide', 'Wall',
    'Water Coaster', 'Water Play Structure', 'Wheel', 'Wide',
}


-- A value absent from this map displays as typed: renderItem falls back to the
-- raw param when `value` resolves to nil. (Module:Infobox/coaster claims absent
-- values are suppressed; they are not.)
Values.layoutLinks = {
    ['Accelerator']              = '[[Accelerator (layout)|Accelerator]]',
    ['Boomerang']                = '[[Boomerang (layout)|Boomerang]]',
    ['Cyclone']                  = '[[Cyclone (layout)|Cyclone]]',
    ['Double Figure Eight']      = '[[Double Figure Eight]]',
    ['Double Helix']             = '[[Double helix]]',
    ['Double Loop and Corkscrew']= '[[Double Loop and Corkscrew]]',
    ['Double Out and Back']      = '[[Out and back roller coaster|Double Out and Back]]',
    ['Figure Eight']             = '[[Figure-8 roller coaster|Figure-8]]',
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
    ['Triple Out and Back']                 = '[[Out and back roller coaster|Triple Out and Back]]',
    ['U-Shuttle']                = '[[U-Shuttle]]',
    ['Wacky Worm']               = '[[Wacky Worm]]',
    ['Zyklon 40m']                = '[[Zyklon 40m layout]]',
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
