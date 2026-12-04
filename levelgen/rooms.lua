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
Rooms.START_VARIANTS = { "flat", "ledge", "cave", "water", "hill" }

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
            fillRect(room, lw + 1, f, room.w - 9, f + depth - 1, T.EMPTY)
            fillRect(room, lw + 1, f + 1, room.w - 9, f + depth - 1, T.WATER)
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
function Rooms.green(rng)
    local room = newRoom("green", rng:random(26, 34))
    local f = rng:random(r(24), r(30))
    room.entry = { y = f }
    local hx = room.w - rng:random(11, 14)
    -- a funnel around the hole: a ball landing near it rolls in
    local ceil = openCeil(f - r(18))
    local function bowl(x) return math.max(0, 4 - math.floor(math.abs(x - hx) / 3)) end
    carveProfile(room, function(x) return f + bowl(x) end, function() return ceil end)
    room.hole = carveHole(room, hx, f + 4)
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
    fillRect(room, 7, f, room.w - 8, f + depth - 1, T.SAND)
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
    fillRect(room, 7, f, room.w - 8, f + depth - 1, T.EMPTY)
    fillRect(room, 7, f + 1, room.w - 8, f + depth - 1, T.WATER)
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
    -- stone basin (kept), lava one row below the floor
    fillRect(room, x0 - 2, f, x1 + 2, f + depth + 1, T.STONE, true)
    fillRect(room, x0, f, x1, f + depth - 1, T.EMPTY)
    fillRect(room, x0, f + 1, x1, f + depth - 1, T.LAVA)
    if rng:random() < 0.5 then
        room.barrels[#room.barrels + 1] = { x = x0 - 4, y = f - 1, kind = "water" }
    end
    return room
end

-- Chest on a stone shelf high in a tall chamber: a lob to fetch it
function Rooms.treasure(rng, ball)
    local room = newRoom("treasure", rng:random(32, 40))
    local f = rng:random(r(28), r(32))
    room.entry, room.exit = { y = f }, { y = f }
    carveProfile(room, function() return f end, function() return 4 end)
    local sx0 = math.floor(room.w / 2) - rng:random(3, 5)
    local sx1 = sx0 + rng:random(7, 10)
    local sy = f - rng:random(r(12), r(16))
    fillRect(room, sx0, sy, sx1, sy + 2, T.STONE, true)
    room.chests[1] = { x = math.floor((sx0 + sx1) / 2), y = sy - 1, ball = ball }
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

-- Flat chamber with a wall across it from floor to ceiling
local function wallRoom(rng, name, material, thickness)
    local room = newRoom(name, rng:random(30, 38))
    local f = rng:random(r(22), r(30))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = openCeil(f - rng:random(r(13), r(16)))
    carveProfile(room, function() return f end, function() return ceil end)
    local wx = math.floor(room.w / 2) + rng:random(-2, 2)
    fillRect(room, wx, ceil + 1, wx + thickness - 1, f - 1, material, true)
    return room, wx, f, ceil
end

-- Stone wall with a barrel in front: shoot the barrel to blow a hole in the
-- wall (the blast reaches ~8 cells, enough for a passage at the bottom)
function Rooms.rockWall(rng)
    local room, wx, f, ceil = wallRoom(rng, "rock wall", T.STONE, 3)
    room.barrels[1] = { x = wx - 3, y = f - 1, kind = "explosive" }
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

---------------------------------------------------------------------------
-- Set pieces: a trap ready to spring. None of them is required: the room can
-- be played without springing it, springing it makes it easier (or pays).
---------------------------------------------------------------------------

-- A pit across the floor and, hanging from the ceiling over its near edge, a
-- stone tank of `fill` with a thin bottom. An explosive barrel stands under
-- the tank: blow it and the bottom breaks, the tank empties into the pit.
local function tankOverPit(rng, name, pitFill, pitDepth, fill)
    local room = newRoom(name, rng:random(36, 44))
    local f = rng:random(r(24), r(29))
    room.entry, room.exit = { y = f }, { y = f }
    local ceil = math.min(openCeil(f - rng:random(r(14), r(17))), f - 18)
    carveProfile(room, function() return f end, function() return ceil end)
    local x0 = math.floor(room.w * 0.42) + rng:random(-2, 2)
    local x1 = math.min(room.w - 9, x0 + rng:random(10, 14))
    -- the pit, lined with stone
    fillRect(room, x0 - 2, f, x1 + 2, f + pitDepth + 1, T.STONE, true)
    fillRect(room, x0, f, x1, f + pitDepth - 1, T.EMPTY)
    if pitFill then fillRect(room, x0, f + 1, x1, f + pitDepth - 1, pitFill) end
    -- the tank: from the ceiling down to 2 rows of bottom, 8 rows over the floor
    local tx0, tx1 = x0 - 5, x0 + rng:random(6, 9)
    local bottom = f - 9
    fillRect(room, tx0, ceil + 1, tx1, bottom, T.STONE, true)
    fillRect(room, tx0 + 1, math.max(ceil + 1, bottom - 7), tx1 - 1, bottom - 2, fill, true)
    room.barrels[1] = { x = x0 - 3, y = f - 1, kind = "explosive" }
    return room
end

-- Lava pit under a water tank: blow the barrel, the water crusts the lava
-- over into a stone bridge (or jump it as in the lava pit)
function Rooms.dam(rng) return tankOverPit(rng, "dam", T.LAVA, rng:random(3, 5), T.WATER) end

-- A deep chasm under a sand hopper: blow the barrel and the sand fills it
function Rooms.sandHopper(rng) return tankOverPit(rng, "sand hopper", nil, rng:random(8, 11), T.SAND) end

-- A stone wall and a line of barrels leading up to it: set off the first
-- one, they go off one after another (a blast sets off barrels ~20 cells
-- away) and the last one opens the wall
function Rooms.barrelChain(rng)
    local room, wx, f, ceil = wallRoom(rng, "barrel chain", T.STONE, 4)
    local x = wx - 3
    while x >= 5 or #room.barrels < 2 do
        room.barrels[#room.barrels + 1] = { x = math.max(4, x), y = f - 1, kind = "explosive" }
        x = x - rng:random(8, 11)
    end
    room.gate = { cells = rectCells(room, wx, ceil + 1, wx + 3, f - 1),
                  solvers = { "standard", "exploding", "bullet" }, required = false }
    return room
end

-- A sealed vault under the floor with coins in it (seen through the rock),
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
    for k = 0, 2 do room.coins[#room.coins + 1] = { x = vx0 + 1 + math.floor(k * (vw - 3) / 2), y = top + 3 } end
    room.barrels[1] = { x = vx0 + math.floor(vw / 2), y = f - 1, kind = "explosive" }
    return room
end

---------------------------------------------------------------------------
-- Turns: a shaft that takes the course down to the next row
---------------------------------------------------------------------------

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
    -- floor under the entry opening reaches into the shaft a little
    for x = 3, 5 do g:set(x, room.entry.y, T.STONE); room.keep[room.entry.y * w + x + 1] = true end
    -- small ledges, alternating sides
    local y, side = room.entry.y + rng:random(6, 9), 1
    while y < room.exit.y - OPEN - 2 do
        local x0 = side == 1 and (w - 4 - rng:random(2, 4)) or 3
        local x1 = side == 1 and (w - 4) or (3 + rng:random(2, 4))
        fillRect(room, x0, y, x1, y, T.STONE, true)
        y, side = y + rng:random(7, 10), -side
    end
    return room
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
    for _, list in ipairs({ room.boulders, room.barrels, room.chests, room.coins }) do
        for _, o in ipairs(list) do o.x = w - 1 - o.x end
    end
    if room.tee then room.tee.x = w - 1 - room.tee.x end
    if room.hole then room.hole.x = w - 1 - room.hole.x end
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
}
Rooms.GATES = {
    { name = "rock wall", build = Rooms.rockWall, weight = 2 },
    { name = "barrel chain", build = Rooms.barrelChain, weight = 1 },
    { name = "dirt plug", build = Rooms.dirtPlug, weight = 2 },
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
    start = Rooms.start, green = Rooms.green, treasure = Rooms.treasure,
    shaft = function(rng) return Rooms.shaft(rng, rng:random(15, 40)) end,
}
for _, list in ipairs({ Rooms.PLAIN, Rooms.GATES }) do
    for _, r in ipairs(list) do Rooms.ALL[r.name] = r.build end
end

return Rooms
