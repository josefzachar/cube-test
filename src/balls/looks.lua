-- src/balls/looks.lua - How a ball shows its properties, so every upgrade is
-- visible and they combine (src/balls/props.lua):
-- * a frame of pixels around the ball's face in the property's colour (two
--   properties: the first takes the top and left sides, the second the
--   bottom and right)
-- * a few properties add a mark on the ball (rotates with it): fuse,
--   spikes, teeth, an arrow, a shine; the bouncy ball is drawn round
-- * most properties give off particles in their colour (snow, drips,
--   sparks, embers ...); with two properties both stream out
-- The body keeps its own look (image, colour, marker) inside the frame.

local Looks = {}

local P = 4 -- pixel size on the ball (it is 20 px = 5 pixels)

-- aura: particles. rate per second, colour, velocity ranges, gravity, life,
-- where they start (around / top / bottom / sides), flicker
Looks.BY_PROP = {
    ice          = { aura = { rate = 7, color = { 0.85, 0.97, 1 }, vx = { -12, 12 }, vy = { 8, 30 }, life = 0.8 } },
    water        = { aura = { rate = 6, color = { 0.3, 0.6, 1 }, vx = { -8, 8 }, vy = { 30, 60 }, g = 300, life = 0.5, from = "bottom" } },
    explosive    = { aura = { rate = 12, color = { 1, 0.65, 0.1 }, vx = { -25, 25 }, vy = { -70, -35 }, life = 0.3, from = "top", flicker = true },
                     mark = "fuse" },
    spray        = { aura = { rate = 6, color = { 0.95, 0.85, 0.3 }, vx = { -40, 40 }, vy = { -25, 25 }, life = 0.35 } },
    bouncy       = { mark = "shine", round = true },
    sand_trail   = { aura = { rate = 5, color = { 0.9, 0.8, 0.5 }, vx = { -6, 6 }, vy = { 30, 60 }, g = 300, life = 0.5, from = "bottom" } },
    blast_impact = { mark = "spikes" },
    digger       = { mark = "teeth" },
    jump         = { mark = "arrow" },
    floaty       = { aura = { rate = 3, color = { 1, 0.75, 0.88 }, vx = { -6, 6 }, vy = { -35, -15 }, life = 0.9, from = "top" } },
    acid         = { aura = { rate = 7, color = { 0.55, 1, 0.2 }, vx = { -4, 4 }, vy = { 35, 70 }, g = 200, life = 0.5, from = "sides" } },
    lava_trail   = { aura = { rate = 9, color = { 1, 0.42, 0.05 }, vx = { -15, 15 }, vy = { -55, -20 }, life = 0.45, flicker = true } },
    magnet       = { mark = "orbit" },
    ghost        = { aura = { rate = 4, color = { 0.88, 0.85, 1 }, vx = { -6, 6 }, vy = { -22, -8 }, life = 0.8 } },
    seeker       = { mark = "antenna" },
    grip         = { mark = "studs" },
    fiery        = { aura = { rate = 14, color = { 1, 0.8, 0.2 }, vx = { -10, 10 }, vy = { -90, -45 }, life = 0.22, flicker = true } },
    freezer      = { aura = { rate = 3, color = { 0.8, 0.95, 1 }, vx = { -8, 8 }, vy = { 10, 25 }, life = 0.6, from = "bottom" } },
    charge       = { mark = "spikes" },
    anchor       = { mark = "studs" },
    greedy       = { aura = { rate = 3, color = { 1, 0.92, 0.35 }, vx = { -14, 14 }, vy = { -14, 14 }, life = 0.35, flicker = true },
                     mark = "coin" },
}

local function propColor(ball, id)
    local Props = require("src.balls.props")
    if id == "spray" and ball.currentMaterial then
        local CellTypes = require("src.cell_types")
        return CellTypes.COLORS[ball.currentMaterial] or Props.byId[id].color
    end
    return Props.byId[id].color
end

-- Is the ball drawn round (its corner pixels cut off)? The bouncy ball is:
-- a rubber ball. (Only the look: the body stays a square.)
function Looks.isRound(ball)
    return ball and ball.props and require("src.balls.props").has(ball, "bouncy")
end

-- Draw the body's face (fn) clipped to the ball's shape: a round ball loses
-- its four corner pixels
local function roundMask()
    love.graphics.rectangle("fill", -10 + P, -10, 20 - 2 * P, 20)
    love.graphics.rectangle("fill", -10, -10 + P, 20, 20 - 2 * P)
end
function Looks.face(ball, fn)
    if not Looks.isRound(ball) then return fn() end
    love.graphics.stencil(roundMask, "replace", 1)
    love.graphics.setStencilTest("greater", 0)
    fn()
    love.graphics.setStencilTest()
end

-- In the ball's own (rotated) frame, centred on the ball, after its face
function Looks.drawOnBall(ball)
    local Props = require("src.balls.props")
    local list = Props.list(ball)
    if #list == 0 then return end
    -- the frame: outer ring of the 5 x 5 pixel face
    for i = 0, 4 do
        for j = 0, 4 do
            local corner = (i == 0 or i == 4) and (j == 0 or j == 4)
            if (i == 0 or j == 0 or i == 4 or j == 4) and not (corner and Looks.isRound(ball)) then
                local id = list[1]
                if list[2] and (i == 4 or j == 4) and not (i == 0 or j == 0) then id = list[2] end
                if list[2] and (i == 4 and j == 0 or i == 0 and j == 4) then id = (i == 0) and list[1] or list[2] end
                local c = propColor(ball, id)
                local shade = ((i + j) % 2 == 0) and 1 or 0.8
                love.graphics.setColor(c[1] * shade, c[2] * shade, c[3] * shade, 1)
                love.graphics.rectangle("fill", -10 + i * P, -10 + j * P, P, P)
            end
        end
    end
    -- marks
    local t = love.timer.getTime()
    for _, id in ipairs(list) do
        local look = Looks.BY_PROP[id]
        local c = propColor(ball, id)
        local mark = look and look.mark
        love.graphics.setColor(c[1], c[2], c[3], 1)
        if mark == "fuse" then
            love.graphics.setColor(0.35, 0.25, 0.15, 1)
            love.graphics.rectangle("fill", -2, -14, P, P)
            local on = math.sin(t * 18) > 0
            love.graphics.setColor(1, on and 0.9 or 0.5, 0.1, 1)
            love.graphics.rectangle("fill", -2, -18, P, P)
        elseif mark == "spikes" then
            for _, o in ipairs({ { -14, -14 }, { 10, -14 }, { -14, 10 }, { 10, 10 } }) do
                love.graphics.rectangle("fill", o[1], o[2], P, P)
            end
        elseif mark == "teeth" then
            for k = -1, 1 do love.graphics.rectangle("fill", -2 + k * 6, 10, P, P) end
        elseif mark == "arrow" then
            local lift = (ball.jumpsLeft or 0) > 0 and 0 or 2
            love.graphics.rectangle("fill", -2, -18 + lift, P, P)
            love.graphics.rectangle("fill", -6, -14 + lift, P, P)
            love.graphics.rectangle("fill", 2, -14 + lift, P, P)
        elseif mark == "antenna" then
            -- a stalk on the top right with a blinking tip (bright while it seeks)
            love.graphics.rectangle("fill", 6, -14, P, P)
            local on = ball.seeking or math.sin(t * 5) > 0
            love.graphics.setColor(on and 1 or c[1] * 0.5, on and 1 or c[2] * 0.5, on and 1 or c[3] * 0.5, 1)
            love.graphics.rectangle("fill", 6, -18, P, P)
        elseif mark == "studs" then
            -- rubber studs on both sides
            love.graphics.setColor(0.25, 0.25, 0.28, 1)
            for _, o in ipairs({ { -14, -6 }, { -14, 2 }, { 10, -6 }, { 10, 2 } }) do
                love.graphics.rectangle("fill", o[1], o[2], P, P)
            end
        elseif mark == "coin" then
            -- a gold coin pixel on the bottom left, glinting
            love.graphics.setColor(1, 0.8, 0.15, 1)
            love.graphics.rectangle("fill", -14, 10, P, P)
            if math.sin(t * 3) > 0.7 then
                love.graphics.setColor(1, 1, 0.8, 1)
                love.graphics.rectangle("fill", -14, 10, P / 2, P / 2)
            end
        elseif mark == "shine" then
            -- a rubber ball's highlight, inside the frame at the top left
            love.graphics.setColor(1, 1, 1, 0.9)
            love.graphics.rectangle("fill", -10 + P, -10 + P, P, P)
        end
    end
end

-- Particles: spawned while the game runs (Props.update), drawn in world space
function Looks.update(ball, dt)
    local Props = require("src.balls.props")
    ball.aura = ball.aura or {}
    local aura = ball.aura
    local bx, by = ball.body:getPosition()
    for _, id in ipairs(Props.list(ball)) do
        local look = Looks.BY_PROP[id]
        local a = look and look.aura
        if a then
            local key = "auraT_" .. id
            ball[key] = (ball[key] or 0) + dt * a.rate * (ball.isLaunched and 1.6 or 1)
            while ball[key] >= 1 and #aura < 48 do
                ball[key] = ball[key] - 1
                local ox, oy = (math.random() - 0.5) * 20, (math.random() - 0.5) * 20
                if a.from == "top" then oy = -10
                elseif a.from == "bottom" then oy = 10
                elseif a.from == "sides" then ox = math.random() < 0.5 and -10 or 10 end
                aura[#aura + 1] = {
                    x = bx + ox, y = by + oy, life = a.life, max = a.life, g = a.g or 0, flicker = a.flicker,
                    vx = a.vx[1] + math.random() * (a.vx[2] - a.vx[1]), vy = a.vy[1] + math.random() * (a.vy[2] - a.vy[1]),
                    color = id == "spray" and propColor(ball, id) or a.color,
                }
            end
            if ball[key] > 1 then ball[key] = 1 end
        end
    end
    for i = #aura, 1, -1 do
        local p = aura[i]
        p.life = p.life - dt
        p.vy = p.vy + p.g * dt
        p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
        if p.life <= 0 then table.remove(aura, i) end
    end
end

function Looks.drawAura(ball)
    local Props = require("src.balls.props")
    for _, p in ipairs(ball.aura or {}) do
        local a = p.life / p.max
        if p.flicker and math.random() < 0.3 then a = a * 0.4 end
        love.graphics.setColor(p.color[1], p.color[2], p.color[3], a)
        love.graphics.rectangle("fill", math.floor(p.x / P) * P, math.floor(p.y / P) * P, P, P)
    end
    -- magnet: two pixels circling the ball
    if Props.has(ball, "magnet") then
        local bx, by = ball.body:getPosition()
        local t = love.timer.getTime()
        for k = 0, 1 do
            local ang = t * 4 + k * math.pi
            love.graphics.setColor(k == 0 and 0.9 or 0.7, k == 0 and 0.2 or 0.7, k == 0 and 0.2 or 0.75, 1)
            love.graphics.rectangle("fill", math.floor((bx + math.cos(ang) * 17) / P) * P,
                                    math.floor((by + math.sin(ang) * 17) / P) * P, P, P)
        end
    end
end

return Looks
