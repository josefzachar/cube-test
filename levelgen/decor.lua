-- levelgen/decor.lua - Fill the chambers so they don't look (and play) empty
--
-- After the rooms are pasted (levelgen/course.lua), before rock near the
-- chambers turns to dirt:
-- * uneven walls and ceilings (dents and bumps along noise)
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

Decor.ICICLES = 0.7 -- clusters of icicles a room (times the decor amount)
Decor.LEDGE_BOULDER = 0.4 -- of the ledges in open air: a boulder perched near the end
Decor.EARTH_LENSES = 0.5  -- lenses of earth deep in the rock, a room (times the decor amount)
Decor.TRAPDOORS = 0.5     -- timber trapdoors with a boulder over them, a room (times the decor amount)
Decor.ICICLE_ROOM = 22 -- rows of air under a ceiling, at least, for icicles
-- what icicles are made of, only where they belong (now and then gold ore):
-- ice in the ice caves, glass in the glassworks, rock salt in the salt mine
-- - none in the plain caves (glass or ice hanging there looks wrong)
Decor.ICICLE_MATERIALS = { ice = { T.ICE }, glass = { T.GLASS }, salt = { T.SALT } }
function Decor.icicleMaterial(theme, rng)
    local list = Decor.ICICLE_MATERIALS[theme or ""]
    if not list then return nil end
    if rng:random() < 0.1 then return T.GOLD end
    return list[rng:random(1, #list)]
end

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

local function rockAt(grid, x, y)
    local t = grid:get(x, y)
    return t == T.STONE or t == T.DIRT
end

-- Make the chambers' walls and ceilings uneven. A rock cell with air below
-- (ceiling) or beside it (wall), but not above (floor), may be carved out
-- where the noise is high, if there is rock behind it; an air cell under a
-- ceiling or beside a wall may be filled where the noise is low, if there
-- is still room past it. Two rounds, so dents and bumps can be 2 deep.
function Decor.roughen(grid, keep, avoid, rng, amount)
    local w, h = grid.w, grid.h
    local seed = rng:random() * 100
    local changed = 0
    local function ok(x, y) return not keep[y * w + x + 1] and not avoid[y * w + x] end
    for round = 1, 2 do
        local carve, fill = {}, {}
        local cut = 0.72 + 0.08 * round - 0.12 * amount
        local grow = 0.28 - 0.08 * round + 0.12 * amount
        for y = 3, h - 4 do
            for x = 3, w - 4 do
                local n = love.math.noise(x * 0.17 + seed, y * 0.17 + seed * 0.5)
                local t = grid:get(x, y)
                if (t == T.STONE or t == T.DIRT) and ok(x, y) and not isOpen(grid:get(x, y - 1)) then
                    if n > cut then
                        if isOpen(grid:get(x, y + 1)) and rockAt(grid, x, y - 1) and rockAt(grid, x, y - 2) then
                            carve[#carve + 1] = { x, y } -- dent in a ceiling
                        elseif isOpen(grid:get(x - 1, y)) and rockAt(grid, x + 1, y) and rockAt(grid, x + 2, y)
                               and not isOpen(grid:get(x, y + 1)) then
                            carve[#carve + 1] = { x, y } -- dent in a wall (left side open)
                        elseif isOpen(grid:get(x + 1, y)) and rockAt(grid, x - 1, y) and rockAt(grid, x - 2, y)
                               and not isOpen(grid:get(x, y + 1)) then
                            carve[#carve + 1] = { x, y }
                        end
                    end
                elseif isOpen(t) and ok(x, y) and n < grow then
                    if rockAt(grid, x, y - 1) and runDown(grid, x, y, 9) >= 9 then
                        fill[#fill + 1] = { x, y } -- bump under a ceiling
                    elseif rockAt(grid, x - 1, y) and not rockAt(grid, x, y + 1) and isOpen(grid:get(x + 1, y))
                           and isOpen(grid:get(x + 2, y)) and isOpen(grid:get(x + 3, y)) and isOpen(grid:get(x + 4, y)) then
                        fill[#fill + 1] = { x, y } -- bump out of a wall
                    elseif rockAt(grid, x + 1, y) and not rockAt(grid, x, y + 1) and isOpen(grid:get(x - 1, y))
                           and isOpen(grid:get(x - 2, y)) and isOpen(grid:get(x - 3, y)) and isOpen(grid:get(x - 4, y)) then
                        fill[#fill + 1] = { x, y }
                    end
                end
            end
        end
        for _, c in ipairs(carve) do grid:set(c[1], c[2], T.EMPTY); changed = changed + 1 end
        for _, c in ipairs(fill) do grid:set(c[1], c[2], T.STONE); changed = changed + 1 end
    end
    return changed
end

-- The rock around the chambers, after the decorations:
-- * dirt near the chambers, 2-5 cells deep along smooth noise (only stone
--   that isn't designed)
-- * now and then a sealed crevice deep in the rock: a jagged crack 1-2
--   cells wide that no way leads to. Some hold a coin - for a ghost, a
--   digger or a blast to get.
-- Returns stats and the depth field (distance to air before the cracks).
function Decor.underground(grid, keep, rng, p, result)
    local w, h = grid.w, grid.h
    local cells = grid.cells
    local depth = grid:depthField()
    local seed = rng:random() * 100
    local stats = { dirt = 0, crevices = 0, secretCoins = 0 }
    -- Earth: a mantle on the rock, as it lies in a cave - thick on the
    -- floors (washed down, 8-18 cells, rising and thinning smoothly along
    -- the floor), thin under the
    -- ceilings, a few cells on the walls. Its edge against the rock is
    -- smoothed (no flecks). Deep in the rock now and then a lens of earth,
    -- some hollow: a pocket with a coin in it. (Round a room with a gate the
    -- earth stays a thin skin: no digging round the gate. Not the course's
    -- outer rows.)
    local gated = {}
    for _, r in ipairs(result.rooms or {}) do
        if r.gate then
            for y = math.max(0, r.y - 6), math.min(h - 1, r.y + r.h + 5) do
                for x = math.max(0, r.x - 6), math.min(w - 1, r.x + r.w + 5) do gated[y * w + x + 1] = true end
            end
        end
    end
    local function n1(v, k) return love.math.noise(v + seed * k, seed * 0.13 * k) end
    local PASSABLE = require("levelgen.grid").PASSABLE
    local function open(t) return PASSABLE[t] == true end
    local earth = {}
    local function candidate(i, x, y)
        return cells[i] == T.STONE and not keep[i] and depth[i] and x >= 2 and y >= 2 and x < w - 2
    end
    -- Every cell of rock on the air gives the earth a reach - how thick it
    -- lies there (by the way the air is: over a floor, under a ceiling, on a
    -- wall, smooth along it) - and the reach spreads into the rock, a step
    -- costing 2 straight, 3 diagonally (round edges, no columns). Earth is
    -- where some reach gets.
    local rem, kind, buckets, top = {}, {}, {}, 0
    for i = 1, w * h do
        if not open(cells[i]) then
            local x, y = (i - 1) % w, math.floor((i - 1) / w)
            if x > 0 and y > 0 and x < w - 1 and y < h - 1 then
                local up, down = open(cells[i - w]), open(cells[i + w])
                -- (a floor is under a room's air, not a crack's: 4 rows of it)
                if up then
                    for k = 2, 4 do
                        if y - k < 0 or not open(cells[i - k * w]) then up = false; break end
                    end
                end
                local side = open(cells[i - 1]) or open(cells[i + 1])
                if up or down or side then
                    local band, k
                    if gated[i] then
                        band, k = 2 + math.floor(love.math.noise(x * 0.04 + seed, y * 0.04 - seed) * 4), "gate"
                    elseif up then
                        band, k = 8 + n1(x * 0.025, 1) * 10, "floor"  -- 8..18 on a floor
                    elseif down then
                        band, k = 2 + n1(x * 0.04, 3) * 4, "ceil"     -- 2..6 under a ceiling
                    else
                        band, k = 4 + n1(y * 0.05 + x * 0.01, 4) * 5, "wall" -- 4..9 on a wall
                    end
                    local b = math.floor(band * 2 + 0.5)
                    if b > (rem[i] or -1) then
                        rem[i], kind[i] = b, k
                        buckets[b] = buckets[b] or {}
                        buckets[b][#buckets[b] + 1] = i
                        if b > top then top = b end
                    end
                end
            end
        end
    end
    local STEPS = { { 1, 0, 2 }, { -1, 0, 2 }, { 0, 1, 2 }, { 0, -1, 2 }, { 1, 1, 3 }, { -1, 1, 3 }, { 1, -1, 3 }, { -1, -1, 3 } }
    for b = top, 0, -1 do
        local list = buckets[b]
        if list then
            for _, i in ipairs(list) do
                if rem[i] == b then
                    local x, y = (i - 1) % w, math.floor((i - 1) / w)
                    for _, st in ipairs(STEPS) do
                        local nx, ny, nb = x + st[1], y + st[2], b - st[3]
                        if nb >= 0 and nx >= 0 and ny >= 0 and nx < w and ny < h then
                            local j = ny * w + nx + 1
                            if not open(cells[j]) and nb > (rem[j] or -1) then
                                rem[j], kind[j] = nb, kind[i]
                                buckets[nb] = buckets[nb] or {}
                                buckets[nb][#buckets[nb] + 1] = j
                            end
                        end
                    end
                end
            end
        end
    end
    -- (the desert: no earth - its floors are sand, deep; walls and
    -- ceilings bare sandstone, the rock's colour there)
    local desert = p.theme == "desert"
    for i in pairs(rem) do
        local x, y = (i - 1) % w, math.floor((i - 1) / w)
        if candidate(i, x, y) and (not desert or kind[i] == "floor") then earth[i] = true end
    end
    -- smooth its edge: twice, a cell goes with most of its neighbours
    for _ = 1, 2 do
        local flip = {}
        for i = 1, w * h do
            local x, y = (i - 1) % w, math.floor((i - 1) / w)
            if candidate(i, x, y) and not gated[i] then
                local n, solid = 0, 0
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        if dx ~= 0 or dy ~= 0 then
                            local j = (y + dy) * w + x + dx + 1
                            if not open(cells[j]) then
                                solid = solid + 1
                                if earth[j] then n = n + 1 end
                            end
                        end
                    end
                end
                if earth[i] and n * 3 < solid then flip[i] = false
                elseif not earth[i] and n * 3 > solid * 2 then flip[i] = true end
            end
        end
        for i, v in pairs(flip) do earth[i] = v or nil end
    end
    -- (the ice caves: no earth either - the rock is glazed with ice, 3
    -- cells of it along the air, the snow lies on that: levelgen/themes.lua)
    local icy = p.theme == "ice"
    local hot = p.theme == "volcanic" -- (its lenses are lava: sealed in the rock - break one open and it runs)
    for i in pairs(earth) do
        if icy then
            if (depth[i] or 99) <= 3 then cells[i] = T.ICE end
        else
            cells[i] = desert and T.SAND or T.DIRT
        end
        stats.dirt = stats.dirt + 1
    end
    if desert then
        -- sand lies only where it can't run: rock or sand under it and on both
        -- sides below (bottom row up; what would run stays rock)
        for y = h - 2, 1, -1 do
            for x = 1, w - 2 do
                local i = y * w + x + 1
                if earth[i] and cells[i] == T.SAND then
                    for _, j in ipairs({ i + w, i + w - 1, i + w + 1 }) do
                        if open(cells[j]) then cells[i] = T.STONE; break end
                    end
                end
            end
        end
    end
    -- lenses of earth deep in the rock, some hollow with a coin
    stats.lenses, stats.pockets = 0, 0
    local lensRng = love.math.newRandomGenerator((p.seed or 1) * 3571 + 11) -- (its own: the rest stays as it was)
    local geo = p.theme == "glass" -- (the glassworks is cut square: a box, a square hollow)
    local wantLenses = math.floor((p.decor or 0) * #(result.rooms or {}) * Decor.EARTH_LENSES + 0.5)
    result.coins = result.coins or {}
    for _ = 1, wantLenses * 30 do
        if stats.lenses >= wantLenses then break end
        local cx, cy = lensRng:random(8, w - 9), lensRng:random(8, h - 9)
        local a, b = lensRng:random(6, 11), lensRng:random(3, 5)
        local ok = true
        for y = cy - b - 2, cy + b + 2 do
            for x = cx - a - 2, cx + a + 2 do
                local i = y * w + x + 1
                if cells[i] ~= T.STONE or keep[i] or gated[i] or (depth[i] or 0) < 4 then ok = false; break end
            end
            if not ok then break end
        end
        if ok then
            local ph = lensRng:random() * 6.28
            for y = cy - b - 1, cy + b + 1 do
                for x = cx - a - 1, cx + a + 1 do
                    local ang = math.atan2((y - cy) / b, (x - cx) / a)
                    local wob = 1 + 0.18 * math.sin(ang * 3 + ph)
                    if geo or ((x - cx) / a) ^ 2 + ((y - cy) / b) ^ 2 <= wob * wob then cells[y * w + x + 1] = desert and T.SAND or (icy and T.ICE or (hot and T.LAVA or T.DIRT)) end
                end
            end
            stats.lenses = stats.lenses + 1
            if lensRng:random() < 0.4 and not desert and not hot then
                -- hollow: a pocket of air in it, a coin on its floor
                local pa, pb = math.max(2, math.floor(a / 2)), math.max(1, math.floor(b / 2))
                for y = cy - pb, cy + pb do
                    for x = cx - pa, cx + pa do
                        if geo or ((x - cx) / (pa + 0.5)) ^ 2 + ((y - cy) / (pb + 0.5)) ^ 2 <= 1 then cells[y * w + x + 1] = T.EMPTY end
                    end
                end
                result.coins[#result.coins + 1] = { x = (cx + 0.5) * 10, y = (cy + pb - 0.5) * 10, secret = true }
                stats.pockets = stats.pockets + 1
                stats.secretCoins = stats.secretCoins + 1
            end
        end
    end

    local amount = p.decor or 0
    local want = math.floor(amount * #(result.rooms or {}) * 0.6 + 0.5)
    local used = {}
    local function solidDeep(x, y)
        if x < 3 or y < 3 or x > w - 4 or y > h - 4 then return false end
        local i = y * w + x + 1
        local t = cells[i]
        return (t == T.STONE or t == T.DIRT) and not keep[i] and (depth[i] or 0) >= 3 and not used[i]
    end
    local tries = 0
    result.coins = result.coins or {}
    while stats.crevices < want and tries < 400 do
        tries = tries + 1
        local x, y = rng:random(4, w - 5), rng:random(4, h - 5)
        if solidDeep(x, y) and (depth[y * w + x + 1] or 0) >= 5 then
            -- a random walk, mostly sideways or slanted, with a jagged edge
            local ang = rng:random() * math.pi
            if math.abs(math.sin(ang)) > 0.8 then ang = ang * 0.5 end
            local len = rng:random(8, 18)
            local crack, fx, fy = {}, x + 0.5, y + 0.5
            for _ = 1, len do
                local cx, cy = math.floor(fx), math.floor(fy)
                if not solidDeep(cx, cy) then break end
                crack[#crack + 1] = { cx, cy }
                -- now and then 2 wide
                if rng:random() < 0.4 and solidDeep(cx, cy + 1) then crack[#crack + 1] = { cx, cy + 1 } end
                ang = ang + (rng:random() - 0.5) * 0.9
                fx, fy = fx + math.cos(ang), fy + math.sin(ang) * 0.8
            end
            if #crack >= 6 then
                for _, c in ipairs(crack) do cells[c[2] * w + c[1] + 1] = T.EMPTY end
                -- keep the next cracks away from this one
                for _, c in ipairs(crack) do
                    for dy = -3, 3 do
                        for dx = -3, 3 do used[(c[2] + dy) * w + c[1] + dx + 1] = true end
                    end
                end
                stats.crevices = stats.crevices + 1
                if rng:random() < 0.5 then
                    local c = crack[math.floor(#crack / 2) + 1]
                    result.coins[#result.coins + 1] = { x = (c[1] + 0.5) * 10, y = (c[2] + 0.5) * 10, secret = true }
                    stats.secretCoins = stats.secretCoins + 1
                end
            end
        end
    end
    return stats, depth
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

    -- Rough walls and ceilings: dents into the rock and bumps out of it
    -- along smooth noise (floors stay as they are: the ball rolls there)
    -- (the glassworks is cut square: no dents, no stalactites, no lone rocks)
    local geo = p.theme == "glass"
    stats.rough = not geo and Decor.roughen(grid, keep, avoid, rng, amount) or 0

    for y = 2, geo and 1 or h - 3 do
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

    Decor.lastLedges = {}
    -- Ledges: a shelf 6-10 wide in open air, with room all around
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
            -- (built of what the room's stonework is: levelgen/rooms.lua
            -- Rooms.dressStructure)
            local mat, home = T.STONE, nil
            for _, r in ipairs(result.rooms or {}) do
                if x0 >= r.x and x0 < r.x + r.w and y0 >= r.y and y0 < r.y + r.h then home = r; break end
            end
            if home and home.material then mat = home.material end
            for x = x0, x0 + lw - 1 do
                set(x, y0, mat)
                if x > x0 and x < x0 + lw - 1 then set(x, y0 + 1, mat) end
            end
            if home and mat ~= T.STONE then home.structure = mat end
            stats.ledges = stats.ledges + 1
            Decor.lastLedges[#Decor.lastLedges + 1] = { x0 = x0, y0 = y0, lw = lw }
        end
    end

    -- Icicles: big tapered ones of what breaks, under the high ceilings -
    -- ice, glass, rock salt by the biome, now and then gold ore. They hold
    -- on by their root (src/collapse.lua): break the root (a fast or heavy
    -- ball through glass, heat on ice, water on salt, a blast) and the rest
    -- comes down as a body - glass shatters as it lands, ore cracks into
    -- nuggets. Room enough under them to fly by.
    stats.icicles = 0
    -- (their own random numbers: the rest of the decor stays as it was)
    local rng = love.math.newRandomGenerator((p.seed or 1) * 7349 + 11)
    Decor.lastIcicles = {} -- (their cells: levelgen/course.lua takes them away if they closed a way)
    Decor.lastIcicleList = {} -- (each one: its root row and tip - the ice caves' drop when the ball passes, src/icefall.lua)
    local wantIcicles = Decor.ICICLE_MATERIALS[p.theme or ""] and p.theme ~= "glass" and math.floor(amount * #(result.rooms or {}) * Decor.ICICLES + 0.5) or 0
    -- (the ceiling cells with room under them, a few picked at random)
    local roots = {}
    for y = 3, h - 24 do
        for x = 4, w - 12 do
            local up = grid:get(x, y - 1)
            if (up == T.STONE or up == T.DIRT) and isOpen(grid:get(x, y)) and free(x, y) then roots[#roots + 1] = { x, y } end
        end
    end
    tries = 0
    while stats.icicles < wantIcicles and tries < 300 and #roots > 0 do
        tries = tries + 1
        local pick = roots[rng:random(1, #roots)]
        local x, y = pick[1], pick[2]
        if free(x, y) then
            local space = runDown(grid, x, y, 60)
            if space >= Decor.ICICLE_ROOM then
                local mat = Decor.icicleMaterial(p.theme, rng)
                -- one to three side by side, each its own width and length
                local n, cx = rng:random(1, 3), x
                local ok = false
                for _ = 1, n do
                    local root = rng:random(3, 7)
                    local len = math.min(rng:random(6, 16), space - 12)
                    -- (its root under rock all along, nothing designed in the way)
                    local fits = len >= 4
                    for k = 0, root - 1 do
                        local c = cx + k
                        local up = grid:get(c, y - 1)
                        if not (up == T.STONE or up == T.DIRT) or not isOpen(grid:get(c, y)) or not free(c, y) then fits = false end
                    end
                    if fits then
                        Decor.lastIcicleList[#Decor.lastIcicleList + 1] = { x0 = cx, x1 = cx + root - 1, y = y, tip = y + len - 1, mat = mat }
                        for r = 0, len - 1 do
                            local half = (root / 2) * (1 - r / len) ^ 0.7 -- (blunt: a cone, not a thin column)
                            local mid = cx + (root - 1) / 2
                            for c = math.floor(mid - half + 0.5), math.floor(mid + half - 0.5) do
                                if isOpen(grid:get(c, y + r)) and not keep[(y + r) * w + c + 1] then
                                    set(c, y + r, mat); Decor.lastIcicles[#Decor.lastIcicles + 1] = { c, y + r }
                                end
                            end
                            local mc = math.floor(mid + 0.5)
                            if half < 0.5 and isOpen(grid:get(mc, y + r)) and not keep[(y + r) * w + mc + 1] then
                                set(mc, y + r, mat); Decor.lastIcicles[#Decor.lastIcicles + 1] = { mc, y + r }
                            end
                        end
                        ok = true
                    end
                    cx = cx + root + rng:random(1, 2)
                end
                if ok then stats.icicles = stats.icicles + 1 end
            end
        end
    end

    -- Timber trapdoors: a pocket in a ceiling with a small boulder in it, sitting
    -- on old timber across its mouth (the frame of rock round it holds the
    -- timber). Burn it or blow it and the boulder comes down.
    stats.trapdoors, stats.perched = 0, 0
    -- (their own random numbers: the rest of the decor stays as it was)
    local rng = love.math.newRandomGenerator((p.seed or 1) * 5113 + 29)
    -- a boulder perched near the end of a ledge now and then: nudge it off
    for _, L in ipairs(Decor.lastLedges) do
        if rng:random() < Decor.LEDGE_BOULDER then
            local bx = rng:random() < 0.5 and (L.x0 + 2) or (L.x0 + L.lw - 3)
            local room = true
            for y = L.y0 - 7, L.y0 - 1 do
                for x = bx - 3, bx + 3 do if not isOpen(grid:get(x, y)) then room = false end end
            end
            if room then
                result.boulders = result.boulders or {}
                result.boulders[#result.boulders + 1] = { x = (bx + 0.5) * 10, y = (L.y0 - 3) * 10, size = 60 }
                stats.perched = stats.perched + 1
            end
        end
    end
    local wantDoors = math.floor(amount * #(result.rooms or {}) * Decor.TRAPDOORS + 0.5)
    local doorRoots = {}
    for y = 10, h - 20 do
        for x = 3, w - 14 do
            local up = grid:get(x, y - 1)
            if (up == T.STONE or up == T.DIRT) and isOpen(grid:get(x, y)) and not keep[y * w + x + 1] then doorRoots[#doorRoots + 1] = { x, y } end
        end
    end
    tries = 0
    while stats.trapdoors < wantDoors and tries < 1500 and #doorRoots > 0 do
        tries = tries + 1
        local pick = doorRoots[rng:random(1, #doorRoots)]
        local x, y = pick[1], pick[2]
        local W = rng:random(7, 9)
        local ok = runDown(grid, x + math.floor(W / 2), y, 40) >= 16
        -- rock all round the pocket (frame and lid), nothing designed there
        for yy = y - 7, y - 1 do
            for xx = x - 1, x + W do
                local t = grid:get(xx, yy)
                if not (t == T.STONE or t == T.DIRT) or keep[yy * w + xx + 1] then ok = false end
            end
        end
        -- the mouth: air under the whole span
        for xx = x, x + W - 1 do if not isOpen(grid:get(xx, y)) or keep[y * w + xx + 1] then ok = false end end
        if ok then
            for yy = y - 6, y - 2 do
                for xx = x + 1, x + W - 2 do grid:set(xx, yy, T.EMPTY) end
            end
            for xx = x, x + W - 1 do grid:set(xx, y - 1, T.BEAM) end
            result.boulders = result.boulders or {}
            if (x + y) % 2 == 0 then
                -- (every other one: full of small rocks - a rockfall when it goes)
                local Rooms = require("levelgen.rooms")
                local d = Rooms.RUBBLE_STEP
                for row = 0, 1 do
                    local cy = y - 1 - 1.3 - row * d * 0.87
                    local cx = x + 1 + 1.3 + (row % 2) * d / 2
                    while cx <= x + W - 1 - 1.3 do
                        result.boulders[#result.boulders + 1] = { x = cx * 10, y = cy * 10, size = 22 + (math.floor(cx * 7 + cy) % 6), density = Rooms.RUBBLE_DENSITY }
                        cx = cx + d
                    end
                end
            else
                result.boulders[#result.boulders + 1] = { x = (x + W / 2) * 10, y = (y - 3) * 10, size = 40 }
            end
            for xx = x - 1, x + W do
                for yy = y - 7, y + 2 do avoid[yy * w + xx] = true end
            end
            stats.trapdoors = stats.trapdoors + 1
        end
    end
    return stats
end

return Decor
