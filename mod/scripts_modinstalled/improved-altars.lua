-- Improved Altars: every built altar is drawn from this mod's art, in the colour of its material,
-- and can be turned a quarter (front view, the default, or turned view) and given a cloth of any
-- colour from its view sheet.
--@ module = true
--
-- Cosmetic.  The logic is that of New and Improved Chairs (improved-chairs.lua) without the
-- nudge.  Two overlay widgets do the work:
--   map    after the game has drawn the map, puts the altar pictures in the map's building layer
--   sheet  the turn button, the cloth button and the altar's icon, on the altar's view sheet
-- While the map widget is on, the game's own altar pictures (altars in stockpiles, item icons,
-- an altar still to be built, the build menu) are pointed at this mod's front view as well; see
-- "the game's own pictures".
-- Turned altars and cloth colours are kept here and saved with the fortress (DFHack site data,
-- keyed by building id): ["<building id>"] = facing + 2 * cloth, so 1 is a turned altar with
-- the red cloth (cloth numbers: see "the cloth").  An altar that was never touched is not
-- stored: front view, red cloth.

local gui = require('gui')
local widgets = require('gui.widgets')
local overlay = require('plugins.overlay')

local SITE_KEY = 'improved-altars'

-- The folder next to this script that holds the art.
local function data_dir()
    local src = debug.getinfo(1, 'S').source
    local path = src:sub(1, 1) == '@' and src:sub(2) or dfhack.findScript('improved-altars')
    local dir = path and path:gsub('\\', '/'):match('^(.*)/[^/]*$')
    return (dir or '.') .. '/internal/improved-altars/'
end
local DATA = data_dir()

-- Facing values.  An altar that has not been turned shows DEFAULT.
local FRONT, TURNED = 0, 1
local DEFAULT, FACINGS, TILE = FRONT, 2, 32

-- ---- the art ----------------------------------------------------------------------------------
--
-- template.lua (written by `python3 turned.py template`) is two tiles, front view then turned
-- view, each 32 rows of 32 characters:
--   0-8  that shade of the material's ramp
--   a-e  the cloth, dark to light: the shades of the altar's cloth colour, whatever the material
--   s    the game's drop shadow, half clear
--   .    nothing
--
-- The game gives every colour a palette of 18 shades: two ramps of nine, dark to light.  It has
-- one altar picture, drawn in the second ramp, for every material.

local RAMP = 27                       -- where the second ramp starts in a palette
local PALETTE_BYTES = 54              -- 18 shades, rgb

-- ---- the cloth ----------------------------------------------------------------------------------
--
-- A cloth is five shades, dark to light, packed for a texture: 0xAABBGGRR.  Cloth 0 is the
-- default, the reds of the game's own altar cloth.  Any other cloth is a colour picked with the
-- three sliders of the cloth window, hue, saturation and brightness, each a place counted from 0:
--   cloth = 1 + (hue * STEPS + saturation) * STEPS + brightness
local RED = {0xff433748, 0xff392b60, 0xff362a78, 0xff31218e, 0xff2c17a4}
local HUES, STEPS = 36, 12          -- places on the hue slider, and on the other two
local LAST_CLOTH = HUES * STEPS * STEPS
local RED_AT = {35, 9, 5}           -- where the sliders stand for the default red
local DARKEST = 0.3                 -- brightness of the lightest shade at the slider's dark end
-- The five shades of a picked colour: how bright and how strong each is, as a part of the
-- colour's own (measured on the red: its shadows are darker and greyer).
local SHADE_BRIGHT = {0.44, 0.58, 0.72, 0.86, 1}
local SHADE_STRONG = {0.28, 0.64, 0.76, 0.9, 1}

-- The slider places of a cloth: hue, saturation, brightness.
local function cloth_places(cloth)
    if cloth == 0 then return RED_AT[1], RED_AT[2], RED_AT[3] end
    local n = cloth - 1
    return n // (STEPS * STEPS), n // STEPS % STEPS, n % STEPS
end

local function cloth_shades(cloth)
    if cloth == 0 then return RED end
    local h, s, v = cloth_places(cloth)
    h, s, v = h * 6 / HUES, s / (STEPS - 1), DARKEST + (1 - DARKEST) * v / (STEPS - 1)
    -- (hue to red, green, blue: how much of each a full saturation takes away)
    local function part(n)
        local k = (n + h) % 6
        return math.max(0, math.min(k, 4 - k, 1))
    end
    local r, g, b = part(5), part(3), part(1)
    -- A greyer shadow of a blue looks lighter than the blue itself.  No shade may look lighter
    -- than the next lighter one: where it would, it keeps more of the colour's saturation.
    local grey = 0.299 * r + 0.587 * g + 0.114 * b      -- (how much lighter the eye finds grey)
    local out, lighter = {}, math.huge
    for i = 5, 1, -1 do
        local bright = v * SHADE_BRIGHT[i]
        local strong = math.max(s * SHADE_STRONG[i], (1 - lighter / bright) / grey)
        lighter = bright * (1 - strong * grey)
        local function byte(k) return math.floor(bright * (1 - strong * k) * 255 + 0.5) end
        out[i] = 0xff000000 | byte(b) << 16 | byte(g) << 8 | byte(r)
    end
    return out
end

local template        -- [facing + 1] = 32 rows of 32 characters

-- Read template.lua.  Returns true when the template is in place.
local function load_template()
    local ok, data = pcall(dofile, DATA .. 'template.lua')
    if not ok or type(data) ~= 'table' or #data ~= FACINGS then return false end
    for _, rows in ipairs(data) do
        if type(rows) ~= 'table' or #rows ~= TILE then return false end
        for _, row in ipairs(rows) do
            if type(row) ~= 'string' or #row ~= TILE or row:find('[^0-8a-es.]') then return false end
        end
    end
    template = data
    return true
end

if not load_template() then
    dfhack.printerr('improved-altars: could not read ' .. DATA .. 'template.lua; altars keep the game\'s own look')
end

-- The tint key of a material: the index of its game colour + 1.  The colour is the first colour
-- of the material's solid-state colour pattern; 0 (the game's default palette) stands in when
-- the raws give none.
local function material_tint(mat_type, mat_index)
    local info = dfhack.matinfo.decode(mat_type, mat_index)
    if not info then return 0 end
    local d = df.global.world.raws.descriptors
    local p = info.material.state_color.Solid
    if p < 0 or p >= #d.patterns or #d.patterns[p].colors == 0 then return 0 end
    local c = d.patterns[p].colors[0]
    if c < 0 or c >= #d.colors then return 0 end
    return c + 1
end

tint_of_material = tint_of_material or {}     -- (mat_type, mat_index) -> tint key; emptied with the world

-- The tint key of a built altar: that of the altar item it holds.
local function altar_tint(b)
    local items = b.contained_items
    if #items == 0 then return 0 end
    local item = items[0].item
    local mat_type, mat_index = item:getMaterial(), item:getMaterialIndex()
    local key = mat_type << 32 | mat_index & 0xffffffff
    local tint = tint_of_material[key]
    if not tint then
        tint = material_tint(mat_type, mat_index)
        tint_of_material[key] = tint
    end
    return tint
end

-- The 18-shade palette the game holds for a tint key's colour, as a table of PALETTE_BYTES
-- numbers; nil if it is not there.
local function key_palette(tint)
    local src
    if tint == 0 then
        src = df.global.gps.default_palette.color
    else
        local colors = df.global.world.raws.descriptors.colors
        if tint > #colors then return nil end
        src = colors[tint - 1].palette.color
    end
    local pal = {}
    for i = 0, PALETTE_BYTES - 1 do pal[i] = src[i] end
    return pal
end

-- The pixels of one altar tile, packed for a texture: the template tile for the facing, painted
-- with the tint key's palette and the cloth's shades (the red if left out).  nil without a
-- palette.
local function paint_tile(tint, facing, cloth)
    local pal = key_palette(tint)
    if not pal then return nil end
    -- the shadow is half clear in the darkest shade of the material's FIRST ramp: the game recolours its
    -- own altar's shadow that way (measured on five materials), so a gold altar's shadow is brown
    local colour = {[('.'):byte()]=0, [('s'):byte()]=0x80000000 | pal[2] << 16 | pal[1] << 8 | pal[0]}
    for i, c in ipairs(cloth_shades(cloth or 0)) do colour[('a'):byte() + i - 1] = c end
    for shade = 0, 8 do
        local i = RAMP + shade * 3
        colour[('0'):byte() + shade] = 0xff000000 | pal[i + 2] << 16 | pal[i + 1] << 8 | pal[i]
    end
    local out = {}
    for y, row in ipairs(template[facing + 1]) do
        for x = 1, TILE do out[(y - 1) * TILE + x] = colour[row:byte(x)] end
    end
    return out
end

-- Tiles are painted once and kept: tile key (tint key, facing, cloth, ghost) -> texture handle
-- (and the sheet's cloth buttons, under negative keys).  They go in DFHack's dynamic range
-- (createTile without its `reserved` argument): the game's own growing list of textures, not
-- the reserved range of 10,000 numbers that every DFHack tool shares.  They are dropped from
-- the table when the world goes (colour indexes belong to a world's raws) but the textures are
-- never deleted: DFHack does not hand a deleted handle's slot back cleanly.
-- shortcut: every colour a slider of the cloth window passes over leaves its tile (4 KB) until
-- the game is closed; a whole slider is 36 tiles.  Delete unused handles if that ever adds up.
tile_handles = tile_handles or {}

-- Goes up whenever the caches above are emptied (the world goes), so that what the map overlay
-- remembers of them is dropped too.
GENERATION = GENERATION or 0

-- Texture handle of the altar tile for a tint key, facing and cloth; nil if it cannot be had.
-- ghost: the tile half as solid, the way the game draws furniture that is still to be built.
local function tile_handle(tint, facing, cloth, ghost)
    local key = tint | facing << 32 | cloth << 33 | (ghost and 1 << 50 or 0)
    local handle = tile_handles[key]
    if not handle then
        local px = template and paint_tile(tint, facing, cloth)
        for i = 1, ghost and px and #px or 0 do
            px[i] = ((px[i] >> 24) + 1) // 2 << 24 | px[i] & 0xffffff
        end
        handle = px and dfhack.textures.createTile(px, TILE, TILE)
        -- a refused texture is left out, so the next draw asks again
        if not handle or handle == 0 then return nil end
        tile_handles[key] = handle
    end
    return handle
end

-- ---- facings and cloths --------------------------------------------------------------------------

local facing_of = {}    -- building id -> TURNED; absent = DEFAULT
local cloth_of = {}     -- building id -> cloth number; absent = 0, the red
local stamp = 0         -- goes up with every change to it: the map overlay then looks again
-- frozen: nothing may be saved (no fortress map: an adventurer visiting the site must not write
-- over the fortress's altars).
local frozen = true

local function save_state()
    if frozen then return end
    local data = {}
    for id, facing in pairs(facing_of) do data[tostring(id)] = facing end
    for id, cloth in pairs(cloth_of) do data[tostring(id)] = (data[tostring(id)] or 0) + cloth * FACINGS end
    local ok, err = pcall(dfhack.persistent.saveSiteData, SITE_KEY, data)
    if not ok then dfhack.printerr('improved-altars: could not save the altars: ' .. tostring(err)) end
end

-- Facing of an altar building (DEFAULT if it has never been turned).
function get_facing(building_id)
    return facing_of[building_id] or DEFAULT
end

-- Set an altar's facing, here and in the save; anything but FRONT or TURNED means DEFAULT.
function set_facing(building_id, facing)
    if facing ~= TURNED then facing = DEFAULT end
    facing_of[building_id] = facing ~= DEFAULT and facing or nil
    stamp = stamp + 1
    save_state()
end

-- Cloth number of an altar building (0 = the red).
function get_cloth(building_id)
    return cloth_of[building_id] or 0
end

-- Set an altar's cloth, here and in the save; anything that is not a cloth number means the red.
function set_cloth(building_id, cloth)
    cloth = math.type(cloth) == 'integer' and cloth > 0 and cloth <= LAST_CLOTH and cloth or nil
    cloth_of[building_id] = cloth
    stamp = stamp + 1
    save_state()
end

-- After a map load: read the saved facings and cloths.  Anything stored that is not a table (a save another
-- tool wrote to, a damaged file) counts as an empty one and is written over at the next turn.
-- shortcut: the entry of a turned altar that is later taken apart stays in the save (a few bytes;
-- the game never gives its id to another building), prune here if that ever matters.
function restore()
    facing_of, cloth_of, frozen = {}, {}, true
    stamp = stamp + 1
    if not dfhack.isMapLoaded() or not dfhack.world.isFortressMode() then return end
    local ok, data = pcall(dfhack.persistent.getSiteData, SITE_KEY)
    for key, value in pairs(ok and type(data) == 'table' and data or {}) do
        local id = tostring(key):match('^%d+$') and math.tointeger(tonumber(key))
        local n = id and math.tointeger(tonumber(value))
        -- (not a facing and a cloth number: the whole entry is left out)
        if n and n > 0 and n < FACINGS * (LAST_CLOTH + 1) then
            facing_of[id] = n % FACINGS == TURNED and TURNED or nil
            cloth_of[id] = n >= FACINGS and n // FACINGS or nil
        end
    end
    frozen = false
end

-- One handler per copy of this script: DFHack can have two copies loaded (the installed mod and
-- the copy a world carries in its own mod list), each with its own tables to fill and empty.
local restore_pictures      -- see "the game's own pictures"

dfhack.onStateChange[SITE_KEY .. ':' .. DATA] = function(event)
    if event == SC_MAP_LOADED then
        local ok, err = pcall(restore)
        if not ok then dfhack.printerr('improved-altars: could not read the saved altars: ' .. tostring(err)) end
    elseif event == SC_WORLD_UNLOADED then
        pcall(restore_pictures)
        -- building ids, materials and colour indexes are per world
        facing_of, cloth_of, tint_of_material, tile_handles = {}, {}, {}, {}
        stamp, GENERATION = stamp + 1, GENERATION + 1
        frozen = true
    end
end

-- The overlay plugin loads this module at startup, before any map; restore() then finds no map
-- and the state-change hook does the work.  When the module is (re)loaded with a map already
-- up, restore now.
do
    local ok, err = pcall(restore)
    if not ok then dfhack.printerr('improved-altars: could not read the saved altars: ' .. tostring(err)) end
end

-- ---- the map ------------------------------------------------------------------------------------
--
-- The game draws the map into the viewport's layers of texture numbers, one cell per map tile; an
-- altar's picture is in the building layer (screentexpos_building_one).  Each frame, after the
-- game has filled the layers and before they reach the screen, the cell of every finished altar
-- in view is given this mod's tile instead.  Only cells the game put a building picture in are
-- touched, so an altar the game does not show (unrevealed, say) stays unshown.  Creatures and
-- items are other layers, drawn over this one as before.
--
-- Asking the game about every altar every frame is what costs time, so it is done as seldom as
-- can be, in three steps that each keep what they found:
--
--   the index   where every finished altar stands and what it is made of, by level.  Altars do
--               not move or change material, so it is made again only when the game's list of
--               altars changes (its length, or the id the next building will get), when an altar
--               that was being built is finished, and every REINDEX_FRAMES frames regardless.
--   the view    for one position of the camera: which cells of the map get which tile.  Made
--               again when the camera, the size of a layer, the index or an altar's facing or cloth
--               changes, and every VIEW_FRAMES frames regardless (that is when an altar being
--               taken apart is noticed and left to the game again).
--   each frame  the cells of the view are written, where the game put a picture: one lookup and
--               one write per altar in view.
local REINDEX_FRAMES = 600
local VIEW_FRAMES = 30

-- The game draws the level in view into main_viewport and, where the floor is open, up to
-- eight levels below it into lower_viewport[0..7] (0 = one level down).
local LOWER_LEVELS = 8

local index             -- [z] = {n=, xs=, ys=, ids=, tints=, at=}; at = place in the game's list
local index_count, index_next_id, index_age = -1, -1, 0
local unfinished = {}   -- places in the game's list of the altars still being built
local view              -- see make_view()
local generation = -1

local function index_altar(b, i, byz, unfinished)
    -- an altar still being built is drawn by the game as a construction site
    if b:getBuildStage() < b:getMaxBuildStage() then
        unfinished[#unfinished + 1] = i
        return
    end
    local z = b.z
    local level = byz[z]
    if not level then
        level = {n=0, xs={}, ys={}, ids={}, tints={}, at={}}
        byz[z] = level
    end
    local n = level.n + 1
    level.n, level.xs[n], level.ys[n], level.ids[n], level.tints[n], level.at[n] =
        n, b.centerx, b.centery, b.id, altar_tint(b), i
end

-- An altar that cannot be read keeps the game's picture and does not stop the others; the first
-- error is handed back.
local function make_index(v, count, next_id)
    local byz, first_err = {}, nil
    unfinished = {}
    for i = 0, count - 1 do
        local ok, err = pcall(index_altar, v[i], i, byz, unfinished)
        if not ok and not first_err then first_err = err end
    end
    index, index_count, index_next_id, index_age = byz, count, next_id, 0
    view = nil
    return first_err
end

-- The texture handle of the tile for an altar as it stands.  nil if the tile cannot be had;
-- false for an altar that is left to the game (it is being taken apart, or it is not where the
-- index has it).
local function altar_handle(b, id, tint)
    -- not the altar the index saw there: the game's list changed unnoticed, so index it again
    if not b or b.id ~= id then
        index_age = REINDEX_FRAMES
        return false
    end
    if b:getBuildStage() < b:getMaxBuildStage() then return false end
    return tile_handle(tint, facing_of[id] or DEFAULT, cloth_of[id] or 0)
end

local function viewport_of(depth, main, lower)
    if depth == 0 then return main end
    return lower[depth - 1]
end

-- Work out the view.  A view is {wx=, wy=, wz=, stamp=, age=, handles={}, texpos={}, levels={},
-- absent={}}; each level {depth=, dim_x=, dim_y=, n=, cell={}, tile={}} holds the cells of the
-- finished altars in view on it, each with the place in `handles` of the texture handle of its
-- tile; absent lists the depths that have altars but no filled layer to draw them in.
local function make_view(v, wx, wy, wz, main, lower)
    local vw = {wx=wx, wy=wy, wz=wz, stamp=stamp, age=0, handles={}, texpos={}, levels={}, absent={}, layers={}}
    local handles, place_of, first_err = vw.handles, {}, nil
    for depth = 0, LOWER_LEVELS do
        local at = index[wz - depth]
        if at then
            local vp = viewport_of(depth, main, lower)
            local cells = vp and vp.screentexpos_building_one
            if not cells then      -- a layer that is missing or that the game has not filled
                vw.absent[#vw.absent + 1] = depth
            else
                local dim_x, dim_y = vp.dim_x, vp.dim_y
                local lv = {depth=depth, dim_x=dim_x, dim_y=dim_y, n=0, cell={}, tile={}}
                local xs, ys, ids, tints, places = at.xs, at.ys, at.ids, at.tints, at.at
                for i = 1, at.n do
                    local sx, sy = xs[i] - wx, ys[i] - wy
                    if sx >= 0 and sx < dim_x and sy >= 0 and sy < dim_y then
                        local ok, handle = pcall(altar_handle, v[places[i]], ids[i], tints[i])
                        if ok and handle then
                            local place = place_of[handle]
                            if not place then
                                place = #handles + 1
                                handles[place], place_of[handle] = handle, place
                            end
                            local n = lv.n + 1
                            lv.n, lv.cell[n], lv.tile[n] = n, sx * dim_y + sy, place
                        elseif handle ~= false then
                            -- a tile that could not be had is asked for again next frame
                            vw.age = VIEW_FRAMES
                            if not ok and not first_err then first_err = handle end
                        end
                    end
                end
                vw.levels[#vw.levels + 1] = lv
            end
        end
    end
    return vw, first_err
end

-- Write a view's tiles into the layers; false if it no longer fits them.  Only cells the game
-- put a building picture in are touched.
local function put_view(vw, main, lower)
    local levels, layers, absent = vw.levels, vw.layers, vw.absent
    for i = 1, #absent do
        local vp = viewport_of(absent[i], main, lower)
        if vp and vp.screentexpos_building_one then return false end
    end
    for l = 1, #levels do
        local lv = levels[l]
        local vp = viewport_of(lv.depth, main, lower)
        local cells = vp and vp.screentexpos_building_one
        if not cells or vp.dim_x ~= lv.dim_x or vp.dim_y ~= lv.dim_y then return false end
        layers[l] = cells
    end
    -- (a handle's texture number is asked for every frame: the game can give it another)
    local texpos_of = dfhack.textures.getTexposByHandle
    local handles, texpos = vw.handles, vw.texpos
    for i = 1, #handles do
        local t = texpos_of(handles[i])
        texpos[i] = t and t > 0 and t or false
    end
    for l = 1, #levels do
        local lv = levels[l]
        local cells = layers[l]
        local cell, tile = lv.cell, lv.tile
        for i = 1, lv.n do
            local c = cell[i]
            local t = texpos[tile[i]]
            if t and cells[c] ~= 0 then cells[c] = t end
        end
        layers[l] = false      -- (not kept: the game may free a layer)
    end
    return true
end

local function draw_altars()
    if not template then return end
    if generation ~= GENERATION then
        index, view, generation = nil, nil, GENERATION
    end
    local g = df.global
    local v = g.world.buildings.other.OFFERING_PLACE
    local count = #v
    if count == 0 then      -- no altar built: nothing to do
        index, view = nil, nil
        return
    end
    local next_id = g.building_next_id
    index_age = index_age + 1
    local index_err
    if not index or count ~= index_count or next_id ~= index_next_id or index_age > REINDEX_FRAMES then
        index_err = make_index(v, count, next_id)
    else
        for i = 1, #unfinished do
            local b = v[unfinished[i]]
            if b:getBuildStage() >= b:getMaxBuildStage() then
                index_err = make_index(v, count, next_id)
                break
            end
        end
    end
    local gps = g.gps
    local main, lower = gps.main_viewport, gps.lower_viewport
    local wx, wy, wz = g.window_x, g.window_y, g.window_z
    local vw = view
    if vw and vw.age < VIEW_FRAMES and vw.wx == wx and vw.wy == wy and vw.wz == wz and vw.stamp == stamp then
        vw.age = vw.age + 1
        if put_view(vw, main, lower) then return end
    end
    local err
    vw, err = make_view(v, wx, wy, wz, main, lower)
    view = vw
    -- (right after it is made a view fits, unless a layer went missing in between)
    if not put_view(vw, main, lower) then view = nil end
    err = index_err or err
    if err then error(err, 0) end
end

-- ---- the game's own pictures ----------------------------------------------------------------------
--
-- Wherever the game shows an altar itself (lying in a stockpile or on the ground, the icon on a
-- sheet, in a list) it draws a picture it has put together for that kind of altar: one per
-- colour, quality and state of wear and decoration, made the first time such an altar is shown
-- and kept in the altar's item definition (graphics_info), each with the number of its texture.
-- While the map overlay is on, every one of them is given the number of this mod's front view in
-- that colour instead (the same tile the map gets), so the game draws this mod's altar in all
-- those places by itself.  The game's numbers are kept and put back when the overlay is switched
-- off and when the world is unloaded; the game makes the list afresh for the next world it
-- loads.  Nothing of this is saved.
--
-- Two more numbers of the game's are swapped and put back the same way:
--   * the altar definition's picture of an altar that is still to be built: the game's altar,
--     half clear, in the default colours.  It gets this mod's front view, half clear.
--   * the altar button of the build menu.  The game makes the menu's buttons afresh whenever
--     the menu is opened, so the button is looked up and set every frame the menu is open.
--
-- The art has one altar per colour: a worn or decorated altar looks like any other.
-- shortcut: switching ALL of DFHack's overlays off at once is not noticed (altars in stockpiles
-- keep this mod's picture until the world is unloaded), add the chairs mod's watch timer if it matters.
local ALTAR = 'ITEM_TOOL_ALTAR'
local PICTURE_FRAMES = 30     -- how often every picture is checked, new or not

-- One table for every copy of this script (see the state-change handler above), so that two
-- copies never take each other's tile for the game's picture.  orig and ours: a picture's flags
-- (or 'planned', 'menu' for the two single numbers) -> the game's texture number and the one
-- put in its place.
_G.improved_altars_pictures = _G.improved_altars_pictures or {orig={}, ours={}, n=-1, age=PICTURE_FRAMES}
local pictures = _G.improved_altars_pictures

local altar_at      -- the altar's place in the game's list of tool definitions

-- The game's altar definition (it holds the list of altar pictures); nil if it is not to be
-- had.  It is looked for (search) only when it is not where it was last: definitions are per world.
local function altar_def(search)
    local tools = df.global.world.raws.itemdefs.tools
    local def = altar_at and altar_at < #tools and tools[altar_at]
    if def and def.id == ALTAR then return def end
    altar_at = nil
    if not search then return nil end
    for i = 0, #tools - 1 do
        if tools[i].id == ALTAR then
            altar_at = i
            return tools[i]
        end
    end
end

-- One texture number of the game's, holder[field], gets the tile's; the game's is kept under name.
local function swap_one(name, holder, field, handle)
    local want = handle and dfhack.textures.getTexposByHandle(handle)
    local now = holder[field]
    if not want or want <= 0 or now == want then return end
    if now ~= pictures.ours[name] then pictures.orig[name] = now end
    holder[field], pictures.ours[name] = want, want
end

-- The build menu's altar button; nil when the menu does not hold one now.
local function menu_button()
    local pages = df.global.game.main_interface.construction.page
    for j = 0, #pages - 1 do
        local buttons = pages[j].bb_button
        for i = 0, #buttons - 1 do
            if buttons[i].type == df.building_type.OfferingPlace then return buttons[i] end
        end
    end
end

-- Give every picture this mod's front view with the red cloth.  A picture's colour is in its
-- flags, as the tint key the tiles go by.  A picture whose tile cannot be had keeps the game's.
local function swap_pictures(def, v, count)
    local orig, ours = pictures.orig, pictures.ours
    local texpos_of = dfhack.textures.getTexposByHandle
    pictures.n, pictures.age = count, 0
    swap_one('planned', def, 'texpos_planned_bld', tile_handle(0, FRONT, 0, true))
    for i = 0, count - 1 do
        local p = v[i]
        local flags = p.flags
        local handle = tile_handle(flags.color_index, FRONT, 0)
        local want = handle and texpos_of(handle)
        if want and want > 0 then
            local now = p.texpos
            if now ~= want then
                local key = flags.whole
                -- (ours under an older number: the tile was painted again; else the game's own)
                if now ~= ours[key] then orig[key] = now end
                p.texpos, ours[key] = want, want
            end
        end
    end
end

-- Put the game's texture numbers back, where a picture still holds ours.
function restore_pictures()
    local orig, ours = pictures.orig, pictures.ours
    pictures.orig, pictures.ours, pictures.n = {}, {}, -1
    if next(ours) == nil then return end
    local function put_back(key, holder, field)
        if holder and ours[key] and holder[field] == ours[key] and orig[key] then holder[field] = orig[key] end
    end
    put_back('menu', menu_button(), 'texpos')
    local def = altar_def(true)
    put_back('planned', def, 'texpos_planned_bld')
    local v = def and def.graphics_info
    for i = 0, (v and #v or 0) - 1 do put_back(v[i].flags.whole, v[i], 'texpos') end
end

-- Each frame: the list is gone through when it has grown (a kind of altar shown for the first
-- time) and every PICTURE_FRAMES frames (the game or DFHack may have given a texture a new number);
-- the build menu's button is set whenever the menu is open.
local function keep_pictures()
    if not template then return end
    if df.global.game.main_interface.bottom_mode_selected == df.main_bottom_mode_type.BUILDING then
        local button = menu_button()
        if button then swap_one('menu', button, 'texpos', tile_handle(0, FRONT, 0)) end
    end
    pictures.age = pictures.age + 1
    local due = pictures.age >= PICTURE_FRAMES
    local def = altar_def(due)
    if not def then
        if due then pictures.age = 0 end
        return
    end
    local v = def.graphics_info
    local count = #v
    if due or count ~= pictures.n then swap_pictures(def, v, count) end
end

ImprovedAltarsMapOverlay = defclass(ImprovedAltarsMapOverlay, overlay.OverlayWidget)
ImprovedAltarsMapOverlay.ATTRS{
    desc='Draws altars from the Improved Altars art, turned as set on their sheets.',
    default_enabled=true,
    viewscreens='dwarfmode',
    frame={w=0, h=0},
}

-- Told by DFHack when this overlay is switched off: the game's pictures go back at once.
ImprovedAltarsMapOverlay.overlay_ondisable = function() pcall(restore_pictures) end

local draw_failed, pictures_failed = false, false

function ImprovedAltarsMapOverlay:onRenderFrame(dc, rect)
    ImprovedAltarsMapOverlay.super.onRenderFrame(self, dc, rect)
    local kept, kept_err = pcall(keep_pictures)
    local ok, err = pcall(draw_altars)
    -- say so once, not sixty times a second
    if not kept and not pictures_failed then
        pictures_failed = true
        dfhack.printerr('improved-altars: could not replace the game\'s altar pictures: ' .. tostring(kept_err))
    end
    if not ok and not draw_failed then
        draw_failed = true
        dfhack.printerr('improved-altars: drawing failed: ' .. tostring(err))
    end
end

-- ---- the sheet control ----------------------------------------------------------------------
--
-- Two buttons sit after the altar's name in the view sheet title: the turn button, a circle
-- with an arrow, and the cloth button, a small banner in the colour of the altar's cloth:
--
--   Granite altar  @ V
--
-- Clicking the first turns the altar a quarter: front view <-> turned view.  Clicking the second
-- opens the cloth window (below), and closes it again.
--
-- The widget redraws the title from its first character, so what the game wrote there is
-- covered. The sheet is a fixed width anchored to the right edge of the screen and the title
-- always starts 90 columns from that edge, so the widget is anchored there. (A negative overlay
-- x anchors the widget's right edge: x = -(r + 1) where r is the gap to the screen edge.)

local PEN_LIT  = dfhack.pen.parse{fg=COLOR_LIGHTGREEN, bg=COLOR_BLACK}
local PEN_NAME = dfhack.pen.parse{fg=COLOR_WHITE, bg=COLOR_BLACK}
local TITLE_COL = 90      -- first character of the title is this many columns from the right edge
local GAP = 2             -- blank columns between the name and the turn button
local CLOTH_DX = GAP + 2  -- the cloth button: one blank column after the turn button
-- The game gives the title 38 columns, up to the rename button.  The name is cut so that the
-- buttons always end inside them, whatever the altar has been named.
local WIDTH = 38
local MAX_TITLE = WIDTH - CLOTH_DX - 1

-- The button's art: one 8x12 interface cell (the chairs mod's turn button).  Without the file
-- (or in a text-mode game) the button falls back to a character.  Dynamic range, like the tiles.
local turn_handles = dfhack.textures.loadTileset(DATA .. 'turn.png', 8, 12)

local function turn_pen()
    local texpos = turn_handles and turn_handles[1] and dfhack.textures.getTexposByHandle(turn_handles[1])
    if texpos and texpos > 0 then
        return dfhack.pen.parse{tile=texpos, ch='o', fg=PEN_LIT.fg, bg=COLOR_BLACK}
    end
    return PEN_LIT
end

-- The cloth button's art, one interface cell: a banner in the cloth's shades (a-e as in the
-- altar's template), painted once per cloth and kept with the tiles.  The light grey outline (o)
-- keeps a black cloth in sight on the dark sheet.
local BANNER = {
    '........',
    'oooooooo',
    'oeeeeeeo',
    'oddddddo',
    'oddddddo',
    'oddddddo',
    'oddddddo',
    'occcccco',
    'occoocco',
    'oco..oco',
    'oo....oo',
    '........',
}
local BANNER_OUTLINE = 0xffb8b0b0

local function cloth_pen(cloth)
    local handle = tile_handles[-1 - cloth]
    if not handle then
        local px, shades = {}, cloth_shades(cloth)
        for y, row in ipairs(BANNER) do
            for x = 1, 8 do
                px[(y - 1) * 8 + x] = row:byte(x) == ('o'):byte() and BANNER_OUTLINE
                    or shades[row:byte(x) - ('a'):byte() + 1] or 0
            end
        end
        handle = dfhack.textures.createTile(px, 8, 12)
        if handle and handle ~= 0 then tile_handles[-1 - cloth] = handle end
    end
    local texpos = handle and handle ~= 0 and dfhack.textures.getTexposByHandle(handle)
    if texpos and texpos > 0 then
        return dfhack.pen.parse{tile=texpos, ch='c', fg=PEN_LIT.fg, bg=COLOR_BLACK, keep_lower=true}
    end
    return PEN_LIT
end

local function selected_altar()
    local b = dfhack.gui.getSelectedBuilding(true)
    if b and b._type == df.building_offering_placest then return b end
end

-- the name, capitalised as the title shows it
local function base_name(b)
    local str = df.new('string')
    b:getName(str)
    local name = str.value
    df.delete(str)
    return name:sub(1, 1):upper() .. name:sub(2, MAX_TITLE)
end

-- ---- the cloth window ----------------------------------------------------------------------------
--
-- Three sliders for the cloth of the altar whose sheet is open:
--
--   Hue        ---------#--------------------------
--   Saturation ------###---------------------------
--   Brightness ---------------###------------------
--   V  Default red                            Done
--
-- A slider is moved by a click on it, or by holding the mouse button and dragging.  The altar
-- on the map and its icon on the sheet change as it moves; there is nothing to confirm.  The
-- window keeps nothing itself: it reads and sets the cloth of the selected altar, and closes
-- when no altar's sheet is open any more.
local TRACK_W = 36                  -- a slider's width in columns: a whole number of its places
local PEN_TRACK = dfhack.pen.parse{fg=COLOR_DARKGREY, bg=COLOR_BLACK}

-- Give the selected altar's cloth another place on one slider (1 hue, 2 saturation, 3 brightness).
local function set_cloth_place(slider, place)
    local b = selected_altar()
    if not b then return end
    local at = {cloth_places(get_cloth(b.id))}
    if at[slider] == place then return end      -- (so a click on the red's own place keeps the red)
    at[slider] = place
    -- (the red's own places are the art's red, however the sliders got there)
    local red = at[1] == RED_AT[1] and at[2] == RED_AT[2] and at[3] == RED_AT[3]
    set_cloth(b.id, red and 0 or 1 + (at[1] * STEPS + at[2]) * STEPS + at[3])
end

ClothSlider = defclass(ClothSlider, widgets.Widget)
ClothSlider.ATTRS{
    slider=DEFAULT_NIL,     -- 1 hue, 2 saturation, 3 brightness
    places=DEFAULT_NIL,
}

-- The mouse's column, which may be left or right of the slider, to the nearest place.
function ClothSlider:follow_mouse()
    local x = self.frame_body:localXY(dfhack.screen.getMousePos())
    if not x then return end
    set_cloth_place(self.slider, math.max(0, math.min(self.places - 1, x // (TRACK_W // self.places))))
end

function ClothSlider:onInput(keys)
    if not keys._MOUSE_L or not self:getMousePos() then return false end
    self.held = true
    self:follow_mouse()
    return true
end

function ClothSlider:onRenderBody(dc)
    if self.held then
        if df.global.enabler.mouse_lbut_down == 0 then self.held = false else self:follow_mouse() end
    end
    local b = selected_altar()
    local w = TRACK_W // self.places
    dc:seek(0, 0):string(string.char(196):rep(TRACK_W), PEN_TRACK)
    if b then
        dc:seek(select(self.slider, cloth_places(get_cloth(b.id))) * w, 0):string(string.char(219):rep(w), PEN_LIT)
    end
end

ClothWindow = defclass(ClothWindow, widgets.Window)
ClothWindow.ATTRS{
    frame_title='Altar cloth',
    -- under the sheet's title, clear of the altar's icon
    frame={w=TRACK_W + 15, h=9, r=TITLE_COL - TRACK_W - 15, t=9},
    resizable=false,
}

function ClothWindow:init()
    local views = {}
    for i, label in ipairs{'Hue', 'Saturation', 'Brightness'} do
        views[#views + 1] = widgets.Label{frame={l=0, t=i - 1}, text=label}
        views[#views + 1] = ClothSlider{frame={l=11, t=i - 1, w=TRACK_W, h=1}, slider=i, places=i == 1 and HUES or STEPS}
    end
    views[#views + 1] = widgets.Label{frame={l=3, t=4, w=11},
        text={{text='Default red', pen=PEN_LIT}},
        on_click=function() local b = selected_altar() if b then set_cloth(b.id, 0) end end}
    views[#views + 1] = widgets.Label{frame={r=0, t=4, w=4},
        text={{text='Done', pen=PEN_LIT}},
        on_click=function() self.parent_view:dismiss() end}
    self:addviews(views)
end

function ClothWindow:onRenderBody(dc)
    local b = selected_altar()
    if b then dc:seek(0, 4):char('c', cloth_pen(get_cloth(b.id))) end
end

ClothScreen = defclass(ClothScreen, gui.ZScreen)
ClothScreen.ATTRS{focus_path='improved-altars/cloth', initial_pause=false}   -- (a colour is no reason to stop the game)

function ClothScreen:init()
    self:addviews{ClothWindow{}}
end

function ClothScreen:onRenderFrame(dc, rect)
    ClothScreen.super.onRenderFrame(self, dc, rect)
    if not selected_altar() then self:dismiss() end
end

-- One window for every copy of this script.
function toggle_cloth_window()
    local open = _G.improved_altars_cloth_window
    if open and open:isActive() then
        open:dismiss()
    else
        _G.improved_altars_cloth_window = ClothScreen{}:show()
    end
end

ImprovedAltarsOverlay = defclass(ImprovedAltarsOverlay, overlay.OverlayWidget)
ImprovedAltarsOverlay.ATTRS{
    desc='Puts a turn button and a cloth colour button in the title of altar view sheets (cosmetic).',
    default_pos={x=-(TITLE_COL - WIDTH + 1), y=7},
    default_enabled=true,
    viewscreens='dwarfmode/ViewSheets/BUILDING/OfferingPlace',
    frame={w=WIDTH, h=1},
}

function ImprovedAltarsOverlay:init()
    self.name = ''
end

-- An error in the sheet widget is reported once and costs that frame's button or that click,
-- not every overlay drawn after this one.
local sheet_failed = false
local function sheet_guard(ok, ...)
    if ok then return ... end
    if not sheet_failed then
        sheet_failed = true
        dfhack.printerr('improved-altars: the sheet button failed: ' .. tostring((...)))
    end
end

function ImprovedAltarsOverlay:onInput(keys)
    return sheet_guard(pcall(self.handle_input, self, keys))
end

function ImprovedAltarsOverlay:handle_input(keys)
    if keys._MOUSE_L then
        local x, y = self:getMousePos()
        local b = x and y == 0 and selected_altar()
        -- the turn button is the first column after the name and the gap
        if b and x == #self.name + GAP then
            set_facing(b.id, (get_facing(b.id) + 1) % FACINGS)
            return true
        end
        if b and x == #self.name + CLOTH_DX then
            toggle_cloth_window()
            return true
        end
    end
    return ImprovedAltarsOverlay.super.onInput(self, keys)
end

function ImprovedAltarsOverlay:onRenderBody(dc)
    -- the name, then blanks under the buttons
    dc:seek(0, 0):string(self.name, PEN_NAME):string((' '):rep(CLOTH_DX + 1), PEN_NAME)
    dc:seek(#self.name + GAP, 0):char('o', turn_pen())
    dc:seek(#self.name + CLOTH_DX, 0):char('c', cloth_pen(self.cloth or 0))
end

-- The game draws the building's icon left of the title as one map-size tile anchored over a
-- block of ICON_W x ICON_H interface cells (gps.screentexpos_anchored) that ends ICON_GAP cells
-- before the name.  Putting our tile's texpos in those cells swaps the picture and leaves the
-- placement to the game.  Only a block the game filled is touched, so a sheet laid out some
-- other way is left as it is.  (The icon of the altar item on the Items tab is one of the
-- game's own pictures, see above.)
--
-- The same picture is on the sheet's tab at the panel's right edge, in the columns that start
-- TAB_DX cells after the name; with several sheets open the tabs are one under the other.
-- Every cell there that holds the picture the title's icon had gets our tile too.
-- shortcut: the tab of another altar's sheet shows this altar's colour and facing, give each
-- its own if anybody notices.
local ICON_W, ICON_H, ICON_GAP, TAB_DX = 5, 3, 2, 53

local function swap_icon(b, name_x, name_y)
    local g = df.global.gps
    local x, y = name_x - ICON_GAP - ICON_W, name_y - 1
    if x < 0 or y < 0 or x + ICON_W > g.dimx or y + ICON_H > g.dimy then return end
    -- the altar as it stands
    local handle = template and tile_handle(altar_tint(b), get_facing(b.id), get_cloth(b.id))
    local texpos = handle and dfhack.textures.getTexposByHandle(handle)
    if not texpos or texpos <= 0 then return end
    local cells = g.screentexpos_anchored
    for cx = x, x + ICON_W - 1 do
        for cy = y, y + ICON_H - 1 do
            if cells[cx * g.dimy + cy] == 0 then return end
        end
    end
    local game_icon = cells[x * g.dimy + y]
    for cx = x, x + ICON_W - 1 do
        for cy = y, y + ICON_H - 1 do
            cells[cx * g.dimy + cy] = texpos
        end
    end
    for cx = name_x + TAB_DX, math.min(name_x + TAB_DX + ICON_W, g.dimx) - 1 do
        for cy = 0, g.dimy - 1 do
            if cells[cx * g.dimy + cy] == game_icon then cells[cx * g.dimy + cy] = texpos end
        end
    end
end

function ImprovedAltarsOverlay:render(dc)
    sheet_guard(pcall(self.draw, self, dc))
end

function ImprovedAltarsOverlay:draw(dc)
    local b = selected_altar()
    if not b then return end
    self.name, self.cloth = base_name(b), get_cloth(b.id)
    ImprovedAltarsOverlay.super.render(self, dc)
    -- an altar still being built is drawn by the game on the map, so in the sheet too
    if b:getBuildStage() >= b:getMaxBuildStage() then
        swap_icon(b, self.frame_body.x1, self.frame_body.y1)
    end
end

OVERLAY_WIDGETS = { sheet = ImprovedAltarsOverlay, map = ImprovedAltarsMapOverlay }

-- For test/run_tests.lua only.
internal = {paint_tile=paint_tile, material_tint=material_tint, draw_altars=draw_altars,
            keep_pictures=keep_pictures, restore_pictures=restore_pictures,
            cloth_shades=cloth_shades, cloth_places=cloth_places, set_cloth_place=set_cloth_place,
            RED=RED, LAST_CLOTH=LAST_CLOTH, HUES=HUES, STEPS=STEPS}
