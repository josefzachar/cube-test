-- src/golfcourse.lua - Things of the sunken golf course (biome "course",
-- levelgen/themes.lua): golf carts (rigid bodies: knock them, they roll;
-- they block a way or make a step), old flags stuck in the fairway
-- (decoration) and sprinklers, still watering after all these years: their
-- spray turns the bunker next to them into mud (src/mud.lua). The fairway
-- itself is the TURF material (cell_types.lua).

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

---------------------------------------------------------------------------
-- Sprinklers
---------------------------------------------------------------------------

GolfCourse.SPRAY_ON, GolfCourse.SPRAY_OFF = 2.5, 3.5 -- seconds
GolfCourse.SPRAY_EVERY = 0.09                       -- a drop this often while on
GolfCourse.SPRAY_TOTAL = 70                         -- then it runs dry

-- sprinklers = { {x, y, dir} }: x, y the cell the head sits in (on the
-- ground), dir which way it sprays (-1 / 1)
function GolfCourse.loadSprinklers(list)
    local out = {}
    for i, s in ipairs(list or {}) do
        if s.x and s.y then
            out[#out + 1] = { x = s.x, y = s.y, dir = s.dir or 1, t = i * 1.3, drip = 0, left = GolfCourse.SPRAY_TOTAL, k = 0 }
        end
    end
    return out
end

function GolfCourse.update(level, dt)
    GolfCourse.updatePipes(level, dt)
    if not (level and level.sprinklers) then return end
    local T = require("src.cell_types").TYPES
    local cycle = GolfCourse.SPRAY_ON + GolfCourse.SPRAY_OFF
    for _, s in ipairs(level.sprinklers) do
        s.t = s.t + dt
        s.on = s.left > 0 and (s.t % cycle) < GolfCourse.SPRAY_ON
        if s.on then
            s.drip = s.drip + dt
            while s.drip >= GolfCourse.SPRAY_EVERY do
                s.drip = s.drip - GolfCourse.SPRAY_EVERY
                -- a drop somewhere along the arc (the head sweeps back and forth)
                s.k = (s.k % 5) + 1
                local reach = 3 + s.k -- (4-8 cells: onto the bunker)
                local x = s.x + s.dir * reach
                local y = s.y - 2 - math.floor(reach * (10 - reach) / 8)
                if level:getCellType(x, y) == T.EMPTY then
                    level:setCellType(x, y, T.SPRAY_WATER)
                    s.left = s.left - 1
                end
            end
        end
    end
end

function GolfCourse.drawSprinklers(level)
    if not (level and level.sprinklers) then return end
    local CS = require("src.cell_types").SIZE
    local t = love.timer.getTime()
    for _, s in ipairs(level.sprinklers) do
        local x, y = s.x * CS, (s.y + 1) * CS
        love.graphics.setColor(0.45, 0.47, 0.5, 1)
        love.graphics.rectangle("fill", x + 2, y - 2 * P, P + 2, 2 * P)
        love.graphics.setColor(0.65, 0.67, 0.7, 1)
        local nod = s.on and math.floor(math.sin(t * 8) + 1) or 0
        love.graphics.rectangle("fill", x + 2 + s.dir * nod, y - 3 * P, P + 2, P)
        if s.on then -- a fine mist at the nozzle
            love.graphics.setColor(0.7, 0.85, 1, 0.6)
            love.graphics.rectangle("fill", x + 2 + s.dir * (P + 2), y - 4 * P, P / 2, P / 2)
        end
    end
end

---------------------------------------------------------------------------
-- Old irrigation pipes in the rock: a blast that bursts one sets a jet of
-- water gushing up from the break for a while (onto a bunker: mud, onto
-- lava: steam and stone)
---------------------------------------------------------------------------

GolfCourse.JET_TIME = 5      -- seconds a burst pipe gushes
GolfCourse.JET_TOTAL = 140   -- water cells it gives at most

-- pipes = { {cells = {x1, y1, x2, y2, ...}} }
function GolfCourse.loadPipes(list)
    local out = {}
    for _, p in ipairs(list or {}) do
        if p.cells and #p.cells >= 2 then out[#out + 1] = { cells = p.cells, check = 0 } end
    end
    return out
end

function GolfCourse.updatePipes(level, dt)
    if not (level and level.pipes) then return end
    local T = require("src.cell_types").TYPES
    for _, p in ipairs(level.pipes) do
        if not p.burst then
            p.check = p.check - dt
            if p.check <= 0 then
                p.check = 0.2
                for k = 1, #p.cells, 2 do
                    local x, y = p.cells[k], p.cells[k + 1]
                    if level:getCellType(x, y) ~= T.PIPE then
                        p.burst = { x = x, y = y, t = 0, left = GolfCourse.JET_TOTAL }
                        require("src.events").emit("pipe_burst")
                        break
                    end
                end
            end
        elseif p.burst.t < GolfCourse.JET_TIME and p.burst.left > 0 then
            local b = p.burst
            b.t = b.t + dt
            -- a column of spray above the break, wobbling
            for _ = 1, 3 do
                local h = math.random(1, 9)
                local x = b.x + math.floor(math.sin(b.t * 7 + h) * 1.5 + 0.5)
                local y = b.y - h
                if level:getCellType(x, y) == T.EMPTY then
                    level:setCellType(x, y, T.SPRAY_WATER)
                    b.left = b.left - 1
                end
            end
        end
    end
end

return GolfCourse
