-- levelgen/export.lua - Convert a generated level to the game's level JSON format

local json = require("src.json")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Export = {}

-- grid: the (settled) Grid to save; result: generator output; extra: fields to add
function Export.toTable(grid, result, extra)
    local cells = {}
    for y = 0, grid.h - 1 do
        local row
        for x = 0, grid.w - 1 do
            local t = grid.cells[y * grid.w + x + 1]
            if t ~= T.EMPTY then
                row = row or {}
                row[tostring(x)] = t
            end
        end
        if row then cells[tostring(y)] = row end
    end
    local data = {
        name = extra and extra.name or "generated",
        width = grid.w,
        height = grid.h,
        startX = result.start.x,
        startY = result.start.y,
        winHoleX = result.hole.x,
        winHoleY = result.hole.y,
        portals = result.portals and #result.portals > 1 and result.portals or nil, -- (all of them, when more than one)
        availableBalls = result.balls,
        boulders = result.boulders,
        barrels = result.barrels,
        chests = result.chests or {},
        coins = result.coins or {},
        carts = result.carts, flags = result.flags, sprinklers = result.sprinklers, pipes = result.pipes, -- (the sunken course, src/golfcourse.lua)
        vents = result.vents, -- (the bog, src/gas.lua)
        tides = result.tides,         -- (water / lava rising with every shot, src/tide.lua)
        sinks = result.sinks,         -- (sinkholes: src/sinkhole.lua)
        crusts = result.crusts,       -- (thin rock over lava: src/icecrack.lua)
        drippers = result.drippers,   -- (cracks dripping on one spot: src/drips.lua)
        glassBridges = result.glassBridges, -- (the glassworks' bridges, poured again: src/glassbridge.lua)
        logs = result.logs,           -- (floating logs and floes: src/boulder.lua Boulder.log)
        mushrooms = result.mushrooms, -- (the plain caves' mushrooms: src/mushrooms.lua)
        mineCarts = result.mineCarts, -- (the salt mine's carts: src/carts.lua - not the course's golf carts)
        avalanches = result.avalanches, -- (src/avalanche.lua)
        icicles = result.icicles,     -- (the ice caves' icicles that drop: src/icefall.lua)
        bats = result.bats, beetles = result.beetles, traders = result.traders, lizards = result.lizards, -- (src/creatures.lua)
        cells = cells,
    }
    for k, v in pairs(extra or {}) do data[k] = v end
    return data
end

function Export.toJSON(grid, result, extra)
    return json.encode(Export.toTable(grid, result, extra))
end

return Export
