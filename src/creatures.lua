-- src/creatures.lua - A little life in the caves, no enemies:
--
-- * bats hang under the ceilings. A ball flying close or a blast wakes them:
--   they flutter about for a few seconds, then hang up somewhere else.
--   Decoration (the ball goes through them).
-- * spark beetles carry a lit spark and crawl along the ground towards the
--   nearest explosive barrel - a step with every shot you take. If one gets
--   there, the barrel goes off (that can open the way... or not where you
--   wanted). Hit one with the ball to squash it (+1 coin); water drowns it,
--   lava burns it.
-- * the trader: a mole in a molehill now and then (from the third level).
--   It peeks out now and then and comes up when the ball is near. When the
--   ball reaches it, it offers to swap one of your balls for its mystery
--   ball (Events "trader_met" { trader }; the offer's screen:
--   levelgen/run_ui.lua). Once it has made its offer (trader.used) it stays
--   up; trader.leaving: it dives back into its hill and is gone.
--
-- * lizards (the desert): sit on the open floors, sunning, the tail
--   flicking; a ball coming near sends one darting off along the ground.
--   Decoration.
--
-- Level data: bats = { {x, y} } cells under a ceiling, lizards = { {x, y} } on the ground, beetles = { {x, y} }
-- cells on the ground, traders = { {x, y} } the cell it sits in
-- (levelgen/course.lua places them).

local CellTypes = require("src.cell_types")
local Events = require("src.events")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Creatures = {}

Creatures.BAT_WAKE = 150        -- px: a ball flying this close wakes a bat
Creatures.BEETLE_STEP = 45      -- px a beetle walks per shot taken
Creatures.BEETLE_SPEED = 28     -- px/s while it walks
Creatures.BEETLE_SMELL = 500    -- px: barrels further away it doesn't head for
Creatures.TRADER_REACH = 22     -- px: the ball this close meets the trader

local function solid(level, x, y)
    local t = level:getCellType(x, y)
    return t ~= nil and t ~= T.EMPTY and t ~= T.WATER and t ~= T.SPRAY_WATER and t ~= T.LAVA
        and t ~= T.FIRE and t ~= T.SMOKE and t ~= T.GAS and t ~= T.VISUAL_SAND and t ~= T.VISUAL_DIRT
end

function Creatures.load(level, data)
    level.bats, level.beetles, level.traders, level.lizards = {}, {}, {}, {}
    for i, l in ipairs(data.lizards or {}) do
        level.lizards[#level.lizards + 1] = { x = (l.x + 0.5) * CS, y = (l.y + 1) * CS, dir = (i % 2 == 0) and -1 or 1, phase = i * 1.7, run = 0, kind = l.kind }
    end
    for i, t in ipairs(data.traders or {}) do
        level.traders[#level.traders + 1] = { x = (t.x + 0.5) * CS, y = (t.y + 1) * CS, dir = (i % 2 == 0) and -1 or 1, phase = i * 1.3 }
    end
    for i, b in ipairs(data.bats or {}) do
        level.bats[#level.bats + 1] = { x = (b.x + 0.5) * CS, y = b.y * CS + 2, state = "hang", phase = i * 0.7 }
    end
    for _, b in ipairs(data.beetles or {}) do
        level.beetles[#level.beetles + 1] = { cx = b.x, cy = b.y, x = (b.x + 0.5) * CS, y = (b.y + 1) * CS, dir = 1, budget = 0, alive = true }
    end
end

---------------------------------------------------------------------------
-- Bats
---------------------------------------------------------------------------

local function wake(bat)
    if bat.state ~= "hang" then return end
    bat.state = "fly"
    bat.t = 0
    bat.dur = 2.5 + math.random() * 2.5
    local a = -math.pi / 2 + (math.random() - 0.5) * 2.2
    local s = 120 + math.random() * 80
    bat.vx, bat.vy = math.cos(a) * s, math.sin(a) * s
end

-- a ceiling above (x, y) within reach: the cell under the rock, or nil
local function ceilingAbove(level, x, y)
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    for k = 0, 25 do
        if solid(level, gx, gy - k - 1) and not solid(level, gx, gy - k) then return gx, gy - k end
        if solid(level, gx, gy - k) then return nil end
    end
end

local function updateBat(bat, level, ball, dt)
    if bat.state == "hang" then
        if not solid(level, math.floor(bat.x / CS), math.floor((bat.y - 3) / CS)) then wake(bat) end -- (its rock is gone)
        if ball and ball.body and ball.isLaunched then
            local bx, by = ball.body:getPosition()
            if (bx - bat.x) ^ 2 + (by - bat.y) ^ 2 < Creatures.BAT_WAKE ^ 2 then wake(bat) end
        end
        return
    end
    bat.t = bat.t + dt
    -- fluttering: a wobble on the way, bouncing off the rock
    bat.vx = bat.vx + (math.random() - 0.5) * 900 * dt
    bat.vy = bat.vy + (math.random() - 0.5) * 900 * dt + math.sin(bat.t * 9) * 200 * dt
    local sp = math.sqrt(bat.vx * bat.vx + bat.vy * bat.vy)
    if sp > 220 then bat.vx, bat.vy = bat.vx / sp * 220, bat.vy / sp * 220 end
    local nx, ny = bat.x + bat.vx * dt, bat.y + bat.vy * dt
    if solid(level, math.floor(nx / CS), math.floor(bat.y / CS)) then bat.vx = -bat.vx; nx = bat.x end
    if solid(level, math.floor(bat.x / CS), math.floor(ny / CS)) then bat.vy = -bat.vy; ny = bat.y end
    bat.x, bat.y = nx, ny
    if bat.t > bat.dur then
        -- time to hang up again: fly up to the ceiling above
        local gx, gy = ceilingAbove(level, bat.x, bat.y)
        if gx then
            bat.state = "home"
            bat.hx, bat.hy = (gx + 0.5) * CS, gy * CS + 2
        else
            bat.dur = bat.dur + 1
        end
    end
    if bat.state == "home" then
        local dx, dy = bat.hx - bat.x, bat.hy - bat.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d < 4 then
            bat.state, bat.x, bat.y = "hang", bat.hx, bat.hy
        else
            bat.vx, bat.vy = dx / d * 160, dy / d * 160
        end
    end
end

---------------------------------------------------------------------------
-- Spark beetles
---------------------------------------------------------------------------

local function nearestBarrel(level, x, y)
    local best, bd
    for _, b in ipairs(level.barrels or {}) do
        if b.body and not b.exploded and b.kind == "explosive" then
            local bx, by = b.body:getPosition()
            local d = (bx - x) ^ 2 + (by - y) ^ 2
            if d < Creatures.BEETLE_SMELL ^ 2 and (not bd or d < bd) then best, bd = b, d end
        end
    end
    return best
end

local function killBeetle(level, b, why)
    b.alive = false
    local Fire = require("src.fire")
    local cx, cy = math.floor(b.x / CS), math.floor(b.y / CS) - 1
    if level:getCellType(cx, cy) == T.EMPTY then Fire.createSmoke(level, cx, cy) end
    Events.emit("beetle_" .. why)
end

-- one cell sideways along the ground (up or down a step), or false
local function stepBeetle(level, b)
    local x, y, d = b.cx, b.cy, b.dir
    if not solid(level, x + d, y) and solid(level, x + d, y + 1) then b.cx = x + d
    elseif solid(level, x + d, y) and not solid(level, x + d, y - 1) and not solid(level, x, y - 1) then b.cx, b.cy = x + d, y - 1
    elseif not solid(level, x + d, y) and not solid(level, x + d, y + 1) and solid(level, x + d, y + 2) then b.cx, b.cy = x + d, y + 1
    else return false end
    return true
end

local function updateBeetle(b, level, Game, dt)
    if not b.alive then return end
    -- the ground under it gone: it falls
    if not solid(level, b.cx, b.cy + 1) then
        b.cy = b.cy + 1
        b.y = (b.cy + 1) * CS
        if b.cy > level.height then b.alive = false end
        return
    end
    local here = level:getCellType(b.cx, b.cy)
    if here == T.WATER or here == T.SPRAY_WATER then return killBeetle(level, b, "drowned") end
    if here == T.LAVA or here == T.FIRE then return killBeetle(level, b, "burned") end
    -- squashed by the ball
    local ball = Game.ball
    if ball and ball.body and not ball.body:isDestroyed() then
        local bx, by = ball.body:getPosition()
        if (bx - b.x) ^ 2 + (by - (b.y - 4)) ^ 2 < 16 ^ 2 then
            Game.coinsCollected = (Game.coinsCollected or 0) + 1
            require("src.coins").popups[#require("src.coins").popups + 1] = { x = b.x, y = b.y - 14, time = 0, n = 1 }
            return killBeetle(level, b, "squashed")
        end
    end
    -- a step for every shot taken
    local shots = Game.attempts or 0
    if b.shots and shots > b.shots then b.budget = b.budget + (shots - b.shots) * Creatures.BEETLE_STEP end
    b.shots = shots
    local target = nearestBarrel(level, b.x, b.y)
    if target then
        local tx, ty = target.body:getPosition()
        b.dir = tx < b.x and -1 or 1
        if math.abs(tx - b.x) < 20 and math.abs(ty - b.y) < 30 then
            target.pendingExplosion = true -- the spark gets in
            b.alive = false
            Events.emit("beetle_lit_barrel")
            return
        end
    end
    if b.budget > 0 then
        local goal = (b.cx + 0.5) * CS
        if math.abs(goal - b.x) < 1 then
            if not stepBeetle(level, b) then b.dir = -b.dir end
        end
        goal = (b.cx + 0.5) * CS
        local move = math.min(math.abs(goal - b.x), Creatures.BEETLE_SPEED * dt)
        b.x = b.x + (goal > b.x and move or -move)
        b.budget = b.budget - move
        b.walking = true
    else
        b.walking = false
    end
    b.y = (b.cy + 1) * CS
end

---------------------------------------------------------------------------

Creatures.MOLE_RISE = 4 -- per s: how fast it comes up / goes down (0..1)
local function updateTrader(tr, level, Game, dt)
    if tr.gone then return end
    tr.up = tr.up or 0
    tr.clock = (tr.clock or tr.phase) + dt
    local want = 0
    if tr.leaving then
        -- down into its hill, and gone
        tr.up = math.max(0, tr.up - dt * Creatures.MOLE_RISE * 0.7)
        if tr.up <= 0 then tr.gone = true end
        return
    end
    -- (now and then it peeks out by itself: a second in every five or so)
    if tr.clock % 5.3 < 1.1 then want = 1 end
    local ball = Game.ball
    if ball and ball.body and not ball.body:isDestroyed() then
        local bx, by = ball.body:getPosition()
        tr.near = (bx - tr.x) ^ 2 + (by - (tr.y - 8)) ^ 2 < 120 ^ 2
        if tr.near or tr.used then want = 1 end
    end
    tr.up = want > tr.up and math.min(1, tr.up + dt * Creatures.MOLE_RISE) or math.max(0, tr.up - dt * Creatures.MOLE_RISE)
    if not (ball and ball.body and not ball.body:isDestroyed()) then return end
    local bx, by = ball.body:getPosition()
    if tr.near then tr.dir = bx < tr.x and -1 or 1 end -- (it turns to look at the ball)
    if not tr.used and (bx - tr.x) ^ 2 + (by - (tr.y - 8)) ^ 2 < Creatures.TRADER_REACH ^ 2 then
        tr.used = true
        Events.emit("trader_met", { trader = tr })
    end
end

-- A lizard: a ball near (in flight or rolling) - it darts off along the
-- ground, away from it, until a wall or a drop; then it sits again
Creatures.LIZARD_SCARE = 110 -- px
Creatures.LIZARD_SPEED = 160 -- px/s
local function updateLizard(lz, level, ball, dt)
    if lz.kind == "snail" then
        -- (it doesn't run: it hides in its shell while the ball is near)
        lz.hide = math.max(0, (lz.hide or 0) - dt)
        if ball and ball.body and not ball.body:isDestroyed() then
            local bx, by = ball.body:getPosition()
            if (bx - lz.x) ^ 2 + (by - lz.y) ^ 2 < Creatures.LIZARD_SCARE ^ 2 then lz.hide = 2 end
        end
        return
    end
    if lz.run > 0 then
        lz.run = lz.run - dt
        local nx = lz.x + lz.dir * Creatures.LIZARD_SPEED * dt
        local cx, cy = math.floor((nx + lz.dir * 6) / CS), math.floor((lz.y - 1) / CS)
        if solid(level, cx, cy) or not solid(level, cx, cy + 1) then lz.run = 0 -- (a wall, a drop: it stops)
        else lz.x = nx end
        return
    end
    -- the ground went (sand blown away, a crater): it drops onto what's under it
    local cx = math.floor(lz.x / CS)
    local gy = math.floor(lz.y / CS)
    if not solid(level, cx, gy) and gy < level.height - 1 then lz.y = lz.y + CS; return end
    if solid(level, cx, gy - 1) and gy > 1 then lz.y = lz.y - CS end -- (sand piled onto it: it climbs out)
    if ball and ball.body and not ball.body:isDestroyed() then
        local bx, by = ball.body:getPosition()
        if (bx - lz.x) ^ 2 + (by - lz.y) ^ 2 < Creatures.LIZARD_SCARE ^ 2 then
            lz.dir = bx < lz.x and 1 or -1
            lz.run = 0.6 + math.random() * 0.5
        end
    end
end

function Creatures.update(Game, dt)
    local level = Game.level
    if not level then return end
    for _, lz in ipairs(level.lizards or {}) do updateLizard(lz, level, Game.ball, dt) end
    for _, tr in ipairs(level.traders or {}) do updateTrader(tr, level, Game, dt) end
    for _, bat in ipairs(level.bats or {}) do updateBat(bat, level, Game.ball, dt) end
    for _, b in ipairs(level.beetles or {}) do updateBeetle(b, level, Game, dt) end
end

-- a blast wakes the bats around it
Events.on("barrel_blast", function(e)
    local Game = package.loaded["src.game"]
    local level = Game and Game.level
    if not (level and level.bats and e) then return end
    for _, bat in ipairs(level.bats) do
        if (bat.x - e.x) ^ 2 + (bat.y - e.y) ^ 2 < 400 ^ 2 then wake(bat) end
    end
end)

local P = 3 -- creature pixel (px)

-- The trader: a mole in its molehill, 3-px pixels like the bats, facing
-- tr.dir (the sprite faces right; it comes up out of the hill: tr.up 0..1)
local MOLE = {
    "..bbbb...",
    ".bbbbbbb.",
    "bbbbbbbbn",
    "bbbbbbbp.",
    "pbbbbbbpp",
}
local MOLE_COL = { b = { 0.24, 0.22, 0.24 }, n = { 0.95, 0.55, 0.6 }, p = { 0.95, 0.55, 0.6 } }
local HILL = { ".hhhhhhh.", "hhhhhhhhh" }
local HILL_COL = { 0.42, 0.29, 0.17 }
local function drawTrader(tr, t)
    local x, y = math.floor(tr.x / P) * P, math.floor(tr.y / P) * P
    local d = tr.dir
    local rows, w = #MOLE, #MOLE[1]
    local up = tr.gone and 0 or (tr.up or 0)
    -- the mole: as many rows out of the hill as it is up
    local lift = math.floor(up * rows + 0.5) -- rows it is up
    local sniff = math.sin(t * 7 + tr.phase) > 0.6
    for r, line in ipairs(MOLE) do
        local cy = r - rows - 3 + (rows - lift) -- (row r's place: up, it sits on its hill)
        if cy <= -3 then -- (what is still in the hill isn't drawn)
            for c = 1, w do
                local ch = line:sub(c, c)
                local col = MOLE_COL[ch]
                if col then
                    local cx = c - math.ceil(w / 2)
                    local k = (ch == "n" and sniff) and 0.8 or 1 -- (the nose twitches)
                    love.graphics.setColor(col[1] * k, col[2] * k, col[3] * k, 1)
                    love.graphics.rectangle("fill", x + (d > 0 and cx or -cx) * P, y + cy * P, P, P)
                end
            end
        end
    end
    -- its hill
    love.graphics.setColor(HILL_COL[1], HILL_COL[2], HILL_COL[3], 1)
    for r, line in ipairs(HILL) do
        for c = 1, #line do
            if line:sub(c, c) == "h" then
                love.graphics.rectangle("fill", x + (c - 1 - #line / 2) * P, y + (r - 1 - #HILL) * P, P, P)
            end
        end
    end
    -- the ball near and no offer made yet: a "?" over it, bobbing
    if tr.near and not tr.used and not tr.leaving and up > 0.9 then
        local bob = math.floor(math.sin(t * 4) * 1.5 + 0.5) * P
        local qx, qy = x - P, y - (rows + 9) * P + bob
        love.graphics.setColor(1, 0.85, 0.3, 1)
        for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 2, 0 }, { 2, 1 }, { 1, 2 }, { 1, 4 } }) do
            love.graphics.rectangle("fill", qx + c[1] * P, qy + c[2] * P, P, P)
        end
    end
end

-- A lizard, 3-px pixels, facing lz.dir (the sprite faces right; its legs
-- on the ground)
local LIZARD = {
    "........he.",
    "ttttbbbbbbb",
    "....l..l...",
}
local LIZARD_COL = { b = { 0.58, 0.6, 0.3 }, h = { 0.58, 0.6, 0.3 }, t = { 0.5, 0.52, 0.27 },
                     e = { 0.1, 0.08, 0.05 }, l = { 0.45, 0.47, 0.24 } }
-- a snow hare (the ice caves): white, long ears; it hops when it runs
local HARE = {
    "......ee.",
    "......ee.",
    ".bbbbbbk.",
    "tbbbbbbb.",
    ".l....l..",
}
local HARE_COL = { b = { 0.93, 0.95, 1 }, e = { 0.88, 0.9, 0.96 }, t = { 1, 1, 1 }, k = { 0.1, 0.1, 0.14 }, l = { 0.8, 0.82, 0.9 } }
-- a salamander (the fire caves): a lizard's shape, black with fire-orange spots
local SALAMANDER_COL = { b = { 0.12, 0.1, 0.1 }, h = { 0.12, 0.1, 0.1 }, t = { 0.95, 0.45, 0.1 },
                         e = { 1, 0.75, 0.2 }, l = { 0.2, 0.15, 0.12 } }
-- a frog (the bog): squat and green, it hops when it runs
local FROG = {
    "...ee..",
    ".bbbbb.",
    "bbbbbbb",
    "l.....l",
}
local FROG_COL = { b = { 0.32, 0.55, 0.2 }, e = { 0.95, 0.85, 0.3 }, l = { 0.25, 0.45, 0.16 } }
-- a rat (the salt mine): grey, a long pink tail, quick
local RAT = {
    "......bb.",
    ".bbbbbbbe",
    "tbbbbbbb.",
    "..l...l..",
}
local RAT_COL = { b = { 0.45, 0.43, 0.42 }, e = { 0.1, 0.08, 0.08 }, t = { 0.85, 0.6, 0.6 }, l = { 0.35, 0.33, 0.32 } }
-- a snail (the glassworks): a glassy green shell; it hides in it when the
-- ball comes near
local SNAIL = {
    "..sss...",
    ".sSSSs..",
    "bsSsSsbe",
    "bbbbbbb.",
}
local SNAIL_HID = {
    "..sss...",
    ".sSSSs..",
    ".sSsSs..",
    "........",
}
local SNAIL_COL = { s = { 0.35, 0.65, 0.55 }, S = { 0.6, 0.9, 0.8 }, b = { 0.7, 0.62, 0.5 }, e = { 0.2, 0.15, 0.1 } }
local function drawLizard(lz, t)
    local hare = lz.kind == "hare" or lz.kind == "frog"
    local SPRITE, COL
    if lz.kind == "frog" then SPRITE, COL = FROG, FROG_COL
    elseif lz.kind == "rat" then SPRITE, COL = RAT, RAT_COL
    elseif lz.kind == "snail" then SPRITE, COL = ((lz.hide or 0) > 0) and SNAIL_HID or SNAIL, SNAIL_COL
    elseif lz.kind == "hare" then SPRITE, COL = HARE, HARE_COL
    else SPRITE, COL = LIZARD, (lz.kind == "salamander" and SALAMANDER_COL or LIZARD_COL) end
    local x, y = math.floor(lz.x / P) * P, math.floor(lz.y / P) * P
    if hare and lz.run > 0 then y = y - math.floor(math.abs(math.sin(t * 11 + lz.phase)) * 3) * P end -- (hops)
    local d = lz.dir
    local rows, w = #SPRITE, #SPRITE[1]
    local flick = math.sin(t * 3 + lz.phase) > 0.85 -- (the tail flicks up now and then)
    local step = lz.run > 0 and (math.floor(t * 16) % 2) or 0
    for r, line in ipairs(SPRITE) do
        for c = 1, w do
            local ch = line:sub(c, c)
            local col = COL[ch]
            if col then
                local cx = c - math.ceil(w / 2)
                local cy = r - rows
                if ch == "t" and flick then cy = cy - 1 end
                if ch == "l" and step == 1 then cx = cx + 1 end
                love.graphics.setColor(col[1], col[2], col[3], 1)
                love.graphics.rectangle("fill", x + (d > 0 and cx or -cx) * P, y + cy * P, P, P)
            end
        end
    end
end

function Creatures.draw(level)
    local t = love.timer.getTime()
    for _, lz in ipairs(level.lizards or {}) do drawLizard(lz, t) end
    for _, tr in ipairs(level.traders or {}) do drawTrader(tr, t) end
    for _, bat in ipairs(level.bats or {}) do
        local x, y = math.floor(bat.x / P) * P, math.floor(bat.y / P) * P
        love.graphics.setColor(0.32, 0.26, 0.36, 1)
        if bat.state == "hang" then
            -- folded, upside down, a little sway
            local sway = math.floor(math.sin(t * 1.5 + bat.phase) * 0.6 + 0.5) * P
            love.graphics.rectangle("fill", x - P + sway, y, P * 3, P * 4)
            love.graphics.rectangle("fill", x + sway, y - P, P, P) -- feet
            love.graphics.setColor(0.9, 0.3, 0.3, 1)
            love.graphics.rectangle("fill", x - P + sway, y + P * 3, P, P)
            love.graphics.rectangle("fill", x + P + sway, y + P * 3, P, P)
        else
            local up = math.floor(t * 14 + bat.phase) % 2 == 0
            love.graphics.rectangle("fill", x - P, y - P, P * 3, P * 2) -- body
            if up then
                love.graphics.rectangle("fill", x - P * 4, y - P * 3, P * 3, P)
                love.graphics.rectangle("fill", x + P * 2, y - P * 3, P * 3, P)
                love.graphics.rectangle("fill", x - P * 2, y - P * 2, P, P)
                love.graphics.rectangle("fill", x + P * 2, y - P * 2, P, P)
            else
                love.graphics.rectangle("fill", x - P * 4, y, P * 3, P)
                love.graphics.rectangle("fill", x + P * 2, y, P * 3, P)
            end
            love.graphics.setColor(0.9, 0.3, 0.3, 1)
            love.graphics.rectangle("fill", x - P, y - P, P, P)
            love.graphics.rectangle("fill", x + P, y - P, P, P)
        end
    end
    for _, b in ipairs(level.beetles or {}) do
        if b.alive then
            local x, y = math.floor(b.x / P) * P, math.floor(b.y / P) * P
            local leg = b.walking and (math.floor(t * 10) % 2) or 0
            -- shell
            love.graphics.setColor(0.45, 0.2, 0.12, 1)
            love.graphics.rectangle("fill", x - P * 3, y - P * 4, P * 6, P * 3)
            love.graphics.setColor(0.65, 0.35, 0.18, 1)
            love.graphics.rectangle("fill", x - P * 2, y - P * 5, P * 4, P)
            -- legs
            love.graphics.setColor(0.12, 0.08, 0.05, 1)
            for k = -2, 2, 2 do love.graphics.rectangle("fill", x + k * P + (leg * P), y - P, P, P) end
            -- the spark on its back: flickering
            local f = 0.6 + 0.4 * math.sin(t * 25 + b.cx)
            love.graphics.setColor(1, 0.75 * f + 0.2, 0.1, 1)
            love.graphics.rectangle("fill", x + b.dir * P, y - P * 7, P, P)
            love.graphics.setColor(1, 0.95, 0.5, f)
            love.graphics.rectangle("fill", x + b.dir * P, y - P * 8, P, P)
        end
    end
end

return Creatures
