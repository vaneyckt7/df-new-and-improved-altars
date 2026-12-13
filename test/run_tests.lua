-- Tests for mod/scripts_modinstalled/improved-altars.lua with DFHack and the game stubbed (the
-- stubs are those of the chairs mod's tests).
--   lua test/run_tests.lua            from the repository's folder
--   lua test/run_tests.lua dump [N]   prints the front and turned tile painted with palette.txt's
--                                     colours as hex AABBGGRR; N: with cloth N (0 = red,
--                                     the default).  The front view with cloth 0 must be
--                                     mod/graphics/images/improved_altars.png (tools/build_mod.py checks)
local here = arg[0]:match('^(.*)/[^/]*$') or '.'
local SCRIPT = here .. '/../mod/scripts_modinstalled/improved-altars.lua'

local failures, count = 0, 0
local function check(name, cond, detail)
    count = count + 1
    if not cond then
        failures = failures + 1
        print('FAIL ' .. name .. (detail and (': ' .. tostring(detail)) or ''))
    end
end
local function eq(name, got, want) check(name, got == want, ('got %s, want %s'):format(tostring(got), tostring(want))) end

-- ---- stubs --------------------------------------------------------------------------------------
local ALTAR_TYPE = {}
local function anything()
    local t = {}
    return setmetatable(t, {__index=function() return anything() end, __call=function() return anything() end})
end
local function zeros(n) local t = {}; for i = 0, n - 1 do t[i] = 0 end; return t end
-- a 0-based vector with a length, like the game's
local function vec(list) local t = {}; for i, v in ipairs(list) do t[i - 1] = v end; return setmetatable(t, {__len=function() return #list end}) end
local function viewport(dim_x, dim_y) return {dim_x=dim_x, dim_y=dim_y, screentexpos_building_one=zeros(dim_x * dim_y)} end

-- the game's default palette: shade i of ramp 0 is grey 10*i, of ramp 1 grey 100+10*i
local palette = {}
for ramp = 0, 1 do for i = 0, 8 do for c = 0, 2 do palette[ramp * 27 + i * 3 + c] = ramp * 100 + i * 10 + c end end end

local W
local function new_world()
    W = {site={}, altars={}, saves=0, map_loaded=true, fortress=true, next_handle=0, building_next_id=0,
         window_x=0, window_y=0, window_z=10, selected=nil, mouse={0, 0}, tiles={},
         -- the build menu: closed (-1), no pages yet
         game={main_interface={bottom_mode_selected=-1, construction={page=vec{}}}}}
    _G.improved_altars_pictures = nil       -- (shared by every copy of the script)
    local lower = {}
    for i = 0, 7 do lower[i] = viewport(25, 17) end
    W.gps = {main_viewport=viewport(25, 17), default_palette={color=palette}, lower_viewport=lower,
             dimx=70, dimy=20, screentexpos_anchored=zeros(70 * 20)}
end

local function altar(id, x, y, z, opts)
    opts = opts or {}
    local b = {id=id, centerx=x, centery=y, z=z, _type=ALTAR_TYPE, contained_items={}}
    function b:getBuildStage() return opts.unfinished and 0 or 1 end
    function b:getMaxBuildStage() return 1 end
    function b:getName(str) str.value = opts.name or 'granite altar' end
    if opts.mat then
        local item = {}
        function item:getMaterial() return opts.mat[1] end
        function item:getMaterialIndex() return opts.mat[2] end
        b.contained_items = vec{{item=item}}
    end
    W.altars[#W.altars + 1] = b
    W.building_next_id = W.building_next_id + 1      -- as the game does for every new building
    return b
end

local function load_script()
    local function copy(v) if type(v) ~= 'table' then return v end; local t = {}; for k, x in pairs(v) do t[k] = copy(x) end; return t end
    -- globals DFHack provides that the tests do not care about (pens, colours, ...)
    local env = setmetatable({}, {__index=function(_, key) local v = _G[key]; if v ~= nil then return v end; if key:find('^COLOR_') then return 0 end end})
    env.dfhack_flags = {module=true}
    env.SC_MAP_LOADED, env.SC_WORLD_UNLOADED = 1, 2
    -- (a label is what it was made from, so that the tests can press the cloth window's buttons)
    env.require = function(name)
        if name ~= 'gui.widgets' then return anything() end
        return setmetatable({Label=function(args) return args end}, {__index=function() return anything() end})
    end
    -- a class the tests can call the methods of; a click the widget does not take goes to super
    env.defclass = function() return {super={onInput=function() return 'passed on' end, render=function() end, onRenderFrame=function() end}, ATTRS=function() end} end
    env.dfhack = setmetatable({
        onStateChange={},
        printerr=function(msg) W.printed = msg end,
        findScript=function() return SCRIPT end,
        isMapLoaded=function() return W.map_loaded end,
        world={isFortressMode=function() return W.fortress end},
        gui={getSelectedBuilding=function() return W.selected end},
        matinfo={decode=function(t, i) return W.materials and W.materials[t .. ':' .. i] or nil end},
        persistent={
            getSiteData=function(key) return copy(W.site[key]) end,
            saveSiteData=function(key, data)
                if W.no_save then error("unable to save data in key '" .. key .. "'") end
                W.site[key] = copy(data); W.saves = W.saves + 1
            end,
        },
        textures=setmetatable({
            createTile=function(px, w, h, reserved)
                W.reserved = W.reserved or reserved; W.next_handle = W.next_handle + 1
                W.tiles[1000 + W.next_handle] = {px=px, w=w, h=h}      -- by texture number
                return W.next_handle
            end,
            loadTileset=function(path, w, h, reserved) W.reserved = W.reserved or reserved; return {} end,
            getTexposByHandle=function(h) return type(h) == 'number' and 1000 + h or 1 end,   -- (the button's tileset is a stub)
        }, {__index=function() return anything() end}),
    }, {__index=function() return anything() end})
    env.df = {
        building_offering_placest=ALTAR_TYPE,
        building_type={OfferingPlace=54}, main_bottom_mode_type={BUILDING=0},
        new=function() return {} end, delete=function() end,
        global=setmetatable({}, {__index=function(_, k)
            if k == 'gps' then return W.gps end
            if k == 'world' then return {buildings={other={OFFERING_PLACE=setmetatable({}, {__index=function(_, i) if i < 0 or i >= #W.altars then error('index out of bounds') end; return W.altars[i + 1] end, __len=function() return #W.altars end})}}, raws={descriptors=W.descriptors or {colors={}, patterns={}}, itemdefs={tools=vec(W.tools or {})}}} end
            return W[k]
        end}),
    }
    assert(loadfile(SCRIPT, 't', env))()
    return env
end

-- ---- dump (see the top) -------------------------------------------------------------------------
if arg[1] == 'dump' then
    local pal, n = {}, 0
    for v in io.open(here .. '/palette.txt'):read('a'):gmatch('%d+') do pal[n] = tonumber(v); n = n + 1 end
    assert(n == 54)
    new_world()
    W.gps.default_palette.color = pal
    local m = load_script()
    for facing = 0, 1 do
        local out = {}
        for i, c in ipairs(m.internal.paint_tile(0, facing, math.tointeger(tonumber(arg[2])))) do out[i] = ('%08x'):format(c) end
        print(table.concat(out))
    end
    os.exit(0)
end

-- ---- painting -----------------------------------------------------------------------------------
new_world()
local m = load_script()
local I = m.internal
do
    eq('the art was read', W.printed, nil)
    local front, turned = I.paint_tile(0, 0), I.paint_tile(0, 1)
    eq('front tile size', #front, 1024)
    eq('turned tile size', #turned, 1024)
    local seen, differ = {}, 0
    for i = 1, 1024 do
        seen[front[i]] = true
        if front[i] ~= turned[i] then differ = differ + 1 end
    end
    check('the two views differ', differ > 100, differ)
    -- the front is the template's first tile, the turned view its second
    local template = dofile(here .. '/../mod/scripts_modinstalled/internal/improved-altars/template.lua')
    for facing, px in ipairs{front, turned} do
        local wrong = 0
        for i = 1, 1024 do
            local y, x = (i - 1) // 32 + 1, (i - 1) % 32 + 1
            if (px[i] == 0) ~= (template[facing][y]:sub(x, x) == '.') then wrong = wrong + 1 end
        end
        eq('facing ' .. facing - 1 .. ' is template tile ' .. facing, wrong, 0)
    end
    check('nothing is clear', seen[0])
    check('the outline is shade 0 of the second ramp', seen[0xff000000 | 102 << 16 | 101 << 8 | 100])
    check('shade 7 of the second ramp', seen[0xff000000 | 172 << 16 | 171 << 8 | 170])
    check('no pixel from the first ramp', not seen[0xff000000 | 72 << 16 | 71 << 8 | 70])
    check('the cloth keeps its red', seen[0xff31218e])
    check('the shadow is half clear, in shade 0 of the FIRST ramp', seen[0x80000000 | 2 << 16 | 1 << 8 | 0])

    -- another cloth: only the cloth's pixels change, each shade to the same shade of the new cloth
    eq('the default cloth is the game\'s red', I.cloth_shades(0)[4], 0xff31218e)
    eq('36 x 12 x 12 picked colours', I.LAST_CLOTH, 5184)
    local red = I.paint_tile(0, 0, 0)
    for i = 1, 1024 do if red[i] ~= front[i] then check('cloth 0 is the default', false, i) break end end
    local function cloth_at(h, s, v) return 1 + (h * 12 + s) * 12 + v end
    for _, cloth in ipairs{1, cloth_at(12, 11, 11), cloth_at(24, 6, 3), I.LAST_CLOTH} do
        local px, wrong, changed = I.paint_tile(0, 0, cloth), 0, 0
        for i = 1, 1024 do
            local y, x = (i - 1) // 32 + 1, (i - 1) % 32 + 1
            local shade = template[1][y]:byte(x) - ('a'):byte() + 1
            local want = shade >= 1 and shade <= 5 and I.cloth_shades(cloth)[shade] or front[i]
            if px[i] ~= want then wrong = wrong + 1 end
            if px[i] ~= front[i] then changed = changed + 1 end
        end
        eq('cloth ' .. cloth .. ' is painted in its shades', wrong, 0)
        check('cloth ' .. cloth .. ' differs from the red', changed > 50, changed)
    end
    -- a picked colour: its lightest shade is the colour the three sliders stand on
    eq('hue 0, full saturation, full brightness: pure red', I.cloth_shades(cloth_at(0, 11, 11))[5], 0xff0000ff)
    eq('a sixth round: yellow', I.cloth_shades(cloth_at(6, 11, 11))[5], 0xff00ffff)
    eq('a third round: green', I.cloth_shades(cloth_at(12, 11, 11))[5], 0xff00ff00)
    eq('two thirds round: blue', I.cloth_shades(cloth_at(24, 11, 11))[5], 0xffff0000)
    eq('halfway between red and yellow: orange', I.cloth_shades(cloth_at(3, 11, 11))[5], 0xff0080ff)
    eq('no saturation: white, whatever the hue', I.cloth_shades(cloth_at(7, 0, 11))[5], 0xffffffff)
    eq('the dark end of brightness is still a colour', I.cloth_shades(cloth_at(0, 11, 0))[5], 0xff00004d)
    -- every cloth: five solid shades that get lighter, and slider places that give the cloth back
    local bad_shades, bad_places, n = 0, 0, 0
    for h = 0, 35 do for s = 0, 11 do for v = 0, 11 do
        local cloth = cloth_at(h, s, v)
        n = n + 1
        local shades, last, last_seen = I.cloth_shades(cloth), -1, -1
        if #shades ~= 5 then bad_shades = bad_shades + 1 end
        for _, c in ipairs(shades) do
            local light = math.max(c & 0xff, c >> 8 & 0xff, c >> 16 & 0xff)
            -- (as the eye weighs it; 1 is what rounding to whole numbers may cost)
            local seen = 0.299 * (c & 0xff) + 0.587 * (c >> 8 & 0xff) + 0.114 * (c >> 16 & 0xff)
            if math.type(c) ~= 'integer' or c >> 24 ~= 0xff or light <= last or seen < last_seen - 1 then
                bad_shades = bad_shades + 1
            end
            last, last_seen = light, seen
        end
        local ph, ps, pv = I.cloth_places(cloth)
        if ph ~= h or ps ~= s or pv ~= v then bad_places = bad_places + 1 end
    end end end
    eq('every place of the three sliders is a cloth', n, I.LAST_CLOTH)
    eq('every cloth: five solid shades, dark to light', bad_shades, 0)
    local blue = I.cloth_shades(cloth_at(24, 11, 11))
    check('a pure blue keeps its saturation in the shadows: no pale folds', blue[1] & 0xff < 30 and blue[1] >> 16 & 0xff == 112, blue[1])
    eq('and is still the picked blue where it is lit', blue[5], 0xffff0000)
    eq('every cloth gives its slider places back', bad_places, 0)
    local rh, rs, rv = I.cloth_places(0)
    eq('the red stands at hue 350, strong, middle bright', rh * 10000 + rs * 100 + rv, 350905)
end

-- ---- materials ----------------------------------------------------------------------------------
do
    W.descriptors = {patterns=vec{{colors=vec{3}}, {colors=vec{}}}, colors=vec{{}, {}, {}, {palette={color=zeros(54)}}}}
    W.materials = {['0:1']={material={state_color={Solid=0}}}, ['0:2']={material={state_color={Solid=1}}}, ['0:3']={material={state_color={Solid=-1}}}}
    eq('colour 3 is tint key 4', I.material_tint(0, 1), 4)
    eq('a pattern without colours', I.material_tint(0, 2), 0)
    eq('no pattern', I.material_tint(0, 3), 0)
    eq('unknown material', I.material_tint(9, 9), 0)
    local px, black = I.paint_tile(4, 0), 0      -- (that colour's palette is all black here)
    for i = 1, 1024 do if px[i] == 0xff000000 then black = black + 1 end end
    check('painted with the colour\'s own palette', black > 100, black)
    eq('a colour the game does not have', I.paint_tile(9, 0), nil)
end

-- ---- facings ------------------------------------------------------------------------------------
do
    new_world()
    W.site['improved-altars'] = {['7']=1, ['8']=0, junk=1, ['9']='x', ['12']=1}
    m = load_script()
    eq('saved turn is read', m.get_facing(7), 1)
    eq('another saved turn', m.get_facing(12), 1)
    eq('front is the default', m.get_facing(8), 0)
    eq('reading does not write', W.saves, 0)
    m.set_facing(5, 1)
    eq('turned', m.get_facing(5), 1)
    eq('saved', W.site['improved-altars']['5'], 1)
    eq('the others are kept', W.site['improved-altars']['7'], 1)
    eq('junk is dropped at the first save', W.site['improved-altars'].junk, nil)
    m.set_facing(5, 0)
    eq('turned back', m.get_facing(5), 0)
    eq('front is not stored', W.site['improved-altars']['5'], nil)
    m.set_facing(5, 'sideways')
    eq('a bad facing is the default', m.get_facing(5), 0)
    m.set_facing(5, 1)
    m = load_script()
    eq('comes back after a reload', m.get_facing(5), 1)

    -- cloths: saved with the facing as facing + 2 * cloth
    W.site['improved-altars'] = {['5']=1, ['7']=1, ['20']=3, ['21']=4, ['22']=10369, ['23']=10370, ['24']=-2, ['25']=2.5, ['26']=0}
    m = load_script()
    eq('an old save\'s turned altar has the red cloth', m.get_cloth(7), 0)
    eq('and is still turned', m.get_facing(7), 1)
    eq('3 = turned, cloth 1', m.get_facing(20) * 10 + m.get_cloth(20), 11)
    eq('4 = front, cloth 2', m.get_facing(21) * 10 + m.get_cloth(21), 2)
    eq('10369 = turned, the last cloth', m.get_facing(22) * 10000 + m.get_cloth(22), 15184)
    eq('a number past the last cloth: the default altar', m.get_facing(23) * 10 + m.get_cloth(23), 0)
    eq('a negative number: the default altar', m.get_facing(24) * 10 + m.get_cloth(24), 0)
    eq('half a number: the default altar', m.get_facing(25) * 10 + m.get_cloth(25), 0)
    eq('an altar never touched has the red cloth', m.get_cloth(99), 0)
    m.set_cloth(30, 2)
    eq('cloth set', m.get_cloth(30), 2)
    eq('saved as 2 * cloth', W.site['improved-altars']['30'], 4)
    m.set_facing(30, 1)
    eq('turning keeps the cloth', m.get_cloth(30), 2)
    eq('saved as facing + 2 * cloth', W.site['improved-altars']['30'], 5)
    m.set_cloth(30, 7)
    eq('a new cloth keeps the turn', m.get_facing(30), 1)
    eq('saved (2)', W.site['improved-altars']['30'], 15)
    m = load_script()
    eq('the cloth comes back after a reload', m.get_cloth(30), 7)
    eq('with the turn', m.get_facing(30), 1)
    m.set_cloth(30, 0)
    eq('back to red: only the turn is stored', W.site['improved-altars']['30'], 1)
    m.set_facing(30, 0)
    eq('red and front: not stored', W.site['improved-altars']['30'], nil)
    for _, bad in ipairs{5185, -1, 1.5, 'gold'} do
        m.set_cloth(30, 3); m.set_cloth(30, bad)
        eq('a bad cloth is the red', m.get_cloth(30), 0)
    end
    eq('and is not stored', W.site['improved-altars']['30'], nil)
    eq('the others are kept through all of it', W.site['improved-altars']['22'], 10369)

    -- a save that is refused costs the save, not the turn
    W.no_save = true
    m.set_facing(6, 1)
    eq('turned though not saved', m.get_facing(6), 1)
    check('and said so', W.printed and W.printed:find('could not save'))
    W.no_save = nil

    -- an adventurer at the site sees front views and writes nothing
    W.fortress = false
    local saves = W.saves
    m = load_script()
    eq('not read outside fortress mode', m.get_facing(5), 0)
    m.set_facing(7, 0)
    eq('nothing saved outside fortress mode', W.saves, saves)
    eq('the fortress\'s turn is still saved', W.site['improved-altars']['7'], 1)
    W.fortress = true

    -- the game's events
    local handler
    for _, f in pairs(m.dfhack.onStateChange) do handler = f end
    handler(1)
    eq('read at map load', m.get_facing(5), 1)
    handler(2)
    eq('emptied with the world', m.get_facing(5), 0)
    eq('cloths too', m.get_cloth(22), 0)
    m.set_facing(5, 0)
    eq('nothing saved without a world', W.site['improved-altars']['5'], 1)
end

-- ---- the map ------------------------------------------------------------------------------------
do
    new_world()
    m = load_script(); I = m.internal
    local main = W.gps.main_viewport.screentexpos_building_one
    local function cell(x, y) return x * 17 + y end
    -- what the game does each frame: its own picture (texpos 50) under every altar it shows
    local function game_draws(...)
        for i = 0, 25 * 17 - 1 do main[i] = 0 end
        for _, c in ipairs{...} do main[c] = 50 end
    end
    I.draw_altars()     -- no altar: nothing happens

    altar(1, 3, 4, 10)
    altar(2, 5, 6, 10)
    altar(3, 7, 8, 10, {unfinished=true})
    altar(4, 30, 4, 10)             -- out of view
    altar(5, 2, 2, 9)               -- one level down
    game_draws(cell(3, 4), cell(5, 6), cell(7, 8))
    W.gps.lower_viewport[0].screentexpos_building_one[cell(2, 2)] = 50
    I.draw_altars()
    local front = main[cell(3, 4)]
    check('an altar in view gets the mod\'s tile', front > 1000, front)
    eq('the same tile for the same material and facing', main[cell(5, 6)], front)
    eq('an altar being built is left to the game', main[cell(7, 8)], 50)
    eq('the level below is drawn in its own layer', W.gps.lower_viewport[0].screentexpos_building_one[cell(2, 2)], front)
    local touched = 0
    for i = 0, 25 * 17 - 1 do if main[i] ~= 0 then touched = touched + 1 end end
    eq('no other cell is touched', touched, 3)

    game_draws(cell(5, 6))          -- the game does not show altar 1 (unrevealed, say)
    I.draw_altars()
    eq('a cell the game left empty stays empty', main[cell(3, 4)], 0)
    eq('the other altar is still drawn', main[cell(5, 6)], front)

    m.set_facing(2, 1)
    game_draws(cell(3, 4), cell(5, 6))
    I.draw_altars()
    local turned = main[cell(5, 6)]
    check('a turned altar gets another tile at the next frame', turned > 1000 and turned ~= front, turned)
    eq('the altar beside it keeps its front', main[cell(3, 4)], front)
    m.set_facing(2, 0)
    game_draws(cell(5, 6))
    I.draw_altars()
    eq('turned back', main[cell(5, 6)], front)

    m.set_cloth(2, 3)
    game_draws(cell(3, 4), cell(5, 6))
    I.draw_altars()
    local blue = main[cell(5, 6)]
    check('another cloth gets another tile at the next frame', blue > 1000 and blue ~= front and blue ~= turned, blue)
    eq('the altar beside it keeps its red', main[cell(3, 4)], front)
    m.set_facing(2, 1)
    game_draws(cell(5, 6))
    I.draw_altars()
    check('turned with that cloth: one more tile', main[cell(5, 6)] ~= blue and main[cell(5, 6)] ~= turned, main[cell(5, 6)])
    m.set_facing(2, 0); m.set_cloth(2, 0)
    game_draws(cell(5, 6))
    I.draw_altars()
    eq('red again', main[cell(5, 6)], front)

    W.window_x = 2      -- the camera moves two tiles east
    game_draws(cell(1, 4), cell(3, 6))
    I.draw_altars()
    eq('follows the camera', main[cell(1, 4)], front)
    eq('follows the camera (2)', main[cell(3, 6)], front)

    -- an altar is painted in its material's colour: one tile per colour, shared by equal colours
    W.descriptors = {patterns=vec{{colors=vec{0}}, {colors=vec{1}}}, colors=vec{{palette={color=zeros(54)}}, {palette={color=zeros(54)}}}}
    W.materials = {['0:1']={material={state_color={Solid=0}}}, ['0:2']={material={state_color={Solid=1}}}, ['5:1']={material={state_color={Solid=1}}}}
    altar(7, 10, 4, 10, {mat={0, 1}})
    altar(8, 11, 4, 10, {mat={0, 2}})
    altar(9, 12, 4, 10, {mat={5, 1}})       -- another material type with the index of altar 7's
    altar(10, 13, 4, 10, {mat={0, 1}})
    game_draws(cell(1, 4), cell(8, 4), cell(9, 4), cell(10, 4), cell(11, 4))
    I.draw_altars()
    local a, b, c, d = main[cell(8, 4)], main[cell(9, 4)], main[cell(10, 4)], main[cell(11, 4)]
    check('a material\'s colour gets its own tile', a > 1000 and a ~= front, a)
    check('another colour, another tile', b > 1000 and b ~= a and b ~= front, b)
    eq('the material type counts, not only its index', c, b)
    eq('the same material shares the tile', d, a)
    eq('an altar without a known material keeps the default', main[cell(1, 4)], front)
    m.set_facing(7, 1)
    game_draws(cell(8, 4), cell(11, 4))
    I.draw_altars()
    check('turned, in its colour', main[cell(8, 4)] ~= a and main[cell(8, 4)] ~= turned, main[cell(8, 4)])
    eq('its twin stays', main[cell(11, 4)], a)

    altar(6, 4, 4, 10)  -- a new altar is seen at once
    game_draws(cell(2, 4))
    I.draw_altars()
    eq('a new altar', main[cell(2, 4)], front)
end

-- ---- the game's own pictures ----------------------------------------------------------------------
do
    new_world()
    -- the game's list of altar pictures: one per colour (its tint key is in the flags), each with
    -- the game's texture number; the altar is the second tool definition
    local list = {}
    local function picture(colour, texpos)
        list[#list + 1] = {flags={whole=#list * 256 + colour, color_index=colour}, texpos=texpos}
        return list[#list]
    end
    local game_list = setmetatable({}, {__index=function(_, i) return list[i + 1] end, __len=function() return #list end})
    local altar_def = {id='ITEM_TOOL_ALTAR', graphics_info=game_list, texpos_planned_bld=9001}
    W.tools = {{id='ITEM_TOOL_BOOKCASE', graphics_info=vec{}, texpos_planned_bld=9000}, altar_def}
    W.descriptors = {patterns=vec{{colors=vec{0}}}, colors=vec{{palette={color=zeros(54)}}}}
    W.materials = {['0:1']={material={state_color={Solid=0}}}}
    m = load_script(); I = m.internal
    local main = W.gps.main_viewport.screentexpos_building_one
    -- the map's tiles to compare with: a plain altar and one of colour 0 (tint key 1), front view
    altar(1, 3, 4, 10)
    altar(2, 5, 4, 10, {mat={0, 1}})
    main[3 * 17 + 4], main[5 * 17 + 4] = 50, 50
    I.draw_altars()
    local plain, coloured = main[3 * 17 + 4], main[5 * 17 + 4]
    m.set_facing(1, 1)
    main[3 * 17 + 4] = 50
    I.draw_altars()
    local turned = main[3 * 17 + 4]
    m.set_cloth(1, 2)       -- (the pictures have the red cloth whatever the built altars wear)

    local p0, p1 = picture(0, 7001), picture(1, 7002)
    -- the frame hook itself keeps the pictures
    m.ImprovedAltarsMapOverlay:onRenderFrame({}, {})
    eq('a picture gets the front view the map uses', p0.texpos, plain)
    -- the picture of an altar still to be built: the plain front view, every pixel half as solid
    local ghost = altar_def.texpos_planned_bld
    check('the planned altar gets a tile of its own', ghost > 1000 and ghost < 7000 and ghost ~= plain, ghost)
    eq('another tool\'s is left alone', W.tools[1].texpos_planned_bld, 9000)
    -- (the tile key keeps the planned mark clear of the cloth number's bits)
    local clash = 0
    m.set_facing(1, 0)
    for bit = 0, 12 do
        m.set_cloth(1, 1 << bit)
        main[3 * 17 + 4] = 50
        I.draw_altars()
        if main[3 * 17 + 4] == ghost or main[3 * 17 + 4] == 50 then clash = clash + 1 end
    end
    m.set_facing(1, 1)
    m.set_cloth(1, 2)
    eq('no built altar, whatever its cloth, is drawn with the planned altar\'s tile', clash, 0)
    local solid, wrong = W.tiles[plain].px, 0
    for i = 1, 1024 do
        local want = ((solid[i] >> 24) + 1) // 2 << 24 | solid[i] & 0xffffff
        if W.tiles[ghost].px[i] ~= want then wrong = wrong + 1 end
    end
    eq('it is the front view, half clear', wrong, 0)
    check('solid pixels are half solid', (function() for i = 1, 1024 do if W.tiles[ghost].px[i] >> 24 == 0x80 then return true end end end)())
    check('the shadow is a quarter solid', (function() for i = 1, 1024 do if W.tiles[ghost].px[i] >> 24 == 0x40 then return true end end end)())
    check('not the turned view', p0.texpos ~= turned, turned)
    eq('a coloured picture gets its colour\'s tile', p1.texpos, coloured)
    local p2 = picture(1, 7003)     -- a kind of altar shown for the first time
    I.keep_pictures()
    eq('a new picture is swapped at the next frame', p2.texpos, coloured)
    local p3 = picture(9, 7004)     -- a colour the game does not have
    I.keep_pictures()
    eq('a picture whose tile cannot be had keeps the game\'s', p3.texpos, 7004)
    p0.texpos = 8000                -- the game made the picture again
    for _ = 1, 30 do I.keep_pictures() end
    eq('every picture is checked again in time', p0.texpos, plain)
    I.restore_pictures()
    eq('put back: the planned altar', altar_def.texpos_planned_bld, 9001)
    eq('put back: the game\'s newest number', p0.texpos, 8000)
    eq('put back (2)', p1.texpos, 7002)
    eq('put back (3)', p2.texpos, 7003)
    I.keep_pictures()
    eq('swapped again at the next frame', p1.texpos, coloured)
    eq('the planned altar too', altar_def.texpos_planned_bld, ghost)
    m.ImprovedAltarsMapOverlay.overlay_ondisable()
    eq('the overlay is switched off: put back', p1.texpos, 7002)
    eq('the planned altar is put back', altar_def.texpos_planned_bld, 9001)

    -- the game made a picture again after the swap: its new number is not written over at put-back
    I.keep_pictures()
    p0.texpos, altar_def.texpos_planned_bld = 8500, 9500
    I.restore_pictures()
    eq('a picture the game made again keeps the game\'s new number', p0.texpos, 8500)
    eq('so does the planned altar', altar_def.texpos_planned_bld, 9500)
    p0.texpos, altar_def.texpos_planned_bld = 8000, 9001

    -- the mod's tiles are painted again under new numbers: what is put back is still the game's
    I.keep_pictures()
    local first = p1.texpos
    m.tile_handles = {}
    for _ = 1, 30 do I.keep_pictures() end
    check('a tile painted again is put in the picture', p1.texpos > 1000 and p1.texpos < 7000 and p1.texpos ~= first, p1.texpos)
    check('and in the planned altar', altar_def.texpos_planned_bld ~= ghost and altar_def.texpos_planned_bld < 7000, altar_def.texpos_planned_bld)
    I.restore_pictures()
    eq('put back: the game\'s number, not the older tile', p1.texpos, 7002)
    eq('the same for the planned altar', altar_def.texpos_planned_bld, 9001)

    -- a second copy of the script (it has not looked for the altar yet) puts back what the first swapped
    I.keep_pictures()
    eq('swapped by the first copy', p1.texpos > 1000 and p1.texpos < 7000, true)
    load_script().internal.restore_pictures()
    eq('put back by the second', p1.texpos, 7002)

    -- the build menu's altar button
    local function button(type, texpos) return {type=type, texpos=texpos} end
    local chair, offering = button(20, 108000), button(54, 109056)
    local ui = W.game.main_interface
    ui.construction.page = vec{{bb_button=vec{button(-1, 100)}}, {bb_button=vec{chair, offering}}}
    I.keep_pictures()
    eq('menu closed: the button is left alone', offering.texpos, 109056)
    ui.bottom_mode_selected = 0
    I.keep_pictures()
    local icon = offering.texpos
    check('menu open: the altar button gets a tile', icon > 1000 and icon < 7000, icon)
    eq('the plain front view, all solid', W.tiles[icon].px[1] == W.tiles[plain].px[1] and #W.tiles[icon].px, 1024)
    check('not the half clear one', icon ~= altar_def.texpos_planned_bld)
    eq('another button is left alone', chair.texpos, 108000)
    offering = button(54, 109056)       -- the game makes the buttons afresh when the menu opens
    ui.construction.page = vec{{bb_button=vec{button(-1, 100)}}}
    I.keep_pictures()                   -- (the page with the altar is not there yet)
    ui.construction.page = vec{{bb_button=vec{button(-1, 100)}}, {bb_button=vec{chair, offering}}}
    I.keep_pictures()
    eq('a button made afresh is set at the next frame', offering.texpos, icon)
    I.restore_pictures()
    eq('put back: the button', offering.texpos, 109056)
    I.keep_pictures()
    ui.bottom_mode_selected = -1
    for _, handler in pairs(m.dfhack.onStateChange) do handler(m.SC_WORLD_UNLOADED) end
    eq('put back with the world, menu open or not', offering.texpos, 109056)
    ui.construction.page = vec{}
    I.keep_pictures()
    for _, handler in pairs(m.dfhack.onStateChange) do handler(m.SC_WORLD_UNLOADED) end
    eq('the world is unloaded: put back', p1.texpos, 7002)

    -- another world: the altar is at another place in the list, or not there at all
    local shelf = {flags={whole=1, color_index=0}, texpos=7500}
    W.tools = {altar_def, {id='ITEM_TOOL_BOOKCASE', graphics_info=vec{shelf}, texpos_planned_bld=9000}}
    for _ = 1, 30 do I.keep_pictures() end
    check('the altar is found again where the next world has it', p1.texpos > 1000 and p1.texpos < 7000, p1.texpos)
    eq('the tool that is now at the altar\'s old place is left alone', shelf.texpos, 7500)
    eq('its planned picture too', W.tools[2].texpos_planned_bld, 9000)
    I.restore_pictures()
    W.tools = {}
    check('a world without an altar does no harm', pcall(function() for _ = 1, 60 do I.keep_pictures() end; I.restore_pictures() end))
    eq('and touches nothing', p1.texpos, 7002)
    eq('no texture is asked of DFHack\'s reserved range (tiles and button)', W.reserved, nil)
end

-- ---- the sheet ----------------------------------------------------------------------------------
do
    new_world()
    m = load_script()
    local sheet = m.ImprovedAltarsOverlay
    local b = altar(1, 3, 4, 10, {name='granite altar'})
    function sheet:getMousePos() return W.mouse[1], W.mouse[2] end
    sheet.name = ''
    sheet.frame_body = {x1=10, y1=6}        -- where the name starts: the icon is the 5 x 3 block at 3,5
    W.selected = b
    sheet:draw({})
    eq('the title is the name, capitalised', sheet.name, 'Granite altar')
    W.mouse = {#'Granite altar' + 2, 0}
    eq('a click on the button is taken', sheet:onInput({_MOUSE_L=true}), true)
    eq('and turns the altar', m.get_facing(1), 1)
    sheet:onInput({_MOUSE_L=true})
    eq('a second click turns it back', m.get_facing(1), 0)
    -- the button is drawn in the column where the click is taken
    local drawn, at = {}, 0
    local dc = {}
    function dc:seek(x, y) at = x; drawn.row = y; return self end
    function dc:string(str) at = at + #str; return self end
    function dc:char(ch) drawn[ch] = at; return self end
    sheet:onRenderBody(dc)
    eq('the button\'s column', drawn.o, #'Granite altar' + 2)
    eq('the cloth button\'s column', drawn.c, #'Granite altar' + 4)
    eq('on the title\'s row', drawn.row, 0)
    W.mouse = {#'Granite altar' + 2, 1}
    eq('a click one row lower is passed on', sheet:onInput({_MOUSE_L=true}), 'passed on')
    eq('and turns nothing', m.get_facing(1), 0)
    W.mouse = {#'Granite altar' + 1, 0}
    eq('a click beside the button is passed on', sheet:onInput({_MOUSE_L=true}), 'passed on')
    eq('and turns nothing', m.get_facing(1), 0)
    -- the cloth button
    W.mouse = {#'Granite altar' + 3, 0}
    eq('a click between the buttons is passed on', sheet:onInput({_MOUSE_L=true}), 'passed on')
    W.mouse = {#'Granite altar' + 5, 0}
    eq('a click after the cloth button is passed on', sheet:onInput({_MOUSE_L=true}), 'passed on')
    eq('no cloth changed', m.get_cloth(1), 0)
    W.mouse = {#'Granite altar' + 4, 0}
    local toggled = 0
    local toggle = m.toggle_cloth_window
    m.toggle_cloth_window = function() toggled = toggled + 1 end
    eq('a click on the cloth button is taken', sheet:onInput({_MOUSE_L=true}), true)
    eq('and opens the cloth window', toggled, 1)
    eq('without changing the cloth', m.get_cloth(1), 0)
    eq('or turning', m.get_facing(1), 0)
    W.mouse = {#'Granite altar' + 4, 1}
    eq('a click one row below the cloth button is passed on', sheet:onInput({_MOUSE_L=true}), 'passed on')
    eq('and opens nothing', toggled, 1)
    -- the window is opened once and closed by the next click
    local shown, open = 0, false
    local real_screen = m.ClothScreen
    m.ClothScreen = setmetatable({}, {__call=function()
        return {show=function(self) shown, open = shown + 1, true; return self end,
                isActive=function() return open end, dismiss=function() open = false end}
    end})
    toggle()
    eq('the first click opens the window', shown * 10 + (open and 1 or 0), 11)
    toggle()
    eq('the second closes it', shown * 10 + (open and 1 or 0), 10)
    toggle()
    eq('the third opens a new one', shown * 10 + (open and 1 or 0), 21)
    _G.improved_altars_cloth_window = nil
    m.toggle_cloth_window = toggle

    -- the button shows the altar's cloth: one small picture per cloth
    local pens = {}
    m.dfhack.pen = {parse=function(t) return t end}
    for _, cloth in ipairs{0, 1, 2000, 5184} do
        m.set_cloth(1, cloth)
        sheet:draw({})
        local seen
        function dc:char(ch, pen) if ch == 'c' then seen = pen.tile end; return self end
        sheet:onRenderBody(dc)
        local tile = W.tiles[seen]
        check('cloth ' .. cloth .. ': the button is a picture of its own', tile and not pens[seen], seen)
        pens[seen or 0] = true
        eq('one interface cell', tile and tile.w * 100 + tile.h, 812)
        local mine, other, outline = 0, 0, 0
        for i = 1, 96 do
            local c = tile and tile.px[i] or 1
            if c == 0xffb8b0b0 then
                outline = outline + 1
            elseif c ~= 0 then
                local found
                for _, shade in ipairs(m.internal.cloth_shades(cloth)) do found = found or shade == c end
                if found then mine = mine + 1 else other = other + 1 end
            end
        end
        check('painted in that cloth\'s shades, inside a light grey outline',
            mine > 40 and other == 0 and outline == 32, mine .. '/' .. other .. '/' .. outline)
    end
    m.set_cloth(1, 0)

    -- the sliders of the cloth window: they set the selected altar's cloth
    local I = m.internal
    local saves = W.saves
    I.set_cloth_place(1, 35)
    eq('the place the red stands on keeps the red', m.get_cloth(1), 0)
    eq('and saves nothing', W.saves, saves)
    I.set_cloth_place(1, 12)
    eq('the hue slider keeps the red\'s saturation and brightness', m.get_cloth(1), 1 + (12 * 12 + 9) * 12 + 5)
    I.set_cloth_place(2, 0)
    I.set_cloth_place(3, 11)
    eq('each slider changes its own part', m.get_cloth(1), 1 + (12 * 12 + 0) * 12 + 11)
    eq('one save per change', W.saves, saves + 3)
    I.set_cloth_place(3, 11)
    eq('the same place again saves nothing', W.saves, saves + 3)
    I.set_cloth_place(1, 35)
    I.set_cloth_place(2, 9)
    I.set_cloth_place(3, 5)
    eq('sliders moved back to the red\'s places give the art\'s own red', m.get_cloth(1), 0)
    I.set_cloth_place(3, 11)
    W.selected = nil
    eq('no altar selected: no error', pcall(I.set_cloth_place, 1, 3), true)
    W.selected = b
    -- the window itself: three sliders with their places, and the two buttons
    setmetatable(m.ClothSlider, {__call=function(_, args) return args end})
    local views, closed
    m.ClothWindow.init({addviews=function(_, v) views = v end, parent_view={dismiss=function() closed = true end}})
    local made, press = '', {}
    for _, v in ipairs(views) do
        if v.slider then made = made .. v.slider .. ':' .. v.places .. ':' .. v.frame.w .. ' ' end
        if v.on_click then press[v.text[1].text] = v.on_click end
    end
    eq('the window: hue with 36 places, saturation and brightness with 12, all 36 columns', made, '1:36:36 2:12:36 3:12:36 ')
    press['Default red']()
    eq('"Default red" gives the altar the red', m.get_cloth(1), 0)
    press['Done']()
    eq('"Done" closes the window', closed, true)
    I.set_cloth_place(1, 12)
    -- the window's screen closes itself when no altar is selected any more
    local dismissed = 0
    m.ClothScreen = real_screen
    local screen = {dismiss=function() dismissed = dismissed + 1 end}
    real_screen.onRenderFrame(screen)
    eq('an altar is selected: the window stays', dismissed, 0)
    W.selected = nil
    real_screen.onRenderFrame(screen)
    eq('none is: the window closes', dismissed, 1)
    W.selected = b
    -- one slider: 36 columns; hue has a place per column, the other two a place per three columns
    local function slider(n, places)
        return setmetatable({slider=n, places=places, frame_body={localXY=function() return W.col end},
                             getMousePos=function() return W.over and 0 end}, {__index=m.ClothSlider})
    end
    local hue, saturation = slider(1, 36), slider(2, 12)
    W.over, W.col = true, 20
    eq('a click on the hue slider is taken', hue:onInput({_MOUSE_L=true}), true)
    eq('and sets the hue of that column', (I.cloth_places(m.get_cloth(1))), 20)
    W.col = 20
    saturation:onInput({_MOUSE_L=true})
    eq('three columns to a place on the saturation slider', select(2, I.cloth_places(m.get_cloth(1))), 6)
    W.col = 35
    saturation:onInput({_MOUSE_L=true})
    eq('the last column is the last place', select(2, I.cloth_places(m.get_cloth(1))), 11)
    W.over = false
    eq('a click beside the slider is not taken', hue:onInput({_MOUSE_L=true}), false)
    eq('a key is not taken', hue:onInput({SELECT=true}), false)
    -- dragging: while the button is held the slider follows the mouse, also past its ends
    W.over, W.col = true, 5
    hue:onInput({_MOUSE_L=true})
    local dc2 = {}
    function dc2:seek(x) dc2.at = x; return self end
    function dc2:string() dc2.knob = dc2.at; return self end
    W.enabler = {mouse_lbut_down=1}
    W.col = -4
    hue:onRenderBody(dc2)
    eq('dragged past the left end: the first place', (I.cloth_places(m.get_cloth(1))), 0)
    W.col = 60
    hue:onRenderBody(dc2)
    eq('dragged past the right end: the last place', (I.cloth_places(m.get_cloth(1))), 35)
    eq('the knob is drawn at its place', dc2.knob, 35)
    W.enabler.mouse_lbut_down = 0
    hue:onRenderBody(dc2)
    W.col = 9
    hue:onRenderBody(dc2)
    eq('the button let go: the slider stays', (I.cloth_places(m.get_cloth(1))), 35)
    saturation:onRenderBody(dc2)
    eq('a saturation knob is three columns per place', dc2.knob, 33)
    m.set_cloth(1, 0)
    W.mouse = {#'Granite altar' + 2, 0}
    eq('a key is passed on', sheet:onInput({SELECT=true}), 'passed on')
    W.selected = {id=2, _type={}}       -- some other building
    eq('no altar selected: passed on', sheet:onInput({_MOUSE_L=true}), 'passed on')
    b = altar(3, 1, 1, 10, {name=('x'):rep(60)})
    W.selected = b
    sheet:draw({})
    eq('a long name is cut so the buttons fit', #sheet.name, 33)

    -- the building's icon left of the title
    local cells = W.gps.screentexpos_anchored
    local function game_icon(n) for cx = 3, 7 do for cy = 5, 7 do cells[cx * 20 + cy] = 60 end end; if n then cells[n] = 0 end end
    local function icon() local t = cells[3 * 20 + 5]; for cx = 3, 7 do for cy = 5, 7 do if cells[cx * 20 + cy] ~= t then return 'mixed' end end end; return t end
    b = altar(4, 1, 1, 10)
    W.selected = b
    sheet:draw({})
    eq('no icon drawn by the game: nothing is put there', icon(), 0)
    game_icon()
    cells[8 * 20 + 5], cells[3 * 20 + 8] = 61, 61       -- the game's cells beside and below the icon
    sheet:draw({})
    local front = icon()
    check('the title\'s icon gets the mod\'s tile', front ~= 'mixed' and front > 1000, front)
    eq('the cell beside it is left alone', cells[8 * 20 + 5], 61)
    eq('the cell below it is left alone', cells[3 * 20 + 8], 61)
    -- the sheet's tab holds the same picture, 53 columns after the name (which starts at 10)
    game_icon()
    for cx = 63, 67 do for cy = 4, 6 do cells[cx * 20 + cy] = 60 end end
    cells[63 * 20 + 9], cells[62 * 20 + 4], cells[68 * 20 + 4], cells[20 * 20 + 4] = 62, 60, 60, 60
    sheet:draw({})
    eq('the tab\'s icon gets the tile too', cells[63 * 20 + 4], front)
    eq('to its last cell', cells[67 * 20 + 6], front)
    eq('another building\'s tab is left alone', cells[63 * 20 + 9], 62)
    eq('the column before the tab is left alone', cells[62 * 20 + 4], 60)
    eq('the column after the tab is left alone', cells[68 * 20 + 4], 60)
    eq('the same picture elsewhere on the screen is left alone', cells[20 * 20 + 4], 60)
    for i = 0, 70 * 20 - 1 do if i >= 8 * 20 then cells[i] = 0 end end
    m.set_facing(4, 1)
    game_icon()
    sheet:draw({})
    local turned = icon()
    check('a turned altar\'s icon is the turned tile', turned ~= 'mixed' and turned > 1000 and turned ~= front, turned)
    m.set_facing(4, 0); m.set_cloth(4, 5)
    game_icon()
    sheet:draw({})
    check('the icon wears the altar\'s cloth', icon() ~= 'mixed' and icon() > 1000 and icon() ~= front and icon() ~= turned, icon())
    m.set_cloth(4, 0)
    -- and has the colour of the altar's material
    W.descriptors = {patterns=vec{{colors=vec{0}}}, colors=vec{{palette={color=zeros(54)}}}}
    W.materials = {['0:1']={material={state_color={Solid=0}}}}
    W.selected = altar(6, 2, 2, 10, {mat={0, 1}})
    game_icon()
    sheet:draw({})
    check('the icon has the material\'s colour', icon() ~= 'mixed' and icon() > 1000 and icon() ~= front, icon())
    W.selected = b
    m.set_facing(4, 1)
    game_icon(7 * 20 + 7)
    sheet:draw({})
    eq('a block the game only half filled is left alone', cells[3 * 20 + 5], 60)
    W.selected = altar(5, 2, 1, 10, {unfinished=true})
    game_icon()
    sheet:draw({})
    eq('an altar being built keeps the game\'s icon', icon(), 60)
    sheet.frame_body = {x1=3, y1=6}
    W.selected = b
    for cy = 5, 7 do cells[cy] = 60 end      -- the part of the block that is on the screen
    sheet:draw({})
    eq('a title at the screen\'s edge: nothing is written off the screen', cells[-4 * 20 + 5], nil)
    eq('nor on it', cells[5], 60)
end

print(('%d checks, %d failed'):format(count, failures))
os.exit(failures == 0 and 0 or 1)
