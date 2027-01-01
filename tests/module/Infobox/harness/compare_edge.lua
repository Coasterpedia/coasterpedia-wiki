-- Edge battery (2C: strict byte-identical on all four surfaces).
--
-- The edge fixture deliberately interleaves registrars AFTER composing leaves:
-- renderVideo, renderRestrictions, renderVideoSection and the inserting methods
-- (renderHeader/renderMessage/renderIndicator/renderFooter) are called around the
-- section leaves. As of 2C EVERY method defers: store-only methods (renderVideo/
-- renderLogo/storeField), the inserting methods (deferred _ibDrain), and
-- renderRestrictions (param registration deferred into a store decl) all register
-- in the STORE WALK in append==call order -- the same order the eager module
-- produced at call time. So the Cargo-declare field order and the TemplateData
-- paramOrder are now byte-identical, not merely a permutation. The 2B permutation
-- tolerance (normDeclare/normTd) has been removed; declare and td are held to the
-- same strict byte compare as render and cargo.
--
-- Requires (all byte-identical):
--   * render html   -- the primary parity risk
--   * cargo store    -- field-sorted; value/set parity
--   * cargo declare  -- exact #cargo_declare field order
--   * templatedata   -- exact paramOrder + params

require( 'tenv' )
local drive = dofile( 'drive.lua' )

local function scen( file )
  local function rows() local r={} for _,x in ipairs(_G.__CARGO_ROWS) do
    local k={} for kk in pairs(x.data) do k[#k+1]=kk end table.sort(k)
    local p={} for _,kk in ipairs(k) do p[#p+1]=kk..'='..tostring(x.data[kk]) end
    r[#r+1]=x.table..' {'..table.concat(p,', ')..'}' end return table.concat(r,'\n') end
  _G.__HARNESS_NS=0; _G.__CARGO_ROWS={}; _G.__PP_LOG={}
  local T=dofile(file); local html=drive.renderEdge(T); local cargo=rows()
  _G.__HARNESS_NS=10; _G.__CARGO_ROWS={}; _G.__PP_LOG={}
  T=dofile(file); drive.renderEdge(T); local declare=table.concat(_G.__PP_LOG,'\n')
  _G.__HARNESS_NS=0; _G.__CARGO_ROWS={}; _G.__PP_LOG={}
  T=dofile(file); local td=drive.templatedataEdge(T)
  return {html=html,cargo=cargo,declare=declare,td=td}
end

local a = scen( 'orig_typed.lua' )
local b = scen( 'new_typed.lua' )
local ok = true

for _, n in ipairs( { 'html', 'cargo', 'declare', 'td' } ) do
  if a[ n ] == b[ n ] then
    print( string.format( 'PASS  edge %-8s (%d bytes, byte-identical)', n, #a[ n ] ) )
  else
    ok = false
    print( 'FAIL  edge ' .. n )
    local i = 1
    while i <= #a[ n ] and i <= #b[ n ] and a[ n ]:sub( i, i ) == b[ n ]:sub( i, i ) do i = i + 1 end
    print( '  diverge @' .. i )
    print( '  orig ...' .. a[ n ]:sub( math.max( 1, i - 30 ), i + 50 ) )
    print( '  new  ...' .. b[ n ]:sub( math.max( 1, i - 30 ), i + 50 ) )
  end
end

print( ok and '\n*** EDGE PARITY PASS (all four surfaces byte-identical) ***'
            or '\n!!! EDGE PARITY FAIL !!!' )
os.exit( ok and 0 or 1 )
