-- src/powder.lua - Gunpowder (T.POWDER): dark loose grains, a fuse. It
-- falls and piles like loose gold (no body: the ball goes through a trail
-- of it), and fire runs along it fast - a line of it on the floor carries
-- a flame to what stands at its end (a barrel goes off). Lit by fire, lava,
-- a blast, a hot ball (the fiery coating, a burning ball: src/balls/props.lua
-- Props.heat; its lava trail lights it as lava). Wet - water touching it -
-- it won't burn. A heap lying loose just flares up.

local CellTypes = require("src.cell_types")
local Events = require("src.events")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Powder = {}

Powder.SPREAD_CHANCE = 0.5 -- per step: a burning grain lights a grain next to it (~30 cells a second)
Powder.FLAME_LIFE = 0.35   -- s a lit grain burns

local EMPTY, POWDER = T.EMPTY, T.POWDER
local SINK = { [T.WATER] = true, [T.SPRAY_WATER] = true }
local WET = { [T.WATER] = true, [T.SPRAY_WATER] = true, [T.MUD] = true }

local function moveTo(level, x, y, nx, ny)
    local t = level:getCellType(nx, ny)
    level:setCellType(x, y, SINK[t] and t or EMPTY)
    level:setCellType(nx, ny, POWDER)
    return true
end

function Powder.update(cell, dt, level)
    local x, y = cell.x, cell.y
    if y >= level.height - 1 then return false end
    local below = level:getCellType(x, y + 1)
    if below == T.LAVA then return Powder.ignite(level, x, y) end
    if below == EMPTY or SINK[below] then return moveTo(level, x, y, x, y + 1) end
    local l = x > 0 and level:getCellType(x - 1, y + 1)
    local r = x < level.width - 1 and level:getCellType(x + 1, y + 1)
    local lOpen = l == EMPTY or SINK[l]
    local rOpen = r == EMPTY or SINK[r]
    if lOpen and rOpen then
        if math.random() < 0.5 then return moveTo(level, x, y, x - 1, y + 1) end
        return moveTo(level, x, y, x + 1, y + 1)
    elseif lOpen then return moveTo(level, x, y, x - 1, y + 1)
    elseif rOpen then return moveTo(level, x, y, x + 1, y + 1) end
    return false
end

-- Is the powder at (x, y) wet (water or mud touching it)?
function Powder.wet(level, x, y)
    for dy = -1, 1 do
        for dx = -1, 1 do
            if WET[level:getCellType(x + dx, y + dy)] then return true end
        end
    end
    return false
end

-- Light the powder at (x, y): it becomes a short flame that lights the
-- grains next to it (src/fire.lua) and sets off a barrel it touches.
-- Returns true if it caught.
function Powder.ignite(level, x, y)
    if level:getCellType(x, y) ~= POWDER or Powder.wet(level, x, y) then return false end
    local Fire = require("src.fire")
    Fire.createFire(level, x, y)
    local f = Fire.fireCells[Fire.key(x, y)]
    if f then f.lifetime, f.powder, f.hold = Powder.FLAME_LIFE, true, Powder.FLAME_LIFE end
    level:wakeRect(x - 1, y - 1, x + 1, y + 1)
    -- a barrel at the end of the fuse
    local px, py = (x + 0.5) * CS, (y + 0.5) * CS
    for _, b in ipairs(level.barrels or {}) do
        if b.body and not b.exploded then
            local bx, by = b.body:getPosition()
            local Barrel = require("src.barrel")
            if math.abs(bx - px) < Barrel.WIDTH / 2 + CS * 1.5 and math.abs(by - py) < Barrel.HEIGHT / 2 + CS * 1.5 then
                b.armed, b.pendingExplosion = true, true
            end
        end
    end
    Events.emit("powder_burned")
    return true
end

-- Light any powder within r cells of (gx, gy) (a blast)
function Powder.igniteAround(level, gx, gy, r)
    require("src.beam").igniteAround(level, gx, gy, r) -- (timber catches too: src/beam.lua)
    local bucket = level.cellsByType and level.cellsByType[POWDER]
    if not bucket or next(bucket) == nil then return end
    for dy = -r, r do
        for dx = -r, r do
            if dx * dx + dy * dy <= r * r then Powder.ignite(level, gx + dx, gy + dy) end
        end
    end
end

return Powder
