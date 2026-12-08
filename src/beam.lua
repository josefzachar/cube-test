-- src/beam.lua - Timber (T.BEAM): props and supports. Solid like rock, but
-- it burns: fire next to it, lava, a blast, a hot ball, burning gunpowder
-- set a beam alight; it burns a while (flames out of it, catching the beams
-- and the powder next to it), then it is gone - and what stood on it,
-- having lost its hold, falls (src/collapse.lua: beams and what they carry
-- are one loose piece held by the ground the beams stand on). Water next
-- to it keeps it from catching.

local CellTypes = require("src.cell_types")
local Events = require("src.events")
local T = CellTypes.TYPES

local Beam = {}

Beam.BURN_TIME = 2.5     -- s a beam burns before it is gone
Beam.CATCH_CHANCE = 0.04 -- per step: a flame next to a beam lights it
Beam.SPREAD_CHANCE = 0.03 -- per step: a burning beam lights a beam next to it
Beam.FLAME_EVERY = 0.12  -- s between the flames it gives off

Beam.burning = {} -- key -> { x, y, t, flame }

local SIDES = { { 0, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 } }
local WET = { [T.WATER] = true, [T.SPRAY_WATER] = true }

local function wet(level, x, y)
    for _, d in ipairs(SIDES) do
        if WET[level:getCellType(x + d[1], y + d[2])] then return true end
    end
    return false
end

-- Light the beam at (x, y). Returns true if it caught (now or before).
function Beam.ignite(level, x, y)
    if level:getCellType(x, y) ~= T.BEAM then return false end
    local key = x .. "," .. y
    if Beam.burning[key] then return true end
    if wet(level, x, y) then return false end
    Beam.burning[key] = { x = x, y = y, t = Beam.BURN_TIME * (0.8 + 0.4 * math.random()), flame = 0 }
    Events.emit("beam_lit")
    return true
end

-- Light the beams within r cells of (gx, gy), each now and then (a blast)
function Beam.igniteAround(level, gx, gy, r, chance)
    local bucket = level.cellsByType and level.cellsByType[T.BEAM]
    if not bucket or next(bucket) == nil then return end
    for dy = -r, r do
        for dx = -r, r do
            if dx * dx + dy * dy <= r * r and math.random() < (chance or 0.5) then Beam.ignite(level, gx + dx, gy + dy) end
        end
    end
end

-- Every step (src/fire.lua): the burning beams burn on, give off flames,
-- light their neighbours, and burn away
function Beam.update(dt, level)
    if next(Beam.burning) == nil then return end
    local Fire = require("src.fire")
    local done, spread = {}, {}
    for key, b in pairs(Beam.burning) do
        if level:getCellType(b.x, b.y) ~= T.BEAM or wet(level, b.x, b.y) then
            done[#done + 1] = key -- (gone some other way, or put out)
        else
            b.t = b.t - dt
            b.flame = b.flame - dt
            if b.flame <= 0 then
                b.flame = Beam.FLAME_EVERY
                local d = math.random() < 0.6 and SIDES[1] or SIDES[math.random(1, 4)]
                local fx, fy = b.x + d[1], b.y + d[2]
                if level:getCellType(fx, fy) == T.EMPTY then Fire.createFire(level, fx, fy) end
            end
            for _, d in ipairs(SIDES) do
                local t = level:getCellType(b.x + d[1], b.y + d[2])
                if t == T.BEAM and math.random() < Beam.SPREAD_CHANCE then spread[#spread + 1] = { b.x + d[1], b.y + d[2] }
                elseif t == T.POWDER then spread[#spread + 1] = { b.x + d[1], b.y + d[2], powder = true } end
            end
            level:wakeRect(b.x - 2, b.y - 2, b.x + 2, b.y + 2)
            if b.t <= 0 then
                done[#done + 1] = key
                level:setCellType(b.x, b.y, T.EMPTY) -- (burnt away: what it held may fall)
                level:wakeRect(b.x - 2, b.y - 3, b.x + 2, b.y + 1) -- (sand, gold over it: fall now)
                if math.random() < 0.5 then Fire.createSmoke(level, b.x, b.y) end
                Events.emit("beam_burned")
            end
        end
    end
    for _, key in ipairs(done) do Beam.burning[key] = nil end
    for _, s in ipairs(spread) do
        if s.powder then require("src.powder").ignite(level, s[1], s[2]) else Beam.ignite(level, s[1], s[2]) end
    end
end

-- Burning beams glow and char (over the static canvas)
function Beam.draw(level)
    if next(Beam.burning) == nil then return end
    local CS = CellTypes.SIZE
    local now = love.timer.getTime()
    for _, b in pairs(Beam.burning) do
        local f = 0.5 + 0.5 * math.sin(now * 11 + b.x * 1.7 + b.y * 2.3)
        local charred = 1 - math.max(0, b.t / Beam.BURN_TIME)
        love.graphics.setColor(0.15, 0.08, 0.04, 0.6 * charred)
        love.graphics.rectangle("fill", b.x * CS, b.y * CS, CS, CS)
        love.graphics.setColor(1, 0.45 + 0.3 * f, 0.1, 0.35 + 0.35 * f)
        love.graphics.rectangle("fill", b.x * CS, b.y * CS, CS, CS)
    end
end

-- A new level: nothing burns
function Beam.reset()
    Beam.burning = {}
end

return Beam
