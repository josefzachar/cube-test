-- src/balls/wood_ball.lua - The wooden ball (docs/BALL_MATERIALS.md): light,
-- it floats, and it burns. All of that comes from its material
-- (src/balls/materials.lua: density 0.6, flammable) and the rules in
-- src/balls/status.lua - this file is only its body and its look.

local BaseBall = require("src.balls.ball_base")

local WoodBall = {}
WoodBall.__index = WoodBall
setmetatable(WoodBall, BaseBall)

WoodBall.COLOR = { 0.72, 0.5, 0.28, 1 }

function WoodBall.new(world, x, y)
    local self = BaseBall.new(world, x, y, BaseBall.TYPES.WOOD)
    self.fixture:destroy()
    -- lighter than the basic ball (2): the same shot flies a little faster,
    -- a blast throws it further
    self.fixture = love.physics.newFixture(self.body, self.shape, 1.6)
    self.fixture:setFriction(0.6)
    self.fixture:setUserData("ball")
    self.body:setLinearDamping(0.0)
    return setmetatable(self, WoodBall)
end

function WoodBall:getColor()
    -- charring as it burns (src/balls/status.lua: fuel)
    local Materials = require("src.balls.materials")
    local full = Materials.forBody("wood").flammable
    local burnt = self.burning and 1 - (self.fuel or full) / full or 0
    local k = 1 - 0.7 * burnt
    local c = WoodBall.COLOR
    return { c[1] * k, c[2] * k, c[3] * k, 1 }
end

function WoodBall:drawSpecialIndicator()
    -- the grain: rings and a knot (4 px pixels)
    require("src.pixelart").draw({ ".....", "dd.dd", ".....", "dd.k.", "....." }, -10, -10,
        { d = { 0.5, 0.32, 0.16, 1 }, k = { 0.4, 0.24, 0.1, 1 } }, 4)
end

function WoodBall:drawDebugInfo(x, y, yOffset)
    love.graphics.setColor(WoodBall.COLOR)
    love.graphics.print("Wood Ball", x + 15, y + yOffset)
end

function WoodBall:getWaterDragCoefficient() return 0.012 end
function WoodBall:getSandDragCoefficient() return 0.02 end
function WoodBall:getPowerMultiplier() return 1.0 end
function WoodBall:getAngularMultiplier() return 40 end

return WoodBall
