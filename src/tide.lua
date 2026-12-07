-- src/tide.lua - A rising tide: in some rooms water or lava rises a couple
-- of rows with every shot the player takes (levelgen/rooms.lua, "rising
-- chamber"). It ticks by shots, not by seconds: no hurry while aiming, but
-- every shot costs. A floating ball rides it up (wood on water, pumice on
-- lava), a sinking one has to climb before it's caught.
--
-- level.tides = { {x0, x1, top, max, rate, kind}, ... } in cells:
--   top   the liquid's surface row now (it fills rows above it)
--   max   the highest row it ever fills (it never spills over the exit)
--   rate  rows a shot
-- A dashed line on the wall shows where it will stand after the next shot.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Tide = {}

local KINDS = { water = T.WATER, lava = T.LAVA }

function Tide.load(list)
    local out = {}
    for _, t in ipairs(list or {}) do
        if t.x0 and t.x1 and t.top and t.max then
            out[#out + 1] = { x0 = t.x0, x1 = t.x1, top = t.top, max = t.max, rate = t.rate or 2,
                              kind = KINDS[t.kind] and t.kind or "water" }
        end
    end
    return out
end

-- Fill one row of the tide with its liquid (only where it's open)
local function fillRow(level, t, y)
    local liquid = KINDS[t.kind]
    for x = t.x0, t.x1 do
        local c = level:getCellType(x, y)
        if c == T.EMPTY or c == T.SMOKE or c == T.GAS then level:setCellType(x, y, liquid) end
    end
    level:wakeRect(t.x0 - 2, y - 2, t.x1 + 2, y + 2)
end

-- Raise every tide by `shots` shots' worth
function Tide.rise(level, shots)
    for _, t in ipairs(level.tides or {}) do
        for _ = 1, shots * t.rate do
            if t.top - 1 < t.max then break end
            t.top = t.top - 1
            fillRow(level, t, t.top)
        end
    end
    if shots > 0 and level.tides and #level.tides > 0 then require("src.events").emit("tide_rose") end
end

-- Every frame: a shot taken since the last frame (Game.attempts went up,
-- penalty shots too) raises the tides
function Tide.update(Game)
    local level = Game.level
    if not (level and level.tides and #level.tides > 0) then return end
    local n = Game.attempts or 0
    if level.tideShots == nil then level.tideShots = n end
    if n > level.tideShots then
        Tide.rise(level, n - level.tideShots)
        level.tideShots = n
    elseif n < level.tideShots then
        level.tideShots = n -- (a restart)
    end
end

-- The mark on the wall: where the liquid will stand after the next shot
function Tide.draw(level)
    for _, t in ipairs(level.tides or {}) do
        local next = math.max(t.max, t.top - t.rate)
        if next < t.top then
            local y = next * CS
            if t.kind == "lava" then love.graphics.setColor(1, 0.45, 0.1, 0.8) else love.graphics.setColor(0.6, 0.85, 1, 0.8) end
            for x = t.x0 * CS, (t.x1 + 1) * CS - 1, 10 do love.graphics.rectangle("fill", x, y - 1, 6, 2) end
        end
    end
end

return Tide
