-- src/icefall.lua - The ice caves' icicles come down: a ball flying or
-- rolling under one (close by, below its tip) - it cracks at the root, a
-- moment later it lets go and falls as a piece of ice (src/collapse.lua
-- drops what no longer hangs on anything). Once each. Time a shot under a
-- row of them, or knock them down first.
--
-- level.icicles = { {x0, x1, y, tip} } in cells: the root row (x0..x1 at
-- row y, rock above it) and the tip's row

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Icefall = {}

Icefall.REACH_X = 4      -- cells either side of the icicle
Icefall.REACH_Y = 22     -- cells below its tip
Icefall.DELAY = 0.22     -- s from the crack to the fall
Icefall.MOVING = 40      -- px/s: a ball lying still doesn't bring it down

function Icefall.load(list)
    local out = {}
    for _, c in ipairs(list or {}) do
        if c.x0 and c.x1 and c.y and c.tip then out[#out + 1] = { x0 = c.x0, x1 = c.x1, y = c.y, tip = c.tip } end
    end
    return out
end

local function drop(level, ic)
    ic.done = true
    for x = ic.x0, ic.x1 do
        if level:getCellType(x, ic.y) == T.ICE then level:setCellType(x, ic.y, T.EMPTY) end
    end
    if level.wakeRect then level:wakeRect(ic.x0 - 2, ic.y - 1, ic.x1 + 2, ic.tip + 1) end
end

function Icefall.update(Game, dt)
    local level, ball = Game.level, Game.ball
    if not (level and level.icicles and #level.icicles > 0) then return end
    local bx, by, moving
    if ball and ball.body and not ball.body:isDestroyed() then
        bx, by = ball.body:getPosition()
        local vx, vy = ball.body:getLinearVelocity()
        moving = vx * vx + vy * vy > Icefall.MOVING ^ 2
    end
    for _, ic in ipairs(level.icicles) do
        if not ic.done then
            if ic.t then
                ic.t = ic.t + dt
                if ic.t >= Icefall.DELAY then drop(level, ic) end
            elseif moving and bx >= (ic.x0 - Icefall.REACH_X) * CS and bx <= (ic.x1 + 1 + Icefall.REACH_X) * CS
                   and by > ic.tip * CS and by < (ic.tip + Icefall.REACH_Y) * CS then
                -- (still there? a blast or a hit may have taken it)
                if level:getCellType(math.floor((ic.x0 + ic.x1) / 2), ic.y) == T.ICE then
                    ic.t = 0
                    local Sound = require("src.sound")
                    if Sound.play then pcall(Sound.play, "glass", 0.4, 1.8) end
                else
                    ic.done = true
                end
            end
        end
    end
end

return Icefall
