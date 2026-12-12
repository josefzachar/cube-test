-- levelgen/rooms.lua - Catalog of "rooms": small chambers built around one
-- challenge. levelgen/course.lua chains them into a level.
--
-- Every room is a closed chamber cut into rock, so the ball can't fly over the
-- challenge: it has to get through the room. Rooms connect through openings in
-- their left wall (entry) and right wall (exit); the course lines rooms up so
-- one room's exit floor meets the next room's entry floor.
--
-- A room (all coordinates in cells, local to the room):
--   name, w, h
--   grid        Grid; STONE outside the chamber
--   entry       {y = floor row of the opening, side = "left"|"right"} or nil (start room)
--   exit        {y = ..., side = ...} or nil (green). Built rooms enter on the
--               left and exit on the right; Rooms.mirror flips them for
--               courses that run right to left. The shaft has both on one side.
--   keep        set of cell indices whose material must not be changed later
--               (gates, designed stone; the course turns other rock near the
--               surface into dirt)
--   gate        nil, or {cells = {indices}, solvers = {balls}, required = bool}
--               required = the standard ball can't get through without a
--               special ball (a barrel in the room makes it not required)
--   tee         {x, y} (start room), hole {x, y} (green)
--   boulders, barrels, chests   {x, y[, ball]} in cells: the cell the object
--                               stands on top of is (x, y + 1)
--   coins       {x, y} in cells (the coin hangs in the middle of the cell)
--
-- Builders take an RNG (love.math RandomGenerator) and return a room; the same
-- seed gives the same room.

local Grid = require("levelgen.grid")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Rooms = {}

Rooms.H = 40      -- every room is this tall (rock above and below included);
                  -- Rooms.setHeight changes it, room layouts scale with it
Rooms.OPEN = 9    -- height of an entry/exit opening (air rows above its floor)
local OPEN = Rooms.OPEN

function Rooms.setHeight(h)
    Rooms.H = math.max(30, math.min(64, math.floor(h + 0.5)))
end

-- 0 = low chambers with small doors, 1 = chambers as tall as the room with
-- doors as tall as the chambers. Open rooms leave room to fly and to miss.
Rooms.openness = 0.7
function Rooms.setOpenness(o) Rooms.openness = math.max(0, math.min(1, o or 0.7)) end

-- Room widths are multiplied by this (wider rooms: longer shots, more room
-- to land)
Rooms.widthScale = 1.3
function Rooms.setWidthScale(s) Rooms.widthScale = math.max(0.6, math.min(2.5, s or 1.3)) end

-- Ceiling row for a chamber whose low (closed) ceiling would be `low`
local function openCeil(low) return math.floor(low + (3 - low) * Rooms.openness + 0.5) end

-- A row number designed for 40-row rooms, scaled to the current room height
local function r(n) return math.floor(n * Rooms.H / 40 + 0.5) end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function newRoom(name, w, h)
    if not h then w = math.floor(w * Rooms.widthScale + 0.5) end -- (the shaft passes h: keep its width)
    h = h or Rooms.H
    return {
        name = name, w = w, h = h,
        grid = Grid.new(w, h, T.STONE),
        keep = {}, boulders = {}, barrels = {}, chests = {}, coins = {},
    }
end

local function clampRow(y) return math.max(4, math.min(Rooms.H - 5, y)) end

-- The opening on the left / right wall (entry or exit), if any
local function openingOn(room, side)
    if room.entry and (room.entry.side or "left") == side then return room.entry end
    if room.exit and (room.exit.side or "right") == side then return room.exit end
end

-- Carve the chamber from per-column floor/ceiling rows: air from ceil+1 to
-- floor-1. Columns 0..2 / w-3..w-1 are the openings (if the room has them):
-- at least OPEN rows tall, as tall as the chamber next to them when that is
-- taller (o.open = the opening's height in rows).
local function carveProfile(room, floorAt, ceilAt)
    local g = room.grid
    local left, right = openingOn(room, "left"), openingOn(room, "right")
    for _, o in ipairs({ left or false, right or false }) do
        if o then
            local edge = (o == left) and 3 or (room.w - 4)
            local c = math.min(o.y - OPEN - 1, ceilAt(edge))
            o.open = o.y - c - 1
        end
    end
    for x = 0, room.w - 1 do
        local f, c
        if x <= 2 then
            if left then f, c = left.y, left.y - left.open - 1 end
        elseif x >= room.w - 3 then
            if right then f, c = right.y, right.y - right.open - 1 end
        else
            f, c = floorAt(x), ceilAt(x)
        end
        if f then
            for y = c + 1, f - 1 do g:set(x, y, T.EMPTY) end
        end
    end
end

local function lerp(a, b, t) return a + (b - a) * t end

-- Smooth random bumps (amplitude in cells)
local function bumps(rng, amp)
    local p1, p2 = rng:random() * 6.28, rng:random() * 6.28
    local f1, f2 = 0.15 + rng:random() * 0.15, 0.3 + rng:random() * 0.2
    return function(x)
        return math.floor(amp * (0.6 * math.sin(x * f1 + p1) + 0.4 * math.sin(x * f2 + p2)) + 0.5)
    end
end

local function fillRect(room, x0, y0, x1, y1, t, keep)
    for y = y0, y1 do
        for x = x0, x1 do
            room.grid:set(x, y, t)
            if keep then room.keep[y * room.w + x + 1] = true end
        end
    end
end

-- A basin in the floor, from column x0 to x1, its surface at row `top`:
-- deepest in the middle (about `depth` rows), sloping banks, a bumpy bottom
-- - not a box. opts: dry = rows of air at the top (a pond sits a row below
-- the floor), lining = material under and beside it (stone for lava: it eats
-- dirt), keep = mark it all designed.
local function basin(room, rng, x0, x1, top, depth, fill, opts)
    opts = opts or {}
    local bump = bumps(rng, 1)
    local n = math.max(1, x1 - x0)
    local dry = opts.dry or 0
    local function put(x, y, t)
        room.grid:set(x, y, t)
        if opts.keep then room.keep[y * room.w + x + 1] = true end
    end
    for x = x0, x1 do
        local t = (x - x0) / n
        local d = math.floor(depth * math.sin(t * math.pi) ^ 0.45 + bump(x) * 0.7 + 0.5)
        d = math.max(dry + 1, math.min(depth + 1, d))
        for y = top, top + d - 1 do put(x, y, y < top + dry and T.EMPTY or fill) end
        if opts.lining then
            for y = top + d, top + d + 1 do put(x, y, opts.lining) end
        end
    end
    if opts.lining then
        for _, x in ipairs({ x0 - 1, x1 + 1 }) do
            for y = top, top + 2 do put(x, y, opts.lining) end
        end
    end
end

local function rectCells(room, x0, y0, x1, y1)
    local list = {}
    for y = y0, y1 do
        for x = x0, x1 do list[#list + 1] = y * room.w + x + 1 end
    end
    return list
end

-- Same cup as levelgen/generator.lua (5x5 diamond of WIN_HOLE cells under the
-- floor), keeping the cells around it
local function carveHole(room, hx, floorY)
    local hy = floorY + 1
    for dy = -2, 2 do
        for dx = -2, 2 do
            if math.abs(dx) + math.abs(dy) <= 2 then
                room.grid:set(hx + dx, hy + dy, T.WIN_HOLE)
                room.keep[(hy + dy) * room.w + hx + dx + 1] = true
            end
        end
    end
    return { x = hx, y = hy }
end

---------------------------------------------------------------------------
-- Rooms without a gate
---------------------------------------------------------------------------

-- Tee room, closed on the left. Several shapes so runs don't all open the
-- same way (variant = one of Rooms.START_VARIANTS, random when nil):
--   flat   short flat chamber
--   ledge  the tee on a high shelf: the first shot drops into the room
--   cave   the tee in a low cave mouth that opens into a tall chamber
--   water  the tee on a step over a pool: carry the water or freeze it
--   hill   the tee on a hilltop, the floor rolls down to the exit
--   centre (asked for only: the first level of a run) open both ways, the
--          tee on a low mound in the middle - a portal each way
Rooms.START_VARIANTS = { "flat", "ledge", "cave", "water", "hill" }
Rooms.CENTRE_H = 98   -- the centre hall's height in rows (rock included)
Rooms.CENTRE_AIR = 64 -- air over its floor in the middle (the menu's title in open air)

function Rooms.start(rng, variant)
    variant = variant or Rooms.START_VARIANTS[rng:random(1, #Rooms.START_VARIANTS)]
    local room, floorAt, ceilAt
    if variant == "ledge" then
        room = newRoom("start", rng:random(30, 36))
        local f = rng:random(r(28), r(32))
        local lf, lw = f - rng:random(r(9), r(12)), rng:random(9, 11)
        floorAt = function(x) return x <= lw and lf or f end
        local ceil = openCeil(lf - r(12))
        ceilAt = function() return ceil end
        room.exit = { y = f }
    elseif variant == "cave" then
        room = newRoom("start", rng:random(30, 36))
        local f = rng:random(r(26), r(30))
        local pw = rng:random(10, 13)
        local ceil = openCeil(f - r(20))
        floorAt = function() return f end
        ceilAt = function(x) return x <= pw and (f - 7) or ceil end
        room.exit = { y = f }
    elseif variant == "water" then
        room = newRoom("start", rng:random(32, 38))
        local f = rng:random(r(24), r(28))
        local lw = rng:random(7, 9)
        floorAt = function(x) return x <= lw and f - 3 or f end
        local ceil = openCeil(f - r(17))
        ceilAt = function() return ceil end
        room.exit = { y = f }
        room.after = function()
            local depth = rng:random(4, 6)
            basin(room, rng, lw + 1, room.w - 9, f, depth, T.WATER, { dry = 1 })
        end
    elseif variant == "hill" then
        room = newRoom("start", rng:random(30, 36))
        local f = rng:random(r(28), r(32))
        local top, s0 = f - rng:random(r(7), r(10)), rng:random(8, 10)
        local s1 = room.w - rng:random(6, 8)
        floorAt = function(x)
            if x <= s0 then return top elseif x >= s1 then return f end
            return math.floor(lerp(top, f, (x - s0) / (s1 - s0)) + 0.5)
        end
        local ceil = openCeil(top - r(12))
        ceilAt = function() return ceil end
        room.exit = { y = f }
    elseif variant == "centre" then
        -- a high domed hall (the menu shows it behind the title: open air
        -- well above the tee), gentle hills on the floor, a tunnel out each way
        local w = math.floor(rng:random(130, 150) * Rooms.widthScale + 0.5)
        room = newRoom("start", w, Rooms.CENTRE_H)
        local h = room.h
        local f = h - 18
        local mid = math.floor(w / 2)
        local top = f - Rooms.CENTRE_AIR
        local phase, hills = rng:random() * 6.28, rng:random(2, 4)
        floorAt = function(x)
            local mound = math.max(0, 3 - math.floor(math.abs(x - mid) / 4))
            local roll = math.floor(2.5 * math.sin(phase + x / w * hills * 3.14) + 0.5)
            if math.abs(x - mid) < 10 then roll = 0 end
            -- (a dip in the mound's top: the ball dropped in from high up stays on the tee)
            local notch = math.abs(x - mid) <= 3 and (2 - math.floor(math.abs(x - mid) / 2)) or 0
            return f - mound - math.max(0, roll) + notch
        end
        ceilAt = function(x)
            local u = (x - mid) / (w / 2) -- -1..1
            return math.floor(top + (1 - math.cos(u * math.pi / 2)) * (Rooms.CENTRE_AIR - OPEN - 6) + 0.5)
        end
        room.entry, room.exit = { y = f }, { y = f }
        carveProfile(room, floorAt, ceilAt)
        -- grassy islands floating in the hall, one each side (land on them,
        -- bank off them; the coins find them)
        for _, side in ipairs({ -1, 1 }) do
            local iw = rng:random(9, 14)
            local cx = mid + side * rng:random(math.floor(w * 0.2), math.floor(w * 0.32))
            local iy = f - rng:random(22, 34)
            for x = cx - math.floor(iw / 2), cx + math.floor(iw / 2) do
                local u = math.abs(x - cx) / (iw / 2)
                local thick = u > 0.75 and 1 or (u > 0.4 and 2 or 3)
                for y = iy, iy + thick - 1 do
                    if room.grid:get(x, y) == T.EMPTY then
                        room.grid:set(x, y, T.DIRT)
                        room.keep[y * w + x + 1] = true
                    end
                end
            end
        end
        -- the dip is fairway: the ball lands dead in it
        for x = mid - 5, mid + 5 do
            local y = floorAt(x)
            for k = 0, 1 do
                room.grid:set(x, y + k, T.TURF)
                room.keep[(y + k) * w + x + 1] = true
            end
        end
        room.variant = variant
        room.tee = { x = mid, y = floorAt(mid) - 2 }
        return room
    else
        variant = "flat"
        room = newRoom("start", rng:random(20, 26))
        local f = rng:random(r(24), r(30))
        local ceil = openCeil(f - r(17))
        floorAt, ceilAt = function() return f end, function() return ceil end
        room.exit = { y = f }
    end
    carveProfile(room, floorAt, ceilAt)
    if room.after then room.after(); room.after = nil end
    room.variant = variant
    room.tee = { x = 5, y = floorAt(5) - 2 }
    return room
end

-- Green: the hole near the right wall, closed on the right
-- The hole is a portal, and not always in the ground (variant, random when
-- nil, Rooms.GREEN_VARIANTS):
--   floor  in the floor, in a funnel: a ball landing near it rolls in
--   wall   set into the far wall halfway up: fly into it
--   air    hanging in the middle of the room: hit it in flight
--   ceiling set into the roof, in a niche between two rock lips: hit it
--          from below, a lob that peaks in it
--   glass  hanging in a glass bowl, open on top: drop into it from above,
--          or a fast or heavy ball smashes the glass
-- (in the ground the least: the user wants portals up in the air)
Rooms.GREEN_VARIANTS = {
    { name = "floor", weight = 1 }, { name = "wall", weight = 1.5 }, { name = "air", weight = 2 },
    { name = "ceiling", weight = 1.5 }, { name = "glass", weight = 1.5 },
}
function Rooms.green(rng, variant)
    variant = variant or Rooms.pick(rng, Rooms.GREEN_VARIANTS).name
    local room = newRoom("green", rng:random(26, 34))
    room.variant = variant
    local f = rng:random(r(24), r(30))
    room.entry = { y = f }
    local hx = room.w - rng:random(11, 14)
    local ceil = openCeil(f - r(18))
    if variant == "floor" then
        local function bowl(x) return math.max(0, 4 - math.floor(math.abs(x - hx) / 3)) end
        carveProfile(room, function(x) return f + bowl(x) end, function() return ceil end)
        room.hole = carveHole(room, hx, f + 4)
        return room
    end
    carveProfile(room, function() return f end, function() return ceil end)
    local hy = math.max(ceil + 4, f - (variant == "wall" and rng:random(6, 9) or rng:random(7, 10)))
    if variant == "wall" then hx = room.w - 4 end
    if variant == "ceiling" then
        -- up in the roof (no higher than a lob reaches), rock lips each side
        hy = math.max(ceil + 4, f - r(16))
        for y = ceil + 1, hy - 3 do
            for x = hx - 4, hx + 4 do room.grid:set(x, y, T.STONE); room.keep[y * room.w + x + 1] = true end
        end
        for _, side in ipairs({ -1, 1 }) do
            for y = hy - 3, hy + 1 do
                for k = 3, 4 do
                    local x = hx + side * k
                    if y <= hy - 1 or k == 4 then room.grid:set(x, y, T.STONE); room.keep[y * room.w + x + 1] = true end
                end
            end
        end
        -- (the cell over the portal stays open: the way-through checks aim there)
        room.grid:set(hx, hy - 3, T.EMPTY)
    elseif variant == "glass" then
        -- a bowl of glass round it, open on top
        hy = math.max(ceil + 7, f - rng:random(8, 11))
        for dy = -3, 3 do
            for dx = -3, 3 do
                if math.abs(dx) + math.abs(dy) == 3 and dy > -2 then
                    room.grid:set(hx + dx, hy + dy, T.GLASS)
                    room.keep[(hy + dy) * room.w + hx + dx + 1] = true
                end
            end
        end
        room.glassBowl = true
    end
    for dy = -2, 2 do
        for dx = -2, 2 do
            if math.abs(dx) + math.abs(dy) <= 2 then
                room.grid:set(hx + dx, hy + dy, T.WIN_HOLE)
                room.keep[(hy + dy) * room.w + hx + dx + 1] = true
            end
        end
    end
    -- keep the air around it clear (decor must not grow rock into it)
    for y = hy - 5, hy + 5 do
        for x = hx - 5, hx + 5 do
            if room.grid:get(x, y) == T.EMPTY then room.keep[y * room.w + x + 1] = true end
        end
    end
    room.hole = { x = hx, y = hy }
    return room
end

-- Winding tunnel, floor and ceiling with bumps
function Rooms.corridor(rng)
    local room = newRoom("corridor", rng:random(30, 44))
    local e = rng:random(r(20), r(30))
    local x = clampRow(e + rng:random(-6, 6))
    room.entry, room.exit = { y = e }, { y = x }
    local fb, cb = bumps(rng, rng:random(1, 3)), bumps(rng, rng:random(1, 3))
    local height = rng:random(r(15), r(20))
    height = math.floor(height + (e - 3 - height) * Rooms.openness + 0.5)
    local w = room.w
    carveProfile(room,
        function(cx) return clampRow(math.floor(lerp(e, x, cx / (w - 1)) + 0.5) + fb(cx)) end,
        function(cx) return math.max(2, math.floor(lerp(e, x, cx / (w - 1)) + 0.5) - height + cb(cx)) end)
    return room
end

-- Enter high, drop down a tall cave to an exit near the bottom
function Rooms.drop(rng)
    local room = newRoom("drop", rng:random(30, 38))
    local e, x = rng:random(r(12), r(16)), rng:random(r(30), r(34))
    room.entry, room.exit = { y = e }, { y = x }
    local ledge = rng:random(7, 11)
    carveProfile(room,
        function(cx) return cx < ledge and e or x end,
        function(cx) return cx < ledge and openCeil(e - OPEN - 1) or 4 end)
    return room
end

-- Enter low, the exit is on a ledge high up: a lob shot
function Rooms.climb(rng)
    local room = newRoom("climb", rng:random(32, 40))
    local e, x = rng:random(r(30), r(34)), rng:random(r(13), r(17))
    room.entry, room.exit = { y = e }, { y = x }
    local ledge = room.w - rng:random(9, 13)
    carveProfile(room,
        function(cx) return cx >= ledge and x or e end,
        function() return 3 end)
    return room
end

-- A wide sand bunker across the chamber floor
function Rooms.bunker(rng)
    local room = newRoom("bunker", rng:random(32, 42))
    local f = rng:random(r(22), r(30))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(17)))
    carveProfile(room, function() return f end, function() return ceil end)
    local depth = rng:random(3, 5)
    basin(room, rng, 7, room.w - 8, f, depth, T.SAND)
    return room
end

-- A wide pond across the chamber floor (the ice ball can freeze it into a bridge)
function Rooms.pond(rng)
    local room = newRoom("pond", rng:random(34, 44))
    local f = rng:random(r(22), r(28))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(17)))
    carveProfile(room, function() return f end, function() return ceil end)
    local depth = rng:random(4, 6)
    -- water one row below the floor so it stays in the pit
    basin(room, rng, 7, room.w - 8, f, depth + 1, T.WATER, { dry = 1 })
    -- gold on the bottom: for a ball that sinks (metal: fast; basic: slowly)
    local mid = math.floor(room.w / 2)
    for cx = mid - 3, mid + 3 do
        if room.grid:get(cx, f + depth - 1) == T.WATER then room.grid:set(cx, f + depth - 1, T.NUGGET) end
    end
    return room
end

-- A lava pit across the chamber floor: jump it (a fall burns the ball: back
-- to the last spot, +1 shot), or cool a way across with water / ice / frost.
-- The pit is lined with stone, so the lava burns into nothing it shouldn't.
-- Sometimes a water barrel stands by the edge.
function Rooms.lavaPit(rng)
    local room = newRoom("lava pit", rng:random(30, 38))
    local f = rng:random(r(22), r(28))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(17)))
    carveProfile(room, function() return f end, function() return ceil end)
    local depth = rng:random(3, 5)
    local x0, x1 = 9, room.w - 10
    -- lined with stone (kept), lava one row below the floor
    basin(room, rng, x0, x1, f, depth + 1, T.LAVA, { dry = 1, lining = T.STONE, keep = true })
    -- a coin skimming the lava: a ball that floats on it (pumice) takes it safely
    room.coins[#room.coins + 1] = { x = math.floor((x0 + x1) / 2), y = f }
    if rng:random() < 0.5 then
        room.barrels[#room.barrels + 1] = { x = x0 - 4, y = f - 1, kind = "water" }
    end
    return room
end

-- A lava crust (the fire caves only): a lava lake under the floor, a crust
-- of rock one cell thin over it, flush with the floor - red seams show it
-- (src/icecrack.lua draws them). Roll or fly across: a ball that stops on
-- it breaks through into the lava.
function Rooms.lavaCrust(rng)
    local room = newRoom("lava crust", rng:random(40, 50))
    local f = rng:random(r(22), r(28))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(17)))
    carveProfile(room, function() return f end, function() return ceil end)
    local g, w = room.grid, room.w
    local x0, x1 = 8, w - 9
    local depth = rng:random(3, 4)
    for x = x0, x1 do
        g:set(x, f, T.STONE)
        for y = f + 1, f + depth do g:set(x, y, T.LAVA) end
        for y = f, f + depth + 1 do room.keep[y * w + x + 1] = true end
        g:set(x, f + depth + 1, T.STONE)
    end
    for _, x in ipairs({ x0 - 1, x1 + 1 }) do
        for y = f, f + depth + 1 do g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true end
    end
    room.crust = { x0 = x0, x1 = x1, y = f }
    return room
end

-- A mire (the bog only): the floor is a pit of deep mud, wall to wall,
-- and old timber posts stick up out of it. Land in the mud and the ball
-- stops dead and sinks (src/bog.lua), the shot out of it is weak; hop from
-- post to post instead.
function Rooms.mire(rng)
    local room = newRoom("mire", rng:random(44, 54))
    local f = rng:random(r(22), r(26))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(14), r(18)))
    carveProfile(room, function() return f end, function() return ceil end)
    local g, w = room.grid, room.w
    local x0, x1 = 7, w - 8
    local depth = rng:random(5, 7)
    -- the pit: mud up to a row under the floor (the mud's top is the floor's)
    for x = x0, x1 do
        for y = f, f + depth - 1 do g:set(x, y, T.MUD); room.keep[y * w + x + 1] = true end
        g:set(x, f + depth, T.STONE)
    end
    -- the posts: 2-3 wide, standing 2-4 rows out of the mud, a long hop apart
    local x = x0 + rng:random(5, 7)
    while x < x1 - 4 do
        local pw, ph = rng:random(2, 3), rng:random(2, 4)
        for px = x, x + pw - 1 do
            for y = f - ph, f + depth - 1 do g:set(px, y, T.BEAM); room.keep[y * w + px + 1] = true end
        end
        x = x + pw + rng:random(6, 9)
    end
    room.mire = { x0 = x0, x1 = x1, y = f }
    return room
end

-- A furnace window (the glassworks only): over the way, in the wall, a tank
-- of lava behind a pane of glass one cell thin. A hard hit anywhere near
-- rings it (src/resonance.lua) and the pane goes: the lava pours out onto
-- the floor below - into a stone-lined trough across the way. Play it soft
-- under the window, or ring it on purpose and wait for the lava to settle
-- (a fiery or heat-proof ball doesn't mind).
function Rooms.furnaceWindow(rng)
    local room = newRoom("furnace window", rng:random(40, 48))
    local f = rng:random(r(26), r(30))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = f - rng:random(r(13), r(16)) -- (low enough to leave rock over it for the tank)
    carveProfile(room, function() return f end, function() return ceil end)
    local g, w = room.grid, room.w
    local wx = math.floor(w / 2) + rng:random(-3, 3)
    -- the tank: in the rock over the chamber's ceiling, lava in it, its
    -- bottom a glass pane in the ceiling (the chamber's air under it)
    local tw = rng:random(5, 7)
    local top = math.max(2, ceil - 5)
    for x = wx - tw, wx + tw do
        for y = top, ceil - 1 do g:set(x, y, T.LAVA); room.keep[y * w + x + 1] = true end
        g:set(x, ceil, T.GLASS); room.keep[ceil * w + x + 1] = true
    end
    for y = top - 1, ceil do
        for _, x in ipairs({ wx - tw - 1, wx + tw + 1 }) do g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true end
    end
    for x = wx - tw - 1, wx + tw + 1 do g:set(x, top - 1, T.STONE); room.keep[(top - 1) * w + x + 1] = true end
    -- the trough under it across the way (stone-lined, 2 deep: the lava
    -- gathers there and the way over it is a hop)
    for x = wx - tw - 2, wx + tw + 2 do
        g:set(x, f, T.EMPTY); g:set(x, f + 1, T.EMPTY)
        g:set(x, f + 2, T.STONE)
        for y = f, f + 2 do room.keep[y * w + x + 1] = true end
    end
    for _, x in ipairs({ wx - tw - 3, wx + tw + 3 }) do
        for y = f, f + 2 do g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true end
    end
    room.furnace = { x = wx }
    return room
end

-- A salt bridge (the salt mine only): the way crosses a pit on a bridge of
-- rock salt two cells thin, and the ceiling over it drips - a crack in the
-- rock lets a drop fall on it every second or so (src/drips.lua: the level's
-- drippers). The drops eat into the salt: cross before it wears through,
-- or lob over the pit after.
function Rooms.saltBridge(rng)
    local room = newRoom("salt bridge", rng:random(40, 50))
    local f = rng:random(r(20), r(24))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(16)))
    carveProfile(room, function() return f end, function() return ceil end)
    local g, w = room.grid, room.w
    local x0, x1 = 9, w - 10
    local depth = math.min(rng:random(9, 12), room.h - f - 3)
    for x = x0, x1 do
        for y = f, f + depth - 1 do g:set(x, y, T.EMPTY) end
        g:set(x, f, T.SALT); g:set(x, f + 1, T.SALT)
        for y = f, f + 1 do room.keep[y * w + x + 1] = true end
    end
    -- a way out of the pit's floor: a ramp up to the exit side (a fall costs shots, not the level)
    for x = x0, x1 do
        local k = (x - x0) / (x1 - x0)
        local fl = math.floor(f + depth - 1 - k * (depth - 3))
        for y = fl, f + depth - 1 do g:set(x, y, T.STONE) end
    end
    room.drippers = {}
    local mid = math.floor((x0 + x1) / 2)
    for _, dx in ipairs({ -4, 3 }) do room.drippers[#room.drippers + 1] = { x = mid + dx, y = ceil + 1 } end
    room.bridge = { x0 = x0, x1 = x1, y = f }
    return room
end

-- A glass bridge (the glassworks only): the way crosses a pit of lava on a
-- pane of glass one cell thin. Rolled over gently it holds; a hard landing,
-- or a hard hit near it (its ring, src/resonance.lua), and it shatters - into
-- the lava with the ball on it. The furnace pours it again a few seconds
-- after (src/glassbridge.lua); or lob over the pit.
function Rooms.glassBridge(rng)
    local room = newRoom("glass bridge", rng:random(44, 54))
    local f = rng:random(r(20), r(24))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(14), r(18)))
    carveProfile(room, function() return f end, function() return ceil end)
    local g, w = room.grid, room.w
    local x0, x1 = 10, w - 11
    local depth = math.min(rng:random(10, 13), room.h - f - 3)
    for x = x0, x1 do
        for y = f, f + depth - 1 do
            g:set(x, y, y >= f + depth - 3 and T.LAVA or T.EMPTY)
            room.keep[y * w + x + 1] = true
        end
        g:set(x, f, T.GLASS)
    end
    room.glassBridge = { x0 = x0, x1 = x1, y = f }
    return room
end

-- A mine cart (the salt mine only): the way goes down a long sloping track
-- to an old timber barricade. A cart stands at the top of the slope - knock
-- it off (or ride it) and it runs down and smashes the barricade (src/carts.lua).
-- A blast or a fire does it too.
function Rooms.mineCart(rng)
    local room = newRoom("mine cart", rng:random(52, 60))
    local w, g = room.w, room.grid
    local e = rng:random(r(14), r(17))                 -- the entry floor, high
    local x = math.min(room.h - 6, e + rng:random(10, 13)) -- the exit floor, low
    room.entry, room.exit = { y = e }, { y = x }
    local s0, s1 = 10, w - 16                          -- the slope
    local ceil = 3
    carveProfile(room,
        function(cx)
            if cx < s0 then return e elseif cx > s1 then return x end
            return math.floor(e + (x - e) * (cx - s0) / (s1 - s0) + 0.5)
        end,
        function() return ceil end)
    -- the barricade near the exit: timber floor to ceiling
    local bx = s1 + 3 -- (just past the foot of the slope: the cart still runs fast)
    local cells = {}
    for y = ceil + 1, x - 1 do
        for cx = bx, bx + 1 do
            g:set(cx, y, T.BEAM)
            local i = y * w + cx + 1
            room.keep[i] = true
            cells[#cells + 1] = i
        end
    end
    room.gate = { cells = cells, solvers = { "standard", "exploding" }, required = false }
    room.carts = { { x = s0 - 1, y = e - 1 } }   -- (the air cell its wheels stand over)
    return room
end

-- Chest on a stone shelf high in a tall chamber: a lob to fetch it
function Rooms.treasure(rng, ball, content)
    local room = newRoom("treasure", rng:random(32, 40))
    local f = rng:random(r(28), r(32))
    room.entry, room.exit = { y = f }, { y = f }
    carveProfile(room, function() return f end, function() return 4 end)
    local sx0 = math.floor(room.w / 2) - rng:random(3, 5)
    local sx1 = sx0 + rng:random(7, 10)
    local sy = f - rng:random(r(12), r(16))
    fillRect(room, sx0, sy, sx1, sy + 2, T.STONE, true)
    if content == "gold" then
        -- a heap of gold on the shelf instead of a chest (levelgen/hidden.lua
        -- hides the upgrades)
        for x = sx0, sx1 do
            local d = math.min(x - sx0, sx1 - x)
            for k = 1, math.min(3, d + 1) do room.grid:set(x, sy - k, T.NUGGET) end
        end
        return room
    end
    room.chests[1] = { x = math.floor((sx0 + sx1) / 2), y = sy - 1, ball = ball, content = content }
    return room
end

-- A boulder at the top of a slope, the exit at the bottom
function Rooms.boulderSlope(rng)
    local room = newRoom("boulder slope", rng:random(34, 42))
    local e, x = rng:random(r(14), r(18)), rng:random(r(28), r(32))
    room.entry, room.exit = { y = e }, { y = x }
    local s0, s1 = rng:random(6, 9), room.w - rng:random(6, 9)
    carveProfile(room,
        function(cx)
            if cx < s0 then return e elseif cx > s1 then return x end
            return math.floor(lerp(e, x, (cx - s0) / (s1 - s0)) + 0.5)
        end,
        function() return 3 end)
    room.boulders[1] = { x = s0 + 2, y = e - 1 }
    return room
end

---------------------------------------------------------------------------
-- Gate rooms: an obstacle across the whole chamber
---------------------------------------------------------------------------

-- A natural wall across the chamber: a stalactite from the ceiling and a
-- stalagmite from the floor grown together (not a mason's wall: tapered,
-- leaning, bumpy edges). Where they meet - the joint - is what decides how
-- it opens:
--   joint = "sand"   a cone of sand on the stalagmite's flat top under the
--                    stalactite's tip: knock it out and the gap opens
--   joint = "earth"  a band of earth: dig through it with hard shots
--   joint = nil      grown together solid (the pillar's own material)
-- Returns the pillar's cells (indices), the joint's row and the rows of the
-- pillar's left / right edge at every row: edges[y] = {x0, x1}.
local function pillar(room, rng, wx, ceil, f, material, joint)
    local g = room.grid
    local span = f - ceil - 1
    local jy = ceil + math.floor(span * (0.42 + rng:random() * 0.2) + 0.5)
    local cone = joint == "sand" and rng:random(3, 4) or 0
    local jointHalf = joint == "sand" and 0 or rng:random(1, 2) * 0.5 + 0.5
    local topHalf, baseHalf = rng:random(3, 5), rng:random(3, 4)
    if joint == "sand" then baseHalf = cone + 1 + rng:random(1, 2) end
    -- (solid rock opens to the barrel at its foot: a slim foot, the blast
    -- takes it out even if the barrel has rolled a cell or two)
    if not joint then baseHalf = rng:random(2, 3) end
    local lean = (rng:random() - 0.5) * 3
    local bl, br = bumps(rng, 2), bumps(rng, 2)
    local edges, cells = {}, {}
    local function set(x, y, t)
        g:set(x, y, t)
        local i = y * room.w + x + 1
        room.keep[i] = true
        cells[#cells + 1] = i
    end
    local mtop = jy + cone -- (the stalagmite's top row)
    for y = ceil + 1, f - 1 do
        local hw
        if y < jy then -- the stalactite
            local t = (y - ceil) / math.max(1, jy - ceil)
            hw = jointHalf + (topHalf - jointHalf) * (1 - t) ^ 0.8
        elseif y < mtop then -- the sand cone (drawn below)
            hw = nil
        else -- the stalagmite
            local t = (f - y) / math.max(1, f - mtop)
            local top = joint == "sand" and cone + 1 or jointHalf
            hw = top + (baseHalf - top) * (1 - t) ^ 0.8
        end
        local cx = wx + lean * (y - ceil) / span
        if hw then
            local x0 = math.floor(cx - hw + 0.5 + bl(y) * 0.6)
            local x1 = math.floor(cx + hw + 0.5 + br(y) * 0.6)
            local earth = joint == "earth" and y >= jy - 1 and y <= jy + 2
            if earth then x0 = math.floor(cx); x1 = x0 + 1 end -- (a thin band: hard shots dig it out)
            if x1 - x0 < 1 then x1 = x0 + 1 end
            -- (rows overlap the row above: the pillar holds together)
            local above = edges[y - 1]
            if above then
                if x0 > above[2] - 1 then x0 = above[2] - 1 end
                if x1 < above[1] + 1 then x1 = above[1] + 1 end
            end
            edges[y] = { x0, x1 }
            local t = material
            if earth then t = T.DIRT end
            for x = x0, x1 do set(x, y, t) end
        end
    end
    if joint == "sand" then
        -- a cone on the stalagmite's top: one cell at the tip of the stalactite,
        -- a cell wider on each side every row down (it stays where it is)
        local base = edges[mtop]
        local mid = math.floor((base[1] + base[2]) / 2)
        local tip = edges[jy - 1]
        mid = math.max(tip[1], math.min(tip[2], mid))
        for k = 0, cone - 1 do
            local y = jy + k
            edges[y] = { mid - k, mid + k }
            for x = mid - k, mid + k do set(x, y, T.SAND) end
        end
    end
    room.pillar = { jy = jy, cone = cone, edges = edges, ceil = ceil, floor = f }
    return cells, jy, edges
end

-- What a trap is built of (the pillar walls): stone a quarter of the time,
-- else something that reacts - by the biome (Rooms.theme). Each opens its
-- own way as well as to a blast: glass breaks under a heavy or fast ball,
-- rock salt melts in water, ice in heat (or under a heavy ball), earth is
-- dug, gold ore cracks into nuggets.
Rooms.TRAP_MATERIALS = {
    default  = { [T.DIRT] = 3, [T.GLASS] = 2, [T.GOLD] = 2, [T.ICE] = 1, [T.SALT] = 1 },
    classic  = { [T.DIRT] = 3, [T.GLASS] = 2, [T.GOLD] = 2, [T.ICE] = 1, [T.SALT] = 1 },
    course   = { [T.DIRT] = 4, [T.GLASS] = 1, [T.GOLD] = 1 },
    desert   = { [T.DIRT] = 2, [T.GLASS] = 3, [T.GOLD] = 2 },
    glass    = { [T.GLASS] = 6, [T.GOLD] = 1 },
    salt     = { [T.SALT] = 6, [T.GOLD] = 1, [T.GLASS] = 1 },
    ice      = { [T.ICE] = 6, [T.GLASS] = 1 },
    volcanic = { [T.GLASS] = 3, [T.GOLD] = 3, [T.DIRT] = 1 },
    bog      = { [T.DIRT] = 5, [T.GOLD] = 1, [T.GLASS] = 1 },
}
Rooms.TRAP_STONE = 0.25
Rooms.OWN_WEIGHT = 3 -- a biome's own rooms (only = { its biome }) this much more often there
function Rooms.trapMaterial(rng)
    if rng:random() < Rooms.TRAP_STONE then return T.STONE end
    local list = Rooms.TRAP_MATERIALS[Rooms.theme or "default"] or Rooms.TRAP_MATERIALS.default
    local total, order = 0, { T.DIRT, T.GLASS, T.GOLD, T.ICE, T.SALT }
    for _, t in ipairs(order) do total = total + (list[t] or 0) end
    local roll = rng:random() * total
    for _, t in ipairs(order) do
        roll = roll - (list[t] or 0)
        if roll <= 0 and (list[t] or 0) > 0 then return t end
    end
    return T.STONE
end
-- What a room's stonework is built of (ledges, steps, platforms, bridges,
-- free-standing pillars): one material for the whole room, stone some of the
-- time, else what the biome has - timber props in a mine, ice in the ice
-- caves, rock salt in the salt mine, glass in the glassworks. Each keeps its
-- own colour and its own way of breaking (timber burns, glass shatters, salt
-- dissolves, ice melts, earth is dug). Nothing that holds a liquid or a loose
-- fill, no gate, nothing by the openings.
Rooms.STRUCT_MATERIALS = {
    default  = { [T.DIRT] = 2, [T.BEAM] = 2, [T.GLASS] = 1, [T.ICE] = 1, [T.SALT] = 1 },
    classic  = { [T.DIRT] = 2, [T.BEAM] = 2, [T.GLASS] = 1, [T.ICE] = 1, [T.SALT] = 1 },
    course   = { [T.BEAM] = 3, [T.DIRT] = 2 },
    desert   = { [T.BEAM] = 2, [T.GLASS] = 2, [T.DIRT] = 1 },
    glass    = { [T.GLASS] = 5, [T.BEAM] = 1 },
    salt     = { [T.SALT] = 5, [T.BEAM] = 2, [T.GLASS] = 1 },
    ice      = { [T.ICE] = 5, [T.GLASS] = 1, [T.BEAM] = 1 },
    volcanic = { [T.GLASS] = 3, [T.DIRT] = 1 },
    bog      = { [T.BEAM] = 3, [T.DIRT] = 3 },
}
Rooms.STRUCT_STONE = 0.35
local STRUCT_ORDER = { T.DIRT, T.BEAM, T.GLASS, T.ICE, T.SALT }
function Rooms.structMaterial(rng)
    if rng:random() < Rooms.STRUCT_STONE then return T.STONE end
    local list = Rooms.STRUCT_MATERIALS[Rooms.theme or "default"] or Rooms.STRUCT_MATERIALS.default
    local total = 0
    for _, t in ipairs(STRUCT_ORDER) do total = total + (list[t] or 0) end
    local roll = rng:random() * total
    for _, t in ipairs(STRUCT_ORDER) do
        roll = roll - (list[t] or 0)
        if roll <= 0 and (list[t] or 0) > 0 then return t end
    end
    return T.STONE
end

-- next to these a piece of stonework stays stone (it holds them in / up)
local HOLDS = { [T.WATER] = true, [T.LAVA] = true, [T.SAND] = true, [T.MUD] = true, [T.SNOW] = true,
                [T.POWDER] = true, [T.GAS] = true, [T.WIN_HOLE] = true, [T.SPRAY_WATER] = true }
Rooms.STRUCT_EDGE = 8 -- (columns by either opening left alone)

-- Rebuild a room's stonework in another material (room.structure = it, or
-- nil when it stays stone). A piece is a 4-connected group of designed stone
-- cells, thin (a third of it or more out in the air), clear of the openings,
-- the gate and anything it holds.
function Rooms.dressStructure(room, rng, material)
    material = material or Rooms.structMaterial(rng)
    if material == T.STONE then return nil end
    local g, w, h, keep = room.grid, room.w, room.h, room.keep
    local gate = {}
    if room.gate then for _, li in ipairs(room.gate.cells) do gate[li] = true end end
    local seen, changed = {}, 0
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local i = y * w + x + 1
            if keep[i] and not seen[i] and g.cells[i] == T.STONE and not gate[i] then
                local piece, stack, ok, exposed = {}, { i }, true, 0
                seen[i] = true
                while #stack > 0 do
                    local c = table.remove(stack)
                    piece[#piece + 1] = c
                    local cx, cy = (c - 1) % w, math.floor((c - 1) / w)
                    if cx < Rooms.STRUCT_EDGE or cx >= w - Rooms.STRUCT_EDGE or cy <= 1 or cy >= h - 2 or gate[c] then ok = false end
                    local air = false
                    for dy = -1, 1 do
                        for dx = -1, 1 do
                            local t = g:get(cx + dx, cy + dy)
                            if t and HOLDS[t] then ok = false end
                            if t == T.EMPTY and (dx == 0 or dy == 0) then air = true end
                            local n = (cy + dy) * w + cx + dx + 1
                            if (dx == 0 or dy == 0) and t == T.STONE and keep[n] and not seen[n] then
                                seen[n] = true
                                stack[#stack + 1] = n
                            end
                        end
                    end
                    if air then exposed = exposed + 1 end
                end
                if ok and #piece >= 3 and #piece <= 600 and exposed * 3 >= #piece then
                    for _, c in ipairs(piece) do g.cells[c] = material end
                    changed = changed + #piece
                end
            end
        end
    end
    if changed == 0 then return nil end
    room.structure = material
    return material
end

-- the barrel that opens a pillar of this material (water eats salt)
local function barrelFor(t) return t == T.SALT and "water" or "explosive" end

-- The chamber for a pillar wall
local function pillarRoom(rng, name)
    local room = newRoom(name, rng:random(36, 48))
    local f = rng:random(r(24), r(31))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(16), r(21)))
    carveProfile(room, function() return f end, function() return ceil end)
    local wx = math.floor(room.w / 2) + rng:random(-2, 2)
    return room, wx, f, ceil
end

-- A rock pillar across the chamber. Grown together where its tips meet
-- (sand or earth: the ball opens it) or solid rock with a barrel at its foot
-- (blow it up: the blast takes the foot out)
function Rooms.rockWall(rng)
    local room, wx, f, ceil = pillarRoom(rng, "rock wall")
    local roll = rng:random()
    local joint = roll < 0.35 and "sand" or (roll < 0.6 and "earth" or nil)
    -- (what it's built of: levelgen/rooms.lua Rooms.trapMaterial - with a
    -- joint the joint is the way, the rest is rock or what the biome has)
    local material = Rooms.trapMaterial(rng)
    local cells, _, edges = pillar(room, rng, wx, ceil, f, material, joint)
    room.variant = joint or "rock"
    room.material = material
    local solvers = { "standard", "exploding", "bullet" }
    if not joint then
        room.barrels[1] = { x = edges[f - 1][1] - 2, y = f - 1, kind = barrelFor(material) }
    end
    -- (soft: sand holds it shut - the way-through tests count sand as passable)
    room.gate = { cells = cells, solvers = solvers, required = false, soft = joint == "sand" }
    return room
end

-- A thick pillar of earth: needs a ball that drills or blasts
function Rooms.dirtPlug(rng)
    local room, wx, f, ceil = pillarRoom(rng, "dirt plug")
    local cells = pillar(room, rng, wx, ceil, f, T.DIRT, nil)
    -- (earth pillars are fat: widen every row by a cell on each side)
    local g, extra = room.grid, {}
    for _, i in ipairs(cells) do
        local x, y = (i - 1) % room.w, math.floor((i - 1) / room.w)
        for _, dx in ipairs({ -2, -1, 1, 2 }) do
            local j = y * room.w + x + dx + 1
            if g:get(x + dx, y) == T.EMPTY then g:set(x + dx, y, T.DIRT); room.keep[j] = true; extra[#extra + 1] = j end
        end
    end
    for _, j in ipairs(extra) do cells[#cells + 1] = j end
    room.gate = { cells = cells, solvers = { "exploding", "bullet" }, required = true }
    return room
end

-- A rockfall (zával): the ceiling came down - a heap of small loose rocks
-- (light bodies, not cells) from the floor up to the ceiling, the hole it
-- came out of over it, with more rocks in it. A big target: every shot
-- knocks some away, two or three get through, a blast at once - and what
-- was in the hole comes down after them. Any ball will do.
Rooms.RUBBLE_DENSITY = 4  -- (the boulders' 8: a shot moves them)
Rooms.RUBBLE_STEP = 2.6   -- cells between two rocks' centres
local function rubbleRock(room, rng, x, y)
    room.rubble[#room.rubble + 1] = { x = x, y = y, size = rng:random(22, 28) }
end
function Rooms.rubble(rng)
    local room, wx, f, ceil = pillarRoom(rng, "rockfall")
    room.rubble = {}
    local g = room.grid
    -- where it came down the ceiling sags to a low neck over the heap (a
    -- heap of loose rocks stands no steeper than ~40 degrees: up to a high
    -- ceiling it would fill the room)
    local neck = rng:random(10, 12)           -- air rows under the sag
    local low = f - neck - 1                  -- the sag's lowest rock row
    local span = rng:random(9, 12)            -- half width of the sag
    for x = wx - span - 6, wx + span + 6 do
        local t = math.max(0, math.abs(x - wx) - 2) / (span + 4)
        local c = math.floor(low - (low - ceil) * math.min(1, t * t) + 0.5)
        for y = ceil + 1, c do g:set(x, y, T.STONE) end
    end
    -- the hole in the sag it fell out of (more rocks in it)
    local hw = rng:random(2, 3)
    local lean = rng:random(-1, 1)
    for y = low - 7, low do
        local dx = math.floor((low - y) / 4) * lean
        for x = wx - hw + dx, wx + hw + dx do g:set(x, y, T.EMPTY) end
    end
    local d = Rooms.RUBBLE_STEP
    local row, y = 0, f - 1.3
    while y > low - 6.5 do
        local h = f - y                       -- cells over the floor
        local half = (y > low) and (hw + 1 + (neck - h) * 1.2) or hw
        local off = (row % 2 == 1) and d / 2 or 0
        local x = wx + 0.5 + off - math.floor((half + off) / d) * d
        while x <= wx + 0.5 + half do
            local cx, cy = math.floor(x), math.floor(y)
            local clear = true
            for dy = -1, 1 do
                for dx = -1, 1 do
                    if g:get(cx + dx, cy + dy) ~= T.EMPTY then clear = false end
                end
            end
            if clear then rubbleRock(room, rng, x, y) end
            x = x + d
        end
        row, y = row + 1, y - d * 0.87
    end
    return room
end

-- An hourglass (the desert only): over the way a store of sand in the rock,
-- its funnel plugged; a ball passing under it (src/sinkhole.lua) opens it
-- and the sand pours down onto the way - onto the ball, or into a heap to
-- dig through. Fly past high, or quick.
function Rooms.hourglass(rng)
    local room = newRoom("hourglass", rng:random(38, 46))
    local f = rng:random(r(27), r(30))
    room.entry, room.exit = { y = f }, { y = f }
    -- (the ceiling low enough to leave rock over it for the store)
    local ceil = f - rng:random(r(13), r(15))
    carveProfile(room, function() return f end, function() return ceil end)
    local g, w = room.grid, room.w
    local wx = math.floor(w / 2) + rng:random(-3, 3)
    local half = rng:random(5, 7)
    local top = ceil - 9
    local plug = {}
    for y = top, ceil - 1 do
        -- a funnel: full width at the top, two cells at the bottom
        local k = (y - top) / (ceil - 1 - top)
        local hw = math.max(1, math.floor(half * (1 - k * k) + 0.5))
        for x = wx - hw, wx + hw - 1 do g:set(x, y, T.SAND); room.keep[y * w + x + 1] = true end
    end
    for x = wx - 1, wx do
        g:set(x, ceil, T.STONE); room.keep[ceil * w + x + 1] = true
        plug[#plug + 1] = ceil * w + x + 1
    end
    room.sink = { x0 = wx - 4, x1 = wx + 3, y = f, plug = plug, under = ceil }
    return room
end

-- A sand drift (the desert only): the wind has piled the sand into a low
-- neck where the ceiling sags, floor to ceiling, and down both sides. Dig
-- through it - every hard shot throws sand out of it - or let the wind
-- take it: a gust blows the grains off its face (src/wind.lua).
function Rooms.sandDrift(rng)
    local room, wx, f, ceil = pillarRoom(rng, "sand drift")
    local g = room.grid
    local neck = rng:random(7, 8)             -- air rows under the sag
    local low = f - neck - 1                  -- the sag's lowest rock row
    local span = rng:random(4, 6)             -- half width of the sag
    for x = wx - span - 6, wx + span + 6 do
        local t = math.max(0, math.abs(x - wx) - 1) / (span + 4)
        local c = math.floor(low - (low - ceil) * math.min(1, t * t) + 0.5)
        for y = ceil + 1, c do g:set(x, y, T.STONE) end
    end
    -- the drift: under the sag up to it, a slope down each side (gentler
    -- on the wind's side)
    local lean = rng:random() < 0.5 and 1.4 or 1.0
    for y = low + 1, f - 1 do
        local h = y - low                     -- rows under the sag's foot
        local left = 2 + h * lean * 0.8
        local right = 2 + h * (2.4 - lean) * 0.8
        for x = math.floor(wx - left), math.ceil(wx + right) do
            if g:get(x, y) == T.EMPTY then g:set(x, y, T.SAND) end
        end
    end
    room.drift = { x = wx, low = low, floor = f }
    return room
end

-- A sinkhole (the desert only): the floor in the middle of the chamber is
-- sand like the rest - but a basin of it, over a plugged throat. Let the
-- ball stop on it and the plug gives (src/sinkhole.lua): the sand pours
-- down and the ball with it, into a tunnel under the floor that climbs back
-- up to the exit. Not a dead end: the long way round. Fly over it.
function Rooms.sinkhole(rng)
    local h = Rooms.H + 16
    local room = newRoom("sinkhole", rng:random(46, 56))
    room.h, room.grid = h, Grid.new(room.w, h, T.STONE) -- (taller: the tunnel under the floor)
    local w, g = room.w, room.grid
    local f = rng:random(r(20), r(24))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(16), r(20)))
    carveProfile(room, function() return f end, function() return ceil end)
    local wx = math.floor(w * 0.42) + rng:random(-2, 2)
    local half, depth = rng:random(7, 9), rng:random(7, 9)
    -- the basin, flush with the floor, full of sand; its throat (3 wide)
    for x = wx - half, wx + half do
        local d = math.floor(depth * (1 - ((x - wx) / (half + 1)) ^ 2) + 0.5) -- (a bowl)
        for y = f, f + d - 1 do g:set(x, y, T.SAND); room.keep[y * w + x + 1] = true end
    end
    local throatTop = f + depth
    local tunnel = throatTop + 3 -- the tunnel's ceiling row (air below it)
    local plug = {}
    for y = throatTop, tunnel do
        for x = wx - 1, wx + 1 do
            g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true
            if y == throatTop then plug[#plug + 1] = y * w + x + 1 else g:set(x, y, T.EMPTY) end
        end
    end
    for x = wx - 1, wx + 1 do g:set(x, throatTop, T.STONE) end
    -- the tunnel: from under the throat on, its floor climbing to the exit's
    local tf = tunnel + 7                       -- its floor under the throat
    local x0, x1 = wx - 4, w - 5
    for x = x0, x1 do
        local k = math.max(0, (x - (wx + 6)) / math.max(1, x1 - (wx + 6)))
        local fl = math.floor(tf + (f - tf) * k + 0.5)
        for y = fl - 7, fl - 1 do
            if y > f or x >= x1 - 8 then g:set(x, y, T.EMPTY) end -- (it comes up through the floor by the exit)
        end
    end
    room.sink = { x0 = wx - half, x1 = wx + half, y = f, plug = plug }
    return room
end

-- A big open cave, half again as tall as the other rooms: a bumpy floor,
-- maybe a pool in a dip, earth islands hanging in the air with coins over
-- them, the exit low or up on a ledge. Room to fly (and to miss).
function Rooms.cavern(rng)
    local h = math.floor(Rooms.H * 1.5)
    local room = newRoom("cavern", rng:random(56, 72), h)
    room.w = math.floor(room.w * Rooms.widthScale + 0.5)
    room.grid = Grid.new(room.w, h, T.STONE)
    local w = room.w
    local e = h - rng:random(8, 12)
    local high = rng:random() < 0.4
    local x = high and (e - rng:random(12, 18)) or (h - rng:random(8, 12))
    room.entry, room.exit = { y = e }, { y = x }
    local fb = bumps(rng, rng:random(2, 4))
    local ledge = w - rng:random(9, 12)
    local base = math.max(e, x) + 2
    carveProfile(room,
        function(cx)
            if high and cx >= ledge then return x end
            if cx < 6 then return e end
            if cx > w - 7 and not high then return x end
            return math.min(h - 4, base + fb(cx))
        end,
        function(cx) return 3 + math.floor(2 + 2 * math.sin(cx * 0.21)) end)
    if high then fillRect(room, ledge, x, w - 1, h - 4, T.STONE, true) end
    -- a pool in the middle of the floor
    if rng:random() < 0.5 then
        local px0 = math.floor(w * 0.35) + rng:random(-3, 3)
        local px1 = px0 + rng:random(7, 11)
        local floorAt = base + fb(px0)
        for cx = px0, px1 do
            for cy = floorAt, floorAt + 3 do
                if cy < h - 3 then room.grid:set(cx, cy, cy == floorAt and T.EMPTY or T.WATER) end
            end
        end
    end
    -- islands in the air
    local n = rng:random(2, 3)
    for k = 1, n do
        local ix = math.floor(w * k / (n + 1)) + rng:random(-4, 4)
        local iy = math.floor(h * 0.45) + rng:random(-6, 4)
        local iw = rng:random(6, 10)
        for dx = 0, iw - 1 do
            local thick = (dx == 0 or dx == iw - 1) and 1 or (2 + (dx % 3 == 1 and 1 or 0))
            for dy = 0, thick - 1 do room.grid:set(ix + dx, iy + dy, T.DIRT) end
        end
        if rng:random() < 0.7 then room.coins[#room.coins + 1] = { x = ix + math.floor(iw / 2), y = iy - 3 } end
    end
    return room
end

-- A great hall: a cave twice as tall and two or three rooms wide - a high
-- dome of a ceiling, rolling hills, a lake in a hollow, ledges of rock at
-- different heights in the air (coins, a heap of gold on the highest), the
-- way out low on the far side or up on a high shelf. Room to fly: long
-- lobs, high bounces.
function Rooms.greatHall(rng)
    local h = math.floor(Rooms.H * 2)
    local room = newRoom("great hall", rng:random(90, 120), h)
    room.w = math.floor(room.w * Rooms.widthScale + 0.5)
    room.grid = Grid.new(room.w, h, T.STONE)
    local w = room.w
    local e = h - rng:random(14, 18)
    local high = rng:random() < 0.35
    local x = high and (e - rng:random(18, 26)) or (h - rng:random(14, 18))
    room.entry, room.exit = { y = e }, { y = x }
    local hills = bumps(rng, rng:random(3, 5))
    local base = math.max(e, x) + 2
    local ledge = w - rng:random(10, 14)
    local top = rng:random(5, 8)
    carveProfile(room,
        function(cx)
            if high and cx >= ledge then return x end
            if cx < 7 then return e end
            if cx > w - 8 and not high then return x end
            return math.min(h - 4, base + hills(cx))
        end,
        function(cx)
            -- a dome: high in the middle, lower to the sides, a bit ragged
            local t = cx / (w - 1)
            local dome = math.floor((h * 0.32) * (1 - math.sin(t * math.pi) ^ 0.7) + 2 * math.sin(cx * 0.27) + 0.5)
            return math.max(2, top + dome)
        end)
    if high then fillRect(room, ledge, x, w - 1, h - 4, T.STONE, true) end
    -- a lake in a hollow of the floor
    if rng:random() < 0.65 then
        local lx0 = math.floor(w * (0.3 + rng:random() * 0.2))
        local lx1 = lx0 + rng:random(14, 22)
        local f = base + hills(lx0)
        for cx = lx0, lx1 do f = math.max(f, base + hills(cx)) end
        local depth = math.min(rng:random(5, 8), h - 4 - f)
        if depth >= 3 then basin(room, rng, lx0, lx1, f, depth, T.WATER, { dry = 1, lining = T.STONE }) end
    end
    -- ledges of rock in the air, stepping up towards the middle
    local n = rng:random(3, 5)
    local best
    for k = 1, n do
        local lw = rng:random(8, 13)
        local lx = math.floor((w - lw) * k / (n + 1)) + rng:random(-5, 5)
        local floorHere = base + hills(lx + math.floor(lw / 2))
        local ly = floorHere - rng:random(14, math.max(16, math.floor(h * 0.55)))
        -- (only where there is air all round it)
        local clear = true
        for cx = lx - 1, lx + lw do
            for cy = ly - 4, ly + 3 do if room.grid:get(cx, cy) ~= T.EMPTY then clear = false end end
        end
        if clear then
            for dx = 0, lw - 1 do
                local thick = (dx == 0 or dx == lw - 1) and 1 or 2 + (dx % 4 == 1 and 1 or 0)
                for dy = 0, thick - 1 do room.grid:set(lx + dx, ly + dy, T.STONE); room.keep[(ly + dy) * w + lx + dx + 1] = true end
            end
            room.coins[#room.coins + 1] = { x = lx + math.floor(lw / 2), y = ly - 3 }
            if not best or ly < best.y then best = { x = lx, y = ly, w = lw } end
        end
    end
    -- the highest ledge holds a heap of gold
    if best then
        for dx = 2, best.w - 3 do
            local k = math.min(dx - 1, best.w - 2 - dx)
            for dy = 1, math.min(2, k) do room.grid:set(best.x + dx, best.y - dy, T.NUGGET) end
        end
    end
    room.hall = { ledges = n, high = high }
    return room
end

-- An underground lake across the room: stone pillars stick out of it to
-- land on, coins hang over the water
function Rooms.lake(rng)
    local room = newRoom("lake", rng:random(46, 58))
    local f = rng:random(r(22), r(28))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(15), r(19)))
    local cb = bumps(rng, 2)
    carveProfile(room, function() return f end, function(x) return ceil + math.max(0, cb(x)) end)
    local x0, x1 = 8, room.w - 9
    local depth = rng:random(4, 6)
    basin(room, rng, x0, x1, f, depth + 1, T.WATER, { lining = T.STONE, keep = true })
    -- pillars
    local n = rng:random(1, 3)
    for k = 1, n do
        local px = x0 + math.floor((x1 - x0) * k / (n + 1)) + rng:random(-2, 2)
        local pw = rng:random(2, 4)
        local top = f - rng:random(0, 3)
        fillRect(room, px, top, px + pw - 1, f + depth - 1, T.STONE, true)
        room.coins[#room.coins + 1] = { x = px + math.floor(pw / 2), y = top - 4 }
    end
    -- gold on the bottom by the first bank, in open water (a sinking ball's)
    local n = 0
    for cx = x0 + 5, x1 do
        if room.grid:get(cx, f) == T.WATER then
            local y = f
            while room.grid:get(cx, y + 1) == T.WATER do y = y + 1 end
            if y >= f + 2 then room.grid:set(cx, y, T.NUGGET); n = n + 1 end
            if n >= 6 then break end
        elseif n > 0 then break end
    end
    return room
end

-- A flooded dip: the tunnel sinks into water and comes up again, with only
-- a low gap of air over the water to fly through (water drag is strong: no
-- deep swims, at most as deep as a pond)
function Rooms.siphon(rng)
    local room = newRoom("siphon", rng:random(40, 48))
    local e = rng:random(r(20), r(26))
    room.entry, room.exit = { y = e }, { y = e }
    local dip = rng:random(5, 6)
    local tall = OPEN
    local a, b = 9, room.w - 10
    local function floorAt(x)
        if x <= a or x >= b then return e end
        local t = (x - a) / (b - a)
        return e + math.floor(dip * math.sin(t * math.pi) + 0.5)
    end
    carveProfile(room, floorAt, function(x)
        if x <= a or x >= b then return e - tall - 3 end
        return floorAt(x) - tall
    end)
    -- water up to the floor of the openings
    for y = e, room.h - 2 do
        for x = 1, room.w - 2 do
            if room.grid:get(x, y) == T.EMPTY then room.grid:set(x, y, T.WATER) end
        end
    end
    return room
end

-- A chasm across the room, crossed by thin earth bridges with gaps between
-- them. Down below a slope leads back up to the exit side (a long way round)
function Rooms.chasm(rng)
    local room = newRoom("chasm", rng:random(44, 54))
    local f = rng:random(r(18), r(22))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(16)))
    local x0, x1 = 8, room.w - 9
    local bottom = math.min(room.h - 4, f + rng:random(13, 17))
    carveProfile(room, function(x)
        if x < x0 or x > x1 then return f end
        -- the bottom rises towards the exit side, to a step 6 below the floor
        local t = (x - x0) / (x1 - x0)
        return math.floor(bottom - (bottom - (f + 6)) * t * t + 0.5)
    end, function() return ceil end)
    -- bridges: earth slabs at floor level with gaps
    local x = x0
    while x < x1 - 2 do
        local len = rng:random(5, 9)
        for bx = x, math.min(x1, x + len - 1) do room.grid:set(bx, f, T.DIRT) end
        x = x + len + rng:random(3, 5)
    end
    room.coins[#room.coins + 1] = { x = math.floor((x0 + x1) / 2), y = f + 6 }
    return room
end

-- Two ways through: from the entry hall a lob onto a ledge takes the high
-- road (short, over a lava pool, coins above it); rolling on takes the low
-- road (long, winding down and back up). Both come out in the exit hall.
function Rooms.fork(rng)
    local h = math.floor(Rooms.H * 1.6)
    local room = newRoom("fork", rng:random(62, 74), h)
    room.w = math.floor(room.w * Rooms.widthScale + 0.5)
    room.grid = Grid.new(room.w, h, T.STONE)
    local g, w = room.grid, room.w
    local e = math.floor(h / 2) + 3          -- entry and exit floor
    local u = e - 13                         -- the high road's floor
    local l = e + math.floor(h * 0.22)       -- the low road's lowest floor
    room.entry, room.exit = { y = e, open = OPEN }, { y = e, open = OPEN }
    room.highRoad, room.lowRoad = { y = u }, { y = l }
    local function air(x0, y0, x1, y1)
        for y = math.max(1, y0), math.min(h - 2, y1) do
            for x = math.max(0, x0), math.min(w - 1, x1) do g:set(x, y, T.EMPTY) end
        end
    end
    local hall = rng:random(17, 20)
    -- openings and halls: tall enough to lob up to the high road
    air(0, e - OPEN, 2, e - 1)
    air(w - 3, e - OPEN, w - 1, e - 1)
    air(3, u - OPEN - 2, hall, e - 1)
    air(w - hall - 1, u - OPEN - 2, w - 4, e - 1)
    -- the high road: a straight tunnel from ledge to ledge
    air(hall + 1, u - OPEN, w - hall - 2, u - 1)
    -- a lava pool in its floor, stone lined, coins over it
    local p0 = math.floor(w / 2) - rng:random(3, 5)
    local p1 = p0 + rng:random(6, 9)
    fillRect(room, p0 - 1, u, p1 + 1, u + 3, T.STONE, true)
    fillRect(room, p0, u, p1, u + 2, T.LAVA, true)
    for k = 0, 2 do room.coins[#room.coins + 1] = { x = p0 + math.floor((p1 - p0) * (k + 0.5) / 3), y = u - 5 } end
    -- the low road: down from the entry hall, winding, back up to the exit hall
    local fb = bumps(rng, 2)
    local a, b = hall - 2, w - hall + 1
    for x = a, b do
        local t = (x - a) / (b - a)
        local dip = math.sin(t * math.pi)
        local floor = math.floor(e + (l - e) * dip + fb(x) * dip + 0.5)
        air(x, floor - OPEN, x, floor - 1)
    end
    return room
end

-------------------------------------------------------------------------
-- Modifiers: a twist on any plain room, so the same room comes up in more
-- than one shape (levelgen/course.lua applies them)
-------------------------------------------------------------------------

-- The floor row under column x (the top solid cell under open air, from the
-- bottom), or nil
local function floorRow(room, x)
    local g = room.grid
    for y = room.h - 3, 2, -1 do
        if g:get(x, y) == T.EMPTY and g:isSolid(x, y + 1) then return y + 1 end
    end
end
local function ceilRow(room, x)
    local g = room.grid
    for y = 3, room.h - 2 do
        if g:get(x, y) == T.EMPTY and g:isSolid(x, y - 1) then return y - 1 end
    end
end

local MODS = {}

-- a pool sunk into the middle of the floor (lava in a hot hole)
function MODS.flooded(room, rng, theme)
    local fill = (theme == "volcanic" or theme == "glass") and T.LAVA or T.WATER
    local a = math.floor(room.w * 0.3) + rng:random(-3, 3)
    local b = math.min(room.w - 8, a + rng:random(8, 14))
    local depth = rng:random(3, 5)
    local done = 0
    for x = a, b do
        local f = floorRow(room, x)
        local depth = math.max(1, math.floor(depth * math.sin((x - a) / math.max(1, b - a) * math.pi) ^ 0.45 + 0.5))
        if f and not room.keep[f * room.w + x + 1] then
            local ok = true
            for y = f, f + depth do if y >= room.h - 2 or room.keep[y * room.w + x + 1] then ok = false end end
            if ok then
                for y = f, f + depth - 1 do room.grid:set(x, y, fill); room.keep[y * room.w + x + 1] = true end
                room.grid:set(x, f + depth, T.STONE); room.keep[(f + depth) * room.w + x + 1] = true
                done = done + 1
            end
        end
    end
    -- line the sides (lava would eat the dirt; water would run off a step)
    for x = a - 1, b + 1, b - a + 2 do
        local f = floorRow(room, x)
        if f then for y = f, f + depth do if room.grid:get(x, y) ~= T.WATER and room.grid:get(x, y) ~= T.LAVA then room.grid:set(x, y, T.STONE); room.keep[y * room.w + x + 1] = true end end end
    end
    return done > 0
end

-- a bag of sand hanging from the ceiling in a thin earth crust: knock it (a
-- lob, a blast) and it all comes down
function MODS.sandCeiling(room, rng)
    local a = math.floor(room.w * 0.35) + rng:random(-4, 4)
    local b = math.min(room.w - 6, a + rng:random(7, 11))
    local depth = 4
    local cols = {}
    for x = a, b do
        local c, f = ceilRow(room, x), floorRow(room, x)
        if not (c and f and f - (c + depth) >= OPEN + 2) then return false end
        for y = c + 1, c + depth do if room.keep[y * room.w + x + 1] or room.grid:get(x, y) ~= T.EMPTY then return false end end
        cols[#cols + 1] = { x, c }
    end
    if #cols < 5 then return false end
    for k, col in ipairs(cols) do
        local x, c = col[1], col[2]
        local edge = k == 1 or k == #cols
        for y = c + 1, c + depth do
            local t = (edge or y == c + depth) and T.DIRT or T.SAND
            room.grid:set(x, y, t); room.keep[y * room.w + x + 1] = true
        end
    end
    return true
end

-- boulders on the floor
function MODS.boulders(room, rng)
    local n = 0
    for _ = 1, rng:random(1, 2) do
        local x = rng:random(math.floor(room.w * 0.25), math.floor(room.w * 0.75))
        local spot = Rooms.floorSpot(room, x)
        if spot then room.boulders[#room.boulders + 1] = { x = spot.x, y = spot.y }; n = n + 1 end
    end
    return n > 0
end

-- a stack of barrels: two explosive and a water or sand one
function MODS.barrels(room, rng)
    local x = rng:random(math.floor(room.w * 0.3), math.floor(room.w * 0.7))
    local n = 0
    for k = 0, 2 do
        local spot = Rooms.floorSpot(room, x + k * 3)
        if spot then
            room.barrels[#room.barrels + 1] = { x = spot.x, y = spot.y, kind = k == 2 and (rng:random() < 0.5 and "water" or "sand") or "explosive" }
            n = n + 1
        end
    end
    return n > 0
end

-- A timber shelf hung from the ceiling on two hangers, a load on it
-- (src/beam.lua: timber burns away, src/collapse.lua: what it held falls):
-- deck rows deckY..deckY+1 from x0 to x1, the hangers at both ends up to the
-- rock, the load (`load` cells, loadH rows) between them - clear of the
-- ceiling (it must hang on the timber alone). Returns false (and changes
-- nothing) where it doesn't fit.
local function hangShelf(room, x0, x1, deckY, load, loadH)
    local g = room.grid
    local free = function(x, y) return g:get(x, y) == T.EMPTY and not room.keep[y * room.w + x + 1] end
    local tops = {}
    for x = x0, x1 do
        local c = ceilRow(room, x)
        if not c or c >= deckY - loadH - 2 then return false end
        for y = c + 1, deckY + 1 do if not free(x, y) then return false end end
        tops[x] = c
    end
    for _, x in ipairs({ x0, x0 + 1, x1 - 1, x1 }) do fillRect(room, x, tops[x] + 1, x, deckY - 1, T.BEAM, true) end
    fillRect(room, x0, deckY, x1, deckY + 1, T.BEAM, true)
    fillRect(room, x0 + 2, deckY - loadH, x1 - 2, deckY - 1, load, true)
    room.shelf = { x0 = x0, x1 = x1, deck = deckY, loadTop = deckY - loadH, load = load }
    return true
end

-- a timber shelf hanging from the ceiling with gold ore or rock salt on it:
-- set it alight (a blast, a fiery ball, burning gas) and it comes down
function MODS.timberShelf(room, rng, theme)
    for _ = 1, 8 do
        local w = rng:random(9, 13)
        local x0 = rng:random(math.floor(room.w * 0.25), math.max(math.floor(room.w * 0.25), math.floor(room.w * 0.75) - w))
        local f = floorRow(room, x0 + math.floor(w / 2))
        if f then
            local deckY = f - rng:random(9, 11)
            local load = (theme == "salt" and T.SALT) or (rng:random() < 0.6 and T.GOLD or T.SALT)
            if hangShelf(room, x0, x0 + w - 1, deckY, load, rng:random(2, 3)) then return true end
        end
    end
    return false
end

Rooms.MODIFIERS = {
    { name = "timberShelf", weight = 1 },
    { name = "flooded", weight = 3 },
    { name = "sandCeiling", weight = 2 },
    { name = "boulders", weight = 1.5 },
    { name = "barrels", weight = 1.5 },
}
-- theme -> modifier weight multipliers
Rooms.MODIFIER_BIAS = {
    ice = { flooded = 2 }, volcanic = { flooded = 1.5, barrels = 1.5 }, desert = { sandCeiling = 2.5, flooded = 0.4 },
    glass = { flooded = 2, sandCeiling = 2 }, -- (sand falling into lava: glass)
    course = { flooded = 2.5, sandCeiling = 0.3, boulders = 0.5 }, -- (water hazards)
    bog = { flooded = 2, sandCeiling = 0.3 },
    salt = { flooded = 2, barrels = 1.5, timberShelf = 1.5 },
}

-- Apply a random modifier; returns its name if it changed the room
function Rooms.modify(room, rng, theme, name)
    name = name or Rooms.pick(rng, Rooms.MODIFIERS, Rooms.MODIFIER_BIAS[theme or ""]).name
    if MODS[name] and MODS[name](room, rng, theme) then
        room.modifier = name
        return name
    end
end

---------------------------------------------------------------------------
-- Set pieces: a trap ready to spring. None of them is required: the room can
-- be played without springing it, springing it makes it easier (or pays).
---------------------------------------------------------------------------

-- A pit across the floor and, hanging from the ceiling over its near edge, a
-- stone tank of `fill` with a thin bottom. An explosive barrel stands under
-- the tank: blow it and the bottom breaks, the tank empties into the pit.
-- opts.bottom: the tank's bottom is this material (glass: hit it hard from
-- below; ice: melt it, bore it, break it with the heavy ball) and there is
-- no barrel - the ball itself springs it
local function tankOverPit(rng, name, pitFill, pitDepth, fill, opts)
    opts = opts or {}
    local room = newRoom(name, rng:random(42, 52))
    local f = rng:random(r(25), r(30))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = math.min(openCeil(f - rng:random(r(16), r(21))), f - 18)
    carveProfile(room, function() return f end, function() return ceil end)
    local x0 = math.floor(room.w * 0.42) + rng:random(-2, 2)
    local x1 = math.min(room.w - 9, x0 + rng:random(10, 14))
    -- the pit, lined with stone
    fillRect(room, x0 - 2, f, x1 + 2, f + pitDepth + 1, T.STONE, true)
    fillRect(room, x0, f, x1, f + pitDepth - 1, T.EMPTY)
    if pitFill then fillRect(room, x0, f + 1, x1, f + pitDepth - 1, pitFill) end
    -- the tank: over the whole pit and then some (a big target from below),
    -- from the ceiling down to its bottom, 6 rows of air over the floor
    local tx0, tx1 = x0 - 5, x1 + 2
    local bottom = f - 7
    fillRect(room, tx0, ceil + 1, tx1, bottom, T.STONE, true)
    -- (the glass hopper: its tank holds enough sand to fill its chasm)
    local fillTop = math.max(ceil + 1, bottom - (opts.tall and 11 or 7))
    if opts.bottom then
        -- one thin row of glass / ice for a bottom: easy to break, all of it
        fillRect(room, tx0 + 1, fillTop, tx1 - 1, bottom - 1, fill, true)
        fillRect(room, tx0 + 1, bottom, tx1 - 1, bottom, opts.bottom, true)
        room.trap = { kind = "tank", bottom = rectCells(room, tx0 + 1, bottom, tx1 - 1, bottom),
                      pit = { x0 = x0, x1 = x1, top = f, depth = pitDepth } }
    else
        fillRect(room, tx0 + 1, fillTop, tx1 - 1, bottom - 2, fill, true)
        room.barrels[1] = { x = x0 - 3, y = f - 1, kind = "explosive" }
    end
    return room
end

-- Lava pit under a water tank: blow the barrel, the water crusts the lava
-- over into a stone bridge (or jump it as in the lava pit)
function Rooms.dam(rng) return tankOverPit(rng, "dam", T.LAVA, rng:random(3, 5), T.WATER) end

-- A deep chasm under a sand hopper: blow the barrel and the sand fills it
function Rooms.sandHopper(rng) return tankOverPit(rng, "sand hopper", nil, rng:random(8, 11), T.SAND) end

-- A deep chasm under a sand hopper with a glass bottom: no barrel - lob the
-- ball hard into the glass from below, it breaks and the sand pours down
function Rooms.glassHopper(rng)
    return tankOverPit(rng, "glass hopper", nil, rng:random(5, 7), T.SAND, { bottom = T.GLASS, tall = true })
end

-- A lava pit under a water tank with a bottom of ice: melt it (the fiery
-- ball), bore it (the bullet), break it (the heavy ball, a blast) and the
-- water crusts the lava over. Or jump the lava.
function Rooms.frozenDam(rng)
    return tankOverPit(rng, "frozen dam", T.LAVA, rng:random(3, 5), T.WATER, { bottom = T.ICE })
end

-- A pit across the floor and over it a slab of ice hanging from a rock
-- overhang on a thin, long neck of glass (or ice). Break the neck: the slab drops
-- into the pit and lies there as a bridge (src/collapse.lua: what loses its
-- hold falls as one body). Or lob over the pit, under the slab.
function Rooms.iceBridge(rng)
    local room = newRoom("ice bridge", rng:random(34, 42))
    local f = rng:random(r(24), r(28))
    room.entry, room.exit = { y = f }, { y = f }
    local thick, gap = 3, rng:random(6, 7)             -- the slab; air under it
    -- the neck: long enough to aim at (6-8 cells, a ball is 2), shorter
    -- only in a low room (the rock it hangs from needs 2 rows, the ceiling 3)
    local neckLen = math.max(3, math.min(rng:random(6, 8), f - gap - thick - 9))
    local ceil = math.min(openCeil(f - rng:random(r(14), r(17))), f - gap - thick - neckLen - 4)
    carveProfile(room, function() return f end, function() return ceil end)
    local pw = rng:random(11, 14)
    local x0 = math.floor((room.w - pw) / 2) + rng:random(-2, 2)
    local x1 = x0 + pw - 1
    -- the pit: as deep as the slab and a row, lined with stone
    fillRect(room, x0 - 1, f, x1 + 1, f + thick + 1, T.STONE, true)
    fillRect(room, x0, f, x1, f + thick, T.EMPTY, true)
    -- the slab (a cell narrower than the pit on each side: it drops in clean)
    local sb = f - gap
    local st = sb - thick + 1
    fillRect(room, x0 + 1, st, x1 - 1, sb, T.ICE, true)
    -- the neck, and the rock it hangs from
    local mid = math.floor((x0 + x1) / 2)
    local neckMat = rng:random() < 0.6 and T.GLASS or T.ICE
    local nt = st - neckLen
    fillRect(room, mid, nt, mid + 1, st - 1, neckMat, true)
    fillRect(room, mid - 3, ceil + 1, mid + 4, nt - 1, T.STONE, true)
    room.trap = { kind = "slab", neck = rectCells(room, mid, nt, mid + 1, st - 1),
                  pit = { x0 = x0, x1 = x1, top = f, depth = thick + 1 } }
    return room
end

-- A pillar of glass across the chamber: a hard shot breaks through it (the
-- crack runs on and a hole falls out), the heavy ball easily
function Rooms.glassWall(rng)
    local room, wx, f, ceil = pillarRoom(rng, "glass wall")
    local cells = pillar(room, rng, wx, ceil, f, T.GLASS, nil)
    room.gate = { cells = cells, solvers = { "standard", "heavy", "exploding", "bullet" }, required = false }
    return room
end

-- A rock pillar and a line of barrels leading up to it: set off the first
-- one, they go off one after another (a blast sets off barrels ~20 cells
-- away) and the last one takes the pillar's foot out
function Rooms.barrelChain(rng)
    local room, wx, f, ceil = pillarRoom(rng, "barrel chain")
    local material = Rooms.trapMaterial(rng)
    if material == T.SALT then material = T.GLASS end -- (a chain of blasts: salt wants water)
    room.material = material
    local cells, _, edges = pillar(room, rng, wx, ceil, f, material, nil)
    local x = edges[f - 1][1] - 2
    while x >= 5 or #room.barrels < 2 do
        room.barrels[#room.barrels + 1] = { x = math.max(4, x), y = f - 1, kind = "explosive" }
        x = x - rng:random(8, 11)
    end
    room.gate = { cells = cells, solvers = { "standard", "exploding", "bullet" }, required = false }
    return room
end

-- A sealed vault under the floor with a heap of gold in it (seen through the rock),
-- a barrel on top: blow it open and drop in for the coins - then get out
function Rooms.vault(rng)
    local room = newRoom("vault", rng:random(32, 40))
    local f = rng:random(r(20), r(25))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(16)))
    carveProfile(room, function() return f end, function() return ceil end)
    local vw = rng:random(7, 10)
    local vx0 = math.floor((room.w - vw) / 2) + rng:random(-3, 3)
    local top = f + 3 -- 3 rows of floor over it
    fillRect(room, vx0 - 1, f, vx0 + vw, top + 6, T.STONE, true)
    fillRect(room, vx0, top, vx0 + vw - 1, top + 4, T.EMPTY, true)
    -- a heap of gold on its floor (src/gold.lua: 1 coin a nugget) - or, one
    -- vault in three, a treasure chest (an upgrade for the run) in a ring of it
    if rng:random() < 0.35 then
        local mid = vx0 + math.floor(vw / 2)
        for cx = vx0, vx0 + vw - 1 do
            if math.abs(cx - mid) > 2 then fillRect(room, cx, top + 3, cx, top + 4, T.NUGGET, true) end
        end
        room.chests[#room.chests + 1] = { x = mid, y = top + 4, content = "upgrade" }
    else
        fillRect(room, vx0, top + 3, vx0 + vw - 1, top + 4, T.NUGGET, true)
    end
    room.barrels[1] = { x = vx0 + math.floor(vw / 2), y = f - 1, kind = "explosive" }
    return room
end

-- A loft of timber hanging under the ceiling with a heap of gold ore on it,
-- a barrel under it: blow the barrel, the timber catches, burns away and
-- the ore comes down - landing hard it cracks into nuggets. (A fiery ball,
-- a lit coal one sets it alight as well.)
function Rooms.timberLoft(rng)
    local room = newRoom("timber loft", rng:random(34, 42))
    local f = rng:random(r(24), r(30))
    room.entry, room.exit = { y = f }, { y = f }
    local deckY = f - rng:random(9, 10)
    local loadH = rng:random(2, 3)
    local ceil = deckY - loadH - rng:random(3, 4)
    carveProfile(room, function() return f end, function() return ceil end)
    local dw = rng:random(11, 14)
    local x0 = math.floor((room.w - dw) / 2) + rng:random(-3, 3)
    assert(hangShelf(room, x0, x0 + dw - 1, deckY, T.GOLD, loadH), "timber loft: no room for the shelf")
    room.barrels[1] = { x = x0 + math.floor(dw / 2) + rng:random(-1, 1), y = f - 1, kind = "explosive" }
    return room
end

-- A barricade of timber across the chamber, an explosive barrel against it
-- on the near side: blow the barrel and the timber burns away (a fiery or
-- a lit coal ball burns it too, an exploding one blows it)
function Rooms.timberBarricade(rng)
    local room, wx, f, ceil = pillarRoom(rng, "timber barricade")
    local thick = rng:random(2, 3)
    local cells = {}
    for y = ceil + 1, f - 1 do
        for x = wx, wx + thick - 1 do
            room.grid:set(x, y, T.BEAM)
            local i = y * room.w + x + 1
            room.keep[i] = true
            cells[#cells + 1] = i
        end
    end
    room.barrels[1] = { x = wx - 2, y = f - 1, kind = "explosive" }
    room.barricade = { x0 = wx, x1 = wx + thick - 1, ceil = ceil, floor = f }
    room.gate = { cells = cells, solvers = { "standard", "exploding" }, required = false }
    return room
end

---------------------------------------------------------------------------
-- Rooms built on what the materials do (docs/ROOMS.md): each asks one
-- question with more than one answer. The basic ball always gets through
-- (a lob, more shots); the right material or upgrade is a shortcut or pays
-- in coins - never the only key.
---------------------------------------------------------------------------

-- A room taller than Rooms.H (its width scaled like newRoom's)
local function tallRoom(name, w, h)
    local room = newRoom(name, w, h)
    room.w = math.floor(w * Rooms.widthScale + 0.5)
    room.grid = Grid.new(room.w, h, T.STONE)
    return room
end

-- A lava river across the whole floor, too wide to roll round. Lob it - a
-- rock islet in the middle breaks it into two shorter lobs - or float
-- across on a ball that is lighter than lava and that lava can't burn
-- (pumice), slowly: a shot out of lava is weak. Coins skim the lava: only
-- a floating ball picks them up safely. A heavy heat-proof ball (metal)
-- sinks and crawls along the bottom.
function Rooms.lavaRiver(rng)
    local room = newRoom("lava river", rng:random(46, 56))
    local f = rng:random(r(24), r(28))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(17), r(20)))
    local cb = bumps(rng, 2)
    carveProfile(room, function() return f end, function(x) return ceil + math.max(0, cb(x)) end)
    local x0, x1 = 7, room.w - 8
    local depth = rng:random(3, 4)
    basin(room, rng, x0, x1, f, depth + 1, T.LAVA, { dry = 1, lining = T.STONE, keep = true })
    -- the islet: a rock standing in the river, its top a little over the floor
    local iw = rng:random(3, 5)
    local mid = math.floor((x0 + x1) / 2) + rng:random(-3, 3)
    local i0 = mid - math.floor(iw / 2)
    fillRect(room, i0, f - rng:random(1, 3), i0 + iw - 1, f + depth + 1, T.STONE, true)
    -- coins skimming the lava (the dry row over it), one on each side of the islet
    room.coins[#room.coins + 1] = { x = math.floor((x0 + i0) / 2), y = f }
    room.coins[#room.coins + 1] = { x = math.floor((i0 + iw + x1) / 2), y = f }
    room.river = { x0 = x0, x1 = x1, top = f + 1, islet = { x0 = i0, x1 = i0 + iw - 1 } }
    return room
end

-- A dome in the ceiling over the way through, full of bog gas (it rises
-- and stays up there), and over the dome a pocket of gold on a floor of
-- wooden beams. Light the gas - the barrel under it, a fiery ball, a blast
-- - and it burns in a flash: the beams over it catch and burn away, and
-- the gold rains down into the room. Or just go through under it (a wet
-- ball doesn't catch, a dry wooden one does).
function Rooms.gasDome(rng)
    local h = math.max(Rooms.H, 44)
    local room = tallRoom("gas dome", rng:random(36, 44), h)
    local w = room.w
    local f = h - rng:random(9, 12)
    room.entry, room.exit = { y = f }, { y = f }
    -- a low chamber: the gas hangs within a barrel blast's reach of the floor
    local ceil = f - OPEN - rng:random(2, 3)
    carveProfile(room, function() return f end, function() return ceil end)
    -- the dome: an arch up from the ceiling, flat on top over the pocket
    local dw = rng:random(12, 16)
    local d0 = math.floor((w - dw) / 2) + rng:random(-3, 3)
    local d1 = d0 + dw - 1
    local dh = rng:random(5, 7)
    local pw = rng:random(6, 8)
    local p0 = math.floor((d0 + d1 - pw) / 2) + 1
    local p1 = p0 + pw - 1
    local top = ceil - dh -- (the dome's top row of gas)
    for x = d0, d1 do
        local t = (x - d0 + 0.5) / dw
        local hx = (x >= p0 and x <= p1) and dh or math.max(2, math.floor(dh * math.sin(t * math.pi) ^ 0.6 + 0.5))
        -- gas from the dome's top down into the chamber's top two rows
        for y = ceil - hx, ceil + 2 do
            room.grid:set(x, y, T.GAS)
            room.keep[y * w + x + 1] = true
        end
    end
    -- the pocket over the dome: a heap of gold on a floor of wooden beams
    -- (src/beam.lua). The burning gas under it sets the beams alight, they
    -- burn away and the gold rains down into the room
    fillRect(room, p0 - 1, top - 6, p1 + 1, top - 1, T.STONE, true)
    fillRect(room, p0, top - 2, p1, top - 1, T.BEAM, true)
    fillRect(room, p0, top - 5, p1, top - 3, T.EMPTY, true)
    fillRect(room, p0, top - 4, p1, top - 3, T.NUGGET, true)
    -- the spark: a barrel right under the dome
    table.insert(room.barrels, 1, { x = math.floor((d0 + d1) / 2) + rng:random(-2, 2), y = f - 1, kind = "explosive" })
    room.dome = { x0 = d0, x1 = d1, top = top, ceil = ceil, crust = rectCells(room, p0, top - 2, p1, top - 1),
                  pocket = { x0 = p0, x1 = p1, y0 = top - 5, y1 = top - 3 } }
    return room
end

-- A pillar of rock across the chamber standing on a foot of rock salt, and
-- a water barrel by it: burst the barrel (or bring water: the water ball, a
-- soaked ball) and the water eats the salt away from under the pillar. A
-- blast or the bullet goes through too. (The salt mine's own gate.)
function Rooms.saltPlug(rng)
    local room, wx, f, ceil = pillarRoom(rng, "salt plug")
    local cells, _, edges = pillar(room, rng, wx, ceil, f, T.STONE, nil)
    -- the foot: the bottom rows of the pillar, a cell wider each side, are salt
    local footH = OPEN - 3
    local g = room.grid
    for y = f - footH, f - 1 do
        local e = edges[y]
        if e then
            for x = e[1] - 1, e[2] + 1 do
                local i = y * room.w + x + 1
                if g:get(x, y) == T.EMPTY then cells[#cells + 1] = i end
                g:set(x, y, T.SALT)
                room.keep[i] = true
            end
        end
    end
    room.barrels[1] = { x = edges[f - 1][1] - 3, y = f - 1, kind = "water" }
    -- a low kerb of rock before it: the barrel's water stays in the trough
    -- against the salt (on open floor it would run off in a thin film)
    local kx = edges[f - 1][1] - 1 - rng:random(8, 10)
    fillRect(room, kx, f - 3, kx, f - 1, T.STONE, true)
    room.gate = { cells = cells, solvers = { "standard", "water", "exploding", "bullet" }, required = false }
    room.foot = { y0 = f - footH, y1 = f - 1 }
    return room
end

-- A floor of glass over a cave with coins in it. A heavy ball (metal)
-- lands and breaks through; the basic ball has to come down hard (a high
-- lob); a glass ball shatters on it. Out of the cave: shoot back up through
-- the hole. Rolling over it is the plain way through.
function Rooms.glassFloor(rng)
    local room = newRoom("glass floor", rng:random(34, 42))
    local f = rng:random(r(20), r(24))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(15), r(18)))
    carveProfile(room, function() return f end, function() return ceil end)
    local cw = rng:random(10, 13)
    local c0 = math.floor((room.w - cw) / 2) + rng:random(-3, 3)
    local c1 = c0 + cw - 1
    fillRect(room, c0 - 1, f, c1 + 1, f + 8, T.STONE, true)
    fillRect(room, c0, f + 2, c1, f + 6, T.EMPTY, true)
    fillRect(room, c0, f, c1, f + 1, T.GLASS, true)
    -- a heap of gold, or (one in three) a treasure chest in the middle of it
    if rng:random() < 0.35 then
        local mid = math.floor((c0 + c1) / 2)
        for cx = c0, c1 do
            if math.abs(cx - mid) > 2 then fillRect(room, cx, f + 5, cx, f + 6, T.NUGGET, true) end
        end
        room.chests[#room.chests + 1] = { x = mid, y = f + 6, content = "upgrade" }
    else
        fillRect(room, c0, f + 5, c1, f + 6, T.NUGGET, true)
    end
    room.lid = rectCells(room, c0, f, c1, f + 1)
    return room
end

-- A slope up to a high exit, under deep snow. Snow catches a fast ball (it
-- ploughs in and stops): no long rolls up the slope - lob onto the ledge,
-- where the snow takes the landing softly. Heat melts it (the fiery ball,
-- a blast) and in the ice caves the melt freezes again, into a slide.
function Rooms.snowSlope(rng)
    local room = newRoom("snow slope", rng:random(36, 44))
    local e, x = clampRow(rng:random(r(30), r(33))), rng:random(r(14), r(17))
    room.entry, room.exit = { y = e }, { y = x }
    local s0, s1 = rng:random(6, 9), room.w - rng:random(10, 13)
    local fb = bumps(rng, 1)
    local function floorAt(cx)
        if cx < s0 then return e elseif cx > s1 then return x end
        return math.floor(lerp(e, x, (cx - s0) / (s1 - s0)) + 0.5) + fb(cx)
    end
    carveProfile(room, floorAt, function() return 3 end)
    -- the snow: 2-3 cells deep on the slope and the ledge's front
    local g = room.grid
    for cx = s0, room.w - 5 do
        local fl
        for y = room.h - 3, 2, -1 do
            if g:get(cx, y) == T.EMPTY and g:isSolid(cx, y + 1) then fl = y + 1; break end
        end
        if fl then
            local d = (cx > s1 + 3) and 2 or rng:random(2, 3)
            -- (a cornice heaped at the top of the slope: the avalanche)
            if cx >= s1 - 10 and cx <= s1 + 1 then d = d + math.floor(4 * math.sin(math.pi * (cx - (s1 - 10)) / 11) + 0.5) end
            for y = fl - d, fl - 1 do
                g:set(cx, y, T.SNOW)
                room.keep[y * room.w + cx + 1] = true
            end
        end
    end
    -- the avalanche (src/avalanche.lua): the cornice comes down the slope
    -- when a ball runs up it - the zone it watches, the snow that goes
    room.avalanche = { x0 = s0, x1 = s1 - 12, snow = { x0 = s1 - 10, x1 = s1 + 1 }, dir = -1 }
    return room
end

-- A tall chimney: in low, out high on the far side. Two ways up side by
-- side: a narrow flue along the exit ledge, with a hot crack at its foot
-- that blows steam in bursts (src/gas.lua, steam vent) - a light ball
-- (wood) rolled in while it blows rides the steam up and out by the exit;
-- and a stairwell with shelves on its walls that any ball climbs, shot by
-- shot. (The flue's walls keep the steam together: in the open it spreads
-- and thins out.)
function Rooms.steamChimney(rng)
    local h = math.floor(Rooms.H * 1.3) -- (steam rises ~60 rows before it is gone)
    local room = tallRoom("steam chimney", rng:random(24, 30), h)
    local w = room.w
    local e = h - rng:random(6, 9)                 -- entry floor, low
    local x = rng:random(OPEN + 8, OPEN + 12)      -- exit floor, high
    room.entry, room.exit = { y = e }, { y = x }
    local ledge = w - rng:random(9, 12)            -- the exit ledge (solid down to the floor)
    local ceil = math.max(3, x - OPEN - rng:random(2, 4)) -- (the chimney's top: by the exit)
    carveProfile(room, function(cx) return cx >= ledge and x or e end, function() return ceil end)
    -- the flue: 4 cells wide along the ledge, its wall from 3 rows over the
    -- floor (the way in) up to 4 rows under the top (the way out)
    local f0, f1 = ledge - 4, ledge - 1
    fillRect(room, f0 - 1, ceil + 5, f0 - 1, e - 4, T.STONE, true)
    for cx = f0, f1 do
        for y = ceil + 1, e - 1 do room.keep[y * w + cx + 1] = true end
    end
    local vx = f0 + 1
    room.vents = { { x = vx, y = e, kind = "steam" } }
    -- shelves up the stairwell, evenly, at most 8 rows apart (the top of the
    -- flue wall is the last step to the exit ledge), on its walls in turn
    local steps = math.ceil((e - (ceil + 5)) / 8)
    local left = rng:random() < 0.5
    for k = 1, steps - 1 do
        local y = math.floor(e - k * (e - (ceil + 5)) / steps + 0.5)
        local sw = rng:random(4, 5)
        local x0 = left and 3 or (f0 - 1 - sw)
        fillRect(room, x0, y, x0 + sw - 1, y + 1, T.STONE, true)
        left = not left
    end
    -- now and then a treasure chest (an upgrade for the run) on a shelf on
    -- top of the flue wall, up under the roof: ride the steam, or a long climb
    if rng:random() < 0.5 then
        fillRect(room, f0 - 4, ceil + 5, f0 - 1, ceil + 5, T.STONE, true)
        room.chests[#room.chests + 1] = { x = f0 - 3, y = ceil + 4, content = "upgrade" }
    end
    room.chimney = { vent = vx, floor = e, ceil = ceil, ledge = ledge, flue = { x0 = f0, x1 = f1 } }
    return room
end

-- A long flooded gallery for the late levels: the water stands almost to
-- the roof, a few rows of air over it, and here and there the roof comes
-- down into the water in a curtain of rock - the way on is under it. A
-- ball that sinks (basic: slowly; metal: well) dips under, one that floats
-- (wood, pumice) skims the surface and is stopped by a curtain - unless a
-- blast takes it out. No room to lob: every shot is a low one. Gold lies
-- on the bottom between curtains.
function Rooms.floodedGallery(rng)
    local room = newRoom("flooded gallery", rng:random(66, 80))
    local w = room.w
    local e = rng:random(r(22), r(26))
    room.entry, room.exit = { y = e }, { y = e }
    -- (big: room to fly in over the water and to dive)
    local depth = math.min(rng:random(8, 12), room.h - 3 - e) -- water under the openings' floor
    local bottom = e + depth                -- the gallery's floor (its highest: dips go deeper)
    local surf = e - 2                      -- the water's surface (2 rows into the openings)
    local roof = math.max(3, surf - rng:random(9, 12)) -- the roof over the water (bumps hang a row lower)
    local g = room.grid
    -- (organic: the roof and the bottom wander along noise)
    local seed = rng:random() * 100
    local function roofAt(x) return roof + math.floor(love.math.noise(seed, x * 0.21) * 1.99) end
    local function bottomAt(x) return bottom end -- (a level bottom: a ball rolling along it under the curtains mustn't catch on a step)
    -- the gallery: from the entry to the exit, banks at both ends
    local a, b = 6, w - 7
    for x = 3, w - 4 do
        local fl = (x < a or x > b) and e or bottomAt(x)
        for y = ((x < a or x > b) and roof or roofAt(x)) + 1, fl - 1 do g:set(x, y, T.EMPTY) end
    end
    for _, x0 in ipairs({ 0, w - 3 }) do
        for x = x0, x0 + 2 do
            for y = e - OPEN, e - 1 do g:set(x, y, T.EMPTY) end
        end
    end
    -- (the openings are OPEN tall, the gallery's roof lower: carve a mouth up
    -- to the roof line at each end so the walls meet)
    room.entry.open, room.exit.open = OPEN, OPEN
    for _, x0 in ipairs({ 3, w - 6 }) do
        for x = x0, x0 + 2 do
            for y = e - OPEN, e - 1 do g:set(x, y, T.EMPTY) end
        end
    end
    -- water from the gallery's floor up to the surface
    for x = a, b do
        for y = surf, bottomAt(x) - 1 do
            if g:get(x, y) == T.EMPTY then g:set(x, y, T.WATER); room.keep[y * w + x + 1] = true end
        end
    end
    for x = a - 1, b + 1, b - a + 2 do -- (stone banks: the water stays in)
        for y = surf, bottom + 1 do g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true end
    end
    for x = a, b do
        local fl = bottomAt(x)
        for y = fl, bottom + 1 do g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true end
    end
    -- curtains: rock from the roof into the water, each its own - wide or a
    -- thin tooth, barely dipping in or reaching deep (3 rows of water under
    -- it at least, to dive through), tapering, its edges uneven, spaced
    -- unevenly
    local n = rng:random(2, 4)
    local cx = {}
    local slots = {}
    for k = 1, n do
        -- (clear of the banks: room to roll up to the first and away from the last)
        slots[k] = math.max(a + 8, math.min(b - 8, a + 8 + math.floor((b - a - 16) * (k - 0.5) / n) + rng:random(-3, 3)))
    end
    for _, x in ipairs(slots) do
        cx[#cx + 1] = x
        local tip = rng:random(surf + 1, bottom - 4) -- (its lowest row: 3 rows of water under it at least)
        local cw = rng:random(1, 4)
        local top = roofAt(x) + 1
        for y = top, tip do
            local k = (y - top) / math.max(1, tip - top) -- 0 at the roof .. 1 at the tip
            local width = math.max(1, cw - math.floor(k * (cw - 1) + rng:random(0, 1) * 0.6 + 0.2))
            local shift = (cw > 2 and rng:random() < 0.25) and 1 or 0
            for i = 0, width - 1 do
                local xx = x + shift + i
                if g:get(xx, y) ~= T.STONE then g:set(xx, y, T.STONE); room.keep[y * w + xx + 1] = true end
            end
        end
        -- (its spine: the curtain's own column, roof to tip, has no gaps)
        for y = top, tip do g:set(x, y, T.STONE); room.keep[y * w + x + 1] = true end
    end
    -- gold on the bottom between the curtains
    local xs = { a + 2 }
    for _, x in ipairs(cx) do xs[#xs + 1] = x + 4 end
    for _, x in ipairs(xs) do
        for k = 0, 2 do
            if g:get(x + k, bottom - 1) == T.WATER then g:set(x + k, bottom - 1, T.NUGGET) end
        end
    end
    -- (the low air over the water stays clear: no stalactites grown into it)
    for x = 3, w - 4 do
        for y = roof + 1, surf - 1 do
            if g:get(x, y) == T.EMPTY then room.keep[y * w + x + 1] = true end
        end
    end
    room.gallery = { surf = surf, bottom = bottom, roof = roof, curtains = cx, a = a, b = b }
    return room
end

-- A flooded chamber (late levels): a deep pit between two high ledges, a
-- curtain of rock hanging from the roof into it, and the way on is under
-- the curtain and up the far side (shelves).
-- * water: the pit stands full above the curtain's foot - dive under it (a
--   sinking ball rolls along the bottom, a floating one needs a push down:
--   heavy, a hard shot; the water coating swims up again)
-- * lava (the fire caves and the glassworks, from level 8): two rows of
--   lava on the bottom and stepping stones over it with gaps - roll across
--   fast enough not to drop in; plenty of air above
Rooms.theme = nil -- (the level's biome: levelgen/course.lua sets it)
function Rooms.setTheme(t) Rooms.theme = t end
function Rooms.floodedChamber(rng)
    local h = math.floor(Rooms.H * 1.4)
    local room = tallRoom("flooded chamber", rng:random(40, 48), h)
    local w = room.w
    local e = rng:random(r(15), r(19))         -- both ledges' floor
    room.entry, room.exit = { y = e }, { y = e }
    local P = h - 6                             -- the pit's floor
    local a, b = 9, w - 10                      -- the pit, between the ledges
    carveProfile(room, function(cx) return (cx < a or cx > b) and e or P end, function() return 3 end)
    -- the curtain: rock from the roof down to 6 rows over the pit's floor
    local cw = rng:random(4, 6)
    local c0 = math.floor((a + b - cw) / 2) + rng:random(-2, 2)
    fillRect(room, c0, 4, c0 + cw - 1, P - 7, T.STONE, true)
    -- shelves up the far side (the near side is a drop), at most 8 rows apart
    local steps = math.ceil((P - e) / 8)
    local right = true
    for k = 1, steps - 1 do
        local y = math.floor(P - k * (P - e) / steps + 0.5)
        local sw = rng:random(4, 5)
        local x0 = right and (b - sw + 1) or (c0 + cw)
        fillRect(room, x0, y, x0 + sw - 1, y + 1, T.STONE, true)
        right = not right
    end
    local lava = Rooms.theme == "volcanic" or Rooms.theme == "glass"
    local top
    if lava then
        -- two rows of lava, stepping stones a row above it with gaps of 2
        top = P - 2
        for x = a, b do
            for y = P - 2, P - 1 do room.grid:set(x, y, T.LAVA) end
            local gap = (x - a) % 7 >= 5 and x > a + 2 and x < b - 2
            room.grid:set(x, P - 3, gap and T.EMPTY or T.STONE)
        end
    else
        -- water up to 3 rows over the curtain's foot (the passage is under water)
        top = P - 9
        for x = a, b do
            for y = top, P - 1 do
                if room.grid:get(x, y) == T.EMPTY then room.grid:set(x, y, T.WATER) end
            end
        end
    end
    -- (rock it can't eat round the pit, and no decor in it)
    for y = 4, P do
        for x = a - 1, b + 1 do room.keep[y * w + x + 1] = true end
    end
    room.chamber = { pit = P, ledge = e, curtain = { x0 = c0, x1 = c0 + cw - 1 }, a = a, b = b, top = top, lava = lava }
    return room
end

---------------------------------------------------------------------------
-- Turns: a shaft that takes the course down to the next row
---------------------------------------------------------------------------

-- Shafts come straight-cut or ORGANIC (Rooms.ORGANIC of the time): walls
-- dented along noise, the ledges lumps of rock - thick at the wall, tapering
-- off, uneven - some with earth on top (grass grows there)
Rooms.ORGANIC = 0.6

-- Dent a shaft's walls (rows y0..y1, air between columns 3 and w-4) in by
-- 0-2 cells along smooth noise; the left wall stays straight by the openings
local function dentWalls(room, rng, y0, y1)
    local w, g = room.w, room.grid
    local seed = rng:random() * 100
    local function nearOpening(y)
        for _, o in ipairs({ room.entry, room.exit }) do
            if o and y >= o.y - OPEN - 1 and y <= o.y + 1 then return true end
        end
    end
    for y = y0, y1 do
        local l = math.floor(love.math.noise(seed, y * 0.13) * 2.6)
        local rr = math.floor(love.math.noise(seed + 7, y * 0.13) * 2.6)
        if not nearOpening(y) then
            for x = 3, 2 + l do g:set(x, y, T.STONE) end
        end
        for x = w - 3 - rr, w - 4 do g:set(x, y, T.STONE) end
    end
end

-- A ledge on a shaft's wall at row y (side 1: the right wall, -1: the left),
-- len cells out from the wall. Organic: a lump, thick at the wall and
-- tapering, its edge uneven, earth on top now and then
local function shaftLedge(room, rng, side, y, len, organic, thick)
    local w, g = room.w, room.grid
    -- the wall at this row (dented walls: the first air from that side)
    local wall = side == 1 and (w - 4) or 3
    for _ = 1, 4 do
        if g:get(wall, y) == T.EMPTY then break end
        wall = wall - side
    end
    if g:get(wall, y) ~= T.EMPTY then return end
    local function put(x, y2, t)
        if g:get(x, y2) == T.EMPTY then g:set(x, y2, t); room.keep[y2 * w + x + 1] = true end
    end
    -- (never closer than 5 cells to the other wall, over every row it takes)
    for dy = -1, (thick or 1) + 2 do
        local air = 0
        while g:get(wall - side * air, y + dy) == T.EMPTY do air = air + 1 end
        if g:get(wall, y + dy) == T.EMPTY then len = math.min(len, air - 5) end
    end
    if len < 1 then return end
    if not organic then
        for k = 0, len - 1 do for dy = 0, (thick or 1) - 1 do put(wall - side * k, y + dy, T.STONE) end end
        return
    end
    local earth = rng:random() < 0.5
    local rows = (thick or 1) + rng:random(1, 2)
    for dy = 0, rows - 1 do
        local reach = len - math.floor(dy * len / rows + rng:random(0, 1)) -- (tapering under)
        if dy == 0 then reach = len + rng:random(-1, 1) end
        for k = 0, math.max(1, reach) - 1 do
            put(wall - side * k, y + dy, (dy == 0 and earth) and T.DIRT or T.STONE)
        end
    end
    -- a pebble of rock over the wall end now and then (uneven top)
    if rng:random() < 0.4 then put(wall, y - 1, T.STONE) end
end

-- Entry high on the left, exit `depth` rows lower, also on the left: the
-- course comes in, drops down the shaft and goes back the way it came, one
-- row lower. Ledges on the walls break the fall.
function Rooms.shaft(rng, depth)
    depth = math.max(OPEN + 4, depth)
    local w = rng:random(14, 18)
    local top = OPEN + 4
    local room = newRoom("shaft", w, top + depth + 6)
    room.entry = { y = top, side = "left", open = OPEN }
    room.exit = { y = top + depth, side = "left", open = OPEN }
    local g = room.grid
    -- the shaft itself
    for y = 3, room.exit.y - 1 do
        for x = 3, w - 4 do g:set(x, y, T.EMPTY) end
    end
    -- both openings (columns 0..2)
    for _, o in ipairs({ room.entry, room.exit }) do
        for y = o.y - OPEN, o.y - 1 do
            for x = 0, 2 do g:set(x, y, T.EMPTY) end
        end
    end
    local organic = rng:random() < Rooms.ORGANIC
    room.variant = organic and "organic" or "cut"
    if organic then dentWalls(room, rng, 3, room.exit.y - 1) end
    -- floor under the entry opening reaches into the shaft a little
    for x = 3, 5 do g:set(x, room.entry.y, T.STONE); room.keep[room.entry.y * w + x + 1] = true end
    -- small ledges, alternating sides (organic: uneven lumps, spaced unevenly)
    local y, side = room.entry.y + rng:random(6, 9), 1
    while y < room.exit.y - OPEN - 2 do
        shaftLedge(room, rng, side, y, rng:random(3, 5), organic)
        y, side = y + (organic and rng:random(6, 12) or rng:random(7, 10)), -side
    end
    return room
end

-- The way UP to the next row (a level that climbs): a shaft with its entry
-- low on the left and its exit `rise` rows higher, also on the left. Wide
-- shelves on the walls in turn, at most 11 rows apart: a lob onto each.
function Rooms.climbShaft(rng, rise)
    rise = math.max(OPEN + 4, rise)
    local w = rng:random(16, 20)
    local top = OPEN + 4
    local room = newRoom("climb shaft", w, top + rise + 6)
    room.exit = { y = top, side = "left", open = OPEN }
    room.entry = { y = top + rise, side = "left", open = OPEN }
    local g = room.grid
    for y = 3, room.entry.y - 1 do
        for x = 3, w - 4 do g:set(x, y, T.EMPTY) end
    end
    for _, o in ipairs({ room.entry, room.exit }) do
        for y = o.y - OPEN, o.y - 1 do
            for x = 0, 2 do g:set(x, y, T.EMPTY) end
        end
    end
    local organic = rng:random() < Rooms.ORGANIC
    room.variant = organic and "organic" or "cut"
    if organic then dentWalls(room, rng, 3, room.entry.y - 1) end
    -- the exit's floor reaches into the shaft: the last shelf
    for x = 3, 6 do g:set(x, room.exit.y, T.STONE); room.keep[room.exit.y * w + x + 1] = true end
    -- shelves, evenly from the bottom to the exit's floor, the last one
    -- across from the exit (the step onto the exit floor is from there)
    local steps = math.ceil(rise / 11)
    local side = (steps % 2 == 0) and -1 or 1
    for k = 1, steps - 1 do
        local y = math.floor(room.entry.y - k * rise / steps + 0.5)
        shaftLedge(room, rng, side, y, rng:random(5, 7), organic, 2)
        side = -side
    end
    return room
end

-- Other ways down to the next row (same contract as the shaft: entry high
-- on the left, exit `depth` rows lower on the left)

-- A tall shaft ending in a lake: the ball falls in with a splash and climbs
-- out over the lip to the exit
function Rooms.lakeShaft(rng, depth)
    depth = math.max(OPEN + 4, depth)
    local w = rng:random(18, 24)
    local top = OPEN + 4
    local room = newRoom("lake shaft", w, top + depth + 10)
    room.entry = { y = top, side = "left", open = OPEN }
    room.exit = { y = top + depth, side = "left", open = OPEN }
    local g = room.grid
    for y = 3, room.exit.y - 1 do
        for x = 3, w - 4 do g:set(x, y, T.EMPTY) end
    end
    for _, o in ipairs({ room.entry, room.exit }) do
        for y = o.y - OPEN, o.y - 1 do
            for x = 0, 2 do g:set(x, y, T.EMPTY) end
        end
    end
    for x = 3, 5 do g:set(x, room.entry.y, T.STONE); room.keep[room.entry.y * w + x + 1] = true end
    -- the lake: flush with the exit floor, 4-6 deep, stone at the bottom
    local d = rng:random(4, 6)
    basin(room, rng, 6, w - 4, room.exit.y, d, T.WATER, { lining = T.STONE, keep = true })
    -- one ledge on the far wall halfway down
    local ly = room.entry.y + math.floor(depth / 2)
    fillRect(room, w - 4 - rng:random(2, 3), ly, w - 4, ly, T.STONE, true)
    return room
end

-- A slide: a sloping tunnel down and away, a turn, and down back to the exit
function Rooms.slide(rng, depth)
    depth = math.max(OPEN + 6, depth)
    local w = rng:random(28, 34)
    local top = OPEN + 4
    local room = newRoom("slide", w, top + depth + 6)
    room.entry = { y = top, side = "left", open = OPEN }
    room.exit = { y = top + depth, side = "left", open = OPEN }
    local g = room.grid
    local x1 = w - 6
    local mid = top + math.floor(depth / 2)
    local function carveCol(x, floor)
        for y = floor - OPEN, floor - 1 do if y >= 2 then g:set(x, y, T.EMPTY) end end
    end
    for x = 0, x1 do
        local t = math.max(0, x - 3) / (x1 - 3) -- (flat by the openings)
        carveCol(x, math.floor(top + (mid - top) * t + 0.5))           -- down and away
        carveCol(x, math.floor(room.exit.y - (room.exit.y - mid) * t + 0.5)) -- and back
    end
    -- the turn
    for x = x1 - 6, x1 + 2 do
        for y = mid - OPEN - 2, mid + 2 do g:set(x, y, T.EMPTY) end
    end
    -- the tunnel is narrow: decor must not grow rock into it
    for i = 1, w * room.h do
        if g.cells[i] == T.EMPTY then room.keep[i] = true end
    end
    return room
end

-- A big cave to fall through: earth ledges break the fall, sometimes a pool
-- at the bottom
function Rooms.dropCave(rng, depth)
    depth = math.max(OPEN + 4, depth)
    local w = rng:random(30, 38)
    local top = OPEN + 4
    local room = newRoom("drop cave", w, top + depth + 10)
    room.entry = { y = top, side = "left", open = OPEN }
    room.exit = { y = top + depth, side = "left", open = OPEN }
    local g = room.grid
    local wob = bumps(rng, 2)
    for y = 3, room.exit.y - 1 do
        local edge = 3 + math.max(0, wob(y))
        for x = (y > room.entry.y and y < room.exit.y - OPEN) and edge or 3, w - 4 - math.max(0, -wob(y + 7)) do
            g:set(x, y, T.EMPTY)
        end
    end
    for _, o in ipairs({ room.entry, room.exit }) do
        for y = o.y - OPEN, o.y - 1 do
            for x = 0, 5 do g:set(x, y, T.EMPTY) end
        end
    end
    for x = 3, 7 do g:set(x, room.entry.y, T.STONE); room.keep[room.entry.y * w + x + 1] = true end
    -- ledges, alternating sides, not over the exit
    local y, side = room.entry.y + rng:random(5, 8), 1
    while y < room.exit.y - OPEN - 1 do
        local lw = rng:random(5, 8)
        local x0 = side == 1 and (w - 4 - lw) or math.floor(w / 2) - rng:random(0, 4)
        for dx = 0, lw - 1 do g:set(x0 + dx, y, T.DIRT); if dx > 0 and dx < lw - 1 then g:set(x0 + dx, y + 1, T.DIRT) end end
        if rng:random() < 0.5 then room.coins[#room.coins + 1] = { x = x0 + math.floor(lw / 2), y = y - 3 } end
        y, side = y + rng:random(6, 9), -side
    end
    if rng:random() < 0.5 then
        basin(room, rng, 9, w - 5, room.exit.y, 4, T.WATER, { lining = T.STONE, keep = true })
    end
    return room
end

Rooms.TRANSITIONS = {
    { name = "shaft", build = function(rng, d) return Rooms.shaft(rng, d) end, weight = 2 },
    { name = "lake shaft", build = Rooms.lakeShaft, weight = 2 },
    { name = "slide", build = Rooms.slide, weight = 2 },
    { name = "drop cave", build = Rooms.dropCave, weight = 2 },
}

-- A way down `depth` rows: a transition not used yet in this hole if there
-- is one (used: set of names)
function Rooms.transition(rng, depth, used)
    local bias = {}
    for name in pairs(used or {}) do bias[name] = 0.15 end
    local def = Rooms.pick(rng, Rooms.TRANSITIONS, bias)
    if used then used[def.name] = true end
    local room = def.build(rng, depth)
    -- the way down must stay open: decor must not grow rock into it
    for i = 1, room.w * room.h do
        if room.grid.cells[i] == T.EMPTY then room.keep[i] = true end
    end
    return room
end

-- Another portal in a room on the way (a level has more than one: the
-- green's at the end and this one, levelgen/course.lua p.portals): up in
-- the open air of the room, well off the floor and the walls - a third of
-- the time in a glass bowl open on top. Returns it ({x, y}) or nil when the
-- room has no such air. room.holes lists them.
Rooms.PORTAL_CLEAR = 7 -- cells of air at least, all round an extra portal
function Rooms.addPortal(room, rng)
    local g, w, h = room.grid, room.w, room.h
    -- how far each air cell is from rock (any solid or liquid; in cells,
    -- 8-way): the portal goes where there is the most air round it - its
    -- vortex is ~8 cells across, it must float clear of walls and ceiling
    local clear = {}
    local INF = 999
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            clear[y * w + x + 1] = (g:get(x, y) == T.EMPTY) and INF or 0
        end
    end
    local function relax(x, y, nx, ny)
        local n = g:get(nx, ny) and clear[ny * w + nx + 1] or 0
        local i = y * w + x + 1
        if n + 1 < clear[i] then clear[i] = n + 1 end
    end
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            if clear[y * w + x + 1] > 0 then
                relax(x, y, x - 1, y); relax(x, y, x, y - 1); relax(x, y, x - 1, y - 1); relax(x, y, x + 1, y - 1)
            end
        end
    end
    for y = h - 1, 0, -1 do
        for x = w - 1, 0, -1 do
            if clear[y * w + x + 1] > 0 then
                relax(x, y, x + 1, y); relax(x, y, x, y + 1); relax(x, y, x + 1, y + 1); relax(x, y, x - 1, y + 1)
            end
        end
    end
    local best = 0
    for y = 4, h - 5 do
        for x = 8, w - 9 do best = math.max(best, clear[y * w + x + 1]) end
    end
    if best < Rooms.PORTAL_CLEAR then return nil end
    -- (the clearest spots, then up high rather than low among them)
    local spots = {}
    for y = 4, h - 5 do
        for x = 8, w - 9 do
            if clear[y * w + x + 1] >= math.max(Rooms.PORTAL_CLEAR, best - 1) then spots[#spots + 1] = { x = x, y = y } end
        end
    end
    table.sort(spots, function(a, b) return a.y < b.y end)
    local spot = spots[rng:random(1, math.max(1, math.ceil(#spots / 2)))]
    local hx, hy = spot.x, spot.y
    for dy = -2, 2 do
        for dx = -2, 2 do
            if math.abs(dx) + math.abs(dy) <= 2 then
                g:set(hx + dx, hy + dy, T.WIN_HOLE)
                room.keep[(hy + dy) * w + hx + dx + 1] = true
            end
        end
    end
    if rng:random() < 0.33 then
        for dy = -3, 3 do
            for dx = -3, 3 do
                if math.abs(dx) + math.abs(dy) == 3 and dy > -2 then
                    g:set(hx + dx, hy + dy, T.GLASS)
                    room.keep[(hy + dy) * w + hx + dx + 1] = true
                end
            end
        end
    end
    -- keep the air around it clear (decor must not grow rock into it)
    for y = hy - Rooms.PORTAL_CLEAR, hy + Rooms.PORTAL_CLEAR do
        for x = hx - Rooms.PORTAL_CLEAR, hx + Rooms.PORTAL_CLEAR do
            if g:get(x, y) == T.EMPTY then room.keep[y * w + x + 1] = true end
        end
    end
    room.holes = room.holes or {}
    room.holes[#room.holes + 1] = { x = hx, y = hy }
    return room.holes[#room.holes]
end

-- Stretch a room up and down: row y0 copied k more times, so the chamber
-- grows taller where it crosses it (its walls, pillars and openings grow
-- with it, what hangs from the ceiling stays on it). Morphs a template
-- instead of building a new one: a corridor becomes a hall. The copies sway
-- a cell or two sideways (walls don't run dead straight). Rows that are
-- quiet only: the same as the row under them, no liquid, sand or gas, no
-- gate - the widest air one. Returns the row, nil if none would do.
Rooms.STRETCH_SKIP = { "trap", "dome", "lid", "tides", "rubble", "sink", "crust", "drippers", "furnace", "avalanche", "glassBridge" } -- (cell lists not moved)
local STRETCH_OK = { [T.EMPTY] = true, [T.STONE] = true, [T.DIRT] = true, [T.TURF] = true,
    [T.ICE] = true, [T.GLASS] = true, [T.SALT] = true, [T.BEAM] = true, [T.GOLD] = true }
function Rooms.stretch(room, rng, k)
    for _, key in ipairs(Rooms.STRETCH_SKIP) do if room[key] then return nil end end
    local g, w, h = room.grid, room.w, room.h
    local gateRow = {}
    if room.gate then
        for _, i in ipairs(room.gate.cells) do gateRow[math.floor((i - 1) / w)] = true end
    end
    local best, bestAir
    for y = 2, h - 6 do
        local ok, air = not gateRow[y] and not gateRow[y + 1], 0
        for x = 0, w - 1 do
            if not ok then break end
            local t = g.cells[y * w + x + 1]
            if t ~= g.cells[(y + 1) * w + x + 1] or not STRETCH_OK[t] then ok = false end
            if t == T.EMPTY then air = air + 1 end
        end
        if ok and air >= w * 0.4 and (not bestAir or air > bestAir) then best, bestAir = y, air end
    end
    if not best then return nil end
    local y0 = best
    -- the new grid: rows up to y0, k sways of row y0, the rest
    local ng = Grid.new(w, h + k, T.STONE)
    local src = {}
    for x = 0, w - 1 do src[x] = g.cells[y0 * w + x + 1] end
    local function at(x, off)
        if x <= 3 or x >= w - 4 then return src[x] end
        return src[math.max(0, math.min(w - 1, x + off))]
    end
    local phase, amp = rng:random() * 6.28, rng:random(1, 2)
    local prevOff = 0
    for y = 0, h + k - 1 do
        for x = 0, w - 1 do
            local t
            if y <= y0 then t = g.cells[y * w + x + 1]
            elseif y > y0 + k then t = g.cells[(y - k) * w + x + 1]
            end
            if t then ng.cells[y * w + x + 1] = t end
        end
        if y > y0 and y <= y0 + k then
            local j = y - y0
            -- (back to straight at both ends of the band)
            local off = math.floor(amp * math.sin(phase + j * 0.5) * math.sin(math.pi * j / (k + 1)) + 0.5)
            for x = 0, w - 1 do
                local a, b = at(x, off), at(x, prevOff)
                -- (a step sideways keeps rock touching rock: solid if either is)
                ng.cells[y * w + x + 1] = (a == T.EMPTY and b ~= T.EMPTY) and b or a
            end
            prevOff = off
        end
    end
    local function moveIndex(i)
        local y = math.floor((i - 1) / w)
        return y > y0 and i + k * w or i
    end
    local keep = {}
    for i in pairs(room.keep) do
        keep[moveIndex(i)] = true
        local y = math.floor((i - 1) / w)
        if y == y0 then for j = 1, k do keep[i + j * w] = true end end
    end
    if room.gate then
        for n, i in ipairs(room.gate.cells) do room.gate.cells[n] = moveIndex(i) end
    end
    local function moveY(o) if o and o.y and o.y > y0 then o.y = o.y + k end end
    -- (an opening the row crosses grows too)
    for _, o in ipairs({ room.entry or false, room.exit or false }) do
        if o and o.open and y0 > o.y - o.open - 1 and y0 < o.y then o.open = o.open + k end
    end
    moveY(room.entry); moveY(room.exit); moveY(room.tee); moveY(room.hole)
    for _, list in ipairs({ room.boulders, room.barrels, room.chests, room.coins, room.vents or {}, room.holes or {}, room.carts or {} }) do
        for _, o in ipairs(list) do moveY(o) end
    end
    room.grid, room.keep, room.h = ng, keep, h + k
    room.stretched = k
    return y0
end

-- Flip a room left-right (for a course that runs right to left)
function Rooms.mirror(room)
    local w, h = room.w, room.h
    local g = Grid.new(w, h)
    local keep = {}
    local function flip(i)
        local x, y = (i - 1) % w, math.floor((i - 1) / w)
        return y * w + (w - 1 - x) + 1
    end
    for i = 1, w * h do g.cells[flip(i)] = room.grid.cells[i] end
    for i in pairs(room.keep) do keep[flip(i)] = true end
    room.grid, room.keep = g, keep
    if room.gate then
        local cells = {}
        for k, i in ipairs(room.gate.cells) do cells[k] = flip(i) end
        room.gate.cells = cells
    end
    if room.trap then -- (the cells that spring it, the pit it fills)
        for _, key in ipairs({ "neck", "bottom" }) do
            if room.trap[key] then
                local cells = {}
                for k, i in ipairs(room.trap[key]) do cells[k] = flip(i) end
                room.trap[key] = cells
            end
        end
        local pit = room.trap.pit
        if pit then pit.x0, pit.x1 = w - 1 - pit.x1, w - 1 - pit.x0 end
    end
    -- (the cells and spans the tests read)
    for _, key in ipairs({ "lid" }) do
        if room[key] then
            local cells = {}
            for k, i in ipairs(room[key]) do cells[k] = flip(i) end
            room[key] = cells
        end
    end
    if room.dome then
        local d = room.dome
        local cells = {}
        for k, i in ipairs(d.crust) do cells[k] = flip(i) end
        d.crust = cells
        d.x0, d.x1 = w - 1 - d.x1, w - 1 - d.x0
        d.pocket.x0, d.pocket.x1 = w - 1 - d.pocket.x1, w - 1 - d.pocket.x0
    end
    for _, t in ipairs(room.tides or {}) do t.x0, t.x1 = w - 1 - t.x1, w - 1 - t.x0 end
    if room.crust then room.crust.x0, room.crust.x1 = w - 1 - room.crust.x1, w - 1 - room.crust.x0 end
    for _, d in ipairs(room.drippers or {}) do d.x = w - 1 - d.x end
    if room.glassBridge then room.glassBridge.x0, room.glassBridge.x1 = w - 1 - room.glassBridge.x1, w - 1 - room.glassBridge.x0 end
    for _, c in ipairs(room.carts or {}) do c.x = w - 1 - c.x end
    if room.avalanche then
        local av = room.avalanche
        av.x0, av.x1 = w - 1 - av.x1, w - 1 - av.x0
        av.snow.x0, av.snow.x1 = w - 1 - av.snow.x1, w - 1 - av.snow.x0
        av.dir = -av.dir
    end
    if room.sink then
        local sk = room.sink
        sk.x0, sk.x1 = w - 1 - sk.x1, w - 1 - sk.x0
        for k, i in ipairs(sk.plug) do sk.plug[k] = flip(i) end
    end
    for _, key in ipairs({ "shelf", "barricade" }) do
        local sp = room[key]
        if sp then sp.x0, sp.x1 = w - 1 - sp.x1, w - 1 - sp.x0 end
    end
    if room.chamber then
        local c = room.chamber
        c.a, c.b = w - 1 - c.b, w - 1 - c.a
        c.curtain.x0, c.curtain.x1 = w - 1 - c.curtain.x1, w - 1 - c.curtain.x0
    end
    if room.gallery then
        local gl = room.gallery
        gl.a, gl.b = w - 1 - gl.b, w - 1 - gl.a
        for k, x in ipairs(gl.curtains) do gl.curtains[k] = w - 1 - x end
    end
    if room.river then
        local rv = room.river
        rv.x0, rv.x1 = w - 1 - rv.x1, w - 1 - rv.x0
        rv.islet.x0, rv.islet.x1 = w - 1 - rv.islet.x1, w - 1 - rv.islet.x0
    end
    if room.chimney then
        local ch = room.chimney
        ch.vent, ch.ledge = w - 1 - ch.vent, w - 1 - ch.ledge
        ch.flue.x0, ch.flue.x1 = w - 1 - ch.flue.x1, w - 1 - ch.flue.x0
    end
    for _, list in ipairs({ room.boulders, room.barrels, room.chests, room.coins, room.vents or {} }) do
        for _, o in ipairs(list) do o.x = w - 1 - o.x end
    end
    for _, o in ipairs(room.rubble or {}) do o.x = w - o.x end -- (centres, not cells)
    if room.tee then room.tee.x = w - 1 - room.tee.x end
    if room.hole then room.hole.x = w - 1 - room.hole.x end
    for _, h in ipairs(room.holes or {}) do h.x = w - 1 - h.x end
    local function other(side) return side == "left" and "right" or "left" end
    if room.entry then room.entry.side = other(room.entry.side or "left") end
    if room.exit then room.exit.side = other(room.exit.side or "right") end
    room.mirrored = not room.mirrored
    return room
end

-- A floor spot near column x: the air cell right above the floor, or nil
function Rooms.floorSpot(room, x)
    local g = room.grid
    for y = room.h - 2, 1, -1 do
        if g:get(x, y) == T.EMPTY and g:isSolid(x, y + 1) and g:get(x, y - 1) == T.EMPTY
           and g:get(x, y - 2) == T.EMPTY and g:get(x, y - 3) == T.EMPTY then
            return { x = x, y = y }
        end
    end
end

---------------------------------------------------------------------------
-- Catalog
---------------------------------------------------------------------------

-- Middle rooms the course picks from (weight = how often)
Rooms.PLAIN = {
    { name = "corridor", build = Rooms.corridor, weight = 3 },
    { name = "drop", build = Rooms.drop, weight = 2 },
    { name = "climb", build = Rooms.climb, weight = 2 },
    { name = "bunker", build = Rooms.bunker, weight = 2 },
    { name = "pond", build = Rooms.pond, weight = 2 },
    { name = "lava pit", build = Rooms.lavaPit, weight = 2 },
    { name = "boulder slope", build = Rooms.boulderSlope, weight = 1 },
    { name = "dam", build = Rooms.dam, weight = 2 },
    { name = "sand hopper", build = Rooms.sandHopper, weight = 1 },
    { name = "vault", build = Rooms.vault, weight = 1 },
    { name = "cavern", build = Rooms.cavern, weight = 3 },
    { name = "lake", build = Rooms.lake, weight = 3 },
    { name = "siphon", build = Rooms.siphon, weight = 1.5 },
    { name = "chasm", build = Rooms.chasm, weight = 2 },
    { name = "fork", build = Rooms.fork, weight = 2 },
    { name = "ice bridge", build = Rooms.iceBridge, weight = 1.5 },
    { name = "glass hopper", build = Rooms.glassHopper, weight = 1 },
    { name = "frozen dam", build = Rooms.frozenDam, weight = 1 },
    { name = "lava river", build = Rooms.lavaRiver, weight = 1.5 },
    { name = "gas dome", build = Rooms.gasDome, weight = 1 },
    { name = "glass floor", build = Rooms.glassFloor, weight = 1 },
    { name = "timber loft", build = Rooms.timberLoft, weight = 1.2 },
    -- (only = the biomes a room belongs to: snow outside the ice caves would
    -- be out of place; levels without a biome take every room)
    { name = "snow slope", build = Rooms.snowSlope, weight = 1.5, only = { ice = true } },
    { name = "steam chimney", build = Rooms.steamChimney, weight = 1.2, only = { volcanic = true, glass = true, bog = true } },
    -- (minStage = from this level of a run on: a hard room)
    { name = "flooded gallery", build = Rooms.floodedGallery, weight = 1.5, minStage = 5 },
    { name = "sinkhole", build = Rooms.sinkhole, weight = 2.5, only = { desert = true } },
    { name = "hourglass", build = Rooms.hourglass, weight = 2.5, only = { desert = true } },
    { name = "lava crust", build = Rooms.lavaCrust, weight = 3, only = { volcanic = true } },
    { name = "mire", build = Rooms.mire, weight = 3, only = { bog = true } },
    { name = "furnace window", build = Rooms.furnaceWindow, weight = 3, only = { glass = true } },
    { name = "salt bridge", build = Rooms.saltBridge, weight = 3, only = { salt = true } },
    { name = "glass bridge", build = Rooms.glassBridge, weight = 4, only = { glass = true } },
    -- (lava only from level 8: in the hot biomes it rises with lava)
    { name = "flooded chamber", build = Rooms.floodedChamber, weight = 1.5, minStage = 4, minStageHot = 8 },
}
-- The first middle room of an easy hole: something to play with, not a plain
-- tunnel (Run's first hole)
Rooms.FEATURES = {
    { name = "pond", build = Rooms.pond, weight = 2 },
    { name = "bunker", build = Rooms.bunker, weight = 1 },
    { name = "lava pit", build = Rooms.lavaPit, weight = 1 },
    { name = "boulder slope", build = Rooms.boulderSlope, weight = 2 },
    { name = "rock wall", build = Rooms.rockWall, weight = 2 },
    { name = "dam", build = Rooms.dam, weight = 2 },
    { name = "sand hopper", build = Rooms.sandHopper, weight = 1 },
    { name = "barrel chain", build = Rooms.barrelChain, weight = 1 },
    { name = "cavern", build = Rooms.cavern, weight = 2 },
    { name = "lake", build = Rooms.lake, weight = 2 },
    { name = "ice bridge", build = Rooms.iceBridge, weight = 1.5 },
    { name = "glass hopper", build = Rooms.glassHopper, weight = 1 },
}
Rooms.GATES = {
    { name = "rock wall", build = Rooms.rockWall, weight = 1 },
    { name = "barrel chain", build = Rooms.barrelChain, weight = 1 },
    { name = "dirt plug", build = Rooms.dirtPlug, weight = 2 },
    { name = "glass wall", build = Rooms.glassWall, weight = 1 },
    { name = "salt plug", build = Rooms.saltPlug, weight = 1.5, only = { salt = true } },
    { name = "timber barricade", build = Rooms.timberBarricade, weight = 1.5 },
    { name = "rockfall", build = Rooms.rubble, weight = 2.5 },
    { name = "sand drift", build = Rooms.sandDrift, weight = 4, only = { desert = true } },
    { name = "mine cart", build = Rooms.mineCart, weight = 4, only = { salt = true } },
}

-- bias: optional {room name = weight multiplier} (a theme's)
function Rooms.pick(rng, list, bias)
    local function weight(r) return r.weight * ((bias and bias[r.name]) or 1) end
    local total = 0
    for _, r in ipairs(list) do total = total + weight(r) end
    local roll = rng:random() * total
    for _, r in ipairs(list) do
        roll = roll - weight(r)
        if roll <= 0 then return r end
    end
    return list[#list]
end

-- Every builder by name (tests, tool)
Rooms.ALL = {
    ["rising chamber"] = Rooms.floodedChamber, -- (its old name: the perf scenes)
    start = Rooms.start, green = Rooms.green, treasure = Rooms.treasure, ["great hall"] = Rooms.greatHall,
    shaft = function(rng) return Rooms.shaft(rng, rng:random(15, 40)) end,
}
for _, t in ipairs(Rooms.TRANSITIONS) do
    if t.name ~= "shaft" then Rooms.ALL[t.name] = function(rng) return t.build(rng, rng:random(15, 40)) end end
end
for _, list in ipairs({ Rooms.PLAIN, Rooms.GATES }) do
    for _, r in ipairs(list) do Rooms.ALL[r.name] = r.build end
end

return Rooms
