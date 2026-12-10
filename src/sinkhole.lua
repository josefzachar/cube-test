-- src/sinkhole.lua - The desert's sinkholes (levelgen/rooms.lua, "sinkhole"):
-- a basin of sand flush with the floor over a plugged throat. When the ball
-- comes to a stop on it (slow, within the basin, for a moment) the plug
-- gives with a rumble: the sand pours down the throat and the ball with it,
-- into the tunnel below. Once.
--
-- level.sinks = { {x0, x1, y, plug = { {x, y}, ... }} } in cells (y: the
-- floor's row - the basin's top)
--
-- An hourglass (under = the plug's row): sand held up in the ceiling over
-- the way, the plug at the bottom of its funnel; a ball passing under it
-- opens it - the sand pours down onto the way.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Sinkhole = {}

Sinkhole.SLOW = 60    -- px/s: slower than this on the basin counts as stopping
Sinkhole.WAIT = 0.35  -- s it has to be slow there
Sinkhole.UNDER_DELAY = 0.3 -- s from the ball passing under an hourglass to its plug giving

function Sinkhole.load(list)
    local out = {}
    for _, s in ipairs(list or {}) do
        if s.x0 and s.x1 and s.y and s.plug then
            out[#out + 1] = { x0 = s.x0, x1 = s.x1, y = s.y, plug = s.plug, t = 0, under = s.under }
        end
    end
    return out
end

function Sinkhole.open(level, s)
    s.open = true
    for _, c in ipairs(s.plug) do
        if level:getCellType(c.x, c.y) == T.STONE then level:setCellType(c.x, c.y, T.EMPTY) end
    end
    -- (wake the sand over it: it runs at once)
    if level.wakeRect then level:wakeRect(s.x0 - 1, s.y - 2, s.x1 + 1, s.y + 14) end
    local Sound = require("src.sound")
    if Sound.play then pcall(Sound.play, "stone", 0.6, 0.6) end
    require("src.events").emit("sinkhole_opened", { x = (s.x0 + s.x1) / 2 * CS, y = s.y * CS })
end

function Sinkhole.update(Game, dt)
    local level, ball = Game.level, Game.ball
    if not (level and level.sinks and #level.sinks > 0) then return end
    if not (ball and ball.body and not ball.body:isDestroyed()) then return end
    local bx, by = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local slow = vx * vx + vy * vy < Sinkhole.SLOW ^ 2
    for _, s in ipairs(level.sinks) do
        if not s.open and s.under then
            -- an hourglass: the ball passing under the plug (moving) opens it
            if s.t > 0 then
                s.t = s.t + dt
                if s.t >= Sinkhole.UNDER_DELAY then Sinkhole.open(level, s) end
            elseif not slow and bx >= s.x0 * CS and bx <= (s.x1 + 1) * CS and by > s.under * CS and by <= s.y * CS then
                s.t = dt
            end
        elseif not s.open then
            local on = bx >= s.x0 * CS and bx <= (s.x1 + 1) * CS and by >= (s.y - 3) * CS and by <= (s.y + 2) * CS
            if on and slow then
                s.t = s.t + dt
                if s.t >= Sinkhole.WAIT then Sinkhole.open(level, s) end
            else
                s.t = 0
            end
        end
    end
end

return Sinkhole
