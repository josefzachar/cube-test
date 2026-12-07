-- src/balls/props/tip.lua - Upgrade "tip" (a steel tip): any ball bores
-- through what it flies into, like the bullet - sand, earth, ice, glass,
-- salt, fallen pieces - paying their hardness out of energy its shot gave it
-- (src/balls/bullet_ball.lua: BulletBall.bore). Boring is not a hard hit:
-- the ball doesn't stop, nor go off, nor break on the cells it bores.

local Tip = {}

Tip.ENERGY = 1.6 -- penetration energy per unit of shot power (the bullet: 2.2)

function Tip.apply(self)
    self.penetrationEnergy = 0
end

function Tip:shoot(direction, power)
    self.penetrationEnergy = power * Tip.ENERGY
    return self._tip_shoot(self, direction, power)
end

function Tip:reset(x, y)
    self.penetrationEnergy = 0
    return self._tip_reset(self, x, y)
end

function Tip:update(dt)
    require("src.balls.bullet_ball").bore(self, dt)
    return self._tip_update(self, dt)
end

return Tip
