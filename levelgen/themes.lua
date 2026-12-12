-- levelgen/themes.lua - What a hole is like: a theme changes which rooms
-- come up more often, the materials after the rooms are built, and the
-- colour of the cave wall behind (src/backdrop.lua, from the level's
-- `theme`). So holes in a row don't all look and play the same.
--
--   course    the sunken golf course, the first biome (and the lessons): a
--             resort that fell into a sinkhole. Fairway turf on the floors
--             (the ball lands dead and rolls true), old flags, golf carts to
--             knock about, more bunkers and water hazards
--   classic   as built
--   desert    sandy floors (dune patches, no grass), more bunkers and hoppers
--   ice       frozen ponds (a crust of ice on the water), icy patches on the
--             floors, more ponds
--   volcanic  burnt floors (no grass), small lava puddles in the floor, more
--             lava rooms
--   bog       a peat bog: mud on the floors, gas bubbling up from vents in
--             it and gathered under the ceilings - fire, lava or a blast
--             lights it (src/gas.lua); more water rooms
--   salt      the salt mine: the rock around the chambers is rock salt, and
--             water dissolves it (src/salt.lua) - a barrel of water or the
--             water ball digs a way; more ponds and lakes
--   glass     the glassworks: lava has crusted over with glass (a bridge you
--             can roll on - a heavy or fast ball breaks through), glass under
--             the sand and in the walls; more lava and sand rooms
--
-- Designed cells (keep) are never changed; nothing changes near the tee or
-- the hole.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Themes = {}

Themes.LIST = { "classic", "desert", "ice", "volcanic", "glass", "bog", "salt" } -- (picked at random, deeper down)
Themes.FIRST = "course" -- the first biome: the lessons and the first holes
-- what each is about, in a few words (the choice between two)
Themes.BLURB = {
    classic = "plain caves", desert = "sandy floors, bunkers", ice = "slippery ice, frozen ponds",
    volcanic = "lava everywhere", glass = "glass over lava - don't land hard", bog = "mud and gas that burns",
    salt = "salt walls that water dissolves", course = "fairways, carts, sprinklers",
}
Themes.TITLE = { course = "THE SUNKEN COURSE", classic = "THE CAVES", desert = "SAND CAVES", ice = "ICE CAVES", volcanic = "FIRE CAVES", glass = "THE GLASSWORKS", bog = "THE BOG", salt = "THE SALT MINE" }

-- The air's temperature in a biome (°C; the levels without one: 15). Below
-- zero water freezes (src/frost.lua) - the rule reads the temperature, not
-- the biome.
Themes.TEMPERATURE = { ice = -8 }
function Themes.temperature(theme) return Themes.TEMPERATURE[theme or ""] or 15 end

-- room name -> weight multiplier (levelgen/course.lua)
Themes.ROOMS = {
    course = { ["timber loft"] = 0.5, ["timber barricade"] = 0.5, ["lava river"] = 0.2, ["gas dome"] = 0.3, ["glass floor"] = 0.4, ["ice bridge"] = 0.3, ["frozen dam"] = 0.2, ["glass hopper"] = 0.3, ["glass wall"] = 0.3, bunker = 3, pond = 2.5, lake = 1.5, corridor = 1.5, cavern = 1.5, ["lava pit"] = 0.2, dam = 0.2, ["sand hopper"] = 0.3, vault = 0.5 },
    desert = { cavern = 3, corridor = 0.3, climb = 0.5, drop = 0.6, ["timber loft"] = 1.5, ["timber barricade"] = 1.5, ["glass floor"] = 1.5, ["lava river"] = 0.5, ["gas dome"] = 0.3, bunker = 3, ["sand hopper"] = 3, pond = 0.3, dam = 0.3, ["lava pit"] = 0.5, ["glass hopper"] = 1.5, ["frozen dam"] = 0.2, ["ice bridge"] = 0.3 },
    -- (no dam in the ice caves: its water would freeze in the outflow and
    -- block it before it reached the lava)
    ice = { drop = 3, chasm = 3, corridor = 0.4, cavern = 0.6, slide = 3, ["timber loft"] = 0.5, ["timber barricade"] = 0.7, ["snow slope"] = 3, ["lava river"] = 0.3, ["gas dome"] = 0.3, ["glass floor"] = 0.5, pond = 3, dam = 0, ["lava pit"] = 0.3, ["sand hopper"] = 0.5, ["ice bridge"] = 3, ["frozen dam"] = 1.5 },
    volcanic = { ["timber loft"] = 0.7, ["timber barricade"] = 0.5, ["steam chimney"] = 2.5, ["lava river"] = 3, ["gas dome"] = 1.5, ["glass floor"] = 1, ["lava pit"] = 3, dam = 2, pond = 0.4, bunker = 0.5, cavern = 1.5, ["frozen dam"] = 1.5, ["ice bridge"] = 0.4 },
    salt = { corridor = 2.5, fork = 2, drop = 1.5, climb = 1.5, cavern = 0.5, ["timber loft"] = 2, ["timber barricade"] = 2.5, ["salt plug"] = 3, ["glass floor"] = 0.5, ["gas dome"] = 0.5, pond = 2, lake = 1.5, siphon = 1.5, ["rock wall"] = 1.5, dam = 1.5, ["lava pit"] = 0.4 },
    bog = { ["timber loft"] = 1.5, ["timber barricade"] = 1, ["steam chimney"] = 1, ["gas dome"] = 4, ["lava river"] = 0.5, ["glass floor"] = 0.3, pond = 2, lake = 2, siphon = 2, cavern = 1.5, ["lava pit"] = 0.7, bunker = 0.5, ["sand hopper"] = 0.3 },
    glass = { ["timber loft"] = 0.6, ["steam chimney"] = 1, ["glass floor"] = 4, ["lava river"] = 2, ["gas dome"] = 0.4, ["lava pit"] = 2.5, bunker = 2, ["sand hopper"] = 2, dam = 0.3, pond = 0.5, lake = 0.5,
              ["glass hopper"] = 3, ["glass wall"] = 3, ["ice bridge"] = 1.5 },
}

-- A theme for hole i of a run with this seed: holes before `from` (the
-- lessons) classic; then the holes go in stretches of `per` holes with the
-- same theme (one biome), the next stretch always a different one
function Themes.pick(seed, i, from, per)
    from, per = from or 1, per or 1
    if i < from then return Themes.FIRST end
    local act = math.floor((i - from) / per)
    local rng = love.math.newRandomGenerator(seed * 31 + act * 7)
    local prev = act > 0 and Themes.pick(seed, i - per, from, per) or nil
    for _ = 1, 10 do
        local t = Themes.LIST[rng:random(1, #Themes.LIST)]
        if t ~= prev then return t end
    end
    return "classic"
end

local function solid(t) return t == T.STONE or t == T.DIRT or t == T.SAND or t == T.ICE end

-- Floor cells: solid with air above. Calls fn(x, y, i) for each that is
-- free to change (not designed, far from the tee and the hole)
local function eachFloor(grid, keep, result, fn)
    local w = grid.w
    local away = {}
    if result.start then away[#away + 1] = result.start end
    if result.hole then away[#away + 1] = result.hole end
    for y = 1, grid.h - 2 do
        for x = 1, w - 2 do
            local i = y * w + x + 1
            if not keep[i] and solid(grid.cells[i]) and grid.cells[i - w] == T.EMPTY then
                local ok = true
                for _, a in ipairs(away) do
                    if math.abs(a.x - x) < 9 and math.abs(a.y - y) < 9 then ok = false end
                end
                if ok then fn(x, y, i) end
            end
        end
    end
end

local function noise(x, seed) return love.math.noise(x * 0.09 + seed, seed * 0.37) end

local PASS = {}

-- Dunes: the floors are sand on top (a cell or two), and on them dunes -
-- long gentle backs rising with the wind, a steep face down from the crest
-- (the wind's way: Themes.DUNE_DIR), as high as 7 cells, never more than a
-- third of the air over them (a low way isn't silted up)
Themes.DUNE_DIR = 1
function PASS.desert(grid, keep, rng, result)
    local seed = rng:random() * 100
    local w = grid.w
    local n, dunes = 0, 0
    local L = 22 + rng:random() * 14 -- a dune's length in cells
    eachFloor(grid, keep, result, function(x, y, i)
        if grid.cells[i] == T.DIRT then
            grid.cells[i] = T.SAND
            if grid.cells[i + w] == T.DIRT and noise(x, seed + 5) > 0.35 then grid.cells[i + w] = T.SAND end
            n = n + 1
        end
        if not (grid.cells[i] == T.SAND or grid.cells[i] == T.DIRT or grid.cells[i] == T.STONE) then return end
        -- its height here: a sawtooth along x (gentle back, steep face), how
        -- high it gets changing slowly
        local ph = (x * Themes.DUNE_DIR + noise(x * 0.3, seed + 9) * 12) / L
        local f = ph - math.floor(ph)
        local shape = f < 0.78 and f / 0.78 or (1 - f) / 0.22
        local amp = love.math.noise(x * 0.02 + seed, seed * 0.7) -- 0..1
        local height = math.floor(shape * amp * 8 - 1)
        if height <= 0 then return end
        local air = 0
        while air < 40 and grid:get(x, y - 1 - air) == T.EMPTY do air = air + 1 end
        height = math.min(height, math.floor(air / 3))
        for k = 1, height do
            local j = (y - k) * w + x + 1
            if keep[j] or grid.cells[j] ~= T.EMPTY then break end
            grid.cells[j] = T.SAND
            dunes = dunes + 1
        end
    end)
    return { sand = n, dunes = dunes }
end

-- What a biome does to a level's shape (Run.holeParams, after the flavour):
-- the desert's levels are long and wide open - one long row of big rooms,
-- no tall stretched ones
Themes.SHAPE = {
    -- the glassworks: big halls (the furnace floors), open, some tall
    glass = function(p)
        p.openness = 0.95
        p.bigRoom = math.max(p.bigRoom or 0, 0.8)
        p.roomWidth = math.min(2.0, (p.roomWidth or 1.3) + 0.2)
        p.stretch = 0.5
    end,
    -- the salt mine: galleries and shafts - short rows, more of them, lower
    salt = function(p)
        p.layout = "snake"
        p.width = math.min(p.width or 260, 170)
        p.openness = 0.6
        p.stretch = 0
        p.bigRoom = 0
    end,
    -- the bog: low, wide, winding - no tall rooms
    bog = function(p)
        p.layout = "snake"
        p.openness = 0.65
        p.height = math.min(p.height or 130, 115)
        p.roomWidth = math.min(2.0, (p.roomWidth or 1.3) + 0.2)
        p.stretch = 0
        p.bigRoom = 0
    end,
    -- the fire caves go up: the level climbs, tall rooms, lava below
    volcanic = function(p)
        if (p.stage or 99) > 3 then p.climb = true end -- (the first levels of a run stay plain)
        if p.layout == "long" or p.layout == "descent" then p.layout = "snake" end
        p.width = math.min(p.width or 260, 220) -- (rows: something to climb)
        p.stretch = 0.6
        p.stretchRows = { 8, 16 }
    end,
    -- the ice caves go down: deep, steep, tall rooms, slides
    ice = function(p)
        p.layout, p.width = "descent", 130
        p.climb = false
        p.stretch = 0.7
        p.stretchRows = { 10, 20 }
    end,
    desert = function(p)
        p.layout, p.width = "long", 4000
        p.openness = 1
        p.roomWidth = math.min(2.2, (p.roomWidth or 1.3) + 0.35)
        p.stretch = 0
        p.bigRoom = math.max(p.bigRoom or 0, 0.6)
    end,
}
function Themes.shape(p)
    local f = p.theme and Themes.SHAPE[p.theme]
    if f then f(p) end
end

-- ponds freeze over (their top row of water), icy patches on the floors
function PASS.ice(grid, keep, rng, result)
    local seed = rng:random() * 100
    local w, frozen, icy = grid.w, 0, 0
    for y = 1, grid.h - 2 do
        for x = 1, w - 2 do
            local i = y * w + x + 1
            if not keep[i] and grid.cells[i] == T.WATER and grid.cells[i - w] == T.EMPTY then
                grid.cells[i] = T.ICE
                frozen = frozen + 1
            end
        end
    end
    eachFloor(grid, keep, result, function(x, y, i)
        if noise(x, seed) > 0.55 and (grid.cells[i] == T.DIRT or grid.cells[i] == T.STONE) then
            grid.cells[i] = T.ICE
            icy = icy + 1
        end
    end)
    -- snow drifts on most floors (1-4 cells deep, deeper where the noise
    -- says so), not on the frozen ponds
    local drifts = {}
    eachFloor(grid, keep, result, function(x, y, i)
        local n = noise(x, seed + 7)
        -- (not on a frozen pond: ice with water under it)
        if n > 0.22 and not (grid.cells[i] == T.ICE and grid.cells[i + w] == T.WATER) then
            drifts[#drifts + 1] = { i = i, depth = n > 0.6 and 4 or (n > 0.46 and 3 or (n > 0.34 and 2 or 1)) }
        end
    end)
    local snow = 0
    for _, d in ipairs(drifts) do
        for k = 1, d.depth do
            local j = d.i - k * w
            if j < 1 or keep[j] or grid.cells[j] ~= T.EMPTY then break end
            -- (leave head room: no drift fills a low passage)
            local free = 0
            for m = 1, 5 do if grid.cells[j - m * w] == T.EMPTY then free = free + 1 end end
            if free < 5 then break end
            grid.cells[j] = T.SNOW
            snow = snow + 1
        end
    end
    return { frozen = frozen, icy = icy, snow = snow }
end

-- burnt floors (dirt on top turns to stone: no grass), lava puddles in the floor
function PASS.volcanic(grid, keep, rng, result)
    local w = grid.w
    local burnt, puddles = 0, 0
    local spots = {}
    eachFloor(grid, keep, result, function(x, y, i)
        if grid.cells[i] == T.DIRT then grid.cells[i] = T.STONE; burnt = burnt + 1 end
        spots[#spots + 1] = { x, y }
    end)
    -- a puddle: 3-5 floor cells in a row, dug 2 deep, lava at the bottom,
    -- lined with stone so it eats nothing
    local want = math.floor(#spots / 120)
    for _ = 1, want * 3 do
        if puddles >= want or #spots == 0 then break end
        local s = spots[rng:random(1, #spots)]
        local x0, y = s[1], s[2]
        local len = rng:random(3, 5)
        local ok = true
        for x = x0 - 1, x0 + len do
            local i = y * w + x + 1
            if x < 1 or x >= w - 1 or keep[i] or not solid(grid.cells[i]) or grid.cells[i - w] ~= T.EMPTY
               or not solid(grid.cells[i + w]) or not solid(grid.cells[i + 2 * w]) then ok = false end
        end
        if ok then
            for x = x0 - 1, x0 + len do
                local i = y * w + x + 1
                grid.cells[i + 2 * w] = T.STONE
                if x >= x0 and x < x0 + len then
                    grid.cells[i] = T.EMPTY
                    grid.cells[i + w] = T.LAVA
                    keep[i], keep[i + w] = true, true
                else
                    grid.cells[i + w] = T.STONE
                end
            end
            puddles = puddles + 1
        end
    end
    return { burnt = burnt, puddles = puddles }
end

-- the sunken course: fairway turf on the floors, old flags in it, golf carts
function PASS.course(grid, keep, rng, result)
    local w = grid.w
    local seed = rng:random() * 100
    local turf = 0
    local spots = {}
    eachFloor(grid, keep, result, function(x, y, i)
        local t = grid.cells[i]
        if (t == T.DIRT or t == T.STONE) and noise(x, seed) > 0.22 then
            grid.cells[i] = T.TURF
            if grid.cells[i + w] == T.STONE then grid.cells[i + w] = T.DIRT end -- (earth under the turf)
            turf = turf + 1
            spots[#spots + 1] = { x, y }
        end
    end)
    -- a flat stretch of floor with air above: for a cart or a flag
    local function flat(x, y, len, air)
        for dx = 0, len - 1 do
            local i = y * w + x + dx + 1
            if x + dx >= w - 1 or grid.cells[i] ~= T.TURF then return false end
            for dy = 1, air do if grid.cells[i - dy * w] ~= T.EMPTY then return false end end
        end
        return true
    end
    result.carts, result.flags = result.carts or {}, result.flags or {}
    local tries = 0
    -- (a cart now and then, not in every hole: one is a find, more are clutter)
    local wantCarts = (#spots >= 80 and rng:random() < 0.35) and 1 or 0
    while #result.carts < wantCarts and tries < 60 and #spots > 0 do
        tries = tries + 1
        local s = spots[rng:random(1, #spots)]
        if flat(s[1], s[2], 6, 4) then
            result.carts[#result.carts + 1] = { x = (s[1] + 3) * 10, y = s[2] * 10 - 12 }
        end
    end
    -- sprinklers by the bunkers: on the turf 3-6 cells from the sand, spraying at it
    result.sprinklers = result.sprinklers or {}
    for _, s in ipairs(spots) do
        if #result.sprinklers >= 2 then break end
        local x, y = s[1], s[2]
        for _, dir in ipairs({ 1, -1 }) do
            local hit = false
            for d = 4, 8 do
                local i = y * w + x + dir * d + 1
                if grid.cells[i] == T.SAND or grid.cells[i + w] == T.SAND then hit = true end
            end
            if hit and flat(x, y, 1, 4) and rng:random() < 0.3 then
                local near = false
                for _, o in ipairs(result.sprinklers) do if math.abs(o.x - x) < 20 then near = true end end
                if not near then result.sprinklers[#result.sprinklers + 1] = { x = x, y = y - 1, dir = dir } end
                break
            end
        end
    end
    -- (no old flags: the only flag in a hole is the one at the goal)
    -- old irrigation pipes in the rock under the fairway: 3-5 cells down,
    -- level runs of 12-30 cells through rock only (a blast bursts them)
    result.pipes = result.pipes or {}
    tries = 0
    while #result.pipes < 2 and tries < 80 and #spots > 0 do
        tries = tries + 1
        local s = spots[rng:random(1, #spots)]
        local y = s[2] + rng:random(3, 5)
        local len = rng:random(12, 30)
        local x0 = s[1] - math.floor(len / 2)
        local ok = x0 > 1 and x0 + len < w - 1 and y < grid.h - 2
        if ok then
            for x = x0, x0 + len - 1 do
                local i = y * w + x + 1
                local t = grid.cells[i]
                if keep[i] or not (t == T.STONE or t == T.DIRT) then ok = false; break end
            end
        end
        if ok then
            local cells = {}
            for x = x0, x0 + len - 1 do
                grid.cells[y * w + x + 1] = T.PIPE
                cells[#cells + 1] = x; cells[#cells + 1] = y
            end
            result.pipes[#result.pipes + 1] = { cells = cells }
        end
    end
    return { turf = turf, carts = #result.carts, flags = #result.flags, sprinklers = #result.sprinklers, pipes = #result.pipes }
end

-- the salt mine: the earth around the chambers is rock salt (designed
-- cells stay), water barrels here and there to dissolve it with
function PASS.salt(grid, keep, rng, result)
    local w = grid.w
    local seed = rng:random() * 100
    local salt = 0
    local function wet(x, y)
        for dy = -2, 2 do
            for dx = -2, 2 do
                local t = grid.cells[(y + dy) * w + x + dx + 1]
                if t == T.WATER or t == T.SPRAY_WATER then return true end
            end
        end
        return false
    end
    for y = 1, grid.h - 2 do
        for x = 1, w - 2 do
            local i = y * w + x + 1
            -- (all the earth round the galleries is rock salt - not flecks of it)
            if grid.cells[i] == T.DIRT and not keep[i]
               and not wet(x, y) then -- (ponds keep their banks: they'd drain into the salt)
                grid.cells[i] = T.SALT
                salt = salt + 1
            end
        end
    end
    -- water barrels on the floors, more of them than elsewhere
    result.barrels = result.barrels or {}
    local spots = {}
    eachFloor(grid, keep, result, function(x, y, i)
        if grid.cells[i - w] == T.EMPTY and grid.cells[i - 2 * w] == T.EMPTY and grid.cells[i - 3 * w] == T.EMPTY then
            spots[#spots + 1] = { x, y }
        end
    end)
    local barrels = 0
    for _ = 1, 3 do
        if #spots == 0 then break end
        local s = spots[rng:random(1, #spots)]
        result.barrels[#result.barrels + 1] = { x = (s[1] + 0.5) * 10, y = s[2] * 10 - 14, kind = "water" }
        barrels = barrels + 1
    end
    return { salt = salt, barrels = barrels }
end

-- the bog: mud on the floors, gas under the ceilings, vents in the mud
function PASS.bog(grid, keep, rng, result)
    local w = grid.w
    local seed = rng:random() * 100
    local mud, gas = 0, 0
    local mudSpots = {}
    eachFloor(grid, keep, result, function(x, y, i)
        local t = grid.cells[i]
        if (t == T.DIRT or t == T.SAND) and noise(x, seed) > 0.4 then
            grid.cells[i] = T.MUD
            if grid.cells[i + w] == T.DIRT and noise(x, seed + 3) > 0.5 then grid.cells[i + w] = T.MUD end
            mud = mud + 1
            if grid.cells[i - w] == T.EMPTY and grid.cells[i - 2 * w] == T.EMPTY then mudSpots[#mudSpots + 1] = { x, y } end
        end
    end)
    -- pools: the floors sag here and there (dips 1-3 deep dug into the soft
    -- ground) and shallow water stands in them, between the higher floor on
    -- both sides, mud under it
    local h = grid.h
    local function isFloor(x, y)
        local i = y * w + x + 1
        local t = grid.cells[i]
        return t ~= nil and t ~= T.EMPTY and t ~= T.WATER and t ~= T.GAS and grid.cells[i - w] == T.EMPTY
    end
    -- the floor in column x2 near row y (within 6 rows), nil if none
    local function floorNear(x2, y)
        if x2 < 1 or x2 > w - 2 then return nil end
        for d = 0, 6 do
            if y - d > 1 and isFloor(x2, y - d) then return y - d end
            if y + d < h - 1 and isFloor(x2, y + d) then return y + d end
        end
    end
    local floors = {}
    for y = 4, h - 2 do
        for x = 2, w - 3 do
            local i = y * w + x + 1
            local t = grid.cells[i]
            if (t == T.DIRT or t == T.MUD or t == T.SAND) and not keep[i] and grid.cells[i - w] == T.EMPTY
               and grid.cells[i - 2 * w] == T.EMPTY and grid.cells[i - 3 * w] == T.EMPTY
               and not (result.start and math.abs(result.start.x - x) < 9 and math.abs(result.start.y - y) < 9) then
                floors[#floors + 1] = { x, y }
            end
        end
    end
    for _, fl in ipairs(floors) do
        local x, f = fl[1], fl[2]
        local n = love.math.noise(x * 0.22 + seed, f * 0.05 + seed * 0.3)
        local d = math.min(3, math.floor(math.max(0, n - 0.32) * 10))
        for k = 0, d - 1 do
            local i = (f + k) * w + x + 1
            local t = grid.cells[i]
            if keep[i] or not (t == T.DIRT or t == T.MUD or t == T.SAND) or grid.cells[i + w] == T.EMPTY then break end
            grid.cells[i] = T.EMPTY
        end
    end
    local pools = 0
    local seen = {}
    for _, fl in ipairs(floors) do
        local x = fl[1]
        local f = floorNear(x, fl[2])
        if f and not seen[f * w + x] then
            seen[f * w + x] = true
            local function rim(dir)
                local best, y = nil, f
                for k = 1, 12 do
                    y = floorNear(x + dir * k, y)
                    if not y then return best end
                    best = best and math.min(best, y) or y
                    if best <= f - 3 then break end
                end
                return best
            end
            local l, r = rim(-1), rim(1)
            if l and r then
                local top = math.max(l, r) -- (the lower rim: the water stands up to it)
                for y = math.max(top, f - 3), f - 1 do
                    local i = y * w + x + 1
                    if grid.cells[i] == T.EMPTY and not keep[i] then grid.cells[i] = T.WATER; pools = pools + 1 end
                end
                local fi = f * w + x + 1
                if top < f and not keep[fi] and grid.cells[fi] ~= T.STONE then grid.cells[fi] = T.MUD end
            end
        end
    end
    -- gas gathered under the ceilings: a few clouds hanging from the rock
    local tries, clouds = 0, 0
    while clouds < 4 and tries < 200 do
        tries = tries + 1
        -- a ceiling: the first open cell under rock in a random column
        local x = rng:random(3, w - 4)
        local y = 2
        while y < grid.h - 6 and not (grid.cells[y * w + x + 1] == T.EMPTY and grid.cells[(y - 1) * w + x + 1] ~= T.EMPTY) do
            y = y + 1
        end
        local i = y * w + x + 1
        if y < grid.h - 6 and not keep[i]
           and not (result.start and math.abs(result.start.x - x) < 12 and math.abs(result.start.y - y) < 12) then
            local cw, ch = rng:random(5, 9), rng:random(2, 3)
            for dy = 0, ch - 1 do
                for dx = -math.floor(cw / 2), math.floor(cw / 2) do
                    local j = (y + dy) * w + x + dx + 1
                    if grid.cells[j] == T.EMPTY and not keep[j] then grid.cells[j] = T.GAS; gas = gas + 1 end -- (not in a portal's clear air)
                end
            end
            clouds = clouds + 1
        end
    end
    -- vents in the mud
    result.vents = result.vents or {}
    for _ = 1, 20 do
        if #result.vents >= 2 or #mudSpots == 0 then break end
        local s = mudSpots[rng:random(1, #mudSpots)]
        local near = false
        for _, v in ipairs(result.vents) do if math.abs(v.x - s[1]) < 15 then near = true end end
        if not near then result.vents[#result.vents + 1] = { x = s[1], y = s[2] } end
    end
    return { mud = mud, gas = gas, vents = #result.vents, pools = pools }
end

-- the glassworks: glass crust over lava, glass under sand, the earth round
-- the caves fired to glass (no brown dirt, no grass: glassy teal walls),
-- glass icicles hanging from the ceilings and lava glowing behind glass
-- windows in the rock (the furnaces)
Themes.GLASS_HELD = 4000       -- (src/collapse.lua's MAX_PIECE: a bigger piece counts as held)
Themes.GLASS_MASS = 80         -- cells: a mass of glass this big gets a rivet (smaller - a pane, a bowl - as it was)
Themes.GLASS_POCKETS = 7       -- lava pockets under glass floors, at most (and as many hollows)
Themes.GLASS_POCKET_ROOF = 26  -- cells: lava only where the roof is this near over the floor (no long fall onto it)
function PASS.glass(grid, keep, rng, result)
    local w, h = grid.w, grid.h
    local seed = rng:random() * 100
    local cells = grid.cells
    local crust, beds, walls, spikes, furnaces = 0, 0, 0, 0, 0
    local function at(x, y) return cells[y * w + x + 1] end
    local function nearAir(x, y, r)
        for dy = -r, r do
            for dx = -r, r do
                local xx, yy = x + dx, y + dy
                if xx >= 0 and yy >= 0 and xx < w and yy < h and at(xx, yy) == T.EMPTY then return true end
            end
        end
        return false
    end
    for y = 1, h - 2 do
        for x = 1, w - 2 do
            local i = y * w + x + 1
            local t = cells[i]
            if t == T.LAVA and cells[i - w] == T.EMPTY and noise(x, seed) > 0.38 then
                cells[i - w] = T.GLASS -- a crust over the lava
                crust = crust + 1
            elseif t == T.SAND and (cells[i + w] == T.STONE or cells[i + w] == T.DIRT) and not keep[i] then
                cells[i] = T.GLASS -- glass under the sand
                beds = beds + 1
            end
        end
    end
    -- (no glass icicles: the glassworks is cut square)
    -- furnaces: a pocket of lava behind glass in the rock beside a cave
    local tries = 0
    while furnaces < 10 and tries < 600 do
        tries = tries + 1
        local x0, y0 = rng:random(2, w - 8), rng:random(2, h - 7)
        local ok = nearAir(x0 + 2, y0 + 2, 4)
        for y = y0, y0 + 3 do
            for x = x0, x0 + 4 do
                local i = y * w + x + 1
                if not ok or cells[i] ~= T.STONE or keep[i] then ok = false end
            end
        end
        if ok then
            for y = y0, y0 + 3 do
                for x = x0, x0 + 4 do
                    local inner = y > y0 and y < y0 + 3 and x > x0 and x < x0 + 4
                    cells[y * w + x + 1] = inner and T.LAVA or T.GLASS
                end
            end
            furnaces = furnaces + 1
        end
    end
    -- the glassworks is glass: all its rock and earth (bar the stonework a
    -- room keeps) - the lava, sand and water in it the little else there is
    for i = 1, w * h do
        local t = cells[i]
        if not keep[i] and (t == T.DIRT or t == T.STONE) then
            cells[i] = T.GLASS
            walls = walls + 1
        end
    end
    -- under the floors, now and then a flat pocket: the floor over it is
    -- glass three cells thick - land on it hard and it gives. Under a low
    -- roof (no long fall onto it) the pocket is lava; under a high one only
    -- a hollow (a ball falling in shoots its way out again)
    local pockets, hollows = 0, 0
    tries = 0
    while (pockets < Themes.GLASS_POCKETS or hollows < Themes.GLASS_POCKETS) and tries < 8000 do
        tries = tries + 1
        local pw = rng:random(5, 10)
        local x0, yf = rng:random(3, w - pw - 4), rng:random(4, h - 10)
        local ok, low = true, true
        for x = x0, x0 + pw - 1 do
            -- a flat floor: glass with air over it
            if at(x, yf) ~= T.GLASS or at(x, yf - 1) ~= T.EMPTY or keep[yf * w + x + 1] then ok = false; break end
            -- how far up the roof is
            local roof = false
            for d = 2, Themes.GLASS_POCKET_ROOF do
                local t = at(x, yf - d)
                if t == nil then break end
                if t ~= T.EMPTY then roof = true; break end
            end
            if not roof then low = false end
        end
        local depth = low and 2 or 3
        if (low and pockets >= Themes.GLASS_POCKETS) or (not low and hollows >= Themes.GLASS_POCKETS) then ok = false end
        if ok then
            for y = yf + 1, yf + 3 + depth do
                for x = x0 - 1, x0 + pw do
                    local i = y * w + x + 1
                    if (cells[i] ~= T.GLASS and cells[i] ~= T.STONE) or keep[i] then ok = false end
                end
            end
        end
        if ok then
            for y = yf + 3, yf + 2 + depth do
                for x = x0, x0 + pw - 1 do cells[y * w + x + 1] = low and T.LAVA or T.EMPTY end
            end
            if low then pockets = pockets + 1 else hollows = hollows + 1 end
        end
    end
    -- what holds it up: glass hangs on rock (src/collapse.lua) - a mass of
    -- glass with no rock in it, not too big and off the level's edge, would
    -- come down whole at the first crack. In each such a rivet of the old
    -- rock: a 2x2 square at its middle (the cell farthest from the open)
    local LOOSE = { [T.GLASS] = true, [T.ICE] = true, [T.SNOW] = true, [T.SALT] = true, [T.GOLD] = true, [T.BEAM] = true }
    local FIRM = { [T.STONE] = true, [T.DIRT] = true, [T.TURF] = true, [T.MUD] = true, [T.PIPE] = true, [T.SAND] = true, [T.NUGGET] = true, [T.WIN_HOLE] = true }
    local _, comps = grid:components(function(t) return LOOSE[t] == true end)
    local rivets = 0
    for _, comp in ipairs(comps) do
        if comp.size <= Themes.GLASS_HELD then
            local held = false
            for _, i in ipairs(comp.cells) do
                local x, y = (i - 1) % w, math.floor((i - 1) / w)
                if x == 0 or y == 0 or x == w - 1 or y == h - 1
                   or FIRM[cells[i - 1]] or FIRM[cells[i + 1]] or FIRM[cells[i - w]] or FIRM[cells[i + w]] then
                    held = true; break
                end
            end
            if not held and comp.size >= Themes.GLASS_MASS then
                -- the deepest cell: the most glass round it
                local best, bestN = comp.cells[1], -1
                for _, i in ipairs(comp.cells) do
                    local x, y = (i - 1) % w, math.floor((i - 1) / w)
                    local n = 0
                    for r = 1, 8 do
                        if at(x - r, y) and LOOSE[at(x - r, y)] and at(x + r, y) and LOOSE[at(x + r, y)]
                           and at(x, y - r) and LOOSE[at(x, y - r)] and at(x, y + r) and LOOSE[at(x, y + r)] then n = r else break end
                    end
                    if n > bestN and not keep[i] then best, bestN = i, n end
                end
                local x, y = (best - 1) % w, math.floor((best - 1) / w)
                for dy = 0, 1 do
                    for dx = 0, 1 do
                        local j = (y + dy) * w + x + dx + 1
                        if cells[j] == T.GLASS and not keep[j] then cells[j] = T.STONE end
                    end
                end
                rivets = rivets + 1
            end
        end
    end
    return { crust = crust, beds = beds, walls = walls, spikes = spikes, furnaces = furnaces, pockets = pockets, hollows = hollows, rivets = rivets }
end

-- The glassworks is cut, not grown: before the decor (levelgen/course.lua)
-- the rooms' outlines are redrawn on a grid of B-cell blocks - flat
-- faces, square corners and 45-degree cuts (marching squares over the
-- blocks' corners: is the rock round a corner mostly open?). Only rock and
-- air swap; a cell kept by its room, or next to water, lava, sand, a
-- structure's timber..., stays as it is.
Themes.GEO_BLOCK = 10
Themes.GEO_OPEN = 0.42   -- the share of open cells round a corner that makes it open
local GEO_ROCK = { [T.STONE] = true, [T.DIRT] = true, [T.GLASS] = true }
function Themes.geometric(grid, keep)
    local w, h, cells, B = grid.w, grid.h, grid.cells, Themes.GEO_BLOCK
    local cw, ch = math.floor(w / B) + 1, math.floor(h / B) + 1
    -- the corners: open or rock
    local corner = {}
    local half = B / 2
    for J = 0, ch do
        for I = 0, cw do
            local open, n = 0, 0
            for y = J * B - half, J * B + half - 1 do
                for x = I * B - half, I * B + half - 1 do
                    if x >= 0 and y >= 0 and x < w and y < h then
                        n = n + 1
                        if not GEO_ROCK[cells[y * w + x + 1]] then open = open + 1 end
                    end
                end
            end
            corner[J * (cw + 1) + I] = n > 0 and open / n >= Themes.GEO_OPEN
        end
    end
    -- a cell is open by its block's corners (u, v: where in the block, 0..1)
    local function isOpen(x, y)
        local I, J = math.floor(x / B), math.floor(y / B)
        local u, v = (x - I * B + 0.5) / B, (y - J * B + 0.5) / B
        local a = corner[J * (cw + 1) + I]          -- (0, 0)
        local b = corner[J * (cw + 1) + I + 1]      -- (1, 0)
        local c = corner[(J + 1) * (cw + 1) + I]    -- (0, 1)
        local d = corner[(J + 1) * (cw + 1) + I + 1] -- (1, 1)
        local n = (a and 1 or 0) + (b and 1 or 0) + (c and 1 or 0) + (d and 1 or 0)
        if n == 0 then return false elseif n == 4 then return true end
        -- the L1 distance to each corner
        local da, db, dc, dd = u + v, (1 - u) + v, u + (1 - v), (1 - u) + (1 - v)
        if n == 1 then
            return (a and da or b and db or c and dc or dd) < 0.5
        elseif n == 3 then
            return not ((not a) and da < 0.5 or (not b) and db < 0.5 or (not c) and dc < 0.5 or (not d) and dd < 0.5)
        end
        -- two: side by side - half the block; across - open between them
        if a and b then return v < 0.5 elseif c and d then return v >= 0.5
        elseif a and c then return u < 0.5 elseif b and d then return u >= 0.5 end
        if a and d then return not (db < 0.5 or dc < 0.5) end
        return not (da < 0.5 or dd < 0.5)
    end
    local function nearOther(x, y)
        for dy = -1, 1 do
            for dx = -1, 1 do
                local xx, yy = x + dx, y + dy
                if xx >= 0 and yy >= 0 and xx < w and yy < h then
                    local t = cells[yy * w + xx + 1]
                    if t ~= T.EMPTY and not GEO_ROCK[t] then return true end
                end
            end
        end
        return false
    end
    local out, cut, filled = {}, 0, 0
    for y = 1, h - 2 do
        for x = 1, w - 2 do
            local i = y * w + x + 1
            local t = cells[i]
            if (t == T.EMPTY or GEO_ROCK[t]) and not keep[i] and not nearOther(x, y) then
                local open = isOpen(x, y)
                if open and t ~= T.EMPTY then out[i] = T.EMPTY; cut = cut + 1
                elseif not open and t == T.EMPTY then out[i] = T.STONE; filled = filled + 1 end
            end
        end
    end
    for i, t in pairs(out) do cells[i] = t end
    return { cut = cut, filled = filled }
end

-- After the rooms, decor and the underground (levelgen/course.lua)
function Themes.apply(theme, grid, keep, rng, result)
    local pass = PASS[theme]
    if not pass then return nil end
    return pass(grid, keep, rng, result)
end

return Themes
