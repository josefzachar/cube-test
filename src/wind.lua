-- src/wind.lua - The desert's wind (biome "desert"): now and then a gust
-- blows through the caves, one way for a couple of seconds. It lifts the
-- loose sand off the tops of the dunes and drops it further on (the dunes
-- creep, a way silts up or opens), it carries a ball in flight with it (a
-- ball at rest stays put: the aim isn't spoiled) and streaks of dust show
-- it coming. Between the gusts a little dust drifts in the air.
--
--   Wind.update(Game, dt)   every frame (src/game_update.lua)
--   Wind.draw(level)        in the world, over the cells (level.lua)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Wind = {}

Wind.CALM = { 7, 13 }      -- s between gusts
Wind.GUST = 2.6            -- s a gust lasts (it rises and falls)
Wind.WARN = 1.0            -- s of streaks before it blows
Wind.PUSH = 260            -- px/s^2 on a ball in flight at the gust's top
Wind.LIFT_SAMPLES = 600    -- cells looked at a frame at the gust's top (round the view)
Wind.LIFT_CHANCE = 0.8     -- a sand grain on top, free to go: blown this often
Wind.STREAKS = 70

local state = { level = nil }

local function reset(level)
    state = { level = level, t = 0, calm = Wind.CALM[1] + math.random() * (Wind.CALM[2] - Wind.CALM[1]),
              gust = nil, dir = math.random() < 0.5 and -1 or 1, streaks = {}, motes = {} }
end

function Wind.active(level) return level and level.theme == "desert" end

-- How hard it blows now, 0..1 (rises over the first third, falls over the last)
function Wind.strength()
    local g = state.gust
    if not g or g < 0 then return 0 end
    local k = g / Wind.GUST
    if k < 0.3 then return k / 0.3 end
    if k > 0.65 then return math.max(0, (1 - k) / 0.35) end
    return 1
end
function Wind.dir() return state.dir end

-- The part of the world on screen, in cells (a margin round it)
local function view(level)
    local Camera = require("src.camera")
    local w, h = love.graphics.getDimensions()
    local s = GAME_SCALE or 1
    local cx, cy = (Camera.x or 0) / CS, (Camera.y or 0) / CS
    local hw, hh = w / s / CS / 2 + 10, h / s / CS / 2 + 10
    return math.max(1, math.floor(cx - hw)), math.max(1, math.floor(cy - hh)),
           math.min(level.width - 2, math.floor(cx + hw)), math.min(level.height - 2, math.floor(cy + hh))
end

local function lift(level, n, dir)
    local x0, y0, x1, y1 = view(level)
    if x1 <= x0 or y1 <= y0 then return end
    for _ = 1, n do
        local x, y = math.random(x0, x1), math.random(y0, y1)
        local top = level:getCellType(x, y - 1) == T.EMPTY
        local face = not top and level:getCellType(x + dir, y) == T.EMPTY -- (a drift's face: blown off sideways)
        if face and level:getCellType(x, y) == T.SAND and math.random() < Wind.LIFT_CHANCE * 0.5 then
            level:setCellType(x, y, T.EMPTY)
            level:setCellType(x + dir, y, T.SAND)
        elseif top and level:getCellType(x, y) == T.SAND and math.random() < Wind.LIFT_CHANCE then
            -- up and on with the wind, as far as it is free (1-4 cells on, a
            -- row or two up: it falls on its own further on)
            local ty = y - ((math.random() < 0.4) and 2 or 1)
            if level:getCellType(x, ty) ~= T.EMPTY then ty = y - 1 end
            local tx
            for k = 1, math.random(1, 4) do
                if level:getCellType(x + dir * k, ty) ~= T.EMPTY then break end
                tx = x + dir * k
            end
            if tx then
                level:setCellType(x, y, T.EMPTY)
                level:setCellType(tx, ty, T.SAND)
            end
        end
    end
end

function Wind.update(Game, dt)
    local level = Game.level
    if not Wind.active(level) then return end
    if state.level ~= level then reset(level) end
    state.t = state.t + dt
    if state.gust then
        state.gust = state.gust + dt
        if state.gust >= Wind.GUST then
            state.gust = nil
            state.calm = Wind.CALM[1] + math.random() * (Wind.CALM[2] - Wind.CALM[1])
            -- (it mostly keeps its way, now and then it turns)
            if math.random() < 0.3 then state.dir = -state.dir end
        end
    else
        state.calm = state.calm - dt
        if state.calm <= 0 then state.gust = -Wind.WARN end -- (streaks first, then it blows)
    end
    local s = Wind.strength()
    if s > 0 then
        lift(level, math.floor(Wind.LIFT_SAMPLES * s * math.min(1, dt * 60) + 0.5), state.dir)
        local ball = Game.ball
        if ball and ball.body and not ball.body:isDestroyed() and ball.isLaunched then
            local vx, vy = ball.body:getLinearVelocity()
            if vx * vx + vy * vy > 30 * 30 then
                local m = ball.body:getMass()
                ball.body:applyForce(state.dir * Wind.PUSH * s * m, 0)
            end
        end
    end
    -- streaks: while it blows and just before
    local x0, y0, x1, y1 = view(level)
    local want = state.gust and math.floor(Wind.STREAKS * math.max(0.25, s)) or 0
    for _ = 1, 3 do
        if #state.streaks < want then
            state.streaks[#state.streaks + 1] = {
                x = (state.dir > 0 and x0 or x1) * CS + (math.random() - 0.5) * 200,
                y = (y0 + math.random() * (y1 - y0)) * CS, len = 12 + math.random() * 30,
                v = 500 + math.random() * 400, a = 0.15 + math.random() * 0.25 }
        end
    end
    local kept = {}
    for _, st in ipairs(state.streaks) do
        st.x = st.x + state.dir * st.v * dt
        if st.x > (x0 - 5) * CS and st.x < (x1 + 5) * CS and (state.gust or st.fade) then kept[#kept + 1] = st
        elseif not state.gust and not st.fade then st.fade = 0.4; kept[#kept + 1] = st end
        if st.fade then st.fade = st.fade - dt end
    end
    local k2 = {}
    for _, st in ipairs(kept) do if not st.fade or st.fade > 0 then k2[#k2 + 1] = st end end
    state.streaks = k2
    -- dust motes in the air, always: drifting, the wind takes them along
    while #state.motes < 40 do
        state.motes[#state.motes + 1] = { x = (x0 + math.random() * (x1 - x0)) * CS, y = (y0 + math.random() * (y1 - y0)) * CS,
                                          ph = math.random() * 6.28, life = 4 + math.random() * 6 }
    end
    local motes = {}
    for _, m in ipairs(state.motes) do
        m.life = m.life - dt
        m.x = m.x + (8 + s * 420) * state.dir * dt + math.sin(state.t * 0.7 + m.ph) * 6 * dt
        m.y = m.y + math.cos(state.t * 0.5 + m.ph) * 5 * dt
        if m.life > 0 and level:getCellType(math.floor(m.x / CS), math.floor(m.y / CS)) == T.EMPTY then motes[#motes + 1] = m end
    end
    state.motes = motes
end

function Wind.draw(level)
    if not Wind.active(level) or state.level ~= level then return end
    local P = 3
    for _, m in ipairs(state.motes) do
        local a = math.min(1, m.life) * 0.35
        love.graphics.setColor(0.95, 0.85, 0.6, a)
        love.graphics.rectangle("fill", math.floor(m.x / P) * P, math.floor(m.y / P) * P, P, P)
    end
    local s = math.max(Wind.strength(), state.gust and 0.35 or 0)
    for _, st in ipairs(state.streaks) do
        local a = st.a * s * (st.fade and math.max(0, st.fade / 0.4) or 1)
        love.graphics.setColor(0.95, 0.88, 0.7, a)
        love.graphics.rectangle("fill", math.floor((st.x - (state.dir > 0 and st.len or 0)) / P) * P, math.floor(st.y / P) * P,
                                math.floor(st.len / P) * P, P)
    end
end

return Wind
