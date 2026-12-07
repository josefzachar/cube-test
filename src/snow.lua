-- src/snow.lua - Snow (the ice caves): lies in drifts on the floors.
--
-- * soft: a ball that comes in fast ploughs into a drift - the snow puffs
--   away round it and the ball slows with every cell, so a drift catches a
--   long shot; a slow ball just lies on it (no bounce, no roll)
-- * heat melts it to water: fire, lava, the fiery ball, a blast
-- * the puffs settle again as snow now and then

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Snow = {}

Snow.PLOUGH_SPEED = 140   -- px/s: faster than this the ball ploughs in
Snow.DRAG = 0.9           -- the ball keeps this much of its speed per cell it ploughs
Snow.COLOR = { 0.95, 0.97, 1.0 }

-- Collision.preSolve: the ball touches the snow cell of `body`. Returns true
-- if it ploughs through it (the contact is then disabled).
function Snow.plough(ball, ballBody, body)
    local vx, vy = ballBody:getLinearVelocity()
    -- (a heavier ball ploughs in sooner: its weight, metal ~0.5)
    local th = Snow.PLOUGH_SPEED * require("src.balls.materials").weight(ball) ^ -0.35
    if vx * vx + vy * vy <= th * th then return false end
    local x, y = body:getPosition()
    local gx, gy = math.floor(x / CellTypes.SIZE), math.floor(y / CellTypes.SIZE)
    Snow.queued = Snow.queued or {}
    local key = gy * 65536 + gx
    if not Snow.queued[key] then
        Snow.queued[key] = true
        table.insert(require("src.collision").sandToConvert, {
            x = gx, y = gy, originalType = T.SNOW, shouldConvert = true,
            vx = vx * 0.4 + math.random(-80, 80), vy = vy * 0.2 - 120 + math.random(-60, 40),
        })
        ballBody:setLinearVelocity(vx * Snow.DRAG, vy * Snow.DRAG)
        require("src.events").emit("snow_ploughed")
    end
    return true
end

-- After the puffs have been made (src/effects.lua): new contacts may queue again
function Snow.flush() Snow.queued = nil end

-- Heat melts the snow at (x, y): it turns to water
function Snow.melt(level, x, y)
    if level:getCellType(x, y) ~= T.SNOW then return false end
    level:setCellType(x, y, T.WATER)
    require("src.events").emit("snow_melted")
    return true
end

return Snow
