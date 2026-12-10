-- src/snowfall.lua - The ice caves' air: flakes drifting slowly down,
-- swaying, gone where they touch something. Purely visual.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Snowfall = {}

Snowfall.FLAKES = 60

local state = { level = nil, flakes = {}, t = 0 }

local function view(level)
    local Camera = require("src.camera")
    local w, h = love.graphics.getDimensions()
    local s = GAME_SCALE or 1
    local hw, hh = w / s / 2 + 40, h / s / 2 + 40
    return (Camera.x or 0) - hw, (Camera.y or 0) - hh, (Camera.x or 0) + hw, (Camera.y or 0) + hh
end

function Snowfall.update(level, dt)
    if not (level and level.theme == "ice") then return end
    if state.level ~= level then state = { level = level, flakes = {}, t = 0 } end
    state.t = state.t + dt
    local x0, y0, x1, y1 = view(level)
    while #state.flakes < Snowfall.FLAKES do
        state.flakes[#state.flakes + 1] = { x = x0 + math.random() * (x1 - x0), y = y0 + math.random() * (y1 - y0),
                                            v = 12 + math.random() * 20, ph = math.random() * 6.28 }
    end
    local kept = {}
    for _, f in ipairs(state.flakes) do
        f.y = f.y + f.v * dt
        f.x = f.x + math.sin(state.t * 0.9 + f.ph) * 10 * dt
        local t = level:getCellType(math.floor(f.x / CS), math.floor(f.y / CS))
        if t == T.EMPTY and f.y < y1 and f.x > x0 and f.x < x1 then kept[#kept + 1] = f end
    end
    state.flakes = kept
end

function Snowfall.draw(level)
    if not (level and level.theme == "ice" and state.level == level) then return end
    love.graphics.setColor(1, 1, 1, 0.55)
    for _, f in ipairs(state.flakes) do
        love.graphics.rectangle("fill", math.floor(f.x / 2) * 2, math.floor(f.y / 2) * 2, 2, 2)
    end
end

return Snowfall
