-- tests/lava_test.lua - Lava (src/lava.lua): flows, eats sand and dirt but not
-- stone, cools to stone with water / ice ball / frost, burns the ball (back to
-- its last lie, +1 shot), and the generator's lava pit room

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Events = require("src.events")
local Lava = require("src.lava")
local Mutations = require("src.mutations")
local Progress = require("src.progress")
local Discoveries = require("src.discoveries")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

local seen = {}
for _, name in ipairs({ "lava_cooled", "lava_burned" }) do
    Events.on(name, function() seen[name] = (seen[name] or 0) + 1 end)
end
local function resetSeen() for k in pairs(seen) do seen[k] = nil end end

local function withTestProgress(fn)
    local realFile = Progress.FILE
    Progress.FILE = "progress_test.json"
    Progress.reset()
    Discoveries.toasts = {}
    local ok, err = pcall(fn)
    love.filesystem.remove(Progress.FILE)
    Progress.FILE = realFile
    Progress.reset()
    if not ok then error(err, 0) end
end

test("lava falls and spreads over a stone floor, more slowly than water", function()
    local a = Arena.new(60, 40)
    a:fill(25, 5, 34, 9, T.LAVA)
    local n = a:count(T.LAVA)
    a:run(60)
    local fallenLava = 0
    for x = 1, 58 do if a.level:getCellType(x, 37) == T.LAVA then fallenLava = fallenLava + 1 end end
    local b = Arena.new(60, 40)
    b:fill(25, 5, 34, 9, T.WATER)
    b:run(60)
    local fallenWater = 0
    for x = 1, 58 do if b.level:getCellType(x, 37) == T.WATER then fallenWater = fallenWater + 1 end end
    assertTrue(fallenWater > fallenLava, "lava should be slower: lava " .. fallenLava .. ", water " .. fallenWater)
    a:run(600)
    assertTrue(a:count(T.LAVA) == n, "lava on stone is not used up: " .. a:count(T.LAVA) .. " of " .. n)
    local spread = 0
    for x = 1, 58 do if a.level:getCellType(x, 37) == T.LAVA then spread = spread + 1 end end
    assertTrue(spread >= 25, "lava should spread over the floor: " .. spread)
end)

test("lava eats dirt, melts sand into glass, not stone, and is used up doing it", function()
    local a = Arena.new(60, 50)
    a:fill(1, 20, 58, 47, T.DIRT)   -- a block of dirt
    a:fill(20, 20, 40, 47, T.STONE) -- with a stone column in it
    a:fill(5, 15, 15, 19, T.LAVA)   -- lava on the dirt
    a:fill(44, 17, 50, 19, T.SAND)  -- sand next to lava on the dirt
    a:fill(42, 15, 52, 16, T.LAVA)
    local dirt, stone, sand, lava = a:count(T.DIRT), a:count(T.STONE), a:count(T.SAND), a:count(T.LAVA)
    a:run(3000)
    assertTrue(a:count(T.DIRT) < dirt - 10, "dirt not eaten: " .. a:count(T.DIRT) .. " of " .. dirt)
    assertTrue(a:count(T.SAND) < sand, "sand not melted")
    assertTrue(a:count(T.GLASS) > 0, "no glass from sand and lava")
    for y = 20, 47 do
        for x = 20, 40 do
            assertTrue(a.level:getCellType(x, y) == T.STONE, "stone eaten at " .. x .. "," .. y)
        end
    end
    assertTrue(a:count(T.LAVA) < lava, "lava should be used up by eating")
    assertTrue(a:count(T.STONE) > stone, "spent lava crusts to stone")
end)

test("water poured on lava turns it to stone", function()
    resetSeen()
    local a = Arena.new(60, 40)
    a:fill(10, 33, 49, 37, T.LAVA)
    a:run(5)
    a:fill(20, 20, 30, 25, T.WATER)
    a:run(300)
    assertTrue(seen.lava_cooled and seen.lava_cooled > 0, "event")
    local crust = 0
    for x = 10, 49 do
        for y = 30, 37 do if a.level:getCellType(x, y) == T.STONE then crust = crust + 1 end end
    end
    assertTrue(crust >= 6, "no stone crust: " .. crust) -- (random: 9-20 cells)
    -- the water boiled off: little of it is left, steam went up
    local water = a:count(T.WATER)
    print("LAVAPROBE water left", water, "crust", crust)
    assertTrue(water < 66 * 0.4, "water left on the lava: " .. water)
end)

-- A fake Game for GameUpdate.burnBall
local function burnSetup(ballType)
    local a = Arena.new(60, 40)
    a:fill(18, 30, 42, 37, T.STONE) -- basin, so the lava stays away from the lie
    a:fill(20, 31, 40, 37, T.LAVA)
    local ball = a:addBall(10, 36, ballType)
    a:runUntilRest(200)
    local bx, by = ball.body:getPosition()
    local Game = { ball = ball, level = a.level, attempts = 2, lie = { x = bx, y = by } }
    Game.tee = Game.lie
    ball.body:setPosition(30 * CS, 33 * CS) -- dropped into the lava
    return a, ball, Game, bx, by
end

test("a ball in lava burns: back to its last lie, +1 shot", function()
    withTestProgress(function()
        resetSeen()
        local GameUpdate = require("src.game_update")
        local a, ball, Game, bx, by = burnSetup()
        assertTrue(Lava.ballBurns(a.level, ball), "should burn")
        GameUpdate.burnBall(Game)
        local x, y = ball.body:getPosition()
        assertTrue(math.abs(x - bx) < 1 and math.abs(y - by) < 1, "not back at the lie")
        assertTrue(Game.attempts == 3, "penalty shot")
        assertTrue(seen.lava_burned == 1 and Progress.isDiscovered("lava_burned"), "event / discovery")
        assertTrue(not Lava.ballBurns(a.level, ball), "still burning at the lie")
    end)
end)

test("the ice ball and the ice mutation cool lava instead of burning", function()
    local a, ball = burnSetup(Balls.TYPES.ICE_BALL)
    assertTrue(not Lava.ballBurns(a.level, ball), "ice ball burned")
    assertTrue(a.level:getCellType(30, 33) == T.STONE, "lava under the ice ball not cooled")
    Mutations.set({ "ice" }) -- (mutations are given to a ball when it is made)
    local ok, b, ball2 = pcall(burnSetup)
    Mutations.set({})
    assertTrue(ok, tostring(b))
    local burns = Lava.ballBurns(b.level, ball2)
    ok = true
    assertTrue(ok and not burns, "frost ball burned")
end)

test("a shot into lava is lost for the bot's simulation", function()
    local Sim = require("levelgen.sim")
    local Grid = require("levelgen.grid")
    local g = Grid.new(60, 40, T.EMPTY)
    for y = 0, 39 do
        for x = 0, 59 do
            if x == 0 or x == 59 or y == 0 or y >= 36 then g:set(x, y, T.STONE) end
        end
    end
    for y = 33, 35 do for x = 20, 40 do g:set(x, y, T.LAVA) end end
    local result = { grid = g, start = { x = 5, y = 34 }, hole = { x = 55, y = 36 }, boulders = {}, barrels = {}, chests = {},
                     balls = { standard = true } }
    local sim = Sim.newWorld(g, result)
    local res = sim:shot({}, { ballType = Balls.TYPES.STANDARD, x = 30 * CS, y = 30 * CS, angle = math.pi / 2, power = 300 })
    assertTrue(res.lost and not res.won, "should be lost")
end)

test("generator: the lava pit room has lava in a stone basin below the floor", function()
    local Rooms = require("levelgen.rooms")
    for seed = 1, 6 do
        local room = Rooms.lavaPit(love.math.newRandomGenerator(seed))
        local g, lava = room.grid, 0
        for y = 0, room.h - 1 do
            for x = 0, room.w - 1 do
                if g:get(x, y) == T.LAVA then
                    lava = lava + 1
                    assertTrue(y > room.entry.y, "lava above the floor")
                    local below = g:get(x, y + 1)
                    assertTrue(below == T.LAVA or below == T.STONE, "lava on " .. tostring(below))
                end
            end
        end
        assertTrue(lava >= 25, "seed " .. seed .. ": only " .. lava .. " lava")
    end
end)

test("glass: a slow ball rolls on it, a fast or heavy one shatters it into shards", function()
    local Glass = require("src.glass")
    local Effects = require("src.effects")
    local Collision = require("src.collision")
    local function rig(ballType, speedX)
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 32, T.STONE)
        a:fill(30, 20, 31, 29, T.GLASS) -- a glass wall
        local ball = a:addBall(20, 27, ballType)
        a:run(2)
        ball.body:setLinearVelocity(speedX, 0)
        ball.isLaunched = true
        for _ = 1, 60 do
            a:run(1)
            if ball.pendingShatter then
                local s = ball.pendingShatter
                ball.pendingShatter = nil
                Glass.shatter(a.level, s.x, s.y, nil, s.vx, s.vy)
            end
        end
        return a
    end
    local glass = 20
    local slow = rig(nil, 200)
    assertTrue(slow:count(T.GLASS) == glass, "a slow ball broke glass: " .. slow:count(T.GLASS))
    local fast = rig(nil, 800)
    assertTrue(fast:count(T.GLASS) < glass, "a fast ball didn't break it")
    local heavy = rig(Balls.TYPES.HEAVY, 260)
    assertTrue(heavy:count(T.GLASS) < glass, "a heavy ball didn't break it")
    -- the shards fly off, glitter and are gone (no sand)
    local c = Arena.new(60, 40)
    c:fill(1, 30, 58, 32, T.STONE)
    c:fill(25, 22, 34, 29, T.GLASS)
    local n = Glass.shatter(c.level, 29, 25, 3, 0, 0)
    assertTrue(n > 10, "shattered " .. n)
    c:run(1)
    assertTrue(#c.level.visualSandCells > 0, "no shards flying")
    c:run(400)
    assertTrue(c:count(T.SAND) == 0 and #c.level.visualSandCells == 0, "the shards turned to sand / stayed")
end)

test("mud: sprayed water soaks sand into mud; a ball plugs in it and comes out weak", function()
    local Mud = require("src.mud")
    local a = Arena.new(60, 40)
    a:fill(1, 30, 58, 32, T.STONE)
    a:fill(10, 27, 30, 29, T.SAND)
    a:fill(15, 20, 25, 21, T.SPRAY_WATER)
    a:run(200)
    assertTrue(a:count(T.MUD) > 0, "no mud")
    -- a ball rolling onto mud stops dead
    local b = Arena.new(80, 40)
    b:fill(1, 30, 78, 32, T.STONE)
    b:fill(40, 29, 70, 29, T.MUD)
    local ball = b:addBall(20, 27)
    b:run(5)
    ball.body:setLinearVelocity(400, 0)
    ball.isLaunched = true
    b:run(120)
    local x = ball.body:getPosition()
    assertTrue(x < 55 * 10, "the ball rolled on through the mud: " .. x)
    -- the next shot is weak
    ball.mudLie = true
    local _, before = ball.body:getLinearVelocity()
    ball:shoot({ x = 0, y = -1 }, 1000)
    local _, vy = ball.body:getLinearVelocity()
    local plain = b:addBall(60, 20)
    plain:shoot({ x = 0, y = -1 }, 1000)
    local _, vy2 = plain.body:getLinearVelocity()
    assertTrue(math.abs(vy) < math.abs(vy2) * (Mud.SHOT_POWER + 0.05), "shot out of mud " .. vy .. " vs " .. vy2)
end)

test("the sunken course: sprinklers water the bunker into mud", function()
    local GolfCourse = require("src.golfcourse")
    local a = Arena.new(60, 40)
    a:fill(1, 30, 58, 32, T.STONE)
    a:fill(14, 28, 30, 29, T.SAND)
    a.level.sprinklers = GolfCourse.loadSprinklers({ { x = 8, y = 29, dir = 1 } })
    for _ = 1, 600 do GolfCourse.update(a.level, 1 / 60); a:step() end
    assertTrue(a:count(T.MUD) > 0, "the sprinkler made no mud")
end)

test("the sunken course: a burst pipe gushes water", function()
    local GolfCourse = require("src.golfcourse")
    local a = Arena.new(60, 40)
    a:fill(1, 25, 58, 38, T.STONE)
    local cells = {}
    for x = 20, 35 do a.level:setCellType(x, 30, T.PIPE); cells[#cells + 1] = x; cells[#cells + 1] = 30 end
    a.level.pipes = GolfCourse.loadPipes({ { cells = cells } })
    for _ = 1, 30 do GolfCourse.update(a.level, 1 / 60); a:step() end
    assertTrue(a:count(T.SPRAY_WATER) == 0, "a whole pipe leaked")
    -- blast a hole down to it
    for y = 24, 30 do for x = 26, 29 do a.level:setCellType(x, y, T.EMPTY) end end
    for _ = 1, 120 do GolfCourse.update(a.level, 1 / 60); a:step() end
    assertTrue(a.level.pipes[1].burst and a:count(T.SPRAY_WATER) + a:count(T.WATER) > 10, "no jet")
end)

test("bog gas rises, gathers under a ceiling, and burns away from a flame", function()
    local Gas = require("src.gas")
    math.randomseed(7) -- (a cell that drifted off alone, lit first, burns alone)
    local a = Arena.new(40, 40)
    a:fill(1, 10, 38, 11, T.STONE) -- a ceiling
    a:fill(1, 36, 38, 38, T.STONE)
    a:fill(15, 30, 20, 32, T.GAS)
    local n = a:count(T.GAS)
    a:run(300)
    local under, total = 0, a:count(T.GAS)
    for x = 1, 38 do for y = 12, 17 do if a.level:getCellType(x, y) == T.GAS then under = under + 1 end end end
    assertTrue(under >= total * 0.8 and total > n * 0.5, "gas didn't gather under the ceiling: " .. under .. " of " .. total)
    n = total
    -- a flame, in the thick of the cloud (the gas cell with most gas round it)
    local gx, best = nil, -1
    for x = 1, 38 do
        if a.level:getCellType(x, 12) == T.GAS then
            local k = 0
            for dx = -2, 2 do for dy = 0, 2 do if a.level:getCellType(x + dx, 12 + dy) == T.GAS then k = k + 1 end end end
            if k > best then gx, best = x, k end
        end
    end
    Gas.ignite(a.level, gx, 12)
    a:run(200)
    assertTrue(a:count(T.GAS) < n * 0.5, "gas still there: " .. a:count(T.GAS) .. " of " .. n)
end)

test("salt: water dissolves it and is used up doing it", function()
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 38, T.SALT)
    a:fill(15, 20, 20, 24, T.WATER)
    local salt, water = a:count(T.SALT), a:count(T.WATER)
    a:run(600)
    assertTrue(a:count(T.SALT) < salt - 10, "salt not dissolved: " .. (salt - a:count(T.SALT)))
    assertTrue(a:count(T.WATER) < water, "water not used up")
    -- stone stays
    local b = Arena.new(40, 40)
    b:fill(1, 30, 38, 38, T.STONE)
    b:fill(15, 20, 20, 24, T.WATER)
    local stone = b:count(T.STONE)
    b:run(300)
    assertTrue(b:count(T.STONE) == stone, "stone dissolved")
end)

test("glass: a hard hit cracks on through the wall (shards), harder and heavier = further", function()
    local Glass = require("src.glass")
    local std, heavy = { bodyType = Balls.TYPES.STANDARD }, { bodyType = Balls.TYPES.HEAVY }
    assertTrue(Glass.crackBudget(std, 300) == 0, "a slow hit cracks")
    assertTrue(Glass.crackBudget(std, 900) > Glass.crackBudget(std, 600), "harder doesn't crack further")
    assertTrue(Glass.crackBudget(heavy, 600) > Glass.crackBudget(std, 600), "heavy doesn't crack further")
    local function wall(crack)
        math.randomseed(3)
        local c = Arena.new(60, 40)
        c:fill(1, 30, 58, 32, T.STONE)
        c:fill(20, 10, 40, 29, T.GLASS)
        local n = Glass.shatter(c.level, 30, 20, 2, 0, 0, crack)
        return n, c
    end
    local plain = wall(0)
    local n, c = wall(60)
    assertTrue(n >= plain + 40, "the crack broke only " .. (n - plain))
    assertTrue(c:count(T.GLASS) == 21 * 20 - n, "glass left " .. c:count(T.GLASS))
    c:run(1)
    assertTrue(#c.level.visualSandCells > 30 and c:count(T.SAND) == 0, "the cracked glass didn't fly as shards")
end)

test("fire melts ice and fuses sand to glass; a blast floods ice and glazes sand", function()
    local Fire = require("src.fire")
    math.randomseed(5)
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
    local a = Arena.new(60, 40)              -- flames between sand and a rock roof
    a:fill(1, 30, 58, 32, T.STONE)
    a:fill(10, 29, 49, 29, T.SAND)
    a:fill(1, 27, 58, 27, T.STONE)
    for x = 10, 49 do Fire.createFire(a.level, x, 28) end
    a:run(120)
    assertTrue(a:count(T.GLASS) > 0, "no sand fused")
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
    local i = Arena.new(60, 40)              -- flames under ice
    i:fill(1, 30, 58, 32, T.STONE)
    i:fill(10, 27, 49, 27, T.ICE)
    for x = 10, 49 do Fire.createFire(i.level, x, 28) end
    i:run(120)
    assertTrue(i:count(T.ICE) < 40, "no ice melted")
    local b = Arena.new(60, 40)
    b:fill(1, 20, 58, 32, T.ICE)
    b:fill(1, 33, 58, 36, T.SAND)
    Fire.createExplosion(b.level, 30, 20, 6)
    assertTrue(b:count(T.WATER) > 10, "the blast melted no ice")
    local c = Arena.new(60, 40)
    c:fill(1, 20, 58, 32, T.SAND)
    Fire.createExplosion(c.level, 30, 20, 6)
    assertTrue(c:count(T.GLASS) > 5, "the blast glazed no sand")
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
end)

test("cells step at a fixed rate: Level:update(dt, ball, steps) runs that many steps", function()
    local function fall(steps)
        local a = Arena.new(20, 40)
        a:fill(1, 38, 18, 38, T.STONE)
        a.level:setCellType(10, 5, T.SAND)
        math.randomseed(9)
        a.level:update(1 / 120, nil, steps)
        for y = 0, 39 do if a.level:getCellType(10, y) == T.SAND then return y end end
    end
    assertTrue(fall(0) == 5, "no step moved the sand")
    -- the same as that many single updates
    local a = Arena.new(20, 40)
    a:fill(1, 38, 18, 38, T.STONE)
    a.level:setCellType(10, 5, T.SAND)
    math.randomseed(9)
    for _ = 1, 20 do a.level:update(1 / 60, nil) end
    local y20
    for y = 0, 39 do if a.level:getCellType(10, y) == T.SAND then y20 = y end end
    assertTrue(fall(20) == y20, "20 steps " .. tostring(fall(20)) .. " vs 20 updates " .. tostring(y20))
end)

test("sand picks up speed as it falls (starts slowly, top speed 40 cells a second)", function()
    local function fall(steps)
        local a = Arena.new(20, 120)
        a:fill(1, 118, 18, 118, T.STONE)
        a.level:setCellType(10, 2, T.SAND)
        a.level:update(1 / 60, nil, steps)
        for y = 0, 119 do if a.level:getCellType(10, y) == T.SAND then return y - 2 end end
    end
    math.randomseed(4)
    assertTrue(fall(10) <= 5, "10 steps from rest: " .. fall(10) .. " cells")
    assertTrue(fall(60) >= 28 and fall(60) <= 42, "1 s: " .. fall(60) .. " cells")
    local top = fall(120) - fall(60)
    assertTrue(top >= 36 and top <= 43, "top speed: " .. top .. " cells a second")
end)

test("a grass fire runs along the grass and leaves bare earth; lava melts rock salt", function()
    local Fire = require("src.fire")
    math.randomseed(11)
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
    local a = Arena.new(80, 40)
    a:fill(1, 30, 78, 35, T.DIRT)
    for x = 1, 78 do a.level.cells[30][x].hasGrass = true end
    Fire.burnGrass(a.level, 10, 30)
    a:run(600)
    local burnt = 0
    for x = 1, 78 do if a.level.cells[30][x].burnt then burnt = burnt + 1 end end
    assertTrue(burnt >= 8, "the fire burnt only " .. burnt .. " cells of grass")
    assertTrue(not a.level.cells[30][40].hasGrass or burnt < 78, "grass flag")
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
    local b = Arena.new(40, 40)
    b:fill(1, 30, 38, 35, T.STONE)
    b:fill(10, 20, 30, 29, T.SALT)
    b:fill(15, 15, 25, 19, T.LAVA)
    local salt = b:count(T.SALT)
    b:run(400)
    assertTrue(b:count(T.SALT) < salt, "lava didn't melt any salt")
end)

test("frost: below zero a still pond freezes over from its banks (not round the ball)", function()
    local Frost = require("src.frost")
    math.randomseed(2)
    local a = Arena.new(60, 40)
    a:fill(1, 30, 58, 35, T.STONE)
    a:fill(1, 20, 9, 29, T.STONE)
    a:fill(50, 20, 58, 29, T.STONE)
    a:fill(10, 24, 49, 29, T.WATER)
    a:run(120)
    local water = a:count(T.WATER)
    for _ = 1, 400 do Frost.update(a.level, 0.25, nil); a.level.frameCount = a.level.frameCount + 50 end
    assertTrue(a:count(T.ICE) == 0, "froze above zero")
    a.level.temperature = -8 -- (the ice caves' air: the rule reads it, not the biome)
    for _ = 1, 400 do Frost.update(a.level, 0.25, nil); a.level.frameCount = a.level.frameCount + 50 end
    local ice = a:count(T.ICE)
    assertTrue(ice >= 30, "the pond froze only " .. ice .. " cells")
    assertTrue(a:count(T.WATER) == water - ice, "more than the surface froze")
end)

test("snow: a fast ball ploughs into a drift and is caught, a slow one lies on it; heat melts it", function()
    local function shot(speed)
        local a = Arena.new(80, 40)
        a:fill(1, 30, 78, 35, T.STONE)
        a:fill(30, 22, 60, 29, T.SNOW)       -- a drift
        local ball = a:addBall(15, 27)
        a:run(5)
        ball.body:setLinearVelocity(speed, 0)
        ball.isLaunched = true
        a:run(240)
        return a, ball
    end
    local fast, b1 = shot(900)
    local x1 = b1.body:getX() / CS
    assertTrue(fast:count(T.SNOW) < 31 * 8, "the fast ball ploughed no snow")
    assertTrue(x1 > 30 and x1 < 61, "the drift didn't catch the ball: x " .. x1)
    local slow, b2 = shot(120)
    assertTrue(slow:count(T.SNOW) == 31 * 8, "a slow ball ploughed snow")
    -- heat
    local Fire = require("src.fire")
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
    local c = Arena.new(60, 40)
    c:fill(1, 30, 58, 35, T.STONE)
    c:fill(10, 26, 49, 29, T.SNOW)
    Fire.createExplosion(c.level, 30, 27, 6)
    assertTrue(c:count(T.WATER) > 5, "the blast melted no snow")
    local d = Arena.new(60, 40)
    d:fill(1, 30, 58, 35, T.STONE)
    d:fill(10, 26, 49, 29, T.SNOW)
    d:fill(25, 20, 35, 24, T.LAVA)
    local snow = d:count(T.SNOW)
    d:run(200)
    assertTrue(d:count(T.SNOW) < snow, "lava melted no snow")
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
end)

test("collapse: glass, ice and snow that lose their hold fall (a piece = a body, glass shatters landing)", function()
    local Glass = require("src.glass")
    -- a glass slab hangs on a stone ceiling by a neck; break the neck
    local a = Arena.new(60, 60)
    a:fill(1, 1, 58, 3, T.STONE)       -- ceiling
    a:fill(1, 56, 58, 58, T.STONE)     -- floor
    a:fill(29, 4, 30, 5, T.GLASS)      -- the neck
    a:fill(24, 6, 35, 9, T.GLASS)      -- the slab (12 x 4)
    a:run(2)
    local before = #a.level.boulders
    a.level:setCellType(29, 4, T.EMPTY)
    a.level:setCellType(30, 4, T.EMPTY)
    a:run(1)
    assertTrue(#a.level.boulders == before + 1, "no falling piece: " .. #a.level.boulders)
    assertTrue(a:count(T.GLASS) == 0, "glass cells left: " .. a:count(T.GLASS))
    local piece = a.level.boulders[#a.level.boulders]
    local y0 = piece.body:getY()
    piece:draw(false); piece:draw(true) -- (draws without errors)
    a:run(240)
    assertTrue(piece.destroyed or piece.body:getY() > y0 + 200, "the piece didn't fall")
    assertTrue(piece.destroyed, "a glass piece that fell 45 cells didn't shatter")
    assertTrue(a:count(T.SAND) == 0 and a:count(T.GLASS) == 0, "the shards left sand / glass")
    -- held pieces stay: a glass wall on the floor with a hole in it
    local b = Arena.new(60, 40)
    b:fill(1, 30, 58, 32, T.STONE)
    b:fill(20, 10, 40, 29, T.GLASS)
    Glass.shatter(b.level, 30, 20, 2, 0, 0)
    b:run(2)
    assertTrue(#b.level.boulders == 0, "a glass wall standing on the floor fell")
    -- a snow drift on a ledge that is blown away falls as snow
    local c = Arena.new(60, 40)
    c:fill(1, 36, 58, 38, T.STONE)
    c:fill(20, 20, 30, 20, T.STONE)    -- the ledge
    c:fill(20, 18, 30, 19, T.SNOW)
    for x = 20, 30 do c.level:setCellType(x, 20, T.EMPTY) end
    c:run(300)
    local low = 0
    for y = 30, 35 do for x = 1, 58 do if c.level:getCellType(x, y) == T.SNOW then low = low + 1 end end end
    assertTrue(c:count(T.SNOW) < 22 and low > 0, "the snow didn't fall: " .. c:count(T.SNOW) .. " low " .. low)
end)

test("the materials lab: every material, a ball for each reaction, the barrels stand on the ground", function()
    local d = require("levelgen.showcase").build()
    local seen = {}
    for _, row in pairs(d.cells) do for _, t in pairs(row) do seen[t] = true end end
    for _, t in ipairs({ T.STONE, T.DIRT, T.SAND, T.WATER, T.LAVA, T.GLASS, T.ICE, T.SNOW, T.TURF, T.MUD, T.GAS,
                         T.SALT, T.PIPE, T.GOLD, T.WIN_HOLE, T.POWDER, T.BEAM, T.NUGGET }) do
        assertTrue(seen[t], "no cells of type " .. t)
    end
    assertTrue(#d.slots == 14 and #d.barrels >= 7 and #d.vents == 3 and #d.pipes == 1, "slots / barrels / vents / pipes")
    -- a ball of every material in a run's cards
    local Materials = require("src.balls.materials")
    local bodies = {}
    for _, str in ipairs(d.slots) do bodies[require("src.loadout").parse(str).body] = true end
    for body, m in pairs(Materials.BY_BODY) do
        assertTrue(bodies[body] or m.lab or body == "sticky", "no " .. body .. " ball in the lab")
    end
    local Loadout = require("src.loadout")
    for _, str in ipairs(d.slots) do assertTrue(Loadout.parse(str), "bad slot " .. str) end
    for _, b in ipairs(d.barrels) do
        local gx, gy = math.floor(b.x / 10), math.floor((b.y + 14) / 10)
        local row = d.cells[tostring(gy)]
        assertTrue(row and row[tostring(gx)], "a barrel floats at " .. gx .. "," .. gy)
        local above = d.cells[tostring(gy - 1)]
        assertTrue(not (above and above[tostring(gx)]), "a barrel is stuck in the rock at " .. gx .. "," .. gy)
    end
    local game = { session = { slots = {} } }
    for i, str in ipairs(d.slots) do game.session.slots[i] = Loadout.parse(str) end
    assertTrue(#Loadout.gameBalls(game) == 14, "the ball bar doesn't show all 14 balls")
end)

test("collapse: rock salt and gold ore fall too, rock and earth never do", function()
    local a = Arena.new(60, 60)
    a:fill(1, 1, 58, 3, T.STONE)
    a:fill(1, 56, 58, 58, T.STONE)
    a:fill(29, 4, 30, 5, T.SALT)       -- a salt neck ...
    a:fill(24, 6, 35, 9, T.SALT)       -- ... holding a salt slab
    a:fill(10, 4, 11, 5, T.STONE)      -- a rock "neck" ...
    a:fill(5, 6, 16, 9, T.STONE)       -- ... holding a rock slab
    a:fill(44, 4, 45, 5, T.DIRT)       -- an earth one
    a:fill(40, 6, 50, 9, T.DIRT)
    a:run(2)
    local before = #a.level.boulders
    for _, x in ipairs({ 29, 30, 10, 11, 44, 45 }) do a.level:setCellType(x, 4, T.EMPTY) end
    a:run(1)
    assertTrue(#a.level.boulders == before + 1, "pieces: " .. (#a.level.boulders - before))
    assertTrue(a:count(T.SALT) == 0, "salt left hanging")
    assertTrue(a.level:getCellType(10, 7) == T.STONE and a.level:getCellType(45, 7) == T.DIRT, "rock / earth fell")
    -- a bit of ore that loses its hold: loose gold
    local b = Arena.new(40, 40)
    b:fill(1, 36, 38, 38, T.STONE)
    b:fill(20, 10, 20, 11, T.GOLD)
    b:fill(20, 9, 20, 9, T.STONE)
    b:run(1)
    b.level:setCellType(20, 9, T.EMPTY)
    b:run(1)
    assertTrue(b:count(T.GOLD) == 0 and b:count(T.NUGGET) == 2, "ore bits: gold " .. b:count(T.GOLD) .. " nuggets " .. b:count(T.NUGGET))
end)

test("the explosive ball goes off on a hard hit, not when it splashes into water", function()
    local function drop(material)
        local a = Arena.new(60, 60)
        a:fill(1, 50, 58, 58, T.STONE)
        if material then a:fill(1, 25, 58, 49, material) end
        local ball = a:addBall(30, 10, Balls.TYPES.EXPLODING)
        ball.isLaunched = true
        ball.body:setLinearVelocity(0, 500)
        a:run(material and 40 or 60)
        return ball.exploded
    end
    assertTrue(not drop(T.WATER), "the splash set the ball off")
    assertTrue(drop(nil), "a hard hit on rock didn't set it off")
end)

test("collapse: a big glass pillar cut at its foot falls (not taken to hold because it is big)", function()
    local a = Arena.new(60, 90)
    a:fill(1, 86, 58, 88, T.STONE)
    a:fill(20, 20, 33, 85, T.GLASS)        -- 14 x 66 cells standing on the floor
    a:run(2)
    for y = 80, 82 do for x = 20, 33 do a.level:setCellType(x, y, T.EMPTY) end end
    a:run(1)
    assertTrue(#a.level.boulders == 1, "the pillar's top didn't come loose: " .. #a.level.boulders)
    assertTrue(a.level:getCellType(25, 30) == T.EMPTY, "glass still hanging")
end)

test("sand: a ball falling with a falling column of sand falls freely (no slow motion)", function()
    local a = Arena.new(60, 200)
    a:fill(25, 10, 35, 40, T.SAND)
    for y = 18, 21 do for x = 29, 31 do a.level:setCellType(x, y, T.EMPTY) end end
    a:fill(25, 41, 35, 41, T.STONE)
    a:addBall(30, 20)
    a:run(40)
    for x = 25, 35 do a.level:setCellType(x, 41, T.EMPTY) end
    a.level:wakeAll()
    local y0 = a.ball.body:getY()
    a:run(90) -- 1.5 s: a free fall is ~700 px
    local fell = a.ball.body:getY() - y0
    assertTrue(fell > 550, "fell only " .. math.floor(fell) .. " px in 1.5 s")
end)

test("sand: rolling over a bunker digs no craters, the sand brakes the ball", function()
    local function roll(material)
        local a = Arena.new(120, 60)
        a:fill(1, 40, 118, 57, T.STONE)
        a:fill(1, 38, 118, 39, material)
        local ball = a:addBall(20, 36)
        a:run(40)
        local sand = a:count(T.SAND)
        local x0 = ball.body:getX()
        ball.body:setLinearVelocity(250, 0); ball.isLaunched = true
        a:run(120)
        return ball.body:getX() - x0, sand - a:count(T.SAND)
    end
    local onSand, dug = roll(T.SAND)
    local onStone = roll(T.STONE)
    assertTrue(dug == 0, "rolling dug out " .. dug .. " grains")
    assertTrue(onSand > 20 and onSand < onStone * 0.6, "rolled " .. math.floor(onSand) .. " px on sand, " .. math.floor(onStone) .. " on stone")
end)

test("sand: a ball plugged in a bunker gets out: the shot is weaker and blasts the sand out", function()
    local function shot(material)
        local a = Arena.new(300, 80)
        a:fill(1, 60, 298, 77, T.STONE)
        a:fill(1, 50, 60, 59, material)
        if material == T.SAND then a:fill(19, 50, 22, 52, T.EMPTY) end -- (the dent it dug landing)
        local ball = a:addBall(20, material == T.SAND and 51 or 48)
        a:run(60)
        local sand = a:count(T.SAND)
        ball:shoot({ x = 0.7071, y = -0.7071 }, 400)
        local blasted = sand - a:count(T.SAND)
        a:run(2)
        local vx, vy = ball.body:getLinearVelocity()
        a:run(10)
        local vx2, vy2 = ball.body:getLinearVelocity()
        return math.sqrt(vx * vx + vy * vy), math.abs(vx2 - vx), blasted
    end
    local vSand, lost, blasted = shot(T.SAND)
    local vStone = shot(T.STONE)
    assertTrue(blasted >= 1, "the shot blasted out " .. blasted .. " grains")
    assertTrue(vSand > vStone * 0.7 and vSand < vStone * 0.9, "out of sand " .. math.floor(vSand) .. " vs " .. math.floor(vStone))
    assertTrue(lost < 10, "the ball hit the rim of its dent (lost " .. math.floor(lost) .. " px/s)")
end)

test("snow doesn't stay hanging in the air: puffs don't settle on smoke, a loose cell that appears must hold", function()
    local a = Arena.new(40, 40)
    a:fill(1, 36, 38, 38, T.STONE)
    -- smoke (steam) hangs in the air; a snow puff falls onto it
    a.level:setCellType(20, 20, T.SMOKE)
    require("src.fire").smokeCells[require("src.fire").key(20, 20)] = { x = 20, y = 20, lifetime = 99 }
    local Cell = require("cell")
    local p = Cell.new(a.world, 20, 15, T.VISUAL_SAND)
    p.velocityX, p.velocityY, p.willSettle = 0, 200, true
    p.settleType, p.maxLifetime = T.SNOW, 5
    a.level.visualSandCells = { p }
    a:run(20)
    assertTrue(a.level:getCellType(20, 19) ~= T.SNOW, "the puff settled on the smoke")
    -- snow that turns up in mid-air (whatever put it there) falls
    a:fill(10, 10, 12, 11, T.SNOW)
    a:run(3)
    local hanging = 0
    for y = 0, 30 do for x = 0, 39 do if a.level:getCellType(x, y) == T.SNOW then hanging = hanging + 1 end end end
    assertTrue(hanging == 0, hanging .. " snow cells hang in the air")
end)

test("the ball isn't put back into a solid: lava sends it to its lie, glass has formed there - it goes on top", function()
    local Spot = require("src.spot")
    local a = Arena.new(60, 40)
    a:fill(1, 30, 58, 38, T.STONE)
    local ball = a:addBall(20, 28)
    a:run(30)
    local lx, ly = ball.body:getPosition()
    local game = { ball = ball, level = a.level, world = a.world, attempts = 0,
                   lie = { x = lx, y = ly }, tee = { x = lx, y = ly } }
    a:fill(17, 22, 23, 29, T.GLASS) -- (the lie is inside glass now)
    a:run(1)
    ball.body:setPosition(45 * CS, 28 * CS)
    require("src.game_update").burnBall(game)
    local x, y = ball.body:getPosition()
    assertTrue(not Spot.embedded(a.level, x, y) and Spot.isFree(a.level, a.world, x, y, ball.body),
        "put back into the glass at " .. x .. "," .. y)
    assertTrue(math.abs(x - lx) < 30 and y < 22 * CS, "not on top of the glass: " .. x .. "," .. y)
    -- and a ball that ends up inside a solid anyway is moved out of it
    ball.body:setPosition(20 * CS, 26 * CS)
    ball.body:setLinearVelocity(0, 0)
    for _ = 1, 30 do a:step(); Spot.update(game) end
    x, y = ball.body:getPosition()
    assertTrue(not Spot.embedded(a.level, x, y), "still stuck in the glass")
end)

test("the bullet bores through a fallen piece of ice / glass like through its cells; a weak shot doesn't", function()
    local Balls = require("src.balls")
    local function shoot(mat, power)
        local a = Arena.new(120, 60)
        a:fill(1, 50, 118, 57, T.STONE)
        a:fill(60, 31, 75, 48, mat)            -- a block hanging just over the floor ...
        a:fill(66, 30, 68, 30, T.STONE)        -- ... on a stone neck
        a:run(2)
        for x = 66, 68 do a.level:setCellType(x, 30, T.EMPTY) end
        a:run(60)                              -- (it drops a cell and lies there)
        assertTrue(#a.level.boulders == 1, "no fallen piece")
        local before = a.level.boulders[1].mask.count
        local ball = a:addBall(54, 46, Balls.TYPES.BULLET)
        a:run(5)
        ball:shoot({ x = 1, y = 0 }, power)
        local maxX = 0
        for _ = 1, 90 do a:step(); maxX = math.max(maxX, ball.body:getX()) end
        local after = 0
        for _, b in ipairs(a.level.boulders) do after = after + b.mask.count end
        return before - after, maxX / CS
    end
    for _, mat in ipairs({ T.ICE, T.GLASS }) do
        local cut, reach = shoot(mat, 1500)
        assertTrue(cut >= 16 and reach > 76, "a hard shot: cut " .. cut .. " cells, reached x " .. math.floor(reach))
        cut, reach = shoot(mat, 250)
        assertTrue(reach < 76 and reach > 56, "a weak shot: reached x " .. math.floor(reach) .. " (the piece is 60-75)")
    end
end)

test("a fallen piece split in two: the pieces keep its pixels where they were, its material and colours", function()
    local a = Arena.new(80, 60)
    a:fill(1, 50, 78, 57, T.STONE)
    a:fill(20, 31, 49, 36, T.ICE)            -- a long slab hanging over the floor ...
    a:fill(34, 30, 35, 30, T.STONE)          -- ... on a neck
    a:run(2)
    a.level:setCellType(34, 30, T.EMPTY); a.level:setCellType(35, 30, T.EMPTY)
    a:run(1)
    local b = a.level.boulders[1]
    assertTrue(b, "no piece")
    b.body:setType("static") -- (holds still: the pixels are compared in place)
    local before = {}
    for i in pairs(b.mask.cells) do
        local x, y = b:pixelWorldCenter(i)
        before[math.floor(x + 0.5) .. "," .. math.floor(y + 0.5)] = true
    end
    local cx, cy = b.body:getWorldPoint(b.body:getLocalCenter())
    local pieces = b:applyBlast(a.level, cx, cy, 40, 40) -- (a cut through the middle)
    assertTrue(#pieces >= 1, "not split")
    for _, p in ipairs({ b, pieces[1] }) do
        assertTrue(p.pixel == CS and p.material == T.ICE and p.palette == b.palette, "pixel / material / colours")
        for i in pairs(p.mask.cells) do
            local x, y = p:pixelWorldCenter(i)
            assertTrue(before[math.floor(x + 0.5) .. "," .. math.floor(y + 0.5)], "a pixel moved to " .. x .. "," .. y)
        end
    end
end)

test("the explosive ball stays explosive after its blast (it turned into the standard ball, even with none in the slots)", function()
    local Props = require("src.balls.props")
    local a = Arena.new(60, 60)
    a:fill(1, 50, 58, 58, T.STONE)
    local ball = a:addBall(30, 10, Balls.TYPES.EXPLODING)
    ball.isLaunched = true
    ball.body:setLinearVelocity(0, 500)
    a:run(40)
    assertTrue(ball.exploded, "no blast")
    assertTrue(Props.has(ball, "explosive") and not ball.shouldSwitchToStandard, "not explosive any more")
    ball:shoot({ x = 0, y = -1 }, 100)
    assertTrue(not ball.exploded, "the next shot doesn't arm it again")
end)

test("frost: below zero running water runs a while and sets (a frozen waterfall), sprayed drops fall as snow, the ice upgrade freezes the whole pond", function()
    local Balls = require("src.balls")
    -- a dam of water bursts down a step: it runs, then sets on the way
    local a = Arena.new(60, 60)
    a:fill(1, 56, 58, 58, T.STONE)
    a:fill(1, 20, 20, 55, T.STONE)              -- the step
    a:fill(3, 10, 18, 19, T.WATER)              -- the water on it
    a.level.temperature = -8
    a:run(60 * 12)
    local ice, water = a:count(T.ICE), a:count(T.WATER)
    assertTrue(ice > 40, "little froze: " .. ice .. " ice, " .. water .. " water")
    local below = 0
    for y = 21, 55 do for x = 21, 58 do if a.level:getCellType(x, y) == T.ICE then below = below + 1 end end end
    assertTrue(below > 5, "nothing froze on the way down (no frozen fall): " .. below)
    -- above zero the same water stays water
    local b = Arena.new(60, 60)
    b:fill(1, 56, 58, 58, T.STONE)
    b:fill(1, 20, 20, 55, T.STONE)
    b:fill(3, 10, 18, 19, T.WATER)
    b:run(60 * 12)
    assertTrue(b:count(T.ICE) == 0, "froze above zero")
    -- sprayed drops: snow
    local c = Arena.new(40, 40)
    c:fill(1, 36, 38, 38, T.STONE)
    c.level.temperature = -8
    for x = 15, 25 do c.level:setCellType(x, 10, T.SPRAY_WATER) end
    c:run(240)
    assertTrue(c:count(T.SPRAY_WATER) == 0 and c:count(T.WATER) <= 2, "sprayed drops didn't turn to snow: water " .. c:count(T.WATER) .. ", spray " .. c:count(T.SPRAY_WATER))
    assertTrue(c:count(T.SNOW) > 0, "no snow settled")
    -- the ice upgrade: the whole pond at once
    local d = Arena.new(60, 40)
    d:fill(1, 30, 58, 35, T.STONE)
    d:fill(10, 20, 49, 29, T.WATER)
    d:fill(1, 18, 9, 29, T.STONE); d:fill(50, 18, 58, 29, T.STONE)
    d.level.temperature = -8
    local ball = d:addBall(30, 15, Balls.TYPES.ICE_BALL)
    ball:shoot({ x = 0, y = 1 }, 200)
    d:run(60)
    assertTrue(d:count(T.WATER) == 0 and d:count(T.ICE) > 300, "the pond didn't freeze through: water " .. d:count(T.WATER))
end)

test("water runs, it doesn't pour like sand: a tank with a hole in its bottom sinks level and empties, the stream spreads flat", function()
    math.randomseed(3)
    local a = Arena.new(80, 60)
    a:fill(1, 56, 78, 58, T.STONE)
    a:fill(25, 5, 25, 25, T.STONE); a:fill(55, 5, 55, 25, T.STONE); a:fill(25, 25, 55, 25, T.STONE)
    a:fill(26, 8, 54, 24, T.WATER)
    a:run(200)
    a.level:setCellType(40, 25, T.EMPTY) -- (a hole in the middle of the bottom)
    -- the stream out of a small hole falls as a thin stream: no water
    -- running off sideways in mid-air
    local widest = 0
    for _ = 1, 60 do
        a:step()
        for y = 27, 40 do
            local n = 0
            for x = 1, 78 do if a.level:getCellType(x, y) == T.WATER then n = n + 1 end end
            widest = math.max(widest, n)
        end
    end
    assertTrue(widest <= 2, "the stream sprayed out sideways: " .. widest .. " cells across")
    a:run(90)
    -- the surface sinks level: no funnel over the hole (the top water row
    -- at the walls and over the hole within a few rows)
    local function top(x)
        for y = 5, 25 do if a.level:getCellType(x, y) == T.WATER then return y end end
        return 25
    end
    local spread = math.max(top(27), top(53), top(40)) - math.min(top(27), top(53), top(40))
    assertTrue(spread <= 4, "a funnel: the surface " .. top(27) .. " / " .. top(40) .. " / " .. top(53))
    a:run(400)
    local left = 0
    for y = 8, 24 do for x = 26, 54 do if a.level:getCellType(x, y) == T.WATER then left = left + 1 end end end
    assertTrue(left < 30, "the tank didn't empty: " .. left .. " cells left")
    -- the stream spread flat on the floor: no mound
    local h = {}
    for x = 5, 75, 10 do
        local n = 0
        for y = 30, 55 do if a.level:getCellType(x, y) == T.WATER then n = n + 1 end end
        h[#h + 1] = n
    end
    local hi, lo = math.max(unpack(h)), math.min(unpack(h))
    assertTrue(hi - lo <= 4, "the water piled up: depths " .. table.concat(h, " "))
end)

test("gunpowder: a fuse - fire runs along it fast and sets off the barrel at its end; wet it won't burn; a loose heap flares up", function()
    local Powder = require("src.powder")
    local Barrel = require("src.barrel")
    math.randomseed(5)
    local a = Arena.new(80, 30)
    a:fill(1, 25, 78, 28, T.STONE)
    a:fill(5, 24, 62, 24, T.POWDER) -- a fuse up to the barrel
    local barrel = Barrel.new(a.world, 64.5 * CS, 25 * CS - 17, "explosive")
    a.level.barrels = { barrel }
    a:run(40) -- (the barrel arms, settles)
    local n0 = a:count(T.POWDER)
    assertTrue(n0 >= 50, "the fuse fell apart: " .. n0)
    assertTrue(Powder.ignite(a.level, 5, 24), "didn't catch")
    a:run(30) -- half a second
    local left = a:count(T.POWDER)
    assertTrue(left < n0 and left > 0, "not running along it (or all at once): " .. left .. " of " .. n0)
    a:run(120)
    assertTrue(a:count(T.POWDER) == 0, "the fuse stopped: " .. a:count(T.POWDER) .. " left")
    assertTrue(barrel.exploded, "the barrel at its end didn't go off")
    -- wet: a puddle on the middle of a fuse stops it there
    local b = Arena.new(80, 30)
    b:fill(1, 25, 78, 28, T.STONE)
    b:fill(30, 23, 34, 24, T.STONE) -- (a little pit for the water)
    b:fill(31, 24, 33, 24, T.EMPTY)
    b:fill(5, 24, 29, 24, T.POWDER); b:fill(35, 24, 60, 24, T.POWDER)
    b:fill(31, 24, 33, 24, T.WATER)
    b:fill(29, 24, 29, 24, T.POWDER); b:fill(30, 24, 30, 24, T.POWDER); b:fill(34, 24, 34, 24, T.POWDER)
    b:run(20)
    Powder.ignite(b.level, 5, 24)
    b:run(200)
    local beyond = 0
    for x = 36, 60 do if b.level:getCellType(x, 24) == T.POWDER then beyond = beyond + 1 end end
    assertTrue(beyond >= 20, "the fire got past the wet powder: " .. beyond .. " left beyond")
    -- a heap lit by lava: it all flares up
    local c = Arena.new(40, 40)
    c:fill(1, 35, 38, 38, T.STONE)
    c:fill(15, 30, 22, 34, T.POWDER)
    c:fill(14, 34, 14, 34, T.LAVA)
    c:run(240)
    assertTrue(c:count(T.POWDER) == 0, "the heap didn't burn: " .. c:count(T.POWDER))
end)

test("beams: timber burns (fire next to it, a fuse of powder), burnt away it's gone - and the load on it falls; wet it won't catch", function()
    local Beam = require("src.beam")
    math.randomseed(3)
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 33, T.STONE)
    a:fill(12, 20, 13, 29, T.BEAM); a:fill(26, 20, 27, 29, T.BEAM) -- two posts
    a:fill(12, 18, 27, 19, T.BEAM)                                 -- a lintel
    a:fill(15, 13, 24, 17, T.SALT)                                 -- the load
    a:run(10)
    local load0 = 0
    for y = 13, 17 do for x = 15, 24 do if a.level:getCellType(x, y) == T.SALT then load0 = load0 + 1 end end end
    assertTrue(load0 == 50, "the load fell by itself: " .. load0)
    -- a fuse of powder to the foot of each post
    a:fill(5, 29, 11, 29, T.POWDER); a:fill(28, 29, 34, 29, T.POWDER)
    require("src.powder").ignite(a.level, 5, 29); require("src.powder").ignite(a.level, 34, 29)
    a:run(900)
    local left = 0
    for y = 13, 17 do for x = 15, 24 do if a.level:getCellType(x, y) == T.SALT then left = left + 1 end end end
    assertTrue(a:count(T.BEAM) < 40, "the beams didn't burn: " .. a:count(T.BEAM) .. " left")
    assertTrue(left == 0, "the load didn't fall: " .. left .. " cells still up")
    -- wet: water against it, it won't catch
    local b = Arena.new(20, 20)
    b:fill(1, 15, 18, 18, T.STONE)
    b:fill(8, 10, 8, 14, T.BEAM)
    b:fill(9, 10, 9, 14, T.WATER)
    assertTrue(not Beam.ignite(b.level, 8, 12), "a wet beam caught")
end)

test("timber burns on as a falling piece: a burning deck that loses its hold falls burning, lights the powder it lands on and burns away within ~BURN_TIME + 2 s; an unlit piece catches from fire", function()
    local Beam = require("src.beam")
    local function scene(lit)
        local a = Arena.new(40, 40)
        a:fill(1, 30, 38, 33, T.STONE)
        a:fill(8, 5, 13, 14, T.STONE); a:fill(27, 5, 32, 14, T.STONE) -- two pillars
        a:fill(15, 10, 25, 12, T.BEAM)                                 -- a deck ...
        a:fill(14, 11, 14, 11, T.BEAM); a:fill(26, 11, 26, 11, T.BEAM) -- ... on two pegs
        a:fill(16, 26, 24, 29, T.POWDER)                               -- a powder heap under it
        a:run(5)
        for _, x in ipairs({ 14, 26 }) do
            if lit then Beam.ignite(a.level, x, 11); Beam.burning[x .. ",11"].t = 0.2
            else a.level:setCellType(x, 11, T.EMPTY) end -- (cold: the pegs just go)
        end
        if lit then
            for y = 10, 12 do for x = 15, 25 do Beam.ignite(a.level, x, y); Beam.burning[x .. "," .. y].t = Beam.BURN_TIME end end
        end
        return a
    end
    -- lit: it falls burning
    local a = scene(true)
    local powder0 = a:count(T.POWDER)
    local fell, burning = false, false
    for _ = 1, 60 do
        a:step()
        if #a.level.boulders > 0 then fell = true; burning = burning or a.level.boulders[1].burn ~= nil end
    end
    assertTrue(fell and burning, "the deck didn't fall as a burning piece: fell " .. tostring(fell) .. " burning " .. tostring(burning))
    assertTrue(a:count(T.BEAM) == 0, "deck cells stayed in the grid: " .. a:count(T.BEAM))
    a:run(60 * (Beam.BURN_TIME * 1.2 + 1))
    local left = 0
    for _, b in ipairs(a.level.boulders) do if b.body then left = left + 1 end end
    assertTrue(left == 0, "the burning piece is still there: " .. left)
    assertTrue(a:count(T.POWDER) < powder0 * 0.5, "it didn't light the powder it fell on: " .. a:count(T.POWDER) .. " of " .. powder0)
    -- unlit: it falls cold; fire next to it lights it
    local u = scene(false)
    u:fill(16, 26, 24, 29, T.STONE) -- (no powder: a cold landing)
    u:run(60)
    local piece = u.level.boulders[1]
    assertTrue(piece and piece.body and not piece.burn, "the cold deck didn't fall as a cold piece")
    for _ = 1, 120 do
        local x, y = piece.body:getPosition()
        local gx, gy = math.floor(x / CS), math.floor(y / CS)
        for dx = -6, 6 do if u.level:getCellType(gx + dx, gy - 2) == T.EMPTY then require("src.fire").createFire(u.level, gx + dx, gy - 2) end end
        u:step()
        if piece.burn then break end
    end
    assertTrue(piece.burn ~= nil, "fire didn't light the fallen timber")
end)

test("fallen pieces react to what they lie in: glass and salt melt away in lava, ice in it fast, salt dissolves in water; a gold ore piece cracks into nuggets on a hard landing on rock, stays whole in water", function()
    local function drop(material, liquid, frames)
        local a = Arena.new(40, 40)
        a:fill(1, 30, 38, 33, T.STONE)
        if liquid then a:fill(1, 22, 38, 29, liquid) end
        a:fill(8, 5, 13, 14, T.STONE); a:fill(27, 5, 32, 14, T.STONE) -- two pillars ...
        a:fill(15, 10, 25, 12, material)                              -- ... the slab between
        a:fill(14, 11, 14, 11, T.BEAM); a:fill(26, 11, 26, 11, T.BEAM) -- ... on two pegs
        a:run(3)
        local n0 = a:count(material)
        a.level:setCellType(14, 11, T.EMPTY); a.level:setCellType(26, 11, T.EMPTY)
        a:run(10)
        assertTrue(#a.level.boulders > 0, "the " .. material .. " slab didn't fall as a piece")
        a:run(frames)
        local pixels = 0
        for _, b in ipairs(a.level.boulders) do if b.body then pixels = pixels + b.mask.count end end
        return pixels, n0, a
    end
    local glass, n0 = drop(T.GLASS, T.LAVA, 60 * 6)
    assertTrue(glass < n0 * 0.2, "glass didn't melt in lava: " .. glass .. " of " .. n0)
    local ice = drop(T.ICE, T.LAVA, 60 * 2)
    assertTrue(ice < n0 * 0.2, "ice didn't melt in lava fast: " .. ice)
    local salt = drop(T.SALT, T.LAVA, 60 * 5)
    assertTrue(salt < n0 * 0.3, "salt didn't melt in lava: " .. salt)
    local saltW = drop(T.SALT, T.WATER, 60 * 20)
    assertTrue(saltW < n0 * 0.5, "salt didn't dissolve in water: " .. saltW)
    -- gold ore: on rock it cracks into nuggets, in water it stays whole
    local _, ore0, a = drop(T.GOLD, nil, 60 * 2)
    assertTrue(a:count(T.NUGGET) >= ore0 * 0.7, "the ore didn't crack into nuggets: " .. a:count(T.NUGGET) .. " of " .. ore0)
    local whole, oreW = drop(T.GOLD, T.WATER, 60 * 2)
    assertTrue(whole >= oreW - 2, "the ore cracked in water: " .. whole .. " of " .. oreW)
end)

test("a burning timber deck with gold ore on it: the deck burns, the ore drops onto rock and cracks - nuggets to take (at least 70 % of the ore)", function()
    local Beam = require("src.beam")
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 33, T.STONE)
    a:fill(8, 5, 13, 14, T.STONE); a:fill(27, 5, 32, 14, T.STONE)
    a:fill(14, 12, 26, 13, T.BEAM)          -- the deck, resting on the pillars' edges
    a:fill(16, 9, 24, 11, T.GOLD)           -- gold ore on it
    a:run(3)
    local ore0 = a:count(T.GOLD)
    for x = 14, 26 do for y = 12, 13 do Beam.ignite(a.level, x, y); Beam.burning[x .. "," .. y].t = 0.3 end end
    a:run(60 * 5)
    local nuggets = a:count(T.NUGGET)
    assertTrue(nuggets >= ore0 * 0.7, "the gold didn't pay out: " .. nuggets .. " nuggets of " .. ore0 .. " ore")
end)

test("burning timber crumbs (a piece too small for a body) settle as burning timber", function()
    local Beam = require("src.beam")
    local Boulder = require("src.boulder")
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 33, T.STONE)
    local cells = {}
    for x = 10, 19 do cells[#cells + 1] = { x, 20, T.BEAM, 2 } end -- (all burning, 2 s left)
    local b = Boulder.fromCells(a.level, cells)
    a.level.boulders[#a.level.boulders + 1] = b
    -- burn a gap: a 3-pixel end breaks off - too small for a body, it crumbles
    for _, i in ipairs({ 7 }) do b.mask.cells[i] = nil; b.mask.count = b.mask.count - 1 end
    local x, y = b.body:getPosition()
    local pieces, gone = b:split(a.level, x, y, b.size)
    a:run(90)
    local lit = 0
    for key in pairs(Beam.burning) do
        local bx, by = key:match("(%-?%d+),(%-?%d+)")
        if a.level:getCellType(tonumber(bx), tonumber(by)) == T.BEAM then lit = lit + 1 end
    end
    assertTrue(lit > 0, "the burning crumbs settled cold")
end)

test("the tide: the level's first shot is free, then it rises every `every` shots, smoothly over RISE_TIME (not a jump), never past its max", function()
    local Tide = require("src.tide")
    local a = Arena.new(30, 60)
    a:fill(1, 50, 28, 58, T.STONE)
    a.level.tides = Tide.load({ { x0 = 5, x1 = 20, top = 50, max = 30, rate = 2, every = 2, kind = "lava" } })
    local t = a.level.tides[1]
    local Game = { level = a.level, attempts = 0 }
    Tide.update(Game, 0)
    Game.attempts = 1; Tide.update(Game, 0.01)
    assertTrue(t.top == 50 and t.pending == 0, "the first shot raised it")
    Game.attempts = 2; Tide.update(Game, 0.01)
    assertTrue(t.top == 50 and t.pending == 0, "every = 2: it rose on shot 2")
    Game.attempts = 3; Tide.update(Game, 0.01)
    assertTrue(t.pending > 0 and t.top == 50, "it jumped instead of rising: top " .. t.top)
    Tide.update(Game, Tide.RISE_TIME / 2 + 0.01)
    assertTrue(t.top == 49, "half-way: top " .. t.top)
    Tide.update(Game, Tide.RISE_TIME)
    assertTrue(t.top == 48 and t.pending == 0, "not risen: top " .. t.top)
    for k = 4, 60 do Game.attempts = k; Tide.update(Game, 1) end
    assertTrue(t.top == 30, "past or short of its max: " .. t.top)
end)

test("far from the camera the world runs slower, not stopped: sand far off the view falls a step in three, sand in view every step", function()
    local Updater = require("src.updater")
    local a = Arena.new(200, 40)
    a:fill(1, 35, 198, 38, T.STONE)
    a:fill(10, 5, 12, 5, T.SAND)    -- in view
    a:fill(180, 5, 182, 5, T.SAND)  -- far off it
    a.level.viewMinX, a.level.viewMinY, a.level.viewMaxX, a.level.viewMaxY = 0, 0, 40, 39
    a:run(25)
    local function lowest(x0)
        local m = 0
        for y = 0, 39 do for x = x0, x0 + 2 do if a.level:getCellType(x, y) == T.SAND then m = math.max(m, y) end end end
        return m
    end
    local near, far = lowest(10), lowest(180)
    assertTrue(near > far + 2 and far > 5, "near " .. near .. ", far " .. far)
    a:run(300)
    assertTrue(lowest(180) == 34, "the far sand never landed: " .. lowest(180))
    a.level.viewMinX = nil
    assertTrue(Updater.FAR_EVERY > 1, "no throttle")
end)

test("burned in lava, the ball goes back to the last lie clear of lava (not one next to it); banners: no repeats, at most 3, none left at a new level", function()
    local GU = require("src.game_update")
    local a = Arena.new(60, 30)
    a:fill(30, 20, 34, 27, T.LAVA)
    local CS = CellTypes.SIZE
    assertTrue(GU.nearLava(a.level, 29 * CS, 19 * CS, 20), "a spot by the lava isn't near it")
    assertTrue(not GU.nearLava(a.level, 10 * CS, 19 * CS, 20), "a spot far off is near lava")
    -- the banners
    Discoveries.clear()
    for _ = 1, 5 do Discoveries.toast("BURNED IN LAVA!") end
    assertTrue(#Discoveries.toasts == 1, "the same banner queued " .. #Discoveries.toasts .. " times")
    for k = 1, 6 do Discoveries.toast("banner " .. k) end
    assertTrue(#Discoveries.toasts == Discoveries.QUEUE_MAX and Discoveries.toasts[1].text == "BURNED IN LAVA!", "the queue isn't capped")
    Discoveries.clear()
    assertTrue(#Discoveries.toasts == 0, "not cleared")
end)

return tests
