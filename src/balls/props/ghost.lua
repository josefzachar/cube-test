-- src/balls/props/ghost.lua - Property "ghost": once a shot the ball flies
-- through a thin wall (up to Props.GHOST_THICK cells) as if it weren't there.
-- The test and the passing are in src/balls/props.lua (Props.ghostPasses),
-- called from the contact callbacks (src/collision.lua).

local Ghost = {}

function Ghost.apply(self)
    self.ghostLeft, self.ghosting = 0, false
end

function Ghost:shoot(direction, power)
    self.ghostLeft, self.ghosting = 1, false
    self._ghost_shoot(self, direction, power)
end

function Ghost:reset(x, y)
    self.ghostLeft, self.ghosting = 0, false
    self._ghost_reset(self, x, y)
end

return Ghost
