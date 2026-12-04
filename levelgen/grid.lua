-- levelgen/grid.lua - Flat cell grid and the graph helpers the generator needs
--
-- Cells are stored in a flat array: index = y * w + x + 1 (x, y are 0-based,
-- same as the game's level coordinates). Values are cell types from
-- src/cell_types.lua.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Grid = {}
Grid.__index = Grid

function Grid.new(w, h, fill)
    local self = setmetatable({ w = w, h = h, cells = {} }, Grid)
    fill = fill or T.EMPTY
    for i = 1, w * h do self.cells[i] = fill end
    return self
end

function Grid:clone()
    local g = setmetatable({ w = self.w, h = self.h, cells = {} }, Grid)
    for i = 1, #self.cells do g.cells[i] = self.cells[i] end
    return g
end

function Grid:inBounds(x, y)
    return x >= 0 and y >= 0 and x < self.w and y < self.h
end

function Grid:get(x, y)
    if x < 0 or y < 0 or x >= self.w or y >= self.h then return nil end
    return self.cells[y * self.w + x + 1]
end

function Grid:set(x, y, t)
    if x < 0 or y < 0 or x >= self.w or y >= self.h then return end
    self.cells[y * self.w + x + 1] = t
end

-- Cells the ball can travel through
local PASSABLE = {
    [T.EMPTY] = true, [T.WATER] = true, [T.SPRAY_WATER] = true, [T.WIN_HOLE] = true,
    [T.LAVA] = true, [T.NUGGET] = true, [T.FIRE] = true, [T.SMOKE] = true, [T.VISUAL_SAND] = true, [T.VISUAL_DIRT] = true,
    [T.GAS] = true,
}
Grid.PASSABLE = PASSABLE

function Grid:isSolid(x, y)
    local t = self:get(x, y)
    return t ~= nil and not PASSABLE[t]
end

function Grid:isPassable(x, y)
    local t = self:get(x, y)
    return t ~= nil and PASSABLE[t] == true
end

-- Breadth-first distance field over cells accepted by `pass(t)`, from the given
-- sources ({x, y} list). Returns a flat array of distances (nil = unreachable)
-- and a parent array for path reconstruction. 8-connected, but diagonal moves
-- need both orthogonal neighbours open so paths don't squeeze between corners.
function Grid:distanceField(sources, pass)
    local w, h, cells = self.w, self.h, self.cells
    pass = pass or function(t) return PASSABLE[t] end
    local dist, parent = {}, {}
    local qx, qy, head, tail = {}, {}, 1, 0
    for _, s in ipairs(sources) do
        local i = s.y * w + s.x + 1
        if dist[i] == nil then
            dist[i] = 0
            tail = tail + 1; qx[tail], qy[tail] = s.x, s.y
        end
    end
    while head <= tail do
        local x, y = qx[head], qy[head]; head = head + 1
        local i = y * w + x + 1
        local d = dist[i] + 1
        for dy = -1, 1 do
            for dx = -1, 1 do
                if dx ~= 0 or dy ~= 0 then
                    local nx, ny = x + dx, y + dy
                    if nx >= 0 and ny >= 0 and nx < w and ny < h then
                        local ni = ny * w + nx + 1
                        if dist[ni] == nil and pass(cells[ni]) then
                            local ok = true
                            if dx ~= 0 and dy ~= 0 then
                                ok = pass(cells[y * w + nx + 1]) and pass(cells[ny * w + x + 1])
                            end
                            if ok then
                                dist[ni] = d
                                parent[ni] = i
                                tail = tail + 1; qx[tail], qy[tail] = nx, ny
                            end
                        end
                    end
                end
            end
        end
    end
    return dist, parent
end

-- Connected components of cells matching `match(t)` (4-connected).
-- Returns a label array and a list of components {size, cells = {indices}}.
function Grid:components(match)
    local w, h, cells = self.w, self.h, self.cells
    local label, comps = {}, {}
    for start = 1, w * h do
        if label[start] == nil and match(cells[start]) then
            local id = #comps + 1
            local list = { start }
            label[start] = id
            local head = 1
            while head <= #list do
                local i = list[head]; head = head + 1
                local x, y = (i - 1) % w, math.floor((i - 1) / w)
                if x > 0 and label[i - 1] == nil and match(cells[i - 1]) then
                    label[i - 1] = id; list[#list + 1] = i - 1
                end
                if x < w - 1 and label[i + 1] == nil and match(cells[i + 1]) then
                    label[i + 1] = id; list[#list + 1] = i + 1
                end
                if y > 0 and label[i - w] == nil and match(cells[i - w]) then
                    label[i - w] = id; list[#list + 1] = i - w
                end
                if y < h - 1 and label[i + w] == nil and match(cells[i + w]) then
                    label[i + w] = id; list[#list + 1] = i + w
                end
            end
            comps[id] = { size = #list, cells = list }
        end
    end
    return label, comps
end

-- Distance of every solid cell to the nearest passable cell (4-connected).
-- Surface cells have depth 1.
function Grid:depthField()
    local w, h, cells = self.w, self.h, self.cells
    local depth = {}
    local q, head = {}, 1
    for i = 1, w * h do
        if PASSABLE[cells[i]] then
            depth[i] = 0
            q[#q + 1] = i
        end
    end
    while head <= #q do
        local i = q[head]; head = head + 1
        local x, y = (i - 1) % w, math.floor((i - 1) / w)
        local d = depth[i] + 1
        if x > 0 and depth[i - 1] == nil then depth[i - 1] = d; q[#q + 1] = i - 1 end
        if x < w - 1 and depth[i + 1] == nil then depth[i + 1] = d; q[#q + 1] = i + 1 end
        if y > 0 and depth[i - w] == nil then depth[i - w] = d; q[#q + 1] = i - w end
        if y < h - 1 and depth[i + w] == nil then depth[i + w] = d; q[#q + 1] = i + w end
    end
    return depth
end

-- Places where the ball can rest: a passable cell with solid ground directly
-- below and `headroom` passable cells above. Returns a list of {x, y, groundY}.
function Grid:standSpots(headroom)
    headroom = headroom or 2
    local spots = {}
    for y = 1, self.h - 2 do
        for x = 1, self.w - 2 do
            if self:get(x, y) == T.EMPTY and self:isSolid(x, y + 1) then
                local ok = true
                for k = 1, headroom do
                    if self:get(x, y - k) ~= T.EMPTY then ok = false; break end
                end
                if ok then spots[#spots + 1] = { x = x, y = y, groundY = y + 1 } end
            end
        end
    end
    return spots
end

return Grid
