-- src/mushrooms.lua - The plain caves' own: giant cave mushrooms. They grow
-- on the floors here and there - a thin stalk (the ball goes through it)
-- and a broad springy cap: a ball that comes down on a cap is thrown up
-- again, higher than it fell (at least Mushrooms.BOUNCE px/s) - a way up to a
-- ledge, or a shot gone wild. They glow a little and let off spores. Only in
-- the plain caves (levelgen/course.lua places them).
--
-- level.mushrooms = { {x, y, w, h} } in cells: the stalk's foot (x, y: the
-- floor cell under it), the cap's width, the stalk's height.

local CellTypes = require("src.cell_types")
local CS = CellTypes.SIZE

local Mushrooms = {}

Mushrooms.BOUNCE = 620      -- px/s up at least, off a cap
Mushrooms.GAIN = 1.1        -- ... or the speed it came down with, times this

function Mushrooms.load(level, list)
    level.mushrooms = {}
    for _, m in ipairs(list or {}) do
        local cx = (m.x + 0.5) * CS
        local capY = (m.y - m.h) * CS -- (the cap's underside)
        local mu = { x = cx, foot = m.y * CS, capY = capY, w = m.w * CS, h = m.h, phase = m.x * 0.7, squash = 0 }
        if level.world then
            mu.body = love.physics.newBody(level.world, cx, capY - CS / 2, "static")
            mu.fixture = love.physics.newFixture(mu.body, love.physics.newRectangleShape(m.w * CS, CS), 1)
            mu.fixture:setUserData("mushroom")
            mu.fixture:setFriction(0.6)
        end
        level.mushrooms[#level.mushrooms + 1] = mu
    end
end

-- Collision.beginContact: the ball touched a cap (world locked: queued)
function Mushrooms.touched(ball, ballBody, capFixture)
    local _, by = ballBody:getPosition()
    local _, cy = capFixture:getBody():getPosition()
    local vx, vy = ballBody:getLinearVelocity()
    if by < cy and vy > 0 then -- (from above, coming down)
        ball.pendingBounce = { vx = vx, vy = vy, cap = capFixture }
    end
end

function Mushrooms.update(Game, dt)
    local level, ball = Game.level, Game.ball
    for _, mu in ipairs(level and level.mushrooms or {}) do mu.squash = math.max(0, mu.squash - dt * 4) end
    if ball and ball.pendingBounce and ball.body and not ball.body:isDestroyed() then
        local b = ball.pendingBounce
        ball.pendingBounce = nil
        ball.body:setLinearVelocity(b.vx, -math.max(Mushrooms.BOUNCE, b.vy * Mushrooms.GAIN))
        for _, mu in ipairs(level.mushrooms or {}) do if mu.fixture == b.cap then mu.squash = 1 end end
        local Sound = require("src.sound")
        if Sound.play then pcall(Sound.play, "bounce", 0.6, 0.7) end
        require("src.events").emit("mushroom_bounce")
    end
end

local P = 3
function Mushrooms.draw(level)
    local t = love.timer.getTime()
    for _, mu in ipairs(level.mushrooms or {}) do
        local sq = math.floor(mu.squash * 2 + 0.5) * P
        -- the stalk
        love.graphics.setColor(0.86, 0.82, 0.72, 1)
        local sx = math.floor(mu.x / P) * P - P
        love.graphics.rectangle("fill", sx, mu.capY, P * 2, mu.foot - mu.capY)
        -- the cap: a dome (narrower rows on top), a darker underside, pale spots
        local half = math.floor(mu.w / 2 / P) * P
        local base = mu.capY - P + sq            -- the underside row
        love.graphics.setColor(0.42, 0.3, 0.55, 1)
        love.graphics.rectangle("fill", mu.x - half, base, half * 2, P)
        love.graphics.setColor(0.6, 0.42, 0.75, 1)
        local rows = 3 - math.floor(mu.squash + 0.5)
        for r = 1, rows do
            local inset = (r == rows) and P * 2 or 0
            love.graphics.rectangle("fill", mu.x - half + inset, base - r * P, half * 2 - inset * 2, P)
        end
        love.graphics.setColor(0.85, 0.8, 0.95, 0.9 + 0.1 * math.sin(t * 1.5 + mu.phase))
        for k = -half + P * 2, half - P * 3, P * 4 do
            love.graphics.rectangle("fill", mu.x + k, base - 2 * P, P, P)
        end
    end
end

return Mushrooms
