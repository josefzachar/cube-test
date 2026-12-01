-- tests/gameplay_test.lua - Par & score, the discoveries journal, ball status
-- (wet) and the events that drive them

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Barrel = require("src.barrel")
local Boulder = require("src.boulder")
local Fire = require("src.fire")
local Events = require("src.events")
local Scoring = require("src.scoring")
local Discoveries = require("src.discoveries")
local Progress = require("src.progress")

local T = CellTypes.TYPES

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

-- Record events by name
local seen = {}
for _, name in ipairs({ "water_frozen", "barrel_chain", "barrel_exploded", "boulder_chipped", "boulder_split",
                        "boulder_destroyed", "fire_doused", "stone_drilled", "ice_shattered" }) do
    Events.on(name, function() seen[name] = (seen[name] or 0) + 1 end)
end
local function resetSeen() for k in pairs(seen) do seen[k] = nil end end

-- Run fn with progress stored in a throwaway file
local function withTestProgress(fn)
    local realFile = Progress.FILE
    Progress.FILE = "progress_test.json"
    Progress.reset()
    Discoveries.toasts = {}
    local ok, err = pcall(fn)
    love.filesystem.remove(Progress.FILE)
    Progress.FILE = realFile
    Progress.load()
    Discoveries.toasts = {}
    if not ok then error(err, 0) end
end

---------------------------------------------------------------------------
-- Par and score
---------------------------------------------------------------------------

test("score against par: golf terms, beating the bot, hole in one", function()
    local function term(s, p) return Scoring.result(s, p).term end
    assertTrue(term(4, 4) == "PAR" and term(3, 4) == "BIRDIE" and term(2, 4) == "EAGLE", "terms under/at par")
    assertTrue(term(5, 4) == "BOGEY" and term(6, 4) == "DOUBLE BOGEY" and term(9, 4) == "+5", "terms over par")
    assertTrue(term(1, 3) == "HOLE IN ONE", "hole in one")
    assertTrue(Scoring.result(3, 4).beatBot and not Scoring.result(4, 4).beatBot, "beat the bot = under par")
    local noPar = Scoring.result(3, nil)
    assertTrue(noPar.term == nil and not noPar.beatBot, "no par: no term")
end)

test("a level's par is read from the level file", function()
    local cells = {}
    for x = 0, 39 do
        cells["28"] = cells["28"] or {}
        cells["28"][tostring(x)] = T.STONE
        cells["29"] = cells["29"] or {}
        cells["29"][tostring(x)] = T.STONE
    end
    local data = { name = "par test", width = 40, height = 30, startX = 5, startY = 25,
                   winHoleX = 30, winHoleY = 28, par = 3, cells = cells, availableBalls = { standard = true } }
    love.filesystem.write("par_test.json", require("src.json").encode(data))
    require("levelgen.play").start(love.filesystem.getSaveDirectory() .. "/par_test.json")
    love.filesystem.remove("par_test.json")
    local Game = require("src.game")
    assertTrue(Game.par == 3, "par " .. tostring(Game.par))
end)

---------------------------------------------------------------------------
-- Discoveries
---------------------------------------------------------------------------

test("a discovery unlocks once, is saved and shows a banner", function()
    withTestProgress(function()
        assertTrue(Discoveries.count() == 0, "starts empty")
        Events.emit("water_frozen")
        assertTrue(Progress.isDiscovered("water_frozen"), "not unlocked")
        assertTrue(#Discoveries.toasts == 1, "banner " .. #Discoveries.toasts)
        assertTrue(Discoveries.toasts[1].text:find("ICE BRIDGE"), "banner text")
        Events.emit("water_frozen")
        assertTrue(#Discoveries.toasts == 1, "second time must not show a banner")
        Progress.load()
        assertTrue(Progress.isDiscovered("water_frozen") and Discoveries.count() == 1, "not saved")
        -- banners go away
        for _ = 1, 200 do Discoveries.update(1 / 60) end
        assertTrue(#Discoveries.toasts == 0, "banner stays")
    end)
end)

test("finishing under par unlocks 'beat the bot', one shot 'hole in one'", function()
    withTestProgress(function()
        Events.emit("hole_won", Scoring.result(4, 4))
        assertTrue(Discoveries.count() == 0, "par is not a discovery")
        Events.emit("hole_won", Scoring.result(3, 4))
        assertTrue(Progress.isDiscovered("beat_bot"), "beat the bot")
        Events.emit("hole_won", Scoring.result(1, 2))
        assertTrue(Progress.isDiscovered("hole_in_one"), "hole in one")
    end)
end)

---------------------------------------------------------------------------
-- Events from the simulation
---------------------------------------------------------------------------

test("ice ball over a pond announces frozen water", function()
    withTestProgress(function()
        resetSeen()
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 37, T.STONE)
        a:fill(20, 27, 45, 29, T.WATER)
        local ball = a:addBall(10, 25, Balls.TYPES.ICE_BALL)
        ball:shoot({ x = 1, y = 0 }, 1200)
        a:run(120)
        assertTrue(seen.water_frozen, "no water_frozen event")
        assertTrue(a:count(T.ICE) > 0, "no ice")
    end)
end)

test("a barrel set off by another barrel announces a chain reaction", function()
    withTestProgress(function()
        resetSeen()
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 37, T.STONE)
        local b1, b2 = Barrel.new(a.world, 200, 285), Barrel.new(a.world, 260, 285)
        a.level.barrels = { b1, b2 }
        a:run(40)
        b1.pendingExplosion = true
        a:run(2)
        assertTrue(b1.exploded and b2.exploded, "both should explode")
        assertTrue(seen.barrel_exploded == 2, "barrel_exploded " .. tostring(seen.barrel_exploded))
        assertTrue(seen.barrel_chain == 1, "barrel_chain " .. tostring(seen.barrel_chain))
    end)
end)

test("explosions announce chipped / split / destroyed boulders", function()
    withTestProgress(function()
        resetSeen()
        local a = Arena.new(80, 50)
        a:fill(1, 40, 78, 47, T.STONE)
        a.level.boulders = { Boulder.new(a.world, 400, 360, 60) }
        a:run(60)
        a.level:queueBlast(340, 370, 80)
        a:run(1)
        assertTrue(seen.boulder_chipped == 1, "chipped")
        for y = 330, 400, 4 do a.level:queueBlast(a.level.boulders[1]:getPosition(), y, 6) end
        a:run(1)
        assertTrue(seen.boulder_split, "split")
        local x, y = a.level.boulders[1]:getPosition()
        a.level:queueBlast(x, y, 200)
        a:run(1)
        assertTrue(seen.boulder_destroyed, "destroyed")
    end)
end)

---------------------------------------------------------------------------
-- Wet status
---------------------------------------------------------------------------

test("a ball gets wet in water, dries after leaving, and puts out fire while wet", function()
    withTestProgress(function()
        resetSeen()
        local a = Arena.new(40, 30)
        a:fill(1, 20, 38, 27, T.STONE)
        local ball = a:addBall(20, 17)
        a:run(30)
        assertTrue((ball.wet or 0) == 0, "dry at start")
        ball.inWater = true
        ball:updateStatus(1 / 60, a.level)
        assertTrue(ball.wet > 4, "should be wet")
        ball.inWater = false
        -- fire right next to the ball
        Fire.createFire(a.level, 21, 18)
        ball:updateStatus(1 / 60, a.level)
        assertTrue(a.level:getCellType(21, 18) ~= T.FIRE, "fire not put out")
        assertTrue(Fire.fireCells["21,18"] == nil, "fire still tracked")
        assertTrue(seen.fire_doused, "no fire_doused event")
        for _ = 1, 400 do ball:updateStatus(1 / 60, a.level) end
        assertTrue(ball.wet == 0, "should dry off")
        Fire.createFire(a.level, 21, 18)
        ball:updateStatus(1 / 60, a.level)
        assertTrue(a.level:getCellType(21, 18) == T.FIRE, "a dry ball must not put out fire")
        ball:drawStatus()
    end)
end)

return tests
