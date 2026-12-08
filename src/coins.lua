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
    local range = Coins.MAGNET_RANGE * (1 + 0.6 * (require("src.balls.props").count(ball, "magnet") - 1)) -- (further a copy more)
    local dt = love.timer.getDelta()
    for _, c in ipairs(level.coins) do
        if magnet and not c.taken then
            local dx, dy = bx - c.x, by - c.y
            local d = math.sqrt(dx * dx + dy * dy)
            if d < range and d > 1 then
                local step = math.min(d, (range - d + 60) * 4 * dt)
                c.x, c.y = c.x + dx / d * step, c.y + dy / d * step
            end
        end
    end
    for _, c in ipairs(level.coins) do
        if not c.taken and (c.x - bx) ^ 2 + (c.y - by) ^ 2 <= r2 then
            c.taken = true
            n = n + value
            Coins.popups[#Coins.popups + 1] = { x = c.x, y = c.y - 10, time = 0, n = value }
            Coins.burst(c.x, c.y, value)
        end
    end
    if n > 0 then Events.emit("coin_collected", n) end
    return n
end

Coins.popups = {}
local POPUP_TIME = 0.8

-- Pick-up effect: gold sparks and a flash where the coin was, and the coin
-- flying to the coin counter on the screen (Coins.hudTarget, set by the
-- run's screen; without it the flyer just runs out)
Coins.sparks, Coins.flashes, Coins.flyers = {}, {}, {}
Coins.FLY_TIME = 0.7
Coins.lastArrival = -10 -- love.timer time a flyer last reached the counter

function Coins.burst(x, y, value)
    for k = 1, 12 do
        local a = k / 12 * math.pi * 2 + math.random() * 0.4
        local s = 50 + math.random() * 90
        Coins.sparks[#Coins.sparks + 1] = { x = x, y = y, vx = math.cos(a) * s, vy = math.sin(a) * s - 70,
            t = 0, life = 0.45 + math.random() * 0.35, shade = math.random(1, 3) }
    end
    Coins.flashes[#Coins.flashes + 1] = { x = x, y = y, t = 0 }
    Coins.flyers[#Coins.flyers + 1] = { wx = x, wy = y, t = 0, v = value or 1 }
end

-- Coins (a bonus) flying from (x, y) in the world to the counter, no sparks
function Coins.fly(x, y, value)
    local n = math.min(8, value)
    for k = 1, n do
        local v = math.floor(value / n) + ((k <= value % n) and 1 or 0)
        Coins.flyers[#Coins.flyers + 1] = { wx = x + (math.random() - 0.5) * 40, wy = y + (math.random() - 0.5) * 20,
                                            t = -k * 0.06, v = v }
    end
end

-- Coins still on their way to the counter (it shows them when they land)
function Coins.inFlight()
    local n = 0
    for _, f in ipairs(Coins.flyers) do n = n + f.v end
    return n
end

function Coins.update(dt)
    for i = #Coins.popups, 1, -1 do
        local p = Coins.popups[i]
        p.time = p.time + dt
        p.y = p.y - 40 * dt
        if p.time >= POPUP_TIME then table.remove(Coins.popups, i) end
    end
    for i = #Coins.sparks, 1, -1 do
        local s = Coins.sparks[i]
        s.t = s.t + dt
        s.vy = s.vy + 320 * dt
        s.x, s.y = s.x + s.vx * dt, s.y + s.vy * dt
        if s.t >= s.life then table.remove(Coins.sparks, i) end
    end
    for i = #Coins.flashes, 1, -1 do
        local f = Coins.flashes[i]
        f.t = f.t + dt
        if f.t >= 0.3 then table.remove(Coins.flashes, i) end
    end
    for i = #Coins.flyers, 1, -1 do
        local f = Coins.flyers[i]
        f.t = f.t + dt
        if f.t >= Coins.FLY_TIME then
            table.remove(Coins.flyers, i)
            Coins.lastArrival = love.timer.getTime()
        end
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
local function drawFrame(frame, x0, y0, cp, alpha)
    for row = 1, 4 do
        local line = frame[row]
        for col = 1, #line do
            local shade = SHADES[tonumber(line:sub(col, col))]
            if shade then
                love.graphics.setColor(shade[1], shade[2], shade[3], alpha or 1)
                love.graphics.rectangle("fill", x0 + (col - 1) * cp, y0 + (row - 1) * cp, cp, cp)
            end
        end
    end
end

-- A spinning coin centred on (cx, cy), in pixels of cp (screen or world)
function Coins.drawIcon(cx, cy, cp, phase, alpha)
    local frame = FRAMES[1 + math.floor((love.timer.getTime() * 6 + (phase or 0)) % 4)]
    drawFrame(frame, cx - #frame[1] * cp / 2, cy - 2 * cp, cp, alpha)
end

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
            drawFrame(frame, x0, y0, CP)
        end
    end
    -- the pick-up: a 4-ray star growing and fading, then the sparks
    for _, f in ipairs(Coins.flashes) do
        local p = f.t / 0.3
        local d = math.floor((4 + p * 22) / CP) * CP
        local fx, fy = math.floor(f.x / CP) * CP, math.floor(f.y / CP) * CP
        love.graphics.setColor(1, 0.96, 0.65, 1 - p)
        love.graphics.rectangle("fill", fx - CP, fy - CP, CP * 2, CP * 2)
        for _, dir in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            love.graphics.rectangle("fill", fx + dir[1] * d - CP / 2, fy + dir[2] * d - CP / 2, CP, CP)
        end
    end
    for _, s in ipairs(Coins.sparks) do
        local c = SHADES[s.shade]
        love.graphics.setColor(c[1], c[2], c[3], 1 - s.t / s.life)
        love.graphics.rectangle("fill", math.floor(s.x / 2) * 2 - 3, math.floor(s.y / 2) * 2 - 3, 6, 6)
    end
    -- where on the screen the flying coins start
    for _, f in ipairs(Coins.flyers) do
        if not f.sx then f.sx, f.sy = love.graphics.transformPoint(f.wx, f.wy) end
    end
    if #Coins.popups > 0 then
        popupFont = popupFont or love.graphics.newFont("fonts/pixel_font.ttf", 16)
        local prev = love.graphics.getFont()
        love.graphics.setFont(popupFont)
        for _, p in ipairs(Coins.popups) do
            local a = 1 - p.time / POPUP_TIME
            love.graphics.setColor(0, 0, 0, 0.6 * a)
            local txt = "+" .. (p.n or 1)
            -- (held on the screen: src/popup_clamp.lua)
            local Clamp = require("src.popup_clamp")
            local z = Clamp.zoom()
            local tw, th = popupFont:getWidth(txt), popupFont:getHeight()
            local cx, cy, arrow = Clamp.place(p.x - 8 + tw / 2, p.y + th / 2, tw * z, th * z)
            local x, y = cx - tw / 2, cy - th / 2
            love.graphics.print(txt, x + 1, y + 1)
            love.graphics.setColor(1, 0.85, 0.2, a)
            love.graphics.print(txt, x, y)
            Clamp.drawArrow(cx, cy, arrow, th * z, a)
        end
        love.graphics.setFont(prev)
    end
end

-- Screen space: the picked-up coins flying to the counter at (tx, ty)
function Coins.drawFlyers(tx, ty)
    for i, f in ipairs(Coins.flyers) do
        if f.sx and f.t >= 0 then
            local hop = 0.15 -- first a little hop up, then off to the counter
            local x, y, scale
            if f.t < hop then
                local p = f.t / hop
                x, y, scale = f.sx, f.sy - 18 * (1 - (1 - p) ^ 2), 3
            else
                local p = (f.t - hop) / (Coins.FLY_TIME - hop)
                p = p * p
                local ax, ay = f.sx, f.sy - 18
                local cx, cy = ax + (tx - ax) * 0.2, math.min(ay, ty) - 60 -- arc
                local q = 1 - p
                x = q * q * ax + 2 * q * p * cx + p * p * tx
                y = q * q * ay + 2 * q * p * cy + p * p * ty
                scale = 3 - p
            end
            Coins.drawIcon(math.floor(x), math.floor(y), scale, i)
        end
    end
end

return Coins
