-- src/balls/props/jump.lua - Property "jump": click (tap) while the ball
-- flies to kick it once more, AWAY from the click (like the shot: tap under
-- the ball and it jumps up - on a phone the finger is usually below it).
-- One kick per shot.

local Jump = {}

Jump.KICK = 820       -- impulse of the kick
Jump.PER_SHOT = 1

function Jump.apply(self)
    self.jumpsLeft = 0
end

function Jump:shoot(direction, power)
    self.jumpsLeft = Jump.PER_SHOT * math.max(1, require("src.balls.props").count(self, "jump")) -- (a jump more a copy)
    self._jump_shoot(self, direction, power)
end

function Jump:reset(x, y)
    self.jumpsLeft = 0
    self._jump_reset(self, x, y)
end

-- (x, y): the click in world space. Returns true if the ball jumped.
function Jump:onAirClick(x, y)
    if not self.isLaunched or (self.jumpsLeft or 0) <= 0 or self.hasWon then return false end
    local bx, by = self.body:getPosition()
    local dx, dy = bx - x, by - y -- (away from the click)
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 1 then return false end
    self.jumpsLeft = self.jumpsLeft - 1
    -- the kick replaces the fall: stop falling first, then push
    local vx, vy = self.body:getLinearVelocity()
    self.body:setLinearVelocity(vx * 0.5, math.min(vy, 0) * 0.5)
    local m = self.body:getMass()
    self.body:applyLinearImpulse(dx / d * Jump.KICK * m / 2, dy / d * Jump.KICK * m / 2)
    self.jumpPuff = { x = bx, y = by, time = 0 }
    require("src.events").emit("ball_jumped")
    local Sound = require("src.sound")
    if Sound.play then Sound.play("grass", 0.6, 1.6) end
    return true
end

-- A ring where it jumped, and pips for jumps left
function Jump:drawJump()
    local p = self.jumpPuff
    if p then
        p.time = p.time + love.timer.getDelta()
        local a = 1 - p.time / 0.4
        if a <= 0 then self.jumpPuff = nil else
            -- four puff pixels flying apart
            local P, d = 5, 6 + p.time * 50
            love.graphics.setColor(1, 1, 1, a * 0.8)
            for _, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
                love.graphics.rectangle("fill", math.floor((p.x + o[1] * d) / P) * P, math.floor((p.y + o[2] * d) / P) * P, P, P)
            end
        end
    end
    if self.isLaunched and (self.jumpsLeft or 0) > 0 then
        local bx, by = self.body:getPosition()
        love.graphics.setColor(0.6, 1, 0.6, 0.9)
        love.graphics.rectangle("fill", math.floor(bx / 5) * 5 - 2, math.floor((by - 20) / 5) * 5, 5, 5)
    end
end

return Jump
