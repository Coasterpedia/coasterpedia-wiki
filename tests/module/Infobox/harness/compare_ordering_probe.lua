-- Ad-hoc 2C ordering probe (not a permanent battery). Stresses the case the
-- standing fixtures don't: inserting methods WITH params (renderCoord lat/long,
-- renderImage param+caption) and a store-only method (storeField) all called
-- AFTER a composing leaf. If registration order tracked call time (pre-2C), the
-- leaf's param would sort before these; if it tracks the store walk (2C), call
-- order is preserved. Byte-identical declare/td => 2C ordering is correct.
require( 'tenv' )

local function build( Typed )
  local box = Typed:new( {
    cargo = { table = 'Roller_Coasters' },
    description = 'Probe.',
    frame = { args = {
      name = 'Probe', height = '30', image = 'P.jpg', caption = 'cap',
      lat = '52.9', long = '-1.8', track = 'Steel', units = 'metric',
    } },
  } )
  box:renderHeader{ param = 'name', label = 'Name' }
  -- leaf FIRST
  box:renderSection{ title = 'S', content = { box:renderLength{ param='height', label='Height' } } }
  -- inserting-with-params and store-only AFTER the leaf
  box:renderImage{ param = 'image', caption_param = 'caption' }
  box:renderCoord{ lat_param = 'lat', long_param = 'long' }
  box:storeField{ param = 'track', cargoField = 'Track_Type' }
  return box
end

local function scen( file )
  _G.__HARNESS_NS=0; _G.__CARGO_ROWS={}; _G.__PP_LOG={}
  local T=dofile(file); local html=build(T):renderInfobox()
  _G.__HARNESS_NS=10; _G.__CARGO_ROWS={}; _G.__PP_LOG={}
  T=dofile(file); build(T):renderInfobox(); local declare=table.concat(_G.__PP_LOG,'\n')
  _G.__HARNESS_NS=0; _G.__CARGO_ROWS={}; _G.__PP_LOG={}
  T=dofile(file); local td=build(T):templatedata()
  return { html=html, declare=declare, td=td }
end

local a, b = scen('orig_typed.lua'), scen('new_typed.lua')
local ok = true
for _, n in ipairs({ 'html','declare','td' }) do
  if a[n]==b[n] then print(string.format('PASS  probe %-8s (%d bytes)', n, #a[n]))
  else ok=false; print('FAIL  probe '..n)
    local i=1; while i<=#a[n] and i<=#b[n] and a[n]:sub(i,i)==b[n]:sub(i,i) do i=i+1 end
    print('  @'..i); print('  orig ...'..a[n]:sub(math.max(1,i-40),i+40))
    print('  new  ...'..b[n]:sub(math.max(1,i-40),i+40)) end
end
print(ok and '\n*** PROBE PASS ***' or '\n!!! PROBE FAIL !!!')
os.exit(ok and 0 or 1)
