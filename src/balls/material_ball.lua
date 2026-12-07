-- src/balls/material_ball.lua - A ball that is only its material: a body
-- class with a colour and a pattern. Everything it does - floating,
-- melting, shattering, crumbling - comes from its row in
-- src/balls/materials.lua and the rules in src/balls/status.lua.
--   MaterialBall.make(typeId, name, color, rows, palette) -> class

local BaseBall = require("src.balls.ball_base")

local MaterialBall = {}

function MaterialBall.make(typeId, name, color, rows, palette)
    local class = {}
    class.__index = class
    setmetatable(class, BaseBall)
    class.COLOR = color
    function class.new(world, x, y)
        local self = BaseBall.new(world, x, y, typeId)
        self.body:setLinearDamping(0.0)
        return setmetatable(self, class)
    end
    function class:getColor() return class.COLOR end
    function class:drawSpecialIndicator()
        require("src.pixelart").draw(rows, -10, -10, palette, 4)
    end
    function class:drawDebugInfo(x, y, yOffset)
        love.graphics.setColor(class.COLOR)
        love.graphics.print(name .. " Ball", x + 15, y + yOffset)
    end
    return class
end

-- pumice: grey with pores
MaterialBall.Pumice = MaterialBall.make(BaseBall.TYPES.PUMICE, "Pumice", { 0.62, 0.6, 0.56, 1 },
    { ".....", ".p..p", "..p..", "p...p", "..p.." }, { p = { 0.42, 0.4, 0.37, 1 } })
-- ice: pale blue, a shine
MaterialBall.Ice = MaterialBall.make(BaseBall.TYPES.ICE_BLOCK, "Ice", { 0.72, 0.9, 1, 0.92 },
    { "ww...", "w....", ".....", "....b", "...bb" }, { w = { 1, 1, 1, 0.9 }, b = { 0.55, 0.78, 0.95, 1 } })
-- glass: see-through teal, a diagonal glint
MaterialBall.Glass = MaterialBall.make(BaseBall.TYPES.GLASS, "Glass", { 0.55, 0.85, 0.82, 0.7 },
    { "w....", ".w...", "..w..", ".....", "....." }, { w = { 1, 1, 1, 0.9 } })

-- sponge: yellow with holes; darker and bluer the more water it holds
MaterialBall.Sponge = MaterialBall.make(BaseBall.TYPES.SPONGE, "Sponge", { 0.95, 0.85, 0.35, 1 },
    { ".h...", "...h.", ".h..h", "..h..", "h..h." }, { h = { 0.72, 0.6, 0.2, 1 } })
function MaterialBall.Sponge:getColor()
    local m = require("src.balls.materials").of(self)
    local k = m.absorbs and math.min(1, (self.soaked or 0) / m.absorbs) or 0
    return { 0.95 - 0.45 * k, 0.85 - 0.3 * k, 0.35 + 0.3 * k, 1 }
end

return MaterialBall
