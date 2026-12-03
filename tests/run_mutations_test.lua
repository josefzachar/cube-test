-- tests/run_mutations_test.lua - Mutations, lab/run "session" levels and the
-- run prototype (levelgen/run.lua)

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Mutations = require("src.mutations")
local Collision = require("src.collision")
local Progress = require("src.progress")

local T = CellTypes.TYPES

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

-- Run fn with the given mutations active, always clearing them afterwards
local function withMutations(list, fn)
    Mutations.set(list)
    local ok, err = pcall(fn)
    Mutations.set({})
    if not ok then error(err, 0) end
end

---------------------------------------------------------------------------
-- Mutations
---------------------------------------------------------------------------

test("bouncy: every new ball (also after switching type) is bouncy", function()
    withMutations({ "bouncy" }, function()
        local a = Arena.new(40, 30)
        local ball = a:addBall(10, 10)
        assertTrue(ball.body:getFixtures()[1]:getRestitution() > 0.8, "created ball")
        local other = Balls.changeBallType(ball, a.world, Balls.TYPES.HEAVY)
        assertTrue(other.body:getFixtures()[1]:getRestitution() > 0.8, "changed ball")
    end)
    local a = Arena.new(40, 30)
    assertTrue(a:addBall(10, 10).body:getFixtures()[1]:getRestitution() < 0.8, "no mutation: normal bounce")
end)

test("ball model: special balls are a body + properties; properties combine with any body", function()
    local Props = require("src.balls.props")
    local a = Arena.new(60, 40)
    local presets = {
        [Balls.TYPES.ICE_BALL] = "ice", [Balls.TYPES.WATER_BALL] = "water",
        [Balls.TYPES.EXPLODING] = "explosive", [Balls.TYPES.SPRAYING] = "spray",
    }
    for ballType, id in pairs(presets) do
        local ball = Balls.createBall(a.world, 100, 100, ballType)
        assertTrue(ball.ballType == ballType and ball.bodyType == Balls.TYPES.STANDARD, "preset " .. id)
        assertTrue(Props.has(ball, id) and #Props.list(ball) == 1, "props of " .. id)
        ball.body:destroy()
    end
    -- a heavy ice ball: heavy body, freezes water
    a:fill(1, 30, 58, 37, T.STONE)
    a:fill(20, 27, 45, 29, T.WATER)
    local ball = a:addBall(10, 25, Balls.TYPES.HEAVY)
    Props.apply(ball, "ice")
    assertTrue(ball.bodyType == Balls.TYPES.HEAVY and Props.has(ball, "ice"), "heavy + ice")
    ball:shoot({ x = 1, y = 0 }, 1200)
    a:run(120)
    assertTrue(a:count(T.ICE) > 0, "heavy ice ball froze nothing")
    -- explosive + bouncy: bouncy is applied after the explosive's fixture
    local b = Balls.createBall(a.world, 100, 100, Balls.TYPES.EXPLODING)
    Props.apply(b, "bouncy")
    assertTrue(b.body:getFixtures()[1]:getRestitution() > 0.8 and b.explode, "explosive + bouncy")
end)

test("ice (old id: frost): a standard ball freezes the water it flies over", function()
    withMutations({ "frost" }, function()
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 37, T.STONE)
        a:fill(20, 27, 45, 29, T.WATER)
        local ball = a:addBall(10, 25)
        ball:shoot({ x = 1, y = 0 }, 1200)
        a:run(120)
        assertTrue(a:count(T.ICE) > 0, "no ice")
    end)
end)

test("sand trail / water: the ball leaves material behind in flight", function()
    for _, case in ipairs({ { "sand_trail", T.SAND }, { "water", T.SPRAY_WATER } }) do
        withMutations({ case[1] }, function()
            local a = Arena.new(80, 50)
            a:fill(1, 45, 78, 47, T.STONE)
            local ball = a:addBall(10, 40)
            ball:shoot({ x = 0.7, y = -0.7 }, 1500)
            a:run(20)
            assertTrue(a:count(case[2]) >= 5, case[1] .. ": only " .. a:count(case[2]) .. " cells")
        end)
    end
end)

test("blast on impact: a hard hit blows a crater into dirt", function()
    local function removed(list)
        local n
        withMutations(list, function()
            local a = Arena.new(60, 60)
            a:fill(1, 25, 58, 57, T.DIRT)
            local before = a:count(T.DIRT)
            local ball = a:addBall(30, 12)
            ball:shoot({ x = 0, y = 1 }, 100) -- hits at ~400 px/s: under dirt's crater threshold
            a:run(40)
            n = before - a:count(T.DIRT)
        end)
        return n
    end
    local plain, blast = removed({}), removed({ "blast_impact" })
    assertTrue(plain == 0, "without the mutation the hit should not dig: " .. plain)
    assertTrue(blast >= 10, "blast removed only " .. blast)
end)

test("digger: the same hit knocks dirt loose only with the mutation", function()
    local function removed(list)
        local n
        withMutations(list, function()
            local a = Arena.new(60, 60)
            a:fill(1, 25, 58, 57, T.DIRT)
            local before = a:count(T.DIRT)
            local ball = a:addBall(30, 12)
            ball:shoot({ x = 0, y = 1 }, 100)
            a:run(40)
            n = before - a:count(T.DIRT)
        end)
        return n
    end
    local plain, dig = removed({}), removed({ "digger" })
    assertTrue(dig > plain, "digger " .. dig .. " vs plain " .. plain)
end)

---------------------------------------------------------------------------
-- Session levels (lab / run)
---------------------------------------------------------------------------

local function sessionLevel(extra)
    local cells = {}
    for _, y in ipairs({ 28, 29 }) do
        cells[tostring(y)] = {}
        for x = 0, 59 do cells[tostring(y)][tostring(x)] = T.STONE end
    end
    local data = { name = "session test", width = 60, height = 30, startX = 5, startY = 25,
                   winHoleX = 50, winHoleY = 28, cells = cells, availableBalls = { standard = true },
                   chests = { { x = 200, y = 271, ball = "ice" } } }
    for k, v in pairs(extra or {}) do data[k] = v end
    love.filesystem.write("session_test.json", require("src.json").encode(data))
    require("levelgen.play").start(love.filesystem.getSaveDirectory() .. "/session_test.json")
    love.filesystem.remove("session_test.json")
    return require("src.game")
end

test("session level: only the level's balls, chests give balls without saving", function()
    Progress.unlock("heavy") -- the player owns heavy in their save
    local Game = sessionLevel({ session = true, mutations = { "frost" } })
    local UI = require("src.ui")
    assertTrue(Game.session and Game.session.owned.standard, "session missing")
    assertTrue(not UI.availableBalls[Balls.TYPES.HEAVY], "saved balls must not leak into a lab level")
    assertTrue(Mutations.has("frost"), "mutation from the level data")
    local Chest = require("src.chest")
    Chest.grant(Game.level.chests[1])
    assertTrue(UI.availableBalls[Balls.TYPES.ICE_BALL] and Game.session.owned.ice, "chest ball not granted")
    assertTrue(not Progress.isUnlocked("ice"), "a lab chest must not save the ball")

    -- a normal level: saved balls are there, no mutations
    Game = sessionLevel({})
    assertTrue(Game.session == nil and UI.availableBalls[Balls.TYPES.HEAVY], "normal level")
    assertTrue(not Mutations.has("frost"), "mutations leaked into a normal level")
end)

---------------------------------------------------------------------------
-- Run
---------------------------------------------------------------------------

local Run = require("levelgen.run")

test("run: holes get longer, carry par, the run's balls and mutations", function()
    local run = Run.new(42)
    run.mutations.ice = true
    run.owned.heavy = true
    local d1 = run:buildHole()
    run.hole = 5
    local d5 = run:buildHole()
    assertTrue(d1.session and d1.par and d1.par >= 3, "hole 1 data")
    assertTrue(d5.width > d1.width or d5.height > d1.height, "hole 5 should be bigger")
    assertTrue(d5.par > d1.par, "par " .. d1.par .. " -> " .. d5.par)
    assertTrue(d1.availableBalls.heavy and not d1.availableBalls.bullet, "balls")
    assertTrue(d1.mutations[1] == "ice", "mutations")
end)

test("run: spare strokes, coins, offers, reroll, pick, out of strokes, complete", function()
    local run = Run.new(7)
    local Scoring = require("src.scoring")
    -- hole 1 in 3 shots, par 5: 2 under par earns 2 spare strokes
    run.par = 5
    run:holeWon(3, Scoring.result(3, 5))
    assertTrue(run.strokes == Run.START_STROKES + 2, "spare " .. run.strokes)
    assertTrue(run.coins == 20 and run.state == "reward", "coins " .. run.coins)
    assertTrue(#run.offers == 3, "offers " .. #run.offers)
    local keys = {}
    for _, o in ipairs(run.offers) do
        local k = o.kind .. tostring(o.id or o.n)
        assertTrue(not keys[k], "duplicate offer " .. k)
        keys[k] = true
        assertTrue(not (o.kind == "ball" and o.id == "standard"), "standard offered")
    end
    assertTrue(run:reroll() and run.coins == 10, "reroll costs coins")
    assertTrue(run:reroll() and run.coins == 0 and not run:reroll(), "can't reroll without coins")
    local o = run.offers[2]
    local spare = run.strokes
    assertTrue(run:choose(2) and run.hole == 2 and run.state == "playing", "choose")
    if o.kind == "ball" then assertTrue(run.owned[o.id], "ball not owned")
    elseif o.kind == "mutation" then assertTrue(run.mutations[o.id], "mutation not active")
    else assertTrue(run.strokes == spare + o.n, "strokes not added") end
    -- an owned ball / active mutation is not offered again
    run.owned.heavy, run.mutations.frost = true, true
    for _ = 1, 30 do
        for _, of in ipairs(run:makeOffers()) do
            assertTrue(not (of.kind == "ball" and of.id == "heavy") and not (of.kind == "mutation" and of.id == "frost"),
                "owned/active offered again")
        end
    end
    -- hole 2: par 4, 2 over par costs 2 spare strokes
    run.par = 4
    local before = run.strokes
    run.state = "playing"
    run:holeWon(6, Scoring.result(6, 4))
    assertTrue(run.strokes == before - 2, "over par should cost spare strokes")
    -- out of strokes: allowed shots = par + spare, ball at rest and not in
    run.state, run.par, run.strokes = "playing", 4, 3
    assertTrue(run:shotsAllowed() == 7, "allowed " .. run:shotsAllowed())
    assertTrue(not run:checkOutOfStrokes(7, true, false), "ball still moving")
    assertTrue(not run:checkOutOfStrokes(6, false, false), "a shot is left")
    assertTrue(run:checkOutOfStrokes(7, false, false) and run.state == "over", "should be over")
    -- last hole -> complete
    local done = Run.new(1)
    done.hole = done.holes
    done:holeWon(2, Scoring.result(2, 4))
    assertTrue(done.state == "complete", "state " .. done.state)
end)

test("run: start anywhere (lab), skip a hole, typical loadout", function()
    local run = Run.new(9, { hole = 3, holes = 8, strokes = 2, coins = 50, balls = { "ice" }, mutations = { "bouncy" } })
    assertTrue(run.hole == 3 and run.holes == 8 and run.strokes == 2 and run.coins == 50, "opts")
    assertTrue(run.owned.ice and run.mutations.bouncy, "loadout")
    run.par = 5
    assertTrue(run:skip() and run.state == "reward" and run.strokes == 2, "skip counts as par")
    local opts = Run.optsFromArgs({ "--run", "5", "--hole", "4", "--balls", "ice,heavy", "--mutations", "frost" })
    assertTrue(opts.hole == 4 and opts.balls[2] == "heavy" and opts.mutations[1] == "frost", "args")
    local sim = Run.simulateTo(9, 4, 6)
    assertTrue(sim.hole == 4 and sim.state == "playing", "simulated to hole 4")
    local picks = 0
    for b in pairs(sim.owned) do if b ~= "standard" then picks = picks + 1 end end
    for _ in pairs(sim.mutations) do picks = picks + 1 end
    assertTrue(picks + (sim.strokes - Run.START_STROKES) / Run.EXTRA_STROKES == 3, "three picks")
    local pv = Run.preview(9, 2)
    assertTrue(pv.par > 0 and #pv.rooms >= 3 and pv.result.grid, "preview")
end)

test("run: a hole loads in the game with the run's mutations and balls", function()
    local run = Run.new(3)
    run.mutations.sand_trail = true
    run:startHole()
    local Game = require("src.game")
    local UI = require("src.ui")
    assertTrue(Game.run == run and Game.session, "run not attached")
    assertTrue(Mutations.has("sand_trail"), "mutation not active")
    assertTrue(not UI.availableBalls[Balls.TYPES.BULLET], "ball not owned by the run is available")
    assertTrue(Game.par and Game.par > 0, "par")
    run:draw()
    Mutations.set({})
end)

test("run: resetting the level keeps the shots already taken", function()
    local Game = require("src.game")
    local run = Run.new(4)
    run:startHole()
    Game.attempts = 3
    run:update()
    Game.init(Game.MODES.PLAY, 1) -- the reset button / R
    assertTrue(Game.attempts == 0 and Game.run == nil, "precondition: reset clears the counter")
    run:levelReset()
    assertTrue(Game.attempts == 3 and Game.run == run, "shots after reset: " .. Game.attempts)
    run:startHole() -- a new hole starts from zero
    assertTrue(run.shotsTaken == 0 and Game.attempts == 0, "new hole")
    Mutations.set({})
end)

test("run: hole 1 starts with a feature room; the menu gets its levels back after the run", function()
    local Rooms = require("levelgen.rooms")
    local names = {}
    for _, f in ipairs(Rooms.FEATURES) do names[f.name] = true end
    for seed = 1, 8 do
        local pv = Run.preview(seed, 1)
        assertTrue(pv.rooms[1]:find("^start %(") ~= nil, "start variant not shown: " .. pv.rooms[1])
        assertTrue(names[pv.rooms[2]], "seed " .. seed .. ": hole 1 middle room " .. tostring(pv.rooms[2]))
    end
    local Menu = require("src.menu")
    local run = Run.new(5)
    run:startHole()
    assertTrue(Menu.loadLevel(1) == run.data, "the run's hole should load while the run is on")
    run.inGame = false -- (escape to the menu)
    assertTrue(Menu.loadLevel(1) ~= run.data, "the menu still loads the run's hole")
    Mutations.set({})
end)

return tests
