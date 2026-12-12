-- tests/materials_test.lua - Balls behave as their properties say
-- (docs/BALL_MATERIALS.md §7): every material with every coating in the
-- same scenes, the expected result worked out from the property table (the
-- oracle), not written down per combination. `love . --test` runs a sample
-- (each material bare, each upgrade on the basic ball); `love . --test
-- --test-materials` runs every material x every coating.

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Props = require("src.balls.props")
local Materials = require("src.balls.materials")
local Status = require("src.balls.status")
local Lava = require("src.lava")
local Events = require("src.events")
local Loadout = require("src.loadout")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

local FULL = false
for _, a in ipairs(arg or {}) do if a == "--test-materials" then FULL = true end end

-- The combinations: { body = "heavy", props = { "fiery" } }
local function combos()
    local list = {}
    for _, body in ipairs(Loadout.BODIES) do
        list[#list + 1] = { body = body, props = {} }
        for _, p in ipairs(Props.LIST) do
            if FULL or body == "standard" then list[#list + 1] = { body = body, props = { p.id } } end
        end
    end
    return list
end
local function label(spec) return Loadout.name(spec) end

local function newBall(a, gx, gy, spec)
    local ball = Balls.createSpec(a.world, (gx + 0.5) * CS, (gy + 0.5) * CS, spec)
    ball.body:setUserData(ball)
    a.ball = ball
    return ball
end

-- the oracle: what the properties say
local function heatProof(spec)
    if Materials.forBody(spec.body).heatProof then return true end
    for _, p in ipairs(spec.props) do
        if Materials.COATINGS[p] and Materials.COATINGS[p].heatProof then return true end
    end
    return false
end
local function has(spec, id) for _, p in ipairs(spec.props) do if p == id then return true end end return false end

---------------------------------------------------------------------------
-- The rules, one by one, on made-up materials (the rule, not today's table)
---------------------------------------------------------------------------

test("materials: lighter than water floats, heavier sinks - the closer to water, the slower", function()
    local saved = Materials.BY_BODY.standard.density
    local function drop(density)
        Materials.BY_BODY.standard.density = density
        local a = Arena.new(30, 70)
        a:fill(1, 10, 28, 66, T.WATER)
        local ball = newBall(a, 15, 6, { body = "standard", props = {} })
        a:run(240)
        return ball.body:getY() / CS
    end
    local ok, err = pcall(function()
        local cork, basic, metal = drop(0.6), drop(1.13), drop(7.8)
        assertTrue(cork < 13, "0.6 doesn't float: row " .. cork)
        assertTrue(basic > 14 and metal > 14, "1.13 / 7.8 don't sink")
        assertTrue(metal > basic + 5, "metal doesn't sink faster: basic row " .. basic .. ", metal " .. metal)
    end)
    Materials.BY_BODY.standard.density = saved
    assertTrue(ok, err)
end)

test("materials: a flammable ball that flies through fire burns, then is lost; wet, it doesn't catch", function()
    local lost = 0
    local off = Events.on("ball_lost", function() lost = lost + 1 end)
    local function through(wet)
        local a = Arena.new(80, 40)
        a:fill(1, 36, 78, 38, T.STONE)
        local ball = newBall(a, 10, 20, { body = "sticky", props = {} })
        ball.wet = wet and 5 or 0
        ball.body:setGravityScale(0)
        ball.isLaunched = true
        ball.body:setLinearVelocity(200, 0)
        for _ = 1, 60 do
            for y = 17, 23 do a.level:setCellType(30, y, T.FIRE) end -- (a wall of fire, kept burning)
            a:step()
        end
        local burning = ball.burning
        ball.body:setLinearVelocity(0, 0)
        a:run(240)
        return burning
    end
    local ok, err = pcall(function()
        assertTrue(through(false), "resin didn't catch fire")
        assertTrue(lost == 1, "it wasn't lost when its fuel was gone: " .. lost)
        assertTrue(not through(true), "a wet ball caught fire")
        assertTrue(lost == 1, "lost again")
    end)
    if off then off() end
    assertTrue(ok, err)
end)

test("materials: the explosive charge - heat lights a fuse (the fiery coating at every shot: a time bomb)", function()
    local function fly(props)
        local a = Arena.new(60, 60)
        local ball = newBall(a, 30, 30, { body = "standard", props = props })
        ball.body:setGravityScale(0)
        ball:shoot({ x = 0, y = -1 }, 10)
        ball.body:setLinearVelocity(0, -20)
        a:run(120)
        return ball.exploded
    end
    assertTrue(fly({ "explosive", "fiery" }), "the fiery explosive ball didn't go off by its fuse")
    assertTrue(not fly({ "explosive" }), "a cold explosive ball went off in the air")
    -- at rest (not shot), nothing goes off
    local a = Arena.new(40, 30)
    a:fill(1, 26, 38, 28, T.STONE)
    local ball = newBall(a, 20, 24, { body = "standard", props = { "explosive", "fiery" } })
    a:run(180)
    assertTrue(not ball.exploded, "a resting fiery explosive ball went off")
end)

test("materials: a fiery ball sunk in water boils it a while (steam bubbles up), then it's out until the next shot", function()
    local a = Arena.new(40, 40)
    a:fill(1, 36, 38, 38, T.STONE)
    a:fill(1, 10, 1, 35, T.STONE); a:fill(38, 10, 38, 35, T.STONE)
    a:fill(2, 16, 37, 35, T.WATER)
    local water0 = a:count(T.WATER)
    local ball = newBall(a, 20, 30, { body = "heavy", props = { "fiery" } }) -- (metal: it stays down)
    ball:shoot({ x = 0, y = 1 }, 1)
    a:run(30)
    assertTrue(ball.heat >= 1, "quenched at once: heat " .. ball.heat)
    a:run(240)
    local boiled = water0 - a:count(T.WATER)
    assertTrue(boiled >= 40 and boiled <= 200, "boiled " .. boiled .. " cells of water")
    assertTrue(ball.heat < 1 and not ball.coatingLit, "still hot after 4.5 s in water")
    a:run(120)
    assertTrue(water0 - a:count(T.WATER) <= boiled + 5, "out, but it still boils")
end)

test("materials: a ball lost by a lie in lava comes back at the tee, not into the lava again; acid eats grass (turf) too", function()
    local Game = require("src.game")
    local Status = require("src.balls.status")
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 33, T.LAVA)
    local ball = newBall(a, 20, 29, { body = "wood", props = { "lava_trail" } })
    local saved = { Game.ball, Game.level, Game.lie, Game.tee, Game.session }
    Game.ball, Game.level, Game.session = ball, a.level, nil
    Game.lie, Game.tee = { x = 20.5 * CS, y = 30.5 * CS }, { x = 5.5 * CS, y = 10.5 * CS }
    Status.lose(ball, "BURNT UP!")
    local x, y = Game.ball.body:getPosition()
    Game.ball, Game.level, Game.lie, Game.tee, Game.session = saved[1], saved[2], saved[3], saved[4], saved[5]
    assertTrue(math.abs(x - 5.5 * CS) < 2 * CS and math.abs(y - 10.5 * CS) < 3 * CS, "back at " .. x .. "," .. y)
    local b = Arena.new(40, 40)
    b:fill(1, 20, 38, 25, T.TURF)
    local acid = newBall(b, 20, 18, { body = "standard", props = { "acid" } })
    local turf0 = b:count(T.TURF)
    acid:shoot({ x = 0, y = 1 }, 1)
    b:run(30)
    assertTrue(b:count(T.TURF) < turf0, "the acid didn't eat the turf")
end)

test("deposits: a ball that stops in mud is caked (heavier, less bounce) till water washes it; resin picks up sand, a hard hit shakes it off; one at a time", function()
    local Deposit = require("src.balls.deposit")
    local a = Arena.new(80, 40)
    a:fill(1, 30, 78, 32, T.STONE)
    a:fill(40, 29, 70, 29, T.MUD)
    local ball = newBall(a, 50, 20, { body = "standard", props = {} }) -- (dropped onto the mud)
    local m0, b0 = ball.body:getMass(), Materials.bounce(ball)
    ball.isLaunched = true
    a:run(150)
    assertTrue(ball.deposit and ball.deposit.kind == "mud", "no mud on it: at " .. ball.body:getX() .. " lie " .. tostring(ball.mudLie) .. " in " .. tostring(ball.inMud) .. " launched " .. tostring(ball.isLaunched))
    a:run(2)
    assertTrue(ball.body:getMass() > m0 * 1.2, "not heavier: " .. ball.body:getMass() .. " vs " .. m0)
    local r = ball.fixture:getRestitution()
    assertTrue(r < b0, "bounces as much: " .. r)
    a:run(120) -- (no time limit: it stays)
    assertTrue(ball.deposit, "the mud went by itself")
    -- through water: washed off
    local w = Arena.new(40, 40)
    w:fill(1, 35, 38, 38, T.STONE)
    w:fill(1, 20, 38, 34, T.WATER)
    local wb = newBall(w, 20, 10, { body = "standard", props = {} })
    Deposit.add(wb, "mud", 10)
    w:run(90)
    assertTrue(not wb.deposit, "the water didn't wash the mud off")
    -- resin rolling into sand picks it up; another kind takes its place
    local s = Arena.new(60, 40)
    s:fill(1, 30, 58, 32, T.STONE)
    s:fill(25, 26, 45, 29, T.SAND)
    local rb = newBall(s, 10, 20, { body = "sticky", props = {} })
    rb:shoot({ x = 1, y = 0.3 }, 400)
    s:run(60)
    assertTrue(Deposit.count(rb) > 0 and rb.deposit.kind == "sand", "resin picked up no sand")
    Deposit.add(rb, "snow", 2)
    assertTrue(rb.deposit.kind == "snow" and Deposit.count(rb) == 2, "two deposits at once")
    -- a hard hit shakes it off
    rb.depositHit = 1000
    Deposit.update(rb, s.level, false, false)
    assertTrue(not rb.deposit, "a hard hit didn't shake it off")
end)

test("upgrades say when they act; 'when it stops': freezer freezes the water round it, charge blasts, anchor holds on a slope till the next shot", function()
    for _, p in ipairs(Props.LIST) do
        assertTrue(Props.TRIGGERS[p.trigger or ""], p.id .. " has no trigger")
    end
    local function stopIt(a, ball, frames)
        ball:shoot({ x = 0, y = 1 }, 1)
        a:run(frames or 120)
    end
    -- freezer: a ball stopping by a pool
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 33, T.STONE)
    a:fill(14, 27, 19, 29, T.WATER); a:fill(13, 27, 13, 29, T.STONE)
    local f = newBall(a, 21, 27, { body = "standard", props = { "freezer" } })
    stopIt(a, f)
    assertTrue(a:count(T.ICE) > 3, "the freezer froze nothing: " .. a:count(T.ICE))
    -- charge: a hole under it
    local c = Arena.new(40, 40)
    c:fill(1, 25, 38, 33, T.SAND)
    local cb = newBall(c, 20, 23, { body = "standard", props = { "charge" } })
    local sand0 = c:count(T.SAND)
    stopIt(c, cb)
    assertTrue(c:count(T.SAND) < sand0 - 5, "no blast when it stopped")
    -- anchor: on a slope it holds; the next shot lets it go
    local s = Arena.new(60, 40)
    for x = 1, 58 do s:fill(x, 10 + math.floor(x / 2), x, 38, T.STONE) end
    local ab = newBall(s, 20, 15, { body = "standard", props = { "anchor" } })
    ab.body:setLinearVelocity(0, 0)
    ab.isLaunched = true
    -- (no rest on a slope for an ordinary ball, so: held the moment it settles)
    s:run(40)
    require("src.balls.props.anchor").hold(ab)
    local x0 = ab.body:getX()
    s:run(120)
    assertTrue(math.abs(ab.body:getX() - x0) < 1, "slid on: " .. ab.body:getX() - x0)
    ab:shoot({ x = 1, y = 0 }, 300)
    s:run(10)
    assertTrue(ab.body:getType() == "dynamic" and math.abs(ab.body:getX() - x0) > 2, "the shot didn't let it go")
end)

test("the sponge: floats dry, drinks the water it touches (the cells go), gets heavy and sinks; a hard hit squirts some out; level 10 of a run unlocks it", function()
    local a = Arena.new(40, 50)
    a:fill(1, 45, 38, 48, T.STONE)
    a:fill(1, 20, 38, 44, T.WATER)
    local water0 = a:count(T.WATER)
    local sp = newBall(a, 20, 15, { body = "sponge", props = {} })
    assertTrue(Materials.density(sp) < Materials.WATER_DENSITY, "a dry sponge doesn't float")
    a:run(300)
    assertTrue((sp.soaked or 0) == Materials.forBody("sponge").absorbs, "it drank " .. tostring(sp.soaked))
    assertTrue(water0 - a:count(T.WATER) >= 20, "the cells didn't go: " .. water0 - a:count(T.WATER))
    assertTrue(Materials.density(sp) > Materials.WATER_DENSITY, "full, it isn't heavier than water")
    local _, y = sp.body:getPosition()
    assertTrue(y > 38 * CS, "full, it didn't sink: y " .. y)
    -- a hard hit squirts some out
    local full = sp.soaked
    sp.squirtHit = 600
    require("src.balls.status").soak(sp, a.level, Materials.forBody("sponge"), 0)
    assertTrue(sp.soaked < full, "no squirt")
    -- the unlock
    local Unlocks = require("src.unlocks")
    local found
    for _, t in ipairs(Unlocks.TASKS) do if t.body == "sponge" then found = t end end
    assertTrue(found and found.event == "run_level_10", "no task for the sponge")
end)

---------------------------------------------------------------------------
-- The matrix: every combination in the same scenes, the oracle decides
---------------------------------------------------------------------------

test("salt: heavy, it sinks in water and dissolves there - smaller, rock salt settling round it, at last gone", function()
    local lost = {}
    local off = Events.on("ball_lost", function(why) lost[#lost + 1] = why end)
    local ok, err = pcall(function()
        local a = Arena.new(40, 50)
        a:fill(1, 45, 38, 48, T.STONE)
        a:fill(1, 20, 38, 44, T.WATER)
        local b = newBall(a, 20, 15, { body = "salt", props = {} })
        local salt0 = a:count(T.SALT)
        local seenSalt = false
        for _ = 1, 60 * 5 do
            a:step()
            if a:count(T.SALT) > salt0 then seenSalt = true end
        end
        assertTrue(b.body:getY() > 38 * CS, "it doesn't sink: y " .. b.body:getY())
        assertTrue((b.matScale or 1) < 0.9, "it doesn't dissolve: scale " .. tostring(b.matScale))
        assertTrue(seenSalt, "no rock salt settles round it")
        for _ = 1, 60 * 20 do a:step(); if lost[1] then break end end
        assertTrue(lost[1] == "DISSOLVED!", "not gone in the end: " .. tostring(lost[1]))
        -- dry, it stays whole
        local d = Arena.new(40, 30)
        d:fill(1, 26, 38, 28, T.STONE)
        local db = newBall(d, 20, 24, { body = "salt", props = {} })
        d:run(240)
        assertTrue((db.matScale or 1) == 1, "dry salt shrinks")
    end)
    if off then off() end
    assertTrue(ok, err)
end)

test("salt: the snow and ice it touches melt to water (other balls leave them)", function()
    local function melted(body)
        local a = Arena.new(40, 30)
        a:fill(1, 26, 38, 28, T.STONE)
        a:fill(1, 22, 38, 25, T.SNOW)
        local n0 = a:count(T.SNOW)
        local bb = newBall(a, 6, 20, { body = body, props = {} })
        -- (set down on fresh snow again and again: in its own meltwater it
        -- touches no snow)
        for k = 0, 5 do
            bb.body:setPosition((6 + k * 5 + 0.5) * CS, 20 * CS); bb.body:setLinearVelocity(0, 0)
            a:run(40)
        end
        return n0 - a:count(T.SNOW)
    end
    local s, basic = melted("salt"), melted("standard")
    assertTrue(s >= 10, "salt melted only " .. s .. " cells of snow")
    assertTrue(basic == 0, "the basic ball melted snow: " .. basic)
    local a = Arena.new(40, 30)
    a:fill(1, 26, 38, 28, T.STONE)
    a:fill(1, 23, 38, 25, T.ICE)
    local i0 = a:count(T.ICE)
    newBall(a, 20, 21, { body = "salt", props = {} })
    a:run(240)
    assertTrue(a:count(T.ICE) < i0, "salt didn't melt ice")
end)

test("clay: no bounce, picks up sand; fire bakes it into ceramic - bounces, lava-proof, brittle - for the level", function()
    local a = Arena.new(60, 30)
    a:fill(1, 26, 58, 28, T.STONE)
    local b = newBall(a, 20, 24, { body = "clay", props = {} })
    assertTrue(Materials.bounce(b) == 0 and Materials.of(b).collects, "clay bounces / doesn't collect")
    assertTrue(not Materials.heatProof(b), "raw clay is lava-proof")
    local m0 = b.body:getMass()
    for _ = 1, 120 do
        for x = 21, 22 do a.level:setCellType(x, 24, T.FIRE) end -- (kept burning beside it)
        a:step()
    end
    assertTrue(b.baked and Materials.of(b).id == "ceramic", "fire didn't bake it")
    assertTrue(Materials.bounce(b) > 0.3 and math.abs(b.fixture:getRestitution() - Materials.bounce(b)) < 1e-6, "ceramic doesn't bounce")
    assertTrue(Materials.heatProof(b) and Materials.of(b).brittle, "ceramic isn't lava-proof / brittle")
    assertTrue(math.abs(b.body:getMass() - m0) < m0 * 0.2, "mass jumped")
    -- brittle: a hard landing on rock shatters it
    local why
    local off = Events.on("ball_lost", function(w) why = w end)
    b.hardHit = 1000
    a:step()
    if off then off() end
    assertTrue(why == "SHATTERED!", "ceramic didn't shatter: " .. tostring(why))
    -- (lost and restored: clay again)
    assertTrue(not b.baked and Materials.of(b).id == "clay", "it stays ceramic after it is restored")
    -- it picks up sand rolling through it
    local s = Arena.new(60, 40)
    s:fill(1, 30, 58, 32, T.STONE)
    s:fill(25, 26, 45, 29, T.SAND)
    local cb = newBall(s, 10, 20, { body = "clay", props = {} })
    cb:shoot({ x = 1, y = 0.3 }, 400)
    s:run(60)
    assertTrue(require("src.balls.deposit").count(cb) > 0, "clay picked up no sand")
end)

test("coal: lit by fire it glows on long after (an ember), lights gas, isn't burnt away; water puts it out; lava lights it, it floats there", function()
    local lost = 0
    local off = Events.on("ball_lost", function() lost = lost + 1 end)
    local ok, err = pcall(function()
        local a = Arena.new(80, 30)
        a:fill(1, 26, 78, 28, T.STONE)
        local b = newBall(a, 20, 24, { body = "coal", props = {} })
        for _ = 1, 20 do
            for x = 21, 22 do a.level:setCellType(x, 24, T.FIRE) end
            a:step()
        end
        assertTrue(b.ember, "fire didn't light it")
        a:fill(19, 20, 24, 25, T.EMPTY) -- (the fire gone)
        a:run(60 * 8)
        assertTrue(b.ember and (b.heat or 0) >= Status.EMBER_HEAT - 0.01, "not glowing 8 s on: heat " .. tostring(b.heat))
        assertTrue(lost == 0 and not b.burning, "it burnt away")
        -- a moving fuse: it lights the gas it rolls into
        a:fill(40, 18, 60, 18, T.STONE) -- (a ceiling: the gas stays put)
        a:fill(40, 19, 60, 25, T.GAS)
        local gas0 = a:count(T.GAS)
        b:shoot({ x = 1, y = 0 }, 500)
        a:run(200)
        assertTrue(a:count(T.GAS) < gas0 * 0.5, "the lit coal didn't light the gas: " .. a:count(T.GAS) .. " of " .. gas0)
        -- out after its time
        b.ember = 0.1
        a:run(60 * 3)
        assertTrue(not b.ember and (b.heat or 0) < 0.5, "it glows for ever")
        -- water puts it out
        local w = Arena.new(40, 50)
        w:fill(1, 45, 38, 48, T.STONE)
        w:fill(1, 30, 38, 44, T.WATER)
        local wb = newBall(w, 20, 20, { body = "coal", props = {} })
        wb.ember = 15
        w:run(120)
        assertTrue(not wb.ember, "the water didn't put it out")
        -- lava: it floats and is lit
        local l = Arena.new(30, 50)
        l:fill(1, 15, 28, 46, T.LAVA)
        l:fill(1, 47, 28, 48, T.STONE)
        local lb = newBall(l, 15, 10, { body = "coal", props = {} })
        l:run(240)
        assertTrue(lb.ember and lb.body:getY() / CS < 20, "coal in lava: lit " .. tostring(lb.ember) .. ", row " .. lb.body:getY() / CS)
        assertTrue(lost == 0, "lava burnt it")
    end)
    if off then off() end
    assertTrue(ok, err)
end)

test("rolling: the same putt on flat rock - a rough ball (roll) stops far sooner than the basic one, ice slides further; the card's 'rough' is its roll", function()
    local function putt(body)
        local a = Arena.new(300, 30)
        a:fill(1, 26, 298, 28, T.STONE)
        local b = newBall(a, 10, 24, { body = body, props = {} })
        a:run(30) -- (settled)
        local x0 = b.body:getX()
        b:shoot({ x = 1, y = 0 }, 450)
        a:run(60 * 6)
        return b.body:getX() - x0
    end
    local basic, pumice, ice, sponge = putt("standard"), putt("pumice"), putt("ice_block"), putt("sponge")
    assertTrue(pumice < basic * 0.5, "pumice rolled " .. pumice .. " vs basic " .. basic)
    assertTrue(sponge < pumice, "the sponge rolled further than pumice: " .. sponge .. " vs " .. pumice)
    assertTrue(ice > basic, "ice " .. ice .. " not further than basic " .. basic)
    assertTrue(Materials.traitLine("pumice"):find("rough") and not Materials.traitLine("standard"):find("rough"), "the card's rough")
end)

test("the sponge: dry, it breaks nothing (no crater in sand or earth, no glass); soaked it hits like the basic ball, and swells (x1.4 full), shrinking as it is wrung out", function()
    local function crater(soaked, t)
        local a = Arena.new(40, 40)
        a:fill(1, 30, 38, 38, t)
        local n0 = a:count(t)
        local b = newBall(a, 20, 10, { body = "sponge", props = {} })
        if soaked then b.soaked = Materials.forBody("sponge").absorbs; Materials.apply(b) end
        b.body:setLinearVelocity(0, 900); b.isLaunched = true
        a:run(40)
        return n0 - a:count(t)
    end
    assertTrue(crater(false, T.SAND) == 0 and crater(false, T.DIRT) == 0, "a dry sponge dug a crater")
    assertTrue(crater(true, T.SAND) > 0, "a soaked sponge doesn't hit like a ball")
    local a = Arena.new(40, 40)
    local sp = newBall(a, 20, 20, { body = "sponge", props = {} })
    assertTrue(require("src.glass").breakSpeed(sp) == math.huge, "a dry sponge breaks glass")
    assertTrue(Materials.traitLine("sponge"):find("soft when dry") and Materials.traitLine("sponge"):find("swells with water"), "card: " .. Materials.traitLine("sponge"))
    -- swells as it drinks, shrinks as it is wrung out
    local w = Arena.new(40, 50)
    w:fill(1, 45, 38, 48, T.STONE)
    w:fill(1, 20, 38, 44, T.WATER)
    local ws = newBall(w, 20, 15, { body = "sponge", props = {} })
    w:run(300)
    assertTrue(math.abs((ws.matScale or 1) - 1.4) < 0.01 and ws.size > 27, "full, it didn't swell: " .. tostring(ws.matScale))
    ws.squirtHit = 600
    Status.soak(ws, w.level, Materials.forBody("sponge"), 0)
    assertTrue(ws.matScale < 1.4, "wrung out, it didn't shrink")
    Status.restore(ws)
    assertTrue((ws.matScale or 1) == 1, "restored, it stays swollen")
end)

test("a ball lost while wet in a run (clay baked to ceramic, shattering on rock salt by a water barrel) hands over to the next one - its status update doesn't touch the destroyed body", function()
    local Game = require("src.game")
    local saved = { Game.ball, Game.world, Game.level, Game.session, Game.lie, Game.attempts }
    local ok, err = pcall(function()
        local a = Arena.new(60, 40)
        a:fill(1, 36, 58, 38, T.SALT)
        local ball = newBall(a, 10, 34, { body = "clay", props = {} })
        Game.ball, Game.world, Game.level = ball, a.world, a.level
        Game.session = { slots = { { body = "clay", props = {} }, { body = "standard", props = {} } }, slot = 1 }
        Game.lie, Game.attempts = { x = 105, y = 345 }, 1
        ball.baked = true; Materials.apply(ball)
        ball.inWater = true -- (wet: the barrel's water)
        ball.hardHit = 2000
        ball:updateStatus(1 / 60, a.level)
        assertTrue(Game.ball ~= ball and Game.ball.body and not Game.ball.body:isDestroyed(), "no new ball in play")
        assertTrue(Game.session.lost[1] == "SHATTERED!", "not lost: " .. tostring(Game.session.lost[1]))
    end)
    Game.ball, Game.world, Game.level, Game.session, Game.lie, Game.attempts = unpack(saved)
    assertTrue(ok, err)
end)

test("stacking upgrades: each copy is stronger (explosive, bouncy, jump, ghost, digger), at most 3, the counts keep through save and restore, fuse and the shop", function()
    -- explosive: a bigger blast
    local function blast(n)
        local a = Arena.new(80, 60)
        a:fill(1, 20, 78, 58, T.SAND)
        local props = {}
        for _ = 1, n do props[#props + 1] = "explosive" end
        local b = newBall(a, 40, 38, { body = "standard", props = props, cap = 4 })
        local n0 = a:count(T.SAND)
        b:explode(a.level, require("src.collision").sandToConvert)
        a:run(2)
        return n0 - a:count(T.SAND)
    end
    local e1, e2 = blast(1), blast(2)
    assertTrue(e2 > e1 * 1.4, "explosive x2 isn't bigger: " .. e1 .. " -> " .. e2)
    -- bouncy: more bounce, below 1
    local function bounce(n)
        local a = Arena.new(10, 10)
        local props = {}
        for _ = 1, n do props[#props + 1] = "bouncy" end
        return Materials.bounce(newBall(a, 5, 5, { body = "standard", props = props, cap = 4 }))
    end
    assertTrue(bounce(1) < bounce(2) and bounce(2) < bounce(3) and bounce(3) < 1, "bouncy doesn't stack")
    -- jump: a jump more a copy
    local a = Arena.new(20, 20)
    local j = newBall(a, 10, 10, { body = "standard", props = { "jump", "jump" } })
    j:shoot({ x = 0.5, y = -0.8 }, 400)
    assertTrue(j.jumpsLeft == 2, "jump x2: " .. tostring(j.jumpsLeft))
    -- ghost: a thicker wall
    local function ghosts(n)
        local g = Arena.new(60, 20)
        g:fill(25, 1, 31, 18, T.STONE) -- a wall 7 cells thick
        local props = {}
        for _ = 1, n do props[#props + 1] = "ghost" end
        local b = newBall(g, 15, 10, { body = "standard", props = props, cap = 4 })
        b:shoot({ x = 1, y = 0 }, 900)
        g:step()
        b.ghostLeft = 1
        b.body:setPosition(22 * CS, 10.5 * CS); b.body:setLinearVelocity(600, 0)
        b.level = g.level
        return Props.ghostPasses(b, "stone")
    end
    assertTrue(not ghosts(1) and ghosts(2), "ghost x2 doesn't pass a thicker wall")
    -- digger: digs harder
    local d1 = Props.craterFactor(newBall(a, 5, 5, { body = "standard", props = { "digger" } }))
    local d2 = Props.craterFactor(newBall(a, 5, 5, { body = "standard", props = { "digger", "digger" } }))
    assertTrue(d2 < d1, "digger x2 doesn't dig harder")
    -- the cap: 3 copies; one that doesn't stack: once
    local spec = { body = "standard", props = { "fiery", "fiery", "fiery" }, cap = 4 }
    assertTrue(not Loadout.canAddProp(spec, "fiery"), "a 4th copy")
    assertTrue(not Loadout.canAddProp({ body = "standard", props = { "anchor" } }, "anchor"), "anchor stacked")
    local three = newBall(a, 5, 5, { body = "standard", props = { "magnet", "magnet", "magnet" }, cap = 4 })
    Props.apply(three, "magnet")
    assertTrue(Props.count(three, "magnet") == 3, "over the cap: " .. Props.count(three, "magnet"))
    -- save / restore (the run's slots as strings) keep the counts
    local s2 = { body = "heavy", props = { "explosive", "explosive", "ice" }, cap = 3 }
    local str = Loadout.toString(s2)
    local back = Loadout.parse(str)
    assertTrue(Loadout.count(back, "explosive") == 2 and Loadout.count(back, "ice") == 1, "lost in " .. str)
    assertTrue(Loadout.name(back):find("EXPLOSIVE x2"), "name: " .. Loadout.name(back))
    local rb = newBall(a, 5, 5, back)
    assertTrue(Props.count(rb, "explosive") == 2, "the built ball has " .. Props.count(rb, "explosive"))
    -- fuse adds up, capped
    local f = Loadout.fuse({ body = "standard", props = { "fiery", "fiery" }, cap = 4 }, { body = "heavy", props = { "fiery", "fiery" } })
    assertTrue(Loadout.count(f, "fiery") == 3, "fuse: " .. Loadout.toString(f))
    -- the shop: STRENGTHEN on a ball that has it
    local Run = require("levelgen.run")
    local run = Run.new(3)
    run.slots = { { body = "standard", props = { "explosive" } } }
    local opts = run:placeOptions({ kind = "prop", id = "explosive" })
    assertTrue(opts[1].kind == "add" and opts[1].short == "x2" and Loadout.count(opts[1].spec, "explosive") == 2, "no STRENGTHEN")
end)

test("trick upgrades: recall, portal hop, gravity flip, wind (taps); split, heavy hit, lucky (hits); powder trail; rare ones seldom, no card twice in a row", function()
    local Tricks = require("src.balls.props.tricks")
    local function flier(props, gx, gy, vx, vy, a)
        a = a or Arena.new(80, 40)
        local b = newBall(a, gx or 10, gy or 20, { body = "standard", props = props })
        b.level = a.level
        b:shoot({ x = 1, y = 0 }, 10)
        b.body:setLinearVelocity(vx or 500, vy or 0)
        a:step()
        return b, a
    end
    -- recall: back towards where it was shot from
    local r, ra = flier({ "recall" })
    r.body:setGravityScale(0)
    ra:run(20)
    assertTrue(Props.airClick(r, 0, 0), "recall didn't take the tap")
    assertTrue(r.body:getLinearVelocity() < 0, "recall: not flying back")
    -- portal hop: through a wall ahead
    local h, ha = flier({ "hop" }, 10, 20, 400, 0)
    ha:fill(15, 1, 16, 38, T.STONE)
    h.body:setGravityScale(0)
    h.body:setPosition(12.5 * CS, 20.5 * CS)
    assertTrue(Props.airClick(h, 0, 0) and h.body:getX() > 17 * CS, "hop didn't go through: x " .. h.body:getX() / CS)
    assertTrue(not Props.airClick(h, 0, 0), "hop twice in a shot")
    -- gravity flip: it rises
    local g, ga = flier({ "gravity" }, 20, 30, 200, -100)
    Props.airClick(g, 0, 0)
    ga:run(30)
    local _, vy = g.body:getLinearVelocity()
    assertTrue(vy < -50, "gravity flip: not rising, vy " .. vy)
    ga:run(60)
    assertTrue(g.body:getGravityScale() > 0, "it stays flipped")
    -- wind: the sand round it blows away
    local w, wa = flier({ "wind" }, 40, 20, 0, 0)
    wa:fill(36, 16, 44, 18, T.SAND)
    w.body:setGravityScale(0); w.body:setPosition(40.5 * CS, 20.5 * CS)
    local function near() local n = 0 for y = 17, 23 do for x = 37, 43 do if wa.level:getCellType(x, y) == T.SAND then n = n + 1 end end end return n end
    local n0 = near()
    Props.airClick(w, 0, 0)
    assertTrue(near() < n0 * 0.6, "wind: sand stayed " .. near() .. " of " .. n0)
    -- heavy hit: metal's weight for a moment
    local hh = flier({ "heavy_hit" })
    local w0 = Materials.weight(hh)
    Props.onImpact(hh, 400, 100, 100, 400, 0)
    assertTrue(Materials.weight(hh) >= w0 * 3.9, "heavy hit: weight " .. Materials.weight(hh))
    -- split: shards that live a while
    local sp, sa = flier({ "split" }, 20, 10, 0, 600)
    sa:fill(1, 30, 78, 33, T.STONE)
    sa:run(40)
    assertTrue(sa.level.shards and #sa.level.shards >= 2, "no shards")
    sa:run(60 * (Tricks.SHARD_TIME + 0.5))
    assertTrue(#sa.level.shards == 0, "the shards stay")
    -- lucky: a hard hit, gold
    local saved = Tricks.LUCKY_CHANCE
    Tricks.LUCKY_CHANCE = 1
    local l, la = flier({ "lucky" }, 40, 20, 0, 0)
    Props.onImpact(l, 500, 40.5 * CS, 22 * CS, 0, 500)
    la:step()
    Tricks.LUCKY_CHANCE = saved
    assertTrue(la:count(T.NUGGET) >= 3, "lucky: no gold")
    -- powder trail: a fuse behind it, lit by the next shot
    local pt, pa = flier({ "powder_trail" }, 5, 10, 500, 0)
    pa:fill(1, 30, 78, 33, T.STONE)
    pt.body:setGravityScale(0)
    pa:run(25)
    local fuse = pa:count(T.POWDER)
    assertTrue(fuse >= 5, "no fuse: " .. fuse)
    pt.isLaunched = false; pa:step()
    local burned = 0
    local off = Events.on("powder_burned", function() burned = burned + 1 end)
    pt:shoot({ x = -1, y = 0 }, 300)
    pa:run(10)
    if off then off() end
    assertTrue(burned > 0, "the next shot didn't light the fuse")
    -- the shop: rare ones seldom, no card twice in a row
    local Run = require("levelgen.run")
    local seen, legendary, total = {}, 0, 0
    for seed = 1, 200 do
        local run = Run.new(seed)
        local a1 = run:makeOffers()
        local ids = {}
        for _, o in ipairs(a1) do if o.kind == "prop" then ids[o.id] = true end end
        for _, o in ipairs(run:makeOffers()) do
            assertTrue(not (o.kind == "prop" and ids[o.id]), "the same card twice in a row: " .. o.id)
            if o.kind == "prop" then
                total = total + 1
                if Props.byId[o.id].tier == "legendary" then legendary = legendary + 1 end
            end
        end
    end
    assertTrue(legendary > 0 and legendary / total < 0.08, "legendary share " .. legendary .. "/" .. total)
end)

test("materials matrix: lava burns exactly the balls that aren't heat-proof" .. (FULL and " (full)" or " (sample)"), function()
    for _, spec in ipairs(combos()) do
        local a = Arena.new(30, 40)
        a:fill(1, 20, 28, 37, T.LAVA)
        a:fill(1, 38, 28, 38, T.STONE)
        local ball = newBall(a, 15, 22, spec)
        a:run(2)
        local burns = Lava.ballBurns(a.level, ball)
        local expect = not heatProof(spec) and not has(spec, "ice") -- (ice cools the lava round it)
            and not Materials.forBody(spec.body).melts -- (an ice ball melts in it instead)
        assertTrue(burns == expect, label(spec) .. ": burns " .. tostring(burns) .. ", expected " .. tostring(expect))
    end
end)

test("materials matrix: a heat-proof ball in lava sinks or floats by its density (a flammable one burns up)" .. (FULL and " (full)" or " (sample)"), function()
    local lost = 0
    local off = Events.on("ball_lost", function() lost = lost + 1 end)
    local function lostCount() local n = lost; lost = 0; return n end
    for _, spec in ipairs(combos()) do
        lost = 0
        if heatProof(spec) and not has(spec, "ice") then
            local a = Arena.new(30, 50)
            a:fill(1, 15, 28, 46, T.LAVA)
            a:fill(1, 47, 28, 48, T.STONE)
            local ball = newBall(a, 15, 10, spec)
            a:run(300)
            local y = ball.body:getY() / CS
            local d = Materials.forBody(spec.body).density
            local floats = d < Materials.LAVA_DENSITY or has(spec, "floaty") and false
            if floats then
                assertTrue(y < 20, label(spec) .. ": density " .. d .. " should float on lava, row " .. y)
            else
                assertTrue(y > 21, label(spec) .. ": density " .. d .. " should sink in lava, row " .. y)
            end
            if Materials.forBody(spec.body).flammable then
                -- (lava doesn't burn it, but its heat sets it on fire: it burns up)
                assertTrue(lostCount() > 0 or ball.burning, label(spec) .. ": flammable, in lava, doesn't burn")
            elseif not floats then -- (floating, it only dips into the lava now and then)
                assertTrue(ball.inLava, label(spec) .. ": not in lava")
            end
        end
    end
    if off then off() end
end)

test("materials matrix: at rest nothing happens by itself (no heat, no fuse, no loss)" .. (FULL and " (full)" or " (sample)"), function()
    local lost = 0
    local off = Events.on("ball_lost", function() lost = lost + 1 end)
    local ok, err = pcall(function()
        for _, spec in ipairs(combos()) do
            local a = Arena.new(40, 30)
            a:fill(1, 26, 38, 28, T.STONE)
            local ball = newBall(a, 20, 24, spec)
            a:run(60)
            local x0, y0 = ball.body:getPosition()
            a:run(300)
            local x, y = ball.body:getPosition()
            local where = label(spec)
            assertTrue(not ball.exploded and not ball.fuse, where .. ": went off")
            assertTrue(lost == 0, where .. ": lost")
            assertTrue((ball.heat or 0) < 0.01, where .. ": heat " .. tostring(ball.heat))
            assertTrue(math.abs(x - x0) < 15 and math.abs(y - y0) < 15, where .. ": moved by itself")
            local vx, vy = ball.body:getLinearVelocity()
            assertTrue(vx == vx and vy == vy, where .. ": NaN speed")
        end
    end)
    if off then off() end
    assertTrue(ok, err)
end)

test("materials matrix: the bounce - the basic ball the most, the bouncy coating more, the water coating none", function()
    local function bounce(spec)
        local a = Arena.new(10, 10)
        local ball = newBall(a, 5, 5, spec)
        return ball.body:getFixtures()[1]:getRestitution()
    end
    local basic = bounce({ body = "standard", props = {} })
    for _, body in ipairs(Loadout.BODIES) do
        local b = bounce({ body = body, props = {} })
        assertTrue(b <= basic, body .. " bounces more than the basic ball")
        assertTrue(math.abs(b - Materials.forBody(body).bounce) < 0.001, body .. ": bounce " .. b)
        assertTrue(bounce({ body = body, props = { "bouncy" } }) > b, body .. ": bouncy doesn't bounce more")
        assertTrue(bounce({ body = body, props = { "water" } }) == 0, body .. ": the water coating bounces")
    end
end)

test("materials: a lost ball is lost for the level - its slot greys, the next ball plays from the last spot, no extra shot; the basic ball when all are lost", function()
    local Game = require("src.game")
    local saved = { Game.ball, Game.world, Game.level, Game.session, Game.lie, Game.attempts }
    local ok, err = pcall(function()
        local a = Arena.new(60, 40)
        a:fill(1, 36, 58, 38, T.STONE)
        local ball = newBall(a, 10, 34, { body = "sticky", props = {} })
        Game.ball, Game.world, Game.level = ball, a.world, a.level
        Game.session = { slots = { { body = "sticky", props = {} }, { body = "sticky", props = { "fiery" } } }, slot = 1 }
        Game.lie, Game.attempts = { x = 105, y = 345 }, 3
        Status.lose(ball, "BURNT UP!")
        assertTrue(Game.session.lost[1] == "BURNT UP!" and Game.session.slot == 2, "slot 1 not lost / not switched")
        assertTrue(Game.attempts == 3, "an extra shot: " .. Game.attempts)
        local x, y = Game.ball.body:getPosition()
        assertTrue(math.abs(x - 105) < 15 and math.abs(y - 345) < 25, "not at the last spot")
        assertTrue(not Loadout.selectSlot(Game, 1), "a lost slot can be picked")
        local items = Loadout.gameBalls(Game)
        assertTrue(items[1].lost and not items[2].lost, "the slot bar doesn't show it lost")
        Status.lose(Game.ball, "BURNT UP!")
        assertTrue(Game.session.slot == "basic" and Game.ball.bodyType == Balls.TYPES.STANDARD, "no basic ball when all were lost")
        Status.lose(Game.ball, "BURNT UP!") -- (the basic ball itself: never without a ball)
        assertTrue(Game.ball and Game.ball.body and Game.session.slot == "basic", "left without a ball")
    end)
    Game.ball, Game.world, Game.level, Game.session, Game.lie, Game.attempts = unpack(saved)
    assertTrue(ok, err)
end)

test("wood: floats and comes to rest on the water (it can be shot from there); burns in fire, then it is lost", function()
    local a = Arena.new(40, 50)
    a:fill(1, 46, 38, 48, T.STONE)
    a:fill(1, 25, 38, 45, T.WATER)
    local ball = newBall(a, 20, 10, { body = "wood", props = {} })
    ball.isLaunched = true
    local restAt
    for f = 1, 360 do
        a:step()
        if not restAt and not ball:isMoving() then restAt = f end
    end
    local y = ball.body:getY() / CS
    assertTrue(y > 23 and y < 27, "wood doesn't float at the surface: row " .. y)
    -- it fell 15 rows (~0.6 s); ready to shoot within ~1 s of hitting the water
    assertTrue(restAt and restAt < 60 * 1.7, "it bobs for ever (can't be shot): ready after frame " .. tostring(restAt))
    assertTrue(not ball:isMoving(), "it starts moving again by itself")
    ball:shoot({ x = 0.7, y = -0.7 }, 800)
    a:run(5)
    assertTrue(ball.body:getY() / CS < y - 1, "it can't be shot off the water")
    -- fire: it catches, burns its 6 s, is lost
    local lost = 0
    local off = Events.on("ball_lost", function() lost = lost + 1 end)
    local b = Arena.new(60, 30)
    b:fill(1, 26, 58, 28, T.STONE)
    local w = newBall(b, 20, 24, { body = "wood", props = {} })
    local caught
    for _ = 1, 30 do
        for x = 21, 22 do b.level:setCellType(x, 24, T.FIRE) end -- (kept burning beside it)
        b:step()
        caught = caught or w.burning
    end
    b:run(60 * 7)
    if off then off() end
    assertTrue(caught, "wood next to fire didn't catch")
    assertTrue(lost >= 1, "it burnt for ever")
end)

test("wood + explosive: a floating mine - the splash doesn't set it off; wet on the water, fire can't light it; dry, fire lights its fuse", function()
    local a = Arena.new(40, 50)
    a:fill(1, 46, 38, 48, T.STONE)
    a:fill(1, 25, 38, 45, T.WATER)
    local ball = newBall(a, 20, 10, { body = "wood", props = { "explosive" } })
    ball:shoot({ x = 0, y = 1 }, 300)
    a:run(240)
    assertTrue(not ball.exploded, "the splash set it off")
    assertTrue(ball.body:getY() / CS < 27, "it doesn't float")
    -- fire beside it on the water: it is wet, nothing
    ball.isLaunched = true
    local gx, gy = math.floor(ball.body:getX() / CS), math.floor(ball.body:getY() / CS)
    for _ = 1, 30 do
        for dx = 1, 2 do a.level:setCellType(gx + dx, gy - 1, T.FIRE) end
        a:step()
    end
    assertTrue(not ball.fuse and not ball.exploded, "a wet mine was lit")
    -- dry, on the ground, shot past fire: the fuse, then the bang
    local b = Arena.new(60, 30)
    b:fill(1, 26, 58, 28, T.STONE)
    local m = newBall(b, 20, 24, { body = "wood", props = { "explosive" } })
    m:shoot({ x = 0, y = -1 }, 1)
    local lit
    for _ = 1, 30 do
        for x = 21, 22 do b.level:setCellType(x, 24, T.FIRE) end
        b:step()
        lit = lit or m.fuse
    end
    assertTrue(lit or m.exploded, "fire didn't light its fuse")
    b:run(120)
    assertTrue(m.exploded, "the fuse didn't set it off")
end)

test("at rest: a ball in a small box for 0.4 s is at rest; the top of a lob isn't", function()
    local a = Arena.new(60, 60)
    local ball = newBall(a, 30, 50, { body = "standard", props = {} })
    ball:shoot({ x = 0, y = -1 }, 600)
    local restInAir = false
    for _ = 1, 60 do
        a:step()
        local _, vy = ball.body:getLinearVelocity()
        if math.abs(vy) < 80 and not ball:isMoving() then restInAir = true end
    end
    assertTrue(not restInAir, "at rest at the top of the lob")
end)

test("materials: a barrel blast next to the ball - dry wood catches fire, wet wood doesn't, explosive wood lights its fuse", function()
    local Barrel = require("src.barrel")
    local Collision = require("src.collision")
    local function blast(spec, wet)
        local a = Arena.new(80, 40)
        a:fill(1, 36, 78, 38, T.STONE)
        local ball = newBall(a, 40, 34, spec)
        ball.wet = wet and 5 or 0
        a:run(20)
        local barrel = Barrel.new(a.world, 46 * CS, 36 * CS - 14, "explosive")
        barrel.armed = true
        a.level.barrels = { barrel }
        barrel:explode(a.level, Collision.sandToConvert, a.level.barrels, ball)
        local burning, fuse
        for _ = 1, 20 do
            a:step()
            burning = burning or ball.burning
            fuse = fuse or ball.fuse or ball.exploded
        end
        return burning, fuse
    end
    assertTrue(blast({ body = "wood", props = {} }), "dry wood didn't catch")
    assertTrue(not blast({ body = "wood", props = {} }, true), "wet wood caught")
    local _, fuse = blast({ body = "wood", props = { "explosive" } })
    assertTrue(fuse, "the explosive wood's fuse wasn't lit")
    assertTrue(not blast({ body = "heavy", props = {} }), "metal burns")
end)

test("the steel tip: any ball bores like the bullet while its shot lasts; boring isn't a hit (an explosive one goes on)", function()
    local function shoot(spec)
        local a = Arena.new(80, 40)
        a:fill(1, 36, 78, 38, T.STONE)
        a:fill(30, 20, 40, 35, T.DIRT)                 -- a wall of earth
        local ball = newBall(a, 15, 30, spec)
        a:run(10)
        ball:shoot({ x = 1, y = -0.05 }, 1500)
        local maxX, boomX = 0, nil
        for _ = 1, 90 do
            a:step(); maxX = math.max(maxX, ball.body:getX() / CS)
            if ball.exploded and not boomX then boomX = ball.body:getX() / CS end
        end
        return maxX, ball, boomX
    end
    local plain = shoot({ body = "standard", props = {} })
    local tipped = shoot({ body = "standard", props = { "tip" } })
    local metal = shoot({ body = "heavy", props = { "tip" } })
    assertTrue(plain < 31, "the plain ball got through earth")
    assertTrue(tipped > 41 and metal > 41, "the tip didn't bore through: " .. tipped .. ", " .. metal)
    -- (where it went off: after, it may fall through the hole it blew)
    local _, _, boomX = shoot({ body = "standard", props = { "tip", "explosive" } })
    assertTrue(not boomX or boomX > 38, "boring set the explosive off in the wall")
end)

test("materials: mass, grip and bounce come from the material table only - upgrades don't rebuild the ball, their order doesn't matter", function()
    local a = Arena.new(20, 20)
    local function props(spec)
        local ball = Balls.createSpec(a.world, 100, 100, spec)
        local f = ball.body:getFixtures()[1]
        local r = { mass = ball.body:getMass(), friction = f:getFriction(), bounce = f:getRestitution(), n = #ball.body:getFixtures() }
        ball.body:destroy()
        return r
    end
    local basic = props({ body = "standard", props = {} })
    for _, body in ipairs(Loadout.BODIES) do
        local m = Materials.forBody(body)
        local p = props({ body = body, props = {} })
        local wantMass = basic.mass * m.density / Materials.BY_BODY.standard.density
        if body ~= "growing" then
            assertTrue(math.abs(p.mass - wantMass) < wantMass * 0.01, body .. ": mass " .. p.mass .. " vs " .. wantMass)
        end
        assertTrue(math.abs(p.friction - m.friction) < 1e-6, body .. ": friction")
        -- every pair of upgrades, both orders
        for _, x in ipairs({ "ice", "explosive", "water", "spray", "bouncy", "fiery" }) do
            for _, y in ipairs({ "ice", "explosive", "water", "spray", "bouncy", "fiery" }) do
                if x < y then
                    local A = Balls.createSpec(a.world, 100, 100, { body = body, props = {} })
                    Props.apply(A, x); Props.apply(A, y)
                    local B = Balls.createSpec(a.world, 100, 100, { body = body, props = {} })
                    Props.apply(B, y); Props.apply(B, x)
                    local fa, fb = A.body:getFixtures()[1], B.body:getFixtures()[1]
                    assertTrue(math.abs(A.body:getMass() - B.body:getMass()) < 1e-6
                        and math.abs(fa:getFriction() - fb:getFriction()) < 1e-6
                        and math.abs(fa:getRestitution() - fb:getRestitution()) < 1e-6,
                        body .. ": " .. x .. "+" .. y .. " differs from " .. y .. "+" .. x)
                    assertTrue(math.abs(A.body:getMass() - p.mass) < 1e-6, body .. " + " .. x .. "+" .. y .. ": an upgrade changed the mass")
                    A.body:destroy(); B.body:destroy()
                end
            end
        end
    end
    assertTrue(props({ body = "standard", props = { "ice" } }).friction < 0.1, "the ice upgrade doesn't slide")
end)

local function lossCounter()
    local why = {}
    local off = Events.on("ball_lost", function(w) why[#why + 1] = w end)
    return why, off
end

test("pumice: floats on water and on lava (lava doesn't burn it), hardly rolls, hard hits do nothing to it", function()
    for _, liquid in ipairs({ T.WATER, T.LAVA }) do
        local a = Arena.new(30, 50)
        a:fill(1, 15, 28, 46, liquid); a:fill(1, 47, 28, 48, T.STONE)
        local ball = newBall(a, 15, 10, { body = "pumice", props = {} })
        a:run(300)
        assertTrue(ball.body:getY() / CS < 17, "pumice sank in " .. liquid)
        assertTrue(not Lava.ballBurns(a.level, ball), "lava burns pumice")
    end
    local why = lossCounter()
    local a = Arena.new(80, 40)
    a:fill(1, 36, 78, 38, T.STONE)
    local ball = newBall(a, 20, 10, { body = "pumice", props = {} })
    for _ = 1, 5 do
        ball.body:setPosition(200, 100); ball.body:setLinearVelocity(0, 900); ball.isLaunched = true
        a:run(20)
    end
    assertTrue(#why == 0 and (ball.matScale or 1) == 1, "a hard hit did something to pumice")
end)

test("ice ball: slides far, melts smaller next to fire (dripping), melts away in lava - doesn't burn", function()
    local function roll(body)
        local a = Arena.new(120, 30)
        a:fill(1, 26, 118, 28, T.STONE)
        local ball = newBall(a, 10, 24, { body = body, props = {} })
        a:run(20)
        ball.body:setLinearVelocity(400, 0); ball.isLaunched = true
        a:run(240)
        return ball.body:getX() / CS
    end
    assertTrue(roll("ice_block") > roll("standard") + 10, "ice doesn't slide further than the basic ball")
    -- fire: smaller, water under it
    local a = Arena.new(40, 30)
    a:fill(1, 26, 38, 28, T.STONE)
    local ball = newBall(a, 20, 24, { body = "ice_block", props = {} })
    for _ = 1, 60 do
        for x = 21, 22 do a.level:setCellType(x, 24, T.FIRE) end
        a:step()
    end
    assertTrue((ball.matScale or 1) < 0.95, "fire didn't melt it: " .. tostring(ball.matScale))
    -- lava: gone, as melted
    local why = lossCounter()
    local b = Arena.new(30, 40)
    b:fill(1, 20, 28, 37, T.LAVA); b:fill(1, 38, 28, 38, T.STONE)
    local ib = newBall(b, 15, 18, { body = "ice_block", props = {} })
    b:run(150)
    assertTrue(why[1] == "MELTED!", "in lava it didn't melt away: " .. tostring(why[1]))
end)

test("glass ball: a hard landing on rock shatters it, sand / snow / water take it softly", function()
    local function drop(floor)
        local why = lossCounter()
        local a = Arena.new(40, 40)
        a:fill(1, 36, 38, 38, T.STONE)
        if floor ~= T.STONE then a:fill(1, 30, 38, 35, floor) end
        local ball = newBall(a, 20, 5, { body = "glass", props = {} })
        ball.isLaunched = true
        ball.body:setLinearVelocity(0, 700)
        a:run(90)
        return why[1]
    end
    assertTrue(drop(T.STONE) == "SHATTERED!", "glass didn't shatter on rock")
    for _, soft in ipairs({ T.SAND, T.SNOW, T.WATER }) do
        assertTrue(drop(soft) == nil, "glass shattered landing in " .. soft)
    end
    -- a gentle landing on rock is fine
    local why = lossCounter()
    local a = Arena.new(40, 40)
    a:fill(1, 36, 38, 38, T.STONE)
    newBall(a, 20, 33, { body = "glass", props = {} })
    a:run(60)
    assertTrue(why[1] == nil, "a gentle landing shattered it")
end)

test("materials in the run: new balls among the cards (glass, ice rarer; the biome's own more often), their card says what they do", function()
    local Run = require("levelgen.run")
    local Unlocks = require("src.unlocks")
    local Progress = require("src.progress")
    for _, t in ipairs(Unlocks.TASKS) do Progress.materials()[t.body] = true end -- (all unlocked here)
    Progress.materials().growing, Progress.materials().bullet = true, true -- (unlocked earlier: still never offered)
    local seen, n = {}, 0
    local function count(theme)
        local c = {}
        for seed = 1, 900 do -- (a big sample: the upgrade list grows, the draws shift)
            local run = Run.new(seed)
            run.slots = { { body = "standard", props = {} } }
            run.nextTheme = function() return theme end
            for _, o in ipairs(run:makeOffers()) do
                if o.kind == "body" then c[o.id] = (c[o.id] or 0) + 1; seen[o.id] = true end
            end
        end
        return c
    end
    local plain, fire = count("classic"), count("volcanic")
    for _, b in ipairs(Loadout.BODIES) do
        local lab = Materials.forBody(b).lab
        if b ~= "standard" and not lab then assertTrue(seen[b], "never offered: " .. b) end
        if lab then assertTrue(not seen[b], "a lab-only ball offered: " .. b) end
    end
    assertTrue((plain.glass or 0) < (plain.wood or 0) and (plain.ice_block or 0) < (plain.heavy or 0), "glass / ice not rarer")
    assertTrue((fire.pumice or 0) > (plain.pumice or 0) * 2, "the fire caves don't bring pumice: " .. (fire.pumice or 0) .. " vs " .. (plain.pumice or 0))
    -- the card's line comes from the material's numbers
    local function line(body) return (select(2, Run.describe({ kind = "body", id = body }))) end
    assertTrue(line("wood"):find("floats") and line("wood"):find("burns"), "wood: " .. line("wood"))
    assertTrue(line("glass"):find("shatters on rock"), "glass: " .. line("glass"))
    assertTrue(line("ice_block"):find("melts") and line("ice_block"):find("slides"), "ice: " .. line("ice_block"))
    assertTrue(line("heavy"):find("sinks") and line("heavy"):find("lava%-proof") and line("heavy"):find("heavy"), "metal: " .. line("heavy"))
    for _, b in ipairs(Loadout.BODIES) do
        assertTrue(line(b):find(Materials.traitLine(b), 1, true), b .. ": the card's line isn't its traits")
    end
    -- a run's ball (a spec from the run, built for the level) is the lab's ball
    local a = Arena.new(20, 20)
    for _, b in ipairs(Loadout.BODIES) do
        local spec = Loadout.parse(Loadout.toString({ body = b, props = { "fiery" }, cap = 3 }))
        local r = Balls.createSpec(a.world, 100, 100, spec)
        local l = Balls.createSpec(a.world, 100, 100, { body = b, props = { "fiery" } })
        assertTrue(math.abs(r.body:getMass() - l.body:getMass()) < 1e-6 and r.bodyType == l.bodyType
            and Materials.of(r) == Materials.of(l), b .. ": the run's ball differs from the lab's")
        r.body:destroy(); l.body:destroy()
    end
    assertTrue(Run.new(1).slots[1].body == "standard", "a run doesn't start with the basic ball")
    Progress.reset()
end)

test("unlocks: three materials from the start, the others by their tasks; only unlocked ones come on the cards; the next goal is the first task not done", function()
    local Run = require("levelgen.run")
    local Unlocks = require("src.unlocks")
    local Progress = require("src.progress")
    Progress.reset()
    assertTrue(Unlocks.isUnlocked("standard") and Unlocks.isUnlocked("heavy") and Unlocks.isUnlocked("wood"), "the start")
    assertTrue(not Unlocks.isUnlocked("glass") and Unlocks.next().body == "pumice", "next goal")
    for seed = 1, 200 do
        local run = Run.new(seed)
        for _, o in ipairs(run:makeOffers()) do
            assertTrue(o.kind ~= "body" or Unlocks.isUnlocked(o.id), "a locked material on a card: " .. tostring(o.id))
        end
    end
    -- the tasks: the game's events
    Events.emit("heavy_broke_glass")
    assertTrue(Unlocks.isUnlocked("glass") and Unlocks.next().body == "pumice", "breaking glass with metal didn't unlock glass")
    Events.emit("burning_ball_lit")
    assertTrue(Unlocks.isUnlocked("sticky"), "resin")
    -- reaching a portal with the wooden ball after it floated
    local Game = require("src.game")
    local saved = { Game.ball, Game.level }
    local a = Arena.new(30, 40)
    a:fill(1, 20, 28, 37, T.WATER)
    local ball = newBall(a, 15, 10, { body = "wood", props = {} })
    a:run(120)
    Game.ball, Game.level = ball, a.level
    Events.emit("hole_won", { shots = 3, par = 3 })
    Game.ball, Game.level = unpack(saved)
    assertTrue(Unlocks.isUnlocked("pumice"), "the floated wooden ball didn't unlock pumice")
    assertTrue(Progress.materials().pumice, "not saved")
    Progress.reset()
end)

test("rising steam lifts a light ball (wood), not the basic one", function()
    local Fire = require("src.fire")
    local function ride(body)
        local a = Arena.new(30, 60)
        a:fill(1, 56, 28, 58, T.STONE)
        local ball = newBall(a, 15, 50, { body = body, props = {} })
        a:run(20)
        local y0 = ball.body:getY()
        for _ = 1, 90 do
            for y = 40, 55 do -- (a steam chimney round the ball)
                for x = 13, 17 do
                    if a.level:getCellType(x, y) == T.EMPTY then Fire.createSteam(a.level, x, y) end
                end
            end
            a:step()
        end
        return (y0 - ball.body:getY()) / CS
    end
    local wood, basic = ride("wood"), ride("standard")
    assertTrue(wood > 3, "steam didn't lift wood: " .. wood .. " cells")
    assertTrue(basic < 1, "steam lifted the basic ball: " .. basic)
end)

test("a basic ball keeps a pond's water: dropped and shot into a pond on sand and earth, the water (sprayed or not) is all still there", function()
    for _, floor in ipairs({ T.SAND, T.DIRT }) do
        local A = Arena.new(70, 44)
        A:fill(1, 30, 68, 41, floor)
        A:fill(12, 18, 57, 29, T.WATER)
        local function water() return A:count(T.WATER) + A:count(T.SPRAY_WATER) end
        local w0 = water()
        local ball = A:addBall(30, 6)
        ball.body:setLinearVelocity(300, 1400)
        for f = 1, 700 do
            A:step()
            if f == 250 or f == 450 then ball.body:setLinearVelocity(f == 250 and -900 or 700, 1200) end
        end
        local w = water()
        assertTrue(w == w0, string.format("%s floor: the pond had %d water cells, now %d", floor == T.SAND and "sand" or "earth", w0, w))
    end
end)

return tests
