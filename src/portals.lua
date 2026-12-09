-- src/portals.lua - A level's portals (WIN_HOLE cells). Most levels have one;
-- the first level of a run has one each way from the tee. Everything that
-- needs "the portal" (the vortex, the fall into it, the seeker's pull, the
-- hint, the light in the dark) asks for the one that matters: the nearest.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = 10

local Portals = {}

Portals.GAP = 6 -- (cells further apart than this are two portals)

-- Group cells {x, y} (grid) into portals: lists of cells
function Portals.group(cells)
    local groups = {}
    for _, c in ipairs(cells) do
        local home
        for _, g in ipairs(groups) do
            if math.abs(g.x - c.x) <= Portals.GAP and math.abs(g.y - c.y) <= Portals.GAP then home = g; break end
        end
        if not home then
            home = { x = c.x, y = c.y }
            groups[#groups + 1] = home
        end
        home[#home + 1] = c
    end
    return groups
end

-- Every portal's centre in pixels, { {x, y, n}, ... } (cached per level)
function Portals.list(level)
    if not level.portalsCache then
        local cells = {}
        for y = 0, level.height - 1 do
            local row = level.cells[y]
            if row then
                for x = 0, level.width - 1 do
                    if row[x] and row[x].type == T.WIN_HOLE then cells[#cells + 1] = { x = x, y = y } end
                end
            end
        end
        local list = {}
        for _, g in ipairs(Portals.group(cells)) do
            local sx, sy = 0, 0
            for _, c in ipairs(g) do sx, sy = sx + c.x, sy + c.y end
            list[#list + 1] = { (sx / #g + 0.5) * CS, (sy / #g + 0.5) * CS, #g }
        end
        level.portalsCache = list
    end
    return level.portalsCache
end

-- The portal nearest (px, py) in pixels (the first one when no point given)
function Portals.nearest(level, px, py)
    local best, bd
    for _, p in ipairs(Portals.list(level)) do
        local d = px and ((p[1] - px) ^ 2 + (p[2] - py) ^ 2) or 0
        if not bd or d < bd then best, bd = p, d end
    end
    return best
end

return Portals
