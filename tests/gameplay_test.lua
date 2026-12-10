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
for _, name in ipairs({ "barrel_burst_sand", "barrel_burst_water", "water_frozen", "barrel_chain", "barrel_exploded", "boulder_chipped", "boulder_split",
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

test("a level's result: no par - the same coins however many shots, a hole in one pays more", function()
    local r4, r1 = Scoring.result(4), Scoring.result(1)
    assertTrue(r4.term == nil and r4.par == nil and r4.coins == Scoring.LEVEL_COINS, "4 shots: " .. tostring(r4.term))
    assertTrue(r1.term == "ONE SHOT" and r1.coins == Scoring.LEVEL_COINS + 10, "hole in one")
    assertTrue(Scoring.result(30).coins == Scoring.LEVEL_COINS, "many shots pay the same")
end)

test("a level file's par is ignored: the game has no par", function()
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
    assertTrue(Game.par == nil, "the game has no par: " .. tostring(Game.par))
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

test("one shot unlocks 'hole in one'; a level in a few shots is no discovery (no par, no 'beat the bot')", function()
    withTestProgress(function()
        Events.emit("hole_won", Scoring.result(3))
        assertTrue(Discoveries.count() == 0, "a few shots is a discovery")
        Events.emit("hole_won", Scoring.result(1))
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
        assertTrue(Fire.fireCells[Fire.key(21, 18)] == nil, "fire still tracked")
        assertTrue(seen.fire_doused, "no fire_doused event")
        for _ = 1, 400 do ball:updateStatus(1 / 60, a.level) end
        assertTrue(ball.wet == 0, "should dry off")
        Fire.createFire(a.level, 21, 18)
        ball:updateStatus(1 / 60, a.level)
        assertTrue(a.level:getCellType(21, 18) == T.FIRE, "a dry ball must not put out fire")
        ball:drawStatus()
    end)
end)

---------------------------------------------------------------------------
-- Barrel kinds
---------------------------------------------------------------------------

-- Arena with a stone floor and one barrel of the given kind at x=300
local function barrelArena(kind)
    local a = Arena.new(60, 40)
    a:fill(1, 30, 58, 37, T.STONE)
    local b = Barrel.new(a.world, 300, 285, kind)
    a.level.barrels = { b }
    a:run(40)
    return a, b
end

-- An armed explosive barrel dropped from h cells onto a floor of `mat`
local function dropBarrel(mat, h)
    local a = Arena.new(60, 60)
    a:fill(1, 50, 58, 57, mat)
    local b = Barrel.new(a.world, 300, (50 - h) * 10 - 16, "explosive")
    b.armed = true
    a.level.barrels = { b }
    for _ = 1, 200 do
        a:step()
        if b.exploded then break end
    end
    return b.exploded
end

test("an explosive barrel goes off when it falls; sand cushions short drops", function()
    assertTrue(dropBarrel(T.STONE, 5), "5 cells onto stone")
    assertTrue(dropBarrel(T.DIRT, 5), "5 cells onto dirt")
    assertTrue(dropBarrel(T.SAND, 10), "10 cells into sand")
    assertTrue(not dropBarrel(T.SAND, 5), "5 cells into sand should not")
end)

test("a sand barrel bursts into sand that piles up; terrain is not blasted", function()
    withTestProgress(function()
        resetSeen()
        local a, b = barrelArena("sand")
        local stone = a:count(T.STONE)
        b.pendingExplosion = true
        a:run(1)
        assertTrue(b.exploded and b.body == nil, "barrel should be gone")
        assertTrue(seen.barrel_burst_sand == 1 and not seen.barrel_exploded, "events")
        assertTrue(a:count(T.STONE) == stone, "stone was blasted")
        a:run(400)
        local sand = a:count(T.SAND)
        assertTrue(sand >= 150, "only " .. sand .. " sand cells")
        assertTrue(Progress.isDiscovered("barrel_burst_sand"), "discovery")
    end)
end)

test("a water barrel floods the area and puts out fire", function()
    withTestProgress(function()
        resetSeen()
        local a, b = barrelArena("water")
        Fire.createFire(a.level, 32, 27)
        b.pendingExplosion = true
        a:run(1)
        assertTrue(seen.barrel_burst_water == 1, "event")
        assertTrue(a.level:getCellType(32, 27) ~= T.FIRE and Fire.fireCells[Fire.key(32, 27)] == nil, "fire still burns")
        a:run(400)
        assertTrue(a:count(T.WATER) >= 150, "only " .. a:count(T.WATER) .. " water cells")
    end)
end)

test("an explosion sets off sand and water barrels nearby (they burst, not explode)", function()
    withTestProgress(function()
        resetSeen()
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 37, T.STONE)
        local bomb = Barrel.new(a.world, 200, 285, "explosive")
        local sand = Barrel.new(a.world, 260, 285, "sand")
        local water = Barrel.new(a.world, 150, 285, "water")
        a.level.barrels = { bomb, sand, water }
        a:run(40)
        bomb.pendingExplosion = true
        a:run(2)
        assertTrue(bomb.exploded and sand.exploded and water.exploded, "all should go off")
        assertTrue(seen.barrel_exploded == 1 and seen.barrel_burst_sand == 1 and seen.barrel_burst_water == 1, "events")
    end)
end)

test("barrel kinds survive the level file (generator -> game)", function()
    local Generator = require("levelgen.generator")
    local Params = require("levelgen.params")
    local Export = require("levelgen.export")
    local p = Params.defaults()
    p.archetype, p.seed, p.barrels, p.barrelKinds = "rooms", 7, 4, "water"
    local r = Generator.generate(p)
    local waterBarrels = 0
    for _, b in ipairs(r.barrels) do if b.kind == "water" then waterBarrels = waterBarrels + 1 end end
    assertTrue(waterBarrels >= 1, "no water barrels generated")
    love.filesystem.write("kinds_test.json", Export.toJSON(r.grid, r, { name = "kinds" }))
    require("levelgen.play").start(love.filesystem.getSaveDirectory() .. "/kinds_test.json")
    love.filesystem.remove("kinds_test.json")
    local Game = require("src.game")
    local n = 0
    for _, b in ipairs(Game.level.barrels) do if b.kind == "water" then n = n + 1 end end
    assertTrue(n == waterBarrels, "water barrels in game " .. n .. " vs " .. waterBarrels)
    for _, b in ipairs(Game.level.barrels) do b:draw(false) end
end)

test("the camera eases out in a tall room (a phone's screen), back in a normal one; the player's own zoom wins until the next shot", function()
    local Camera = require("src.camera")
    local T = CellTypes.TYPES
    local CS = CellTypes.SIZE
    local savedZoom, savedH = ZOOM_LEVEL, love.graphics.getHeight
    ZOOM_LEVEL = 0.7
    love.graphics.getHeight = function() return 402 end -- (a phone in landscape, UI units)
    local ok, err = pcall(function()
        local a = Arena.new(120, 160)
        a:fill(1, 1, 118, 158, T.STONE)
        a:fill(10, 20, 50, 130, T.EMPTY)   -- a great hall, 111 rows
        a:fill(70, 100, 110, 130, T.EMPTY) -- a normal room, 31 rows
        a:fill(51, 120, 69, 130, T.EMPTY)  -- the way between
        local tall = Camera.autoTarget(a.level, 30 * CS, 120 * CS, 402)
        local low = Camera.autoTarget(a.level, 90 * CS, 120 * CS, 402)
        assertTrue(tall < 0.9 and tall * ZOOM_LEVEL >= Camera.MIN_SCALE - 1e-6, "tall room: " .. tall)
        assertTrue(low == 1, "a normal room zooms: " .. low)
        -- easing in the hall, back in the room
        Camera.reset()
        local ball = a:addBall(30, 125)
        for _ = 1, 240 do Camera.updateZoom(a.level, ball, 1 / 60) end
        assertTrue(math.abs(Camera.autoFactor - tall) < 0.01, "didn't ease out: " .. Camera.autoFactor)
        ball.body:setPosition(90 * CS, 125 * CS)
        for _ = 1, 240 do Camera.updateZoom(a.level, ball, 1 / 60) end
        assertTrue(Camera.autoFactor == 1, "didn't ease back: " .. Camera.autoFactor)
        -- the player's zoom: kept until the next shot
        ball.body:setPosition(30 * CS, 125 * CS)
        for _ = 1, 240 do Camera.updateZoom(a.level, ball, 1 / 60) end
        local shown = ZOOM_LEVEL * Camera.autoFactor
        require("src.game_state").increaseZoomBy(0.1)
        assertTrue(math.abs(ZOOM_LEVEL - (shown + 0.1)) < 1e-6 and Camera.autoFactor == 1, "a pinch jumped: " .. ZOOM_LEVEL)
        for _ = 1, 120 do Camera.updateZoom(a.level, ball, 1 / 60) end
        assertTrue(Camera.autoFactor == 1, "auto fought the pinch")
        ball.isLaunched = true
        for _ = 1, 240 do Camera.updateZoom(a.level, ball, 1 / 60) end
        assertTrue(Camera.autoFactor < 1, "no auto after the next shot")
    end)
    ZOOM_LEVEL, love.graphics.getHeight = savedZoom, savedH
    Camera.reset()
    assertTrue(ok, err)
end)

return tests
