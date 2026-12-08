-- levelgen/showcase.lua - The materials lab: one long hand-built cave with a
-- station for every material and what reacts with it, and a ball for each
-- reaction (menu "Materials", or `love . --materials`). Left to right:
--
--   GLASS   a glass pillar to smash (the crack runs on), sand by a lava pit
--           (glass grows), glass icicles, a glass slab hanging on a neck
--           under a rock overhang (shoot the neck: it falls and shatters)
--   GRASS   a grassy hill with a fairway strip, a barrel and a sand dune on
--           it (a grass fire, glazed sand); over it a hopper of sand on a
--           glass floor (shatter it: the sand pours down)
--   ICE     a pond that freezes over, over it a tank of water on an ice floor
--           (melt it: a flood), big ice icicles, snow drifts, a drift on a
--           ledge, a barrel between the pond and the snow (thaw, flood)
--
-- 860 x 170 cells - big on purpose: it is also the performance test with
-- everything moving at once
--   BOG     mud, bog gas under a low ceiling, gas vents
--   SALT    a block of salt with a water barrel on it (the water eats in), a
--           salt slab on a salt neck under an overhang (wash the neck away), an old
--           pipe under a barrel, gold ore in rock hanging from the roof
--   STEAM   a hot crack blowing steam up past a shelf with gold on it (the
--           wood / pumice ball rides it up)
--   FIRE    a lava puddle (light the coal ball, bake the clay one), then a
--           fuse of gunpowder along the floor to a barrel under timber
--           beams holding gold (the blast lights the beams: the gold falls),
--           a gunpowder heap
--   POOL    a basin of water (the sponge drinks it, the salt ball dissolves
--           in it, the clay one sinks)
--   LAVA    a lava pit and a water barrel next to it, then the portal

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Showcase = {}

Showcase.W, Showcase.H = 860, 170
local FLOOR = 150 -- the cave floor's top row
local CEIL = 15   -- the first row of air

-- The balls: one per reaction (src/loadout.lua specs)
-- (a ball of every material; resin and any upgrade with [ ] and , . on a
-- keyboard)
Showcase.SLOTS = {
    "standard", "heavy", "standard:fiery", "standard:explosive",
    "standard:ice", "standard:water", "wood", "glass",
    "ice_block", "pumice", "sponge", "salt", "clay", "coal",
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
    -- big icicles hanging from row `top`: tapered, 5-11 cells wide at the
    -- root, 20-46 long, side by side between x1 and x2
    local function icicles(x1, x2, top, t, seed)
        local x = x1
        while x <= x2 do
            local w = 5 + (x * 7 + seed) % 7
            local len = 20 + (x * 13 + seed * 3) % 27
            for r = 0, len - 1 do
                local half = (w / 2) * (1 - r / len)
                local c = x + math.floor(w / 2)
                fill(math.floor(c - half + 0.5), top + r, math.floor(c + half - 0.5), top + r, t)
            end
            x = x + w + 1 + (x * 5 + seed) % 3
        end
    end
    local barrels, vents, pipes = {}, {}, {}
    local wanted = {}
    local function barrel(x, kind) wanted[#wanted + 1] = { x = x, kind = kind or "explosive" } end

    -- the cave
    fill(3, CEIL, W - 4, FLOOR - 1, T.EMPTY)

    -- GLASS (x 50-170)
    fill(58, FLOOR - 55, 71, FLOOR - 1, T.GLASS)      -- a pillar to smash
    barrel(78)
    fill(84, FLOOR, 124, FLOOR + 12, T.STONE)         -- the pit: sand, lava beside it
    fill(84, FLOOR - 3, 104, FLOOR + 10, T.SAND)
    fill(106, FLOOR, 122, FLOOR + 10, T.LAVA)
    icicles(78, 128, CEIL, T.GLASS, 3)                -- glass icicles
    fill(132, CEIL, 162, 40, T.STONE)                 -- a rock overhang ...
    fill(146, 41, 148, 45, T.GLASS)                   -- ... a glass neck ...
    fill(134, 46, 160, 56, T.GLASS)                   -- ... and the slab it holds

    -- GRASS (x 172-285): a hill of earth (grass grows on it), a fairway strip
    for x = 175, 282 do
        local h = math.floor(14 * math.sin((x - 175) / 107 * math.pi) + 0.5)
        fill(x, FLOOR - 1 - h, x, FLOOR - 1, T.DIRT)
    end
    for x = 210, 240 do
        for y = 1, H - 1 do
            if g[y][x] == T.DIRT and g[y - 1][x] == T.EMPTY then g[y][x] = T.TURF; break end
        end
    end
    barrel(225)
    for x = 250, 276 do                               -- a sand dune on the slope
        local top = FLOOR - 1
        while g[top][x] ~= T.EMPTY do top = top - 1 end
        local h = 9 - math.floor(math.abs(x - 263) * 0.7)
        if h > 0 then fill(x, top - h + 1, x, top, T.SAND) end
    end
    -- a hopper of sand over the hill on a glass floor (shatter it: the sand pours)
    fill(190, 28, 262, 58, T.STONE)
    fill(192, 28, 260, 54, T.SAND)
    fill(192, 55, 260, 56, T.GLASS)
    fill(200, 57, 252, 58, T.EMPTY)                   -- (the glass shows from below)

    -- ICE (x 290-412)
    fill(293, FLOOR, 349, FLOOR + 14, T.STONE)
    fill(295, FLOOR, 347, FLOOR + 12, T.WATER)        -- a pond (it freezes over)
    fill(295, FLOOR, 312, FLOOR, T.ICE)               -- (from the left bank already)
    icicles(356, 410, CEIL, T.ICE, 5)                 -- ice icicles
    -- a tank of water over the pond on an ice floor (melt it: a flood)
    fill(293, 28, 349, 60, T.STONE)
    fill(295, 28, 347, 54, T.WATER)
    fill(295, 55, 347, 57, T.ICE)
    fill(300, 58, 342, 60, T.EMPTY)
    barrel(352)
    fill(356, FLOOR - 9, 410, FLOOR - 1, T.SNOW)      -- a drift
    fill(362, 96, 396, 99, T.STONE)                   -- a ledge with snow on it
    fill(362, 88, 396, 95, T.SNOW)

    -- BOG (x 415-500)
    fill(415, FLOOR - 3, 460, FLOOR - 1, T.MUD)
    fill(465, CEIL, 500, 70, T.STONE)                 -- a low ceiling, a cup ...
    fill(465, 71, 467, 86, T.STONE)
    fill(498, 71, 500, 86, T.STONE)
    fill(468, 71, 497, 85, T.GAS)                     -- ... the gas caught in it
    vents[#vents + 1] = { x = 474, y = FLOOR }
    vents[#vents + 1] = { x = 490, y = FLOOR }
    barrel(455)

    -- SALT (x 505-595)
    fill(508, FLOOR - 40, 535, FLOOR - 1, T.SALT)     -- a block of rock salt ...
    barrel(521, "water")                              -- ... a water barrel on it (burst it)
    fill(542, CEIL, 574, 40, T.STONE)                 -- a rock overhang, a neck of salt
    fill(557, 41, 559, 46, T.SALT)                    -- (wash it away with the water ball) ...
    fill(544, 47, 572, 56, T.SALT)                    -- ... and the salt slab it holds
    local pipe = {}
    for x = 540, 578 do g[FLOOR + 1][x] = T.PIPE; pipe[#pipe + 1] = x; pipe[#pipe + 1] = FLOOR + 1 end
    pipes[1] = { cells = pipe }
    barrel(560)
    fill(582, CEIL, 594, 80, T.STONE)                 -- rock hanging from the roof, gold ore in it
    for y = 40, 76, 4 do fill(584 + y % 3, y, 591, y + 2, T.GOLD) end

    -- STEAM (x 600-650): a hot crack in the floor, a shelf of gold up high
    vents[#vents + 1] = { x = 612, y = FLOOR, kind = "steam" }
    fill(618, 96, 644, 98, T.STONE)                   -- the shelf (the jet reaches row 80)
    fill(622, 93, 642, 95, T.NUGGET)

    -- FIRE (x 655-760): a lava puddle, a gunpowder fuse to a barrel under beams
    fill(658, FLOOR, 672, FLOOR + 6, T.STONE)
    fill(660, FLOOR, 670, FLOOR + 3, T.LAVA)          -- (light the coal, bake the clay)
    fill(680, FLOOR - 1, 716, FLOOR - 1, T.POWDER)    -- the fuse ...
    barrel(718)                                       -- ... to a barrel by the posts
    fill(724, FLOOR - 40, 726, FLOOR - 1, T.BEAM)     -- two posts ...
    fill(744, FLOOR - 40, 746, FLOOR - 1, T.BEAM)
    fill(722, FLOOR - 43, 748, FLOOR - 41, T.BEAM)    -- ... a deck of timber ...
    fill(726, FLOOR - 47, 744, FLOOR - 44, T.GOLD)    -- ... with gold ore on it
    fill(752, FLOOR - 6, 760, FLOOR - 1, T.POWDER)    -- a heap (it flares up)

    -- POOL (x 765-815): a basin of water
    fill(764, FLOOR, 816, FLOOR + 14, T.STONE)
    fill(766, FLOOR, 814, FLOOR + 12, T.WATER)

    -- LAVA (x 818-845), then the portal
    fill(818, FLOOR, 842, FLOOR + 10, T.STONE)
    fill(820, FLOOR, 840, FLOOR + 8, T.LAVA)
    barrel(845, "water")
    local hx, hy = 852, FLOOR + 1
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
        startX = 16, startY = FLOOR - 2, winHoleX = hx, winHoleY = hy,
        cells = cells, barrels = barrels, vents = vents, pipes = pipes,
        boulders = {}, chests = {}, coins = {},
        availableBalls = { standard = true }, session = true, mutations = {}, slots = slots,
        par = 20, frost = true, -- (the pond freezes over: src/frost.lua)
    }
end

return Showcase
