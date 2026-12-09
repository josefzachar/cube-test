-- src/balls/props/tricks.lua - Upgrades that change how a shot is played
-- (src/balls/props.lua LIST, after the steel tip):
--   recall        tap in flight: back towards where it was shot from
--   hop           tap in flight: a jump ahead along its flight, through
--                 anything (once a shot - a copy more: once more)
--   gravity       tap in flight: it falls upward for a second
--   wind          tap in flight: a gust blows the loose cells round it away
--   split         the first hit of a shot throws off shards (they pick up
--                 coins and gold for a few seconds; only the ball counts for
--                 the portal)
--   heavy_hit     for a moment after a hit it weighs as metal (Materials.weight)
--   powder_trail  lays a gunpowder fuse; the next shot lights where it began
--   lucky         a hard hit may knock out a few gold nuggets
--   aim           while aiming, dots show where the shot will fly (up to
--                 what it hits first)
--   bomber        drops bombs as it flies (2, a copy more: +1): each falls
--                 and goes off on what it lands on
-- A tap fires every tap upgrade the ball has (and the double jump).

local CellTypes = require("src.cell_types")
local Events = require("src.events")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Tricks = {}

Tricks.HOP_CELLS = 9
Tricks.FLIP_TIME = 1.0
Tricks.RECALL_SPEED = 650
Tricks.WIND_RADIUS = 14     -- cells (a copy more: +4)
Tricks.WIND_PUSH = 10       -- cells it throws a loose cell
Tricks.WIND_SHOVE = 520     -- px/s it gives loose pieces, barrels at the gust's heart
Tricks.SHARD_TIME = 4
Tricks.SHARD_PROPS = { sand_trail = true, lava_trail = true, magnet = true, greedy = true, acid = true,
                       digger = true, fiery = true, seeker = true }
Tricks.HEAVY_TIME = 0.3
Tricks.HEAVY_WEIGHT = 4
Tricks.LUCKY_CHANCE = 0.25
Tricks.BOMB_FIRST = 0.3   -- s after the shot, the first bomb
Tricks.BOMB_EVERY = 0.4   -- s between bombs
Tricks.BOMB_BLAST = 4     -- cells
Tricks.BOMB_AWAY = 8      -- cells from where it was shot before the first bomb
Tricks.AIM_TIME = 2.5     -- s of the flight the aim shows

local function Props() return require("src.balls.props") end
local function count(ball, id) return Props().count(ball, id) end

local SOLID = { [T.STONE] = true, [T.DIRT] = true, [T.ICE] = true, [T.GOLD] = true, [T.GLASS] = true, [T.TURF] = true,
                [T.MUD] = true, [T.PIPE] = true, [T.SALT] = true, [T.SNOW] = true, [T.BEAM] = true, [T.SAND] = true }
local function freeAt(level, x, y, half)
    for gy = math.floor((y - half) / CS), math.floor((y + half - 0.01) / CS) do
        for gx = math.floor((x - half) / CS), math.floor((x + half - 0.01) / CS) do
            if gx < 0 or gy < 0 or gx >= level.width or gy >= level.height or SOLID[level:getCellType(gx, gy)] then return false end
        end
    end
    return true
end

---------------------------------------------------------------------------
-- A shot begins: the tricks are ready again
---------------------------------------------------------------------------
local function arm(ball, level)
    ball.trickArmed = true
    ball.recallLeft, ball.hopLeft = count(ball, "recall"), count(ball, "hop")
    ball.flipLeft, ball.windLeft = count(ball, "gravity"), count(ball, "wind")
    ball.splitDone = false
    ball.shotFrom = { ball.body:getPosition() }
    ball.bombsLeft = ball.props.bomber and (1 + count(ball, "bomber")) or 0
    ball.bombTimer = Tricks.BOMB_FIRST
    -- the fuse laid by the last shot is lit by this one
    -- (the grains fall: where the fuse began, or below it)
    if ball.powderStart and level then
        local p = ball.powderStart
        local Powder = require("src.powder")
        local lit = false
        for dy = 0, 60 do
            for dx = 0, 2 do
                local x = p[1] + (dx == 2 and -1 or dx)
                if not lit and level:getCellType(x, p[2] + dy) == T.POWDER then lit = Powder.ignite(level, x, p[2] + dy) end
            end
            if lit then break end
        end
    end
    ball.powderStart, ball.powderTimer = nil, 0
end

---------------------------------------------------------------------------
-- A tap in flight
---------------------------------------------------------------------------
function Tricks.tap(ball, x, y, level)
    if not (ball and ball.body and ball.isLaunched) then return false end
    level = level or ball.level
    local used = false
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    local bx, by = ball.body:getPosition()
    if (ball.recallLeft or 0) > 0 and ball.shotFrom then
        local dx, dy = ball.shotFrom[1] - bx, ball.shotFrom[2] - by
        local d = math.sqrt(dx * dx + dy * dy)
        if d > CS then
            ball.recallLeft = ball.recallLeft - 1
            local v = math.max(sp, Tricks.RECALL_SPEED)
            ball.body:setLinearVelocity(dx / d * v, dy / d * v - 120) -- (a little lift: it arcs back)
            Events.emit("ball_recalled")
            used = true
        end
    end
    if not used and (ball.hopLeft or 0) > 0 and sp > 20 and level then
        -- forward along its flight to the furthest free spot within HOP_CELLS
        local dx, dy = vx / sp, vy / sp
        local half = (ball.size or 20) / 2
        for k = Tricks.HOP_CELLS, 2, -1 do
            local tx, ty = bx + dx * k * CS, by + dy * k * CS
            if freeAt(level, tx, ty, half) then
                ball.body:setPosition(tx, ty)
                ball.hopLeft = ball.hopLeft - 1
                ball.hopFlash = { bx, by, tx, ty, t = 0 }
                Events.emit("ball_hopped")
                used = true
                break
            end
        end
    end
    if (ball.flipLeft or 0) > 0 and not ball.flipT then
        ball.flipLeft = ball.flipLeft - 1
        ball.flipT = Tricks.FLIP_TIME
        ball.flipBase = ball.body:getGravityScale()
        ball.body:setGravityScale(-math.abs(ball.flipBase))
        Events.emit("ball_flipped")
        used = true
    end
    if (ball.windLeft or 0) > 0 and level then
        ball.windLeft = ball.windLeft - 1
        Tricks.gust(level, bx, by, Tricks.WIND_RADIUS + 4 * (count(ball, "wind") - 1))
        ball.gustFlash = { bx, by, t = 0 }
        used = true
    end
    return used
end

-- A gust from (x, y) px: the loose cells within r cells are blown away from it
local LOOSE = { [T.SAND] = true, [T.WATER] = true, [T.SPRAY_WATER] = true, [T.POWDER] = true, [T.GAS] = true,
                [T.NUGGET] = true, [T.SMOKE] = true }
function Tricks.gust(level, x, y, r)
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local cells = {}
    for dy = -r, r do
        for dx = -r, r do
            local d2 = dx * dx + dy * dy
            if d2 <= r * r and d2 > 0 and LOOSE[level:getCellType(gx + dx, gy + dy)] then cells[#cells + 1] = { dx, dy, d2 } end
        end
    end
    -- (the far ones first: they make room for the near ones)
    table.sort(cells, function(a, b) return a[3] > b[3] end)
    local moved = 0
    for _, c in ipairs(cells) do
        local d = math.sqrt(c[3])
        local ux, uy = c[1] / d, c[2] / d
        local sx, sy = gx + c[1], gy + c[2]
        local t = level:getCellType(sx, sy)
        local tx, ty
        for k = Tricks.WIND_PUSH, 1, -1 do
            local nx, ny = math.floor(sx + ux * k + 0.5), math.floor(sy + uy * k + 0.5)
            if level:getCellType(nx, ny) == T.EMPTY then tx, ty = nx, ny; break end
        end
        if tx then
            level:setCellType(sx, sy, T.EMPTY)
            level:setCellType(tx, ty, t)
            moved = moved + 1
        end
    end
    -- loose pieces and barrels round it: shoved away (less further off)
    local function shove(body)
        if not body or body:isDestroyed() then return end
        local px, py = body:getPosition()
        local dx, dy = px - x, py - y
        local d = math.sqrt(dx * dx + dy * dy)
        local reach = r * CS
        if d < 1 or d > reach then return end
        local v = Tricks.WIND_SHOVE * (1 - d / reach)
        local m = body:getMass()
        body:applyLinearImpulse(dx / d * v * m, (dy / d * v - v * 0.3) * m)
    end
    for _, b in ipairs(level.boulders or {}) do shove(b.body) end
    for _, b in ipairs(level.barrels or {}) do if not b.exploded then shove(b.body) end end
    if moved > 0 then Events.emit("wind_blew", moved) end
    return moved
end

---------------------------------------------------------------------------
-- A hit (Props.onImpact, in the collision callback: only remember it)
---------------------------------------------------------------------------
function Tricks.impact(ball, speed, x, y, vx, vy)
    if speed > 150 and Props().has(ball, "heavy_hit") then ball.heavyT = Tricks.HEAVY_TIME end
    if speed > 150 and Props().has(ball, "split") and ball.isLaunched and not ball.splitDone then
        ball.splitDone = true
        ball.pendingSplit = { x = x, y = y, vx = vx or 0, vy = vy or 0 }
    end
    if speed > 300 and Props().has(ball, "lucky") and (ball.luckyCool or 0) <= 0 then
        ball.luckyCool = 0.5
        if math.random() < Tricks.LUCKY_CHANCE * count(ball, "lucky") then ball.pendingLucky = { x = x, y = y } end
    end
end

-- How heavy it is now, against its material (heavy hit: metal for a moment)
function Tricks.weightFactor(ball)
    if ball and (ball.heavyT or 0) > 0 then return Tricks.HEAVY_WEIGHT end
    return 1
end

---------------------------------------------------------------------------
-- Every frame (Props.update)
---------------------------------------------------------------------------
function Tricks.update(ball, dt, level)
    if ball.isLaunched and not ball.trickArmed then arm(ball, level)
    elseif not ball.isLaunched then ball.trickArmed = false end
    if ball.heavyT then ball.heavyT = ball.heavyT - dt; if ball.heavyT <= 0 then ball.heavyT = nil end end
    if ball.luckyCool then ball.luckyCool = ball.luckyCool - dt end
    -- gravity flip: up for FLIP_TIME, then as before
    if ball.flipT then
        ball.flipT = ball.flipT - dt
        if ball.flipT <= 0 or not ball.isLaunched then
            ball.flipT = nil
            ball.body:setGravityScale(ball.flipBase or 1)
        end
    end
    for _, f in ipairs({ "hopFlash", "gustFlash" }) do
        if ball[f] then ball[f].t = ball[f].t + dt; if ball[f].t > 0.35 then ball[f] = nil end end
    end
    -- the powder trail: a fuse behind it while it flies
    if ball.isLaunched and ball.props.powder_trail then
        ball.powderTimer = (ball.powderTimer or 0) - dt
        if ball.powderTimer <= 0 then
            local cx, cy = Props().cellBehind(ball)
            if cx and level:getCellType(cx, cy) == T.EMPTY then
                level:setCellType(cx, cy, T.POWDER)
                ball.powderStart = ball.powderStart or { cx, cy }
                ball.powderTimer = 0.03
            end
        end
    end
    -- bomber: a bomb now and then while it flies
    if ball.isLaunched and (ball.bombsLeft or 0) > 0 then
        ball.bombTimer = ball.bombTimer - dt
        -- (not by the tee: only once it is well away from where it was shot
        -- and there is air under it - its bombs mustn't crater its own lie)
        local x, y = ball.body:getPosition()
        local from = ball.shotFrom or { x, y }
        local away = (x - from[1]) ^ 2 + (y - from[2]) ^ 2 >= (Tricks.BOMB_AWAY * CS) ^ 2
        local gx, gy = math.floor(x / CS), math.floor(y / CS)
        local air = true
        for k = 1, 3 do if level:getCellType(gx, gy + k) ~= T.EMPTY then air = false end end
        if ball.bombTimer <= 0 and away and air then
            ball.bombTimer, ball.bombsLeft = Tricks.BOMB_EVERY, ball.bombsLeft - 1
            local vx, vy = ball.body:getLinearVelocity()
            level.bombs = level.bombs or {}
            level.bombs[#level.bombs + 1] = { x = x, y = y + 6, vx = vx * 0.5, vy = math.max(vy * 0.5, 0), t = 0 }
            Events.emit("bomb_dropped")
        end
    end
    Tricks.updateBombs(level, dt, ball)
    -- lucky: gold out of the hit
    if ball.pendingLucky then
        local p = ball.pendingLucky
        ball.pendingLucky = nil
        local gx, gy = math.floor(p.x / CS), math.floor(p.y / CS)
        local n = 0
        for _ = 1, 20 do
            if n >= 3 + math.random(0, 2) then break end
            local cx, cy = gx + math.random(-2, 2), gy + math.random(-3, 0)
            if level:getCellType(cx, cy) == T.EMPTY then level:setCellType(cx, cy, T.NUGGET); n = n + 1 end
        end
        if n > 0 then Events.emit("lucky_gold", n) end
    end
    -- split: the shards fly off
    if ball.pendingSplit then
        local s = ball.pendingSplit
        ball.pendingSplit = nil
        Tricks.spawnShards(level, ball, s)
    end
    Tricks.updateShards(level, dt)
end

---------------------------------------------------------------------------
-- Shards (split): small bodies, a few seconds; they pick up coins and gold
---------------------------------------------------------------------------
function Tricks.spawnShards(level, ball, s)
    level.shards = level.shards or {}
    local bx, by = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.max(250, math.sqrt(vx * vx + vy * vy))
    local base = math.atan2(-(math.abs(vy) + 100), vx) -- (up and on, away from what it hit)
    local n = 2 * count(ball, "split") -- (two a copy: 2, 4, 6)
    for k = 1, n do
        local a = base + (k - (n + 1) / 2) * math.min(0.7, 2.4 / math.max(1, n - 1)) -- (a fan, no wider however many)
        local body = love.physics.newBody(ball.body:getWorld(), bx, by - 6, "dynamic")
        local fix = love.physics.newFixture(body, love.physics.newRectangleShape(8, 8), 2)
        fix:setUserData("shard")
        fix:setRestitution(0.4)
        fix:setGroupIndex(-7) -- (they don't hit the ball or each other)
        body:setLinearVelocity(math.cos(a) * sp * 0.7, math.sin(a) * sp * 0.7)
        -- (a shard does what its ball does: its trails, magnet, greed, acid,
        -- drill, heat, seeker - not the tricks, not another split)
        local props = {}
        for id, v in pairs(ball.props or {}) do if Tricks.SHARD_PROPS[id] then props[id] = v end end
        level.shards[#level.shards + 1] = { body = body, t = Tricks.SHARD_TIME, size = 8, props = props,
                                            shard = true, isLaunched = true, level = level, color = ball.color }
    end
    for _, f in ipairs(ball.body:getFixtures()) do f:setGroupIndex(-7) end
    Events.emit("ball_split", n)
end

function Tricks.updateShards(level, dt)
    local list = level and level.shards
    if not list or #list == 0 then return end
    local Game = require("src.game")
    for i = #list, 1, -1 do
        local s = list[i]
        s.t = s.t - dt
        if s.body:isDestroyed() or s.t <= 0 or select(2, s.body:getPosition()) > level.height * CS then
            if not s.body:isDestroyed() then s.body:destroy() end
            table.remove(list, i)
        else
            if next(s.props) then Props().flying(s, dt, level, 1) end
            local got = require("src.gold").collect(level, s) + require("src.coins").collect(level, s)
            if got > 0 then Game.coinsCollected = (Game.coinsCollected or 0) + got; s.got = (s.got or 0) + got end
        end
    end
end

---------------------------------------------------------------------------
-- Bombs (bomber): they fall (the world's gravity) and go off on what they
-- touch - rock, earth, water, lava, sand - or after 5 s
---------------------------------------------------------------------------
local BOOM = {}
for t in pairs(SOLID) do BOOM[t] = true end
BOOM[T.WATER], BOOM[T.LAVA], BOOM[T.NUGGET], BOOM[T.WIN_HOLE] = true, true, true, nil
function Tricks.updateBombs(level, dt, ball)
    local list = level and level.bombs
    if not list or #list == 0 then return end
    local gx, gy = 0, 9.81 * 64
    if ball and ball.body and not ball.body:isDestroyed() then gx, gy = ball.body:getWorld():getGravity() end
    for i = #list, 1, -1 do
        local b = list[i]
        b.t = b.t + dt
        b.vx, b.vy = b.vx + gx * dt, b.vy + gy * dt
        local nx, ny = b.x + b.vx * dt, b.y + b.vy * dt
        -- (along the step, a cell at a time: no tunnelling through a thin floor)
        local steps = math.max(1, math.ceil(math.max(math.abs(nx - b.x), math.abs(ny - b.y)) / (CS / 2)))
        local hit
        for k = 1, steps do
            local px, py = b.x + (nx - b.x) * k / steps, b.y + (ny - b.y) * k / steps
            if BOOM[level:getCellType(math.floor(px / CS), math.floor(py / CS))] then hit = { px, py }; break end
        end
        if hit or b.t > 5 or ny > level.height * CS then
            table.remove(list, i)
            if hit or b.t > 5 then
                Props().smallBlast(level, hit and hit[1] or b.x, hit and hit[2] or b.y, Tricks.BOMB_BLAST)
                Events.emit("bomb_blast")
            end
        else
            b.x, b.y = nx, ny
        end
    end
end

---------------------------------------------------------------------------
-- Aim (aim): the flight the shot will take, drawn while aiming (input.lua,
-- src/touch_input.lua - world space). The ball's speed off the shot (the
-- impulse over its mass, as Ball:shoot gives it), its gravity, its damping;
-- up to the first thing in the way.
---------------------------------------------------------------------------
local STOP = {}
for t in pairs(SOLID) do STOP[t] = true end
STOP[T.WATER], STOP[T.LAVA], STOP[T.WIN_HOLE] = true, true, true
-- The flight: points every 1/60 s (pixels) and where it stops, or nil
function Tricks.predict(ball, dir, power, level)
    local body = ball.body
    local w = require("src.balls.materials").weight(ball)
    local m = body:getMass()
    if m <= 0 then return {} end
    local f = power * ball:getPowerMultiplier() * w / m
    local vx, vy = dir.x * f, dir.y * f
    local gx, gy = body:getWorld():getGravity()
    local gs = body:getGravityScale()
    local damp = body:getLinearDamping()
    local x, y = body:getPosition()
    local h = 1 / 60
    local pts = {}
    for _ = 1, math.floor(Tricks.AIM_TIME / h) do
        vx, vy = vx + gx * gs * h, vy + gy * gs * h
        if damp > 0 then vx, vy = vx / (1 + h * damp), vy / (1 + h * damp) end
        x, y = x + vx * h, y + vy * h
        local cx, cy = math.floor(x / CS), math.floor(y / CS)
        if cx < 0 or cy < 0 or cx >= level.width or cy >= level.height or STOP[level:getCellType(cx, cy)] then
            return pts, { x, y }
        end
        pts[#pts + 1] = { x, y }
    end
    return pts, nil
end

function Tricks.drawAim(ball, dir, power)
    if not (ball and ball.props and ball.props.aim and ball.body and not ball.body:isDestroyed()) then return end
    local level = ball.level or require("src.game").level
    if not level or not power or power <= 0 then return end
    local pts, stop = Tricks.predict(ball, dir, power, level)
    local t = love.timer.getTime()
    local n = math.floor(Tricks.AIM_TIME * 60)
    -- a dot every GAP pixels along the flight (by distance, not by step: a
    -- fast shot's steps are long - the first dots would start far from the
    -- ball), marching outwards, fading out
    local GAP = 14
    local bx, by = ball.body:getPosition()
    local px, py, along = bx, by, 0
    local nextDot = (t * 40) % GAP -- (the march)
    for k, p in ipairs(pts) do
        local dx, dy = p[1] - px, p[2] - py
        local seg = math.sqrt(dx * dx + dy * dy)
        while seg > 0 and nextDot <= along + seg do
            local f = (nextDot - along) / seg
            love.graphics.setColor(1, 0.95, 0.7, 0.85 * (1 - k / n))
            love.graphics.rectangle("fill", math.floor((px + dx * f) / 4) * 4 - 2, math.floor((py + dy * f) / 4) * 4 - 2, 4, 4)
            nextDot = nextDot + GAP
        end
        along, px, py = along + seg, p[1], p[2]
    end
    if stop then -- (where it lands: a small cross)
        local x, y = math.floor(stop[1] / 4) * 4, math.floor(stop[2] / 4) * 4
        love.graphics.setColor(1, 0.95, 0.6, 0.9)
        love.graphics.rectangle("fill", x - 6, y - 2, 12, 4)
        love.graphics.rectangle("fill", x - 2, y - 6, 4, 12)
    end
end

-- Drawn with the ball (Status.draw): shards, a hop's flash, a gust
function Tricks.draw(ball)
    local level = ball.level
    for _, b in ipairs(level and level.bombs or {}) do
        -- a dark bomb, its fuse blinking
        love.graphics.setColor(0.18, 0.16, 0.16, 1)
        love.graphics.rectangle("fill", math.floor(b.x / 4) * 4 - 4, math.floor(b.y / 4) * 4 - 4, 8, 8)
        if math.floor(b.t * 10) % 2 == 0 then
            love.graphics.setColor(1, 0.45, 0.15, 1)
            love.graphics.rectangle("fill", math.floor(b.x / 4) * 4, math.floor(b.y / 4) * 4 - 8, 4, 4)
        end
    end
    for _, s in ipairs(level and level.shards or {}) do
        if not s.body:isDestroyed() then
            local x, y = s.body:getPosition()
            love.graphics.setColor(1, 0.8, 0.45, math.min(1, s.t))
            love.graphics.rectangle("fill", math.floor(x / 4) * 4 - 4, math.floor(y / 4) * 4 - 4, 8, 8)
        end
    end
    local h = ball.hopFlash
    if h then
        local a = 1 - h.t / 0.35
        love.graphics.setColor(0.75, 0.35, 1, a)
        for k = 0, 6 do
            local t = k / 6
            love.graphics.rectangle("fill", math.floor((h[1] + (h[3] - h[1]) * t) / 4) * 4, math.floor((h[2] + (h[4] - h[2]) * t) / 4) * 4, 4, 4)
        end
    end
    local g = ball.gustFlash
    if g then
        local a = 1 - g.t / 0.35
        love.graphics.setColor(0.85, 1, 0.95, 0.7 * a)
        local r = 20 + g.t * 420 -- (out to the gust's reach)
        for k = 0, 11 do
            local ang = k / 12 * math.pi * 2
            love.graphics.rectangle("fill", math.floor((g[1] + math.cos(ang) * r) / 4) * 4, math.floor((g[2] + math.sin(ang) * r) / 4) * 4, 4, 4)
        end
    end
end

return Tricks
