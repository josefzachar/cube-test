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
            out[#out + 1] = { x = v.x, y = v.y, kind = v.kind == "steam" and "steam" or "gas",
                              t = i * 0.37, left = Gas.VENT_TOTAL }
        end
    end
    return out
end

-- Is a steam vent blowing now?
function Gas.blowing(v) return v.kind == "steam" and v.t % (Gas.STEAM_ON + Gas.STEAM_OFF) < Gas.STEAM_ON end

function Gas.updateVents(level, dt)
    if not (level and level.vents) then return end
    for _, v in ipairs(level.vents) do
        v.t = v.t + dt
        if v.kind == "steam" then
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

function Gas.drawVents(level)
    if not (level and level.vents) then return end
    local CS = CellTypes.SIZE
    local t = love.timer.getTime()
    for i, v in ipairs(level.vents) do
        local x, y = v.x * CS, v.y * CS
        if v.kind == "steam" then
            -- a hot crack in the rock: bright while it blows, a dull red
            -- glow while it gathers (the player times the shot by it)
            local half = math.floor(Gas.STEAM_WIDTH / 2)
            local x0, x1 = (v.x - half + 1) * CS, (v.x + half + 1) * CS
            love.graphics.setColor(0.12, 0.08, 0.07, 1)
            love.graphics.rectangle("fill", x0 - 2, y - 3, x1 - x0 + 4, 6)
            if Gas.blowing(v) then
                love.graphics.setColor(1.0, 0.75, 0.3, 1)
            else
                love.graphics.setColor(0.7, 0.2, 0.08, 0.6 + 0.3 * math.sin(t * 6))
            end
            love.graphics.rectangle("fill", x0, y - 1, x1 - x0, 2)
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
