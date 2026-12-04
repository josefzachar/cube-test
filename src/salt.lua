-- src/salt.lua - Rock salt (biome "salt", the salt mine): hard like rock,
-- but water dissolves it. A water cell touching salt eats a cell of it now
-- and then and is used up doing it (about two cells of salt each), so
-- water - a barrel, a burst of the water ball, a pond let out - digs its way
-- through salt walls.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Salt = {}

Salt.DISSOLVE_CHANCE = 0.08  -- per water update: dissolve a salt neighbour
Salt.USE_UP_CHANCE = 0.5     -- ... and the water is used up

local SIDES = { { 0, 1 }, { -1, 0 }, { 1, 0 }, { 0, -1 } }

-- The water at (x, y) dissolves salt next to it. Returns true if it did.
function Salt.dissolve(level, x, y)
    for _, d in ipairs(SIDES) do
        local nx, ny = x + d[1], y + d[2]
        if level:getCellType(nx, ny) == T.SALT then
            if math.random() < Salt.DISSOLVE_CHANCE then
                level:setCellType(nx, ny, T.EMPTY)
                if math.random() < Salt.USE_UP_CHANCE then level:setCellType(x, y, T.EMPTY) end
                require("src.events").emit("salt_dissolved")
                return true
            end
            level:wakeRect(x, y, x, y) -- (keep at it)
        end
    end
    return false
end

return Salt
