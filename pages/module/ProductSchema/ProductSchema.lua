--[[
    Module:ProductSchema — which Cargo tables hold a class's products, its
    variants and its installations, and which of their columns are list fields.
]]

require('strict')

local Schema      = {}
local cargoUtils  = require('Module:CargoUtils')

Schema.CLASSES = {
    coaster = {
        product    = 'Roller_Coaster_Products',
        variant    = 'Roller_Coaster_Product_Variants',
        attraction = 'Roller_Coasters',
        productIsList = true,
    },
    ride = {
        product    = 'Ride_Products',
        variant    = 'Ride_Product_Variants',
        attraction = 'Rides',
        productIsList = true,
    },
    ['water slide'] = {
        product      = 'Water_Slide_Products',
        variant      = 'Water_Slide_Product_Variants',
        attraction   = 'Water_Slides',
        productIsList = true,
    },
}

local LIST_PRODUCT_TABLES = {}
for _, entry in pairs(Schema.CLASSES) do
    if entry.productIsList then LIST_PRODUCT_TABLES[entry.attraction] = true end
end

--- @param tableName string  an attraction table name.
--- @return boolean  true when its `Product` column is a Cargo list field, so
---         queries against it must use HOLDS. All three are since the 2026-10
---         rebuild (migration/rebuild-2026-10.md A3).
function Schema.productIsList(tableName)
    return LIST_PRODUCT_TABLES[tableName] == true
end

--- @param tableName string  the attraction table the clause will run against.
--- @param titles string[]   product page titles.
--- @param column string|nil defaults to 'Product'; pass a qualified name
---        (`Water_Slides.Product`) when the query joins more than one table.
--- @return string|nil  nil for an empty title list, so callers can skip the query.
function Schema.productMatchClause(tableName, titles, column)
    return cargoUtils.buildWikilinkMatchClause(column or 'Product', titles,
        { list = Schema.productIsList(tableName) })
end

return Schema
