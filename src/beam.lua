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
    Beam.updateBodies(dt, level)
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

---------------------------------------------------------------------------
-- Timber in a falling piece (src/collapse.lua makes a body of the cells
-- that lost their hold: boulder.timber = its timber pixels, boulder.burn =
-- the burning ones { t, flame }). It burns on as in the grid: flames out of
-- it, it lights what it touches (gas, powder, beams, barrels) and the timber
-- next to it in the piece; a burnt pixel is gone - the piece shrinks, splits,
-- at last is gone. Unlit, fire, lava, a hot ball or a blast light it. Water
-- puts it out.
---------------------------------------------------------------------------
local CS = CellTypes.SIZE
local HOT = { [T.FIRE] = true, [T.LAVA] = true }

local function lightPixel(b, i)
    if not (b.timber and b.timber[i]) or b.inWater then return false end
    b.burn = b.burn or {}
    if b.burn[i] then return false end
    b.burn[i] = { t = Beam.BURN_TIME * (0.8 + 0.4 * math.random()), flame = 0 }
    Events.emit("beam_lit")
    return true
end

-- The burning pixel at grid (gx, gy) lights what it touches
local function lightAround(level, gx, gy, x, y)
    for dy = -1, 1 do
        for dx = -1, 1 do
            local t = level:getCellType(gx + dx, gy + dy)
            if t == T.GAS then require("src.gas").ignite(level, gx + dx, gy + dy)
            elseif t == T.POWDER then require("src.powder").ignite(level, gx + dx, gy + dy)
            elseif t == T.BEAM and math.random() < Beam.SPREAD_CHANCE * 4 then Beam.ignite(level, gx + dx, gy + dy) end
        end
    end
    for _, barrel in ipairs(level.barrels or {}) do
        if barrel.body and not barrel.exploded and barrel.armed then
            local bx, by = barrel.body:getPosition()
            if (bx - x) ^ 2 + (by - y) ^ 2 < (16 + CS) ^ 2 then barrel.pendingExplosion = true end
        end
    end
end

function Beam.updateBodies(dt, level)
    local boulders = level.boulders
    if not boulders or #boulders == 0 then return end
    local Fire = require("src.fire")
    local frame = level.frameCount or 0
    local ball = level.ball
    local hotBall = ball and ball.body and not ball.body:isDestroyed() and ((ball.heat or 0) >= 1.5 or ball.burning)
    local split = nil
    for _, b in ipairs(boulders) do
        if b.body and b.timber and next(b.timber) then
            local m = b.mask
            if b.inWater then
                b.burn = nil -- (put out)
            else
                -- unlit timber catches: fire or lava at it, a hot ball touching it
                if frame % 4 == 0 then
                    local bx, by = 0, 0
                    if hotBall then bx, by = ball.body:getPosition() end
                    for i in pairs(b.timber) do
                        if not (b.burn and b.burn[i]) then
                            local wx, wy = b:pixelWorldCenter(i)
                            local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
                            local hot = false
                            for _, d in ipairs(SIDES) do
                                if HOT[level:getCellType(gx + d[1], gy + d[2])] then hot = true end
                            end
                            if hot and math.random() < Beam.CATCH_CHANCE * 4 then lightPixel(b, i) end
                            if hotBall and (wx - bx) ^ 2 + (wy - by) ^ 2 < ((ball.size or 20) / 2 + CS * 1.5) ^ 2
                               and math.random() < 0.2 then lightPixel(b, i) end
                        end
                    end
                end
                -- the burning pixels burn on
                if b.burn then
                    local gone, newly = nil, nil
                    for i, f in pairs(b.burn) do
                        f.t = f.t - dt
                        f.flame = f.flame - dt
                        local wx, wy = b:pixelWorldCenter(i)
                        local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
                        if f.flame <= 0 then
                            f.flame = Beam.FLAME_EVERY
                            local fx, fy = gx + math.random(-1, 1), gy - 1
                            if level:getCellType(fx, fy) == T.EMPTY then Fire.createFire(level, fx, fy) end
                            lightAround(level, gx, gy, wx, wy)
                        end
                        -- the timber next to it in the piece catches
                        local c = (i - 1) % m.cols
                        for _, j in ipairs({ c > 0 and i - 1 or 0, c < m.cols - 1 and i + 1 or 0, i - m.cols, i + m.cols }) do
                            if b.timber[j] and not b.burn[j] and math.random() < Beam.SPREAD_CHANCE then
                                newly = newly or {}; newly[#newly + 1] = j
                            end
                        end
                        if f.t <= 0 then gone = gone or {}; gone[#gone + 1] = i end
                    end
                    for _, j in ipairs(newly or {}) do lightPixel(b, j) end
                    if gone then
                        for _, i in ipairs(gone) do
                            if m.cells[i] ~= nil then
                                m.cells[i] = nil
                                m.count = m.count - 1
                            end
                            b.timber[i], b.burn[i] = nil, nil
                            if math.random() < 0.5 then
                                local wx, wy = b:pixelWorldCenter(i)
                                local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
                                if level:getCellType(gx, gy) == T.EMPTY then Fire.createSmoke(level, gx, gy) end
                            end
                            Events.emit("beam_burned")
                        end
                        split = split or {}
                        split[#split + 1] = b
                    end
                    if b.burn and next(b.burn) == nil then b.burn = nil end
                end
            end
        end
    end
    -- what burnt away: the piece shrinks, splits, is gone
    if split then
        local kept, done = {}, {}
        for _, b in ipairs(split) do done[b] = true end
        for _, b in ipairs(boulders) do
            if done[b] and b.body then
                local x, y = b.body:getPosition()
                local pieces, isGone = b:split(level, x, y, b.size or CS)
                if not isGone then kept[#kept + 1] = b end
                for _, piece in ipairs(pieces) do kept[#kept + 1] = piece end
            else
                kept[#kept + 1] = b
            end
        end
        level.boulders = kept
    end
end

-- A blast at (x, y) px, radius r: the timber of the pieces near it catches
function Beam.blastBodies(level, x, y, r)
    for _, b in ipairs(level.boulders or {}) do
        if b.body and b.timber then
            for i in pairs(b.timber) do
                local wx, wy = b:pixelWorldCenter(i)
                if (wx - x) ^ 2 + (wy - y) ^ 2 < (r * 1.5) ^ 2 and math.random() < 0.5 then lightPixel(b, i) end
            end
        end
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
