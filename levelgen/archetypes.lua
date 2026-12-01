-- levelgen/archetypes.lua - Terrain shapes
--
-- Each archetype fills ctx.solid (flat array, 1 = solid) for a w x h level and
-- returns hints for the rest of the pipeline:
--   start = {x0, x1, y0, y1}   preferred region for the tee (cells)
--   hole  = {x0, x1, y0, y1}   preferred region for the hole
--   keepLargestAir = true      fill every air pocket except the largest one
--
-- ctx: w, h, p (params), rng (love RandomGenerator), noise1(x, salt), noise2(x, y, salt)
-- Noise functions return fractal noise in roughly [0, 1].

local Archetypes = {}

local floor = math.floor
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smoothstep(e0, e1, x)
    local t = clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
end

local function setSolid(ctx, x, y)
    if x >= 0 and y >= 0 and x < ctx.w and y < ctx.h then ctx.solid[y * ctx.w + x + 1] = 1 end
end

-- Cells of a blob with a noisy outline (floating islands)
local function blobCells(ctx, cx, cy, rx, ry, salt, droop)
    droop = droop or 0
    local cells = {}
    for y = floor(cy - ry * 1.5), floor(cy + ry * (1.5 + droop * 2)) do
        for x = floor(cx - rx * 1.3), floor(cx + rx * 1.3) do
            local dx, dy = (x - cx) / rx, (y - cy) / ry
            local a = math.atan2(dy, dx)
            local r = 0.75 + 0.5 * ctx.noise1(a * 1.5 + 10, salt)
            if dy > 0 then r = r * (1 + droop * ctx.noise1(x * 0.25, salt + 7)) end
            if dx * dx + dy * dy <= r * r then cells[#cells + 1] = { x, y } end
        end
    end
    return cells
end

-- True if no solid cell is within `margin` cells of any of the given cells
local function isClear(ctx, cells, margin)
    for _, c in ipairs(cells) do
        for y = c[2] - margin, c[2] + margin do
            for x = c[1] - margin, c[1] + margin do
                if x <= 0 or y <= 0 or x >= ctx.w - 1 or y >= ctx.h - 1 then return false end
                if ctx.solid[y * ctx.w + x + 1] == 1 then return false end
            end
        end
    end
    return true
end

---------------------------------------------------------------------------
-- islands: staggered shelves forming a zig-zag route down (like the hand-made
-- levels), floating islands in between and a ground at the bottom
---------------------------------------------------------------------------
function Archetypes.islands(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local shelves = floor(2 + p.density * 3 + 0.5)
    local top = floor(h * 0.16)
    local groundTop = h - floor(h * (0.10 + 0.06 * p.density))
    local spacing = (groundTop - top) / (shelves + 0.4)
    local firstGapRight = rng:random() < 0.5
    local firstShelfY

    for i = 1, shelves do
        local gapRight = (i % 2 == 1) == firstGapRight
        local gapW = floor(w * (0.14 + 0.10 * rng:random()))
        local x0, x1 = 0, w - 1 - gapW
        if not gapRight then x0, x1 = gapW, w - 1 end
        local yBase = top + (i - 0.35) * spacing
        if i == 1 then firstShelfY = yBase end
        local amp = p.roughness * spacing * 0.30
        local tilt = spacing * (0.10 + 0.15 * rng:random())
        local th0 = 2.5 + p.density * 4 + s * 1.5
        local taper = 10 * s
        for x = x0, x1 do
            -- u: 0 at the wall, 1 at the free end (the gap)
            local u = gapRight and (x - x0) / (x1 - x0) or (x1 - x) / (x1 - x0)
            local distToEnd = gapRight and (x1 - x) or (x - x0)
            local yc = yBase + (ctx.noise1(x * 0.02 / s, i * 13) - 0.5) * 2 * amp + tilt * u
            local th = th0 * (0.7 + 0.6 * ctx.noise1(x * 0.035 / s, i * 17 + 3))
            th = th * math.sqrt(smoothstep(0, taper, distToEnd))
            local droop = 1 + p.overhangs * 1.6 * ctx.noise1(x * 0.09 / s, i * 19 + 5) ^ 2
            local yTop = yc - th * 0.45
            local yBot = yc + th * 0.55 * droop
            for y = floor(yTop), floor(yBot) do setSolid(ctx, x, y) end
        end
    end

    -- Floating islands in the open space; they must not touch anything, or they
    -- could close the gaps the route goes through
    local islands = floor(p.overhangs * 5 + 0.5)
    for k = 1, islands do
        for _ = 1, 20 do
            local cx = rng:random(floor(w * 0.2), floor(w * 0.8))
            local cy = rng:random(floor(top + spacing * 0.8), floor(groundTop - spacing * 0.6))
            local rx = (5 + rng:random() * 9) * s
            local cells = blobCells(ctx, cx, cy, rx, rx * (0.35 + 0.15 * rng:random()), 100 + k, p.overhangs)
            if isClear(ctx, cells, 5) then
                for _, c in ipairs(cells) do setSolid(ctx, c[1], c[2]) end
                break
            end
        end
    end

    -- Ground
    for x = 0, w - 1 do
        local g = groundTop + (ctx.noise1(x * 0.02 / s, 999) - 0.5) * p.roughness * h * 0.10
        for y = floor(g), h - 1 do setSolid(ctx, x, y) end
    end

    -- Tee on the first shelf near its wall; hole on the ground on the far side
    local teeLeft = firstGapRight
    local lastGapRight = (shelves % 2 == 1) == firstGapRight
    return {
        start = { x0 = teeLeft and 3 or floor(w * 0.7), x1 = teeLeft and floor(w * 0.3) or w - 4,
                  y0 = 2, y1 = floor(firstShelfY) },
        -- The last shelf drops the ball on its gap side
        hole = { x0 = lastGapRight and floor(w * 0.05) or floor(w * 0.55),
                 x1 = lastGapRight and floor(w * 0.45) or floor(w * 0.95),
                 y0 = floor(groundTop - h * 0.12), y1 = h - 3 },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- landscape: rolling ground with hills and valleys, optional arches and caves
---------------------------------------------------------------------------
function Archetypes.landscape(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local base = h * (0.72 - 0.30 * p.density)
    for x = 0, w - 1 do
        local sy = base
            + (ctx.noise1(x * 0.010 / s, 1) - 0.5) * h * 0.70 * p.roughness
            + (ctx.noise1(x * 0.045 / s, 2) - 0.5) * h * 0.10 * p.roughness
        sy = clamp(sy, h * 0.18, h * 0.90)
        for y = floor(sy), h - 1 do
            local air = false
            local depth = y - sy
            if p.overhangs > 0 then
                -- Pockets and arches just under the surface
                if depth > 2 and depth < 22 * s and
                   ctx.noise2(x * 0.06 / s, y * 0.07 / s, 3) > 1 - p.overhangs * 0.32 then
                    air = true
                end
                -- Winding caves deeper down (ridged noise)
                if depth > 8 and math.abs(ctx.noise2(x * 0.025 / s, y * 0.045 / s, 4) - 0.5) < p.overhangs * 0.045 then
                    air = true
                end
            end
            if not air then setSolid(ctx, x, y) end
        end
    end
    local fromLeft = rng:random() < 0.5
    return {
        start = { x0 = fromLeft and 3 or floor(w * 0.8), x1 = fromLeft and floor(w * 0.2) or w - 4, y0 = 2, y1 = h - 3 },
        hole = { x0 = fromLeft and floor(w * 0.6) or 3, x1 = fromLeft and w - 4 or floor(w * 0.4), y0 = 2, y1 = h - 3 },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- caverns: rock with organic caves (noise + cellular automaton smoothing)
---------------------------------------------------------------------------
function Archetypes.caverns(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local fill = 0.30 + p.density * 0.20
    local values = {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local n = ctx.noise2(x * 0.045 / s, y * 0.06 / s, 5)
            local v = n * (1 - p.roughness * 0.45) + rng:random() * p.roughness * 0.45
            values[y * w + x + 1] = v
        end
    end
    local sorted = {}
    for i = 1, #values do sorted[i] = values[i] end
    table.sort(sorted)
    local threshold = sorted[math.max(1, floor(fill * #sorted))]
    for i = 1, #values do ctx.solid[i] = values[i] <= threshold and 1 or 0 end

    -- Cellular automaton (4-5 rule) to turn the noise into cave walls
    for _ = 1, 3 do
        local nxt = {}
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local n = 0
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        local nx, ny = x + dx, y + dy
                        if nx < 0 or ny < 0 or nx >= w or ny >= h or ctx.solid[ny * w + nx + 1] == 1 then n = n + 1 end
                    end
                end
                local i = y * w + x + 1
                nxt[i] = (n >= 5) and 1 or ((n <= 3) and 0 or ctx.solid[i])
            end
        end
        ctx.solid = nxt
    end
    local fromLeft = rng:random() < 0.5
    return {
        start = { x0 = fromLeft and 3 or floor(w * 0.7), x1 = fromLeft and floor(w * 0.3) or w - 4, y0 = 2, y1 = floor(h * 0.6) },
        hole = { x0 = fromLeft and floor(w * 0.5) or 3, x1 = fromLeft and w - 4 or floor(w * 0.5), y0 = 2, y1 = h - 3 },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- terraces: plateaus separated by cliffs and ramps, stepping up and down
---------------------------------------------------------------------------
function Archetypes.terraces(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local steps = 3 + floor(p.density * 5 + 0.5)
    local segW = w / steps
    local heights = {}
    local level = h * (0.35 + 0.15 * rng:random())
    local dir = rng:random() < 0.5 and 1 or -1
    for i = 1, steps do
        heights[i] = level
        local stepH = h * (0.06 + 0.12 * p.roughness) * (0.6 + 0.8 * rng:random())
        if rng:random() < 0.25 then dir = -dir end
        level = clamp(level + dir * stepH, h * 0.22, h * 0.85)
        if level == h * 0.22 or level == h * 0.85 then dir = -dir end
    end
    -- Segment boundaries with jitter, and ramp widths (0 = cliff)
    local bounds = { 0 }
    for i = 1, steps - 1 do bounds[i + 1] = floor(i * segW + (rng:random() - 0.5) * segW * 0.4) end
    bounds[steps + 1] = w
    local ramps = {}
    for i = 1, steps - 1 do ramps[i] = rng:random() < 0.5 and 0 or floor((3 + rng:random() * 10) * s) end

    for x = 0, w - 1 do
        local i = 1
        while i < steps and x >= bounds[i + 1] do i = i + 1 end
        local sy = heights[i]
        -- blend into the next plateau across the ramp
        if i < steps and ramps[i] > 0 then
            local d = bounds[i + 1] - x
            if d < ramps[i] then
                sy = heights[i] + (heights[i + 1] - heights[i]) * smoothstep(ramps[i], 0, d)
            end
        end
        sy = sy + (ctx.noise1(x * 0.08 / s, 21) - 0.5) * 3 * p.roughness
        for y = floor(sy), h - 1 do
            local air = p.overhangs > 0 and y - sy > 3 and y - sy < 16 * s
                and ctx.noise2(x * 0.07 / s, y * 0.08 / s, 22) > 1 - p.overhangs * 0.3
            if not air then setSolid(ctx, x, y) end
        end
    end
    local fromLeft = heights[1] <= heights[steps]
    return {
        start = { x0 = fromLeft and 3 or bounds[steps], x1 = fromLeft and bounds[2] or w - 4, y0 = 2, y1 = h - 3 },
        hole = { x0 = fromLeft and bounds[steps] or 3, x1 = fromLeft and w - 4 or bounds[2], y0 = 2, y1 = h - 3 },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- shaft: a tall level; the route goes down a shaft past ledges sticking out
-- of alternating walls, with alcoves in the walls (good spots for chests)
---------------------------------------------------------------------------
function Archetypes.shaft(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    for i = 1, w * h do ctx.solid[i] = 1 end
    local top = 3
    local bottom = h - floor(h * 0.08)
    local baseW = w * (0.40 + 0.25 * (1 - p.density))
    local function shaftAt(y)
        local cx = w / 2 + (ctx.noise1(y * 0.015 / s, 41) - 0.5) * w * 0.35 * p.roughness
        local sw = baseW * (0.85 + 0.3 * ctx.noise1(y * 0.03 / s, 42))
        return cx - sw / 2, cx + sw / 2
    end
    for y = top, bottom do
        local x0, x1 = shaftAt(y)
        for x = floor(x0), floor(x1) do
            if x > 1 and x < w - 2 then ctx.solid[y * w + x + 1] = 0 end
        end
    end
    -- Ledges from alternating walls, tilted down towards their tip
    local ledges = 3 + floor(p.density * 5 + 0.5)
    local span = (bottom - top) / (ledges + 1)
    local fromLeft = rng:random() < 0.5
    local firstLedgeY
    for i = 1, ledges do
        local y = floor(top + i * span + (rng:random() - 0.5) * span * 0.3)
        if i == 1 then firstLedgeY = y end
        local x0, x1 = shaftAt(y)
        local len = (x1 - x0) * (0.45 + 0.30 * rng:random())
        local thick = 2 + floor(rng:random() * 3 * s)
        local left = (i % 2 == 1) == fromLeft
        for k = 0, floor(len) do
            local x = left and floor(x0) + k or floor(x1) - k
            local drop = floor(k / len * span * 0.12)
            local th = thick * math.sqrt(smoothstep(0, 6, len - k) + 0.05)
            for yy = y + drop, floor(y + drop + th) do setSolid(ctx, x, yy) end
        end
    end
    -- Alcoves dug into the walls
    for k = 1, 2 + floor(p.overhangs * 5 + 0.5) do
        local y = rng:random(top + 5, bottom - 5)
        local x0, x1 = shaftAt(y)
        local left = rng:random() < 0.5
        local cx = left and floor(x0) - 3 or floor(x1) + 3
        local rx, ry = 4 + rng:random() * 4, 3 + rng:random() * 2
        for yy = floor(y - ry), floor(y + ry) do
            for x = floor(cx - rx), floor(cx + rx) do
                if ((x - cx) / rx) ^ 2 + ((yy - y) / ry) ^ 2 <= 1 and x > 1 and x < w - 2 then
                    ctx.solid[yy * w + x + 1] = 0
                end
            end
        end
    end
    return {
        start = { x0 = 2, x1 = w - 3, y0 = top, y1 = firstLedgeY or floor(h * 0.3) },
        hole = { x0 = 2, x1 = w - 3, y0 = floor(bottom - span), y1 = h - 3 },
        keepLargestAir = true,
        tall = true,
    }
end

---------------------------------------------------------------------------
-- archipelago: floating islands over the sea; the route hops between them
---------------------------------------------------------------------------
function Archetypes.archipelago(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local seaLevel = floor(h * 0.80)
    for x = 0, w - 1 do
        local g = h * 0.90 + (ctx.noise1(x * 0.03, 51) - 0.5) * h * 0.06
        for y = floor(g), h - 1 do setSolid(ctx, x, y) end
    end
    local count = 5 + floor(p.density * 7 + 0.5)
    local fromLeft = rng:random() < 0.5
    local placed = {}
    for k = 1, count do
        -- islands spread along the level, from the tee side to the far side
        local t = (k - 0.5) / count
        if not fromLeft then t = 1 - t end
        for _ = 1, 25 do
            local cx = w * (0.06 + 0.88 * t) + (rng:random() - 0.5) * w / count * 0.6
            local cy = h * (0.30 + 0.35 * rng:random())
            if k == 1 or k == count then cy = h * (0.35 + 0.2 * rng:random()) end
            local rx = (4 + rng:random() * (5 + 8 * p.roughness)) * s
            local cells = blobCells(ctx, cx, cy, rx, rx * (0.30 + 0.15 * rng:random()), 200 + k, 0.4 + p.overhangs)
            if isClear(ctx, cells, 3) then
                for _, c in ipairs(cells) do setSolid(ctx, c[1], c[2]) end
                placed[#placed + 1] = { x = cx, y = cy }
                break
            end
        end
    end
    local first, last = placed[1], placed[#placed]
    return {
        start = first and { x0 = floor(first.x - 20), x1 = floor(first.x + 20), y0 = 2, y1 = seaLevel - 2 } or nil,
        hole = last and { x0 = floor(last.x - 25), x1 = floor(last.x + 25), y0 = 2, y1 = seaLevel - 2 } or nil,
        water = { { x0 = 1, x1 = w - 2, level = seaLevel } },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- mountain: a big massif in the middle to get over (or through, via a tunnel);
-- sometimes a volcano with a crater at the top
---------------------------------------------------------------------------
function Archetypes.mountain(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local base = h * 0.84
    local cx = w * (0.4 + 0.2 * rng:random())
    local peakH = h * (0.40 + 0.35 * p.density)
    local sigma = w * (0.11 + 0.08 * rng:random()) * s
    local volcano = rng:random() < 0.5
    local surface = {}
    for x = 0, w - 1 do
        local d = (x - cx) / sigma
        local hgt = peakH * math.exp(-d * d / 2)
        if volcano then
            -- crater: cut the top off and dip it
            local craterW = sigma * 0.35
            local cd = (x - cx) / craterW
            hgt = math.min(hgt, peakH * 0.82) - peakH * 0.18 * math.exp(-cd * cd / 2)
        end
        hgt = hgt + (ctx.noise1(x * 0.05 / s, 61) - 0.5) * h * 0.08 * p.roughness
        local sy = base - hgt + (ctx.noise1(x * 0.02, 62) - 0.5) * h * 0.04
        surface[x] = sy
        for y = floor(sy), h - 1 do setSolid(ctx, x, y) end
    end
    -- Caves dug into the slopes that end inside the massif (a tunnel all the
    -- way through would cut the top off in 2D)
    if p.overhangs > 0.15 then
        local r = 2 + floor(p.overhangs * 3)
        for _, dir in ipairs({ -1, 1 }) do
            if rng:random() < 0.5 + p.overhangs * 0.5 then
                local ty = base - peakH * (0.20 + 0.25 * rng:random())
                -- start outside on the slope and dig towards the centre
                local x = math.max(2, math.min(w - 3, floor(cx + dir * sigma * 3)))
                while (dir < 0 and x < w - 3) or (dir > 0 and x > 2) do
                    if surface[x] <= ty then break end
                    x = x - dir
                end
                local stopX = cx + dir * sigma * (0.25 + 0.2 * rng:random())
                while (dir < 0 and x < stopX) or (dir > 0 and x > stopX) do
                    local y = ty + (ctx.noise1(x * 0.05, 63 + dir) - 0.5) * 8
                    for yy = floor(y - r), floor(y + r) do
                        if (yy - y) ^ 2 <= r * r and x > 1 and x < w - 2 then ctx.solid[yy * w + x + 1] = 0 end
                    end
                    x = x - dir
                end
            end
        end
    end
    local fromLeft = rng:random() < 0.5
    return {
        start = { x0 = fromLeft and 3 or floor(w * 0.85), x1 = fromLeft and floor(w * 0.15) or w - 4, y0 = 2, y1 = h - 3 },
        hole = { x0 = fromLeft and floor(w * 0.8) or 3, x1 = fromLeft and w - 4 or floor(w * 0.2), y0 = 2, y1 = h - 3 },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- mine: a maze of tunnels under the surface, with side branches and dead ends
---------------------------------------------------------------------------
function Archetypes.mine(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local surfaceY = floor(h * 0.18)
    for x = 0, w - 1 do
        local sy = surfaceY + (ctx.noise1(x * 0.04, 71) - 0.5) * 4
        for y = floor(sy), h - 1 do setSolid(ctx, x, y) end
    end
    local cell = math.max(8, floor(12 * s))
    local cols = floor((w - 6) / cell)
    local rows = floor((h - surfaceY - 8) / cell)
    if cols < 2 or rows < 2 then return Archetypes.caverns(ctx) end
    local ox, oy = floor((w - cols * cell) / 2), surfaceY + 4
    local corridor = math.max(4, floor(cell * (0.45 + 0.2 * (1 - p.density))))
    local function center(c, r) return ox + c * cell + cell / 2, oy + r * cell + cell / 2 end
    local function carve(x0, y0, x1, y1, minY)
        minY = minY or surfaceY
        local half = corridor / 2
        for y = floor(math.min(y0, y1) - half), floor(math.max(y0, y1) + half) do
            for x = floor(math.min(x0, x1) - half), floor(math.max(x0, x1) + half) do
                if x > 1 and y > minY and x < w - 2 and y < h - 3 then
                    local jag = (ctx.noise2(x * 0.3, y * 0.3, 72) - 0.5) * 2 * p.roughness
                    local dx = math.max(0, math.abs(x - (x0 + x1) / 2) - math.abs(x1 - x0) / 2)
                    local dy = math.max(0, math.abs(y - (y0 + y1) / 2) - math.abs(y1 - y0) / 2)
                    if dx + dy <= half + jag then ctx.solid[y * w + x + 1] = 0 end
                end
            end
        end
    end
    -- Recursive backtracker, preferring horizontal moves (easier to play)
    local visited, stack = {}, {}
    local startC = rng:random(0, cols - 1)
    visited[startC] = true
    stack[1] = { startC, 0 }
    while #stack > 0 do
        local c, r = stack[#stack][1], stack[#stack][2]
        local options = {}
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local nc, nr = c + d[1], r + d[2]
            if nc >= 0 and nr >= 0 and nc < cols and nr < rows and not visited[nr * cols + nc] then
                local weight = d[2] == 0 and 3 or 1
                for _ = 1, weight do options[#options + 1] = { nc, nr } end
            end
        end
        if #options == 0 then
            stack[#stack] = nil
        else
            local o = options[rng:random(1, #options)]
            visited[o[2] * cols + o[1]] = true
            local x0, y0 = center(c, r)
            local x1, y1 = center(o[1], o[2])
            carve(x0, y0, x1, y1)
            stack[#stack + 1] = o
        end
    end
    -- Extra connections so it is less of a maze at low density
    for _ = 1, floor(cols * rows * (1 - p.density) * 0.15) do
        local c, r = rng:random(0, cols - 2), rng:random(0, rows - 1)
        local x0, y0 = center(c, r)
        local x1, y1 = center(c + 1, r)
        carve(x0, y0, x1, y1)
    end
    -- Entrance shaft from the surface
    local ex, ey = center(startC, 0)
    carve(ex, surfaceY - 4, ex, ey, 1)
    return {
        start = { x0 = math.max(3, floor(ex - 25)), x1 = math.min(w - 4, floor(ex + 25)), y0 = 2, y1 = surfaceY + 2 },
        hole = { x0 = 3, x1 = w - 4, y0 = floor(oy + rows * cell * 0.5), y1 = h - 3 },
        keepLargestAir = true,
    }
end

---------------------------------------------------------------------------
-- canyon: two plateaus with a deep canyon and a river between them, crossed by
-- (broken) bridges
---------------------------------------------------------------------------
function Archetypes.canyon(ctx)
    local w, h, p, rng = ctx.w, ctx.h, ctx.p, ctx.rng
    local s = p.scale
    local leftTop = h * (0.30 + 0.12 * rng:random())
    local rightTop = h * (0.30 + 0.12 * rng:random())
    local floorY = h * 0.86
    local c0 = w * (0.30 + 0.08 * rng:random())
    local c1 = c0 + w * (0.22 + 0.15 * (1 - p.density))
    for x = 0, w - 1 do
        local sy
        if x < c0 then
            sy = leftTop
        elseif x > c1 then
            sy = rightTop
        else
            sy = floorY
        end
        -- rough canyon walls
        local wall = math.min(math.abs(x - c0), math.abs(x - c1))
        if wall < 6 then sy = sy + (ctx.noise1(x * 0.2, 81) - 0.5) * 6 * p.roughness end
        sy = sy + (ctx.noise1(x * 0.04 / s, 82) - 0.5) * h * 0.05 * p.roughness
        for y = floor(sy), h - 1 do
            local jag = 0
            if x >= c0 - 4 and x <= c1 + 4 then
                jag = (ctx.noise2(x * 0.15, y * 0.1, 83) - 0.5) * 8 * p.roughness
            end
            local inCanyon = x + jag > c0 and x + jag < c1 and y < floorY
            if not inCanyon then setSolid(ctx, x, y) end
        end
    end
    -- Bridges at plateau height, each with a gap to jump
    local bridges = 1 + floor(p.overhangs * 2 + 0.5)
    for b = 1, bridges do
        local by = floor(math.min(leftTop, rightTop) + (b - 1) * (floorY - math.min(leftTop, rightTop)) * 0.35)
        local gapC = c0 + (c1 - c0) * (0.3 + 0.4 * rng:random())
        local gapW = 3 + rng:random() * 5
        for x = floor(c0) - 2, floor(c1) + 2 do
            if math.abs(x - gapC) > gapW / 2 then
                local sag = math.sin((x - c0) / (c1 - c0) * math.pi) * 2
                setSolid(ctx, x, floor(by + sag))
                setSolid(ctx, x, floor(by + sag) + 1)
            end
        end
    end
    local fromLeft = rng:random() < 0.5
    return {
        start = { x0 = fromLeft and 3 or floor(c1) + 5, x1 = fromLeft and floor(c0) - 5 or w - 4, y0 = 2, y1 = h - 3 },
        hole = { x0 = fromLeft and floor(c1) + 5 or 3, x1 = fromLeft and w - 4 or floor(c0) - 5, y0 = 2, y1 = h - 3 },
        water = { { x0 = floor(c0) - 6, x1 = floor(c1) + 6, level = floor(floorY - 3) } },
        keepLargestAir = true,
    }
end

Archetypes.LIST = { "islands", "landscape", "caverns", "terraces", "shaft", "archipelago", "mountain", "mine", "canyon" }

-- Archetypes that want a portrait-shaped level
Archetypes.TALL = { shaft = true }

return Archetypes
