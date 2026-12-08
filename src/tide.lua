-- src/tide.lua - A rising tide: in some rooms water or lava rises a couple
-- of rows with every shot the player takes (levelgen/rooms.lua, "rising
-- chamber"). It ticks by shots, not by seconds: no hurry while aiming, but
-- every shot costs. A floating ball rides it up (wood on water, pumice on
-- lava), a sinking one has to climb before it's caught.
--
-- level.tides = { {x0, x1, top, max, rate, every, kind}, ... } in cells:
--   top   the liquid's surface row now (it fills rows above it)
--   max   the highest row it ever fills (it never spills over the exit)
--   rate  rows it rises at a time
--   every it rises once every this many shots (1: every shot)
-- The first shot of the level doesn't raise it (a look round is free). A
-- rise isn't a jump: the rows fill one after another over RISE_TIME. A band
-- on the wall shows where the liquid will stand after the next shot.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Tide = {}

Tide.RISE_TIME = 0.6 -- s a rise takes

local KINDS = { water = T.WATER, lava = T.LAVA }

function Tide.load(list)
    local out = {}
    for _, t in ipairs(list or {}) do
        if t.x0 and t.x1 and t.top and t.max then
            out[#out + 1] = { x0 = t.x0, x1 = t.x1, top = t.top, max = t.max, rate = t.rate or 2,
                              every = math.max(1, t.every or 1), shots = 0, pending = 0, acc = 0,
                              kind = KINDS[t.kind] and t.kind or "water" }
        end
    end
    return out
end

-- Does the tide rise on its shot number n (1: the level's first)?
local function risesOn(t, n)
    if n <= 1 then return false end
    return (n - 1) % (t.every or 1) == 0
end
Tide.risesOn = risesOn

-- Fill one row of the tide with its liquid (only where it's open)
local function fillRow(level, t, y)
    local liquid = KINDS[t.kind]
    for x = t.x0, t.x1 do
        local c = level:getCellType(x, y)
        if c == T.EMPTY or c == T.SMOKE or c == T.GAS then level:setCellType(x, y, liquid) end
    end
    level:wakeRect(t.x0 - 2, y - 2, t.x1 + 2, y + 2)
end

-- `shots` shots were taken: the tides that rise on them get rows to fill
-- (filled over RISE_TIME by Tide.animate; instant = now)
function Tide.rise(level, shots, instant)
    local rose = false
    for _, t in ipairs(level.tides or {}) do
        for _ = 1, shots do
            t.shots = (t.shots or 0) + 1
            if risesOn(t, t.shots) then
                local room = t.top - t.max - (t.pending or 0)
                local n = math.min(t.rate, math.max(0, room))
                if n > 0 then t.pending = (t.pending or 0) + n; rose = true end
            end
        end
        if instant then Tide.animate(level, math.huge) end
    end
    if rose then require("src.events").emit("tide_rose") end
end

-- Fill the pending rows, one after another (RISE_TIME for a rise)
function Tide.animate(level, dt)
    for _, t in ipairs(level.tides or {}) do
        if (t.pending or 0) > 0 then
            local per = Tide.RISE_TIME / math.max(1, t.rate)
            t.acc = (t.acc or 0) + dt
            while t.pending > 0 and t.acc >= per do
                t.acc = t.acc - per
                t.pending = t.pending - 1
                if t.top - 1 >= t.max then
                    t.top = t.top - 1
                    fillRow(level, t, t.top)
                end
            end
            if t.pending <= 0 then t.pending, t.acc = 0, 0 end
        end
    end
end

-- Every frame: a shot taken since the last frame (Game.attempts went up,
-- penalty shots too) raises the tides; the rise fills in
function Tide.update(Game, dt)
    local level = Game.level
    if not (level and level.tides and #level.tides > 0) then return end
    local n = Game.attempts or 0
    if level.tideShots == nil then level.tideShots = n end
    if n > level.tideShots then
        Tide.rise(level, n - level.tideShots)
        level.tideShots = n
    elseif n < level.tideShots then
        level.tideShots = n -- (a restart)
    end
    Tide.animate(level, dt or love.timer.getDelta())
end

-- The mark on the wall: a tinted band from the surface up to where the
-- liquid will stand after the next shot, "next shot" by it; when the next
-- shot doesn't raise it, a thin line and how many shots until it does
local labelFont
function Tide.draw(level)
    for _, t in ipairs(level.tides or {}) do
        local top = t.top - (t.pending or 0)
        local after, wait = nil, nil
        for k = 1, 8 do
            if risesOn(t, (t.shots or 0) + k) then
                after, wait = math.max(t.max, top - t.rate), k
                break
            end
        end
        if after and after < top then
            local lava = t.kind == "lava"
            local r, g, b = lava and 1 or 0.6, lava and 0.45 or 0.85, lava and 0.1 or 1
            local x0, x1 = t.x0 * CS, (t.x1 + 1) * CS
            local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 3)
            if wait == 1 then
                love.graphics.setColor(r, g, b, 0.22 + 0.1 * pulse)
                love.graphics.rectangle("fill", x0, after * CS, x1 - x0, (top - after) * CS)
                love.graphics.setColor(r, g, b, 0.9)
                love.graphics.rectangle("fill", x0, after * CS - 2, x1 - x0, 4)
            else
                love.graphics.setColor(r, g, b, 0.6)
                for x = x0, x1 - 1, 10 do love.graphics.rectangle("fill", x, after * CS - 1, 6, 2) end
            end
            labelFont = labelFont or love.graphics.newFont("fonts/pixel_font.ttf", 22)
            local prev = love.graphics.getFont()
            love.graphics.setFont(labelFont)
            local text = wait == 1 and "NEXT SHOT" or ("IN " .. wait .. " SHOTS")
            love.graphics.setColor(0, 0, 0, 0.6)
            love.graphics.print(text, x1 - labelFont:getWidth(text) - 5, after * CS - 29)
            love.graphics.setColor(r, g, b, 1)
            love.graphics.print(text, x1 - labelFont:getWidth(text) - 6, after * CS - 30)
            love.graphics.setFont(prev)
        end
    end
end

return Tide
