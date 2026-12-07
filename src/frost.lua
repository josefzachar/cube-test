-- src/frost.lua - In the ice caves (biome "ice") still water freezes over:
-- a water cell on the surface (air above) next to ice, or to the rock at the
-- pond's edge, turns to ice now and then, so a pond grows an ice sheet from
-- its banks - one cell thick, the water under it stays water. Fire melts
-- the ice again (src/fire.lua); a ball lying in the water is not frozen in.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Frost = {}

Frost.TICK = 0.25          -- s between sweeps over the water
Frost.CHANCE = 0.12        -- per sweep and surface cell that touches ice / the bank
Frost.STILL_STEPS = 45     -- the water must not have moved for this many steps
Frost.BALL_CLEAR = 3       -- cells around the ball that don't freeze

local BANK = { [T.ICE] = true, [T.STONE] = true, [T.DIRT] = true, [T.SALT] = true, [T.GLASS] = true }

function Frost.update(level, dt, ball)
    if not level or (level.theme ~= "ice" and not level.frost) then return end
    level.frostTimer = (level.frostTimer or 0) + dt
    if level.frostTimer < Frost.TICK then return end
    level.frostTimer = 0
    local water = level.cellsByType and level.cellsByType[T.WATER]
    if not water then return end
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then
        bx, by = ball.body:getPosition()
        bx, by = bx / CellTypes.SIZE, by / CellTypes.SIZE
    end
    local frame, freeze = level.frameCount, {}
    for cell in pairs(water) do
        local x, y = cell.x, cell.y
        if level:getCellType(x, y - 1) == T.EMPTY
           and frame - (cell.lastFrame or 0) >= Frost.STILL_STEPS
           and (BANK[level:getCellType(x - 1, y)] or BANK[level:getCellType(x + 1, y)])
           and math.random() < Frost.CHANCE
           and not (bx and math.abs(bx - x) <= Frost.BALL_CLEAR and math.abs(by - y) <= Frost.BALL_CLEAR) then
            freeze[#freeze + 1] = cell
        end
    end
    for _, cell in ipairs(freeze) do level:setCellType(cell.x, cell.y, T.ICE) end
    if #freeze > 0 then require("src.events").emit("pond_froze") end
end

return Frost
