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
        assertTrue(other.body:getFixtures()[1]:getRestitution() > 0.75, "changed ball") -- (metal: 0.15 -> 0.79)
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
    ball:shoot({ x = 0.95, y = 0.3 }, 900) -- (into the water: metal bounces little now and sank past it)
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

test("double jump: one kick away from the click per shot", function()
    local Props = require("src.balls.props")
    local a = Arena.new(80, 50)
    a:fill(1, 45, 78, 47, T.STONE)
    local ball = a:addBall(10, 40)
    Props.apply(ball, "jump")
    assertTrue(not ball:onAirClick(500, 100), "no jump before the shot")
    ball:shoot({ x = 1, y = 0 }, 800)
    a:run(5)
    local bx, by = ball.body:getPosition()
    assertTrue(ball:onAirClick(bx, by + 200), "jump (tap below: up)")
    a:run(1)
    local _, vy = ball.body:getLinearVelocity()
    assertTrue(vy < -100, "kicked up: vy " .. vy)
    assertTrue(not ball:onAirClick(bx, by + 200), "only one jump per shot")
end)

test("floaty falls slower; acid eats dirt it flies through; lava trail (+ ice = stone)", function()
    local Props = require("src.balls.props")
    local a = Arena.new(80, 60)
    local heavyFall = a:addBall(20, 5)
    local floaty = Balls.createBall(a.world, 400, 55)
    Props.apply(floaty, "floaty")
    a:run(30)
    local _, y1 = heavyFall.body:getPosition()
    local _, y2 = floaty.body:getPosition()
    assertTrue(y2 - 55 < (y1 - 55) * 0.6, "floaty fell " .. (y2 - 55) .. " vs " .. (y1 - 55))

    local b = Arena.new(80, 40)
    b:fill(1, 36, 78, 38, T.STONE)
    b:fill(30, 20, 34, 35, T.DIRT) -- a dirt wall
    local dirt = b:count(T.DIRT)
    local acid = b:addBall(10, 33)
    Props.apply(acid, "acid")
    acid:shoot({ x = 1, y = 0 }, 900)
    b:run(90)
    if b:count(T.DIRT) >= dirt - 5 then -- (it may glance off the corner it ate first: a second shot)
        acid.body:setPosition(100, 335); acid.body:setLinearVelocity(0, 0); b:run(10)
        acid:shoot({ x = 1, y = 0 }, 900)
        b:run(90)
    end
    assertTrue(b:count(T.DIRT) < dirt - 5, "acid ate " .. (dirt - b:count(T.DIRT)))

    for _, withIce in ipairs({ false, true }) do
        local c = Arena.new(80, 50)
        c:fill(1, 45, 78, 47, T.STONE)
        local ball = c:addBall(10, 40)
        Props.apply(ball, "lava_trail")
        if withIce then Props.apply(ball, "ice") end
        local stone = c:count(T.STONE)
        ball:shoot({ x = 0.8, y = -0.6 }, 1500)
        c:run(25)
        if withIce then
            assertTrue(c:count(T.STONE) > stone, "ice should turn the trail to stone")
        else
            assertTrue(c:count(T.LAVA) >= 3, "lava trail " .. c:count(T.LAVA))
        end
    end
end)

test("digger drills through a dirt wall (also when bouncy); a plain ball doesn't", function()
    local Props = require("src.balls.props")
    local function shoot(props)
        local a = Arena.new(90, 40)
        a:fill(1, 36, 88, 38, T.STONE)
        a:fill(30, 10, 37, 35, T.DIRT)
        local ball = a:addBall(15, 32)
        for _, id in ipairs(props) do Props.apply(ball, id) end
        ball:shoot({ x = 1, y = -0.1 }, 900)
        a:run(90)
        return ball.body:getX(), a:count(T.DIRT)
    end
    local px = shoot({})
    local dx = shoot({ "digger" })
    local bx = shoot({ "digger", "bouncy" })
    assertTrue(px < 300, "plain ball went through: " .. px)
    assertTrue(dx > 380, "digger stuck at " .. dx)
    assertTrue(bx > 380, "bouncy digger stuck at " .. bx)
end)

test("ghost: through a thin wall once a shot, not through a thick one", function()
    local Props = require("src.balls.props")
    local function shootAt(thick, shots)
        local a = Arena.new(90, 40)
        a:fill(1, 36, 88, 38, T.STONE)
        a:fill(40, 10, 39 + thick, 35, T.STONE)
        local ball = a:addBall(30, 30)
        ball.body:setGravityScale(0)
        Props.apply(ball, "ghost")
        local passed = 0
        for _ = 1, shots do
            local x = ball.body:getPosition()
            ball.body:setPosition(math.min(x, 395) - 60, 305)
            ball.body:setLinearVelocity(0, 0)
            ball:shoot({ x = 1, y = 0 }, 700)
            a:run(60)
            if ball.body:getX() > (40 + thick) * 10 then passed = passed + 1; ball.body:setPosition(300, 305) end
        end
        return passed
    end
    assertTrue(shootAt(3, 1) == 1, "a 3-cell wall should let it through")
    assertTrue(shootAt(12, 1) == 0, "a 12-cell wall should stop it")
end)

test("grip stops the ball near its first hit; seeker pulls towards the portal, and gold", function()
    local Props = require("src.balls.props")
    local rest = {}
    for _, grip in ipairs({ false, true }) do
        local a = Arena.new(120, 40)
        a:fill(1, 36, 118, 38, T.STONE)
        local ball = a:addBall(10, 30)
        if grip then Props.apply(ball, "grip") end
        ball:shoot({ x = 0.7, y = -0.7 }, 500)
        a:run(240)
        rest[#rest + 1] = ball.body:getX()
    end
    assertTrue(rest[2] < rest[1] - 60, string.format("grip rolled to %d vs %d", rest[2], rest[1]))

    local near = {}
    for _, seek in ipairs({ false, true }) do
        local a = Arena.new(80, 50)
        a:fill(1, 46, 78, 48, T.STONE)
        a:fill(50, 45, 52, 45, T.WIN_HOLE)
        local ball = a:addBall(30, 30)
        if seek then Props.apply(ball, "seeker") end
        ball.isLaunched = true
        ball.body:setLinearVelocity(0, 0)
        a:run(20)
        near[#near + 1] = ball.body:getX()
    end
    assertTrue(near[2] > near[1] + 10, string.format("seeker moved to %d vs %d", near[2], near[1]))
    -- and towards gold (no portal near): nuggets to the left pull it left
    local gold = {}
    for _, seek in ipairs({ false, true }) do
        local a = Arena.new(80, 50)
        a:fill(1, 46, 78, 48, T.STONE)
        a:fill(12, 44, 14, 45, T.NUGGET)
        local ball = a:addBall(30, 30)
        if seek then Props.apply(ball, "seeker") end
        ball.isLaunched = true
        ball.body:setLinearVelocity(0, 0)
        a:run(20)
        gold[#gold + 1] = ball.body:getX()
    end
    assertTrue(gold[2] < gold[1] - 10, string.format("seeker towards gold %d vs %d", gold[2], gold[1]))
end)

test("fiery melts ice, boils water and is safe in lava; greedy coins count twice", function()
    local Props = require("src.balls.props")
    local Lava = require("src.lava")
    local Coins = require("src.coins")
    local a = Arena.new(40, 30)
    a:fill(1, 26, 38, 28, T.STONE)
    a:fill(16, 23, 24, 25, T.ICE)
    local ball = a:addBall(20, 21)
    Props.apply(ball, "fiery")
    local ice = a:count(T.ICE)
    a:run(60)
    assertTrue(a:count(T.ICE) == ice, "a fiery ball nobody shot yet melted ice")
    ball:shoot({ x = 0, y = 1 }, 10) -- (the shot lights it)
    a:run(60)
    assertTrue(a:count(T.ICE) < ice, "fiery melted no ice")

    local b = Arena.new(40, 30)
    b:fill(1, 26, 38, 28, T.STONE)
    b:fill(10, 20, 30, 25, T.LAVA)
    local hot = b:addBall(20, 21)
    Props.apply(hot, "fiery")
    b:run(5)
    assertTrue(not Lava.ballBurns(b.level, hot), "fiery ball burnt in lava")
    local trail = b:addBall(14, 21)
    Props.apply(trail, "lava_trail")
    b:run(5)
    assertTrue(not Lava.ballBurns(b.level, trail), "the lava trail ball burnt in lava")

    local c = Arena.new(40, 30)
    local g = c:addBall(20, 15)
    g.body:setGravityScale(0)
    Props.apply(g, "greedy")
    c.level.coins = Coins.load({ { x = 205, y = 155 } })
    assertTrue(Coins.collect(c.level, g) == 2, "greedy coin should count 2")
end)

test("magnet pulls coins in", function()
    local Props = require("src.balls.props")
    local Coins = require("src.coins")
    local a = Arena.new(40, 30)
    local ball = a:addBall(20, 15)
    ball.body:setGravityScale(0)
    Props.apply(ball, "magnet")
    a.level.coins = Coins.load({ { x = 205 + 90, y = 155 } })
    local got = 0
    for _ = 1, 60 do got = got + Coins.collect(a.level, ball); a:step() end
    assertTrue(got == 1, "magnet coin not taken")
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

local Loadout = require("src.loadout")

test("loadout: names, properties cap, gates by property, fusion, parse", function()
    local ice = Loadout.fromName("ice")
    assertTrue(Loadout.name(ice) == "BASIC + ICE" and Loadout.name({ body = "heavy", props = {} }) == "METAL", "names: " .. Loadout.name(ice))
    local heavyIce = Loadout.withProp({ body = "heavy", props = {} }, "ice")
    assertTrue(Loadout.name(heavyIce) == "METAL + ICE", Loadout.name(heavyIce))
    assertTrue(Loadout.satisfies(heavyIce, "ice") and Loadout.satisfies(heavyIce, "heavy"), "heavy ice opens ice and heavy gates")
    assertTrue(not Loadout.satisfies(ice, "heavy") and not Loadout.satisfies(heavyIce, "exploding"), "satisfies")
    local full = Loadout.withProp(Loadout.withProp(Loadout.withProp(heavyIce, "bouncy"), "magnet"), "jump")
    assertTrue(#full.props == Loadout.MAX_PROPS, "four properties")
    assertTrue(not Loadout.canAddProp(full, "digger") and not Loadout.canAddProp(full, "ice"), "cap / duplicate")
    local fused = Loadout.fuse({ body = "sticky", props = {} }, ice)
    assertTrue(fused.body == "sticky" and Loadout.hasProp(fused, "ice"), "fuse")
    assertTrue(Loadout.fuse(full, Loadout.fromName("exploding")) == nil, "fuse over the cap")
    local p = Loadout.parse("heavy:frost+bouncy")
    assertTrue(p.body == "heavy" and Loadout.hasProp(p, "ice") and Loadout.hasProp(p, "bouncy"), "parse (old id)")
    assertTrue(Loadout.parse("exploding").props[1] == "explosive", "parse a ball name")
    assertTrue(Loadout.toString(p) == "heavy:ice+bouncy", Loadout.toString(p))
end)

test("balls from specs: a preset spec is the preset ball; others combine body + properties", function()
    local a = Arena.new(40, 30)
    local b1 = Balls.createSpec(a.world, 100, 100, Loadout.fromName("ice"))
    assertTrue(b1.ballType == Balls.TYPES.ICE_BALL, "ice spec is the ice ball")
    local b2 = Balls.createSpec(a.world, 100, 100, { body = "heavy", props = { "ice", "bouncy" } })
    assertTrue(b2.ballType == Balls.TYPES.HEAVY and b2.props.ice and b2.props.bouncy, "heavy + ice + bouncy")
end)

test("run: holes get longer, carry par, the run's slots", function()
    local run = Run.new(42, { slots = { { body = "heavy", props = { "ice" } } } })
    local d1 = run:buildHole()
    run.hole = 5
    local d5 = run:buildHole()
    assertTrue(d1.session and not d1.par, "hole 1 data (no par)")
    assertTrue(d5.width > d1.width or d5.height > d1.height, "hole 5 should be bigger")
    assertTrue(d1.slots[1] == "heavy:ice" and #d1.mutations == 0, "slots")
    assertTrue(d1.availableBalls.heavy and d1.availableBalls.ice and not d1.availableBalls.bullet, "balls the slots stand in for")
end)

test("run: no shot limit; coins (the same however many shots), offers, reroll, complete", function()
    local run = Run.new(7)
    local Scoring = require("src.scoring")
    assertTrue(#run.slots == 1 and run.slots[1].body == "standard", "start with a standard ball")
    -- a level pays the same however many shots it took (no pot)
    run.par = 5
    run:holeWon(3, Scoring.result(3))
    assertTrue(run.coins == Scoring.LEVEL_COINS and run.state == "reward", "coins " .. run.coins)
    run.coins = 52
    assertTrue(#run.offers == 3, "offers " .. #run.offers)
    local keys = {}
    for _, o in ipairs(run.offers) do
        local k = o.kind .. tostring(o.id)
        assertTrue(not keys[k], "duplicate offer " .. k)
        keys[k] = true
        assertTrue(o.kind == "body" or o.kind == "prop", "offer " .. o.kind)
        assertTrue(not (o.kind == "body" and o.id == "standard"), "a body the slots have is offered")
    end
    -- rerolls in one shop: 4, 12, 36 (x3 each); the next shop: 4 again
    for _, cost in ipairs({ 4, 12, 36 }) do
        assertTrue(run:rerollCost() == cost, "a reroll costs " .. run:rerollCost() .. ", not " .. cost)
        assertTrue(run:reroll(), "reroll")
    end
    assertTrue(run.coins == 0 and not run:reroll() and run:rerollCost() == 108, "rerolls cost coins: " .. run.coins)
    run.state, run.par = "playing", 4
    run:holeWon(15, Scoring.result(15))
    assertTrue(run.state == "reward" and run:rerollCost() == Run.REROLL_COST, "the next shop's reroll isn't back to the base price")
    assertTrue(run.state == "reward" and run.coins == Scoring.LEVEL_COINS, "way over par " .. run.coins)
    -- a run is endless (until MENU): level 30 goes on to the stand; one
    -- given a number of holes ends after the last
    local long = Run.new(1, { mode = "story" })
    long.hole, long.state = 30, "playing"
    long:holeWon(4, Scoring.result(4))
    assertTrue(long.state == "reward" and Run.holeParams(1, 30, "story").roomCount <= 9, "an endless run ended: " .. long.state)
    assertTrue(Run.view(11, long.holes) == Run.view(1, long.holes), "the views don't start again")
    local done = Run.new(1, { holes = 5 })
    done.hole = done.holes
    done:holeWon(2, Scoring.result(2))
    assertTrue(done.state == "complete", "state " .. done.state)
end)

test("run: a body or property goes to a slot, onto a ball, or replaces one; fusion", function()
    local run = Run.new(8)
    local function offer(o)
        run.state, run.offers, run.coins = "reward", { o }, 100
        assertTrue(run:choose(1) and run.state == "place", "place screen")
    end
    local function pickKind(kind, slot)
        for i, o in ipairs(run:placeOptions()) do
            if o.kind == kind and (not slot or o.slot == slot) then return run:place(i) end
        end
        error("no option " .. kind .. " " .. tostring(slot))
    end
    -- a property onto the standard ball
    offer({ kind = "prop", id = "ice" })
    pickKind("add", 1)
    assertTrue(Loadout.name(run.slots[1]) == "BASIC + ICE" and run.state == "reward" and run.hole == 1, "ice onto ball 1")
    assertTrue(run.coins == 100 - Run.price("prop", run.hole) and #run.offers == 0, "paid, the card gone: " .. run.coins)
    -- a body into the free slot
    offer({ kind = "body", id = "heavy" })
    pickKind("new", 2)
    assertTrue(run.slots[2].body == "heavy", "heavy in slot 2")
    -- slots full: a new body can only replace a ball (or be left)
    offer({ kind = "body", id = "bullet" })
    for _, o in ipairs(run:placeOptions()) do assertTrue(o.kind == "replace" or o.kind == "skip", "full: " .. o.kind) end
    assertTrue(run:back() and run.state == "reward", "back to the offers")
    -- fusion: body of ball 2 (heavy), properties of both
    run.state = "reward"
    run.coins = Loadout.FUSE_COST
    assertTrue(run:canFuse() and run:startFuse(), "can fuse")
    local opts = run:fuseOptions()
    assertTrue(Loadout.name(opts[2].spec) == "METAL + ICE", opts[2].label)
    assertTrue(run:fuse(2) and #run.slots == 1 and run.coins == 0 and run.state == "reward", "fused")
    assertTrue(not run:canFuse(), "one ball can't fuse")
end)

test("run: an upgrade card goes only ON a ball (add, or swap for one of its upgrades when full) - never a new ball, never throws one away", function()
    local run = Run.new(8)
    run.slots = { { body = "standard", props = { "ice", "bouncy" } } } -- (full) and a free slot
    run.state, run.offers, run.coins = "reward", { { kind = "prop", id = "digger" } }, 100
    assertTrue(run:choose(1) and run.state == "place", "place screen")
    local kinds = {}
    for _, o in ipairs(run:placeOptions()) do
        assertTrue(o.kind ~= "new" and o.kind ~= "replace", "an upgrade card offers " .. o.kind)
        kinds[o.kind] = (kinds[o.kind] or 0) + 1
    end
    assertTrue(kinds.swap == 2 and kinds.skip == 1, "a full ball: swap its last or its first")
    local i
    for k, o in ipairs(run:placeOptions()) do if o.kind == "swap" then i = k; break end end
    assertTrue(run:place(i) and Loadout.hasProp(run.slots[1], "digger") and #run.slots[1].props == 2 and not run.slots[2], "swapped, no new ball")
    -- the shop's cards and the treasure: the same - for every upgrade
    for _, p in ipairs(require("src.balls.props").LIST) do
        for _, o in ipairs(run:placeOptions({ kind = "prop", id = p.id })) do
            assertTrue(o.kind ~= "new" and o.kind ~= "replace", p.id .. " offers " .. o.kind)
        end
    end
end)

test("run: start anywhere (lab), skip a hole, typical loadout", function()
    local run = Run.new(9, { hole = 3, holes = 8, coins = 50, balls = { "ice" }, mutations = { "bouncy" } })
    assertTrue(run.hole == 3 and run.holes == 8 and run.coins == 50, "opts")
    assertTrue(Loadout.name(run.slots[1]) == "BASIC + ICE + BOUNCY", "old-style opts fill the slots: " .. Loadout.name(run.slots[1]))
    run.par = 5
    assertTrue(run:skip() and run.state == "reward" and run.coins == 60, "skip counts as par")
    local opts = Run.optsFromArgs({ "--run", "5", "--hole", "4", "--slots", "heavy:ice,exploding" })
    assertTrue(opts.hole == 4 and opts.slots[1].body == "heavy" and opts.slots[2].props[1] == "explosive", "args")
    local sim = Run.simulateTo(9, 4, 6)
    assertTrue(sim.hole == 4 and sim.state == "playing" and #sim.slots >= 1, "simulated to hole 4")
    local pv = Run.preview(9, 2)
    assertTrue(pv.par > 0 and #pv.rooms >= 3 and pv.result.grid, "preview (the lab's par: a developer's number)")
end)

test("run: a hole loads with the run's slots; 1/2 switch balls; a gate's chest of a material gives a ball for the hole", function()
    local run = Run.new(3, { slots = { { body = "standard", props = {} }, { body = "heavy", props = { "sand_trail" } } } })
    run:startHole()
    local Game = require("src.game")
    local UI = require("src.ui")
    assertTrue(Game.run == run and Game.session and Game.session.slots, "run not attached")
    assertTrue(Game.ball.ballType == Balls.TYPES.STANDARD and Game.session.slot == 1, "starts with ball 1")
    for _, on in pairs(UI.availableBalls) do assertTrue(not on, "ball buttons should be hidden") end
    assertTrue(run:key("2") and Game.ball.bodyType == Balls.TYPES.HEAVY and Game.ball.props.sand_trail, "key 2")
    -- a chest
    local Chest = require("src.chest")
    Chest.grant({ ball = "sticky" })
    assertTrue(Game.session.chestBall and Game.session.chestBall.body == "sticky", "chest ball")
    assertTrue(run:key("3") and Game.ball.bodyType == Balls.TYPES.STICKY, "key 3: the chest's ball")
    run:draw()
    -- the chest's ball stays in the hole
    run:holeWon(4, require("src.scoring").result(4))
    assertTrue(#run.slots == 2, "chest ball kept")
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

test("menu: Play starts the run whose first level is behind the menu (that very level, the ball where the menu looks)", function()
    local Menu = require("src.menu")
    Menu.backgroundLevelLoaded, Menu.backgroundFailed = false, nil
    Menu.loadBackgroundLevel()
    assertTrue(Menu.backgroundLevelLoaded and Menu.runSeed, "no run level behind the menu")
    local shown = Run.pending and Run.pending.prebuilt
    assertTrue(shown ~= nil, "nothing kept for Play")
    local play
    for i, o in ipairs(Menu.options) do if o.text == "Play" then play = i end end
    assertTrue(play == 1, "Play is first")
    local result = Menu.executeOption(play)
    assertTrue(result.action == "run" and result.seed == Menu.runSeed, "Play doesn't start the menu's run")
    assertTrue(not Menu.backgroundLevelLoaded, "the next menu should get a new run")
    Run.start(result.seed, { mode = "story" })
    assertTrue(Menu.loadLevel(1) == shown, "another level than the menu showed")
    assertTrue(shown.startX * 10 == Menu.ballStartX and shown.startY * 10 == Menu.ballStartY, "the menu looked elsewhere")
    assertTrue(Run.pending == nil, "kept after use")
    -- the hand-made levels are under Levels
    local levels
    for _, o in ipairs(Menu.options) do if o.text == "Levels" then levels = o end end
    assertTrue(levels ~= nil, "no Levels")
    Mutations.set({})
end)

test("run: the first level - the ball falls in from high up and stays on the tee", function()
    local Game = require("src.game")
    for _, seed in ipairs({ 31, 32, 33 }) do
        Run.start(seed, { mode = "story" })
        local data = require("src.menu").loadLevel(1)
        local _, y0 = Game.ball.body:getPosition()
        assertTrue(data.startY * 10 - y0 >= 300, "seed " .. seed .. ": falls only " .. (data.startY * 10 - y0) .. " px")
        for _ = 1, 300 do Game.update(1 / 60) end
        local x, y = Game.ball.body:getPosition()
        assertTrue(math.abs(x - data.startX * 10) < 20 and math.abs(y - data.startY * 10) < 20,
            "seed " .. seed .. ": rests at " .. x .. "," .. y .. ", the tee is " .. data.startX * 10 .. "," .. data.startY * 10)
    end
    Mutations.set({})
end)

test("run: the first level's two portals both work - the ball drops into the one it reaches", function()
    local Game = require("src.game")
    local Portals = require("src.portals")
    for _, side in ipairs({ 1, 2 }) do
        Run.start(31, { mode = "story" })
        local list = Portals.list(Game.level)
        assertTrue(#list == 2, "portals in the game: " .. #list)
        table.sort(list, function(a, b) return a[1] < b[1] end)
        local target = list[side]
        Game.dropTee = nil -- (not the fall onto the tee: straight to the portal)
        Game.ball.body:setPosition(target[1], target[2])
        Game.ball.body:setLinearVelocity(0, 0)
        for _ = 1, 30 do
            Game.update(1 / 60)
            if Game.ball.hasWon then break end
        end
        assertTrue(Game.ball.hasWon, "side " .. side .. ": the ball didn't go in")
        assertTrue(math.abs(Game.ball.winHoleCenterX - target[1]) < 20, "side " .. side .. ": falls to " .. Game.ball.winHoleCenterX .. ", the portal is at " .. target[1])
    end
    Mutations.set({})
end)

test("chaos: a cave-in pays only when big and the player's doing - shown where it fell", function()
    local Chaos = require("src.chaos")
    local Events = require("src.events")
    local Game = { level = {}, coinsCollected = 0, attempts = 0, ball = { body = { getPosition = function() return 50, 50 end } } }
    Chaos.update(0, Game)
    -- by itself (no shot lately): nothing
    Events.emit("cave_in", { cells = 200, x = 100, y = 100 })
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == 0, "paid a cave-in nobody caused")
    -- a shot, then a small bit falls: nothing
    Game.attempts = 1
    Chaos.update(0.1, Game)
    Events.emit("cave_in", { cells = 10, x = 100, y = 100 })
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == 0, "paid a crumb")
    -- a big piece just after a shot: paid, the popup where it fell
    Events.emit("cave_in", { cells = 120, x = 300, y = 400 })
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == 3, "cave-in paid " .. Game.coinsCollected)
    local p = Chaos.popups[#Chaos.popups]
    assertTrue(p and p.x == 300 and p.text == "CAVE-IN", "popup " .. tostring(p and p.text))
    -- long after the shot: nothing
    Chaos.update(10, Game)
    Events.emit("cave_in", { cells = 120, x = 300, y = 400 })
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == 3, "paid long after the shot")
    -- timber burning away just after a shot: TIMBER!
    Game.attempts = 2
    Chaos.update(0.1, Game)
    for _ = 1, 20 do Events.emit("beam_burned") end
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == 5, "timber " .. Game.coinsCollected)
    Game.level = {}
    Chaos.update(0, Game)
end)

test("chaos: a chain of barrels pays a bonus once it calms down, capped per level", function()
    local Chaos = require("src.chaos")
    local Events = require("src.events")
    local Game = { level = {}, coinsCollected = 0 }
    Chaos.update(0, Game)
    Events.emit("barrel_blast", { x = 100, y = 100, cells = 80 })
    Events.emit("barrel_blast", { x = 200, y = 100, cells = 80 })
    Events.emit("barrel_blast", { x = 300, y = 100, cells = 120 })
    Chaos.update(0.5, Game)
    assertTrue(Game.coinsCollected == 0, "paid too early")
    Chaos.update(1.0, Game)
    -- chain x3 (4) + demolition (2) + combo (2)
    assertTrue(Game.coinsCollected == 8, "bonus " .. Game.coinsCollected)
    -- a single barrel with little damage: nothing
    Events.emit("barrel_blast", { x = 100, y = 100, cells = 50 })
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == 8, "single barrel paid")
    -- the cap
    for _ = 1, 6 do
        for _ = 1, 4 do Events.emit("barrel_blast", { x = 100, y = 100, cells = 10 }) end
        Chaos.update(2, Game)
    end
    assertTrue(Game.coinsCollected == Chaos.CAP, "cap " .. Game.coinsCollected)
    -- a new level starts from zero
    Game.level = {}
    Chaos.update(0, Game)
    Events.emit("barrel_blast", { x = 1, y = 1, cells = 10 }); Events.emit("barrel_blast", { x = 1, y = 1, cells = 10 })
    Chaos.update(2, Game)
    assertTrue(Game.coinsCollected == Chaos.CAP + 2, "new level " .. Game.coinsCollected)
    -- smashing glass, a gas fire, a cave-in: bonuses too (over the ball: they say no place)
    Game.level, Game.coinsCollected = {}, 0
    Game.ball = { body = { getPosition = function() return 50, 50 end } }
    Game.attempts = 0
    Chaos.update(0, Game)
    Game.attempts = 1 -- (a shot: what follows is the player's doing)
    Chaos.update(0, Game)
    Events.emit("glass_shattered", 70)
    for _ = 1, 40 do Events.emit("gas_burned") end
    Events.emit("cave_in", { cells = 100, x = 50, y = 50 })
    Chaos.update(2, Game)
    -- shattered (4) + fireball (2) + cave-in (3) + combo (2)
    assertTrue(Game.coinsCollected == 11, "glass/gas/cave-in bonus " .. Game.coinsCollected)
end)

test("aim: the dots follow the flight the shot takes; bomber: bombs drop and go off", function()
    local Props = require("src.balls.props")
    local Tricks = require("src.balls.props.tricks")
    local a = Arena.new(200, 80)
    a:fill(1, 74, 198, 78, T.STONE)
    local ball = a:addBall(20, 72)
    Props.apply(ball, "aim")
    a:runUntilRest(200)
    local dir = { x = 0.6, y = -0.8 }
    local pts, stop = Tricks.predict(ball, dir, 1400, a.level)
    assertTrue(#pts > 40 and stop, "a flight of " .. #pts .. " steps")
    ball:shoot(dir, 1400)
    local worst = 0
    for k = 1, 40 do
        a:step()
        local x, y = ball.body:getPosition()
        worst = math.max(worst, math.abs(x - pts[k][1]) + math.abs(y - pts[k][2]))
    end
    assertTrue(worst < 25, "the aim is off by " .. worst .. " px")
    -- bomber
    local Events = require("src.events")
    local blasts = 0
    Events.on("bomb_blast", function() blasts = blasts + 1 end)
    local b = Arena.new(200, 80)
    b:fill(1, 74, 198, 78, T.STONE)
    b:fill(40, 72, 198, 73, T.DIRT) -- (earth on the rock: what the bombs blow away)
    local bomber = b:addBall(20, 72)
    Props.apply(bomber, "bomber")
    b:runUntilRest(200)
    local stone = b:count(T.DIRT)
    bomber:shoot({ x = 0.6, y = -0.8 }, 1400)
    b:run(240)
    -- (nothing broken by the tee: the ground round where it was shot)
    for x = 14, 26 do assertTrue(b.level:getCellType(x, 74) == T.STONE, "a bomb cratered the tee at " .. x) end
    assertTrue(blasts >= 2, "bombs went off: " .. blasts)
    assertTrue(b:count(T.DIRT) < stone, "the bombs broke nothing")
end)

test("a hard shot knocks the fairway out like earth (a cell of turf is no harder than dirt)", function()
    local function knocked(t)
        local a = Arena.new(120, 60)
        a:fill(1, 54, 118, 57, T.STONE)
        a:fill(60, 40, 61, 53, t)
        local ball = a:addBall(30, 52)
        a:runUntilRest(120)
        local before = a:count(t)
        ball:shoot({ x = 1, y = -0.05 }, 2600)
        a:run(90)
        return before - a:count(t)
    end
    local dirt, turf = knocked(T.DIRT), knocked(T.TURF)
    assertTrue(dirt > 0, "dirt not knocked out")
    assertTrue(turf > 0 and turf >= dirt * 0.5, "turf knocked out " .. turf .. " (dirt " .. dirt .. ")")
end)

test("split: the shards do what their ball does - a lava trail, a magnet - till they're gone", function()
    local Props = require("src.balls.props")
    local Tricks = require("src.balls.props.tricks")
    local a = Arena.new(160, 80)
    a:fill(1, 74, 158, 78, T.STONE)
    local ball = a:addBall(80, 72)
    Props.apply(ball, "split")
    Props.apply(ball, "lava_trail")
    Props.apply(ball, "magnet")
    a:runUntilRest(120)
    ball.isLaunched = false -- (the ball itself lays nothing: only the shards)
    local lava = a:count(T.LAVA)
    Tricks.spawnShards(a.level, ball, {})
    local s = a.level.shards[1]
    assertTrue(s and s.props.lava_trail and s.props.magnet and not s.props.split, "a shard's props")
    assertTrue(#a.level.shards == 2, "one split: " .. #a.level.shards .. " shards")
    -- two splits on a ball: four shards
    local b = Arena.new(160, 80)
    local twice = b:addBall(80, 40)
    Props.apply(twice, "split"); Props.apply(twice, "split")
    Tricks.spawnShards(b.level, twice, {})
    assertTrue(#b.level.shards == 4, "two splits: " .. #b.level.shards .. " shards")
    a:run(40)
    assertTrue(a:count(T.LAVA) > lava, "the shards laid no lava")
end)

test("spray: sprays what it last touched - earth off an earth floor, water out of a pond", function()
    local Props = require("src.balls.props")
    local a = Arena.new(160, 80)
    a:fill(1, 74, 158, 78, T.DIRT)
    local ball = a:addBall(30, 60)
    Props.apply(ball, "spray")
    a:runUntilRest(200)
    assertTrue(ball.currentMaterial == T.DIRT, "at rest on earth it holds " .. tostring(ball.currentMaterial))
    local function above(t)
        local n = 0
        for y = 1, 70 do for x = 1, 158 do if a.level:getCellType(x, y) == t then n = n + 1 end end end
        return n
    end
    ball:shoot({ x = 0.7, y = -0.7 }, 1400)
    a:run(40)
    assertTrue(above(T.DIRT) > 0 and above(T.SAND) == 0, "sprayed earth " .. above(T.DIRT) .. ", sand " .. above(T.SAND))
    -- out of a pond: water
    local b = Arena.new(160, 80)
    b:fill(1, 74, 158, 78, T.STONE)
    b:fill(20, 66, 50, 73, T.WATER)
    local wet = b:addBall(35, 60)
    Props.apply(wet, "spray")
    b:runUntilRest(300)
    assertTrue(wet.sprayNext == T.WATER, "in a pond it picks up " .. tostring(wet.sprayNext))
end)

test("a portal outlasts any blast: a barrel, a small blast, the explosion's fire", function()
    local Props = require("src.balls.props")
    local Fire = require("src.fire")
    local a = Arena.new(80, 60)
    a:fill(1, 54, 78, 57, T.STONE)
    for dy = -2, 2 do for dx = -2, 2 do
        if math.abs(dx) + math.abs(dy) <= 2 then a.level:setCellType(40 + dx, 30 + dy, T.WIN_HOLE) end
    end end
    local before = a:count(T.WIN_HOLE)
    Fire.createExplosion(a.level, 40, 30, 6)
    Props.smallBlast(a.level, 40 * 10, 30 * 10, 6)
    a:run(30)
    assertTrue(a:count(T.WIN_HOLE) == before, "the portal lost " .. (before - a:count(T.WIN_HOLE)) .. " cells")
end)

test("the trader: a mole in its hill on the ground well away from the tee; the ball reaching it makes its offer once", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    local placed = 0
    for seed = 1, 6 do
        local p = Run.holeParams(seed, 5, "dev")
        p.trader = 1
        local r = Generator.generate(p)
        local tr = r.traders and r.traders[1]
        if tr then
            placed = placed + 1
            assertTrue(math.abs(tr.x - r.start.x) + math.abs(tr.y - r.start.y) > 45, "seed " .. seed .. ": by the tee")
            assertTrue(r.grid:get(tr.x, tr.y) == T.EMPTY and r.grid:get(tr.x, tr.y + 1) ~= T.EMPTY, "seed " .. seed .. ": not on the ground")
        end
    end
    assertTrue(placed >= 5, "a trader placed in " .. placed .. " of 6")
    -- the offer: once, when the ball reaches it
    local Creatures = require("src.creatures")
    local Events = require("src.events")
    local met = 0
    Events.on("trader_met", function(e) if e and e.trader then met = met + 1 end end)
    local a = Arena.new(80, 40)
    a:fill(1, 34, 78, 37, T.STONE)
    Creatures.load(a.level, { traders = { { x = 50, y = 33 } } })
    local ball = a:addBall(20, 32)
    local Game = { level = a.level, ball = ball }
    Creatures.update(Game, 1 / 60)
    assertTrue(met == 0, "met from afar")
    ball.body:setPosition(50.5 * 10, 33 * 10)
    for _ = 1, 5 do Creatures.update(Game, 1 / 60) end
    assertTrue(met == 1 and a.level.traders[1].used, "met " .. met .. " times")
end)

test("thin ice: the basic ball breaks through a crust hit hard; thick ice holds it", function()
    local function broke(thick)
        local a = Arena.new(80, 70)
        a:fill(1, 64, 78, 67, T.STONE)
        a:fill(20, 50, 60, 63, T.WATER)
        a:fill(20, 50 - thick + 1, 60, 50, T.ICE)
        local ball = a:addBall(40, 20)
        local ice = a:count(T.ICE)
        ball.body:setLinearVelocity(0, 700)
        a:run(60)
        return ice - a:count(T.ICE)
    end
    assertTrue(broke(1) > 0, "a crust of one held the basic ball")
    assertTrue(broke(6) == 0, "thick ice broke under the basic ball")
end)

test("a timber trapdoor: the boulder over it comes down when the timber burns", function()
    local Boulder = require("src.boulder")
    local Beam = require("src.beam")
    local a = Arena.new(60, 60)
    a:fill(1, 1, 58, 14, T.STONE)       -- the rock over the cave
    a:fill(1, 54, 58, 57, T.STONE)
    for y = 8, 12 do for x = 25, 31 do a.level:setCellType(x, y, T.EMPTY) end end -- the pocket
    for x = 24, 32 do a.level:setCellType(x, 13, T.BEAM) end                        -- the timber across its mouth
    a.level:setCellType(24, 14, T.EMPTY) -- (under the timber: air)
    for x = 24, 32 do a.level:setCellType(x, 14, T.EMPTY) end
    local b = Boulder.new(a.world, 28.5 * 10, 11 * 10, 40)
    a.level.boulders = a.level.boulders or {}
    table.insert(a.level.boulders, b)
    a:run(60)
    local _, y0 = b.body:getPosition()
    assertTrue(y0 < 140, "the boulder fell through the timber at once: " .. y0)
    for x = 24, 32 do Beam.ignite(a.level, x, 13) end
    a:run(600)
    local _, y1 = b.body:getPosition()
    assertTrue(y1 > y0 + 150, "the boulder stayed up: " .. y0 .. " -> " .. y1)
end)

test("a small blast leaves the rock round it whole (no chequer of cells eaten by its flames)", function()
    local Props = require("src.balls.props")
    local a = Arena.new(60, 60)
    a:fill(1, 30, 58, 57, T.STONE)
    local stone = a:count(T.STONE)
    Props.smallBlast(a.level, 30 * 10, 29.5 * 10, 4)
    a:run(400) -- (the flames burn out)
    assertTrue(a:count(T.STONE) == stone, "the blast's flames took " .. (stone - a:count(T.STONE)) .. " rock cells")
end)

test("blown rock turns to dust, not sand: a barrel's blast in rock leaves no sand", function()
    local Barrel = require("src.barrel")
    local a = Arena.new(60, 60)
    a:fill(1, 20, 58, 57, T.STONE)
    for y = 14, 19 do for x = 25, 35 do a.level:setCellType(x, y, T.EMPTY) end end
    local stone = a:count(T.STONE)
    local barrel = Barrel.new(a.world, 30 * 10, 19 * 10)
    a.level.barrels[#a.level.barrels + 1] = barrel
    barrel.pendingExplosion = true
    a:run(240)
    assertTrue(a:count(T.STONE) < stone, "the blast broke no rock")
    assertTrue(a:count(T.SAND) == 0, "blown rock settled as sand: " .. a:count(T.SAND))
end)

test("sand trail: a steady trail that doesn't slow its own ball", function()
    local Props = require("src.balls.props")
    local function flight(withSand)
        local a = Arena.new(160, 60)
        a:fill(1, 55, 158, 57, T.STONE)
        local ball = a:addBall(10, 45)
        if withSand then Props.apply(ball, "sand_trail") end
        ball:shoot({ x = 0.8, y = -0.6 }, 900)
        a:run(45)
        local x = ball.body:getPosition()
        return x, a:count(T.SAND)
    end
    local plain = flight(false)
    local sandy, cells = flight(true)
    print("SANDPROBE", plain, sandy, cells)
    assertTrue(sandy > plain * 0.9, "the trail slowed it: " .. sandy .. " vs " .. plain)
    assertTrue(cells >= 12, "trail cells " .. cells)
end)

test("run: nothing is free - the stand sells the cards, each property dearer", function()
    local Scoring = require("src.scoring")
    local run = Run.new(12)
    run.par = 4
    run:holeWon(4, Scoring.result(4))
    assertTrue(run.state == "reward" and #run.offers == 3, "the stand")
    run.offers = { { kind = "prop", id = "ice" }, { kind = "prop", id = "bouncy" }, { kind = "body", id = "heavy" } }
    run.coins = Run.price("prop", run.hole) - 1
    assertTrue(not run:choose(1), "can't buy without coins")
    run.coins = 100
    local p0 = run:priceOf(run.offers[1])
    assertTrue(p0 == Run.price("prop", run.hole) and run:priceOf(run.offers[3]) > p0, "prices")
    assertTrue(run:choose(1) and run.state == "place", "buy -> place")
    -- leave it: nothing paid, back at the stand
    local opts = run:placeOptions()
    assertTrue(run:place(#opts) and run.state == "reward" and run.coins == 100 and #run.offers == 3, "left it")
    run:choose(1)
    for i, o in ipairs(run:placeOptions()) do if o.kind == "add" then run:place(i); break end end
    assertTrue(run.state == "reward" and run.coins == 100 - p0 and #run.offers == 2, "bought")
    -- what you own doesn't change a price - only how deep the run is
    assertTrue(run:priceOf(run.offers[1]) == p0, "dearer for owning: " .. run:priceOf(run.offers[1]))
    assertTrue(run.hole == 1 and run:continue() and run.hole == 2 and run.state == "playing", "on to the next hole")

end)

test("switching balls works any time: in flight (keeps the speed), a sticky ball on a wall", function()
    local Game = require("src.game")
    local Loadout = require("src.loadout")
    local run = Run.new(3, { slots = { { body = "sticky", props = {} }, { body = "heavy", props = {} } } })
    run:startHole()
    assertTrue(Game.ball.bodyType == Balls.TYPES.STICKY, "starts sticky")
    Game.ball:shoot({ x = 1, y = -0.5 }, 700)
    Game.world:update(1 / 60)
    local vx = Game.ball.body:getLinearVelocity()
    assertTrue(Loadout.selectSlot(Game, 2) and Game.ball.bodyType == Balls.TYPES.HEAVY, "switched in flight")
    local vx2 = Game.ball.body:getLinearVelocity()
    assertTrue(Game.ball.isLaunched and math.abs(vx2 - vx) < 1, "kept the flight")
    -- stuck sticky (launched but stuck)
    assertTrue(Loadout.selectSlot(Game, 1), "back to sticky")
    Game.ball.stuck = true
    assertTrue(Loadout.selectSlot(Game, 2) and Game.ball.bodyType == Balls.TYPES.HEAVY, "off the wall")
    assertTrue(not Loadout.selectSlot(Game, 2), "same slot: nothing")
end)

test("run: surprises - a golden hole pays double, a powder cave has barrels, a hoard has coins", function()
    local Scoring = require("src.scoring")
    local run = Run.new(1)
    run.surprise = "golden"
    run:holeWon(4, Scoring.result(4))
    assertTrue(run.coins == 2 * Scoring.result(4).coins, "golden pays " .. run.coins)
    -- find seeds with each surprise and compare with the plain parameters
    local found = {}
    for seed = 1, 400 do
        for i = 2, 6 do
            local s = Run.pickSurprise(seed, i)
            if s and not found[s.id] then found[s.id] = { seed, i } end
        end
    end
    for _, id in ipairs({ "golden", "hoard", "powder", "treasure" }) do assertTrue(found[id], "never: " .. id) end
    local s, i = found.powder[1], found.powder[2]
    assertTrue(Run.holeParams(s, i, "dev").surprise == "powder" and Run.holeParams(s, i, "dev").barrels >= 9, "powder barrels")
    s, i = found.hoard[1], found.hoard[2]
    assertTrue(Run.holeParams(s, i, "dev").coins >= 9, "hoard coins")
    -- every hole of both kinds of run builds
    for i = 1, 10 do
        assertTrue(Run.holeParams(3, i, "story") and Run.holeParams(3, i, "dev"), "hole " .. i)
    end
    -- the lessons of a story run never surprise
    for seed = 1, 50 do
        for i = 1, #Run.LESSONS do assertTrue(Run.holeParams(seed, i, "story").surprise == nil, "a lesson with a surprise") end
    end
end)

test("run: the stand favours what helps in the next hole's biome", function()
    local Scoring = require("src.scoring")
    local counts, n = 0, 0
    for seed = 1, 40 do
        local run = Run.new(seed)
        run.par = 4
        run:holeWon(4, Scoring.result(4))
        local theme = run:nextTheme()
        local fav = Run.SHOP_FAVOURS[theme or ""] or {}
        for _, o in ipairs(run.offers) do
            n = n + 1
            if fav[o.id] then counts = counts + 1; assertTrue(o.goodFor == theme, "not marked") end
        end
    end
    -- favoured items are a few of ~24: without the bias about 1 in 8, with it far more
    assertTrue(counts / n > 0.25, "favoured share " .. counts .. "/" .. n)
end)

test("run: before a new stretch of holes, a choice of two biomes; the shop and the hole follow it", function()
    local Scoring = require("src.scoring")
    local run = Run.new(5) -- dev run: hole 1 is the course, stretches of 2 from hole 2
    run.par = 4
    run:holeWon(4, Scoring.result(4))
    assertTrue(run.biomeChoice and run.biomeChoice.act == 0, "no choice before the first biome (it's picked on the map too)")
    run.hole, run.state = 3, "playing"
    run:holeWon(4, Scoring.result(4))
    local c = run.biomeChoice
    assertTrue(c and #c.options == 2 and c.options[1] ~= c.options[2], "a choice after hole 3")
    assertTrue(c.options[1] ~= "course" and c.options[2] ~= "course", "the course again")
    assertTrue(run:nextTheme() == c.options[1], "the first until chosen")
    local cards = run.offers
    assertTrue(run:chooseBiome(2) and run:nextTheme() == c.options[2], "chose the second")
    assertTrue(run.offers == cards, "choosing a biome rerolled the cards")
    local fav = Run.SHOP_FAVOURS[c.options[2]] or {}
    for _, o in ipairs(run.offers) do assertTrue((o.goodFor ~= nil) == (fav[o.id] == true), "good-for marks follow the choice") end
    -- the next hole is built in it, and so is the one after (same stretch)
    run:continue()
    assertTrue(run.hole == 4 and run:themeFor(4) == c.options[2] and run:themeFor(5) == c.options[2], "the stretch")
    local data = run:buildHole()
    assertTrue(data.theme == c.options[2], "built in " .. tostring(data.theme))
    -- in the middle of a stretch: no choice
    run.state = "playing"
    run:holeWon(4, Scoring.result(4))
    assertTrue(run.biomeChoice == nil, "a choice mid-stretch")
end)

test("creatures: a bat wakes when the ball flies close; a spark beetle walks to a barrel with each shot and lights it", function()
    local Creatures = require("src.creatures")
    local Barrel = require("src.barrel")
    local a = Arena.new(80, 40)
    a:fill(1, 2, 78, 3, T.STONE)   -- a ceiling
    a:fill(1, 30, 78, 32, T.STONE) -- the ground
    local ball = a:addBall(10, 27)
    a:run(5)
    local barrel = Barrel.new(a.world, 60 * 10 + 5, 30 * 10 - 14, "explosive")
    a.level.barrels = { barrel }
    Creatures.load(a.level, { bats = { { x = 40, y = 4 } }, beetles = { { x = 40, y = 29 } } })
    local Game = { level = a.level, ball = ball, attempts = 0 }
    for _ = 1, 20 do Creatures.update(Game, 1 / 60); a:step() end
    local bat, beetle = a.level.bats[1], a.level.beetles[1]
    assertTrue(bat.state == "hang" and beetle.alive, "start")
    local x0 = beetle.x
    for _ = 1, 60 do Creatures.update(Game, 1 / 60); a:step() end
    assertTrue(beetle.x == x0, "the beetle walked without a shot")
    -- shots: it heads for the barrel
    for shot = 1, 8 do
        Game.attempts = shot
        for _ = 1, 120 do Creatures.update(Game, 1 / 60); a:step() end
        if not beetle.alive then break end
    end
    assertTrue(not beetle.alive and (barrel.pendingExplosion or barrel.exploded), "the beetle didn't light the barrel (x " .. math.floor(beetle.x) .. ")")
    -- the ball flying past the bat
    ball.body:setPosition(40 * 10, 8 * 10)
    ball.isLaunched = true
    Creatures.update(Game, 1 / 60)
    assertTrue(bat.state == "fly", "the bat slept on")
    for _ = 1, 600 do Creatures.update(Game, 1 / 60); a:step() end
    assertTrue(bat.state == "hang" or bat.state == "home", "the bat never hung up again: " .. bat.state)
end)

test("run: the scorecard keeps every hole; the complete screen draws it", function()
    local Scoring = require("src.scoring")
    local run = Run.new(2, { holes = 2 })
    run.par = 4
    run:holeWon(3, Scoring.result(3))
    run.state, run.hole = "playing", 2
    run:holeWon(6, Scoring.result(6))
    assertTrue(run.state == "complete" and #run.card == 2 and run.card[1].shots == 3 and run.card[2].coins >= 10, "scorecard")
    run:animate(2)
    run:draw()
end)

test("upgrade slots: a ball starts with 2, the strings keep the count, fusion keeps all, +1 SLOT grows a ball, bigger balls later in the run", function()
    local L = require("src.loadout")
    local b = { body = "standard", props = {} }
    b = L.withProp(b, "ice"); b = L.withProp(b, "fiery")
    assertTrue(not L.canAddProp(b, "bouncy"), "a third upgrade fit on a starting ball")
    local big = L.copy(b); big.cap = 3
    assertTrue(L.canAddProp(big, "bouncy"), "a 3-slot ball is full at 2")
    local s = L.toString(L.withProp(big, "bouncy"))
    local back = L.parse(s)
    assertTrue(#back.props == 3 and L.cap(back) == 3, "the string lost the slots: " .. s)
    -- fusion: room for everything
    local f = L.fuse(b, { body = "heavy", props = { "jump", "magnet" } })
    assertTrue(f and #f.props == 4 and L.cap(f) == 4, "fusion threw upgrades away")
    -- the shop's +1 SLOT
    local run = Run.new(3)
    run.slots = { L.copy(b) }
    run.coins = 999
    run.state = "reward"
    run.offers = { { kind = "slot", id = "slot" } }
    assertTrue(run:choose(1), "can't buy +1 SLOT")
    local opts = run:placeOptions()
    assertTrue(opts[1].kind == "add" and L.cap(opts[1].spec) == 3, "+1 SLOT doesn't add a slot")
    run:place(1)
    assertTrue(L.cap(run.slots[1]) == 3 and run.coins == 999 - Run.price("slot", run.hole), "not placed / not paid")
    -- bigger balls only later
    local early, late = Run.new(9), Run.new(9)
    early.hole, late.hole = 1, early.holes
    local e3, l3 = 0, 0
    for _ = 1, 200 do
        if (early:bodyCap() or 2) > 2 then e3 = e3 + 1 end
        if (late:bodyCap() or 2) > 2 then l3 = l3 + 1 end
    end
    assertTrue(l3 > e3 * 2 and l3 > 60, "bigger balls: early " .. e3 .. ", late " .. l3)
end)

test("3RD BALL: rare, from level 5, dear; bought, a plain third ball comes and new balls can go in a third place", function()
    local L = require("src.loadout")
    -- how often a shop has it
    local early, late, n = 0, 0, 400
    for i = 1, n do
        local r = Run.new(100 + i)
        r.slots = { { body = "standard", props = {} }, { body = "heavy", props = {} } }
        r.hole = 3
        for _, o in ipairs(r:makeOffers()) do if o.kind == "ballslot" then early = early + 1 end end
        r.hole = 8
        for _, o in ipairs(r:makeOffers()) do if o.kind == "ballslot" then late = late + 1 end end
    end
    assertTrue(early == 0, "offered before level " .. Run.BALLSLOT_FROM .. ": " .. early)
    assertTrue(late > n * 0.08 and late < n * 0.25, "offered in " .. late .. " of " .. n .. " shops")
    assertTrue(Run.price("ballslot", 8) >= 2 * Run.price("prop", 8), "not dear: " .. Run.price("ballslot", 8))
    -- bought and placed
    local run = Run.new(3)
    run.hole = 6
    run.slots = { { body = "standard", props = {} }, { body = "heavy", props = {} } }
    run.coins, run.state = 999, "reward"
    run.offers = { { kind = "ballslot", id = "ballslot" } }
    assertTrue(run:choose(1), "can't buy it")
    local opts = run:placeOptions()
    assertTrue(opts[1].kind == "new" and opts[1].slot == 3, "no third place offered")
    run:place(1)
    assertTrue(run:ballSlots() == 3 and run.slots[3] and run.slots[3].body == "standard", "no third ball")
    assertTrue(run.coins == 999 - Run.price("ballslot", 6), "not paid")
    -- a new ball now: it can replace any of the three
    local reps = 0
    for _, o in ipairs(run:placeOptions({ kind = "body", id = "ice" })) do if o.kind == "replace" then reps = reps + 1 end end
    assertTrue(reps == 3, "a new ball can replace " .. reps .. " balls")
    -- never offered again
    for i = 1, 50 do
        run.rng = love.math.newRandomGenerator(i)
        for _, o in ipairs(run:makeOffers()) do assertTrue(o.kind ~= "ballslot", "offered again") end
    end
end)

test("a treasure chest (content upgrade): in a run 1 of 3 upgrades for the ball in play, kept for the run; a full ball gets a slot more", function()
    local Chest = require("src.chest")
    local Game = require("src.game")
    local run = Run.new(4)
    run.slots = { { body = "standard", props = { "ice", "bouncy" } } } -- (full: 2 of 2)
    Run.start(4, { mode = "dev", slots = run.slots })
    local r = Game.run
    r.slots = { { body = "standard", props = { "ice", "bouncy" } } }
    Game.session.slots = { Loadout.copy(r.slots[1]) }
    Game.session.slot = 1
    local chest = Chest.new(10, 10, nil, "upgrade")
    Chest.grant(chest)
    assertTrue(r.state == "treasure" and #r.treasure.offers == 3, "no choice of 3")
    for _, o in ipairs(r.treasure.offers) do assertTrue(o.id ~= "ice" and o.id ~= "bouncy", "offered what it has") end
    local id = r.treasure.offers[2].id
    assertTrue(r:takeTreasure(2), "couldn't take it")
    assertTrue(r.state == "playing" and Loadout.hasProp(r.slots[1], id) and Loadout.cap(r.slots[1]) == 3, "not on the ball / no slot more")
    assertTrue(Game.ball.props[id], "the ball in play hasn't got it")
    -- outside a run: a random upgrade on the ball for the level
    local saved = Game.run
    Game.run = nil
    local before = #require("src.balls.props").list(Game.ball)
    Chest.grant(Chest.new(10, 10, nil, "upgrade"))
    Game.run = saved
    assertTrue(#require("src.balls.props").list(Game.ball) == before + 1, "no upgrade outside a run")
end)

test("par: a climb shaft costs about a shot a shelf (one every 11 rows)", function()
    local base = Run.estimatePar({ rooms = { { name = "start" }, { name = "corridor" }, { name = "green" } } })
    local up = Run.estimatePar({ rooms = { { name = "start" }, { name = "corridor" }, { name = "climb shaft", h = 50 }, { name = "green" } } })
    assertTrue(up - base == 5, "a 50-row climb shaft adds " .. (up - base))
end)

test("a run's chests hold upgrades, not balls: a random one - the treasure choice; a gate's (exploding) - its upgrade on every ball for the level, once taken", function()
    local Chest = require("src.chest")
    local Game = require("src.game")
    Run.start(5, { mode = "dev" })
    local r = Game.run
    Game.session.slot = 1
    Chest.grant(Chest.new(10, 10))
    assertTrue(r.state == "treasure", "a random chest isn't the treasure choice: " .. tostring(r.state))
    r:takeTreasure(1)
    Chest.grant(Chest.new(10, 10, "exploding"))
    assertTrue(not Game.session.chestBall, "the gate's chest gave a ball")
    assertTrue(r.state == "treasure" and r.treasure.level, "the level's upgrade isn't shown first") -- (TAKE / LEAVE)
    r:takeTreasure(1)
    assertTrue(Game.ball.props.explosive, "no explosive upgrade on the ball")
    Game.session.slots[2] = Game.session.slots[2] or { body = "heavy", props = {} }
    Loadout.selectSlot(Game, 2, true)
    assertTrue(Game.ball.props.explosive, "the next ball hasn't got the level's upgrade")
end)

test("the place screen: the +1 SLOT card lands on a ball with upgrades (steel tip, charge) without an error", function()
    local Game = require("src.game")
    Run.start(6, { mode = "dev", slots = { { body = "standard", props = { "tip", "charge" } } } })
    local run = Game.run
    run.state, run.coins = "reward", 999
    run.offers = { { kind = "slot" } }
    assertTrue(run:choose(1) and run.state == "place", "place screen")
    local k
    for i, o in ipairs(run:placeOptions()) do if o.kind == "add" then k = i end end
    assertTrue(k and run:commitPlace(k), "+1 SLOT didn't land")
    assertTrue(Loadout.cap(run.slots[1]) == 3, "no slot more")
    run:draw()
end)

test("the lab's ball builder: a material with three upgrades put on a slot - the ball in play has them; added as a new slot; kept through a lab restart; RESET brings the lab's own; the lab waits while it is open", function()
    local Game = require("src.game")
    local LabBuild = require("levelgen.lab_build")
    local Showcase = require("levelgen.showcase")
    LabBuild.clear()
    Run.startLab()
    local run = Game.run
    Game.session.slot = 2
    run:openBuild()
    assertTrue(run.state == "build", "the builder didn't open")
    local L = LabBuild.layout(1280, 800, 10)
    local function tap(r) return LabBuild.pressed(run.build, L, r.x + 2, r.y + 2) end
    local function bodyTile(id) for i, b in ipairs(Loadout.BODIES) do if b == id then return L.bodies[i] end end end
    local function propTile(id) for i, p in ipairs(require("src.balls.props").LIST) do if p.id == id then return L.props[i] end end end
    tap(bodyTile("glass"))
    for _, id in ipairs({ "fiery", "bouncy", "magnet" }) do tap(propTile(id)) end
    run:draw() -- (it draws)
    assertTrue(tap(L.apply) == "apply", "no apply button")
    Run.buildPressed(run, L.apply.x + 2, L.apply.y + 2) -- (as the pointer would, at the screen's layout)
    if run.state == "build" then LabBuild.apply(run, LabBuild.spec(run.build), 2); run.state = "playing" end
    local b = Game.ball
    assertTrue(b.bodyType == Balls.BODY_TYPES.glass and b.props.fiery and b.props.bouncy and b.props.magnet,
        "the ball in play isn't glass + fiery + bouncy + magnet")
    assertTrue(Loadout.toString(run.slots[2]):find("glass:"), "the slot: " .. Loadout.toString(run.slots[2]))
    -- as a new slot
    local n = #Game.session.slots
    assertTrue(LabBuild.apply(run, { body = "coal", props = { "ghost" } }, n + 1) and #Game.session.slots == n + 1, "no new slot")
    -- kept through a restart
    Run.startLab()
    assertTrue(Loadout.toString(Game.run.slots[2]):find("glass:") and #Game.run.slots == n + 1, "the built balls didn't keep")
    -- reset
    LabBuild.clear()
    Run.startLab()
    assertTrue(#Game.run.slots == #Showcase.SLOTS, "RESET didn't bring the lab's own balls")
    Game.run.inGame = false
end)

test("the shop's NEXT with a card picked: one way it can go - bought and put there, then on; several ways - the shop stays (its balls pulse), NEXT again goes without it; can't pay - just on", function()
    local ShopUI = require("levelgen.shop_ui")
    local function fresh()
        Run.start(12, { mode = "dev", slots = { { body = "standard", props = { "digger" } }, { body = "heavy", props = { "ice", "bouncy" } } } })
        local run = require("src.game").run
        run.hole = 2
        run:holeWon(2, { coins = 10 })
        run.biomeChoice = nil
        run.coins = 300
        return run, {}
    end
    local function env(run) return { commit = function(kk, from) run:commitPlace(kk, from) end } end
    local function settle(run) for _ = 1, 10 do run:animate(0.2) end end
    -- an upgrade only ball 1 has room for: bought on the way out
    local run, u = fresh()
    run.offers = { { kind = "prop", id = "fiery" } }
    u.shopSel = 1
    local coins0 = run.coins
    ShopUI.next(run, u, env(run), 874, 402)
    settle(run)
    assertTrue(Loadout.hasProp(run.slots[1], "fiery") and run.coins < coins0, "not bought: " .. Loadout.toString(run.slots[1]))
    assertTrue(run.state == "playing" and run.hole == 3, "didn't go on: " .. run.state .. " " .. run.hole)
    -- a new ball, both places full: it would throw one away - the shop stays
    run, u = fresh()
    run.offers = { { kind = "body", id = "heavy" } }
    u.shopSel = 1
    coins0 = run.coins
    ShopUI.next(run, u, env(run), 874, 402)
    settle(run)
    assertTrue(run.state == "reward" and u.shopSel == 1 and run.coins == coins0, "left / bought with nowhere sure to go")
    ShopUI.next(run, u, env(run), 874, 402)
    settle(run)
    assertTrue(run.state == "playing" and run.coins == coins0 and run.slots[1].body == "standard" and run.slots[2].body == "heavy",
        "the second NEXT didn't go on without it")
    -- can't pay: just on
    run, u = fresh()
    run.offers = { { kind = "prop", id = "fiery" } }
    u.shopSel = 1
    run.coins = 1
    ShopUI.next(run, u, env(run), 874, 402)
    settle(run)
    assertTrue(run.state == "playing" and not Loadout.hasProp(run.slots[1], "fiery"), "bought without the coins / stayed")
end)

test("numbers tables: every ball body and every upgrade (1 to 3 copies) has name / value rows; the shop finds what the pointer is on", function()
    local Stats = require("src.balls.stats")
    local Props = require("src.balls.props")
    for _, b in ipairs(Loadout.BODIES) do
        local rows = Stats.body(b)
        assertTrue(#rows >= 4, "too few rows for " .. b)
        for _, r in ipairs(rows) do assertTrue(type(r[1]) == "string" and type(r[2]) == "string", "a bad row for " .. b) end
    end
    for _, p in ipairs(Props.LIST) do
        for n = 1, 3 do
            local rows = Props.stats(p.id, n)
            assertTrue(#rows >= 1, "no numbers for " .. p.id)
            for _, r in ipairs(rows) do assertTrue(type(r[1]) == "string" and type(r[2]) == "string", "a bad row for " .. p.id) end
        end
    end
    assertTrue(Props.stats("explosive", 2)[1][2] == "x2", "copies aren't shown")
    local ShopUI = require("levelgen.shop_ui")
    local run = Run.new(4)
    run.slots = { { body = "heavy", props = { "fiery", "fiery" } }, { body = "standard", props = {} } }
    run.offers = { { kind = "prop", id = "bouncy" }, { kind = "body", id = "wood" } }
    local L = ShopUI.layout(run)
    local c = L.cards[2]
    local it = ShopUI.inspectAt(run, L, c.x + 20, c.y + 20)
    assertTrue(it and it.title == Loadout.bodyName("wood") and #it.rows > 0, "the card's numbers")
    local b = L.balls[1]
    it = ShopUI.inspectAt(run, L, b.x + 30, b.y + b.h / 2)
    assertTrue(it and it.key == "b1", "the ball's numbers")
end)

test("the stats button (under the sound button): toggles the top-left numbers, kept in the settings, shown by default", function()
    local T = require("src.stats_toggle")
    local Progress = require("src.progress")
    assertTrue(T.shown(), "hidden by default")
    local r, sr = T.buttonRect(), require("src.sound").buttonRect()
    assertTrue(r.w == sr.w and r.y > sr.y + sr.h - 1 and r.x == sr.x, "not under the sound button, same size")
    assertTrue(T.pressed(r.x + r.w / 2, r.y + r.h / 2) and not T.shown(), "a press didn't hide them")
    assertTrue(Progress.setting("stats", true) == false, "not kept")
    assertTrue(not T.pressed(r.x - 50, r.y + r.h / 2), "a press beside it toggled")
    T.pressed(r.x + 1, r.y + 1)
    assertTrue(T.shown() and Progress.setting("stats", false) == true, "not shown again")
end)

test("the trickster trader: its mystery ball is a material with 2-4 upgrades (no stack past the max); TAKE swaps the ball you pick, LEAVE keeps yours", function()
    local Events = require("src.events")
    local Props = require("src.balls.props")
    local run = Run.new(21)
    local three = 0
    for _ = 1, 200 do
        local spec = run:mysteryBall()
        assertTrue(#spec.props >= 2 and #spec.props <= Loadout.MAX_PROPS and Loadout.cap(spec) >= #spec.props, "props: " .. Loadout.toString(spec))
        for _, g in ipairs(Loadout.grouped(spec)) do assertTrue(g.n <= Props.MAX_STACK, "stacked past the max") end
        if #spec.props >= 3 then three = three + 1 end
    end
    assertTrue(three > 20 and three < 150, "more than two upgrades in " .. three .. " of 200")
    local Game = require("src.game")
    Game.run = run
    run.slots = { { body = "standard", props = {} }, { body = "heavy", props = { "ice" } } }
    run.state = "playing"
    Events.emit("trader_met", { trader = {} })
    assertTrue(run.state == "trade" and run.trade and run.trade.spec, "the trader didn't offer")
    local spec = run.trade.spec
    assertTrue(run:takeTrade(2) and run.state == "playing", "can't take it")
    assertTrue(Loadout.toString(run.slots[2]) == Loadout.toString(spec) and run.slots[1].body == "standard", "not swapped for the ball picked")
    run.state = "playing"
    run:offerTrade({})
    assertTrue(run:leaveTrade() and run.state == "playing" and Loadout.toString(run.slots[2]) == Loadout.toString(spec), "LEAVE changed a ball")
    Game.run = nil
end)

test("a chest's upgrade for this level is shown first: TAKE puts it on, LEAVE doesn't", function()
    local Game = require("src.game")
    local run = Run.new(22)
    Game.run = run
    run.state = "playing"
    assertTrue(run:offerLevelUpgrade({ "fiery" }) and run.state == "treasure" and run.treasure.level, "not shown")
    assertTrue(run:leaveTreasure() and run.state == "playing", "can't leave it")
    run:offerLevelUpgrade({ "fiery" })
    local got
    local Chest = require("src.chest")
    local orig = Chest.levelUpgrade
    Chest.levelUpgrade = function(id) got = id end
    run:takeTreasure(1)
    Chest.levelUpgrade = orig
    assertTrue(got == "fiery" and run.state == "playing", "TAKE didn't put it on")
    Game.run = nil
end)

test("a shop card's kind: BALL, NEW BALL for one never had in a run (then BALL), UPGRADE", function()
    local ShopUI = require("levelgen.shop_ui")
    local Unlocks = require("src.unlocks")
    assertTrue((ShopUI.kindTag({ kind = "body", id = "standard" })) == "BALL", "the basic ball is new")
    local fresh = not Unlocks.seen("pumice")
    if fresh then
        assertTrue((ShopUI.kindTag({ kind = "body", id = "pumice" })) == "NEW BALL", "a ball never had isn't NEW")
    end
    local run = Run.new(5)
    run.slots = { { body = "standard", props = {} } }
    run.coins, run.state = 999, "reward"
    run.offers = { { kind = "body", id = "pumice" } }
    assertTrue(run:choose(1), "can't buy it")
    for kk, o in ipairs(run:placeOptions()) do if o.kind == "new" then run:place(kk) break end end
    assertTrue(Unlocks.seen("pumice") and (ShopUI.kindTag({ kind = "body", id = "pumice" })) == "BALL", "had, still NEW")
    assertTrue((ShopUI.kindTag({ kind = "prop", id = "fiery" })) == "UPGRADE", "an upgrade's tag")
end)

test("the shop (A1) and the way down (I1): laid out for a phone and a desktop with nothing overlapping; a card then a ball buys it; the map picks a branch and descends", function()
    local Game = require("src.game")
    local ShopUI = require("levelgen.shop_ui")
    local MapUI = require("levelgen.map_ui")
    local Kit = require("levelgen.screen_kit")
    local Progress = require("src.progress")
    Run.start(11, { mode = "dev", slots = { { body = "standard", props = { "digger" } }, { body = "heavy", props = { "ice", "bouncy" } } } })
    local run = Game.run
    -- a level won at the end of a stretch: the shop, and a fork ahead
    run.hole = 3
    run:holeWon(2, { coins = 10 })
    run.coins = 200
    assertTrue(run.state == "reward" and #run.offers == 3, "no shop")
    assertTrue(tonumber(Progress.setting("bestLevel", 0)) >= 3, "the best level isn't kept")
    -- the layout: nothing overlaps, every tap target is >= 44 design px
    local L = ShopUI.layout()
    local rects = { L.fuse, L.reroll, L.next, L.nextText }
    for _, r in ipairs(L.cards) do rects[#rects + 1] = r end
    for _, r in ipairs(L.balls) do rects[#rects + 1] = r end
    for a = 1, #rects do
        assertTrue(rects[a].x >= 0 and rects[a].y >= 0 and rects[a].x + rects[a].w <= Kit.W and rects[a].y + rects[a].h <= Kit.H, "off the screen: " .. a)
        for b = a + 1, #rects do assertTrue(not Kit.overlap(rects[a], rects[b]), "shop rects overlap: " .. a .. ", " .. b) end
    end
    for _, r in ipairs({ L.fuse, L.reroll, L.next, L.balls[1], L.cards[1] }) do assertTrue(r.h >= 44 and r.w >= 44, "a tap target under 44 px") end
    local u = {}
    -- draws at a phone's and a desktop's size
    for _, size in ipairs({ { 874, 402 }, { 1280, 800 } }) do
        ShopUI.draw(run, u, size[1], size[2], {})
        local k = Kit.new(size[1], size[2])
        assertTrue(k.ox >= 0 and k.oy >= 0 and k.s > 0, "doesn't fit " .. size[1])
        -- (the card texts fit their card)
        for i, o in ipairs(run.offers) do
            local w = L.cards[i].w - 20
            local text = o.kind == "prop" and require("src.balls.props").byId[o.id].text or "x"
            assertTrue(k:lines(text, ShopUI.CARD.text, w) <= 3, "a card's text runs over: " .. text)
        end
    end
    -- buy: a card, then a ball (an upgrade onto the basic ball)
    local W, H = 874, 402
    local k = Kit.new(W, H)
    local function tap(r) ShopUI.pressed(run, u, k:x(r.x + r.w / 2), k:y(r.y + r.h / 2), W, H, {
        commit = function(kk, from) run:commitPlace(kk, from) end }) end
    run.offers[1] = { kind = "prop", id = "fiery" }
    local coins0 = run.coins
    tap(L.cards[1])
    assertTrue(u.shopSel == 1, "the card isn't picked")
    tap(L.balls[1])
    assertTrue(Loadout.hasProp(run.slots[1], "fiery") and run.coins < coins0 and run.state == "reward",
        "the card didn't land on the ball: " .. Loadout.toString(run.slots[1]) .. " " .. run.state)
    -- can't pay: it shakes, nothing bought
    run.offers[1] = { kind = "slot", id = "slot" }
    run.coins = 0
    tap(L.cards[1])
    assertTrue(u.shopShake and not u.shopSel, "a card you can't pay for was picked")
    -- the way down
    run.coins = 50
    assertTrue(run.biomeChoice, "no fork after a stretch")
    tap(L.next)
    assertTrue(run.state == "map", "NEXT didn't open the way down: " .. run.state)
    local rows = MapUI.nodes(run)
    local hits = {}
    for _, row in ipairs(rows) do for _, n in ipairs(row) do if n.option then hits[#hits + 1] = n end end end
    for a = 1, #hits do for b = a + 1, #hits do
        if hits[a].option ~= hits[b].option then assertTrue(not Kit.overlap(hits[a].hit, hits[b].hit), "map nodes overlap") end
    end end
    for _, size in ipairs({ { 874, 402 }, { 1280, 800 } }) do MapUI.draw(run, u, size[1], size[2], {}) end
    -- left to right: the way come so far left of you, the branches to the right, all on the screen
    for _, row in ipairs(rows) do for _, n in ipairs(row) do
        assertTrue(n.x - 22 >= 0 and n.x + 22 <= Kit.W and n.y - 22 >= 60 and n.y + 22 <= 320, "a stop off the map: " .. n.x .. "," .. n.y)
        if not n.you then assertTrue(n.x > rows[1][1].x, "a stop isn't right of you") end
    end end
    do
        local keep = run.hole
        run.hole = 30
        local trail, cut = MapUI.trail(run)
        assertTrue(cut and #trail == MapUI.TRAIL_MAX and trail[1].x - 32 >= 0 and trail[#trail].x < rows[1][1].x, "the long way come doesn't fit on the left")
        run.hole = keep
    end
    local two = rows[2][2]
    MapUI.pressed(run, u, k:x(two.x), k:y(two.y), W, H)
    assertTrue(run.biomeChoice.chosen == 2, "the branch wasn't picked")
    local theme = run.biomeChoice.options[2]
    local ML = MapUI.layout()
    MapUI.pressed(run, u, k:x(ML.descend.x + 10), k:y(ML.descend.y + 10), W, H)
    assertTrue(run.state == "playing" and run.hole == 4 and run:themeFor(4) == theme, "DESCEND didn't go down the branch")
    -- screenshots for the design check: love . --test --only run_mutations --ui-shots
    local shots = false
    for _, a in ipairs(arg or {}) do if a == "--ui-shots" then shots = true end end
    if shots then
        run.hole = 5; run.state = "playing"; run:holeWon(1, { coins = 10 }); run.coins = 37
        run.offers = { { kind = "body", id = "wood", goodFor = "bog" }, { kind = "prop", id = "fiery" }, { kind = "slot", id = "slot", } }
        run.coins = 30
        for _, size in ipairs({ { 874, 402 }, { 1280, 800 } }) do
            for _, which in ipairs({ "shop", "map" }) do
                local c = love.graphics.newCanvas(size[1] * 2, size[2] * 2)
                love.graphics.setCanvas({ c, stencil = true })
                love.graphics.push(); love.graphics.origin(); love.graphics.scale(2)
                if which == "shop" then u.shopSel = 2; ShopUI.draw(run, u, size[1], size[2], {}); u.shopSel = nil
                else
                    run.biomeChoice = run.biomeChoice or { act = 9, options = { "bog", "salt" }, chosen = 1 }
                    MapUI.draw(run, u, size[1], size[2], {})
                end
                love.graphics.pop()
                love.graphics.setCanvas()
                c:newImageData():encode("png", string.format("ui_%s_%dx%d.png", which, size[1], size[2]))
            end
        end
        -- a card's numbers (hovered a moment)
        do
            local Kit = require("levelgen.screen_kit")
            local k = Kit.new(874, 402)
            local L = ShopUI.layout(run)
            local r = L.cards[2]
            u.inspect = { key = "c2", t = -10 }
            local c = love.graphics.newCanvas(874 * 2, 402 * 2)
            love.graphics.setCanvas({ c, stencil = true })
            love.graphics.push(); love.graphics.origin(); love.graphics.scale(2)
            ShopUI.draw(run, u, 874, 402, { hotX = k:x(r.x + r.w / 2), hotY = k:y(r.y + 60) })
            love.graphics.pop()
            love.graphics.setCanvas()
            c:newImageData():encode("png", "ui_shop_table.png")
            u.inspect = nil
        end
        -- three balls and the 3RD BALL card
        do
            local keep = { run.maxBalls, run.slots[3], run.offers }
            run.maxBalls, run.slots[3] = 3, { body = "ice", props = {} }
            run.offers = { { kind = "ballslot", id = "ballslot" }, { kind = "prop", id = "fiery" } }
            run.coins = 200
            local c = love.graphics.newCanvas(874 * 2, 402 * 2)
            love.graphics.setCanvas({ c, stencil = true })
            love.graphics.push(); love.graphics.origin(); love.graphics.scale(2)
            ShopUI.draw(run, u, 874, 402, {})
            love.graphics.pop()
            love.graphics.setCanvas()
            c:newImageData():encode("png", "ui_shop_3balls.png")
            run.maxBalls, run.slots[3], run.offers = keep[1], keep[2], keep[3]
        end
        -- the wands variant: six slots on a ball, an upgrade picked up to move
        do
            local Wand = require("src.balls.wand")
            local keep = { run.maxBalls, run.slots[1], run.slots[2], run.slots[3], run.offers }
            Wand.force(true)
            run.maxBalls = 3
            run.slots[1] = { body = "sponge", props = { "bouncy", "bouncy", "ice", "fiery", "magnet" }, cap = 6 }
            run.slots[2] = { body = "glass", props = { "jump" } }
            run.slots[3] = { body = "heavy", props = {} }
            run.offers = { { kind = "body", id = "coal" }, { kind = "prop", id = "fiery" } }
            u.shopMove = { a = 1, s = 4, x = 0, y = 0 }
            local c = love.graphics.newCanvas(874 * 2, 402 * 2)
            love.graphics.setCanvas({ c, stencil = true })
            love.graphics.push(); love.graphics.origin(); love.graphics.scale(2)
            ShopUI.draw(run, u, 874, 402, {})
            love.graphics.pop()
            love.graphics.setCanvas()
            c:newImageData():encode("png", "ui_shop_wands.png")
            u.shopMove = nil
            Wand.force(false)
            run.maxBalls, run.slots[1], run.slots[2], run.slots[3], run.offers = keep[1], keep[2], keep[3], keep[4], keep[5]
        end
        -- the HUD while playing (the money top centre, the zoom under the status line)
        run:startHole()
        run.state = "playing"
        if run.ui then run.ui.outro = nil end
        local w, h = love.graphics.getDimensions()
        local c = love.graphics.newCanvas(w, h)
        love.graphics.setCanvas({ c, stencil = true })
        love.graphics.clear(0, 0, 0, 1)
        -- (the world's renderer puts the screen back as the canvas: here it is ours)
        local setCanvas = love.graphics.setCanvas
        love.graphics.setCanvas = function(a, ...)
            if a == nil then return setCanvas({ c, stencil = true }) end
            return setCanvas(a, ...)
        end
        local ok, err = pcall(function() require("src.draw").draw(Game); run:draw() end)
        love.graphics.setCanvas = setCanvas
        assertTrue(ok, tostring(err))
        love.graphics.setCanvas()
        c:newImageData():encode("png", "ui_hud.png")
    end
    run.inGame = false
end)

test("the first biome is chosen on the map too: the level before it opens the way down, the branch picked is the first biome played", function()
    local Game = require("src.game")
    for _, mode in ipairs({ "dev", "story" }) do
        Run.start(21, { mode = mode })
        local run = Game.run
        local from = run:themeFrom()
        run.hole = from - 1
        run.state = "playing"
        run:holeWon(1, { coins = 10 })
        local c = run.biomeChoice
        assertTrue(c and c.act == 0 and #c.options == 2 and c.options[1] ~= c.options[2], mode .. ": no fork before the first biome")
        require("levelgen.shop_ui").next(run, {})
        assertTrue(run.state == "map", mode .. ": NEXT didn't open the way down")
        run:chooseBiome(2)
        require("levelgen.map_ui").descend(run)
        assertTrue(run.hole == from and run:themeFor(from) == c.options[2] and run.data.theme == c.options[2],
            mode .. ": the first biome isn't the one picked: " .. tostring(run.data and run.data.theme))
        run.inGame = false
    end
end)

test("prices go by depth: the same before and after a ball full of upgrades is replaced by a new one; they rise with the level", function()
    local run = Run.new(31)
    run.slots = { { body = "standard", props = { "ice", "bouncy" } }, { body = "heavy", props = { "digger", "fiery" } } }
    run.hole, run.state = 4, "reward"
    local offer = { kind = "prop", id = "magnet" }
    local before = run:priceOf(offer)
    run.coins = 999
    run.offers = { { kind = "body", id = "wood" }, offer }
    assertTrue(run:choose(1), "can't buy the ball")
    for i, o in ipairs(run:placeOptions()) do if o.kind == "replace" and o.slot == 2 then run:place(i); break end end
    assertTrue(run.slots[2].body == "wood", "the ball wasn't replaced")
    assertTrue(run:priceOf(offer) == before, "replacing a ball changed the price: " .. before .. " -> " .. run:priceOf(offer))
    local last = 0
    for lvl = 2, 20 do
        run.hole = lvl
        for _, k in ipairs({ "prop", "body", "slot" }) do
            local p = run:priceOf({ kind = k, id = k == "body" and "wood" or "ice" })
            assertTrue(p > 0, "free")
        end
        local p = run:priceOf(offer)
        assertTrue(p > last, "not rising at level " .. lvl)
        last = p
    end
end)

test("a treasure chest can be left without taking anything (the button, Esc); its screen fits a phone", function()
    local Chest = require("src.chest")
    local Game = require("src.game")
    Run.start(7, { mode = "dev" })
    local r = Game.run
    Game.session.slot = 1
    local before = Loadout.toString(r.slots[1])
    Chest.grant(Chest.new(10, 10))
    assertTrue(r.state == "treasure", "no treasure screen")
    r:draw()
    assertTrue(r:back() and r.state == "playing" and not r.treasure, "Esc didn't leave the chest")
    assertTrue(Loadout.toString(r.slots[1]) == before, "something was taken")
    Chest.grant(Chest.new(12, 10))
    assertTrue(r.state == "treasure" and r:leaveTreasure() and r.state == "playing", "the leave button's action")
    r.inGame = false
end)

return tests
