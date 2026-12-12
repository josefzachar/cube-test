-- src/eruption.lua - The fire caves' rule: the lava isn't still. Now and
-- then a pool of it on screen starts to bubble, and a moment later it
-- bursts: blobs of lava fly up and come down round it - a flame where one
-- lands, now and then a drop of lava that stays; one that hits the ball
-- heats it (src/balls/status.lua: wood burns, a fuse lights). Sparks rise
-- off the lava all the time, flames lick up off it. Only in the fire caves (level.theme
-- "volcanic").
--
--   Eruption.update(Game, dt)   every frame (src/game_update.lua)
--   Eruption.draw(level)        the bubbles, the blobs, the sparks (level.lua)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Eruption = {}

Eruption.CALM = { 3, 7 }     -- s between bursts
Eruption.BUBBLE = 0.9        -- s it bubbles before it bursts
Eruption.BLOBS = { 8, 14 }
Eruption.GRAVITY = 700       -- px/s^2
Eruption.STAY = 0.2          -- a blob that lands stays as lava this often
Eruption.SPARKS = 30
Eruption.LICKS = 6           -- flames a second off the lava on screen

local state = { level = nil }

local function reset(level)
    state = { level = level, calm = Eruption.CALM[1], spot = nil, bubble = 0, blobs = {}, sparks = {}, t = 0 }
end

local function view(level)
    local Camera = require("src.camera")
    local w, h = love.graphics.getDimensions()
    local s = GAME_SCALE or 1
    local cx, cy = (Camera.x or 0) / CS, (Camera.y or 0) / CS
    local hw, hh = w / s / CS / 2, h / s / CS / 2
    return math.max(1, math.floor(cx - hw)), math.max(1, math.floor(cy - hh)),
           math.min(level.width - 2, math.floor(cx + hw)), math.min(level.height - 2, math.floor(cy + hh))
end

-- A lava cell with air over it, on screen (nil if none found)
local function surface(level, tries)
    local x0, y0, x1, y1 = view(level)
    if x1 <= x0 or y1 <= y0 then return nil end
    for _ = 1, tries do
        local x, y = math.random(x0, x1), math.random(y0, y1)
        if level:getCellType(x, y) == T.LAVA and level:getCellType(x, y - 1) == T.EMPTY then return x, y end
    end
end

local function burst(level, x, y)
    local n = math.random(Eruption.BLOBS[1], Eruption.BLOBS[2])
    for _ = 1, n do
        state.blobs[#state.blobs + 1] = { x = (x + 0.5) * CS, y = (y - 0.5) * CS,
            vx = (math.random() - 0.5) * 320, vy = -(320 + math.random() * 380) }
    end
    local Sound = require("src.sound")
    if Sound.play then pcall(Sound.play, "explosion", 0.25, 1.6) end
end

function Eruption.update(Game, dt)
    local level = Game.level
    if not (level and level.theme == "volcanic") then return end
    if state.level ~= level then reset(level) end
    state.t = state.t + dt
    if state.spot then
        state.bubble = state.bubble + dt
        if state.bubble >= Eruption.BUBBLE then
            if level:getCellType(state.spot[1], state.spot[2]) == T.LAVA then burst(level, state.spot[1], state.spot[2]) end
            state.spot, state.calm = nil, Eruption.CALM[1] + math.random() * (Eruption.CALM[2] - Eruption.CALM[1])
        end
    else
        state.calm = state.calm - dt
        if state.calm <= 0 then
            local x, y = surface(level, 500)
            if x then state.spot, state.bubble = { x, y }, 0
            else state.calm = 1 end -- (no lava on screen: look again in a second)
        end
    end
    -- the blobs: fly, land
    local ball = Game.ball
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    local kept = {}
    for _, b in ipairs(state.blobs) do
        b.vy = b.vy + Eruption.GRAVITY * dt
        local nx, ny = b.x + b.vx * dt, b.y + b.vy * dt
        local gx, gy = math.floor(nx / CS), math.floor(ny / CS)
        local t = level:getCellType(gx, gy)
        local hitBall = bx and (nx - bx) ^ 2 + (ny - by) ^ 2 < 14 * 14
        if hitBall then
            require("src.balls.status").blastHeat(ball, nx, ny, 10)
        elseif t == nil then
            -- (out of the world: gone)
        elseif t ~= T.EMPTY and t ~= T.FIRE and t ~= T.SMOKE then
            -- landed: in the air cell it came from, a flame or (now and then) lava
            local ax, ay = math.floor(b.x / CS), math.floor(b.y / CS)
            if level:getCellType(ax, ay) == T.EMPTY and t ~= T.LAVA then
                if math.random() < Eruption.STAY then level:setCellType(ax, ay, T.LAVA)
                else require("src.fire").createFire(level, ax, ay) end
            end
        else
            b.x, b.y = nx, ny
            kept[#kept + 1] = b
        end
    end
    state.blobs = kept
    -- flames licking up off the lava here and there (real fire: it lights
    -- what's over it - timber, gas, a wooden ball)
    state.lick = (state.lick or 0) + dt * Eruption.LICKS
    while state.lick >= 1 do
        state.lick = state.lick - 1
        local x, y = surface(level, 25)
        if x and level:getCellType(x, y - 1) == T.EMPTY then require("src.fire").createFire(level, x, y - 1) end
    end
    -- sparks off the lava on screen
    if #state.sparks < Eruption.SPARKS then
        local x, y = surface(level, 30)
        if x then
            state.sparks[#state.sparks + 1] = { x = (x + math.random()) * CS, y = y * CS, life = 1 + math.random() * 1.5,
                                                vx = (math.random() - 0.5) * 20, vy = -(25 + math.random() * 35) }
        end
    end
    local sk = {}
    for _, s in ipairs(state.sparks) do
        s.life = s.life - dt
        s.x, s.y = s.x + (s.vx + math.sin(state.t * 3 + s.y) * 8) * dt, s.y + s.vy * dt
        if s.life > 0 then sk[#sk + 1] = s end
    end
    state.sparks = sk
end

function Eruption.draw(level)
    if not (level and level.theme == "volcanic" and state.level == level) then return end
    local P = 3
    for _, s in ipairs(state.sparks) do
        love.graphics.setColor(1, 0.6 + 0.3 * math.min(1, s.life), 0.2, math.min(1, s.life) * 0.8)
        love.graphics.rectangle("fill", math.floor(s.x / 2) * 2, math.floor(s.y / 2) * 2, 2, 2)
    end
    if state.spot then
        -- bubbles over the spot: more as it nears the burst
        local k = state.bubble / Eruption.BUBBLE
        local x, y = (state.spot[1] + 0.5) * CS, state.spot[2] * CS
        for i = 1, math.floor(2 + k * 5) do
            local ox = math.sin(state.t * 9 + i * 2.1) * 8
            local oy = -((state.t * 30 + i * 7) % 12) * k
            love.graphics.setColor(1, 0.45 + 0.3 * k, 0.1, 0.9)
            love.graphics.rectangle("fill", math.floor((x + ox) / P) * P, math.floor((y + oy) / P) * P, P, P)
        end
    end
    for _, b in ipairs(state.blobs) do
        love.graphics.setColor(1, 0.4, 0.08, 1)
        love.graphics.rectangle("fill", math.floor(b.x / P) * P - P, math.floor(b.y / P) * P - P, P * 2, P * 2)
        love.graphics.setColor(1, 0.85, 0.3, 0.9)
        love.graphics.rectangle("fill", math.floor(b.x / P) * P - P, math.floor(b.y / P) * P - P, P, P)
    end
end

return Eruption
