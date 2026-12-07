-- src/spot.lua - Where the ball can be: a place in the open near a wanted
-- one. The ball goes back to its last lie after lava / the void / an undo,
-- but the level changes meanwhile (glass fused from sand, a fallen piece,
-- snow): put back into a solid it stuck there and couldn't be shot. And a
-- ball that ends up inside a solid anyway (pushed in by a fast hit) is moved
-- out of it.

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Spot = {}

Spot.HALF = 10           -- px: half the ball
Spot.INNER = 7           -- px: half the ball's core (a ball resting on a surface touches it only with its edge)
Spot.STUCK_FRAMES = 20   -- frames embedded before it is moved out
Spot.SEARCH = 30         -- cells searched around

-- what the ball can't be in
local BLOCK = {
    [T.STONE] = true, [T.DIRT] = true, [T.ICE] = true, [T.GOLD] = true, [T.GLASS] = true,
    [T.TURF] = true, [T.MUD] = true, [T.PIPE] = true, [T.SALT] = true, [T.SNOW] = true, [T.BEAM] = true,
    [T.SAND] = true, [T.NUGGET] = true, [T.LAVA] = true,
}
Spot.BLOCK = BLOCK

-- Do the cells under the square (x, y) +- half hold anything the ball can't be in?
local function blocked(level, x, y, half)
    local x1, x2 = math.floor((x - half) / CS), math.floor((x + half - 0.01) / CS)
    local y1, y2 = math.floor((y - half) / CS), math.floor((y + half - 0.01) / CS)
    if x1 < 0 or y1 < 0 or x2 >= level.width or y2 >= level.height then return true end
    for cy = y1, y2 do
        local row = level.cells[cy]
        for cx = x1, x2 do
            if BLOCK[row[cx].type] then return true end
        end
    end
    return false
end

-- ... or a body (a boulder, a fallen piece, a barrel)?
local function bodyThere(world, x, y, half, ballBody)
    if not world then return false end
    local hit = false
    world:queryBoundingBox(x - half, y - half, x + half, y + half, function(fixture)
        local body = fixture:getBody()
        if body ~= ballBody and body:getType() ~= "static" and not fixture:isSensor() then
            hit = true
            return false
        end
        return true
    end)
    return hit
end

function Spot.isFree(level, world, x, y, ballBody)
    return not blocked(level, x, y, Spot.HALF) and not bodyThere(world, x, y, Spot.HALF, ballBody)
end

-- Is the ball's core inside a solid? (Soft things don't count: it sinks
-- into sand and ploughs through snow; lava burns it.)
local HARD = {}
for t in pairs(BLOCK) do HARD[t] = true end
HARD[T.SAND], HARD[T.SNOW], HARD[T.LAVA], HARD[T.NUGGET] = nil, nil, nil, nil
function Spot.embedded(level, x, y)
    local half = Spot.INNER
    local x1, x2 = math.floor((x - half) / CS), math.floor((x + half - 0.01) / CS)
    local y1, y2 = math.floor((y - half) / CS), math.floor((y + half - 0.01) / CS)
    for cy = math.max(0, y1), math.min(level.height - 1, y2) do
        local row = level.cells[cy]
        for cx = math.max(0, x1), math.min(level.width - 1, x2) do
            if HARD[row[cx].type] then return true end
        end
    end
    return false
end

-- The nearest free place to (x, y): straight up first (it lay on the
-- ground there), then rings around it. Returns x, y (or nil).
function Spot.free(level, world, x, y, ballBody)
    if Spot.isFree(level, world, x, y, ballBody) then return x, y end
    for dy = 1, Spot.SEARCH do
        local yy = y - dy * CS
        if Spot.isFree(level, world, x, yy, ballBody) then return x, yy end
    end
    for r = 1, Spot.SEARCH do
        for i = -r, r do
            for _, d in ipairs({ { i, -r }, { i, r }, { -r, i }, { r, i } }) do
                local xx, yy = x + d[1] * CS, y + d[2] * CS
                if Spot.isFree(level, world, xx, yy, ballBody) then return xx, yy end
            end
        end
    end
    return nil
end

-- Put the ball at (x, y), or at the nearest free place to it
function Spot.place(Game, ball, x, y)
    local fx, fy = Spot.free(Game.level, Game.world, x, y, ball.body)
    ball:reset(fx or x, fy or y)
    return fx or x, fy or y
end

-- Every frame (src/game_update.lua): a ball whose core has been inside a
-- solid for a moment is moved out (to the nearest free place)
function Spot.update(Game)
    local ball, level = Game.ball, Game.level
    if not (ball and ball.body and level) or ball.voided or ball.hasWon then return end
    -- (only a ball that hardly moves: the ghost, the digger and the bullet
    -- go through solids on purpose, fast)
    local vx, vy = ball.body:getLinearVelocity()
    local x, y = ball.body:getPosition()
    if vx * vx + vy * vy < 60 * 60 and Spot.embedded(level, x, y) then
        ball.embeddedFrames = (ball.embeddedFrames or 0) + 1
        if ball.embeddedFrames >= Spot.STUCK_FRAMES then
            ball.embeddedFrames = 0
            local fx, fy = Spot.free(level, Game.world, x, y, ball.body)
            if fx then
                ball:reset(fx, fy)
                if Game.lie and Game.lie.x == x and Game.lie.y == y then Game.lie = { x = fx, y = fy } end
            end
        end
    else
        ball.embeddedFrames = 0
    end
end

return Spot
