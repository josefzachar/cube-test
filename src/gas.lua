-- src/gas.lua - Bog gas (biome "bog", levelgen/themes.lua): it bubbles up
-- out of vents in the mud, rises, and gathers under ceilings. Fire, lava, a
-- blast or a fiery ball lights it: the flame runs through the whole cloud,
-- with small blasts here and there (they break sand and earth, push the
-- ball, set off barrels). It doesn't touch the ball otherwise.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Gas = {}

Gas.POP_CHANCE = 0.12      -- a burning gas cell makes a small blast now and then
Gas.FADE_CHANCE = 0.0006   -- free gas thins out slowly
Gas.VENT_EVERY = 0.9       -- seconds between bubbles from a vent
Gas.VENT_TOTAL = 90        -- bubbles a vent gives in all

local HOT = { [T.FIRE] = true, [T.LAVA] = true }

-- Light the gas at (x, y)
function Gas.ignite(level, x, y)
    if level:getCellType(x, y) ~= T.GAS then return false end
    require("src.fire").createFire(level, x, y)
    level:wakeRect(x - 3, y - 3, x + 3, y + 3) -- (the gas around catches next)
    if math.random() < Gas.POP_CHANCE then
        require("src.balls.props").smallBlast(level, (x + 0.5) * CellTypes.SIZE, (y + 0.5) * CellTypes.SIZE)
    end
    require("src.events").emit("gas_burned")
    return true
end

local function empty(level, x, y) return level:getCellType(x, y) == T.EMPTY end

function Gas.update(cell, dt, level)
    local x, y = cell.x, cell.y
    -- near fire or lava (2 cells: the flame jumps small gaps in the cloud): it burns
    for dy = -2, 2 do
        for dx = -2, 2 do
            if HOT[level:getCellType(x + dx, y + dy)] then return Gas.ignite(level, x, y) end
        end
    end
    if math.random() < Gas.FADE_CHANCE then
        level:setCellType(x, y, T.EMPTY)
        return true
    end
    -- rise: straight up, else diagonally, else drift sideways under a ceiling
    local function move(nx, ny)
        level:setCellType(x, y, T.EMPTY)
        level:setCellType(nx, ny, T.GAS)
        return true
    end
    if math.random() < 0.6 then
        if y > 0 and empty(level, x, y - 1) then return move(x, y - 1) end
        local d = math.random() < 0.5 and -1 or 1
        if y > 0 and empty(level, x + d, y - 1) then return move(x + d, y - 1) end
        if y > 0 and empty(level, x - d, y - 1) then return move(x - d, y - 1) end
        if math.random() < 0.3 and empty(level, x + d, y) then return move(x + d, y) end
    end
    -- it didn't move this time: stay awake while it still could rise
    if y > 0 and (empty(level, x, y - 1) or empty(level, x - 1, y - 1) or empty(level, x + 1, y - 1)) then
        level:wakeRect(x, y, x, y)
    end
    return false
end

-- Vents: { {x, y[, kind]} } cells in a floor.
--   gas (the bog): bubbles gas now and then, until it has given VENT_TOTAL
--   steam (a hot crack, the steam chimney): blows a column of steam in
--     bursts - STEAM_ON seconds on, STEAM_OFF off, for ever (rising steam
--     lifts a light ball: src/balls/status.lua)
Gas.STEAM_ON = 2.5
Gas.STEAM_OFF = 2.0
Gas.STEAM_WIDTH = 4 -- cells across the column (wider than the ball)
Gas.STEAM_REACH = 70 -- rows the jet fills over the crack
function Gas.loadVents(list)
    local out = {}
    for i, v in ipairs(list or {}) do
        if v.x and v.y then
            out[#out + 1] = { x = v.x, y = v.y, kind = (v.kind == "steam" or v.kind == "fire") and v.kind or "gas", geyser = v.geyser,
                              t = i * 0.37, left = Gas.VENT_TOTAL }
        end
    end
    return out
end

--   fire (the fire caves): a crack that spits a tongue of fire - FIRE_ON
--     seconds of flame FIRE_REACH rows high, FIRE_OFF quiet (glowing and
--     sparking the last FIRE_WARN of it); the flame throws a ball in it up
--     and heats it (wood catches, a fuse lights, ice melts)
Gas.FIRE_ON = 1.3
Gas.FIRE_OFF = 3.2
Gas.FIRE_WARN = 0.9
Gas.FIRE_REACH = 10
Gas.FIRE_WIDTH = 2
Gas.FIRE_THROW = 380 -- px/s up, at least, for a ball in the flame

function Gas.fireCycle(v) return v.t % (Gas.FIRE_ON + Gas.FIRE_OFF) end
function Gas.burning(v) return v.kind == "fire" and Gas.fireCycle(v) < Gas.FIRE_ON end
function Gas.warning(v) return v.kind == "fire" and Gas.fireCycle(v) >= Gas.FIRE_ON + Gas.FIRE_OFF - Gas.FIRE_WARN end

local function updateFireVent(level, v)
    v.on = Gas.burning(v)
    if not v.on then return end
    local Fire = require("src.fire")
    local tc = Gas.fireCycle(v)
    -- the tongue grows fast, flickers, sinks at the end
    local k = math.min(1, tc / 0.15) * math.min(1, (Gas.FIRE_ON - tc) / 0.3)
    for dx = 0, Gas.FIRE_WIDTH - 1 do
        local x = v.x + dx
        local reach = math.floor(Gas.FIRE_REACH * k * (0.75 + 0.25 * math.sin(v.t * 17 + dx * 2)))
        for dy = 1, reach do
            local t = level:getCellType(x, v.y - dy)
            if t == T.EMPTY or t == T.SMOKE then Fire.createFire(level, x, v.y - dy)
            elseif t ~= T.FIRE then break end
        end
    end
    -- a ball in it is thrown up
    local Game = package.loaded["src.game"]
    local ball = Game and Game.level == level and Game.ball
    if ball and ball.body and not ball.body:isDestroyed() then
        local CS = CellTypes.SIZE
        local bx, by = ball.body:getPosition()
        if bx > v.x * CS - 8 and bx < (v.x + Gas.FIRE_WIDTH) * CS + 8 and by < v.y * CS and by > (v.y - Gas.FIRE_REACH * k) * CS then
            local vx, vy = ball.body:getLinearVelocity()
            if vy > -Gas.FIRE_THROW then ball.body:setLinearVelocity(vx, -Gas.FIRE_THROW) end
        end
    end
end

--   a geyser (a steam vent in a room's floor, the fire caves: geyser =
--     true): the same bursts, but its jet is drawn, not simulated - a jet
--     of steam cells was hundreds of cells to simulate while it blew; it
--     throws a ball in it up (any ball, not only a light one)
Gas.GEYSER_REACH = 24  -- rows
Gas.GEYSER_THROW = 430 -- px/s up, at least

local function geyserTop(level, v)
    local half = math.floor(Gas.STEAM_WIDTH / 2)
    local top = v.y - Gas.GEYSER_REACH
    for dy = 1, Gas.GEYSER_REACH do
        local t = level:getCellType(v.x, v.y - dy)
        if t ~= T.EMPTY and t ~= T.SMOKE and t ~= T.FIRE and t ~= T.GAS then top = v.y - dy + 1; break end
    end
    v.x0, v.x1, v.top = v.x - half + 1, v.x + half, top
    return top
end

local function updateGeyser(level, v)
    v.on = Gas.blowing(v)
    if not v.on then return end
    local top = geyserTop(level, v)
    local Game = package.loaded["src.game"]
    local ball = Game and Game.level == level and Game.ball
    if ball and ball.body and not ball.body:isDestroyed() then
        local CS = CellTypes.SIZE
        local bx, by = ball.body:getPosition()
        if bx > v.x0 * CS - 8 and bx < (v.x1 + 1) * CS + 8 and by < v.y * CS and by > top * CS then
            local vx, vy = ball.body:getLinearVelocity()
            if vy > -Gas.GEYSER_THROW then ball.body:setLinearVelocity(vx, -Gas.GEYSER_THROW) end
        end
    end
    -- (it puts out fire in it)
    local Fire = require("src.fire")
    for x = v.x0, v.x1 do
        for y = top, v.y - 1 do
            if level:getCellType(x, y) == T.FIRE then Fire.douse(level, x, y) end
        end
    end
end

-- Is a steam vent blowing now?
function Gas.blowing(v) return v.kind == "steam" and v.t % (Gas.STEAM_ON + Gas.STEAM_OFF) < Gas.STEAM_ON end

function Gas.updateVents(level, dt)
    if not (level and level.vents) then return end
    for _, v in ipairs(level.vents) do
        v.t = v.t + dt
        if v.kind == "fire" then
            updateFireVent(level, v)
        elseif v.kind == "steam" and v.geyser then
            updateGeyser(level, v)
        elseif v.kind == "steam" then
            v.on = Gas.blowing(v) -- (src/fire.lua holds its column's steam while it blows)
            if v.on then
                local Fire = require("src.fire")
                local half = math.floor(Gas.STEAM_WIDTH / 2)
                v.x0, v.x1, v.top = v.x - half + 1, v.x + half, v.y
                -- a jet: the whole column over the crack stays full of steam
                -- while it blows (up to the first thing in the way, at most
                -- STEAM_REACH rows). Rising steam left to itself goes up in
                -- a ragged random walk and a ball rode it only now and then
                for dx = -half + 1, half do
                    local x = v.x + dx
                    for dy = 1, Gas.STEAM_REACH do
                        local t = level:getCellType(x, v.y - dy)
                        if t == T.EMPTY then Fire.createSteam(level, x, v.y - dy, v)
                        elseif t ~= T.SMOKE then break end
                        if v.y - dy < v.top then v.top = v.y - dy end
                    end
                end
            end
        elseif v.t >= Gas.VENT_EVERY and v.left > 0 then
            v.t = v.t - Gas.VENT_EVERY
            if empty(level, v.x, v.y - 1) then
                level:setCellType(v.x, v.y - 1, T.GAS)
                v.left = v.left - 1
            end
        end
    end
end

-- A hot crack in the floor, in 5 px pixels: cut into the rock (nothing
-- sticks up out of it), dark edges, its throat glowing in colour c (x, y:
-- the floor's top at its left edge; w: its width in px)
local P = 5
function Gas.drawMouth(x, y, w, c)
    love.graphics.setColor(0.1, 0.06, 0.05, 1)
    love.graphics.rectangle("fill", x - P, y, w + 2 * P, 2 * P)
    love.graphics.rectangle("fill", x, y + 2 * P, w, P)
    love.graphics.setColor(c[1], c[2], c[3], 1)
    love.graphics.rectangle("fill", x, y, w, P)
    love.graphics.setColor(c[1] * 0.7, c[2] * 0.55, c[3] * 0.5, 1)
    love.graphics.rectangle("fill", x + P, y + P, w - 2 * P, P)
end

function Gas.drawVents(level)
    if not (level and level.vents) then return end
    local CS = CellTypes.SIZE
    local t = love.timer.getTime()
    for i, v in ipairs(level.vents) do
        local x, y = v.x * CS, v.y * CS
        if v.kind == "fire" then
            -- a glowing mouth in the floor (5 px pixels, the cells' half):
            -- dull red, brightening and sparking before it spits (the
            -- player times the shot by it)
            local w = Gas.FIRE_WIDTH * CS
            local c
            if Gas.burning(v) then c = { 1, 0.85, 0.4 }
            elseif Gas.warning(v) then
                local k = (Gas.fireCycle(v) - (Gas.FIRE_ON + Gas.FIRE_OFF - Gas.FIRE_WARN)) / Gas.FIRE_WARN
                c = (math.floor(t * 10) % 2 == 0) and { 1, 0.55 + 0.3 * k, 0.15 } or { 0.9, 0.35, 0.1 }
                local E = require("src.renderer").embers
                if E and #E < 40 and math.random() < 0.1 + 0.3 * k then
                    local L = 0.3 + math.random() * 0.4
                    E[#E + 1] = { x = x + math.random(0, w - 5), y = y - 5, vx = (math.random() - 0.5) * 60,
                                  vy = -(60 + math.random() * 90 * k), life = L, full = L, ph = math.random() * 6 }
                end
            else
                c = { 0.55, 0.16, 0.07 }
            end
            Gas.drawMouth(x, y, w, c)
        elseif v.kind == "steam" and v.geyser and Gas.blowing(v) and v.top then
            -- the jet: puffs of steam in the art's blocks rushing up the
            -- column, thinning as they go, spreading at the top
            local CS = CellTypes.SIZE
            local half = math.floor(Gas.STEAM_WIDTH / 2)
            local h = v.y - v.top
            local tc = v.t % (Gas.STEAM_ON + Gas.STEAM_OFF)
            local k = math.min(1, tc / 0.2) * math.min(1, (Gas.STEAM_ON - tc) / 0.4)
            for dx = -half + 1, half do
                for j = 0, h - 1 do
                    local up = (v.y - 1 - j) * CS
                    local fade = 1 - j / math.max(1, h)
                    local n = math.sin(t * 9 - j * 1.3 + dx * 2.1)
                    -- (whole low down, ragged higher up)
                    if j < h * k and (j < h * 0.6 or n > -0.2) then
                        local b = (n > 0.5) and 1 or 0.9
                        love.graphics.setColor(b * 0.94, b * 0.97, 1, 0.45 + 0.45 * fade)
                        local sx = (v.x + dx) * CS + ((j > h * 0.7 and n > 0.3) and (dx <= 0 and -CS or CS) or 0)
                        love.graphics.rectangle("fill", sx, up, CS, CS)
                    end
                end
            end
            local x0, x1 = (v.x - half + 1) * CS, (v.x + half + 1) * CS
            Gas.drawMouth(x0, y, x1 - x0, { 1.0, 0.75, 0.3 })
        elseif v.kind == "steam" then
            -- a hot crack in the rock: bright while it blows, a dull red
            -- glow while it gathers (the player times the shot by it)
            local half = math.floor(Gas.STEAM_WIDTH / 2)
            local x0, x1 = (v.x - half + 1) * CS, (v.x + half + 1) * CS
            Gas.drawMouth(x0, y, x1 - x0, Gas.blowing(v) and { 1.0, 0.75, 0.3 }
                or ((math.floor(t * 3) % 2 == 0) and { 0.62, 0.2, 0.08 } or { 0.5, 0.15, 0.07 }))
        else
            -- a dark ring in the mud, a bubble rising now and then
            love.graphics.setColor(0.18, 0.13, 0.07, 1)
            love.graphics.rectangle("fill", x - 2, y - 2, CS + 4, 4)
            if v.left > 0 then
                local p = (t * 1.1 + i * 0.3) % 1
                love.graphics.setColor(0.6, 0.75, 0.35, 0.8 * (1 - p))
                love.graphics.rectangle("fill", x + 3, y - 4 - p * 14, 4, 4)
            end
        end
    end
end

return Gas
