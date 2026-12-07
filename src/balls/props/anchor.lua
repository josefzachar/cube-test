-- src/balls/props/anchor.lua - Property "anchor": when the ball stops it
-- holds fast where it is - on a slope, on a wall it came to rest against -
-- until the next shot (or a reset) lets it go. (The rest is noticed in
-- Props.update: Props.onRest.)

local Anchor = {}

function Anchor.apply(self)
    self.anchored = false
end

-- Hold it: a static body (nothing moves it, it moves nothing)
function Anchor.hold(self)
    if self.anchored or not self.body or self.body:isDestroyed() then return end
    self.body:setLinearVelocity(0, 0)
    self.body:setAngularVelocity(0)
    self.body:setType("static")
    self.anchored = true
end

local function release(self)
    if self.anchored and self.body and not self.body:isDestroyed() then
        self.body:setType("dynamic")
        require("src.balls.materials").apply(self) -- (its mass back)
    end
    self.anchored = false
end
Anchor.release = release

function Anchor:shoot(direction, power)
    release(self)
    self._anchor_shoot(self, direction, power)
end

function Anchor:reset(x, y)
    release(self)
    self._anchor_reset(self, x, y)
end

return Anchor
