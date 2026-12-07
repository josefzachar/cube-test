-- src/bunker.lua - A ball lying in sand (a bunker shot, like in golf): the
-- shot is weaker and blasts the sand in front of the ball out with it - the
-- ball no longer has to climb out of the dent it dug when it landed.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Bunker = {}

Bunker.SHOT_POWER = 0.8   -- a shot out of sand has this much of its power
Bunker.BLAST_RADIUS = 2.6 -- cells: the sand the shot throws out (a circle ahead of the ball)
Bunker.NO_DRAG = 0.25     -- s: sand doesn't brake the ball right after the shot

-- Ball:shoot: returns the power multiplier for the lie (1 off the sand)
function Bunker.shot(ball, dirX, dirY)
    if not (ball.inSand and ball.touchesRestingSand and ball:touchesRestingSand()) then return 1 end
    local level = require("src.game").level
    if not level then return 1 end
    local CS = CellTypes.SIZE
    local bx, by = ball.body:getPosition()
    local gx, gy = bx / CS, by / CS
    local len = math.sqrt(dirX * dirX + dirY * dirY)
    if len > 0 then dirX, dirY = dirX / len, dirY / len end
    local Collision = require("src.collision")
    local r = Bunker.BLAST_RADIUS
    local R = r * 1.6
    for y = math.floor(gy - R), math.floor(gy + R) do
        for x = math.floor(gx - R), math.floor(gx + R) do
            local dx, dy = x + 0.5 - gx, y + 0.5 - gy
            local d = math.sqrt(dx * dx + dy * dy)
            -- (the sand around the ball and along the way out of its dent)
            local fx, fy = dx - dirX * r * 0.6, dy - dirY * r * 0.6
            if (d <= 1.8 or fx * fx + fy * fy <= r * r)
               and level:getCellType(x, y) == T.SAND then
                level:setCellType(x, y, T.EMPTY)
                local s = 150 + math.random() * 200
                Collision.sandToConvert[#Collision.sandToConvert + 1] = {
                    x = x, y = y, originalType = T.SAND, shouldConvert = true,
                    vx = (dirX + (math.random() - 0.5) * 0.8) * s,
                    vy = (dirY + (math.random() - 0.5) * 0.8) * s - 60,
                }
            end
        end
    end
    ball.sandShotLeft = Bunker.NO_DRAG
    require("src.events").emit("bunker_shot")
    return Bunker.SHOT_POWER
end

-- Sand drag is off for a moment after a bunker shot
function Bunker.dragOff(ball, dt)
    local left = ball.sandShotLeft
    if not left then return false end
    left = left - dt
    ball.sandShotLeft = left > 0 and left or nil
    return true
end

return Bunker
