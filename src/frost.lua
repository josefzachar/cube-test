-- src/frost.lua - Below zero (level.temperature < 0: the ice caves; the
-- rule reads the temperature, never the biome) water freezes - slowly:
-- * still water freezes over: a water cell on the surface (air above) next
--   to ice, or to the rock at the pond's edge, turns to ice now and then, so
--   a pond grows an ice sheet from its banks - one cell thick, the water
--   under it stays water (Frost.update, a sweep every TICK)
-- * running water runs a while, then sets: each step it moves it may
--   freeze - onto ice or snow fast (ICE_TIME), onto the rock slower
--   (ROCK_TIME), anyway in RUN_TIME: ice grows out from the wall a stream
--   runs down
--   (Frost.water, from src/water.lua: only the water that is awake, so it
--   costs nothing in a still level) - a burst dam leaves a frozen waterfall
-- * sprayed drops (the water ball, a spray) fall as snow (Frost.spray)
-- Fire melts the ice again (src/fire.lua); a ball lying in the water is not
-- frozen in. `level.frost` (the materials lab) freezes still water only.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Frost = {}

Frost.TICK = 0.25          -- s between sweeps over the water
Frost.CHANCE = 0.12        -- per sweep and surface cell that touches ice / the bank
Frost.STILL_STEPS = 45     -- the water must not have moved for this many steps
Frost.BALL_CLEAR = 3       -- cells around the ball that don't freeze

local BANK = { [T.ICE] = true, [T.STONE] = true, [T.DIRT] = true, [T.SALT] = true, [T.GLASS] = true }

Frost.ICE_TIME = 0.4       -- s: running water touching ice / snow freezes onto it in about this
Frost.ROCK_TIME = 2        -- s: ... touching the cold rock
Frost.RUN_TIME = 6         -- s: ... anyway (frozen in mid-air it drops, src/collapse.lua)

function Frost.cold(level) return level and (level.temperature or 15) < 0 end

local COLD = { [T.ICE] = true, [T.SNOW] = true }
local ROCK = { [T.STONE] = true, [T.DIRT] = true, [T.SALT] = true, [T.GLASS] = true }

-- src/water.lua, for a water cell that is awake (moving or about to): it
-- may freeze. Returns true if it did.
function Frost.water(level, x, y, dt)
    if not Frost.cold(level) then return false end
    local t = Frost.RUN_TIME
    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
        local n = level:getCellType(x + d[1], y + d[2])
        if COLD[n] then t = Frost.ICE_TIME; break end
        if ROCK[n] then t = Frost.ROCK_TIME end
    end
    if math.random() >= dt / t then return false end
    level:setCellType(x, y, T.ICE)
    return true
end

-- src/water.lua, for a sprayed drop: below zero it falls as a snowflake
-- (a puff that settles as snow, src/effects.lua). Returns true if it did.
function Frost.spray(level, x, y)
    if not Frost.cold(level) then return false end
    level:setCellType(x, y, T.EMPTY)
    table.insert(require("src.collision").sandToConvert, {
        x = x, y = y, originalType = T.SNOW, shouldConvert = true,
        vx = math.random(-15, 15), vy = 20 + math.random(0, 30),
    })
    return true
end

function Frost.update(level, dt, ball)
    if not level or not (Frost.cold(level) or level.frost) then return end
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
