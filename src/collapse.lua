-- src/collapse.lua - What loses its hold falls (Noita does it with its rigid
-- bodies). Glass, ice, snow, rock salt and gold ore hold on only where they
-- touch something firm (rock, earth, sand, the edge of the map). Rock and
-- earth themselves never fall: they are the level's frame. When a cell next to them
-- goes (shattered, melted, blown away, dug out), the piece they belong to is
-- checked: if nothing firm holds it any more, it drops -
-- * a piece of glass / ice of MIN_BODY cells or more becomes a rigid body
--   (a boulder made of its cells, src/boulder.lua); a glass one that lands
--   hard shatters into shards
-- * smaller bits and all its snow fall as loose grains (snow settles as snow)
-- A piece bigger than MAX_PIECE cells is taken to hold (the check stays
-- cheap - it also stops at the first firm cell it finds, so a wall that
-- touches the rock is found to hold within a few cells).

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Collapse = {}

Collapse.MAX_PIECE = 4000 -- (was 400: the lab's glass pillar, 14 x 45 cells cut at the foot, stayed hanging)
-- (the glassworks is all glass: every crack flooded 4000 cells of it before
-- it gave up - 2-5 ms a frame. What comes loose there is a chunk a crack
-- cut out, a pane, a bridge - small; a bigger piece is the mass)
Collapse.MAX_PIECE_GLASSWORKS = 600
Collapse.MIN_BODY = 4

-- (timber too: a frame of beams and what it carries are held by the ground
-- the beams stand on - burn a beam away and what it held falls)
local LOOSE = { [T.GLASS] = true, [T.ICE] = true, [T.SNOW] = true, [T.SALT] = true, [T.GOLD] = true, [T.BEAM] = true }
-- what holds them up (anything else - air, water, lava, fire... - does not)
local FIRM = {
    [T.STONE] = true, [T.DIRT] = true, [T.TURF] = true, [T.MUD] = true, [T.PIPE] = true,
    [T.SAND] = true, [T.NUGGET] = true, [T.WIN_HOLE] = true,
}
Collapse.LOOSE, Collapse.FIRM = LOOSE, FIRM

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Flood the loose piece from (x, y). Returns its cells, or nil if it holds.
local function piece(level, x, y, state)
    local w, h, cells = level.width, level.height, level.cells
    local list, head = { { x, y } }, 1
    local seen = { [y * 65536 + x] = true }
    local held = false
    local max = level.theme == "glass" and Collapse.MAX_PIECE_GLASSWORKS or Collapse.MAX_PIECE
    while head <= #list do
        local c = list[head]; head = head + 1
        for _, d in ipairs(SIDES) do
            local nx, ny = c[1] + d[1], c[2] + d[2]
            if nx < 0 or ny < 0 or nx >= w or ny >= h then held = true; break end
            local t = cells[ny][nx].type
            local k = ny * 65536 + nx
            if FIRM[t] or state[k] == "held" then held = true; break end
            if LOOSE[t] and not seen[k] then
                seen[k] = true
                list[#list + 1] = { nx, ny }
                if #list > max then held = true; break end
            end
        end
        if held then break end
    end
    for k in pairs(seen) do state[k] = held and "held" or "falls" end
    if held then return nil end
    for _, c in ipairs(list) do c[3] = cells[c[2]][c[1]].type end
    return list
end

-- Drop a piece: rigid cells -> a boulder (or grains if too few), snow -> grains
local function drop(level, list)
    local Collision = require("src.collision")
    local rigid = {}
    local Beam = require("src.beam")
    for _, c in ipairs(list) do
        if c[3] ~= T.SNOW then rigid[#rigid + 1] = c end
        -- burning timber burns on in the piece (its time left goes with it)
        if c[3] == T.BEAM then
            local key = c[1] .. "," .. c[2]
            local b = Beam.burning[key]
            if b then c[4] = b.t; Beam.burning[key] = nil end
        end
    end
    local asBody = #rigid >= Collapse.MIN_BODY
    for _, c in ipairs(list) do
        level:setCellType(c[1], c[2], T.EMPTY)
        if c[3] == T.ICE and not asBody then
            level:setCellType(c[1], c[2], T.WATER) -- (a bit of ice drips away)
        elseif c[3] == T.GOLD and not asBody then
            level:setCellType(c[1], c[2], T.NUGGET) -- (a bit of ore: loose gold)
        elseif c[3] == T.SNOW or not asBody then
            table.insert(Collision.sandToConvert, {
                x = c[1], y = c[2], shouldConvert = true,
                originalType = c[3],
                vx = math.random(-30, 30), vy = 40 + math.random(0, 60),
            })
        end
    end
    if asBody then
        local Boulder = require("src.boulder")
        local b = Boulder.fromCells(level, rigid)
        level.boulders[#level.boulders + 1] = b
    end
    -- (how big and where: src/chaos.lua pays a big one the player brought down)
    local sx, sy = 0, 0
    for _, c in ipairs(list) do sx, sy = sx + c[1], sy + c[2] end
    require("src.events").emit("cave_in", { cells = #list, x = (sx / #list + 0.5) * CellTypes.SIZE, y = (sy / #list + 0.5) * CellTypes.SIZE })
end

-- Level:setCellType: the solid cell at (x, y) is gone - check its neighbours
-- (or a loose cell appeared there - check it)
function Collapse.note(level, x, y)
    local q = level.collapseQueue
    if not q then q = {}; level.collapseQueue = q end
    q[#q + 1] = x
    q[#q + 1] = y
end

-- Once a frame, outside the physics step (Level:update)
function Collapse.update(level)
    local q = level.collapseQueue
    if not q or #q == 0 then return 0 end
    level.collapseQueue = {}
    local state, dropped = {}, 0
    local cells = level.cells
    for i = 1, #q, 2 do
        local x, y = q[i], q[i + 1]
        -- (a loose cell that appeared there: does it hold?)
        if LOOSE[cells[y][x].type] and not state[y * 65536 + x] then
            local list = piece(level, x, y, state)
            if list then drop(level, list); dropped = dropped + 1 end
        end
        for _, d in ipairs(SIDES) do
            local nx, ny = x + d[1], y + d[2]
            if nx >= 0 and ny >= 0 and nx < level.width and ny < level.height
               and LOOSE[cells[ny][nx].type] and not state[ny * 65536 + nx] then
                local list = piece(level, nx, ny, state)
                if list then drop(level, list); dropped = dropped + 1 end
            end
        end
    end
    -- (dropping cells queued more checks: they are next frame's)
    return dropped
end

return Collapse
