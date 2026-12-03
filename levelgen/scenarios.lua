-- levelgen/scenarios.lua - Test levels for the lab (levelgen/lab.lua)
--
-- Each scenario builds a level result in the generator's format
-- ({grid, start, hole, boulders, barrels, chests, balls}). Hand-built ones show
-- one mechanic each; generated ones run the level generator with a preset.
-- `seed` only matters for generated scenarios.

local Grid = require("levelgen.grid")
local Generator = require("levelgen.generator")
local Params = require("levelgen.params")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Scenarios = {}

local ALL_BALLS = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }

---------------------------------------------------------------------------
-- Building helpers (cells)
---------------------------------------------------------------------------

-- Empty level with a stone frame and a dirt-topped ground whose top row is `ground`
local function newLevel(w, h, ground)
    local g = Grid.new(w, h, T.EMPTY)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            if x == 0 or y == 0 or x == w - 1 or y >= ground then
                g:set(x, y, (y >= ground and y < ground + 3 and x > 0 and x < w - 1) and T.DIRT or T.STONE)
            end
        end
    end
    return g
end

local function box(g, x0, y0, x1, y1, t)
    for y = y0, y1 do
        for x = x0, x1 do g:set(x, y, t) end
    end
end

-- Hole cup (5x5 diamond) in the ground whose top row is `ground`
local function hole(g, hx, ground)
    local hy = ground + 1
    for _, o in ipairs(Generator.HOLE_PATTERN) do g:set(hx + o[1], hy + o[2], T.WIN_HOLE) end
    return { x = hx, y = hy }
end

-- Object positions (pixels) standing on the ground whose top row is `ground`
local function barrel(x, ground, kind) return { x = (x + 0.5) * 10, y = ground * 10 - 14, kind = kind } end
local function boulder(x, ground) return { x = (x + 0.5) * 10, y = (ground - 3) * 10, size = 60 } end

local function balls(list)
    local t = {}
    for _, b in ipairs(ALL_BALLS) do t[b] = false end
    for _, b in ipairs(list) do t[b] = true end
    return t
end

local function result(g, start, holeAt, extra)
    local r = { grid = g, start = start, hole = holeAt, boulders = {}, barrels = {}, chests = {},
                balls = balls({ "standard" }), meta = { archetype = "lab", warnings = {} } }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

---------------------------------------------------------------------------
-- Hand-built scenarios
---------------------------------------------------------------------------

Scenarios.LIST = {}
local function add(def) Scenarios.LIST[#Scenarios.LIST + 1] = def end

add({ name = "Barrel kinds", text = "explosive, sand, water - hit them and watch", build = function()
    local G = 42
    local g = newLevel(130, 55, G)
    box(g, 82, G, 96, G + 4, T.EMPTY) -- a pit for the water
    return result(g, { x = 8, y = G - 2 }, hole(g, 118, G), {
        barrels = { barrel(30, G, "explosive"), barrel(52, G, "sand"), barrel(74, G, "water") } })
end })

add({ name = "Boulders and a bomb", text = "two boulders on a ledge next to a barrel", build = function()
    local G = 44
    local g = newLevel(130, 58, G)
    box(g, 45, 30, 80, 32, T.STONE) -- ledge
    return result(g, { x = 8, y = G - 2 }, hole(g, 118, G), {
        boulders = { boulder(52, 30), boulder(72, 30) },
        barrels = { barrel(62, 30, "explosive"), barrel(30, G, "explosive") } })
end })

add({ name = "Pond and the ice ball", text = "a wide pond under a low roof", build = function()
    local G = 40
    local g = newLevel(130, 50, G)
    box(g, 25, G, 100, G + 5, T.EMPTY)
    box(g, 25, G + 1, 100, G + 5, T.WATER)
    box(g, 20, 1, 105, 26, T.STONE) -- roof
    return result(g, { x = 8, y = G - 2 }, hole(g, 118, G), { balls = balls({ "standard", "ice", "heavy" }) })
end })

add({ name = "Lava pit", text = "jump it, or cool a bridge: water barrel, ice ball", build = function()
    local G = 40
    local g = newLevel(130, 50, G)
    box(g, 33, G, 87, G + 7, T.STONE)  -- stone basin
    box(g, 35, G, 85, G + 5, T.EMPTY)
    box(g, 35, G + 1, 85, G + 5, T.LAVA)
    box(g, 25, 1, 95, 22, T.STONE)     -- roof
    return result(g, { x = 8, y = G - 2 }, hole(g, 118, G), {
        barrels = { barrel(28, G, "water"), barrel(31, G, "water") },
        balls = balls({ "standard", "ice", "water" }) })
end })

add({ name = "Gold vein", text = "blast the ore with the barrel, fly through the nuggets", build = function()
    local G = 40
    local g = newLevel(130, 50, G)
    box(g, 1, 1, 128, 30, T.STONE)   -- low roof
    box(g, 41, 28, 51, 30, T.GOLD)   -- a vein in the roof, right above a barrel
    box(g, 78, G, 86, G + 2, T.GOLD) -- and one in the floor
    return result(g, { x = 8, y = G - 2 }, hole(g, 118, G), {
        barrels = { barrel(46, G, "explosive"), barrel(74, G, "explosive") },
        balls = balls({ "standard", "exploding", "bullet" }) })
end })

add({ name = "Sand ramp", text = "the hole is up on a cliff; sand barrels below", build = function()
    local G = 46
    local g = newLevel(130, 58, G)
    box(g, 88, 26, 128, G - 1, T.STONE) -- cliff
    box(g, 88, 26, 128, 27, T.DIRT)
    box(g, 20, 1, 128, 12, T.STONE)     -- roof: no lob over the cliff
    return result(g, { x = 8, y = G - 2 }, hole(g, 112, 26), {
        barrels = { barrel(70, G, "sand"), barrel(78, G, "sand"), barrel(84, G, "sand") },
        balls = balls({ "standard", "sticky" }) })
end })

add({ name = "Dirt plug", text = "a tunnel blocked by dirt: exploding or bullet ball", build = function()
    local G = 40
    local g = newLevel(130, 50, G)
    box(g, 1, 1, 128, 26, T.STONE)
    box(g, 60, 27, 68, G - 1, T.DIRT)
    return result(g, { x = 8, y = G - 2 }, hole(g, 115, G), { balls = balls({ "standard", "exploding", "bullet" }) })
end })

add({ name = "Rubble cave", text = "boulders and barrels of every kind in a cave", build = function()
    local G = 44
    local g = newLevel(140, 56, G)
    box(g, 1, 1, 138, 14, T.STONE)
    box(g, 50, 32, 62, 34, T.STONE)
    box(g, 85, 28, 100, 30, T.STONE)
    return result(g, { x = 8, y = G - 2 }, hole(g, 128, G), {
        boulders = { boulder(54, 32), boulder(92, 28), boulder(40, G) },
        barrels = { barrel(58, 32, "explosive"), barrel(96, 28, "water"), barrel(70, G, "explosive"),
                    barrel(110, G, "sand") },
        balls = balls(ALL_BALLS) })
end })

---------------------------------------------------------------------------
-- Generated scenarios
---------------------------------------------------------------------------

local function generated(name, text, overrides)
    add({ name = name, text = text, generated = true, build = function(seed)
        local p = Params.defaults()
        for k, v in pairs(overrides) do p[k] = v end
        p.seed = seed or 1
        return Generator.generate(p)
    end })
end

generated("Rooms: snake", "room course turning down shafts", { archetype = "rooms", width = 130, roomCount = 6, roomGates = 1, barrels = 2 })
generated("Rooms: long", "one long row of rooms", { archetype = "rooms", width = 320, roomCount = 5, roomGates = 1, barrels = 2 })
generated("Islands", "generator: shelves zig-zagging down", { archetype = "islands", barrels = 2, boulders = 1 })
generated("Caverns", "generator: caves", { archetype = "caverns", barrels = 2 })
generated("Canyon + gate", "generator: canyon with a random gate", { archetype = "canyon", gate = "random", barrels = 2 })
generated("Mountain", "generator: a massif with caves", { archetype = "mountain", barrels = 2, boulders = 2 })

return Scenarios
