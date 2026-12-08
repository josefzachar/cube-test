-- levelgen/hidden.lua - Upgrade chests hidden off the way (p.hiddenChests)
--
-- A run's upgrades should take effort to get (as wands in Noita): these
-- chests are never on the way to the portal. Two kinds:
--   cavity  a chamber sealed in the rock, 3-5 cells from a chamber's side
--           or from above, shaped as a box, a round grotto, a tall crack or
--           a long low gallery (Hidden.SHAPES). The plug between (Hidden.PLUGS):
--           earth (gold ore glints round its mouth: dig it, blow it up),
--           glass (a window: break it), timber (burn it), rock salt (water).
--           A ghost flies through any of them (5 cells at most). With the
--           chest: a heap of gold, a pool round its step, or gold ore in
--           the walls.
--   nook    a niche cut into a chamber's wall high above its floor, with a
--           lip at its mouth: a precise lob (or a jump, a bounce) gets in.
-- Runs after the rock is decorated (levelgen/decor.lua underground) and
-- before the theme; the cells it makes are kept (keep) from the rest.

local Grid = require("levelgen.grid")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Hidden = {}

Hidden.CAVITY_W, Hidden.CAVITY_H = 9, 5   -- inside, cells
Hidden.PLUG_MIN, Hidden.PLUG_MAX = 3, 5   -- earth between it and the air
Hidden.NOOK_W, Hidden.NOOK_H = 7, 4
Hidden.NOOK_RISE = 14                     -- the nook's floor at least this high above the floor below it

local function chestAt(cx, floorY, kind)
    -- (a chest's y: its bottom on the floor row, levelgen/course.lua)
    return { x = (cx + 0.5) * 10, y = floorY * 10 - 9, content = "upgrade", hidden = kind }
end

-- far from the tee and the portal (they're where play is, not hiding places)
local function farFromPlay(result, x, y)
    for _, q in ipairs({ result.start, result.hole }) do
        if q and math.abs(q.x - x) < 25 and math.abs(q.y - y) < 18 then return false end
    end
    return true
end

local function solidFree(grid, keep, x, y)
    local t = grid:get(x, y)
    return (t == T.STONE or t == T.DIRT) and not keep[y * grid.w + x + 1]
end

-- A box of rock nobody uses: every cell stone or earth, not designed
local function solidBox(grid, keep, x0, y0, x1, y1)
    if x0 < 2 or y0 < 2 or x1 > grid.w - 3 or y1 > grid.h - 3 then return false end
    for y = y0, y1 do
        for x = x0, x1 do
            if not solidFree(grid, keep, x, y) then return false end
        end
    end
    return true
end

-- The way out of a cavity: from the middle of its left / right side or its
-- top, the first passable cell within PLUG_MAX. Returns dir, length (the
-- shortest; sideways first on a tie - a ball can't climb into a hole above).
local function plugWay(grid, keep, x0, y0, x1, y1)
    local best
    local midY = y1 - 1 -- (low on the side: the ball rolls in on the floor)
    local midX = math.floor((x0 + x1) / 2)
    local ways = {
        { dir = "left",  sx = x0 - 1, sy = midY, dx = -1, dy = 0 },
        { dir = "right", sx = x1 + 1, sy = midY, dx = 1, dy = 0 },
        { dir = "up",    sx = midX, sy = y0 - 1, dx = 0, dy = -1 },
    }
    for _, wy in ipairs(ways) do
        for n = 0, Hidden.PLUG_MAX do
            local t = grid:get(wy.sx + wy.dx * n, wy.sy + wy.dy * n)
            if t == nil then break end
            -- (designed rock - a room's own - is no plug: it stays as it is)
            local designed = false
            for k = -1, 1 do
                local px, py = wy.sx + wy.dx * n + (wy.dy ~= 0 and k or 0), wy.sy + wy.dy * n + (wy.dx ~= 0 and k or 0)
                if keep[py * grid.w + px + 1] then designed = true end
            end
            if Grid.PASSABLE[t] then
                if n >= Hidden.PLUG_MIN and (not best or n < best.len) then
                    best = { dir = wy.dir, len = n, sx = wy.sx, sy = wy.sy, dx = wy.dx, dy = wy.dy }
                end
                break
            end
            if designed then break end
        end
    end
    return best
end

-- Cavity shapes: the box they fill (w, h) and which of its cells are air.
-- Every shape has a flat floor along its bottom two rows (the chest, the
-- plug's ways in at the sides)
Hidden.SHAPES = {
    box     = { w = { 8, 11 },  h = { 4, 6 } },
    grotto  = { w = { 11, 15 }, h = { 6, 8 } },   -- round, roomy
    crack   = { w = { 4, 5 },   h = { 8, 11 } },  -- tall and narrow
    gallery = { w = { 14, 19 }, h = { 3, 4 } },   -- long and low, the chest at its far end
}
local SHAPE_ORDER = { "box", "grotto", "crack", "gallery" }
local function inShape(shape, x, y, x0, y0, x1, y1)
    if y >= y1 - 1 then return true end
    if shape == "grotto" then
        local cx, cy = (x0 + x1) / 2, y1 - 1
        local rx, ry = (x1 - x0) / 2 + 0.5, (y1 - y0) + 0.5
        return ((x - cx) / rx) ^ 2 + ((y - cy) / ry) ^ 2 <= 1
    end
    return true
end

-- What keeps it shut: material, how to open it. Earth shows by gold ore
-- round its mouth; glass is a window (the chest shows through); timber
-- burns; rock salt melts in water.
Hidden.PLUGS = {
    { kind = "earth",  cell = T.DIRT,  weight = 3 },
    { kind = "glass",  cell = T.GLASS, weight = 2 },
    { kind = "timber", cell = T.BEAM,  weight = 2 },
    { kind = "salt",   cell = T.SALT,  weight = 1, theme = { salt = 6, ice = 1 } },
}
local function pickPlug(rng, theme)
    local total = 0
    local function wt(pl) return pl.weight * ((pl.theme and pl.theme[theme or ""]) or 1) end
    for _, pl in ipairs(Hidden.PLUGS) do total = total + wt(pl) end
    local roll = rng:random() * total
    for _, pl in ipairs(Hidden.PLUGS) do
        roll = roll - wt(pl)
        if roll <= 0 then return pl end
    end
    return Hidden.PLUGS[1]
end

local function tryCavity(grid, keep, rng, result, theme)
    local w, h = grid.w, grid.h
    local shape = SHAPE_ORDER[rng:random(1, #SHAPE_ORDER)]
    local sh = Hidden.SHAPES[shape]
    local plug = pickPlug(rng, theme)
    local inside = ({ "heap", "heap", "pool", "vein" })[rng:random(1, 4)]
    if shape == "crack" and inside == "pool" then inside = "heap" end
    for _ = 1, 600 do
        local cw, chh = rng:random(sh.w[1], sh.w[2]), rng:random(sh.h[1], sh.h[2])
        local x0, y0 = rng:random(3, w - cw - 4), rng:random(3, h - chh - 4)
        local x1, y1 = x0 + cw - 1, y0 + chh - 1
        -- (rock under it too: a pool goes 3 rows down)
        if solidBox(grid, keep, x0 - 1, y0 - 1, x1 + 1, y1 + 4) and farFromPlay(result, x0 + cw / 2, y0 + chh / 2) then
            local way = plugWay(grid, keep, x0, y0, x1, y1)
            -- (the air beyond the plug must be a chamber: 3 free cells across it)
            if way then
                local ax, ay = way.sx + way.dx * way.len, way.sy + way.dy * way.len
                local open = 0
                for k = -1, 1 do
                    local t = way.dy == 0 and grid:get(ax, ay + k) or grid:get(ax + k, ay)
                    if t and Grid.PASSABLE[t] then open = open + 1 end
                end
                if open == 3 then
                    for y = y0, y1 do
                        for x = x0, x1 do
                            if inShape(shape, x, y, x0, y0, x1, y1) then grid:set(x, y, T.EMPTY) end
                        end
                    end
                    -- the chest: in the middle, or at the far end of a gallery
                    local cx = math.floor((x0 + x1) / 2)
                    if shape == "gallery" then cx = (way.dir == "left") and x1 - 2 or x0 + 2 end
                    -- what lies with it
                    if inside == "heap" then
                        for x = x0, x1 do
                            if math.abs(x - cx) > 1 then
                                grid:set(x, y1, T.NUGGET)
                                if math.abs(x - cx) > 2 and x ~= x0 and x ~= x1 and shape ~= "gallery" then grid:set(x, y1 - 1, T.NUGGET) end
                            end
                        end
                    elseif inside == "pool" then
                        -- water round a stone step the chest stands on
                        local bottom = y1 + 2
                        for x = x0, x1 do
                            for y = y1 + 1, bottom do grid:set(x, y, math.abs(x - cx) <= 1 and T.STONE or T.WATER) end
                            grid:set(x, bottom + 1, T.STONE)
                        end
                        for y = y1 + 1, bottom + 1 do grid:set(x0 - 1, y, T.STONE); grid:set(x1 + 1, y, T.STONE) end
                        for y = y1 + 1, bottom + 1 do
                            for x = x0 - 1, x1 + 1 do keep[y * w + x + 1] = true end
                        end
                    else -- "vein": gold ore in the cavity's walls (blow it, dig it)
                        for x = x0 - 1, x1 + 1 do
                            if (x + y0) % 3 ~= 0 and solidFree(grid, keep, x, y0 - 1) then grid:set(x, y0 - 1, T.GOLD) end
                            if (x + y1) % 2 == 0 and solidFree(grid, keep, x, y1 + 1) and math.abs(x - cx) > 1 then grid:set(x, y1 + 1, T.GOLD) end
                        end
                    end
                    -- the plug, 3 cells across (wider than the ball's way)
                    for n = 0, way.len - 1 do
                        for k = -1, 1 do
                            local px = way.sx + way.dx * n + (way.dy ~= 0 and k or 0)
                            local py = way.sy + way.dy * n + (way.dx ~= 0 and k or 0)
                            if not keep[py * w + px + 1] and not Grid.PASSABLE[grid:get(px, py)] then grid:set(px, py, plug.cell) end
                            keep[py * w + px + 1] = true
                        end
                    end
                    -- earth needs a hint: gold ore framing its mouth on the wall
                    -- (the earth band round the chambers hides earth)
                    if plug.kind == "earth" then
                        local mx, my = way.sx + way.dx * (way.len - 1), way.sy + way.dy * (way.len - 1)
                        for _, k in ipairs({ -2, 2 }) do
                            for back = 0, 1 do
                                local gx = mx + (way.dy ~= 0 and k or -way.dx * back)
                                local gy = my + (way.dx ~= 0 and k or -way.dy * back)
                                if solidFree(grid, keep, gx, gy) then grid:set(gx, gy, T.GOLD) end
                                keep[gy * w + gx + 1] = true
                            end
                        end
                    end
                    for y = y0 - 1, y1 + 1 do
                        for x = x0 - 1, x1 + 1 do keep[y * w + x + 1] = true end
                    end
                    return chestAt(cx, y1 + 1, "cavity"),
                        { x0 = x0, y0 = y0, x1 = x1, y1 = y1, plug = way, plugKind = plug.kind, shape = shape, inside = inside }
                end
            end
        end
    end
end

-- A niche in a wall: an air cell with rock on one side and a long drop below
local function tryNook(grid, keep, rng, result)
    local w, h = grid.w, grid.h
    -- (each nook its own: wide or deep, low or tall, a step or a ledge high up)
    local nw, nh = rng:random(5, 9), rng:random(3, 6)
    local rise = rng:random(Hidden.NOOK_RISE, 26)
    for _ = 1, 1500 do
        local x, y = rng:random(4, w - 5), rng:random(4, h - 5)
        local t = grid:get(x, y)
        if t == T.EMPTY then
            local side = (solidFree(grid, keep, x + 1, y) and 1) or (solidFree(grid, keep, x - 1, y) and -1)
            if side then
                -- the floor below the mouth
                local drop = 0
                while drop < 40 and grid:get(x, y + drop + 1) == T.EMPTY do drop = drop + 1 end
                local floorT = grid:get(x, y + drop + 1)
                -- (not over water / lava: a lob from a floor)
                if drop >= rise and drop <= rise + 10 and floorT and not Grid.PASSABLE[floorT]
                    and farFromPlay(result, x, y) then
                    -- the niche goes into the rock from x + side, its floor row y
                    local ax = side == 1 and x + 1 or x - nw
                    local bx = ax + nw - 1
                    -- (rock all round it but at its mouth)
                    local bx0, bx1 = side == 1 and ax or ax - 1, side == 1 and bx + 1 or bx
                    if solidBox(grid, keep, bx0, y - nh, bx1, y + 1) then
                        for yy = y - nh + 1, y do
                            for xx = ax, bx do grid:set(xx, yy, T.EMPTY) end
                        end
                        -- a lip at the mouth: one cell of rock on the floor
                        local lipX = side == 1 and ax or bx
                        grid:set(lipX, y, T.STONE)
                        for yy = y - nh, y + 1 do
                            for xx = ax - 1, bx + 1 do keep[yy * w + xx + 1] = true end
                        end
                        local back = side == 1 and bx - 2 or ax + 2
                        -- a few nuggets in the back corner
                        local corner = side == 1 and bx or ax
                        grid:set(corner, y, T.NUGGET)
                        grid:set(corner - side, y, T.NUGGET)
                        return chestAt(back, y + 1, "nook"), { x0 = ax, y0 = y - nh + 1, x1 = bx, y1 = y, side = side }
                    end
                end
            end
        end
    end
end

-- Places p.hiddenChests chests; the first a cavity, then nook and cavity by
-- turns (what doesn't fit is tried as the other kind). Returns the list of
-- what was made (for the tests and the gallery).
function Hidden.place(grid, keep, rng, p, result)
    local made = {}
    result.chests = result.chests or {}
    for n = 1, (p.hiddenChests or 0) do
        local first = (n % 2 == 1) and tryCavity or tryNook
        local second = (first == tryCavity) and tryNook or tryCavity
        local chest, info = first(grid, keep, rng, result, p.theme)
        if not chest then chest, info = second(grid, keep, rng, result, p.theme) end
        if chest then
            result.chests[#result.chests + 1] = chest
            info.kind = chest.hidden
            made[#made + 1] = info
        end
    end
    return made
end

return Hidden
