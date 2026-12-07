-- src/void_fall.lua - The ball falls out of the level: a cartoon fall.
--
-- The camera stays at the edge; the ball spins away into the distance and
-- gets small; a moment of silence; far, far below a tiny puff and a quiet
-- "bonk". Then it is back on its last lie with a plaster on, +1 shot (the
-- plaster comes off after the next shot).

local CellTypes = require("src.cell_types")

local VoidFall = {}

local MARGIN = 40          -- px outside the level before it counts
local AWAY = 1.3           -- s: spinning away
local BONK = 1.9          -- s: the far-away landing
local BACK = 3.0           -- s: back on the lie
local WORDS = { "bonk", "...plink", "tok", "*tink*", "ow", "boing" }

VoidFall.active = nil

local function outside(level, x, y)
    local CS = CellTypes.SIZE
    local w, h = level.width * CS, level.height * CS
    if y > h + MARGIN then return 0, 1 end
    if x < -MARGIN then return -1, 0.4 end
    if x > w + MARGIN then return 1, 0.4 end
end

function VoidFall.update(Game, dt)
    local ball, level = Game.ball, Game.level
    if not (ball and ball.body and level) or ball.body:isDestroyed() then return end
    local v = VoidFall.active
    if not v then
        if ball.hasWon then return end
        local x, y = ball.body:getPosition()
        local dx, dy = outside(level, x, y)
        if dx then
            local vx = ball.body:getLinearVelocity()
            VoidFall.active = { t = 0, ball = ball, x = x, y = y, dx = dx + vx * 0.0006, dy = dy,
                                word = WORDS[math.random(#WORDS)], spin = (vx >= 0 and 1 or -1) * (6 + math.random() * 4) }
            ball.voided = true
            ball.body:setLinearVelocity(0, 0)
            ball.body:setAngularVelocity(0)
            ball.body:setActive(false)
        end
        -- the plaster comes off once the next shot has come to rest
        if ball.bandaged then
            if ball.isLaunched then ball.bandageFlew = true
            elseif ball.bandageFlew then ball.bandaged, ball.bandageFlew = nil, nil end
        end
        return
    end
    if v.ball ~= ball then VoidFall.active = nil; return end -- (the ball was replaced)
    ball.isLaunched = true -- (no shot until it is back)
    local before = v.t
    v.t = v.t + dt
    if before < BONK and v.t >= BONK then
        local Sound = require("src.sound")
        if Sound.play then pcall(Sound.play, "stone", 0.18, 0.5) end
    end
    if v.t >= BACK then
        VoidFall.active = nil
        ball.voided = nil
        ball.body:setActive(true)
        local spot = Game.lie or Game.tee
        if spot then require("src.spot").place(Game, ball, spot.x, spot.y) end
        ball.bandaged, ball.bandageFlew = true, nil
        Game.attempts = Game.attempts + 1
        require("src.events").emit("ball_voided")
        require("src.discoveries").toast("LOST IN THE VOID!  back to the last spot, +1 shot")
    end
end

-- World space, where the ball is drawn
function VoidFall.draw(ball, debug)
    local v = VoidFall.active
    if v and v.ball == ball then
        local p = math.min(1, v.t / AWAY)
        local e = 1 - (1 - p) ^ 2
        local s = 1 - 0.94 * e -- into the distance
        local qx, qy = v.x + v.dx * 90 * e, v.y + v.dy * 90 * e
        if v.t < AWAY then
            love.graphics.push()
            love.graphics.translate(qx, qy)
            love.graphics.rotate(v.spin * v.t)
            love.graphics.scale(s)
            love.graphics.translate(-v.x, -v.y)
            ball.voided = nil
            ball:draw(debug)
            ball.voided = true
            love.graphics.pop()
        end
        -- far below: a little puff and the word
        if v.t >= BONK then
            local k = math.min(1, (v.t - BONK) / 0.9)
            local a = 1 - k
            love.graphics.setColor(0.75, 0.72, 0.68, a)
            for i = 0, 5 do
                local ang = math.pi + i * math.pi / 5
                love.graphics.rectangle("fill", math.floor(qx + math.cos(ang) * (3 + 14 * k)), math.floor(qy + math.sin(ang) * (2 + 6 * k)), 3, 3)
            end
            VoidFall.font = VoidFall.font or love.graphics.newFont("fonts/pixel_font.ttf", 16)
            local prev = love.graphics.getFont()
            love.graphics.setFont(VoidFall.font)
            -- the word at a fixed size on the screen, whatever the zoom
            local x0 = love.graphics.transformPoint(0, 0)
            local x1 = love.graphics.transformPoint(1, 0)
            local z = 1.5 / math.max(0.05, math.abs(x1 - x0))
            local w = VoidFall.font:getWidth(v.word)
            love.graphics.push()
            love.graphics.translate(qx, qy - (14 + 10 * k) * z)
            love.graphics.scale(z)
            love.graphics.setColor(0, 0, 0, 0.7 * a)
            love.graphics.print(v.word, -w / 2 + 1, -15)
            love.graphics.setColor(1, 1, 1, a)
            love.graphics.print(v.word, -w / 2, -16)
            love.graphics.pop()
            love.graphics.setFont(prev)
        end
        return true
    end
    return false
end

-- A plaster on a ball that came back from the void (world space, after the ball)
function VoidFall.drawOver(ball)
    if not (ball and ball.bandaged and ball.body and not ball.voided) then return end
    local x, y = ball.body:getPosition()
    local r = (ball.size or 20) / 2
    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.rotate(ball.body:getAngle() + 0.6)
    love.graphics.setColor(0.96, 0.82, 0.64, 1)
    love.graphics.rectangle("fill", -r * 0.8, -r * 0.25, r * 1.6, r * 0.5)
    love.graphics.setColor(0.86, 0.66, 0.5, 1)
    love.graphics.rectangle("fill", -r * 0.2, -r * 0.25, r * 0.4, r * 0.5)
    love.graphics.setColor(0.7, 0.5, 0.38, 1)
    love.graphics.rectangle("fill", -r * 0.1, -r * 0.15, 1, 1)
    love.graphics.rectangle("fill", r * 0.05, r * 0.05, 1, 1)
    love.graphics.pop()
end

return VoidFall
