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
        assertTrue(p.goldVeins >= 2, "hole 3 should have veins")
        local r = Generator.generate(p)
        local gold = 0
        for _, t in ipairs(r.grid.cells) do if t == T.GOLD then gold = gold + 1 end end
        assertTrue(gold >= 6, "seed " .. seed .. ": only " .. gold .. " ore")
        for _, i in ipairs(r.gateCells or {}) do assertTrue(r.grid.cells[i] ~= T.GOLD, "gold in a gate") end
    end
end)

test("run: gold is coins, paid once per hole (a reset puts the ore back)", function()
    local Run = require("levelgen.run")
    local Game = require("src.game")
    local run = Run.new(11)
    run:startHole()
    local coins = run.coins
    Game.goldCollected = 4
    run:update()
    assertTrue(run.coins == coins + 4, "gold not paid")
    Game.init(Game.MODES.PLAY, 1) -- reset: counter back to 0, ore back
    run:levelReset()
    Game.goldCollected = 3
    run:update()
    assertTrue(run.coins == coins + 4, "gold paid twice")
    Game.goldCollected = 6
    run:update()
    assertTrue(run.coins == coins + 6, "more gold than before the reset pays the difference")
    require("src.mutations").set({})
end)

return tests
