-- tests/wind_test.lua - The desert's wind (src/wind.lua): a gust blows the
-- sand off the dunes' tops with it and carries a ball in flight; no
-- wind outside the desert

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Wind = require("src.wind")
local Camera = require("src.camera")
local T = CellTypes.TYPES

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

local function scene(theme)
    local a = Arena.new(80, 40)
    a:fill(1, 30, 78, 38, T.STONE)
    a:fill(10, 26, 60, 29, T.SAND)
    a.level.theme = theme
    Camera.x, Camera.y = 400, 250
    return a
end

-- sand's mean x (cells)
local function sandX(a)
    local sx, n = 0, 0
    for y = 0, a.level.height - 1 do
        for x = 0, a.level.width - 1 do
            if a.level:getCellType(x, y) == T.SAND then sx, n = sx + x, n + 1 end
        end
    end
    return sx / n, n
end

test("a desert gust blows the sand on with it and carries a ball in flight", function()
    local a = scene("desert")
    local Game = { level = a.level }
    Wind.CALM = { 0.1, 0.1 }
    local before, n0 = sandX(a)
    local ball = a:addBall(30, 10)
    ball.body:setGravityScale(0)
    ball.isLaunched = true
    Game.ball = ball
    local dir, best = nil, 0
    for f = 1, 150 do
        -- (it hovers: up and down in turn, as if in flight)
        ball.body:setLinearVelocity((ball.body:getLinearVelocity()), f % 2 == 0 and 60 or -60)
        Wind.update(Game, 1 / 60)
        dir = dir or (Wind.strength() > 0 and Wind.dir())
        a:step()
        if dir then best = math.max(best, (ball.body:getLinearVelocity()) * dir) end
    end
    Wind.CALM = { 7, 13 }
    assertTrue(dir, "no gust")
    local after, n1 = sandX(a)
    assertTrue(n1 == n0, "sand lost: " .. n0 .. " -> " .. n1)
    assertTrue((after - before) * dir > 0.3, string.format("sand moved %.2f cells (wind %d)", after - before, dir))
    assertTrue(best > 40, string.format("ball in flight %.0f px/s with the wind", best))
end)

test("no wind outside the desert", function()
    local a = scene("classic")
    local Game = { level = a.level }
    local before = sandX(a)
    for _ = 1, 200 do Wind.update(Game, 1 / 60); a:step() end
    assertTrue(math.abs(sandX(a) - before) < 0.05 and Wind.active(a.level) == false, "it blew")
end)

test("a desert lizard darts off along the ground away from a ball coming near, and stops at a wall", function()
    local Creatures = require("src.creatures")
    local a = Arena.new(80, 40)
    a:fill(1, 30, 78, 38, T.STONE)
    a:fill(60, 20, 62, 29, T.STONE) -- (a wall on its way)
    Creatures.load(a.level, { lizards = { { x = 40, y = 29 } } })
    local lz = a.level.lizards[1]
    local x0 = lz.x
    local ball = a:addBall(34, 28)
    local Game = { level = a.level, ball = ball }
    for _ = 1, 120 do Creatures.update(Game, 1 / 60) end
    assertTrue(lz.x > x0 + 40, string.format("it ran %.0f px", lz.x - x0))
    for _ = 1, 600 do lz.run = math.max(lz.run, 0.5); Creatures.update(Game, 1 / 60) end
    assertTrue(lz.x < 60 * 10, string.format("through the wall: %.0f", lz.x))
end)

return tests
