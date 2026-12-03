-- src/coins.lua - Coins lying around the level: touch one with the ball to
-- take it. They hang in the air (no physics), often off the straight way to
-- the hole: an arc to fly through, a coin over the lava, one on a ledge.
--
-- level.coins = { {x, y, taken} } in pixels (from the level data's `coins`).
-- Taken coins count in Game.coinsCollected; a run adds them to its coins.

local Events = require("src.events")

local Coins = {}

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
    local value = (ball.props and ball.props.greedy) and 2 or 1 -- greedy: each coin counts twice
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
            n = n + value
            Coins.popups[#Coins.popups + 1] = { x = c.x, y = c.y - 10, time = 0, n = value }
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

-- World space: the coins (spinning, in 4 px "pixels") and the "+1"s
local CP = 4
-- spin frames, rows top to bottom: 0 none, 1 rim, 2 face, 3 shine
local FRAMES = {
    { "0110", "1231", "1221", "0110" },
    { "11", "32", "22", "11" },
    { "1", "1", "1", "1" },
    { "11", "23", "22", "11" },
}
local SHADES = { [1] = { 0.6, 0.42, 0.06 }, [2] = { 1, 0.8, 0.18 }, [3] = { 1, 0.96, 0.65 } }
local popupFont
function Coins.draw(level)
    local t = love.timer.getTime()
    for i, c in ipairs(level.coins or {}) do
        if not c.taken then
            local frame = FRAMES[1 + math.floor((t * 6 + i * 1.3) % 4)]
            local w = #frame[1]
            local bob = math.floor(math.sin(t * 2 + i) * 1.5 + 0.5)
            local x0 = math.floor(c.x / CP) * CP - math.floor(w / 2) * CP
            local y0 = math.floor(c.y / CP) * CP - 2 * CP + bob
            for row = 1, 4 do
                local line = frame[row]
                for col = 1, w do
                    local shade = SHADES[tonumber(line:sub(col, col))]
                    if shade then
                        love.graphics.setColor(shade[1], shade[2], shade[3], 1)
                        love.graphics.rectangle("fill", x0 + (col - 1) * CP, y0 + (row - 1) * CP, CP, CP)
                    end
                end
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
            local txt = "+" .. (p.n or 1)
            love.graphics.print(txt, p.x - 7, p.y + 1)
            love.graphics.setColor(1, 0.85, 0.2, a)
            love.graphics.print(txt, p.x - 8, p.y)
        end
        love.graphics.setFont(prev)
    end
end

return Coins
