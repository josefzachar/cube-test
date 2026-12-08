-- src/balls/icon.lua - A ball drawn from a loadout spec {body, props}, with
-- no physics: for the run's screens (offers, where it goes, fusion, the ball
-- bar) and the lab. It looks like the ball in the game: the body's face,
-- the property frame and marks (src/balls/looks.lua), and its particles,
-- here played on a loop around the icon.
--
--   BallIcon.draw(spec, cx, cy, scale)   -- scale 1 = the ball's 20 px

local Looks = require("src.balls.looks")

local BallIcon = {}

local P = 4

local function hash(a, b)
    local h = math.sin(a * 12.9898 + b * 78.233) * 43758.5453
    return h - math.floor(h)
end

local CLASSES -- body name -> class (loaded late: the classes load images)
local function classes()
    if not CLASSES then
        local Balls = require("src.balls")
        CLASSES = { standard = Balls.StandardBall, heavy = Balls.HeavyBall, sticky = Balls.StickyBall,
                    bullet = Balls.BulletBall, growing = Balls.GrowingBall, wood = Balls.WoodBall,
                    pumice = Balls.MaterialBall.Pumice, ice_block = Balls.MaterialBall.Ice, glass = Balls.MaterialBall.Glass,
                    sponge = Balls.MaterialBall.Sponge, salt = Balls.MaterialBall.Salt,
                    clay = Balls.MaterialBall.Clay, coal = Balls.MaterialBall.Coal }
    end
    return CLASSES
end

-- A stand-in ball the draw code of the bodies and Looks can read
local function fake(spec)
    local class = classes()[spec.body] or classes().standard
    local props = {}
    for _, id in ipairs(spec.props or {}) do props[id] = (props[id] or 0) + 1 end
    return setmetatable({ props = props, size = 20, sizeScale = 1, numSides = 4, jumpsLeft = 1, attachedSandCells = {} }, class), class
end

-- Particles of one property, on a loop (local coordinates, unscaled)
local function drawAura(id, t, alpha)
    local look = Looks.BY_PROP[id]
    local a = look and look.aura
    if not a then return end
    local n = math.max(2, math.min(5, math.floor(a.rate * a.life + 0.5)))
    for k = 1, n do
        local cyc = t / a.life + k / n
        local phase = cyc % 1
        local seed = math.floor(cyc) * 7 + k
        local age = phase * a.life
        local ox, oy = (hash(seed, 1) - 0.5) * 20, (hash(seed, 2) - 0.5) * 20
        if a.from == "top" then oy = -10
        elseif a.from == "bottom" then oy = 10
        elseif a.from == "sides" then ox = hash(seed, 3) < 0.5 and -10 or 10 end
        local vx = a.vx[1] + hash(seed, 4) * (a.vx[2] - a.vx[1])
        local vy = a.vy[1] + hash(seed, 5) * (a.vy[2] - a.vy[1])
        local x = ox + vx * age
        local y = oy + vy * age + 0.5 * (a.g or 0) * age * age
        local c = a.color
        if id == "spray" then c = require("src.balls.props").byId.spray.color end
        local al = (1 - phase) * alpha
        if a.flicker and hash(seed, math.floor(t * 20)) < 0.3 then al = al * 0.4 end
        love.graphics.setColor(c[1], c[2], c[3], al)
        love.graphics.rectangle("fill", math.floor(x / P) * P, math.floor(y / P) * P, P, P)
    end
end

-- Draw the ball of `spec` centred at (cx, cy). opts: alpha (dims it, for a
-- ball thrown away), still (no particles)
function BallIcon.draw(spec, cx, cy, scale, opts)
    if not spec then return end
    opts = opts or {}
    scale = scale or 1
    local ball, class = fake(spec)
    local t = love.timer.getTime()
    love.graphics.push()
    love.graphics.translate(math.floor(cx + 0.5), math.floor(cy + 0.5))
    love.graphics.scale(scale, scale)
    -- shadow
    love.graphics.setColor(0, 0, 0, 0.35 * (opts.alpha or 1))
    love.graphics.push()
    love.graphics.translate(2, 2)
    Looks.face(ball, function() love.graphics.rectangle("fill", -10, -10, 20, 20) end)
    love.graphics.pop()
    -- the body's face
    if spec.body == "standard" or not spec.body then
        love.graphics.setColor(1, 1, 1, opts.alpha or 1)
        local img = class.image
        local w, h = img:getDimensions()
        Looks.face(ball, function() love.graphics.draw(img, -10, -10, 0, 20 / w, 20 / h) end)
    else
        local c = ball:getColor()
        love.graphics.setColor(c[1], c[2], c[3], opts.alpha or 1)
        Looks.face(ball, function()
            love.graphics.rectangle("fill", -10, -10, 20, 20)
            ball:drawSpecialIndicator()
        end)
    end
    Looks.drawOnBall(ball)
    if not opts.still then
        -- (a phase per ball kind, not per place: a moving icon would jump in time)
        local phase = 0
        for _, id in ipairs(spec.props or {}) do phase = phase + #id * 0.37 end
        phase = phase + #(spec.body or "") * 0.21
        for _, id in ipairs(require("src.balls.props").list(ball)) do drawAura(id, t + phase, opts.alpha or 1) end
        if ball.props.magnet then
            for k = 0, 1 do
                local ang = t * 4 + k * math.pi
                love.graphics.setColor(k == 0 and 0.9 or 0.7, k == 0 and 0.2 or 0.7, k == 0 and 0.2 or 0.75, opts.alpha or 1)
                love.graphics.rectangle("fill", math.floor(math.cos(ang) * 17 / P) * P, math.floor(math.sin(ang) * 17 / P) * P, P, P)
            end
        end
    end
    if opts.alpha and opts.alpha < 1 then
        -- thrown away: a red cross over it
        love.graphics.setColor(0.95, 0.25, 0.2, 1)
        for k = -2, 2 do
            love.graphics.rectangle("fill", k * P - P / 2, k * P - P / 2, P, P)
            love.graphics.rectangle("fill", k * P - P / 2, -k * P - P / 2, P, P)
        end
    end
    love.graphics.pop()
end

return BallIcon
