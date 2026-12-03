-- src/coins.lua - Coins lying around the level: touch one with the ball to
-- take it. They hang in the air (no physics), often off the straight way to
-- the hole: an arc to fly through, a coin over the lava, one on a ledge.
--
-- level.coins = { {x, y, taken} } in pixels (from the level data's `coins`).
-- Taken coins count in Game.coinsCollected; a run adds them to its coins.

local Events = require("src.events")

local Coins = {}

Coins.RADIUS = 7        -- drawn size
Coins.PICK_RADIUS = 20  -- generous: brushing past is enough
Coins.MAGNET_RANGE = 120

function Coins.load(list)
    local coins = {}
    for _, c in ipairs(list or {}) do
        if c.x and c.y then coins[#coins + 1] = { x = c.x, y = c.y } end
    end
    return coins
end

-- Take the coins the ball touches; returns how many
function Coins.collect(level, ball)
    if not (level and level.coins and ball and ball.body) then return 0 end
    local bx, by = ball.body:getPosition()
    local r = Coins.PICK_RADIUS + ((ball.size or 20) - 20) / 2
    local r2 = r * r
    local n = 0
    -- the magnet property pulls coins in from up to MAGNET_RANGE away
    local magnet = ball.props and ball.props.magnet
    local dt = love.timer.getDelta()
    for _, c in ipairs(level.coins) do
        if magnet and not c.taken then
            local dx, dy = bx - c.x, by - c.y
            local d = math.sqrt(dx * dx + dy * dy)
            if d < Coins.MAGNET_RANGE and d > 1 then
                local step = math.min(d, (Coins.MAGNET_RANGE - d + 60) * 4 * dt)
                c.x, c.y = c.x + dx / d * step, c.y + dy / d * step
            end
        end
    end
    for _, c in ipairs(level.coins) do
        if not c.taken and (c.x - bx) ^ 2 + (c.y - by) ^ 2 <= r2 then
            c.taken = true
            n = n + 1
            Coins.popups[#Coins.popups + 1] = { x = c.x, y = c.y - 10, time = 0 }
        end
    end
    if n > 0 then Events.emit("coin_collected", n) end
    return n
end

Coins.popups = {}
local POPUP_TIME = 0.8

function Coins.update(dt)
    for i = #Coins.popups, 1, -1 do
        local p = Coins.popups[i]
        p.time = p.time + dt
        p.y = p.y - 40 * dt
        if p.time >= POPUP_TIME then table.remove(Coins.popups, i) end
    end
end

-- World space: the coins (spinning) and the "+1"s
local popupFont
function Coins.draw(level)
    local t = love.timer.getTime()
    for i, c in ipairs(level.coins or {}) do
        if not c.taken then
            local w = math.abs(math.cos(t * 3 + i * 0.7)) * Coins.RADIUS
            local bob = math.sin(t * 2 + i) * 1.5
            love.graphics.setColor(0.55, 0.38, 0.05, 1)
            love.graphics.ellipse("fill", c.x, c.y + bob, math.max(1.5, w) + 1.5, Coins.RADIUS + 1.5)
            love.graphics.setColor(1, 0.82, 0.2, 1)
            love.graphics.ellipse("fill", c.x, c.y + bob, math.max(1, w), Coins.RADIUS)
            if w > 3 then
                love.graphics.setColor(1, 0.95, 0.6, 1)
                love.graphics.rectangle("fill", c.x - w * 0.35, c.y + bob - 3, 2, 6)
            end
        end
    end
    if #Coins.popups > 0 then
        popupFont = popupFont or love.graphics.newFont("fonts/pixel_font.ttf", 16)
        local prev = love.graphics.getFont()
        love.graphics.setFont(popupFont)
        for _, p in ipairs(Coins.popups) do
            local a = 1 - p.time / POPUP_TIME
            love.graphics.setColor(0, 0, 0, 0.6 * a)
            love.graphics.print("+1", p.x - 7, p.y + 1)
            love.graphics.setColor(1, 0.85, 0.2, a)
            love.graphics.print("+1", p.x - 8, p.y)
        end
        love.graphics.setFont(prev)
    end
end

return Coins
