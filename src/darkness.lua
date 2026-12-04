-- src/darkness.lua - A dark cave (a run's "dark" surprise, level.dark): all
-- dark but a soft circle of light around the ball, a faint glow at the hole
-- and around lava. World space, drawn over the level and the ball.

local Darkness = {}

Darkness.RADIUS = 170   -- px of full light around the ball
Darkness.STEPS = 9      -- soft edge: rings of growing darkness
Darkness.STEP = 14

local function lights(Game)
    local list = {}
    local ball = Game.ball
    if ball and ball.body and not ball.body:isDestroyed() then
        local x, y = ball.body:getPosition()
        list[#list + 1] = { x, y, Darkness.RADIUS }
    end
    local hole = require("src.balls.props").holeCenter(Game.level)
    if hole then list[#list + 1] = { hole[1], hole[2], 60 } end
    return list
end

function Darkness.draw(Game)
    local level = Game.level
    if not (level and level.dark) then return end
    local w, h = level.width * 10, level.height * 10
    local list = lights(Game)
    local t = love.timer.getTime()
    local flicker = 1 + 0.03 * math.sin(t * 7) + 0.02 * math.sin(t * 13)
    for k = 0, Darkness.STEPS - 1 do
        love.graphics.stencil(function()
            for _, l in ipairs(list) do
                love.graphics.circle("fill", l[1], l[2], (l[3] + k * Darkness.STEP) * flicker)
            end
        end, "replace", 1)
        love.graphics.setStencilTest("less", 1)
        love.graphics.setColor(0, 0, 0.02, k == Darkness.STEPS - 1 and 0.7 or 0.2)
        love.graphics.rectangle("fill", -400, -400, w + 800, h + 800)
    end
    love.graphics.setStencilTest()
end

return Darkness
