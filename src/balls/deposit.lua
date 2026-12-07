-- src/balls/deposit.lua - A deposit ("nános"): a layer the world leaves on
-- the ball for a while - mud it stopped in, sand and snow a sticky ball picks
-- up. Not an upgrade (a coating: src/balls/materials.lua COATINGS), and it
-- isn't chosen: it comes and goes by what happens.
--
-- * at most one deposit on a ball (another kind takes its place)
-- * seen as real pixels stuck round the ball's face (they turn with it)
-- * it only ADDS to the ball: mass and bounce per grain (Materials.apply
--   reads Deposit.extra) - no rules by its name
-- * it goes only by an event, never with time (not in flight): water washes
--   it off, fire burns it off, a hard hit shakes it off (each kind says
--   which of these it gives way to)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Deposit = {}

Deposit.MAX = 14 -- grains on a ball (the ring round its face has 24 places)

-- per grain: mass (a fraction of the ball's), bounce (added); what it gives
-- way to: washes (water), burns (fire, lava, a burning ball), shake (a hit
-- harder than this, px/s); cell: what falls off when it's shaken off
Deposit.KINDS = {
    mud  = { mass = 0.04, bounce = -0.04, washes = true, burns = true, shake = 520, cell = T.DIRT,
             colors = { { 0.34, 0.24, 0.14 }, { 0.42, 0.3, 0.17 }, { 0.27, 0.19, 0.11 } } },
    sand = { mass = 0.03, bounce = -0.02, washes = true, shake = 380, cell = T.SAND,
             colors = { { 0.9, 0.8, 0.5 }, { 0.95, 0.86, 0.58 }, { 0.82, 0.72, 0.44 } } },
    snow = { mass = 0.015, bounce = -0.02, washes = true, burns = true, shake = 380, cell = T.SNOW,
             colors = { { 0.95, 0.97, 1 }, { 0.86, 0.91, 1 }, { 1, 1, 1 } } },
}
-- which deposit a cell type gives a ball that collects (Materials `collects`)
Deposit.FROM_CELL = { sand = "sand", snow = "snow" }

-- the ring of places round the 20 px face (4 px pixels), in a fixed shuffle
local P = 4
local RING = {}
for i = -1, 5 do
    for j = -1, 5 do
        if i == -1 or j == -1 or i == 5 or j == 5 then RING[#RING + 1] = { -10 + i * P, -10 + j * P } end
    end
end
do
    local seed = 7
    for i = #RING, 2, -1 do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local j = seed % i + 1
        RING[i], RING[j] = RING[j], RING[i]
    end
end

function Deposit.count(ball)
    local d = ball and ball.deposit
    return d and #d.grains or 0
end

-- What the deposit adds to field ("mass", "bounce") - 0 without one
function Deposit.extra(ball, field)
    local d = ball and ball.deposit
    if not d then return 0 end
    return (Deposit.KINDS[d.kind][field] or 0) * #d.grains
end

-- (the mass changes after the physics step: a pick-up comes from a contact)
local function refresh(ball)
    ball.depositDirty = true
end

-- Add n grains of `kind` (another kind on it goes first). Returns how many stuck.
function Deposit.add(ball, kind, n)
    if not (ball and ball.body and Deposit.KINDS[kind]) then return 0 end
    if ball.deposit and ball.deposit.kind ~= kind then ball.deposit = nil end
    ball.deposit = ball.deposit or { kind = kind, grains = {} }
    local g = ball.deposit.grains
    local colors = Deposit.KINDS[kind].colors
    local added = 0
    while added < n and #g < Deposit.MAX do
        g[#g + 1] = { color = colors[math.random(1, #colors)] }
        added = added + 1
    end
    if added > 0 then
        refresh(ball)
        require("src.events").emit("deposit_added", kind)
    end
    return added
end

-- Pick up the cell at (gx, gy) of the level into the deposit (a sticky ball
-- touching sand or snow). Returns true if it did.
function Deposit.pick(ball, level, gx, gy)
    local t = level:getCellType(gx, gy)
    local kind = (t == T.SAND and "sand") or (t == T.SNOW and "snow")
    if not kind or Deposit.count(ball) >= Deposit.MAX then return false end
    if Deposit.add(ball, kind, 1) == 0 then return false end
    level:setCellType(gx, gy, T.EMPTY)
    require("src.events").emit("sand_stuck")
    return true
end

-- Gone: by "water", "fire" or "hit" - only if the kind gives way to it
-- (level: the grains a hit knocks off fly off as cells). Returns true if gone.
function Deposit.remove(ball, why, level)
    local d = ball and ball.deposit
    if not d then return false end
    local k = Deposit.KINDS[d.kind]
    if why == "water" and not k.washes then return false end
    if why == "fire" and not k.burns then return false end
    if why == "hit" and level and ball.body then
        local x, y = ball.body:getPosition()
        local CS = CellTypes.SIZE
        local list = require("src.collision").sandToConvert
        for _ = 1, math.min(6, #d.grains) do
            local gx, gy = math.floor(x / CS) + math.random(-1, 1), math.floor(y / CS) - 1
            if level:getCellType(gx, gy) == T.EMPTY then
                list[#list + 1] = { x = gx, y = gy, originalType = k.cell, shouldConvert = true,
                                    vx = math.random(-150, 150), vy = -math.random(60, 200) }
            end
        end
    end
    ball.deposit = nil
    if ball.body then refresh(ball) end
    require("src.events").emit("deposit_lost", why)
    return true
end

-- Drop it where the ball is (the ball is swapped for another): the grains
-- fall as cells
function Deposit.drop(ball, level)
    local d = ball and ball.deposit
    if not (d and level and ball.body) then ball.deposit = nil; return end
    local k = Deposit.KINDS[d.kind]
    local CS = CellTypes.SIZE
    local x, y = ball.body:getPosition()
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    for i = 1, #d.grains do
        local a = i / #d.grains * math.pi * 2
        local cx, cy = math.floor(gx + math.cos(a) * 1.5 + 0.5), math.floor(gy + math.sin(a) * 1.5 + 0.5)
        if level:getCellType(cx, cy) == T.EMPTY then level:setCellType(cx, cy, k.cell == T.DIRT and T.SAND or k.cell) end
    end
    ball.deposit = nil
end

-- A hit (Collision.beginContact): noted; shaken off after the physics step
-- (Deposit.update)
function Deposit.noteHit(ball, impact)
    if ball.deposit then ball.depositHit = math.max(ball.depositHit or 0, impact) end
end

-- Every frame (src/balls/status.lua): water washes it, fire burns it, a
-- hard hit shakes it off
function Deposit.update(ball, level, wet, hot)
    local hit = ball.depositHit
    ball.depositHit = nil
    if ball.depositDirty then
        ball.depositDirty = nil
        require("src.balls.materials").apply(ball)
    end
    local d = ball.deposit
    if not d then return end
    if wet and Deposit.remove(ball, "water") then return end
    if hot and Deposit.remove(ball, "fire") then return end
    if hit and hit > Deposit.KINDS[d.kind].shake then Deposit.remove(ball, "hit", level) end
end

-- In the ball's own frame (src/balls/looks.lua): the grains round its face
function Deposit.draw(ball)
    local d = ball.deposit
    if not d then return end
    for i, g in ipairs(d.grains) do
        local p = RING[i]
        love.graphics.setColor(g.color[1], g.color[2], g.color[3], 1)
        love.graphics.rectangle("fill", p[1], p[2], P, P)
    end
end

return Deposit
