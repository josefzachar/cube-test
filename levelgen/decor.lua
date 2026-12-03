-- levelgen/decor.lua - Fill the chambers so they don't look (and play) empty
--
-- After the rooms are pasted (levelgen/course.lua), before rock near the
-- chambers turns to dirt:
-- * stalactites hanging from high ceilings
-- * rocks and small sand piles on the floors
-- * ledges in big open chambers (something to bank off, land on, hide coins on)
-- * pockets of sand or water sealed in the rock behind a ceiling or a wall:
--   break the seal and it pours out
--
-- p.decor (0..1) sets how much. Never in designed cells (gates, basins),
-- near the tee or the hole, under objects, nor where it would close a way
-- (only where there is plenty of room around).

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Decor = {}

local function isOpen(t) return t == T.EMPTY end

-- Free cells straight down / up from (x, y), counting (x, y)
local function runDown(grid, x, y, max)
    local n = 0
    while n < max and grid:get(x, y + n) == T.EMPTY do n = n + 1 end
    return n
end
local function runUp(grid, x, y, max)
    local n = 0
    while n < max and grid:get(x, y - n) == T.EMPTY do n = n + 1 end
    return n
end

function Decor.apply(grid, keep, rng, p, result)
    local amount = p.decor or 0
    if amount <= 0 then return { stalactites = 0, rocks = 0, piles = 0, ledges = 0, pockets = 0 } end
    local tries
    local w, h = grid.w, grid.h
    local stats = { stalactites = 0, rocks = 0, piles = 0, ledges = 0 }

    -- places to keep clear: tee, hole, objects (cells)
    local avoid = {}
    local function avoidAround(cx, cy, r)
        for y = cy - r, cy + r do
            for x = cx - r, cx + r do avoid[y * w + x] = true end
        end
    end
    if result.start then avoidAround(result.start.x, result.start.y, 8) end
    if result.hole then avoidAround(result.hole.x, result.hole.y, 8) end
    for _, list in ipairs({ result.barrels or {}, result.boulders or {}, result.chests or {} }) do
        for _, o in ipairs(list) do avoidAround(math.floor(o.x / 10), math.floor(o.y / 10), 5) end
    end
    local function free(x, y)
        local i = y * w + x + 1
        return not avoid[y * w + x] and not keep[i]
    end
    local function set(x, y, t)
        grid:set(x, y, t)
        -- (no decoration grows on another one)
        for dy = -1, 1 do
            for dx = -1, 1 do avoid[(y + dy) * w + x + dx] = true end
        end
    end

    for y = 2, h - 3 do
        for x = 2, w - 3 do
            local t = grid:get(x, y)
            if isOpen(t) and free(x, y) then
                -- ceiling cell: stalactite (only under high ceilings)
                if grid:isSolid(x, y - 1) and grid:get(x, y - 1) ~= T.LAVA
                   and rng:random() < 0.14 * amount then
                    local space = runDown(grid, x, y, 30)
                    local len = math.min(rng:random(1, 5), space - 8)
                    if len > 0 then
                        -- tapered: 3 wide at the root, then 2, then 1
                        local side = rng:random() < 0.5 and -1 or 1
                        local cells = {}
                        for k = 0, len - 1 do
                            cells[#cells + 1] = { x, y + k }
                            if k < len - 1 and k <= 1 then cells[#cells + 1] = { x + side, y + k } end
                            if k < len - 2 and k == 0 then cells[#cells + 1] = { x - side, y + k } end
                        end
                        for _, c in ipairs(cells) do
                            if isOpen(grid:get(c[1], c[2])) and not keep[c[2] * w + c[1] + 1] then set(c[1], c[2], T.STONE) end
                        end
                        stats.stalactites = stats.stalactites + 1
                    end
                -- floor cell: a rock or a small sand pile (only with headroom)
                elseif grid:isSolid(x, y + 1) and grid:get(x, y + 1) ~= T.LAVA
                       and runUp(grid, x, y, 12) >= 12 then
                    local roll = rng:random()
                    if roll < 0.04 * amount then
                        set(x, y, T.STONE)
                        stats.rocks = stats.rocks + 1
                    elseif roll < 0.07 * amount then
                        -- a little heap: 1-2 cells high, 3-5 wide
                        local wdt = rng:random(3, 5)
                        local okAll = true
                        for k = 0, wdt - 1 do
                            if not (isOpen(grid:get(x + k, y)) and free(x + k, y) and grid:isSolid(x + k, y + 1)) then okAll = false end
                        end
                        if okAll then
                            for k = 0, wdt - 1 do
                                set(x + k, y, T.SAND)
                                if k > 0 and k < wdt - 1 then set(x + k, y - 1, T.SAND) end
                            end
                            stats.piles = stats.piles + 1
                        end
                    end
                end
            end
        end
    end

    -- Pockets: sand or water sealed in the rock right behind a ceiling or a
    -- wall, one cell of rock in between. Blast or dig the seal and it pours.
    local wantPockets = math.floor(amount * #(result.rooms or {}) * 0.5 + 0.5)
    stats.pockets = 0
    local function solidBlock(x0, y0, x1, y1)
        for y = y0, y1 do
            for x = x0, x1 do
                local t = grid:get(x, y)
                if not (t == T.STONE or t == T.DIRT) or keep[y * w + x + 1] or avoid[y * w + x] then return false end
            end
        end
        return true
    end
    tries = 0
    while stats.pockets < wantPockets and tries < 600 do
        tries = tries + 1
        local x, y = rng:random(4, w - 5), rng:random(6, h - 7)
        if isOpen(grid:get(x, y)) and free(x, y) then
            local mat = rng:random() < 0.6 and T.SAND or T.WATER
            local pw, ph = rng:random(3, 5), rng:random(3, 4)
            local x0, y0, x1, y1
            if grid:isSolid(x, y - 1) and runDown(grid, x, y, 10) >= 8 then
                -- above a ceiling
                x0, x1 = x - math.floor(pw / 2), x - math.floor(pw / 2) + pw - 1
                y0, y1 = y - 1 - ph, y - 2
            elseif grid:isSolid(x + 1, y) and grid:isSolid(x, y + 1) then
                -- in a wall, at floor level (it pours out over the floor)
                x0, x1 = x + 2, x + 1 + pw
                y0, y1 = y - ph + 1, y
            end
            -- the pocket plus a rock rim must be solid rock now
            if x0 and solidBlock(x0 - 1, y0 - 1, x1 + 1, y1 + 1) then
                for py = y0, y1 do
                    for px = x0, x1 do set(px, py, mat) end
                end
                stats.pockets = stats.pockets + 1
            end
        end
    end

    -- Ledges: a stone shelf 6-10 wide in open air, with room all around
    local want = math.floor(amount * #(result.rooms or {}) * 0.8 + 0.5)
    tries = 0
    while stats.ledges < want and tries < 400 do
        tries = tries + 1
        local lw = rng:random(6, 10)
        local x0, y0 = rng:random(3, w - lw - 4), rng:random(8, h - 12)
        local ok = true
        for y = y0 - 5, y0 + 7 do
            for x = x0 - 3, x0 + lw + 2 do
                if not (isOpen(grid:get(x, y)) and free(x, y)) then ok = false; break end
            end
            if not ok then break end
        end
        if ok then
            for x = x0, x0 + lw - 1 do
                set(x, y0, T.STONE)
                if x > x0 and x < x0 + lw - 1 then set(x, y0 + 1, T.STONE) end
            end
            stats.ledges = stats.ledges + 1
        end
    end
    return stats
end

return Decor
