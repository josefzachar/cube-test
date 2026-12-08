-- src/gold.lua - Gold: ore in the rock, nuggets you fly through for coins
--
-- * GOLD (ore) is as hard as stone for the ball: only explosions (barrels,
--   the explosive ball, blast on impact) and the bullet ball break it
-- * broken ore turns into NUGGET cells that fall like sand
-- * a ball that touches nuggets picks them up: 1 coin each
--   (Game.coinsCollected; the run adds it to its coins)

local CellTypes = require("src.cell_types")
local Events = require("src.events")

local T = CellTypes.TYPES
local EMPTY, GOLD, NUGGET = T.EMPTY, T.GOLD, T.NUGGET

local Gold = {}

-- Ore at (x, y) breaks into a nugget. Returns true if there was ore.
function Gold.breakOre(level, x, y)
    if level:getCellType(x, y) ~= GOLD then return false end
    level:setCellType(x, y, NUGGET)
    return true
end

-- Nuggets fall like sand (and sink in water and lava)
local SINK = { [T.WATER] = true, [T.SPRAY_WATER] = true, [T.LAVA] = true }
local function moveTo(level, x, y, nx, ny)
    local t = level:getCellType(nx, ny)
    level:setCellType(x, y, SINK[t] and t or EMPTY)
    level:setCellType(nx, ny, NUGGET)
    return true
end

function Gold.updateNugget(cell, dt, level)
    local x, y = cell.x, cell.y
    if y >= level.height - 1 then return false end
    local below = level:getCellType(x, y + 1)
    if below == EMPTY or SINK[below] then return moveTo(level, x, y, x, y + 1) end
    local l = x > 0 and level:getCellType(x - 1, y + 1)
    local r = x < level.width - 1 and level:getCellType(x + 1, y + 1)
    local lOpen = l == EMPTY or SINK[l]
    local rOpen = r == EMPTY or SINK[r]
    if lOpen and rOpen then
        if math.random() < 0.5 then return moveTo(level, x, y, x - 1, y + 1) end
        return moveTo(level, x, y, x + 1, y + 1)
    elseif lOpen then return moveTo(level, x, y, x - 1, y + 1)
    elseif rOpen then return moveTo(level, x, y, x + 1, y + 1) end
    return false
end

-- Pick up the nuggets the ball touches (a cell around its square). Returns
-- how many.
function Gold.collect(level, ball)
    if not (level and ball and ball.body and level.cellsByType) then return 0 end
    local bucket = level.cellsByType[NUGGET]
    if not bucket or next(bucket) == nil then return 0 end
    local CS = CellTypes.SIZE
    local bx, by = ball.body:getPosition()
    local half = (ball.size or 20) / 2 + CS * 0.6
    local n = 0
    for gy = math.floor((by - half) / CS), math.floor((by + half) / CS) do
        for gx = math.floor((bx - half) / CS), math.floor((bx + half) / CS) do
            if level:getCellType(gx, gy) == NUGGET then
                level:setCellType(gx, gy, EMPTY)
                n = n + 1
            end
        end
    end
    if n > 0 and ball.props and ball.props.greedy then n = n * 2 end
    if n > 0 then
        Events.emit("gold_collected", n)
        Gold.popups[#Gold.popups + 1] = { x = bx, y = by - 16, n = n, time = 0 }
    end
    return n
end

-- "+3" floating up from the ball (world space)
Gold.popups = {}

-- A nugget fell out of the world (src/updater.lua): "-1" where it went, the
-- nuggets of a moment in one fleck
function Gold.lost(gx, gy)
    local CS = CellTypes.SIZE
    local x, y = (gx + 0.5) * CS, (gy - 1) * CS
    for _, p in ipairs(Gold.popups) do
        if p.n < 0 and p.time < 0.4 and math.abs(p.x - x) < 60 then p.n = p.n - 1; return end
    end
    Gold.popups[#Gold.popups + 1] = { x = x, y = y, n = -1, time = 0 }
end
local POPUP_TIME = 1.0

function Gold.update(dt)
    for i = #Gold.popups, 1, -1 do
        local p = Gold.popups[i]
        p.time = p.time + dt
        p.y = p.y - 30 * dt
        if p.time >= POPUP_TIME then table.remove(Gold.popups, i) end
    end
end

local popupFont
function Gold.drawPopups()
    if #Gold.popups == 0 then return end
    popupFont = popupFont or love.graphics.newFont("fonts/pixel_font.ttf", 16)
    local prev = love.graphics.getFont()
    love.graphics.setFont(popupFont)
    for _, p in ipairs(Gold.popups) do
        local a = 1 - p.time / POPUP_TIME
        local txt = p.n < 0 and tostring(p.n) or ("+" .. p.n)
        -- (held on the screen: src/popup_clamp.lua)
        local Clamp = require("src.popup_clamp")
        local z = Clamp.zoom()
        local tw, th = popupFont:getWidth(txt), popupFont:getHeight()
        local cx, cy, arrow = Clamp.place(p.x + tw / 2, p.y + th / 2, tw * z, th * z)
        local x, y = cx - tw / 2, cy - th / 2
        love.graphics.setColor(0, 0, 0, 0.6 * a)
        love.graphics.print(txt, x + 1, y + 1)
        if p.n < 0 then love.graphics.setColor(0.65, 0.55, 0.3, a) -- (lost: a dull gold)
        else love.graphics.setColor(1, 0.85, 0.2, a) end
        love.graphics.print(txt, x, y)
        Clamp.drawArrow(cx, cy, arrow, th * z, a)
    end
    love.graphics.setFont(prev)
end

return Gold
