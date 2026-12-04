-- levelgen/themes.lua - What a hole is like: a theme changes which rooms
-- come up more often, the materials after the rooms are built, and the
-- colour of the cave wall behind (src/backdrop.lua, from the level's
-- `theme`). So holes in a row don't all look and play the same.
--
--   classic   as built
--   desert    sandy floors (dune patches, no grass), more bunkers and hoppers
--   ice       frozen ponds (a crust of ice on the water), icy patches on the
--             floors, more ponds
--   volcanic  burnt floors (no grass), small lava puddles in the floor, more
--             lava rooms
--
-- Designed cells (keep) are never changed; nothing changes near the tee or
-- the hole.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Themes = {}

Themes.LIST = { "classic", "desert", "ice", "volcanic" }
Themes.TITLE = { classic = "THE CAVES", desert = "SAND CAVES", ice = "ICE CAVES", volcanic = "FIRE CAVES" }

-- room name -> weight multiplier (levelgen/course.lua)
Themes.ROOMS = {
    desert = { bunker = 3, ["sand hopper"] = 3, pond = 0.3, dam = 0.3, ["lava pit"] = 0.5 },
    ice = { pond = 3, dam = 0.4, ["lava pit"] = 0.3, ["sand hopper"] = 0.5 },
    volcanic = { ["lava pit"] = 3, dam = 2, pond = 0.4, bunker = 0.5, cavern = 1.5 },
}

-- A theme for hole i of a run with this seed: holes before `from` (the
-- lessons) classic; then the holes go in stretches of `per` holes with the
-- same theme (one biome), the next stretch always a different one
function Themes.pick(seed, i, from, per)
    from, per = from or 1, per or 1
    if i < from then return "classic" end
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

-- dune patches: the floor's top cell (and one more under it) becomes sand
function PASS.desert(grid, keep, rng, result)
    local seed = rng:random() * 100
    local n = 0
    eachFloor(grid, keep, result, function(x, y, i)
        if noise(x, seed) > 0.42 and grid.cells[i] == T.DIRT then
            grid.cells[i] = T.SAND
            if grid.cells[i + grid.w] == T.DIRT and noise(x, seed + 5) > 0.5 then grid.cells[i + grid.w] = T.SAND end
            n = n + 1
        end
    end)
    return { sand = n }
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
    return { frozen = frozen, icy = icy }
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

-- After the rooms, decor and the underground (levelgen/course.lua)
function Themes.apply(theme, grid, keep, rng, result)
    local pass = PASS[theme]
    if not pass then return nil end
    return pass(grid, keep, rng, result)
end

return Themes
