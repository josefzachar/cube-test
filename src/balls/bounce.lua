-- src/balls/bounce.lua - A bounce off rough rock goes where the rock lies,
-- not where one cell's corner sends it. The ball is a square, the rock is
-- squares: hitting the edge of one cell in a bumpy wall threw it off at a
-- wild angle (players: "it hit one pixel and flew anywhere"). A hard hit is
-- noted (Collision.beginContact) and after the physics step the ball's new
-- direction is pulled towards the bounce off the smoothed surface - the
-- lie of the rock round the hit, Bounce.RADIUS cells - its speed kept (the
-- material's bounce stays), its spin calmed.
--
--   Bounce.note(ball, coll, kind, vx, vy)   from Collision.beginContact
--   Bounce.apply(ball, level)               after the step (Ball:updateStatus)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Bounce = {}

Bounce.RADIUS = 4        -- cells round the hit the surface is read from
Bounce.PULL = 0.85       -- how far the new direction goes towards the smooth bounce
Bounce.MIN_SPEED = 150   -- px/s into the surface: slower is rolling, not a bounce
Bounce.SPIN = 0.5        -- the spin kept

Bounce.TERRAIN = { stone = true, dirt = true, turf = true, ice = true, salt = true, gold = true,
                   glass = true, beam = true, pipe = true }

local OPEN = {
    [T.EMPTY] = true, [T.WATER] = true, [T.SPRAY_WATER] = true, [T.LAVA] = true, [T.FIRE] = true,
    [T.SMOKE] = true, [T.GAS] = true, [T.VISUAL_SAND] = true, [T.VISUAL_DIRT] = true,
}

function Bounce.note(ball, coll, kind, vx, vy, fixture)
    if type(ball) ~= "table" or not Bounce.TERRAIN[kind] or ball.smoothBounce then return end
    local nx, ny = coll:getNormal()
    local into = vx * nx + vy * ny
    if math.abs(into) < Bounce.MIN_SPEED then return end
    if into > 0 then nx, ny = -nx, -ny end -- (the contact's normal, out of the rock towards the ball)
    local px, py = coll:getPositions()
    if not px then return end
    local cx, cy = fixture:getBody():getPosition()
    ball.smoothBounce = { vx = vx, vy = vy, nx = nx, ny = ny, x = px, y = py,
                          gx = math.floor(cx / CS), gy = math.floor(cy / CS) }
end

-- The surface's normal round (x, y) px: away from the rock there
local function smoothNormal(level, x, y)
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local nx, ny, R = 0, 0, Bounce.RADIUS
    for dy = -R, R do
        local row = level.cells[gy + dy]
        for dx = -R, R do
            if dx * dx + dy * dy <= R * R + 1 then
                local c = row and row[gx + dx]
                if c and not OPEN[c.type] then nx, ny = nx - dx, ny - dy end
            end
        end
    end
    local d = math.sqrt(nx * nx + ny * ny)
    if d < 1e-6 then return nil end
    return nx / d, ny / d
end

-- After the step: the bounce Box2D made off the cell it hit is turned as
-- the cell's face is turned against the smooth surface (by PULL of that
-- angle) - what the bounce kept and lost (the material's bounce, the
-- friction) stays as it was, only its direction follows the rock's lie
function Bounce.apply(ball, level)
    local b = ball.smoothBounce
    if not b then return end
    ball.smoothBounce = nil
    if not (level and ball.body and not ball.body:isDestroyed()) then return end
    local vx, vy = ball.body:getLinearVelocity()
    -- (only a bounce: it went into the face and comes off it now - not a ball
    -- that went through, boring or ploughing)
    if vx * b.nx + vy * b.ny <= 0 then return end
    -- (only off a corner that sticks out - a cell open on two sides or more;
    -- a flat face, or a wall's foot, bounces true as it is)
    local open = 0
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local row = level.cells[b.gy + d[2]]
        local c = row and row[b.gx + d[1]]
        if c == nil or OPEN[c.type] then open = open + 1 end
    end
    if open < 2 then return end
    local sx, sy = smoothNormal(level, b.x, b.y)
    if not sx then return end
    if b.vx * sx + b.vy * sy >= 0 then return end -- (the smooth surface faces away: leave it)
    local a = math.atan2(sy, sx) - math.atan2(b.ny, b.nx)
    a = (a + math.pi) % (2 * math.pi) - math.pi
    if math.abs(a) < math.rad(4) then return end
    a = a * Bounce.PULL
    local c, s = math.cos(a), math.sin(a)
    local nvx, nvy = vx * c - vy * s, vx * s + vy * c
    -- (never turned back into the rock)
    if nvx * sx + nvy * sy < 0 then return end
    ball.body:setLinearVelocity(nvx, nvy)
    ball.body:setAngularVelocity(ball.body:getAngularVelocity() * Bounce.SPIN)
end

return Bounce
