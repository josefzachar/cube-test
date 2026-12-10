-- src/bog.lua - The bog's air: the mud breathes. Bubbles rise in the mud
-- and the pools on screen, and every few seconds one lets out a puff of
-- bog gas (src/gas.lua) that rises and gathers under the ceilings - the
-- longer you take, the more gas hangs there for a fiery ball or a blast to
-- light. Fireflies blink over the floors. Only in the bog (level.theme "bog").
--
--   Bog.update(Game, dt)   every frame (src/game_update.lua)
--   Bog.draw(level)        bubbles, fireflies (level.lua)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Bog = {}

Bog.PUFF_EVERY = { 2, 4 }  -- s between puffs of gas
Bog.PUFFS = 120            -- puffs a level gives in all
Bog.BUBBLES = 24
Bog.FIREFLIES = 22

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

-- A mud cell on screen with air or water over it: x, y, and the first air row over it
local function mudSpot(level, tries)
    local x0, y0, x1, y1 = view(level)
    if x1 <= x0 or y1 <= y0 then return nil end
    for _ = 1, tries do
        local x, y = math.random(x0, x1), math.random(y0, y1)
        if level:getCellType(x, y) == T.MUD then
            local a = y - 1
            while level:getCellType(x, a) == T.WATER and a > y - 5 do a = a - 1 end
            if level:getCellType(x, a) == T.EMPTY then return x, y, a end
        end
    end
end

-- A ball lying in deep mud (at least Bog.DEEP cells of it) sinks: a cell
-- every Bog.SINK_EVERY s, down to Bog.SINK_MAX cells in (the mud closes
-- over the hole it leaves above)
Bog.DEEP = 3
Bog.SINK_EVERY = 0.6
Bog.SINK_MAX = 3
local function sink(level, ball, dt)
    if not (ball and ball.body and not ball.body:isDestroyed()) then state.sinkT = 0; return end
    local vx, vy = ball.body:getLinearVelocity()
    if vx * vx + vy * vy > 40 * 40 then state.sinkT, state.sunk = 0, 0; return end
    local bx, by = ball.body:getPosition()
    local gx, gy = math.floor(bx / CS), math.floor(by / CS)
    local below
    for k = 0, 3 do
        if level:getCellType(gx, gy + k) == T.MUD then below = gy + k; break end
    end
    if not below then state.sinkT = 0; return end
    for k = 0, Bog.DEEP - 1 do if level:getCellType(gx, below + k) ~= T.MUD then state.sinkT = 0; return end end
    if (state.sunk or 0) >= Bog.SINK_MAX then return end
    state.sinkT = (state.sinkT or 0) + dt
    if state.sinkT >= Bog.SINK_EVERY then
        state.sinkT = 0
        state.sunk = (state.sunk or 0) + 1
        -- the mud under it gives, and closes over where it was
        for dx = -1, 1 do
            if level:getCellType(gx + dx, below) == T.MUD then
                level:setCellType(gx + dx, below, T.EMPTY)
                if level:getCellType(gx + dx, below - 2) == T.EMPTY and dx ~= 0 then level:setCellType(gx + dx, below - 2, T.MUD) end
            end
        end
        ball.body:setAwake(true)
        state.bubbles[#state.bubbles + 1] = { x = bx, y = below * CS, life = 0.6, big = true }
    end
end

function Bog.update(Game, dt)
    local level = Game.level
    if not (level and level.theme == "bog") then return end
    if state.level ~= level then
        state = { level = level, t = 0, puff = Bog.PUFF_EVERY[1], left = Bog.PUFFS, bubbles = {}, flies = {} }
    end
    state.t = state.t + dt
    sink(level, Game.ball, dt)
    state.puff = state.puff - dt
    if state.puff <= 0 and state.left > 0 then
        local x, _, a = mudSpot(level, 200)
        if x then
            level:setCellType(x, a, T.GAS)
            state.left = state.left - 1
            for _ = 1, 3 do state.bubbles[#state.bubbles + 1] = { x = (x + math.random()) * CS, y = (a + 1) * CS, life = 0.5, big = true } end
        end
        state.puff = Bog.PUFF_EVERY[1] + math.random() * (Bog.PUFF_EVERY[2] - Bog.PUFF_EVERY[1])
    end
    -- small bubbles all the time
    if #state.bubbles < Bog.BUBBLES then
        local x, y, a = mudSpot(level, 10)
        if x then state.bubbles[#state.bubbles + 1] = { x = (x + math.random()) * CS, y = (a + 1) * CS, life = 0.3 + math.random() * 0.5 } end
    end
    local kept = {}
    for _, b in ipairs(state.bubbles) do
        b.life = b.life - dt
        b.y = b.y - 6 * dt
        if b.life > 0 then kept[#kept + 1] = b end
    end
    state.bubbles = kept
    -- fireflies: near the floors on screen, drifting, blinking
    local x0, y0, x1, y1 = view(level)
    while #state.flies < Bog.FIREFLIES and x1 > x0 do
        state.flies[#state.flies + 1] = { x = (x0 + math.random() * (x1 - x0)) * CS, y = (y0 + math.random() * (y1 - y0)) * CS,
                                          ph = math.random() * 6.28, life = 5 + math.random() * 8 }
    end
    local fl = {}
    for _, f in ipairs(state.flies) do
        f.life = f.life - dt
        f.x = f.x + math.sin(state.t * 0.8 + f.ph) * 14 * dt
        f.y = f.y + math.cos(state.t * 0.6 + f.ph * 1.3) * 9 * dt
        if f.life > 0 and level:getCellType(math.floor(f.x / CS), math.floor(f.y / CS)) == T.EMPTY then fl[#fl + 1] = f end
    end
    state.flies = fl
end

function Bog.draw(level)
    if not (level and level.theme == "bog" and state.level == level) then return end
    for _, b in ipairs(state.bubbles) do
        local s = b.big and 3 or 2
        love.graphics.setColor(0.75, 0.8, 0.55, math.min(1, b.life * 3) * 0.7)
        love.graphics.rectangle("line", math.floor(b.x / 2) * 2, math.floor(b.y / 2) * 2 - s, s, s)
    end
    for _, f in ipairs(state.flies) do
        local g = math.sin(state.t * 2.5 + f.ph)
        if g > 0.2 then
            love.graphics.setColor(0.85, 1, 0.35, (g - 0.2) * math.min(1, f.life))
            love.graphics.rectangle("fill", math.floor(f.x / 2) * 2, math.floor(f.y / 2) * 2, 2, 2)
        end
    end
end

return Bog
