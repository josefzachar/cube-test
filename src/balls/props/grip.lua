-- src/balls/props/grip.lua - Property "grip": the first hit of a shot kills
-- most of the ball's speed and it stays about where it lands (no rolling
-- away). The hit is noted in Props.onImpact and handled in Props.update;
-- the next shot (or a reset) gives the ball its damping back.

local Grip = {}

function Grip.apply(self)
    self.gripActive, self.gripHit = false, false
end

local function release(self)
    if self.gripActive and self.gripBase then
        self.body:setLinearDamping(self.gripBase[1])
        self.body:setAngularDamping(self.gripBase[2])
    end
    self.gripActive, self.gripHit = false, false
end

function Grip:shoot(direction, power)
    release(self)
    self._grip_shoot(self, direction, power)
end

function Grip:reset(x, y)
    release(self)
    self._grip_reset(self, x, y)
end

return Grip
