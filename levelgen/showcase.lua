-- levelgen/showcase.lua - The materials lab: one long hand-built cave with a
-- station for every material and what reacts with it, and a ball for each
-- reaction (menu "Materials", or `love . --materials`). Left to right:
--
--   GLASS   a glass pillar to smash (the crack runs on), sand by a lava pit
--           (glass grows), glass icicles, a glass slab hanging on a neck
--           under a rock overhang (shoot the neck: it falls and shatters)
--   GRASS   a grassy hill with a fairway strip, a barrel and a sand dune on
--           it (a grass fire, glazed sand)
--   ICE     a pond that freezes over, ice icicles, snow drifts, a drift on a
--           ledge, a barrel between the pond and the snow (thaw, flood)
--   BOG     mud, bog gas under a low ceiling, gas vents
--   SALT    a block of salt with a water barrel on it (the water eats in), a
--           salt slab on a salt neck under an overhang (wash the neck away), an old
--           pipe under a barrel, gold ore in rock hanging from the roof
--   LAVA    a lava pit and a water barrel next to it, then the hole

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Showcase = {}

Showcase.W, Showcase.H = 330, 100
local FLOOR = 85 -- the cave floor's top row
local CEIL = 15  -- the first row of air

-- The balls: one per reaction (src/loadout.lua specs)
Showcase.SLOTS = {
    "standard", "heavy", "standard:fiery", "standard:explosive",
    "standard:ice", "standard:water", "bullet", "heavy:fiery",
}

function Showcase.build()
    local W, H = Showcase.W, Showcase.H
    local g = {}
    for y = 0, H - 1 do
        g[y] = {}
        for x = 0, W - 1 do g[y][x] = T.STONE end
    end
    local function fill(x1, y1, x2, y2, t)
        for y = math.max(0, y1), math.min(H - 1, y2) do
            for x = math.max(0, x1), math.min(W - 1, x2) do g[y][x] = t end
        end
    end
    local function icicles(x1, x2, top, t, seed)
        for x = x1, x2, 2 do
            local len = 2 + (x * 7 + seed) % 5
            fill(x, top, x, top + len - 1, t)
        end
    end
    local barrels, vents, pipes = {}, {}, {}
    local wanted = {}
    local function barrel(x, kind) wanted[#wanted + 1] = { x = x, kind = kind or "explosive" } end

    -- the cave
    fill(3, CEIL, W - 4, FLOOR - 1, T.EMPTY)

    -- GLASS (x 26-78)
    fill(30, 52, 35, FLOOR - 1, T.GLASS)              -- a pillar to smash
    barrel(39)
    fill(42, FLOOR, 62, FLOOR + 6, T.STONE)           -- the pit: sand, lava beside it
    fill(42, FLOOR - 2, 52, FLOOR + 5, T.SAND)
    fill(53, FLOOR, 61, FLOOR + 5, T.LAVA)
    icicles(40, 58, CEIL, T.GLASS, 3)                 -- glass icicles
    fill(64, CEIL, 76, 30, T.STONE)                   -- a rock overhang ...
    fill(69, 31, 70, 33, T.GLASS)                     -- ... a glass neck ...
    fill(65, 34, 75, 38, T.GLASS)                     -- ... and the slab it holds

    -- GRASS (x 80-132): a hill of earth (grass grows on it), a fairway strip
    for x = 82, 130 do
        local h = math.floor(7 * math.sin((x - 82) / 48 * math.pi) + 0.5)
        fill(x, FLOOR - 1 - h, x, FLOOR - 1, T.DIRT)
    end
    for x = 98, 112 do
        for y = 0, H - 1 do
            if g[y][x] == T.DIRT and g[y - 1][x] == T.EMPTY then g[y][x] = T.TURF; break end
        end
    end
    barrel(105)
    for x = 116, 128 do                               -- a sand dune on the slope
        local top = FLOOR - 1
        while g[top][x] ~= T.EMPTY do top = top - 1 end
        local h = 4 - math.floor(math.abs(x - 122) / 2)
        if h > 0 then fill(x, top - h + 1, x, top, T.SAND) end
    end

    -- ICE (x 136-198)
    fill(138, FLOOR, 166, FLOOR + 8, T.STONE)
    fill(140, FLOOR, 164, FLOOR + 6, T.WATER)         -- a pond (it freezes over)
    fill(140, FLOOR, 148, FLOOR, T.ICE)               -- (from the left bank already)
    icicles(140, 164, CEIL, T.ICE, 5)
    barrel(168)
    fill(171, FLOOR - 5, 196, FLOOR - 1, T.SNOW)      -- a drift
    fill(176, 58, 192, 60, T.STONE)                   -- a ledge with snow on it
    fill(176, 54, 192, 57, T.SNOW)

    -- BOG (x 202-248)
    fill(202, FLOOR - 3, 226, FLOOR - 1, T.MUD)
    fill(228, CEIL, 248, 44, T.STONE)                 -- a low ceiling, a cup ...
    fill(228, 45, 229, 55, T.STONE)
    fill(247, 45, 248, 55, T.STONE)
    fill(230, 45, 246, 53, T.GAS)                     -- ... the gas caught in it
    vents[#vents + 1] = { x = 233, y = FLOOR }
    vents[#vents + 1] = { x = 242, y = FLOOR }
    barrel(222)

    -- SALT (x 252-292)
    fill(254, FLOOR - 22, 268, FLOOR - 1, T.SALT)     -- a block of rock salt ...
    barrel(261, "water")                              -- ... a water barrel on it (burst it)
    fill(270, CEIL, 284, 27, T.STONE)                 -- a rock overhang, a neck of salt
    fill(276, 28, 278, 31, T.SALT)                    -- (wash it away with the water ball) ...
    fill(271, 32, 283, 37, T.SALT)                    -- ... and the salt slab it holds
    local pipe = {}
    for x = 262, 280 do g[FLOOR + 1][x] = T.PIPE; pipe[#pipe + 1] = x; pipe[#pipe + 1] = FLOOR + 1 end
    pipes[1] = { cells = pipe }
    barrel(271)
    fill(287, CEIL, 293, 46, T.STONE)                 -- rock hanging from the roof, gold ore in it
    for y = 30, 44, 3 do fill(288 + y % 2, y, 291, y + 1, T.GOLD) end

    -- LAVA (x 296-314), then the hole
    fill(297, FLOOR, 309, FLOOR + 6, T.STONE)
    fill(299, FLOOR, 307, FLOOR + 4, T.LAVA)
    barrel(312, "water")
    local hx, hy = 321, FLOOR + 1
    for dy = -2, 2 do
        for dx = -2, 2 do
            if math.abs(dx) + math.abs(dy) <= 2 then g[hy + dy][hx + dx] = T.WIN_HOLE end
        end
    end

    -- the barrels stand on whatever is under them
    for _, b in ipairs(wanted) do
        local y = FLOOR -- (up from the floor through what stands on it)
        while g[y - 1][b.x] ~= T.EMPTY do y = y - 1 end
        barrels[#barrels + 1] = { x = (b.x + 0.5) * 10, y = y * 10 - 14, kind = b.kind }
    end

    local cells = {}
    for y = 0, H - 1 do
        local row
        for x = 0, W - 1 do
            if g[y][x] ~= T.EMPTY then
                row = row or {}
                row[tostring(x)] = g[y][x]
            end
        end
        if row then cells[tostring(y)] = row end
    end
    local slots = {}
    for i, s in ipairs(Showcase.SLOTS) do slots[i] = s end
    return {
        name = "Materials lab", width = W, height = H,
        startX = 10, startY = FLOOR - 2, winHoleX = hx, winHoleY = hy,
        cells = cells, barrels = barrels, vents = vents, pipes = pipes,
        boulders = {}, chests = {}, coins = {},
        availableBalls = { standard = true }, session = true, mutations = {}, slots = slots,
        par = 20, frost = true, -- (the pond freezes over: src/frost.lua)
    }
end

return Showcase
