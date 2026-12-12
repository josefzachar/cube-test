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

Carts.W, Carts.H = 40, 22     -- px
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
        -- its wheels: round, under the box (a box's flat bottom caught on
        -- the steps of a slope)
        for _, wx in ipairs({ -W / 2 + 8, W / 2 - 8 }) do
            parts[#parts + 1] = love.physics.newCircleShape(wx, H / 2 - 2, 5)
        end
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

-- An old mine cart in 5 px pixels (the cells' half): iron corners, plank
-- sides (open at the top: what rides in it shows), an iron band, wheels
local SPRITE = {
    "i......i",
    "w......w",
    "wpwpwpwp",
    "pwpwpwpw",
    "iiiiiiii",
    ".kk..kk.",
}
local PAL = { i = { 0.42, 0.42, 0.46 }, w = { 0.50, 0.33, 0.18 }, p = { 0.36, 0.23, 0.12 }, k = { 0.18, 0.18, 0.2 } }
function Carts.draw(level)
    local PixelArt = require("src.pixelart")
    for _, cart in ipairs(level.mineCarts or {}) do
        if cart.body and not cart.body:isDestroyed() then
            local x, y = cart.body:getPosition()
            love.graphics.push()
            love.graphics.translate(x, y)
            love.graphics.rotate(cart.body:getAngle())
            PixelArt.draw(SPRITE, -20, -16, PAL, 5)
            love.graphics.pop()
        end
    end
end

return Carts
