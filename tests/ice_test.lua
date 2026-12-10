-- tests/ice_test.lua - The ice caves' rule (src/icecrack.lua): thin ice over
-- water gives under a ball lying on it; ice on rock holds; not outside the
-- ice caves

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Icecrack = require("src.icecrack")
local T = CellTypes.TYPES

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

local function pond(theme, under)
    local a = Arena.new(60, 40)
    a:fill(1, 36, 58, 38, T.STONE)
    a:fill(10, 26, 50, 35, under)
    a:fill(10, 25, 50, 25, T.ICE)
    a.level.theme = theme
    local ball = a:addBall(30, 23)
    a:run(60)
    return a, ball
end

local function lie(a, ball, seconds)
    local Game = { level = a.level, ball = ball }
    for _ = 1, math.floor(seconds * 60) do Icecrack.update(Game, 1 / 60); a:step() end
    local _, gy = a:ballCell()
    return gy
end

test("thin ice over water gives under a ball lying on it: it goes through", function()
    local a, ball = pond("ice", T.WATER)
    local gy = lie(a, ball, 3)
    assertTrue(gy >= 25, "the ball is still on the ice (row " .. gy .. ")")
end)

test("ice on rock holds a ball; thin ice outside the ice caves holds too", function()
    local a, ball = pond("ice", T.STONE)
    assertTrue(lie(a, ball, 3) < 25, "ice on rock gave")
    local b, ball2 = pond("classic", T.WATER)
    assertTrue(lie(b, ball2, 3) < 25, "it gave outside the ice caves")
end)

return tests
