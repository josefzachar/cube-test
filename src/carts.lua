-- src/carts.lua - The salt mine's carts: an old mine cart on the track, a
-- box on wheels (a Box2D body open at the top: the ball can ride in it).
-- It rolls easily; knock it down a slope and it runs - and whatever timber
-- it runs into fast (a barricade, props) it smashes through.
--
-- level.mineCarts = { {body} } (from the level data's mineCarts: {x, y} px, the middle
-- of its wheels on the floor; level.carts are the sunken course's golf carts)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Carts = {}

Carts.W, Carts.H = 32, 18     -- px
Carts.SMASH = 140             -- px/s: faster than this it smashes timber it runs into
Carts.DENSITY = 3

function Carts.load(level, list)
    level.mineCarts = {}
    if not level.world then return end
    for _, c in ipairs(list or {}) do
        local W, H = Carts.W, Carts.H
        local body = love.physics.newBody(level.world, c.x, c.y - H / 2 - 3, "dynamic")
        -- the floor of the box and its two sides (open on top)
        local parts = {
            love.physics.newRectangleShape(0, H / 2 - 2, W, 4),
            love.physics.newRectangleShape(-W / 2 + 2, 0, 4, H),
            love.physics.newRectangleShape(W / 2 - 2, 0, 4, H),
        }
        for _, sh in ipairs(parts) do
            local f = love.physics.newFixture(body, sh, Carts.DENSITY)
            f:setFriction(0.02)   -- (on its wheels: it rolls)
            f:setRestitution(0.05)
            f:setUserData("cart")
        end
        body:setAngularDamping(2)
        level.mineCarts[#level.mineCarts + 1] = { body = body }
    end
end

-- Timber in front of a cart running fast goes (and a timber prop it hits)
local function smash(level, cart)
    local vx, vy = cart.body:getLinearVelocity()
    if math.abs(vx) < Carts.SMASH then return end
    local x, y = cart.body:getPosition()
    local dir = vx > 0 and 1 or -1
    local gx = math.floor((x + dir * (Carts.W / 2 + 4)) / CS)
    local y0, y1 = math.floor((y - Carts.H) / CS), math.floor((y + Carts.H / 2) / CS)
    local hit = 0
    for k = 0, 1 do
        for gy = y0, y1 do
            if level:getCellType(gx + dir * k, gy) == T.BEAM then
                level:setCellType(gx + dir * k, gy, T.EMPTY)
                hit = hit + 1
            end
        end
    end
    if hit > 0 then
        cart.body:setLinearVelocity(vx * 0.85, vy)
        local Sound = require("src.sound")
        if Sound.play then pcall(Sound.play, "stone", 0.7, 0.9) end
        require("src.events").emit("cart_smash", hit)
    end
end

function Carts.update(Game, dt)
    local level = Game.level
    for _, cart in ipairs(level and level.mineCarts or {}) do
        if cart.body and not cart.body:isDestroyed() then smash(level, cart) end
    end
end

local P = 2
function Carts.draw(level)
    for _, cart in ipairs(level.mineCarts or {}) do
        if cart.body and not cart.body:isDestroyed() then
            local x, y = cart.body:getPosition()
            love.graphics.push()
            love.graphics.translate(x, y)
            love.graphics.rotate(cart.body:getAngle())
            local W, H = Carts.W, Carts.H
            -- the box: old planks, iron bands
            love.graphics.setColor(0.45, 0.3, 0.17, 1)
            love.graphics.rectangle("fill", -W / 2, -H / 2, W, H - 4)
            love.graphics.setColor(0.33, 0.21, 0.11, 1)
            love.graphics.rectangle("fill", -W / 2 + 4, -H / 2 + 2, W - 8, H - 10)
            love.graphics.setColor(0.4, 0.4, 0.44, 1)
            love.graphics.rectangle("fill", -W / 2, -H / 2, W, P)
            love.graphics.rectangle("fill", -W / 2, H / 2 - 6, W, P)
            -- wheels
            love.graphics.setColor(0.2, 0.2, 0.22, 1)
            for _, wx in ipairs({ -W / 2 + 7, W / 2 - 7 }) do
                love.graphics.rectangle("fill", wx - 4, H / 2 - 5, 8, 8)
            end
            love.graphics.pop()
        end
    end
end

return Carts
