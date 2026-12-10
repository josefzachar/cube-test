-- src/avalanche.lua - The ice caves' snow slope lets go: a heap of snow
-- (a cornice) lies at the top of the slope; a ball running up the slope
-- under it shakes it loose - a rumble, a moment, and the snow comes down
-- the slope in a rush (puffs that settle again as snow further down), over
-- the ball and the way. Once. Get up quick, or lob over the slope.
--
-- level.avalanches = { {x0, x1, y0, y1, sx0, sx1, dir} } in cells: the zone
-- it watches (x0..x1, the room's rows y0..y1), the columns of the snow that
-- goes (sx0..sx1), dir: the way down the slope (-1 left, 1 right)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Avalanche = {}

Avalanche.DELAY = 0.6   -- s from the rumble to the rush

local function release(level, av)
    av.gone = true
    local Collision = require("src.collision")
    local n = 0
    for y = av.y0, av.y1 do
        for x = av.sx0, av.sx1 do
            if level:getCellType(x, y) == T.SNOW then
                level:setCellType(x, y, T.EMPTY)
                table.insert(Collision.sandToConvert, {
                    x = x, y = y, originalType = T.SNOW, shouldConvert = true,
                    vx = av.dir * (180 + math.random() * 160), vy = 40 + math.random() * 60,
                })
                n = n + 1
            end
        end
    end
    if level.wakeRect then level:wakeRect(math.min(av.x0, av.sx0) - 2, av.y0, math.max(av.x1, av.sx1) + 2, av.y1) end
    require("src.events").emit("avalanche", n)
end

function Avalanche.update(Game, dt)
    local level, ball = Game.level, Game.ball
    if not (level and level.avalanches) then return end
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    for _, av in ipairs(level.avalanches) do
        if not av.gone then
            if av.t then
                av.t = av.t + dt
                if av.t >= Avalanche.DELAY then release(level, av) end
            elseif bx and ball.isLaunched and bx >= av.x0 * CS and bx <= (av.x1 + 1) * CS and by >= av.y0 * CS and by <= av.y1 * CS then
                av.t = 0
                local Sound = require("src.sound")
                if Sound.play then pcall(Sound.play, "stone", 0.5, 0.5) end
                if Sound.cameraShake then Sound.cameraShake.active, Sound.cameraShake.time = true, 0.5 end
            end
        end
    end
end

return Avalanche
