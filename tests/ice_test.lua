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

test("an icicle in the ice caves comes down when a ball flies under it; not for a ball lying still", function()
    local Icefall = require("src.icefall")
    local function scene()
        local a = Arena.new(60, 50)
        a:fill(1, 1, 58, 5, T.STONE)
        a:fill(1, 45, 58, 48, T.STONE)
        -- an icicle: 5 wide at the root (row 6), 9 long
        for r = 0, 8 do
            local half = math.max(0, math.floor(2.5 * (1 - r / 9) + 0.5))
            a:fill(30 - half, 6 + r, 30 + half, 6 + r, T.ICE)
        end
        a.level.icicles = Icefall.load({ { x0 = 28, x1 = 32, y = 6, tip = 14 } })
        return a
    end
    local function iceUp(a)
        local n = 0
        for y = 6, 14 do for x = 26, 34 do if a.level:getCellType(x, y) == T.ICE then n = n + 1 end end end
        return n
    end
    local a = scene()
    local n0 = iceUp(a)
    local ball = a:addBall(20, 25)
    ball.body:setGravityScale(0)
    ball.isLaunched = true
    ball.body:setLinearVelocity(300, 0)
    local Game = { level = a.level, ball = ball }
    for _ = 1, 120 do Icefall.update(Game, 1 / 60); a:step() end
    assertTrue(iceUp(a) < n0 * 0.3, "it still hangs: " .. iceUp(a) .. " of " .. n0)
    -- lying still under it: it stays
    local b = scene()
    local ball2 = b:addBall(30, 43)
    b:run(60)
    local G2 = { level = b.level, ball = ball2 }
    for _ = 1, 120 do Icefall.update(G2, 1 / 60); b:step() end
    assertTrue(iceUp(b) == n0, "it came down on a ball lying still")
end)

test("the fire caves: a lava pool on screen bubbles and bursts - blobs fly up and land as flames (not outside the fire caves)", function()
    local Eruption = require("src.eruption")
    local Camera = require("src.camera")
    local function scene(theme)
        local a = Arena.new(60, 40)
        a:fill(1, 32, 58, 38, T.STONE)
        a:fill(20, 30, 40, 31, T.LAVA)
        a:fill(19, 29, 19, 31, T.STONE); a:fill(41, 29, 41, 31, T.STONE)
        a.level.theme = theme
        Camera.x, Camera.y = 300, 250
        return a
    end
    local calm = Eruption.CALM
    Eruption.CALM = { 0.1, 0.2 }
    local a = scene("volcanic")
    local fires, Game = 0, { level = a.level }
    local Fire = require("src.fire")
    for _ = 1, 60 * 4 do
        Eruption.update(Game, 1 / 60); a:step()
        for _ in pairs(Fire.fireCells) do fires = fires + 1 end
    end
    local b = scene("classic")
    local quiet = 0
    for _ = 1, 60 * 4 do Eruption.update({ level = b.level }, 1 / 60); b:step() end
    for _ in pairs(Fire.fireCells) do quiet = quiet + 1 end
    Eruption.CALM = calm
    assertTrue(fires > 0, "no flames from the bursts")
    assertTrue(quiet == 0, "it burst outside the fire caves")
end)

test("the fire caves: a crust of rock over lava gives under a ball lying on it; rock on rock holds", function()
    local function crust(under)
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 38, T.STONE)
        a:fill(9, 25, 51, 29, T.STONE)
        a:fill(10, 26, 50, 29, under)
        a.level.theme = "volcanic"
        local ball = a:addBall(30, 23)
        a:run(60)
        return a, ball
    end
    local a, ball = crust(T.LAVA)
    lie(a, ball, 3)
    local broken = 0
    for x = 28, 32 do if a.level:getCellType(x, 25) ~= T.STONE then broken = broken + 1 end end
    assertTrue(broken >= 3, "the crust held (" .. broken .. " cells gone)")
    local b, ball2 = crust(T.STONE)
    assertTrue(lie(b, ball2, 3) < 25, "solid rock gave")
end)

test("the fire caves have geysers (steam cracks in open floors) and salamanders; other biomes not", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    local geysers, sal = 0, 0
    for seed = 1, 4 do
        local p = Run.holeParams(seed, 6, "dev", "volcanic")
        local r = Generator.generate(p)
        for _, v in ipairs(r.vents or {}) do if v.kind == "steam" then geysers = geysers + 1 end end
        for _, l in ipairs(r.lizards or {}) do if l.kind == "salamander" then sal = sal + 1 end end
    end
    assertTrue(geysers >= 6, geysers .. " geysers in 4 levels")
    assertTrue(sal >= 4, sal .. " salamanders in 4 levels")
    local r = Generator.generate(Run.holeParams(1, 6, "dev", "classic"))
    assertTrue(#(r.lizards or {}) == 0, "creatures of a biome in the plain caves")
end)

test("the bog: pools stand in the floors' dips, the mud lets out gas now and then, frogs sit about", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    local pools, frogs, logs = 0, 0, 0
    for seed = 1, 3 do
        local r = Generator.generate(Run.holeParams(seed, 6, "dev", "bog"))
        pools = pools + ((r.themeStats or {}).pools or 0)
        for _, l in ipairs(r.lizards or {}) do if l.kind == "frog" then frogs = frogs + 1 end end
        logs = logs + #(r.logs or {})
    end
    assertTrue(pools >= 150, pools .. " cells of pool water in 3 levels")
    assertTrue(frogs >= 3, frogs .. " frogs in 3 levels")
    assertTrue(logs >= 1, logs .. " logs in 3 levels")
    -- the mud breathes
    local Bog = require("src.bog")
    local Camera = require("src.camera")
    local a = Arena.new(60, 40)
    a:fill(1, 30, 58, 38, T.MUD)
    a:fill(1, 1, 58, 3, T.STONE)
    a.level.theme = "bog"
    Camera.x, Camera.y = 300, 200
    local every = Bog.PUFF_EVERY
    Bog.PUFF_EVERY = { 0.2, 0.3 }
    for _ = 1, 60 * 4 do Bog.update({ level = a.level }, 1 / 60); a:step() end
    Bog.PUFF_EVERY = every
    assertTrue(a:count(T.GAS) >= 5, a:count(T.GAS) .. " gas cells")
end)

test("the bog: a ball lying in deep mud sinks a few cells; in a shallow skin of mud it doesn't", function()
    local Bog = require("src.bog")
    local function scene(deep)
        local a = Arena.new(60, 40)
        a:fill(1, 33, 58, 38, T.STONE)
        a:fill(1, 33 - deep, 58, 32, T.MUD)
        a.level.theme = "bog"
        local ball = a:addBall(30, 33 - deep - 2)
        a:run(60)
        local _, y0 = a:ballCell()
        for _ = 1, 60 * 4 do Bog.update({ level = a.level, ball = ball }, 1 / 60); a:step() end
        local _, y1 = a:ballCell()
        return y1 - y0
    end
    assertTrue(scene(6) >= 2, "it didn't sink in deep mud")
    assertTrue(scene(1) == 0, "it sank in a skin of mud")
end)

test("the salt mine: the ceilings drip real water that eats into the salt floor; rats; the earth round the galleries is salt", function()
    local Drips = require("src.drips")
    local Camera = require("src.camera")
    local a = Arena.new(60, 40)
    a:fill(1, 1, 58, 8, T.STONE)
    a:fill(1, 30, 58, 38, T.SALT)
    a.level.theme = "salt"
    Camera.x, Camera.y = 300, 200
    local salt0 = a:count(T.SALT)
    local every = Drips.EVERY
    Drips.EVERY = { 0.05, 0.1 }
    for _ = 1, 60 * 6 do Drips.update({ level = a.level }, 1 / 60); a:step() end
    Drips.EVERY = every
    assertTrue(a:count(T.SALT) < salt0, "no salt eaten")
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    local rats, dirt, salt = 0, 0, 0
    for seed = 1, 3 do
        local r = Generator.generate(Run.holeParams(seed, 6, "dev", "salt"))
        for _, l in ipairs(r.lizards or {}) do if l.kind == "rat" then rats = rats + 1 end end
        for i = 1, #r.grid.cells do
            local t = r.grid.cells[i]
            if t == T.DIRT then dirt = dirt + 1 elseif t == T.SALT then salt = salt + 1 end
        end
    end
    assertTrue(rats >= 3, rats .. " rats in 3 levels")
    assertTrue(dirt < salt * 0.1, dirt .. " cells of earth, " .. salt .. " of salt in 3 salt levels")
end)

test("the glassworks: a hard hit rings - thin glass round it shatters, thick glass holds; not outside the glassworks", function()
    local Resonance = require("src.resonance")
    local Game = require("src.game")
    local function scene(theme)
        local a = Arena.new(60, 40)
        a:fill(1, 30, 58, 38, T.STONE)
        a:fill(34, 20, 34, 29, T.GLASS)     -- a pane, one thick
        a:fill(20, 20, 25, 25, T.GLASS)     -- a block, six thick
        a.level.theme = theme
        Game.level = a.level
        return a
    end
    for _, theme in ipairs({ "glass", "classic" }) do
        local a = scene(theme)
        local pane0, block0 = 10, 36
        Resonance.impact(nil, 900, 300, 280)
        for _ = 1, 30 do Resonance.update({ level = a.level }, 1 / 60); a:step() end
        local pane, block = 0, 0
        for y = 20, 29 do if a.level:getCellType(34, y) == T.GLASS then pane = pane + 1 end end
        for y = 20, 25 do for x = 20, 25 do if a.level:getCellType(x, y) == T.GLASS then block = block + 1 end end end
        if theme == "glass" then
            assertTrue(pane < pane0 / 2, "the pane held: " .. pane)
            assertTrue(block >= block0 - 12, "the block went: " .. block)
        else
            assertTrue(pane == pane0, "it rang outside the glassworks")
        end
    end
end)

test("the bog's logs float: a log on deep water stays at the surface", function()
    local Boulder = require("src.boulder")
    local a = Arena.new(60, 50)
    a:fill(1, 40, 58, 48, T.STONE)
    a:fill(5, 25, 55, 39, T.WATER)
    require("src.game").level = a.level
    local log = Boulder.log(a.level, 25, 24, 8)
    a.level.boulders = { log }
    a:run(60 * 4)
    local _, y = log.body:getPosition()
    assertTrue(y < 30 * 10, string.format("it sank to row %.1f", y / 10))
    assertTrue(y > 20 * 10, string.format("it flew up to row %.1f", y / 10))
end)

test("the plain caves' mushrooms: a ball coming down on a cap is thrown up again, higher", function()
    local Mushrooms = require("src.mushrooms")
    local a = Arena.new(60, 50)
    a:fill(1, 45, 58, 48, T.STONE)
    Mushrooms.load(a.level, { { x = 30, y = 45, w = 7, h = 6 } })
    local ball = a:addBall(30, 25)
    local Game = { level = a.level, ball = ball }
    local up = 0
    for _ = 1, 120 do
        a:step(); Mushrooms.update(Game, 1 / 60)
        local _, vy = ball.body:getLinearVelocity()
        up = math.max(up, -vy)
    end
    assertTrue(up >= Mushrooms.BOUNCE * 0.9, string.format("it went up at %.0f px/s at most", up))
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    local n = 0
    for seed = 1, 3 do n = n + #(Generator.generate(Run.holeParams(seed, 6, "dev", "classic")).mushrooms or {}) end
    assertTrue(n >= 4, n .. " mushrooms in 3 plain levels")
    assertTrue(#(Generator.generate(Run.holeParams(1, 6, "dev", "ice")).mushrooms or {}) == 0, "mushrooms in the ice")
end)

test("the ice caves: a wide frozen pond is broken open, ice floes float on it", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    local floes = 0
    for seed = 1, 4 do
        for _, lg in ipairs(Generator.generate(Run.holeParams(seed, 6, "dev", "ice")).logs or {}) do
            if lg.kind == "ice" then floes = floes + 1 end
        end
    end
    assertTrue(floes >= 1, floes .. " floes in 4 ice levels")
    local Boulder = require("src.boulder")
    local a = Arena.new(60, 50)
    a:fill(1, 40, 58, 48, T.STONE)
    a:fill(5, 25, 55, 39, T.WATER)
    require("src.game").level = a.level
    local floe = Boulder.log(a.level, 25, 24, 8, T.ICE)
    a.level.boulders = { floe }
    a:run(60 * 4)
    local _, y = floe.body:getPosition()
    assertTrue(y < 30 * 10 and y > 20 * 10, string.format("the floe at row %.1f", y / 10))
end)

local Rooms = require("levelgen.rooms")
local function roomArena(room, theme)
    local a = Arena.new(room.w, room.h, true)
    for y = 0, room.h - 1 do
        for x = 0, room.w - 1 do
            local t = room.grid:get(x, y)
            if t ~= T.EMPTY then a.level:setCellType(x, y, t) end
        end
    end
    a.level:wakeAll()
    a.level.theme = theme
    require("src.game").level = a.level
    return a
end

test("the furnace window (glassworks): a hard hit under it rings the pane and the lava pours into the trough", function()
    local Resonance = require("src.resonance")
    Rooms.setHeight(48)
    local room = Rooms.furnaceWindow(love.math.newRandomGenerator(3))
    Rooms.setHeight(40)
    local a = roomArena(room, "glass")
    a:run(30)
    local wx = room.furnace.x
    local function lavaLow()
        local n = 0
        for y = room.entry.y - 3, room.entry.y + 2 do for x = wx - 10, wx + 10 do if a.level:getCellType(x, y) == T.LAVA then n = n + 1 end end end
        return n
    end
    assertTrue(lavaLow() == 0, "lava down there from the start")
    -- a hard hit on the floor near it (the ring reaches the pane)
    local ceilY
    for y = room.entry.y - 1, 1, -1 do if a.level:getCellType(wx, y) == T.GLASS then ceilY = y; break end end
    Resonance.impact(nil, 900, (wx + 0.5) * 10, (ceilY + 6) * 10)
    for _ = 1, 60 * 4 do Resonance.update({ level = a.level }, 1 / 60); a:step() end
    assertTrue(lavaLow() > 5, "no lava came down (" .. lavaLow() .. ")")
end)

test("the glass bridge (glassworks): a ball rolled over it gently crosses; a hard hit near it shatters it, the furnace pours it again", function()
    local Resonance = require("src.resonance")
    local GlassBridge = require("src.glassbridge")
    Rooms.setHeight(48)
    local room = Rooms.glassBridge(love.math.newRandomGenerator(4))
    Rooms.setHeight(40)
    local a = roomArena(room, "glass")
    local br = room.glassBridge
    a.level.glassBridges = GlassBridge.load({ br })
    local function pane()
        local n = 0
        for x = br.x0, br.x1 do if a.level:getCellType(x, br.y) == T.GLASS then n = n + 1 end end
        return n
    end
    local full = br.x1 - br.x0 + 1
    assertTrue(pane() == full, "no whole pane: " .. pane() .. " of " .. full)
    -- rolled over gently
    local ball = a:addBall(br.x0 - 4, br.y - 2)
    a:run(30)
    local Game = { level = a.level, ball = ball }
    for _ = 1, 60 * 6 do
        local _, vy = ball.body:getLinearVelocity()
        ball.body:setLinearVelocity(150, vy) -- (kept rolling, gently)
        GlassBridge.update(Game, 1 / 60); Resonance.update(Game, 1 / 60); a:step()
    end
    local gx = a:ballCell()
    assertTrue(pane() == full and gx > br.x1, "it didn't cross whole: pane " .. pane() .. ", ball at " .. gx .. " (the far end " .. br.x1 .. ")")
    -- a hard hit near it: it rings and shatters
    ball.body:setPosition((br.x1 + 6) * 10, (br.y - 2) * 10)
    Resonance.impact(nil, 900, ((br.x0 + br.x1) / 2) * 10, (br.y - 3) * 10)
    for _ = 1, 30 do Resonance.update(Game, 1 / 60); a:step() end
    assertTrue(pane() < full / 2, "it didn't shatter: " .. pane() .. " of " .. full)
    -- the ball off it: in a few seconds it's poured again
    ball.body:setPosition((br.x1 + 8) * 10, (br.y - 2) * 10); ball.body:setLinearVelocity(0, 0)
    ball.body:setType("static") -- (lying on the far side)
    for _ = 1, 60 * 8 do GlassBridge.update(Game, 1 / 60); a:step() end
    local miss = {}
    for x = br.x0, br.x1 do local t = a.level:getCellType(x, br.y); if t ~= T.GLASS then miss[#miss + 1] = x .. ":" .. tostring(t) end end
    assertTrue(pane() == full, "not poured again: " .. pane() .. " of " .. full .. " " .. table.concat(miss, " ") .. " t " .. a.level.glassBridges[1].t)
end)

test("the mine cart (salt mine): knocked off the top it runs down the track and smashes the timber barricade", function()
    local Carts = require("src.carts")
    for seed = 1, 3 do
        Rooms.setHeight(48)
        local room = Rooms.mineCart(love.math.newRandomGenerator(seed))
        Rooms.setHeight(40)
        if seed == 2 then Rooms.mirror(room) end
        local a = roomArena(room, "salt")
        local c = room.carts[1]
        Carts.load(a.level, { { x = (c.x + 0.5) * 10, y = (c.y + 1) * 10 } })
        a:run(30)
        local cart = a.level.mineCarts[1]
        local dir = (seed == 2) and -1 or 1
        cart.body:applyLinearImpulse(dir * 160 * cart.body:getMass(), 0)
        local Game = { level = a.level }
        local maxv = 0
        for _ = 1, 60 * 8 do Carts.update(Game, 1 / 60); a:step(); maxv = math.max(maxv, math.abs((cart.body:getLinearVelocity()))) end
        -- a way through at the floor: the barricade's bottom 3 rows gone
        local left = 0
        for _, i in ipairs(room.gate.cells) do
            local x, y = (i - 1) % room.w, math.floor((i - 1) / room.w)
            if y >= room.exit.y - 3 and a.level:getCellType(x, y) == T.BEAM then left = left + 1 end
        end
        local cx, cy = cart.body:getPosition()
        assertTrue(left == 0, "seed " .. seed .. ": the barricade's foot stands: " .. left .. " cells (max " .. math.floor(maxv) .. " px/s, cart at " .. math.floor(cx / 10) .. "," .. math.floor(cy / 10) .. ", start " .. c.x .. "," .. c.y .. ", w " .. room.w .. ")")
    end
end)

test("the snow slope (ice caves): a ball running up it brings the cornice down the slope", function()
    local Avalanche = require("src.avalanche")
    Rooms.setHeight(48)
    local room = Rooms.snowSlope(love.math.newRandomGenerator(4))
    Rooms.setHeight(40)
    local a = roomArena(room, "ice")
    local av = room.avalanche
    local function snowIn(x0, x1)
        local n = 0
        for y = 0, room.h - 1 do for x = x0, x1 do if a.level:getCellType(x, y) == T.SNOW then n = n + 1 end end end
        return n
    end
    local top0, low0 = snowIn(av.snow.x0, av.snow.x1), snowIn(0, av.x1)
    a.level.avalanches = { { x0 = av.x0, x1 = av.x1, y0 = 0, y1 = room.h - 1, sx0 = av.snow.x0, sx1 = av.snow.x1, dir = av.dir } }
    local ball = a:addBall(av.x0 + 3, room.entry.y - 3)
    ball.isLaunched = true
    for _ = 1, 60 * 5 do Avalanche.update({ level = a.level, ball = ball }, 1 / 60); a:step() end
    assertTrue(a.level.avalanches[1].gone, "it didn't go")
    assertTrue(snowIn(av.snow.x0, av.snow.x1) < top0 * 0.5, "the cornice is still up")
    assertTrue(snowIn(0, av.x1) > low0, "no snow came down the slope")
end)

test("the hourglass (desert): a ball passing under it opens the plug and the sand pours onto the way", function()
    local Sinkhole = require("src.sinkhole")
    Rooms.setHeight(48)
    local room = Rooms.hourglass(love.math.newRandomGenerator(5))
    Rooms.setHeight(40)
    local a = roomArena(room, "desert")
    local sk = room.sink
    a:run(60)
    local function sandLow()
        local n = 0
        for y = sk.under + 1, sk.y - 1 do for x = sk.x0 - 6, sk.x1 + 6 do if a.level:getCellType(x, y) == T.SAND then n = n + 1 end end end
        return n
    end
    assertTrue(sandLow() == 0, "sand down there from the start")
    local plug = {}
    for _, li in ipairs(sk.plug) do plug[#plug + 1] = { x = (li - 1) % room.w, y = math.floor((li - 1) / room.w) } end
    a.level.sinks = Sinkhole.load({ { x0 = sk.x0, x1 = sk.x1, y = sk.y, plug = plug, under = sk.under } })
    local ball = a:addBall(sk.x0 - 6, sk.y - 2)
    ball.isLaunched = true
    local Game = { level = a.level, ball = ball }
    for f = 1, 60 * 4 do
        if f < 40 then ball.body:setLinearVelocity(300, 0) end
        Sinkhole.update(Game, 1 / 60); a:step()
    end
    assertTrue(a.level.sinks[1].open, "it didn't open")
    assertTrue(sandLow() > 30, "little sand came down: " .. sandLow())
end)

test("the salt bridge (salt mine): the crack over it drips and the drops wear the bridge through", function()
    local Drips = require("src.drips")
    Rooms.setHeight(48)
    local room = Rooms.saltBridge(love.math.newRandomGenerator(2))
    Rooms.setHeight(40)
    local a = roomArena(room, "salt")
    local br = room.bridge
    local function bridge()
        local n = 0
        for y = br.y, br.y + 1 do for x = br.x0, br.x1 do if a.level:getCellType(x, y) == T.SALT then n = n + 1 end end end
        return n
    end
    local b0 = bridge()
    a.level.drippers = room.drippers
    for _ = 1, 60 * 40 do Drips.update({ level = a.level }, 1 / 60); a:step() end
    assertTrue(bridge() < b0 - 2, "the bridge didn't wear: " .. bridge() .. " of " .. b0)
end)

return tests
