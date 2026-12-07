-- levelgen/generator.lua - Level generation pipeline
--
-- generate(params) -> result:
--   grid      Grid of cell types (before settling)
--   start     {x, y}            tee cell
--   hole      {x, y}            hole centre cell (5x5 diamond of WIN_HOLE)
--   boulders  {{x, y, size}}    pixel positions (game format)
--   barrels   {{x, y}}          pixel positions
--   gate      {x, y, r, kind, solvers, required} or nil (see Generator.GATES)
--   gateBall  ball that opens the gate (in a chest or given from the start)
--   balls     availableBalls table (game format)
--   meta      {archetype, warnings = {}, timings}
--
-- Deterministic for a given seed. Uses its own random generator and never
-- touches math.random.

local Grid = require("levelgen.grid")
local Archetypes = require("levelgen.archetypes")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Generator = {}

local floor = math.floor

local function makeNoise(rng)
    local ox, oy = rng:random() * 1000, rng:random() * 1000
    local noise = love.math.noise
    local function noise1(x, salt)
        local v, amp, freq, norm = 0, 1, 1, 0
        for _ = 1, 3 do
            v = v + noise(x * freq + ox, salt * 7.31 + oy) * amp
            norm = norm + amp; amp = amp * 0.5; freq = freq * 2
        end
        return v / norm
    end
    local function noise2(x, y, salt)
        local v, amp, freq, norm = 0, 1, 1, 0
        for _ = 1, 3 do
            v = v + noise(x * freq + ox, y * freq + oy, salt * 3.17) * amp
            norm = norm + amp; amp = amp * 0.5; freq = freq * 2
        end
        return v / norm
    end
    return noise1, noise2
end

local function inRegion(r, x, y)
    return r and x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1
end

---------------------------------------------------------------------------
-- Shape clean-up on the solid mask
---------------------------------------------------------------------------

local function addBorders(solid, w, h)
    for x = 0, w - 1 do
        solid[x + 1] = 1
        solid[(h - 1) * w + x + 1] = 1
        solid[(h - 2) * w + x + 1] = 1
    end
    for y = 0, h - 1 do
        solid[y * w + 1] = 1
        solid[y * w + w] = 1
    end
end

local function smooth(solid, w, h, passes)
    for _ = 1, passes do
        local nxt = {}
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local i = y * w + x + 1
                if x == 0 or y == 0 or x == w - 1 or y >= h - 2 then
                    nxt[i] = solid[i]
                else
                    local n = 0
                    for dy = -1, 1 do
                        local row = (y + dy) * w + 1
                        for dx = -1, 1 do n = n + solid[row + x + dx] end
                    end
                    n = n - solid[i]
                    nxt[i] = n >= 5 and 1 or (n <= 3 and 0 or solid[i])
                end
            end
        end
        for i = 1, #nxt do solid[i] = nxt[i] end
    end
end

-- Remove tiny floating specks and small air pockets nobody can reach
-- (large closed caves stay; they are just not part of the route)
local function cleanup(solid, w, h, keepLargestAir)
    local g = Grid.new(w, h)
    for i = 1, w * h do g.cells[i] = solid[i] == 1 and T.STONE or T.EMPTY end

    -- Solid specks not touching the border
    local _, solids = g:components(function(t) return t == T.STONE end)
    for _, c in ipairs(solids) do
        if c.size < 20 then
            for _, i in ipairs(c.cells) do solid[i] = 0 end
        end
    end

    -- Air pockets
    for i = 1, w * h do g.cells[i] = solid[i] == 1 and T.STONE or T.EMPTY end
    local _, airs = g:components(function(t) return t == T.EMPTY end)
    local largest = 0
    for id, c in ipairs(airs) do
        if largest == 0 or c.size > airs[largest].size then largest = id end
    end
    local pocketLimit = keepLargestAir and math.max(300, w * h * 0.03) or 30
    for id, c in ipairs(airs) do
        if id ~= largest and c.size < pocketLimit then
            for _, i in ipairs(c.cells) do solid[i] = 1 end
        end
    end
end

---------------------------------------------------------------------------
-- Materials
---------------------------------------------------------------------------

local function assignMaterials(grid, solid, p, noise2)
    local w, h = grid.w, grid.h
    for i = 1, w * h do grid.cells[i] = solid[i] == 1 and T.DIRT or T.EMPTY end
    local depth = grid:depthField()
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local i = y * w + x + 1
            if solid[i] == 1 then
                local t = T.DIRT
                local d = depth[i] or 999
                if x == 0 or y == 0 or x == w - 1 or y >= h - 2 then
                    t = T.STONE
                else
                    local localDirt = p.dirtDepth * (0.6 + 0.8 * noise2(x * 0.05, y * 0.05, 31))
                    if d > localDirt and noise2(x * 0.035, y * 0.035, 32) < p.stoneCore * 0.95 + 0.02 then
                        t = T.STONE
                    end
                    if d <= 4 and p.outcrops > 0 and noise2(x * 0.09, y * 0.09, 33) > 1 - p.outcrops * 0.22 then
                        t = T.STONE
                    end
                end
                grid.cells[i] = t
            end
        end
    end
end

---------------------------------------------------------------------------
-- Tee and hole
---------------------------------------------------------------------------

local HOLE_PATTERN = {}
for dy = -2, 2 do
    for dx = -2, 2 do
        if math.abs(dx) + math.abs(dy) <= 2 then HOLE_PATTERN[#HOLE_PATTERN + 1] = { dx, dy } end
    end
end
Generator.HOLE_PATTERN = HOLE_PATTERN

local function isBorder(grid, x, y)
    return x <= 0 or y <= 0 or x >= grid.w - 1 or y >= grid.h - 2
end

local function pickStart(grid, spots, hints, rng)
    local inHint = {}
    for _, s in ipairs(spots) do
        if inRegion(hints.start, s.x, s.y) and s.x > 3 and s.x < grid.w - 4 then inHint[#inHint + 1] = s end
    end
    local pool = #inHint > 0 and inHint or spots
    if #pool == 0 then return nil end
    -- Prefer high spots (smaller y) so the level plays "downhill" from the tee
    table.sort(pool, function(a, b) return a.y < b.y end)
    local topN = math.max(1, floor(#pool * 0.3))
    return pool[rng:random(1, topN)]
end

local function pickHole(grid, spots, start, hints, p)
    local dist = grid:distanceField({ { x = start.x, y = start.y } })
    local candidates = {}
    for _, s in ipairs(spots) do
        local d = dist[s.y * grid.w + s.x + 1]
        if d and s.x > 4 and s.x < grid.w - 5 and s.groundY < grid.h - 3 then
            local dx, dy = s.x - start.x, s.y - start.y
            if dx * dx + dy * dy > 20 * 20 then
                candidates[#candidates + 1] = { spot = s, d = d, hinted = inRegion(hints.hole, s.x, s.y) }
            end
        end
    end
    if #candidates == 0 then return nil end
    local hinted = {}
    for _, c in ipairs(candidates) do if c.hinted then hinted[#hinted + 1] = c end end
    local pool = #hinted >= 5 and hinted or candidates
    table.sort(pool, function(a, b) return a.d < b.d end)
    local idx = math.max(1, math.min(#pool, floor(p.holeDistance * (#pool - 1)) + 1))
    return pool[idx].spot
end

local function carveHole(grid, spot)
    local hx, hy = spot.x, spot.groundY + 1
    for _, o in ipairs(HOLE_PATTERN) do
        local x, y = hx + o[1], hy + o[2]
        if not isBorder(grid, x, y) then grid:set(x, y, T.WIN_HOLE) end
    end
    -- Keep the air above the cup open
    for y = hy - 5, hy - 3 do
        for x = hx - 2, hx + 2 do
            if not isBorder(grid, x, y) and grid:isSolid(x, y) then grid:set(x, y, T.EMPTY) end
        end
    end
    return { x = hx, y = hy }
end

---------------------------------------------------------------------------
-- Hazards and objects
---------------------------------------------------------------------------

-- Surface y at column x near `nearY` (first solid cell with passable cell above)
local function surfaceAt(grid, x, nearY)
    for y = math.max(1, nearY - 12), math.min(grid.h - 2, nearY + 12) do
        if grid:isSolid(x, y) and grid:get(x, y - 1) == T.EMPTY then return y end
    end
    return nil
end

local function farFrom(spot, points, minDist)
    for _, pt in ipairs(points) do
        local dx, dy = spot.x - pt.x, spot.y - pt.y
        if dx * dx + dy * dy < minDist * minDist then return false end
    end
    return true
end

local function pickSpot(rng, spots, avoid, minDist, filter)
    for _ = 1, 40 do
        if #spots == 0 then return nil end
        local s = spots[rng:random(1, #spots)]
        if farFrom(s, avoid, minDist) and (not filter or filter(s)) then return s end
    end
    return nil
end

local function isDiggable(t)
    return t == T.DIRT or t == T.STONE
end

local function addBunker(grid, spot, p, rng)
    local rx = floor(4 + p.bunkerSize * 12 * math.sqrt(p.scale) + rng:random() * 3)
    local ry = floor(2 + p.bunkerSize * 4 + rng:random() * 2)
    local gy = spot.groundY
    for y = gy, gy + ry do
        for x = spot.x - rx, spot.x + rx do
            local dx, dy = (x - spot.x) / rx, (y - gy) / ry
            if dx * dx + dy * dy <= 1 and not isBorder(grid, x, y) and isDiggable(grid:get(x, y)) then
                grid:set(x, y, T.SAND)
            end
        end
    end
end

local function addPond(grid, spot, p, rng, frozen)
    local rx = floor(5 + p.pondSize * 14 + rng:random() * 3)
    local depth = floor(3 + p.pondSize * 6)
    local gy = spot.groundY
    local gl = surfaceAt(grid, spot.x - rx - 1, gy)
    local gr = surfaceAt(grid, spot.x + rx + 1, gy)
    if not gl or not gr then return false end
    local waterLevel = math.max(gy, gl, gr) + 1
    for y = gy - 1, gy + depth do
        for x = spot.x - rx, spot.x + rx do
            local dx, dy = (x - spot.x) / rx, (y - gy) / depth
            if dy <= 1 and dx * dx + math.max(dy, 0) ^ 2 <= 1 and not isBorder(grid, x, y) then
                local t = grid:get(x, y)
                if isDiggable(t) or t == T.EMPTY then
                    if y >= waterLevel then
                        grid:set(x, y, (frozen and y == waterLevel) and T.ICE or T.WATER)
                    elseif isDiggable(t) then
                        grid:set(x, y, T.EMPTY)
                    end
                end
            end
        end
    end
    return true
end

local function addIcePatch(grid, spot, rng)
    local half = rng:random(3, 9)
    for x = spot.x - half, spot.x + half do
        local sy = surfaceAt(grid, x, spot.groundY)
        if sy and not isBorder(grid, x, sy) and isDiggable(grid:get(x, sy)) then
            grid:set(x, sy, T.ICE)
            if rng:random() < 0.5 and isDiggable(grid:get(x, sy + 1)) then grid:set(x, sy + 1, T.ICE) end
        end
    end
end

local function addSandPile(grid, spot, rng)
    local half = rng:random(3, 8)
    local height = rng:random(3, 7)
    for dy = 0, height - 1 do
        local rowHalf = floor(half * (1 - dy / height))
        for x = spot.x - rowHalf, spot.x + rowHalf do
            local y = spot.y - dy
            if grid:get(x, y) == T.EMPTY then grid:set(x, y, T.SAND) end
        end
    end
end

local function hasClearance(grid, spot, halfW, height)
    for y = spot.y - height + 1, spot.y do
        for x = spot.x - halfW, spot.x + halfW do
            if grid:get(x, y) ~= T.EMPTY then return false end
        end
    end
    return true
end

---------------------------------------------------------------------------
-- Gates: obstacles that need one of a set of balls ("solvers")
---------------------------------------------------------------------------

local ALL_SOLVERS = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "growing" }

-- shape: "block" (chokepoint on the route, else a shell around the hole),
--        "bury" (mound over the hole), "dune" (hole inside a sand dune),
--        "underwater" (hole on the floor of a lake dug around it),
--        "pillar" (hole on top of a tall stone pillar)
-- required: false if the standard ball can do it too (then it is an obstacle,
--           not a gate, and chests don't have to hold a solver)
Generator.GATES = {
    ["ice wall"]       = { shape = "block", material = T.ICE,   solvers = { "heavy", "exploding", "bullet" }, required = true },
    ["rock plug"]      = { shape = "block", material = T.STONE, solvers = { "exploding", "bullet" }, required = true },
    ["buried in sand"] = { shape = "dune",  solvers = { "heavy", "bullet", "exploding" }, required = true },
    ["buried in dirt"] = { shape = "bury",  material = T.DIRT,  solvers = { "heavy", "bullet", "exploding", "growing" }, required = true },
    ["underwater"]     = { shape = "underwater", solvers = ALL_SOLVERS, required = false },
    -- every ball can shoot higher than any level, so the pillar is only a
    -- precision obstacle, not a gate
    ["high pillar"]    = { shape = "pillar", solvers = ALL_SOLVERS, required = false },
}
Generator.GATE_ORDER = { "ice wall", "rock plug", "buried in sand", "buried in dirt", "underwater", "high pillar" }

-- What the standard ball can get through: air, water, and sand/dirt (it digs
-- them with hard hits). Stone and ice stop it.
local function standardPass(t)
    return Grid.PASSABLE[t] or t == T.SAND or t == T.DIRT
end

-- Can a ball starting at `from` touch any cell of the hole? `blocked` cells
-- count as walls; `pass` decides what the ball gets through.
local function touchesHole(grid, from, hole, pass, blocked)
    local saved = {}
    for i in pairs(blocked) do saved[i] = grid.cells[i]; grid.cells[i] = T.STONE end
    local dist = grid:distanceField({ from }, pass)
    for i, t in pairs(saved) do grid.cells[i] = t end
    for _, o in ipairs(HOLE_PATTERN) do
        if dist[(hole.y + o[2]) * grid.w + hole.x + o[1] + 1] then return true end
    end
    return false
end

-- Turn the cells of growing discs into `material` until the hole can't be
-- touched any more. `pass` says what counts as open (and gets filled).
local function sealAt(grid, start, hole, cx, cy, maxR, material, pass, extra)
    local w = grid.w
    local function discCells(r)
        local cells = {}
        for y = cy - r, cy + r do
            for x = cx - r, cx + r do
                local t = grid:get(x, y)
                if t and (x - cx) ^ 2 + (y - cy) ^ 2 <= r * r and pass(t) and t ~= T.WIN_HOLE
                   and not isBorder(grid, x, y) then
                    cells[y * w + x + 1] = true
                end
            end
        end
        return cells
    end
    for r = 2, maxR do
        if not touchesHole(grid, start, hole, pass, discCells(r)) then
            local rr = r + (extra or 0)
            for i in pairs(discCells(rr)) do grid.cells[i] = material end
            return rr
        end
    end
    return nil
end

local function blockRoute(grid, start, hole, def)
    local w = grid.w
    -- Hard gates (ice, stone) must also stop the standard ball digging round
    -- them through dirt and sand; burials are made of the diggable material
    -- itself, so for them only the open space counts
    local pass = def.shape == "bury" and function(t) return Grid.PASSABLE[t] end or standardPass
    if not touchesHole(grid, start, hole, pass, {}) then return nil, "hole not reachable" end
    if def.shape == "block" then
        local target = { x = hole.x, y = hole.y - 3 }
        local dist, parent = grid:distanceField({ start }, pass)
        local path = {}
        local i = dist[target.y * w + target.x + 1] and (target.y * w + target.x + 1) or nil
        while i do path[#path + 1] = i; i = parent[i] end
        if #path > 30 then
            for _, frac in ipairs({ 0.45, 0.6, 0.35, 0.7 }) do
                local pi = path[floor(#path * frac)]
                local cx, cy = (pi - 1) % w, floor((pi - 1) / w)
                local r = sealAt(grid, start, hole, cx, cy, 10, def.material, pass, 1)
                if r then return { x = cx, y = cy, r = r } end
            end
        end
    end
    -- Shell around the hole (for burials: a thick mound)
    local r = sealAt(grid, start, hole, hole.x, hole.y, 12, def.material, pass, def.shape == "bury" and 3 or 1)
    if r then return { x = hole.x, y = hole.y, r = r, dome = true } end
    return nil, "could not seal the hole"
end

local function clearHole(grid, hole, t)
    for _, o in ipairs(HOLE_PATTERN) do
        local x, y = hole.x + o[1], hole.y + o[2]
        if grid:get(x, y) == T.WIN_HOLE then grid:set(x, y, t) end
    end
end

-- Put the hole down at the bottom of a big lake dug around it: the hole sits
-- on the lake floor with water all around it
local function sinkHole(grid, hole, rng)
    local hx, gy = hole.x, hole.y - 1
    local rx, gl, gr
    for tryRx = rng:random(12, 18), 8, -2 do
        gl = surfaceAt(grid, hx - tryRx - 1, gy)
        gr = surfaceAt(grid, hx + tryRx + 1, gy)
        if gl and gr then rx = tryRx; break end
    end
    if not rx then return nil, "no room for a lake" end
    -- The water stays below the lower rim; dig deep enough below that
    local level = math.max(gy, gl, gr) + 1
    local depth = (level - gy) + rng:random(10, 14)
    clearHole(grid, hole, T.DIRT)
    for y = gy - 1, gy + depth do
        for x = hx - rx, hx + rx do
            -- tub-shaped basin with a flat floor (sqrt(1 - dx^4) stays near 1
            -- across the middle), so the hole lies free on the bottom
            local dx = math.abs(x - hx) / rx
            local floorY = math.floor(gy + depth * math.sqrt(math.max(0, 1 - dx ^ 4)) + 0.5)
            -- everything goes, including bunkers or ice placed here earlier
            if dx <= 1 and y <= floorY and not isBorder(grid, x, y) and grid:get(x, y) ~= T.EMPTY then
                grid:set(x, y, T.EMPTY)
            end
        end
    end
    local bottom = gy
    while bottom < grid.h - 3 and not grid:isSolid(hx, bottom) do bottom = bottom + 1 end
    -- The hole rests on the floor: its lowest cell sits right above it
    local newHole = { x = hx, y = bottom - 3 }
    for _, o in ipairs(HOLE_PATTERN) do grid:set(hx + o[1], newHole.y + o[2], T.WIN_HOLE) end
    for y = level, bottom + 3 do
        for x = hx - rx - 1, hx + rx + 1 do
            if grid:get(x, y) == T.EMPTY and not isBorder(grid, x, y) then grid:set(x, y, T.WATER) end
        end
    end
    return newHole, { x = hx, y = level, r = rx }
end

-- Bury the hole inside a big sand dune: sand above the ground and in place of
-- the ground around the hole, so the hole touches nothing but sand
local function buryInDune(grid, hole, rng)
    local hx, gy = hole.x, hole.y - 1
    local rx, up, down = rng:random(12, 16), rng:random(8, 12), rng:random(7, 9)
    for y = gy - up, gy + down do
        for x = hx - rx, hx + rx do
            local dx = (x - hx) / rx
            local dy = y < gy and (y - gy) / up or (y - gy) / down
            local t = grid:get(x, y)
            if t and dx * dx + dy * dy <= 1 and t ~= T.WIN_HOLE and not isBorder(grid, x, y) then
                grid:set(x, y, T.SAND)
            end
        end
    end
    return { x = hx, y = gy, r = rx }
end

-- Put the hole on top of a tall stone pillar
local function raiseHole(grid, hole, rng)
    local hx, gy = hole.x, hole.y - 1
    local top = math.max(10, gy - rng:random(22, 36))
    if gy - top < 14 then return nil, "no room for a pillar" end
    for y = top - 10, top - 1 do
        for x = hx - 4, hx + 4 do
            if grid:isSolid(x, y) then return nil, "no headroom for a pillar" end
        end
    end
    for y = top, gy + 3 do
        for x = hx - 3, hx + 3 do
            if not isBorder(grid, x, y) then grid:set(x, y, T.STONE) end
        end
    end
    local newHole = carveHole(grid, { x = hx, groundY = top })
    return newHole, { x = hx, y = top, r = 4 }
end

---------------------------------------------------------------------------
-- Chests
---------------------------------------------------------------------------

-- Cell indices of the shortest route from a to b
local function routeCells(grid, a, b)
    local dist, parent = grid:distanceField({ { x = a.x, y = a.y } })
    local i = b.y * grid.w + b.x + 1
    local cells = {}
    if not dist[i] then return cells end
    while i do cells[#cells + 1] = i; i = parent[i] end
    return cells
end

local function placeChests(grid, rng, p, startSpot, route, avoid)
    local w = grid.w
    -- Reachable from the tee as the level is now (a gate may block the rest)
    local fromStart = grid:distanceField({ { x = startSpot.x, y = startSpot.y } })
    local sources = {}
    for _, i in ipairs(route) do sources[#sources + 1] = { x = (i - 1) % w, y = math.floor((i - 1) / w) } end
    local fromRoute = #sources > 0 and grid:distanceField(sources) or {}

    local candidates = {}
    for _, s in ipairs(grid:standSpots(2)) do
        local i = s.y * w + s.x + 1
        if fromStart[i] and hasClearance(grid, s, 1, 2) and s.x > 3 and s.x < w - 4 then
            candidates[#candidates + 1] = { spot = s, score = (fromRoute[i] or 0) + rng:random() * 4 }
        end
    end
    table.sort(candidates, function(a, b) return a.score > b.score end)

    local chests, used = {}, {}
    for _, c in ipairs(candidates) do
        if #chests >= p.chests then break end
        local s = c.spot
        if farFrom(s, avoid, 15) and farFrom(s, used, 20) then
            chests[#chests + 1] = { x = (s.x + 0.5) * 10, y = (s.y + 1) * 10 - 9 }
            used[#used + 1] = s
        end
    end
    for _, s in ipairs(used) do avoid[#avoid + 1] = s end
    return chests
end

---------------------------------------------------------------------------
-- Pipeline
---------------------------------------------------------------------------

local ALL_BALLS = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }

-- Content of a hazard barrel ("mixed": half explosive, a quarter sand / water)
function Generator.barrelKind(rng, setting)
    if setting and setting ~= "mixed" then return setting end
    local roll = rng:random()
    return roll < 0.5 and "explosive" or (roll < 0.75 and "sand" or "water")
end

function Generator.generate(p)
    -- "rooms": a chain of hand-designed challenge rooms (levelgen/course.lua)
    if p.archetype == "rooms" then return require("levelgen.course").generate(p) end
    local t0 = love.timer.getTime()
    local rng = love.math.newRandomGenerator(p.seed)
    local archetype = p.archetype
    if archetype == "mixed" then archetype = Archetypes.LIST[rng:random(1, #Archetypes.LIST)] end
    local w, h = p.width, p.height
    -- Tall archetypes swap a landscape-shaped size into a portrait one
    if Archetypes.TALL[archetype] and w > h then w, h = h, w end
    local noise1, noise2 = makeNoise(rng)
    local warnings = {}

    local ctx = { w = w, h = h, p = p, rng = rng, noise1 = noise1, noise2 = noise2, solid = {} }
    for i = 1, w * h do ctx.solid[i] = 0 end
    local hints = Archetypes[archetype](ctx)
    local solid = ctx.solid

    addBorders(solid, w, h)
    smooth(solid, w, h, p.smoothing)
    cleanup(solid, w, h, hints.keepLargestAir)

    local grid = Grid.new(w, h)
    assignMaterials(grid, solid, p, noise2)

    -- Bodies of water the archetype asked for (sea, river): fill open cells below the level
    for _, water in ipairs(hints.water or {}) do
        for y = water.level, h - 3 do
            for x = math.max(1, water.x0), math.min(w - 2, water.x1) do
                if grid:get(x, y) == T.EMPTY then grid:set(x, y, T.WATER) end
            end
        end
    end
    local tShape = love.timer.getTime()

    -- Tee and hole
    local spots = grid:standSpots(3)
    local startSpot = pickStart(grid, spots, hints, rng)
    if not startSpot then
        return { grid = grid, meta = { archetype = archetype, warnings = { "no place for the tee" } } }
    end
    local start = { x = startSpot.x, y = startSpot.y - 1 }
    local holeSpot = pickHole(grid, spots, startSpot, hints, p)
    local hole
    if holeSpot then
        hole = carveHole(grid, holeSpot)
    else
        warnings[#warnings + 1] = "no reachable place for the hole"
    end

    -- Hazards on surfaces away from the tee and the hole
    local avoid = { start }
    if hole then avoid[#avoid + 1] = hole end
    local function refresh() spots = grid:standSpots(3) end
    for _ = 1, p.bunkers do
        local s = pickSpot(rng, spots, avoid, 14)
        if s then addBunker(grid, s, p, rng); avoid[#avoid + 1] = s end
    end
    refresh()
    for _ = 1, p.ponds do
        local s = pickSpot(rng, spots, avoid, 18)
        if s and addPond(grid, s, p, rng, p.frozenPonds) then avoid[#avoid + 1] = s end
    end
    refresh()
    for _ = 1, p.icePatches do
        local s = pickSpot(rng, spots, avoid, 10)
        if s then addIcePatch(grid, s, rng); avoid[#avoid + 1] = s end
    end
    for _ = 1, floor(p.looseSand * 6 + 0.5) do
        -- only where there is room above, so a pile can't plug a tunnel
        local s = pickSpot(rng, spots, avoid, 10, function(sp) return hasClearance(grid, sp, 8, 14) end)
        if s then addSandPile(grid, s, rng); avoid[#avoid + 1] = s end
    end
    refresh()

    local boulders, barrels = {}, {}
    for _ = 1, p.boulders do
        local s = pickSpot(rng, spots, avoid, 16, function(sp) return hasClearance(grid, sp, 3, 6) end)
        if s then
            boulders[#boulders + 1] = { x = (s.x + 0.5) * 10, y = (s.y - 2) * 10, size = 60 }
            avoid[#avoid + 1] = s
        end
    end
    for _ = 1, p.barrels do
        local s = pickSpot(rng, spots, avoid, 12, function(sp) return hasClearance(grid, sp, 1, 3) end)
        if s then
            barrels[#barrels + 1] = { x = (s.x + 0.5) * 10, y = (s.y + 1) * 10 - 14,
                                      kind = Generator.barrelKind(rng, p.barrelKinds) }
            avoid[#avoid + 1] = s
        end
    end

    -- Hazards must not have cut the route (sand counts as a wall here)
    if hole and not grid:distanceField({ { x = startSpot.x, y = startSpot.y } })[(hole.y - 3) * w + hole.x + 1] then
        warnings[#warnings + 1] = "hazards block the route to the hole"
    end

    -- Gate
    local routeBeforeGate
    local gate, gateDef
    local gateName = p.gate
    if gateName == "random" then gateName = Generator.GATE_ORDER[rng:random(1, #Generator.GATE_ORDER)] end
    gateDef = Generator.GATES[gateName]
    if gateDef and hole then
        local err, marker
        if gateDef.shape == "underwater" or gateDef.shape == "pillar" then
            local newHole
            if gateDef.shape == "underwater" then newHole, marker = sinkHole(grid, hole, rng)
            else newHole, marker = raiseHole(grid, hole, rng) end
            if newHole then
                hole = newHole
                gate = marker
            else
                err = marker
            end
        end
        -- The main route (before a gate may block it); chests go away from it
        routeBeforeGate = routeCells(grid, startSpot, { x = hole.x, y = hole.y - 3 })
        if gateDef.shape == "block" or gateDef.shape == "bury" then
            gate, err = blockRoute(grid, { x = startSpot.x, y = startSpot.y }, hole, gateDef)
        elseif gateDef.shape == "dune" then
            gate = buryInDune(grid, hole, rng)
        end
        if gate then
            gate.kind = gateName
            gate.solvers = gateDef.solvers
            gate.required = gateDef.required
        else
            warnings[#warnings + 1] = "gate (" .. gateName .. "): " .. tostring(err)
        end
    else
        routeBeforeGate = hole and routeCells(grid, startSpot, { x = hole.x, y = hole.y - 3 }) or {}
    end

    -- Chests, off the main route
    local chests = {}
    if p.chests > 0 then
        chests = placeChests(grid, rng, p, startSpot, routeBeforeGate, avoid)
        if #chests < p.chests then warnings[#warnings + 1] = "room for only " .. #chests .. " chest(s)" end
    end
    -- The ball that opens the gate: from a chest, or given from the start
    local gateBall
    if gate and gate.required then
        local special = {}
        local lab = { bullet = true, growing = true } -- (lab-only balls: only when nothing else opens it)
        for _, b in ipairs(gate.solvers) do if b ~= "standard" and not lab[b] then special[#special + 1] = b end end
        if #special == 0 then
            for _, b in ipairs(gate.solvers) do if b ~= "standard" then special[#special + 1] = b end end
        end
        gateBall = special[rng:random(1, #special)]
    end
    local chestHasGateBall = false
    if gateBall and p.chestContent == "gate ball" and chests[1] then
        chests[1].ball = gateBall
        chestHasGateBall = true
    end

    -- Balls
    local balls = {}
    for _, b in ipairs(ALL_BALLS) do balls[b] = (p.ballSet == "all") or b == "standard" end
    if p.ballSet == "auto" and gateBall and not chestHasGateBall then balls[gateBall] = true end

    return {
        grid = grid,
        start = start,
        hole = hole,
        boulders = boulders,
        barrels = barrels,
        gate = gate,
        gateBall = gateBall,
        gateSolvers = gate and gate.required and gate.solvers or nil,
        chests = chests,
        balls = balls,
        meta = {
            archetype = archetype,
            warnings = warnings,
            shapeMs = (tShape - t0) * 1000,
            totalMs = (love.timer.getTime() - t0) * 1000,
        },
    }
end

return Generator
