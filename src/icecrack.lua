-- src/icecrack.lua - The ice caves' rule: thin ice won't hold a ball for
-- long. Ice at most Icecrack.THIN cells thick with water or air under it (a
-- frozen pond, a crust over a hollow) cracks under a ball lying on it -
-- cracks show and spread - and after Icecrack.HOLD seconds it gives: the
-- ice under the ball breaks away and the ball goes through. Ice glazing the
-- rock (rock under it) holds. Only in the ice caves (level.theme "ice").
--
--   Icecrack.update(Game, dt)   every frame (src/game_update.lua)
--   Icecrack.draw(level)        the cracks (level.lua)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Icecrack = {}

Icecrack.THIN = 2      -- cells of ice at most, with water or air under it
Icecrack.HOLD = 1.6    -- s it holds a ball lying on it
Icecrack.SLOW = 50     -- px/s: slower than this the ball lies on it

local state = { level = nil, t = 0, cells = nil }

-- The ice cell at (x, y) is thin: a short run of ice down to water or air
local function thin(level, x, y)
    if level:getCellType(x, y) ~= T.ICE then return false end
    local n = 1
    while n <= Icecrack.THIN do
        local t = level:getCellType(x, y + n)
        if t == T.WATER or t == T.EMPTY or t == T.SPRAY_WATER then return true end
        if t ~= T.ICE then return false end
        n = n + 1
    end
    return false
end

-- The thin ice cells under the ball (the row it lies on, 3 wide)
local function under(level, ball)
    local bx, by = ball.body:getPosition()
    local gx, gy = math.floor(bx / CS), math.floor(by / CS)
    -- (the first solid row under its centre: what it lies on)
    for k = 0, 3 do
        local t = level:getCellType(gx, gy + k)
        if t ~= T.EMPTY and t ~= T.WATER then gy = gy + k; break end
    end
    local list = {}
    for dx = -1, 1 do
        if thin(level, gx + dx, gy) then list[#list + 1] = { gx + dx, gy } end
    end
    return list
end

function Icecrack.update(Game, dt)
    local level, ball = Game.level, Game.ball
    if not (level and level.theme == "ice") then return end
    if state.level ~= level then state = { level = level, t = 0 } end
    if not (ball and ball.body and not ball.body:isDestroyed()) then state.t = 0; return end
    local vx, vy = ball.body:getLinearVelocity()
    local cells = (vx * vx + vy * vy < Icecrack.SLOW ^ 2) and under(level, ball) or {}
    if #cells == 0 then state.t, state.cells = 0, nil; return end
    state.t, state.cells = state.t + dt, cells
    if state.t >= Icecrack.HOLD then
        -- it gives: the thin ice under it breaks away, down to what's under it
        for _, c in ipairs(cells) do
            local y = c[2]
            while level:getCellType(c[1], y) == T.ICE do
                level:setCellType(c[1], y, T.EMPTY)
                y = y + 1
            end
            for _, dx in ipairs({ -2, 2 }) do -- (a little more round it)
                if thin(level, c[1] + dx, c[2]) then level:setCellType(c[1] + dx, c[2], T.EMPTY) end
            end
        end
        local Sound = require("src.sound")
        if Sound.play then pcall(Sound.play, "glass", 0.6, 1.4) end
        require("src.events").emit("ice_gave", { x = cells[1][1] * CS, y = cells[1][2] * CS })
        state.t, state.cells = 0, nil
        if ball.body then ball.body:setAwake(true) end
    end
end

function Icecrack.draw(level)
    if not (level and level.theme == "ice" and state.level == level and state.cells) then return end
    local k = math.min(1, state.t / Icecrack.HOLD)
    if k < 0.15 then return end
    love.graphics.setColor(1, 1, 1, 0.35 + 0.5 * k)
    local P = 2
    for _, c in ipairs(state.cells) do
        local x0, y0 = c[1] * CS, c[2] * CS
        -- a jagged crack per cell, longer as it goes
        local n = math.floor(2 + k * 4)
        local px, py = x0 + ((c[1] * 7) % 5) + 2, y0
        for s = 1, n do
            px = px + (((c[1] + s) * 13 + s) % 3 - 1) * P
            py = py + P
            love.graphics.rectangle("fill", px, py, P, P)
        end
    end
end

return Icecrack
