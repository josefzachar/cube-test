-- src/mud.lua - Mud: sprayed water (sprinklers, the water ball) soaked into sand. A ball that lands in it plugs:
-- no bounce, no roll, it stops dead - and the next shot out of it is weak.
-- Lava bakes it dry (earth). Sprinklers on the sunken course water the
-- bunkers into mud (src/golfcourse.lua).

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Mud = {}

Mud.SOAK_CHANCE = 0.3    -- per water update: soak into a sand neighbour
Mud.DAMPING = 9          -- how fast the ball stops in mud (per second)
Mud.SHOT_POWER = 0.55    -- a shot out of mud has this much of its power
Mud.CAKE = 10            -- grains of mud a ball that stops in it carries away

local SIDES = { { 0, 1 }, { -1, 0 }, { 1, 0 } }

-- The water cell at (x, y) soaks into sand next to it (below or beside):
-- that sand becomes mud, the water is gone. Returns true if it did.
function Mud.soak(level, x, y)
    for _, d in ipairs(SIDES) do
        local nx, ny = x + d[1], y + d[2]
        if level:getCellType(nx, ny) == T.SAND and math.random() < Mud.SOAK_CHANCE then
            level:setCellType(nx, ny, T.MUD)
            level:setCellType(x, y, T.EMPTY)
            require("src.events").emit("mud_made")
            return true
        end
    end
    -- on turf, earth or mud it just soaks in (no puddles on the grass)
    local below = level:getCellType(x, y + 1)
    if (below == T.TURF or below == T.DIRT or below == T.MUD) and math.random() < 0.15 then
        level:setCellType(x, y, T.EMPTY)
        return true
    end
    return false
end

-- Every frame (src/balls/props.lua): a ball touching mud stops dead, unless
-- it was just shot out of it
function Mud.update(ball, dt)
    if not (ball and ball.body) then return end
    local touching = ball.mudContacts and next(ball.mudContacts) ~= nil
    ball.inMud = touching
    if not touching then
        ball.mudLie = false
        return
    end
    if ball.mudShotTime and love.timer.getTime() - ball.mudShotTime < 0.25 then return end
    local k = math.max(0, 1 - Mud.DAMPING * dt)
    local vx, vy = ball.body:getLinearVelocity()
    ball.body:setLinearVelocity(vx * k, vy < 0 and vy * k or vy)
    ball.body:setAngularVelocity(ball.body:getAngularVelocity() * k)
    if not ball:isMoving() and not ball.mudLie then
        ball.mudLie = true
        -- stopped in mud: it's caked with it (heavier, less bounce) until it
        -- goes through water (src/balls/deposit.lua)
        require("src.balls.deposit").add(ball, "mud", Mud.CAKE)
    end
end

-- Contacts (src/collision.lua)
function Mud.touch(ball, body)
    ball.mudContacts = ball.mudContacts or {}
    ball.mudContacts[body] = true
end
function Mud.leave(ball, body)
    if ball.mudContacts then ball.mudContacts[body] = nil end
end

return Mud
