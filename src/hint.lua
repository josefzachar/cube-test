-- src/hint.lua - How to shoot, shown without words: on the first hole of a
-- story run, until the first shot, a hand presses next to the ball, pulls
-- back away from the hole (the aim line grows the other way, as in the game)
-- and lets go; the ball's way is dotted towards the hole. Gone while the
-- player aims; it comes only after the ball has rested QUIET seconds with no
-- touch or press (a player who is about to shoot isn't shown how).

local Hint = {}

local P = 4 -- sprite pixel
-- a pointing hand: o outline, h skin
local HAND = {
    "..oo....",
    ".ohho...",
    ".ohho...",
    ".ohhooo.",
    "oohhhhho",
    "ohhhhhho",
    "ohhhhhho",
    ".ohhhho.",
    "..oooo..",
}
local PRESSED = 0.9 -- the hand is a bit smaller while pressing

local function drawHand(x, y, scale, alpha)
    for row, line in ipairs(HAND) do
        for col = 1, #line do
            local c = line:sub(col, col)
            if c ~= "." then
                if c == "o" then love.graphics.setColor(0.1, 0.1, 0.12, alpha) else love.graphics.setColor(1, 0.92, 0.8, alpha) end
                love.graphics.rectangle("fill", x + (col - 3) * P * scale, y + (row - 1) * P * scale, P * scale, P * scale)
            end
        end
    end
end

local function dots(x0, y0, x1, y1, step, size, alpha, col)
    local dx, dy = x1 - x0, y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then return end
    love.graphics.setColor(col[1], col[2], col[3], alpha)
    for d = 0, len, step do
        love.graphics.rectangle("fill", math.floor(x0 + dx * d / len) - size / 2, math.floor(y0 + dy * d / len) - size / 2, size, size)
    end
end

Hint.QUIET = 3
local quietSince -- (when the ball came to rest, or the last touch / press)

local function ready(Game)
    local run = Game.run
    if not (run and run.mode == "story" and run.hole == 1 and run.state == "playing") then return false end
    if Game.dropTee then return false end -- (the ball still falling in: src/game_update.lua catchDrop)
    if (Game.attempts or 0) > 0 or not Game.ball or not Game.ball.body or Game.ball:isMoving() then return false end
    if Game.input and Game.input.isAiming then return false end
    if Game.touchInput and Game.touchInput.isAiming then return false end
    return true
end

function Hint.active(Game)
    local now = love.timer.getTime()
    local touched = love.mouse.isDown(1, 2) or (love.touch and #love.touch.getTouches() > 0)
    if not ready(Game) or touched then quietSince = nil; return false end
    quietSince = quietSince or now
    return now - quietSince >= Hint.QUIET
end

-- World space, after the ball
function Hint.draw(Game)
    if not Hint.active(Game) then return end
    local bx, by = Game.ball.body:getPosition()
    local hole = require("src.balls.props").holeCenter(Game.level, bx, by)
    local dx, dy = 1, -0.5
    if hole then dx, dy = hole[1] - bx, hole[2] - by - 0.6 * math.abs(hole[1] - bx) end -- (a lob)
    local len = math.sqrt(dx * dx + dy * dy)
    dx, dy = dx / len, dy / len

    local T = 2.6
    local t = (love.timer.getTime() - quietSince - Hint.QUIET) % T -- (from the start of the motion)
    local pull = 0      -- 0..1 how far the hand has pulled back
    local alpha, pressed = 1, false
    if t < 0.35 then alpha = t / 0.35
    elseif t < 0.55 then pressed = true
    elseif t < 1.45 then pressed, pull = true, (t - 0.55) / 0.9
    elseif t < 1.6 then pull = 1
    else alpha = math.max(0, 1 - (t - 1.6) / 0.5); pull = 1 end
    pull = 1 - (1 - math.min(1, pull)) ^ 2
    local reach = 110 * pull
    local sx, sy = bx + 30, by - 40 -- where the finger presses (anywhere works; up here it stays in view)
    local hx, hy = sx - dx * reach, sy - dy * reach

    if pressed or t < 1.6 then
        -- the pull (grey) and the shot (white), as the game draws them
        if pull > 0 then
            dots(sx, sy, hx, hy, 12, 7, 0.7 * alpha, { 0.6, 0.6, 0.6 })
            dots(sx, sy, sx + dx * reach * 1.4, sy + dy * reach * 1.4, 12, 7, 0.95 * alpha, { 1, 1, 1 })
        end
    end
    if t >= 1.45 and t < 2.1 then
        -- let go: the ball's way to the hole, dotted
        local k = math.min(1, (t - 1.45) / 0.4)
        local a = (1 - math.max(0, (t - 1.8) / 0.3)) * 0.8
        if hole then
            for i = 1, math.floor(12 * k) do
                local u = i / 12
                local px = bx + (hole[1] - bx) * u
                local py = by + (hole[2] - by) * u - math.sin(u * math.pi) * math.abs(hole[1] - bx) * 0.3
                love.graphics.setColor(1, 0.85, 0.2, a)
                love.graphics.rectangle("fill", math.floor(px) - 3, math.floor(py) - 3, 6, 6)
            end
        end
    end
    drawHand(math.floor(hx), math.floor(hy), pressed and PRESSED or 1, alpha)
end

return Hint
