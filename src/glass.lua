-- src/glass.lua - Glass: what lava makes of sand (src/lava.lua). Hard and
-- smooth like stone, but brittle: a heavy ball or a fast shot shatters it
-- (the bullet ball goes right through, a blast breaks it), and the shards
-- fall as sand - which the lava can melt into glass again.

local CellTypes = require("src.cell_types")

local Glass = {}

local T = CellTypes.TYPES

Glass.BREAK_SPEED = 520        -- px/s: a ball hitting glass this fast breaks it
Glass.HEAVY_BREAK_SPEED = 170  -- the heavy ball breaks it much more easily
Glass.RADIUS = 2               -- cells around the impact that break

-- Speed a ball needs to break glass
function Glass.breakSpeed(ball)
    local Balls = require("src.balls")
    if ball and ball.bodyType == Balls.TYPES.HEAVY then return Glass.HEAVY_BREAK_SPEED end
    return Glass.BREAK_SPEED
end

-- Break the glass around cell (gx, gy): the cells go empty and fly off as
-- sand grains (vx, vy: the push, px/s). Returns how many broke.
function Glass.shatter(level, gx, gy, radius, vx, vy)
    radius = radius or Glass.RADIUS
    local Collision = require("src.collision")
    local n = 0
    for dy = -radius, radius do
        for dx = -radius, radius do
            if dx * dx + dy * dy <= radius * radius + 1 then
                local x, y = gx + dx, gy + dy
                if level:getCellType(x, y) == T.GLASS then
                    level:setCellType(x, y, T.EMPTY)
                    table.insert(Collision.sandToConvert, {
                        x = x, y = y,
                        vx = (vx or 0) * 0.15 + dx * 50 + math.random(-60, 60),
                        vy = (vy or 0) * 0.15 + dy * 40 - 100 + math.random(-50, 50),
                        originalType = T.SAND, shouldConvert = true,
                    })
                    n = n + 1
                end
            end
        end
    end
    if n > 0 then
        local Sound = require("src.sound")
        if Sound.play then pcall(Sound.play, "stone", 0.7, 2.2) end
        require("src.events").emit("glass_shattered", n)
    end
    return n
end

return Glass
