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
--   entry       {y = floor row of the opening} or nil (start room)
--   exit        {y = floor row of the opening} or nil (green)
--   keep        set of cell indices whose material must not be changed later
--               (gates, designed stone; the course turns other rock near the
--               surface into dirt)
--   gate        nil, or {cells = {indices}, solvers = {balls}, required = bool}
--               required = the standard ball can't get through without a
--               special ball (a barrel in the room makes it not required)
--   tee         {x, y} (start room), hole {x, y} (green)
--   boulders, barrels, chests   {x, y[, ball]} in cells: the cell the object
--                               stands on top of is (x, y + 1)
--
-- Builders take an RNG (love.math RandomGenerator) and return a room; the same
-- seed gives the same room.

local Grid = require("levelgen.grid")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Rooms = {}

Rooms.H = 40      -- every room is this tall (rock above and below included)
Rooms.OPEN = 7    -- height of an entry/exit opening (air rows above its floor)
local H, OPEN = Rooms.H, Rooms.OPEN

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function newRoom(name, w)
    return {
        name = name, w = w, h = H,
        grid = Grid.new(w, H, T.STONE),
        keep = {}, boulders = {}, barrels = {}, chests = {},
    }
end

local function clampRow(y) return math.max(4, math.min(H - 5, y)) end

-- Carve the chamber from per-column floor/ceiling rows: air from ceil+1 to
-- floor-1. Columns 0..2 / w-3..w-1 are the openings (if the room has them).
local function carveProfile(room, floorAt, ceilAt)
    local g = room.grid
    for x = 0, room.w - 1 do
        local f, c
        if x <= 2 then
            if room.entry then f, c = room.entry.y, room.entry.y - OPEN - 1 end
        elseif x >= room.w - 3 then
            if room.exit then f, c = room.exit.y, room.exit.y - OPEN - 1 end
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

-- Tee: a short flat chamber, closed on the left
function Rooms.start(rng)
    local room = newRoom("start", rng:random(20, 26))
    local f = rng:random(24, 30)
    room.exit = { y = f }
    carveProfile(room, function() return f end, function() return f - 12 end)
    room.tee = { x = 5, y = f - 2 }
    return room
end

-- Green: the hole near the right wall, closed on the right
function Rooms.green(rng)
    local room = newRoom("green", rng:random(26, 34))
    local f = rng:random(24, 30)
    room.entry = { y = f }
    local hx = room.w - rng:random(9, 13)
    -- a gentle bowl around the hole
    carveProfile(room,
        function(x) return f + ((math.abs(x - hx) < 6) and 1 or 0) end,
        function() return f - 13 end)
    room.hole = carveHole(room, hx, f + 1)
    return room
end

-- Winding tunnel, floor and ceiling with bumps
function Rooms.corridor(rng)
    local room = newRoom("corridor", rng:random(30, 44))
    local e = rng:random(20, 30)
    local x = clampRow(e + rng:random(-6, 6))
    room.entry, room.exit = { y = e }, { y = x }
    local fb, cb = bumps(rng, rng:random(1, 3)), bumps(rng, rng:random(1, 3))
    local height = rng:random(10, 14)
    local w = room.w
    carveProfile(room,
        function(cx) return clampRow(math.floor(lerp(e, x, cx / (w - 1)) + 0.5) + fb(cx)) end,
        function(cx) return math.max(2, math.floor(lerp(e, x, cx / (w - 1)) + 0.5) - height + cb(cx)) end)
    return room
end

-- Enter high, drop down a tall cave to an exit near the bottom
function Rooms.drop(rng)
    local room = newRoom("drop", rng:random(30, 38))
    local e, x = rng:random(12, 16), rng:random(30, 34)
    room.entry, room.exit = { y = e }, { y = x }
    local ledge = rng:random(7, 11)
    carveProfile(room,
        function(cx) return cx < ledge and e or x end,
        function(cx) return cx < ledge and (e - OPEN - 1) or 4 end)
    return room
end

-- Enter low, the exit is on a ledge high up: a lob shot
function Rooms.climb(rng)
    local room = newRoom("climb", rng:random(32, 40))
    local e, x = rng:random(30, 34), rng:random(13, 17)
    room.entry, room.exit = { y = e }, { y = x }
    local ledge = room.w - rng:random(9, 13)
    carveProfile(room,
        function(cx) return cx >= ledge and x or e end,
        function() return 3 end)
    return room
end

-- Low ceiling over a wide sand bunker: the ball has to go through the sand
function Rooms.bunker(rng)
    local room = newRoom("bunker", rng:random(32, 42))
    local f = rng:random(22, 30)
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = f - rng:random(8, 10)
    carveProfile(room, function() return f end, function() return ceil end)
    local depth = rng:random(3, 5)
    fillRect(room, 7, f, room.w - 8, f + depth - 1, T.SAND)
    return room
end

-- A pond under a low ceiling (the ice ball can freeze it into a bridge)
function Rooms.pond(rng)
    local room = newRoom("pond", rng:random(34, 44))
    local f = rng:random(22, 28)
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = f - rng:random(8, 10)
    carveProfile(room, function() return f end, function() return ceil end)
    local depth = rng:random(4, 6)
    -- water one row below the floor so it stays in the pit
    fillRect(room, 7, f, room.w - 8, f + depth - 1, T.EMPTY)
    fillRect(room, 7, f + 1, room.w - 8, f + depth - 1, T.WATER)
    return room
end

-- Chest on a stone shelf high in a tall chamber: a lob to fetch it
function Rooms.treasure(rng, ball)
    local room = newRoom("treasure", rng:random(32, 40))
    local f = rng:random(28, 32)
    room.entry, room.exit = { y = f }, { y = f }
    carveProfile(room, function() return f end, function() return 4 end)
    local sx0 = math.floor(room.w / 2) - rng:random(3, 5)
    local sx1 = sx0 + rng:random(7, 10)
    local sy = f - rng:random(12, 16)
    fillRect(room, sx0, sy, sx1, sy + 2, T.STONE, true)
    room.chests[1] = { x = math.floor((sx0 + sx1) / 2), y = sy - 1, ball = ball }
    return room
end

-- A boulder at the top of a slope, the exit at the bottom
function Rooms.boulderSlope(rng)
    local room = newRoom("boulder slope", rng:random(34, 42))
    local e, x = rng:random(14, 18), rng:random(28, 32)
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

-- Flat chamber with a wall across it from floor to ceiling
local function wallRoom(rng, name, material, thickness)
    local room = newRoom(name, rng:random(30, 38))
    local f = rng:random(22, 30)
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = f - 8
    carveProfile(room, function() return f end, function() return ceil end)
    local wx = math.floor(room.w / 2) + rng:random(-2, 2)
    fillRect(room, wx, ceil + 1, wx + thickness - 1, f - 1, material, true)
    return room, wx, f, ceil
end

-- Stone wall with a barrel in front: shoot the barrel to blow the wall open
function Rooms.rockWall(rng)
    local room, wx, f, ceil = wallRoom(rng, "rock wall", T.STONE, 3)
    room.barrels[1] = { x = wx - 3, y = f - 1 }
    room.gate = { cells = rectCells(room, wx, ceil + 1, wx + 2, f - 1),
                  solvers = { "standard", "exploding", "bullet" }, required = false }
    return room
end

-- A thick dirt plug: needs a ball that drills or blasts
function Rooms.dirtPlug(rng)
    local thick = rng:random(6, 9)
    local room, wx, f, ceil = wallRoom(rng, "dirt plug", T.DIRT, thick)
    room.gate = { cells = rectCells(room, wx, ceil + 1, wx + thick - 1, f - 1),
                  solvers = { "exploding", "bullet" }, required = true }
    return room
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
    { name = "boulder slope", build = Rooms.boulderSlope, weight = 1 },
}
Rooms.GATES = {
    { name = "rock wall", build = Rooms.rockWall, weight = 2 },
    { name = "dirt plug", build = Rooms.dirtPlug, weight = 2 },
}

function Rooms.pick(rng, list)
    local total = 0
    for _, r in ipairs(list) do total = total + r.weight end
    local roll = rng:random() * total
    for _, r in ipairs(list) do
        roll = roll - r.weight
        if roll <= 0 then return r end
    end
    return list[#list]
end

-- Every builder by name (tests, tool)
Rooms.ALL = {
    start = Rooms.start, green = Rooms.green, treasure = Rooms.treasure,
}
for _, list in ipairs({ Rooms.PLAIN, Rooms.GATES }) do
    for _, r in ipairs(list) do Rooms.ALL[r.name] = r.build end
end

return Rooms
