-- src/drips.lua - The salt mine's rule: the ceilings drip. Every couple of
-- seconds a drop of water gathers under the rock on screen (a glint first)
-- and falls - real water: where it lands on rock salt it eats into it
-- (src/salt.lua), so the floors under the drips pit and wear away, and a
-- thin salt floor may give. Only in the salt mine (level.theme "salt").
--
--   Drips.update(Game, dt)   every frame (src/game_update.lua)
--   Drips.draw(level)        the glint of a gathering drop (level.lua)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Drips = {}

Drips.EVERY = { 0.8, 2 }   -- s between drops
Drips.GATHER = 0.7         -- s a drop hangs before it falls
Drips.TOTAL = 220          -- drops a level gives in all

local state = { level = nil }

local function view(level)
    local Camera = require("src.camera")
    local w, h = love.graphics.getDimensions()
    local s = GAME_SCALE or 1
    local cx, cy = (Camera.x or 0) / CS, (Camera.y or 0) / CS
    local hw, hh = w / s / CS / 2, h / s / CS / 2
    return math.max(1, math.floor(cx - hw)), math.max(1, math.floor(cy - hh)),
           math.min(level.width - 2, math.floor(cx + hw)), math.min(level.height - 2, math.floor(cy + hh))
end

-- A ceiling cell on screen (rock or salt over air)
local function ceiling(level, tries)
    local x0, y0, x1, y1 = view(level)
    if x1 <= x0 or y1 <= y0 then return nil end
    for _ = 1, tries do
        local x, y = math.random(x0, x1), math.random(y0, y1)
        local up = level:getCellType(x, y - 1)
        if level:getCellType(x, y) == T.EMPTY and (up == T.SALT or up == T.STONE) then return x, y end
    end
end

Drips.DRIPPER_EVERY = 1.1 -- s between a dripper's drops (a crack over one spot: level.drippers)

local function drippers(level, dt)
    for _, d in ipairs(level.drippers or {}) do
        d.t = (d.t or (d.x % 7) * 0.13) + dt
        if d.t >= Drips.DRIPPER_EVERY then
            d.t = d.t - Drips.DRIPPER_EVERY
            if level:getCellType(d.x, d.y) == T.EMPTY then level:setCellType(d.x, d.y, T.WATER) end
        end
    end
end

function Drips.update(Game, dt)
    local level = Game.level
    if level and level.drippers then drippers(level, dt) end
    if not (level and level.theme == "salt") then return end
    if state.level ~= level then state = { level = level, wait = Drips.EVERY[1], left = Drips.TOTAL, hanging = {} } end
    state.wait = state.wait - dt
    if state.wait <= 0 and state.left > 0 then
        local x, y = ceiling(level, 300)
        if x then state.hanging[#state.hanging + 1] = { x = x, y = y, t = 0 } end
        state.wait = Drips.EVERY[1] + math.random() * (Drips.EVERY[2] - Drips.EVERY[1])
    end
    local kept = {}
    for _, d in ipairs(state.hanging) do
        d.t = d.t + dt
        if d.t >= Drips.GATHER then
            if level:getCellType(d.x, d.y) == T.EMPTY then
                level:setCellType(d.x, d.y, T.WATER)
                state.left = state.left - 1
            end
        else
            kept[#kept + 1] = d
        end
    end
    state.hanging = kept
end

function Drips.draw(level)
    if not (level and level.theme == "salt" and state.level == level) then return end
    for _, d in ipairs(state.hanging) do
        local k = d.t / Drips.GATHER
        love.graphics.setColor(0.6, 0.8, 1, 0.4 + 0.5 * k)
        local s = k > 0.5 and 3 or 2
        love.graphics.rectangle("fill", (d.x + 0.5) * CS - s / 2, d.y * CS, s, s)
    end
end

return Drips
