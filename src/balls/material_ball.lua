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

-- salt: rough off-white crystal, grey grains
MaterialBall.Salt = MaterialBall.make(BaseBall.TYPES.SALT, "Salt", { 0.93, 0.9, 0.86, 1 },
    { "w..g.", "..g..", "g...w", "...g.", ".g..." }, { w = { 1, 1, 1, 1 }, g = { 0.7, 0.68, 0.66, 1 } })

-- clay: soft red-brown, thumb marks; baked (src/balls/status.lua) it is
-- ceramic - pale glazed terracotta with a shine
local CLAY_ROWS = { ".....", ".d...", "...d.", "d....", "..d.." }
local CLAY_PAL = { d = { 0.5, 0.28, 0.18, 1 } }
local CERAMIC_ROWS = { "ww...", "w....", "..r..", ".....", "r...r" }
local CERAMIC_PAL = { w = { 1, 1, 1, 0.85 }, r = { 0.75, 0.4, 0.25, 1 } }
MaterialBall.Clay = MaterialBall.make(BaseBall.TYPES.CLAY, "Clay", { 0.7, 0.42, 0.28, 1 }, CLAY_ROWS, CLAY_PAL)
function MaterialBall.Clay:getColor()
    if self.baked then return { 0.92, 0.66, 0.5, 1 } end
    return MaterialBall.Clay.COLOR
end
function MaterialBall.Clay:drawSpecialIndicator()
    if self.baked then require("src.pixelart").draw(CERAMIC_ROWS, -10, -10, CERAMIC_PAL, 4)
    else require("src.pixelart").draw(CLAY_ROWS, -10, -10, CLAY_PAL, 4) end
end

-- coal: black with dull facets; lit (an ember) its cracks glow orange,
-- dimmer as it goes out
local COAL_ROWS = { "f..c.", ".c...", "...cf", "c....", "..c.." }
MaterialBall.Coal = MaterialBall.make(BaseBall.TYPES.COAL, "Coal", { 0.16, 0.15, 0.15, 1 }, COAL_ROWS,
    { f = { 0.35, 0.34, 0.36, 1 }, c = { 0.08, 0.08, 0.08, 1 } })
function MaterialBall.Coal:drawSpecialIndicator()
    local pal = { f = { 0.35, 0.34, 0.36, 1 }, c = { 0.08, 0.08, 0.08, 1 } }
    if self.ember then
        local m = require("src.balls.materials").of(self)
        local k = math.min(1, self.ember / math.max(1, (m.smoulders or 1) * 0.3))
        local flick = 0.85 + 0.15 * math.sin(love.timer.getTime() * 9)
        pal.c = { 1 * flick, (0.35 + 0.25 * k) * flick, 0.08, 1 }
        pal.f = { 0.55, 0.2, 0.1, 1 }
    end
    require("src.pixelart").draw(COAL_ROWS, -10, -10, pal, 4)
end

return MaterialBall
