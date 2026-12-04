-- src/golfcourse.lua - Things of the sunken golf course (biome "course",
-- levelgen/themes.lua): golf carts (rigid bodies: knock them, they roll;
-- they block a way or make a step) and old flags stuck in the fairway
-- (decoration). The fairway itself is the TURF material (cell_types.lua).

local GolfCourse = {}

local P = 4 -- sprite pixel

---------------------------------------------------------------------------
-- Carts
---------------------------------------------------------------------------

local Cart = {}
Cart.__index = Cart
GolfCourse.Cart = Cart

Cart.W, Cart.H = 44, 16 -- body box (px); wheels below it

function Cart.new(world, x, y)
    local self = setmetatable({}, Cart)
    self.body = love.physics.newBody(world, x, y, "dynamic")
    local box = love.physics.newRectangleShape(0, -4, Cart.W, Cart.H)
    local f = love.physics.newFixture(self.body, box, 1.2)
    f:setFriction(0.4); f:setRestitution(0.15); f:setUserData("cart")
    for _, wx in ipairs({ -15, 15 }) do
        local wheel = love.physics.newCircleShape(wx, 6, 5)
        local wf = love.physics.newFixture(self.body, wheel, 1.2)
        wf:setFriction(0.05); wf:setRestitution(0.1); wf:setUserData("cart")
    end
    self.body:setAngularDamping(1.5)
    self.body:setLinearDamping(0.3)
    return self
end

-- c canopy, p post, b body, s seat, w wheel, l light
local SPRITE = {
    "..cccccccccc",
    "..p........p",
    "..p........p",
    "..p...ss...p",
    "bbbbbbbbbbbl",
    "bbbbbbbbbbbb",
    ".ww......ww.",
}
local COL = {
    c = { 0.25, 0.55, 0.32 }, p = { 0.75, 0.75, 0.72 }, b = { 0.93, 0.92, 0.86 },
    s = { 0.35, 0.22, 0.15 }, w = { 0.12, 0.12, 0.13 }, l = { 1, 0.9, 0.5 },
}

function Cart:draw()
    if not self.body or self.body:isDestroyed() then return end
    local x, y = self.body:getPosition()
    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.rotate(self.body:getAngle())
    local w = #SPRITE[1] * P
    for row, line in ipairs(SPRITE) do
        for col = 1, #line do
            local c = COL[line:sub(col, col)]
            if c then
                love.graphics.setColor(c[1], c[2], c[3], 1)
                love.graphics.rectangle("fill", -w / 2 + (col - 1) * P, -22 + (row - 1) * P, P, P)
            end
        end
    end
    love.graphics.pop()
end

function Cart:destroy()
    if self.body and not self.body:isDestroyed() then self.body:destroy() end
    self.body = nil
end

---------------------------------------------------------------------------
-- Old flags (decoration)
---------------------------------------------------------------------------

-- flags = { {x, y} } in px: the foot of the pole on the ground
function GolfCourse.drawFlags(flags)
    if not flags then return end
    local t = love.timer.getTime()
    for i, f in ipairs(flags) do
        local x, y = math.floor(f.x / P) * P, math.floor(f.y / P) * P
        love.graphics.setColor(0.7, 0.7, 0.68, 1)
        love.graphics.rectangle("fill", x, y - 12 * P, P / 2, 12 * P)
        -- a tattered flag, flapping
        local flap = math.floor((math.sin(t * 3 + i) + 1) * 1.5)
        love.graphics.setColor(0.8, 0.2, 0.18, 1)
        for row = 0, 2 do
            local len = 4 - row + ((row == 1) and (flap % 2) or 0)
            love.graphics.rectangle("fill", x + P / 2, y - (12 - row) * P, len * P, P)
        end
        love.graphics.setColor(0.6, 0.12, 0.1, 1)
        love.graphics.rectangle("fill", x + P / 2 + (2 + flap % 2) * P, y - 9 * P, P, P)
    end
end

return GolfCourse
