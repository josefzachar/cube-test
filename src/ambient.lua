-- src/ambient.lua - Life in the cave: water drips from the ceilings and
-- splashes on the ground. Purely visual (no cells change).

local CellTypes = require("src.cell_types")

local Ambient = {}

local CS = CellTypes.SIZE
local T = CellTypes.TYPES
local DRIPS_PER_SECOND = 8
local MAX_DROPS = 60

local state = { level = nil, ceilings = nil, drops = {}, splashes = {}, timer = 0 }

local function scan(level)
    local list = {}
    for y = 1, level.height - 2 do
        local row, above = level.cells[y], level.cells[y - 1]
        for x = 0, level.width - 1 do
            local t, ta = row[x].type, above[x].type
            if t == T.EMPTY and (ta == T.STONE or ta == T.DIRT) then list[#list + 1] = { x, y } end
        end
    end
    return list
end

function Ambient.update(dt, level)
    if not level then return end
    if state.level ~= level then
        state.level, state.ceilings, state.drops, state.splashes = level, scan(level), {}, {}
    end
    local ceilings = state.ceilings
    state.timer = state.timer + dt
    local every = 1 / DRIPS_PER_SECOND
    while state.timer >= every do
        state.timer = state.timer - every
        if #ceilings > 0 and #state.drops < MAX_DROPS then
            local c = ceilings[math.random(1, #ceilings)]
            state.drops[#state.drops + 1] = { x = (c[1] + 0.5) * CS, y = c[2] * CS, vy = 0, wait = math.random() * 1.5 }
        end
    end
    for i = #state.drops, 1, -1 do
        local d = state.drops[i]
        if d.wait > 0 then
            d.wait = d.wait - dt -- (a drop swells on the ceiling first)
        else
            d.vy = d.vy + 600 * dt
            d.y = d.y + d.vy * dt
            local gx, gy = math.floor(d.x / CS), math.floor(d.y / CS)
            local t = level:getCellType(gx, gy)
            if t ~= T.EMPTY and t ~= T.SMOKE then
                table.remove(state.drops, i)
                for k = 1, 3 do
                    state.splashes[#state.splashes + 1] = { x = d.x, y = gy * CS - 1, vx = (k - 2) * 30 + math.random(-10, 10),
                                                             vy = -60 - math.random() * 40, life = 0.35 }
                end
            elseif d.y > level.height * CS then
                table.remove(state.drops, i)
            end
        end
    end
    for i = #state.splashes, 1, -1 do
        local s = state.splashes[i]
        s.life = s.life - dt
        s.vy = s.vy + 500 * dt
        s.x, s.y = s.x + s.vx * dt, s.y + s.vy * dt
        if s.life <= 0 then table.remove(state.splashes, i) end
    end
end

-- World space
-- (half-cell pixels, snapped to their grid, like the rest of the world)
local P = CS / 2
local function snap(v) return math.floor(v / P) * P end
function Ambient.draw()
    for _, d in ipairs(state.drops) do
        local a = d.wait > 0 and (1 - d.wait / 1.5) * 0.5 or 0.6
        love.graphics.setColor(0.55, 0.75, 1, a)
        love.graphics.rectangle("fill", snap(d.x - P / 2), snap(d.y), P, P)
    end
    for _, s in ipairs(state.splashes) do
        love.graphics.setColor(0.6, 0.8, 1, s.life / 0.35 * 0.6)
        love.graphics.rectangle("fill", snap(s.x), snap(s.y), P, P)
    end
end

return Ambient
