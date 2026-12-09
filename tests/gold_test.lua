-- tests/gold_test.lua - Gold (src/gold.lua): ore breaks into nuggets only by
-- explosions / the bullet ball, nuggets fall, the ball picks them up for
-- coins, the run pays them once per hole, the generator places veins

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Barrel = require("src.barrel")
local Gold = require("src.gold")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

test("the world's bottom is open: nuggets, sand and water that fall into a pit down to the void are gone (a '-N' fleck for the gold); stone and earth on the bottom row stay", function()
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 39, T.STONE)
    a:fill(25, 38, 30, 39, T.DIRT)           -- (earth on the bottom row: terrain, it stays)
    a:fill(15, 30, 20, 39, T.EMPTY)          -- a pit down to the void
    a:fill(14, 5, 14, 29, T.STONE); a:fill(21, 5, 21, 29, T.STONE) -- (a shaft over it)
    a:fill(15, 10, 20, 12, T.NUGGET)
    a:fill(16, 14, 19, 15, T.SAND)
    a:fill(16, 17, 19, 19, T.WATER)
    local dirt = a:count(T.DIRT)
    Gold.popups = {}
    a:run(200)
    assertTrue(a:count(T.NUGGET) == 0 and a:count(T.SAND) == 0 and a:count(T.WATER) == 0,
        "still there: nuggets " .. a:count(T.NUGGET) .. ", sand " .. a:count(T.SAND) .. ", water " .. a:count(T.WATER))
    local lost = 0
    for _, p in ipairs(Gold.popups) do if p.n < 0 then lost = lost - p.n end end
    assertTrue(lost == 18, "the gold lost isn't shown: " .. lost)
    assertTrue(a:count(T.DIRT) == dirt, "the earth on the bottom row went")
end)

test("bedrock: the bottom two rows of stone and earth stay - the bullet, the steel tip, a barrel's blast, a digger's crater don't open the world's floor", function()
    local Barrel = require("src.barrel")
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 37, T.SAND)            -- (sand down to the bedrock)
    a:fill(1, 38, 19, 39, T.STONE); a:fill(20, 38, 38, 39, T.DIRT)
    local function floor()
        local n = 0
        for y = 38, 39 do for x = 0, 39 do local t = a.level:getCellType(x, y); if t == T.STONE or t == T.DIRT then n = n + 1 end end end
        return n
    end
    local n0 = floor()
    -- the bullet straight down, hard, three times
    local b = Balls.createSpec(a.world, 10.5 * CS, 20 * CS, { body = "bullet", props = {} })
    b.body:setUserData(b); a.ball = b
    for _ = 1, 3 do
        b.body:setPosition(10.5 * CS, 20 * CS); b.body:setLinearVelocity(0, 2500); b.isLaunched = true
        a:run(30)
    end
    -- a digger ball slammed into the earth
    local d = Balls.createSpec(a.world, 28.5 * CS, 20 * CS, { body = "heavy", props = { "digger" } })
    d.body:setUserData(d); a.ball = d
    for _ = 1, 3 do
        d.body:setPosition(28.5 * CS, 20 * CS); d.body:setLinearVelocity(0, 1500); d.isLaunched = true
        a:run(30)
    end
    -- a barrel blast on the floor
    local barrel = Barrel.new(a.world, 20 * CS, 36 * CS)
    a.level.barrels[#a.level.barrels + 1] = barrel
    barrel.pendingExplosion = true
    a:run(30)
    -- and directly, as any of them would
    for x = 0, 39 do a.level:setCellType(x, 39, T.EMPTY); a.level:setCellType(x, 38, T.EMPTY) end
    assertTrue(floor() == n0, "the world's floor opened: " .. floor() .. " of " .. n0)
end)

test("gold ore is hard: a hard shot doesn't break it, a barrel's blast makes nuggets that fall", function()
    local a = Arena.new(60, 50)
    a:fill(1, 40, 58, 47, T.STONE)
    a:fill(20, 20, 29, 24, T.GOLD) -- a floating block of ore
    local ore = a:count(T.GOLD)
    local ball = a:addBall(10, 22)
    ball:shoot({ x = 1, y = 0 }, 2500)
    a:run(60)
    assertTrue(a:count(T.GOLD) == ore and a:count(T.NUGGET) == 0, "the ball broke ore")
    local b = Barrel.new(a.world, 245, 30 * CS)
    a.level.barrels = { b }
    b.armed, b.pendingExplosion = true, true
    a:run(1)
    local nuggets = a:count(T.NUGGET)
    assertTrue(nuggets > 0 and a:count(T.GOLD) < ore, "no nuggets: " .. nuggets)
    a:run(300)
    assertTrue(a:count(T.NUGGET) == nuggets, "nuggets lost: " .. a:count(T.NUGGET) .. " of " .. nuggets)
    local low = 0
    for x = 1, 58 do if a.level:getCellType(x, 39) == T.NUGGET then low = low + 1 end end
    assertTrue(low > 0, "nuggets should fall to the floor")
end)

test("the bullet ball knocks nuggets out of ore", function()
    local a = Arena.new(60, 40)
    a:fill(1, 36, 58, 37, T.STONE)
    a:fill(30, 25, 33, 35, T.GOLD)
    local ball = a:addBall(10, 33, Balls.TYPES.BULLET)
    ball:shoot({ x = 1, y = 0 }, 1000)
    a:run(60)
    assertTrue(a:count(T.NUGGET) > 0, "no nuggets")
end)

test("the ball picks up nuggets it touches", function()
    local a = Arena.new(40, 30)
    a:fill(1, 26, 38, 27, T.STONE)
    a:fill(20, 23, 24, 25, T.NUGGET)
    local ball = a:addBall(8, 24)
    ball:shoot({ x = 1, y = 0 }, 900)
    local got = 0
    for _ = 1, 120 do
        a:step()
        got = got + Gold.collect(a.level, ball)
    end
    assertTrue(got >= 5, "picked up " .. got)
    assertTrue(a:count(T.NUGGET) == 15 - got, "nuggets left")
end)

test("generator: gold veins in the rock by the chambers, never in designed cells", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    for seed = 1, 4 do
        local p = Run.holeParams(seed, 3)
        p.goldVeins = 3
        local r = Generator.generate(p)
        local gold = 0
        for _, t in ipairs(r.grid.cells) do if t == T.GOLD then gold = gold + 1 end end
        assertTrue(gold >= 6, "seed " .. seed .. ": only " .. gold .. " ore")
        -- (a gate may be built of ore - levelgen/rooms.lua Rooms.trapMaterial -
        -- but no vein changes it: the same level without veins has it the same)
        local q = Run.holeParams(seed, 3)
        q.goldVeins = 0
        local plain = Generator.generate(q)
        for _, i in ipairs(r.gateCells or {}) do
            assertTrue(r.grid.cells[i] == plain.grid.cells[i], "a vein in a gate")
        end
    end
end)

test("coins: the ball takes the coins it passes close to", function()
    local Coins = require("src.coins")
    local a = Arena.new(60, 30)
    a:fill(1, 26, 58, 27, T.STONE)
    a.level.coins = Coins.load({ { x = 200, y = 250 }, { x = 300, y = 248 }, { x = 400, y = 100 } })
    local ball = a:addBall(8, 24)
    ball:shoot({ x = 1, y = 0 }, 1000)
    local got = 0
    for _ = 1, 120 do
        a:step()
        got = got + Coins.collect(a.level, ball)
    end
    assertTrue(got == 2, "took " .. got .. " (2 on the way, 1 high above)")
    assertTrue(a.level.coins[1].taken and not a.level.coins[3].taken, "which")
end)

test("generator: coins hang in open air, never in terrain, water or lava", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    for seed = 1, 5 do
        local r = Generator.generate(Run.holeParams(seed, 4))
        assertTrue(#r.coins >= 6, "seed " .. seed .. ": only " .. #r.coins .. " coins")
        for _, c in ipairs(r.coins) do
            local gx, gy = math.floor(c.x / CS), math.floor(c.y / CS)
            assertTrue(r.grid:get(gx, gy) == T.EMPTY, "coin in " .. tostring(r.grid:get(gx, gy)))
        end
        assertTrue(Run.new(seed):buildHole().coins ~= nil, "coins in the level data")
    end
end)

test("run: picked up coins are paid once per hole (a reset puts them back)", function()
    local Run = require("levelgen.run")
    local Game = require("src.game")
    local run = Run.new(11)
    run:startHole()
    local coins = run.coins
    Game.coinsCollected = 4
    run:update()
    assertTrue(run.coins == coins + 4, "gold not paid")
    Game.init(Game.MODES.PLAY, 1) -- reset: counter back to 0, ore back
    run:levelReset()
    Game.coinsCollected = 3
    run:update()
    assertTrue(run.coins == coins + 4, "gold paid twice")
    Game.coinsCollected = 6
    run:update()
    assertTrue(run.coins == coins + 6, "more gold than before the reset pays the difference")
    require("src.mutations").set({})
end)

return tests
