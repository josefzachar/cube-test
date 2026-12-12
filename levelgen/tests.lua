-- levelgen/tests.lua - Tests for the level generator (run by `love . --test`)

local Params = require("levelgen.params")
local Generator = require("levelgen.generator")
local Grid = require("levelgen.grid")
local Sim = require("levelgen.sim")
local Export = require("levelgen.export")
local json = require("src.json")
local T = require("src.cell_types").TYPES

local tests = {}
local function test(name, fn) table.insert(tests, { name = "levelgen: " .. name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

local function params(overrides)
    local p = Params.defaults()
    for k, v in pairs(overrides or {}) do p[k] = v end
    return p
end

local function reachable(grid, a, b)
    local dist = grid:distanceField({ { x = a.x, y = a.y } })
    return dist[b.y * grid.w + b.x + 1] ~= nil
end

test("same seed gives the same level", function()
    local p = params({ seed = 42 })
    local a, b = Generator.generate(p), Generator.generate(p)
    assertTrue(a.meta.archetype == b.meta.archetype, "archetype differs")
    for i = 1, #a.grid.cells do
        assertTrue(a.grid.cells[i] == b.grid.cells[i], "cell " .. i .. " differs")
    end
    assertTrue(a.start.x == b.start.x and a.start.y == b.start.y, "start differs")
end)

test("every archetype produces a playable layout", function()
    for _, arch in ipairs(require("levelgen.archetypes").LIST) do
        for seed = 1, 3 do
            local r = Generator.generate(params({ archetype = arch, seed = seed }))
            local where = arch .. " seed " .. seed
            local g = r.grid
            assertTrue(r.start and r.hole, where .. ": missing tee or hole")
            assertTrue(g:get(r.start.x, r.start.y) == T.EMPTY, where .. ": tee is not in the air")
            assertTrue(g:get(r.hole.x, r.hole.y) == T.WIN_HOLE, where .. ": hole cells missing")
            assertTrue(reachable(g, r.start, { x = r.hole.x, y = r.hole.y - 3 }), where .. ": hole not reachable")
            for x = 0, g.w - 1 do
                assertTrue(g:get(x, g.h - 1) == T.STONE and g:get(x, 0) == T.STONE, where .. ": border open")
            end
        end
    end
end)

test("gate blocks the route and enables the right ball", function()
    local found = 0
    for seed = 1, 6 do
        local r = Generator.generate(params({ seed = seed, gate = "ice wall", chests = 0 }))
        if r.gate then
            found = found + 1
            assertTrue(not reachable(r.grid, r.start, { x = r.hole.x, y = r.hole.y - 3 }),
                "seed " .. seed .. ": hole still reachable through the gate")
            assertTrue(r.balls[r.gateBall], "gate ball " .. tostring(r.gateBall) .. " not enabled")
        end
    end
    assertTrue(found >= 4, "gate placed in only " .. found .. "/6 levels")
end)

test("chests are reachable; the gate ball is found in a chest", function()
    local checked = 0
    for seed = 1, 6 do
        local r = Generator.generate(params({ seed = seed, chests = 2, gate = "ice wall",
                                              chestContent = "gate ball" }))
        local dist = r.grid:distanceField({ { x = r.start.x, y = r.start.y + 1 } })
        for _, c in ipairs(r.chests) do
            local gx, gy = math.floor(c.x / 10), math.floor(c.y / 10)
            assertTrue(dist[gy * r.grid.w + gx + 1], "seed " .. seed .. ": chest not reachable from the tee")
        end
        if r.gate and r.chests[1] then
            checked = checked + 1
            local ball = r.chests[1].ball
            local isSolver = false
            for _, b in ipairs(r.gate.solvers) do if b == ball then isSolver = true end end
            assertTrue(isSolver, "first chest holds " .. tostring(ball) .. ", which can't open the gate")
            assertTrue(not r.balls[ball], ball .. " must not be given from the start")
        end
    end
    assertTrue(checked >= 3, "gate + chest in only " .. checked .. "/6 levels")
end)

test("every gate type does what it says", function()
    for _, name in ipairs(Generator.GATE_ORDER) do
        local placed = 0
        for seed = 1, 6 do
            local r = Generator.generate(params({ seed = seed, archetype = "landscape", gate = name, chests = 0 }))
            if r.gate then
                placed = placed + 1
                local where = name .. " seed " .. seed
                local g = r.grid
                assertTrue(g:get(r.hole.x, r.hole.y) == T.WIN_HOLE, where .. ": hole missing")
                local def = Generator.GATES[name]
                if def.shape == "block" or def.shape == "bury" then
                    assertTrue(not reachable(g, r.start, { x = r.hole.x, y = r.hole.y - 3 }), where .. ": route not blocked")
                end
                if def.shape == "block" then
                    -- not even by digging through dirt and sand with the standard ball
                    local dist = g:distanceField({ { x = r.start.x, y = r.start.y } }, function(t)
                        return Grid.PASSABLE[t] or t == T.SAND or t == T.DIRT
                    end)
                    for _, o in ipairs(Generator.HOLE_PATTERN) do
                        assertTrue(not dist[(r.hole.y + o[2]) * g.w + r.hole.x + o[1] + 1], where .. ": hole can be dug to")
                    end
                elseif def.shape == "underwater" then
                    assertTrue(not r.gateBall, where .. ": underwater should not require a ball")
                end
                -- Lake / dune: the hole touches only water / sand (the lake
                -- hole also rests on the floor below its lowest cell)
                if def.shape == "underwater" or def.shape == "dune" then
                    local want = def.shape == "underwater" and T.WATER or T.SAND
                    local isHole = {}
                    for _, o in ipairs(Generator.HOLE_PATTERN) do isHole[(r.hole.y + o[2]) * g.w + r.hole.x + o[1]] = true end
                    for _, o in ipairs(Generator.HOLE_PATTERN) do
                        local hx, hy = r.hole.x + o[1], r.hole.y + o[2]
                        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                            local x, y = hx + d[1], hy + d[2]
                            local floor = def.shape == "underwater" and x == r.hole.x and y == r.hole.y + 3
                            if not isHole[y * g.w + x] and not floor then
                                assertTrue(g:get(x, y) == want, string.format("%s: cell %d,%d next to the hole is %d", where, x, y, g:get(x, y)))
                            end
                        end
                    end
                elseif def.shape == "pillar" then
                    assertTrue(g:get(r.hole.x, r.hole.y + 4) == T.STONE, where .. ": hole not on a pillar")
                end
            end
        end
        assertTrue(placed >= 3, name .. " placed in only " .. placed .. "/6 levels")
    end
end)

test("export can be loaded back", function()
    local r = Generator.generate(params({ seed = 7 }))
    local data = json.decode(Export.toJSON(r.grid, r, { name = "t" }))
    assertTrue(data.width == r.grid.w and data.height == r.grid.h, "size")
    assertTrue(data.startX == r.start.x and data.winHoleY == r.hole.y, "tee/hole")
    local n, expected = 0, 0
    for _, row in pairs(data.cells) do for _ in pairs(row) do n = n + 1 end end
    for i = 1, #r.grid.cells do if r.grid.cells[i] ~= T.EMPTY then expected = expected + 1 end end
    assertTrue(n == expected, "cell count " .. n .. " vs " .. expected)
end)

test("a simulated shot leaves the level unchanged", function()
    local r = Generator.generate(params({ seed = 3, archetype = "landscape" }))
    local sim = Sim.newWorld(r.grid, r)
    sim:settle(600)
    local before = sim:toGrid()
    local res = sim:shot({}, { ballType = 1, x = (r.start.x + 0.5) * 10, y = (r.start.y + 0.5) * 10,
                               angle = -math.pi / 4, power = 2000 })
    assertTrue(res.frames > 0, "shot did not run")
    local after = sim:toGrid()
    for i = 1, #before.cells do
        assertTrue(before.cells[i] == after.cells[i], "cell " .. i .. " changed")
    end
end)

test("exported level loads in the game (--play-level)", function()
    local r = Generator.generate(params({ seed = 11, archetype = "terraces", barrels = 2, boulders = 1 }))
    love.filesystem.write("levelgen_test_play.json", Export.toJSON(r.grid, r, { name = "test" }))
    require("levelgen.play").start(love.filesystem.getSaveDirectory() .. "/levelgen_test_play.json")
    local Game = require("src.game")
    assertTrue(Game.currentMode == Game.MODES.PLAY, "not in play mode")
    assertTrue(Game.level.width == r.grid.w and Game.level.height == r.grid.h, "level size")
    local bx, by = Game.ball.body:getPosition()
    assertTrue(math.abs(bx - r.start.x * 10) < 1 and math.abs(by - r.start.y * 10) < 1, "ball not at the tee")
    assertTrue(Game.level:getCellType(r.hole.x, r.hole.y) == T.WIN_HOLE, "hole missing")
    assertTrue(#Game.level.barrels == #r.barrels and #Game.level.boulders == #r.boulders, "objects missing")
    love.filesystem.remove("levelgen_test_play.json")
end)

---------------------------------------------------------------------------
-- Rooms and courses (levelgen/rooms.lua, levelgen/course.lua)
---------------------------------------------------------------------------

local Rooms = require("levelgen.rooms")
local Course = require("levelgen.course")

-- Is b reachable from a through air, water and sand, with the `open` cells
-- (indices) turned into air?
local function connected(grid, a, b, open)
    open = open or {}
    local saved = {}
    for _, i in ipairs(open) do saved[i] = grid.cells[i]; grid.cells[i] = T.EMPTY end
    local dist = grid:distanceField({ { x = a.x, y = a.y } }, function(t) return Grid.PASSABLE[t] or t == T.SAND end)
    for i, t in pairs(saved) do grid.cells[i] = t end
    return dist[b.y * grid.w + b.x + 1] ~= nil
end

local function closedRoom(room, where)
    local g = room.grid
    assertTrue(g.w == room.w and g.h == room.h, where .. ": size")
    -- border is rock except the openings
    for x = 0, g.w - 1 do
        assertTrue(g:isSolid(x, 0) and g:isSolid(x, g.h - 1), where .. ": top/bottom open")
    end
    local openings = {}
    for _, o in ipairs({ room.entry or false, room.exit or false }) do
        if o then
            o.side = o.side or (o == room.entry and "left" or "right")
            openings[#openings + 1] = o
        end
    end
    for y = 0, g.h - 1 do
        for _, x in ipairs({ 0, g.w - 1 }) do
            local open = false
            for _, o in ipairs(openings) do
                local ox = o.side == "left" and 0 or g.w - 1
                if ox == x and y > o.y - o.open - 1 and y < o.y then open = true end
            end
            assertTrue(g:isSolid(x, y) == not open, where .. ": wall at " .. x .. "," .. y)
        end
    end
    -- way through (gates opened)
    local function inside(o) return { x = o.side == "left" and 1 or g.w - 2, y = o.y - 1 } end
    local a = room.tee or inside(room.entry)
    local b = room.hole and { x = room.hole.x, y = room.hole.y - 3 } or inside(room.exit)
    local open = room.gate and room.gate.cells or {}
    assertTrue(connected(g, a, b, open), where .. ": no way through")
    if room.gate and not room.gate.soft then
        assertTrue(not connected(g, a, b), where .. ": the gate doesn't block the room")
    end
end

test("rooms: every room is a closed chamber joined only through its openings", function()
    for name, build in pairs(Rooms.ALL) do
        for seed = 1, 10 do
            Rooms.setHeight(seed % 2 == 0 and 40 or 55)
            Rooms.setOpenness((seed % 3) / 2)
            local rng = love.math.newRandomGenerator(seed)
            local room = build(rng, "bullet")
            if seed > 5 then Rooms.mirror(room) end
            closedRoom(room, name .. " seed " .. seed)
        end
    end
end)

test("rooms: stretched taller (Rooms.stretch) - still closed, joined through its openings, the way through open", function()
    local stretched, total = 0, 0
    for name, build in pairs(Rooms.ALL) do
        for seed = 1, 6 do
            Rooms.setHeight(seed % 2 == 0 and 40 or 55)
            Rooms.setOpenness((seed % 3) / 2)
            local rng = love.math.newRandomGenerator(seed)
            local room = build(rng, "bullet")
            local h = room.h
            total = total + 1
            if Rooms.stretch(room, rng, 6 + seed * 2) then
                stretched = stretched + 1
                assertTrue(room.h == h + 6 + seed * 2, name .. ": height")
            end
            if seed > 3 then Rooms.mirror(room) end
            closedRoom(room, name .. " stretched, seed " .. seed)
        end
    end
    assertTrue(stretched >= total * 0.55, "only " .. stretched .. " of " .. total .. " rooms stretched")
    Rooms.setHeight(40)
    Rooms.setOpenness(0.7)
end)

test("rooms: set pieces - the barrel reaches the tank's bottom, the chain reaches the wall, the vault holds a heap of gold", function()
    local Barrel = require("src.barrel")
    local R = Barrel.EXPLOSION_RADIUS
    for seed = 1, 12 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        for _, name in ipairs({ "dam", "sand hopper" }) do
            local room = Rooms.ALL[name](love.math.newRandomGenerator(seed))
            local b = room.barrels[1]
            local fill = name == "dam" and T.WATER or T.SAND
            -- the tank's bottom: the stone row right under its lowest filled cell above the barrel
            local found
            for x = b.x - 2, b.x + 8 do
                for y = b.y, 1, -1 do
                    if room.grid:get(x, y) == fill then
                        if math.sqrt((x - b.x) ^ 2 + (y + 2 - b.y) ^ 2) < R - 1 then found = true end
                        break
                    end
                end
            end
            assertTrue(found, name .. " seed " .. seed .. ": the blast doesn't reach the tank")
        end
        local chain = Rooms.ALL["barrel chain"](love.math.newRandomGenerator(seed))
        assertTrue(#chain.barrels >= 2, "chain: barrels " .. #chain.barrels)
        for i = 2, #chain.barrels do
            assertTrue(math.abs(chain.barrels[i].x - chain.barrels[i - 1].x) * 10 < Barrel.BLAST_RADIUS * 2, "chain: too far apart")
        end
        local vault = Rooms.ALL.vault(love.math.newRandomGenerator(seed))
        local gold, far = 0, false
        for i, t in ipairs(vault.grid.cells) do
            if t == T.NUGGET then
                gold = gold + 1
                if math.abs(math.floor((i - 1) / vault.w) - vault.barrels[1].y) >= R then far = true end
            end
        end
        assertTrue(gold >= 12 or (#vault.chests == 1 and gold >= 4), "vault: " .. gold .. " nuggets")
        assertTrue(not far, "vault: the barrel can't open it")
    end
end)

test("themes: desert sands the floors, ice freezes ponds, volcanic burns and makes lava puddles; holes vary", function()
    local Themes = require("levelgen.themes")
    local Course = require("levelgen.course")
    local function count(grid, t)
        local n = 0
        for i = 1, #grid.cells do if grid.cells[i] == t then n = n + 1 end end
        return n
    end
    for _, theme in ipairs({ "desert", "ice", "volcanic", "glass", "course", "bog", "salt" }) do
        local p = params({ archetype = "rooms", seed = 77, roomCount = 5, roomGates = 0, theme = theme })
        local r = Course.generate(p)
        assertTrue(r.theme == theme and r.themeStats, theme .. ": not applied")
        assertTrue(reachable(r.grid, r.start, { x = r.hole.x, y = r.hole.y - 3 }), theme .. ": no way to the hole")
        if theme == "desert" then assertTrue(r.themeStats.sand > 20, "desert sand " .. r.themeStats.sand) end
        if theme == "ice" then
            -- (the rock is glazed with ice already: few floors left to make icy)
            assertTrue(count(r.grid, T.ICE) > 100 and r.themeStats.snow > 20, "ice " .. count(r.grid, T.ICE) .. " snow " .. r.themeStats.snow)
        end
        if theme == "volcanic" then assertTrue(r.themeStats.burnt > 20 and count(r.grid, T.LAVA) > 0, "volcanic") end
        if theme == "glass" then
            -- the glassworks is glass: every face of rock round an open place
            -- is glass (bar the stonework a room keeps), no earth; cut square
            local faces, glassy = 0, 0
            local g = r.grid
            for y = 1, g.h - 2 do
                for x = 1, g.w - 2 do
                    local t = g:get(x, y)
                    if (t == T.STONE or t == T.GLASS) and g:get(x, y - 1) == T.EMPTY then
                        faces = faces + 1
                        if t == T.GLASS then glassy = glassy + 1 end
                    end
                end
            end
            assertTrue(glassy > faces * 0.75 and count(r.grid, T.DIRT) == 0, "glass floors " .. glassy .. "/" .. faces .. " dirt " .. count(r.grid, T.DIRT))
            assertTrue(r.geometric and r.geometric.cut > 100, "glass: not cut square")
            assertTrue(r.themeStats.pockets + r.themeStats.hollows > 0, "glass: no pockets under the floors")
        end
        if theme == "salt" then assertTrue(r.themeStats.salt > 50, "salt " .. r.themeStats.salt) end
        if theme == "bog" then
            assertTrue(r.themeStats.mud > 10 and r.themeStats.gas > 10, "bog mud " .. r.themeStats.mud .. " gas " .. r.themeStats.gas)
        end
        if theme == "course" then
            assertTrue(r.themeStats.turf > 30 and #r.carts <= 1 and #r.flags == 0, "course turf " .. r.themeStats.turf .. " carts " .. #r.carts .. " flags " .. #r.flags)
        end
    end
    -- holes go in stretches of 2 with one theme, the next stretch another
    local seen = {}
    for i = 2, 17, 2 do
        local a, a2, b = Themes.pick(5, i, 2, 2), Themes.pick(5, i + 1, 2, 2), Themes.pick(5, i + 2, 2, 2)
        assertTrue(a == a2, "a stretch changed its theme")
        assertTrue(a ~= b, "the same theme in the next stretch")
        seen[a] = true
    end
    -- and the view behind goes one step deeper per stretch
    local Run = require("levelgen.run")
    assertTrue(Run.depth(1, 6) == 0 and Run.depth(2, 6) == 0 and Run.depth(3, 6) == 0.5 and Run.depth(6, 6) == 1, "depth steps")
    assertTrue(Run.view(1, 8) == "surface" and Run.view(2, 8) == "surface" and Run.view(3, 8) == "dusk"
        and Run.view(5, 8) == "cave" and Run.view(8, 8) == "magma", "views of an 8-hole run")
    local n = 0
    for _ in pairs(seen) do n = n + 1 end
    assertTrue(n >= 3, "themes used " .. n)
end)

test("rooms: modifiers change plain rooms and keep the way through; holes vary their way down", function()
    local applied = {}
    for _, name in ipairs({ "corridor", "bunker", "cavern", "lake", "drop", "climb", "chasm" }) do
        for _, mod in ipairs({ "flooded", "sandCeiling", "boulders", "barrels" }) do
            for seed = 1, 4 do
                Rooms.setHeight(seed % 2 == 0 and 40 or 55)
                local rng = love.math.newRandomGenerator(seed)
                local room = Rooms.ALL[name](rng)
                local got = Rooms.modify(room, rng, seed == 3 and "volcanic" or nil, mod)
                if got then applied[mod] = (applied[mod] or 0) + 1 end
                local g = room.grid
                local a = { x = 1, y = room.entry.y - 1 }
                local b = { x = g.w - 2, y = room.exit.y - 1 }
                assertTrue(connected(g, a, b), name .. " + " .. mod .. " seed " .. seed .. ": no way through")
            end
        end
    end
    for _, mod in ipairs({ "flooded", "sandCeiling", "boulders", "barrels" }) do
        assertTrue((applied[mod] or 0) > 5, mod .. " hardly ever applies: " .. tostring(applied[mod]))
    end
    -- a course uses several kinds of ways down
    local Course = require("levelgen.course")
    local kinds = {}
    for seed = 1, 6 do
        local r = Course.generate(params({ archetype = "rooms", seed = seed, roomCount = 8, roomGates = 0, width = 120, modifiers = 0.5 }))
        for _, room in ipairs(r.rooms) do
            if room.name == "shaft" or room.name == "lake shaft" or room.name == "slide" or room.name == "drop cave" then kinds[room.name] = true end
        end
        assertTrue(reachable(r.grid, r.start, { x = r.hole.x, y = r.hole.y - 3 }), "seed " .. seed .. ": no way to the hole")
    end
    local n = 0
    for _ in pairs(kinds) do n = n + 1 end
    assertTrue(n >= 3, "ways down used: " .. n)
end)

test("rooms: the fork has two ways through, each one enough on its own", function()
    for seed = 1, 8 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        local room = Rooms.fork(love.math.newRandomGenerator(seed))
        local g = room.grid
        local a = { x = 1, y = room.entry.y - 1 }
        local b = { x = g.w - 2, y = room.exit.y - 1 }
        local mid = math.floor(g.w / 2)
        local function wall(y0, y1)
            local cells = {}
            for y = y0, y1 do cells[#cells + 1] = y * g.w + mid + 1 end
            return cells
        end
        local function blocked(cells, fn)
            local saved = {}
            for _, i in ipairs(cells) do saved[i] = g.cells[i]; g.cells[i] = T.STONE end
            local ok = fn()
            for i, t in pairs(saved) do g.cells[i] = t end
            return ok
        end
        local high = wall(1, room.highRoad.y + 3)
        local low = wall(room.highRoad.y + 4, g.h - 2)
        assertTrue(blocked(high, function() return connected(g, a, b) end), "seed " .. seed .. ": the low road alone doesn't go through")
        assertTrue(blocked(low, function() return connected(g, a, b) end), "seed " .. seed .. ": the high road alone doesn't go through")
        assertTrue(not blocked(high, function() return blocked(low, function() return connected(g, a, b) end) end), "seed " .. seed .. ": a third way?")
    end
end)

test("rooms: every start variant has a tee standing on rock and a way to the exit", function()
    for _, variant in ipairs(Rooms.START_VARIANTS) do
        for seed = 1, 6 do
            Rooms.setHeight(seed % 2 == 0 and 40 or 55)
            Rooms.setOpenness((seed % 3) / 2)
            local room = Rooms.start(love.math.newRandomGenerator(seed), variant)
            local g, where = room.grid, variant .. " seed " .. seed
            assertTrue(room.variant == variant and room.name == "start", where .. ": variant")
            local t = room.tee
            assertTrue(g:get(t.x, t.y) == T.EMPTY and g:get(t.x, t.y - 1) == T.EMPTY, where .. ": tee not in the air")
            assertTrue(g:get(t.x, t.y + 1) == T.EMPTY and g:isSolid(t.x, t.y + 2), where .. ": tee not right above the floor")
            assertTrue(connected(g, t, { x = g.w - 2, y = room.exit.y - 1 }), where .. ": no way to the exit")
            local water = 0
            for i = 1, #g.cells do if g.cells[i] == T.WATER then water = water + 1 end end
            assertTrue((variant == "water") == (water > 0), where .. ": water " .. water)
        end
    end
    -- random variant from the rng: different seeds give different starts
    local seen = {}
    for seed = 1, 30 do seen[Rooms.start(love.math.newRandomGenerator(seed)).variant] = true end
    local n = 0
    for _ in pairs(seen) do n = n + 1 end
    assertTrue(n >= 4, "only " .. n .. " start variants in 30 seeds")
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("course: featureFirst puts something to play with in the first middle room", function()
    local names = {}
    for _, f in ipairs(Rooms.FEATURES) do names[f.name] = true end
    for seed = 1, 12 do
        local r = Generator.generate(params({ archetype = "rooms", seed = seed, roomCount = 2, roomGates = 0, featureFirst = true }))
        assertTrue(names[r.rooms[2].name] or r.rooms[2].name == "shaft", "seed " .. seed .. ": " .. r.meta.rooms)
        local first
        for i = 2, #r.rooms do if r.rooms[i].name ~= "shaft" then first = r.rooms[i]; break end end
        assertTrue(names[first.name], "seed " .. seed .. ": first room " .. first.name)
    end
end)

test("course: width sets the row length, height the room height", function()
    local function gen(w, h) return Generator.generate(params({ archetype = "rooms", seed = 4, roomCount = 8, roomGates = 1, width = w, height = h })) end
    local narrow, wide = gen(100, 120), gen(320, 120)
    assertTrue(narrow.meta.rows > wide.meta.rows, "rows narrow " .. narrow.meta.rows .. " wide " .. wide.meta.rows)
    assertTrue(narrow.grid.w < wide.grid.w and narrow.grid.h > wide.grid.h, "shape doesn't follow width")
    local low, high = gen(200, 90), gen(200, 180)
    local function roomH(r) for _, room in ipairs(r.rooms) do if room.name ~= "shaft" then return room.h end end end
    assertTrue(roomH(high) > roomH(low), "room height " .. roomH(low) .. " vs " .. roomH(high))
end)

test("course: same seed gives the same course", function()
    local p = params({ archetype = "rooms", seed = 5, roomCount = 6, roomGates = 2 })
    local a, b = Generator.generate(p), Generator.generate(p)
    assertTrue(a.meta.rooms == b.meta.rooms, "room order differs")
    assertTrue(#a.grid.cells == #b.grid.cells, "size differs")
    for i = 1, #a.grid.cells do assertTrue(a.grid.cells[i] == b.grid.cells[i], "cell " .. i .. " differs") end
end)

test("course: tee to hole goes through every room; gates block until opened", function()
    for seed = 1, 12 do
        local r = Generator.generate(params({ archetype = "rooms", seed = seed, roomCount = 5 + seed % 4, roomGates = 2,
                                              width = 80 + (seed * 37) % 240, height = 60 + (seed * 53) % 160 }))
        local where = "seed " .. seed .. " (" .. r.meta.rooms .. ")"
        local g = r.grid
        assertTrue(r.start and r.hole, where .. ": missing tee or hole")
        assertTrue(g:get(r.start.x, r.start.y) == T.EMPTY and g:get(r.hole.x, r.hole.y) == T.WIN_HOLE, where .. ": tee/hole cells")
        local hole = { x = r.hole.x, y = r.hole.y - 3 }
        assertTrue(connected(g, r.start, hole, r.gateCells), where .. ": no way to the hole")
        if #r.gateCells > 0 then
            assertTrue(not connected(g, r.start, hole), where .. ": gates don't block the way")
        end
        -- the start room is the leftmost, the green the rightmost
        assertTrue(r.rooms[1].name == "start" and r.rooms[#r.rooms].name == "green", where .. ": order")
        -- a required gate's ball is in a chest before the gate (or given at the start)
        for i, room in ipairs(r.rooms) do
            if room.gate and room.gate.required then
                local found = false
                for _, b in ipairs(room.gate.solvers) do if r.balls[b] then found = true end end
                for j = 1, i - 1 do
                    if r.rooms[j].name == "treasure" then found = true end
                end
                assertTrue(found, where .. ": no ball for the gate in room " .. i)
                assertTrue(r.rooms[i - 1].name == "treasure", where .. ": treasure room should come right before the gate")
            end
        end
        for _, c in ipairs(r.chests) do assertTrue(c.ball or c.content == "upgrade", where .. ": chest without a ball or an upgrade") end
    end
end)

test("course: settles, plays a shot and loads in the game", function()
    local r = Generator.generate(params({ archetype = "rooms", seed = 3, roomCount = 4, roomGates = 1 }))
    local sim = Sim.newWorld(r.grid, r)
    sim:settle(600)
    local res = sim:shot({}, { ballType = 1, x = (r.start.x + 0.5) * 10, y = (r.start.y + 0.5) * 10,
                               angle = -0.2, power = 1500 })
    assertTrue(res.frames > 0, "no shot") -- (lost may also mean burned in lava; the next check is about leaving)
    -- (the ball may end up where rock was: in this course a barrel blows the
    -- rock wall open, so only check that it stayed in the level)
    assertTrue(res.x > 0 and res.y > 0 and res.x < r.grid.w * 10 and res.y < r.grid.h * 10, "ball outside the level")

    love.filesystem.write("levelgen_test_rooms.json", Export.toJSON(sim:toGrid(), r, { name = "rooms test" }))
    require("levelgen.play").start(love.filesystem.getSaveDirectory() .. "/levelgen_test_rooms.json")
    local Game = require("src.game")
    assertTrue(Game.level.width == r.grid.w and Game.level.height == r.grid.h, "level size")
    assertTrue(Game.level:getCellType(r.hole.x, r.hole.y) == T.WIN_HOLE, "hole missing")
    assertTrue(#Game.level.chests == #r.chests and #Game.level.barrels == #r.barrels, "objects missing")
    love.filesystem.remove("levelgen_test_rooms.json")
end)

test("lab: every test level builds with a tee and a hole; hand-built ones load in the game", function()
    local Scenarios = require("levelgen.scenarios")
    for i, def in ipairs(Scenarios.LIST) do
        local r = def.build(def.generated and 3 or nil)
        local where = def.name
        assertTrue(r.grid and r.start and r.hole, where .. ": missing tee or hole")
        assertTrue(r.grid:get(r.start.x, r.start.y) == T.EMPTY, where .. ": tee is not in the air")
        assertTrue(r.grid:get(r.hole.x, r.hole.y) == T.WIN_HOLE, where .. ": hole")
        if not def.generated then
            -- the hole is reachable from the tee when diggable cells count as open
            local dist = r.grid:distanceField({ { x = r.start.x, y = r.start.y } },
                function(t) return Grid.PASSABLE[t] or t == T.SAND or t == T.DIRT end)
            assertTrue(dist[(r.hole.y - 3) * r.grid.w + r.hole.x + 1], where .. ": hole not reachable")
            love.filesystem.write("lab_test.json", Export.toJSON(r.grid, r, { name = where }))
            require("levelgen.play").start(love.filesystem.getSaveDirectory() .. "/lab_test.json")
            local Game = require("src.game")
            assertTrue(Game.level.width == r.grid.w and #Game.level.barrels == #r.barrels
                       and #Game.level.boulders == #r.boulders, where .. ": loaded level differs")
        end
    end
    love.filesystem.remove("lab_test.json")
end)

test("rooms: shafts straight-cut or organic (dented walls, lumpy ledges) - the way down / up always open", function()
    local kinds = {}
    for seed = 1, 40 do
        for _, make in ipairs({ { "shaft", Rooms.shaft }, { "climb shaft", Rooms.climbShaft } }) do
            local d = 20 + (seed * 7) % 60
            local room = make[2](love.math.newRandomGenerator(seed), d)
            kinds[room.variant] = (kinds[room.variant] or 0) + 1
            assertTrue(reachable(room.grid, { x = 1, y = room.entry.y - 2 }, { x = 1, y = room.exit.y - 2 }),
                make[1] .. " seed " .. seed .. " (" .. room.variant .. "): closed")
        end
    end
    assertTrue((kinds.organic or 0) > 20 and (kinds.cut or 0) > 10, "organic " .. tostring(kinds.organic) .. ", cut " .. tostring(kinds.cut))
end)

test("decor: icicles of what breaks under the high ceilings, by the biome - held by their root", function()
    local Run = require("levelgen.run")
    local with, levels, kinds = 0, 0, {}
    for _, theme in ipairs({ "ice", "glass", "salt" }) do
        for seed = 1, 3 do
            local p = Run.holeParams(seed, 6, "dev", theme)
            p.theme = theme
            local r = Generator.generate(p)
            levels = levels + 1
            if (r.decor.icicles or 0) > 0 then with = with + 1 end
            -- (what's there: count the hanging loose cells under rock)
            for i = 1, #r.grid.cells do
                local t = r.grid.cells[i]
                if t == T.ICE or t == T.GLASS or t == T.SALT then kinds[t] = true end
            end
        end
    end
    assertTrue(with >= levels * 0.6, "icicles in " .. with .. " of " .. levels .. " levels")
    assertTrue(kinds[T.ICE] and kinds[T.GLASS] and kinds[T.SALT], "not every material")
    -- none in the plain caves
    local p = Run.holeParams(1, 6, "dev", "classic"); p.theme = "classic"
    assertTrue((Generator.generate(p).decor.icicles or 0) == 0, "icicles in a plain cave")
end)

test("decor: boulders perched on ledges, timber trapdoors with a boulder over them - in the plain caves too", function()
    local Run = require("levelgen.run")
    local perched, doors = 0, 0
    for seed = 1, 10 do
        local p = Run.holeParams(seed, 6, "dev", "classic"); p.theme = "classic"
        local r = Generator.generate(p)
        perched, doors = perched + (r.decor.perched or 0), doors + (r.decor.trapdoors or 0)
        assertTrue(reachable(r.grid, r.start, { x = r.hole.x, y = r.hole.y - 3 }) or (r.gateCells and #r.gateCells > 0), "seed " .. seed .. ": no way")
    end

    assertTrue(perched >= 3, "perched boulders: " .. perched)
    assertTrue(doors >= 3, "trapdoors: " .. doors)
end)

test("decor: stalactites, ledges and sealed sand/water pockets; the way stays open", function()
    local total = { stalactites = 0, ledges = 0, pockets = 0 }
    for seed = 1, 6 do
        local r = Generator.generate(params({ archetype = "rooms", seed = seed, roomCount = 5, roomGates = 1, decor = 0.8 }))
        for k in pairs(total) do total[k] = total[k] + (r.decor[k] or 0) end
        local g = r.grid
        local hole = { x = r.hole.x, y = r.hole.y - 3 }
        assertTrue(connected(g, r.start, hole, r.gateCells), "seed " .. seed .. ": decor closed the way")
    end
    assertTrue(total.stalactites > 20 and total.ledges > 3 and total.pockets >= 2,
        string.format("decor: %d stalactites, %d ledges, %d pockets", total.stalactites, total.ledges, total.pockets))
end)

-- The room's cells as a level with physics (tests/arena.lua)
local function roomArena(room)
    local Arena = require("tests.arena")
    local a = Arena.new(room.w, room.h, true)
    local g = room.grid
    for y = 0, room.h - 1 do
        for x = 0, room.w - 1 do
            local t = g:get(x, y)
            if t ~= T.EMPTY then a.level:setCellType(x, y, t) end
        end
    end
    a.level:wakeAll()
    a:run(2)
    return a
end
test("rooms: the rockfall - a heap of small rocks up to the ceiling; a soft shot stays behind it, a few hard ones knock a way through", function()
    local Boulder = require("src.boulder")
    local CS = 10
    for seed = 1, 4 do
        Rooms.setHeight(48); Rooms.setOpenness(0.85)
        local room = Rooms.rubble(love.math.newRandomGenerator(seed))
        if seed % 2 == 0 then Rooms.mirror(room) end
        local where = "seed " .. seed
        assertTrue(#room.rubble >= 20, where .. ": " .. #room.rubble .. " rocks")
        local a = roomArena(room)
        local rocks = {}
        for _, b in ipairs(room.rubble) do rocks[#rocks + 1] = Boulder.new(a.world, b.x * CS, b.y * CS, b.size, Rooms.RUBBLE_DENSITY) end
        a.level.boulders = rocks
        a:run(180)
        local left, right = math.huge, -math.huge
        for _, b in ipairs(room.rubble) do left, right = math.min(left, b.x), math.max(right, b.x) end
        local fromLeft = seed % 2 == 1
        local side = fromLeft and room.entry or room.exit
        local sx = fromLeft and 5 or room.w - 6
        local dir = fromLeft and 1 or -1
        local ball = a:addBall(sx, side.y - 2)
        local function past()
            local x = a:ballCell()
            return fromLeft and x > right + 2 or (not fromLeft and x < left - 2)
        end
        -- a soft shot: stays behind the heap
        ball.body:setLinearVelocity(dir * 500, -100)
        a:runUntilRest(600)
        assertTrue(not past(), where .. ": a soft shot got through")
        local shots = 0
        while not past() and shots < 6 do
            shots = shots + 1
            ball.body:setLinearVelocity(dir * 2000, -250)
            a:runUntilRest(700)
        end
        assertTrue(past(), where .. ": still blocked after " .. shots .. " hard shots")
        assertTrue(shots >= 2, where .. ": one shot was enough")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: the sand drift (desert) - floor to ceiling in the neck; hard shots dig through it, the wind blows its face away", function()
    local Wind = require("src.wind")
    local Camera = require("src.camera")
    for seed = 1, 3 do
        Rooms.setHeight(48); Rooms.setOpenness(0.85); Rooms.setWidthScale(1.3)
        local room = Rooms.sandDrift(love.math.newRandomGenerator(seed))
        local where = "seed " .. seed
        local dr = room.drift
        -- the neck is shut: sand right under the sag
        assertTrue(room.grid:get(dr.x, dr.low + 1) == T.SAND, where .. ": not up to the sag")
        local a = roomArena(room)
        a:run(120)
        local function sandIn()
            local n = 0
            for y = dr.low + 1, dr.floor - 1 do
                for x = dr.x - 4, dr.x + 4 do if a.level:getCellType(x, y) == T.SAND then n = n + 1 end end
            end
            return n
        end
        local s0 = sandIn()
        assertTrue(s0 > 40, where .. ": only " .. s0 .. " sand in the neck")
        -- hard shots into it from the left
        local ball = a:addBall(6, room.entry.y - 2)
        local shots = 0
        while a:ballCell() < dr.x + 8 and shots < 8 do
            shots = shots + 1
            ball.body:setLinearVelocity(2000, -150)
            a:runUntilRest(700)
        end
        assertTrue(a:ballCell() >= dr.x + 8, where .. ": still behind it after " .. shots .. " shots")
        assertTrue(shots >= 2, where .. ": one shot was enough")
    end
    -- the wind wears it down
    local room = Rooms.sandDrift(love.math.newRandomGenerator(7))
    local dr = room.drift
    local a = roomArena(room)
    a.level.theme = "desert"
    a:run(120)
    Camera.x, Camera.y = dr.x * 10, dr.low * 10
    local function sandIn()
        local n = 0
        for y = dr.low + 1, dr.floor - 1 do
            for x = dr.x - 3, dr.x + 3 do if a.level:getCellType(x, y) == T.SAND then n = n + 1 end end
        end
        return n
    end
    local s0 = sandIn()
    local calm = Wind.CALM
    Wind.CALM = { 0.2, 0.3 }
    local Game = { level = a.level }
    for _ = 1, 60 * 20 do Wind.update(Game, 1 / 60); a:step() end
    Wind.CALM = calm
    assertTrue(sandIn() < s0 * 0.85, "the wind took " .. (s0 - sandIn()) .. " of " .. s0)
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: the sinkhole (desert) - a sand floor over a plug; the ball stopping on it goes down with the sand into the tunnel, which leads to the exit", function()
    local Sinkhole = require("src.sinkhole")
    for seed = 1, 3 do
        Rooms.setHeight(48); Rooms.setOpenness(0.85); Rooms.setWidthScale(1.3)
        local room = Rooms.sinkhole(love.math.newRandomGenerator(seed))
        if seed == 2 then Rooms.mirror(room) end
        local where = "seed " .. seed
        local sk = room.sink
        local a = roomArena(room)
        a:run(120)
        -- shut: the sand stays up
        local mid = math.floor((sk.x0 + sk.x1) / 2)
        assertTrue(a.level:getCellType(mid, sk.y) == T.SAND, where .. ": the basin ran out by itself")
        local plug = {}
        for _, li in ipairs(sk.plug) do plug[#plug + 1] = { x = (li - 1) % room.w, y = math.floor((li - 1) / room.w) } end
        a.level.sinks = Sinkhole.load({ { x0 = sk.x0, x1 = sk.x1, y = sk.y, plug = plug } })
        local ball = a:addBall(mid, sk.y - 2)
        local Game = { level = a.level, ball = ball }
        for _ = 1, 400 do Sinkhole.update(Game, 1 / 60); a:step() end
        assertTrue(a.level.sinks[1].open, where .. ": didn't open")
        local _, by = a:ballCell()
        assertTrue(by > sk.y + 3, where .. ": the ball didn't go down (row " .. by .. ", floor " .. sk.y .. ")")
        -- the tunnel leads to the exit
        local side = (seed == 2) and room.entry or room.exit
        local ex = (seed == 2) and 1 or room.w - 2
        local bx = a:ballCell()
        assertTrue(connected(room.grid, { x = bx, y = by }, { x = ex, y = side.y - 1 }, sk.plug), where .. ": no way on from the tunnel")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("biomes: every biome's levels (4 and 8, a run) - every portal in reach from the tee, gates open, sand passable", function()
    local Run = require("levelgen.run")
    local bad = {}
    for _, theme in ipairs({ "classic", "desert", "ice", "volcanic", "bog", "salt", "glass" }) do
        for seed = 1, 1 do
            for _, i in ipairs({ 4, 8 }) do
                local r = Generator.generate(Run.holeParams(seed, i, "dev", theme))
                local g = r.grid
                local open = {}
                for _, i in ipairs(r.gateCells or {}) do open[#open + 1] = i end
                -- (the ice caves: thin ice over water gives under a ball lying
                -- on it - src/icecrack.lua - a frozen lake shaft isn't shut)
                if theme == "ice" then
                    for i = 1, #g.cells - g.w do
                        if g.cells[i] == T.ICE and g.cells[i + g.w] == T.WATER then open[#open + 1] = i end
                    end
                end
                for _, h in ipairs(r.portals or { r.hole }) do
                    if not connected(g, r.start, { x = h.x, y = h.y - 3 }, open) then
                        bad[#bad + 1] = theme .. " " .. seed .. "/" .. i .. " (" .. tostring(r.meta and r.meta.rooms) .. ")"
                    end
                end
            end
        end
    end
    assertTrue(#bad == 0, "no way to a portal: " .. table.concat(bad, "; "))
end)

local function cellXY(room, i) return (i - 1) % room.w, math.floor((i - 1) / room.w) end
-- A clean start for a run of fire and steam (src/fire.lua keeps its cells
-- in module tables: what an earlier test left there changed the order the
-- next one burned in - a random result)
local function freshFire(seed)
    local Fire = require("src.fire")
    for _, k in ipairs({ "fireCells", "smokeCells", "steamCells" }) do
        if type(Fire[k]) == "table" then for key in pairs(Fire[k]) do Fire[k][key] = nil end end
    end
    math.randomseed(seed)
end

test("rooms: the ice bridge - break the neck, the slab drops into the pit and lies there as a bridge", function()
    local CS = require("src.cell_types").SIZE
    for seed = 1, 8 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        local room = Rooms.iceBridge(love.math.newRandomGenerator(seed))
        if seed > 4 then Rooms.mirror(room) end
        local where = "seed " .. seed
        local pit = room.trap.pit
        local a = roomArena(room)
        assertTrue(#a.level.boulders == 0, where .. ": something fell by itself")
        for _, i in ipairs(room.trap.neck) do
            local x, y = cellXY(room, i)
            a.level:setCellType(x, y, T.EMPTY)
        end
        a:run(150)
        assertTrue(#a.level.boulders == 1, where .. ": pieces " .. #a.level.boulders)
        local b = a.level.boulders[1]
        local x, y = b.body:getPosition()
        local gx, gy = x / CS, y / CS
        assertTrue(gx > pit.x0 and gx < pit.x1 + 1, where .. ": the slab missed the pit (x " .. gx .. ")")
        assertTrue(gy > pit.top and gy < pit.top + pit.depth, where .. ": the slab isn't in the pit (y " .. gy .. ")")
        assertTrue(math.abs(b.body:getAngle()) < 0.1, where .. ": the slab lies crooked")
    end
end)

test("rooms: the glass hopper and the frozen dam - their bottoms break, the chasm fills with sand, the lava crusts over", function()
    for seed = 1, 4 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        for _, name in ipairs({ "glass hopper", "frozen dam" }) do
            local room = Rooms.ALL[name](love.math.newRandomGenerator(seed))
            local where = name .. " seed " .. seed
            local pit = room.trap.pit
            local a = roomArena(room)
            local function count(t)
                local n = 0
                for y = pit.top, pit.top + pit.depth do
                    for x = pit.x0, pit.x1 do if a.level:getCellType(x, y) == t then n = n + 1 end end
                end
                return n
            end
            local lava = count(T.LAVA)
            a:run(60)
            assertTrue(count(T.SAND) == 0 and count(T.LAVA) == lava, where .. ": it spilled by itself")
            for _, i in ipairs(room.trap.bottom) do
                local x, y = cellXY(room, i)
                a.level:setCellType(x, y, name == "frozen dam" and T.WATER or T.EMPTY) -- (broken / melted)
            end
            a:run(400)
            if name == "glass hopper" then
                local cells = (pit.x1 - pit.x0 + 1) * pit.depth
                assertTrue(count(T.SAND) > cells * 0.5, where .. ": sand in the chasm " .. count(T.SAND) .. "/" .. cells)
            else
                local crust = 0
                for x = pit.x0, pit.x1 do
                    for y = pit.top, pit.top + 2 do
                        if a.level:getCellType(x, y) == T.STONE then crust = crust + 1; break end
                    end
                end
                assertTrue(crust > (pit.x1 - pit.x0 + 1) * 0.6, where .. ": crust over " .. crust .. " of " .. (pit.x1 - pit.x0 + 1) .. " columns")
            end
        end
    end
end)

test("rooms: the glass wall - a hard shot of the standard ball breaks through", function()
    local Balls = require("src.balls")
    local CS = require("src.cell_types").SIZE
    for seed = 1, 4 do
        Rooms.setHeight(40); Rooms.setOpenness(0.7)
        local room = Rooms.glassWall(love.math.newRandomGenerator(seed))
        local a = roomArena(room)
        local x0 = (room.w - 1) / 2
        for _, i in ipairs(room.gate.cells) do x0 = math.min(x0, cellXY(room, i)) end
        local ball = a:addBall(4, room.entry.y - 2, Balls.TYPES.STANDARD)
        a:run(10)
        ball.isLaunched = true
        ball.body:setLinearVelocity(1100, -60)
        local maxX = 0
        for _ = 1, 120 do a:step(); maxX = math.max(maxX, ball.body:getX() / CS) end
        assertTrue(maxX > x0 + 4, "seed " .. seed .. ": the ball didn't get through (x " .. math.floor(maxX) .. ", wall " .. x0 .. ")")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

-- Is there a way for the ball (2 cells) through the pillar: two rows in a
-- row with nothing solid (nor sand) across it?
local function pillarOpen(a, room)
    local pl = room.pillar
    local x0, x1 = math.huge, -math.huge
    for _, e in pairs(pl.edges) do x0, x1 = math.min(x0, e[1]), math.max(x1, e[2]) end
    local function clearRow(y)
        for x = x0, x1 do
            local t = a.level:getCellType(x, y)
            if t ~= T.EMPTY and t ~= T.WATER and t ~= T.SMOKE and t ~= T.FIRE then return false end
        end
        return true
    end
    for y = pl.ceil + 1, pl.floor - 2 do
        if clearRow(y) and clearRow(y + 1) then return true end
    end
    return false
end

test("rooms: the rock pillar opens - sand / earth joints to hard shots of the standard ball, solid rock to its barrel", function()
    local Balls = require("src.balls")
    local CS = require("src.cell_types").SIZE
    local seen = {}
    for seed = 1, 16 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        local room = Rooms.rockWall(love.math.newRandomGenerator(seed))
        local where = "seed " .. seed .. " (" .. room.variant .. ")"
        seen[room.variant] = true
        local a = roomArena(room)
        a:run(30)
        assertTrue(not pillarOpen(a, room), where .. ": open from the start")
        if room.variant == "rock" then
            local Barrel = require("src.barrel")
            local b = room.barrels[1]
            local barrel = Barrel.new(a.world, (b.x + 0.5) * CS, (b.y + 1) * CS - 14, "explosive")
            barrel.armed = true
            a.level.barrels = { barrel }
            a:run(30)
            barrel.pendingExplosion = true
            barrel:explode(a.level, require("src.collision").sandToConvert, a.level.barrels, nil)
            a:run(60)
        else
            -- hard shots at the joint, straight across (a few, like a player)
            local pl = room.pillar
            local y = pl.jy + math.floor(pl.cone / 2)
            local left = pl.edges[y] and pl.edges[y][1] or pl.edges[pl.jy - 1][1]
            for _ = 1, 4 do
                if pillarOpen(a, room) then break end
                local ball = a:addBall(left - 8, y, Balls.TYPES.STANDARD)
                ball.isLaunched = true
                ball.body:setLinearVelocity(1100, -40)
                a:run(50)
                ball.body:destroy()
            end
        end
        assertTrue(pillarOpen(a, room), where .. ": still shut")
    end
    assertTrue(seen.sand and seen.earth and seen.rock, "variants: not all seen")
end)

test("course: no barrel stands buried in the theme's snow or sand (it shot out and went off by itself)", function()
    local Run = require("levelgen.run")
    for _, sh in ipairs({ { 3, 7 }, { 5, 8 }, { 14, 7 }, { 21, 7 }, { 20, 7 } }) do
        local r = Generator.generate(Run.holeParams(sh[1], sh[2], "story"))
        for _, b in ipairs(r.barrels) do
            local gx, foot = math.floor(b.x / 10), math.floor((b.y + 14) / 10)
            for y = foot - 3, foot - 1 do
                local t = r.grid:get(gx, y)
                -- (gas is fine: the gas dome's barrel is stashed in it)
                assertTrue(t == T.EMPTY or t == T.WATER or t == T.GAS, "seed " .. sh[1] .. " hole " .. sh[2] .. ": a barrel in " .. t)
            end
        end
    end
end)

-- Rooms built on the materials (docs/ROOMS.md) ------------------------------

test("rooms: rewards for a material - gold on the bottom of the pond and the lake, coins skimming the lava", function()
    for seed = 1, 12 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        for _, name in ipairs({ "pond", "lake", "lava pit", "lava river" }) do
            local room = Rooms.ALL[name](love.math.newRandomGenerator(seed))
            if seed > 6 then Rooms.mirror(room) end
            local where = name .. " seed " .. seed
            local wet = 0
            if name == "pond" or name == "lake" then -- (gold nuggets under water)
                for i, t in ipairs(room.grid.cells) do
                    if t == T.NUGGET and room.grid.cells[i - room.w] == T.WATER then wet = wet + 1 end
                end
                assertTrue(wet >= 4, where .. ": " .. wet .. " nuggets under water")
                wet = 99
            end
            for _, c in ipairs(room.coins) do
                local t, below = room.grid:get(c.x, c.y), room.grid:get(c.x, c.y + 1)
                if name == "pond" or name == "lake" then
                    if t == T.WATER and below ~= T.EMPTY then wet = wet + 1 end
                elseif t == T.EMPTY and below == T.LAVA then
                    wet = wet + 1
                end
            end
            local want = (name == "lava river") and 2 or 1
            assertTrue(wet >= want, where .. ": " .. wet .. " coins where they belong")
        end
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: the lava river - a pumice ball floats on it and picks up the coin skimming it", function()
    local Balls = require("src.balls")
    local CS = require("src.cell_types").SIZE
    local Coins = require("src.coins")
    for seed = 1, 4 do
        Rooms.setHeight(40); Rooms.setOpenness(0.7)
        local room = Rooms.lavaRiver(love.math.newRandomGenerator(seed))
        local rv = room.river
        assertTrue(rv.x1 - rv.x0 > 30, "seed " .. seed .. ": the river is narrow (" .. (rv.x1 - rv.x0) .. ")")
        local c = room.coins[1]
        local a = roomArena(room)
        local ball = a:addBall(c.x, c.y - 4, Balls.TYPES.PUMICE)
        a:run(240)
        local bx, by = ball.body:getPosition()
        local d = math.sqrt((bx - (c.x + 0.5) * CS) ^ 2 + (by - (c.y + 0.5) * CS) ^ 2)
        assertTrue(ball.inLava, "seed " .. seed .. ": not in the lava")
        assertTrue(d < Coins.PICK_RADIUS, "seed " .. seed .. ": floats " .. math.floor(d) .. " px from the coin")
        ball.body:destroy()
    end
end)

test("rooms: the gas dome - the gas stays up; the barrel lights it, the beams over it burn away and the gold falls", function()
    local CS = require("src.cell_types").SIZE
    local Barrel = require("src.barrel")
    for seed = 1, 12 do
        freshFire(seed)
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        local room = Rooms.gasDome(love.math.newRandomGenerator(seed))
        if seed > 6 then Rooms.mirror(room) end
        local where = "seed " .. seed
        local a = roomArena(room)
        local pk = room.dome.pocket
        local function count(t)
            local n = 0
            for y = pk.y0 - 1, pk.y1 + 2 do
                for x = pk.x0, pk.x1 do if a.level:getCellType(x, y) == t then n = n + 1 end end
            end
            return n
        end
        local b = room.barrels[1]
        local barrel = Barrel.new(a.world, (b.x + 0.5) * CS, (b.y + 1) * CS - 14, b.kind)
        barrel.armed = true
        a.level.barrels = { barrel }
        local gas0, beams0, gold0 = a:count(T.GAS), count(T.BEAM), count(T.NUGGET)
        assertTrue(beams0 > 0 and gold0 > 0, where .. ": no beams or gold")
        a:run(120)
        assertTrue(a:count(T.GAS) > gas0 * 0.9 and count(T.BEAM) == beams0 and count(T.NUGGET) == gold0, where .. ": it changed by itself")
        barrel:explode(a.level, require("src.collision").sandToConvert, a.level.barrels, nil)
        a:run(600)
        assertTrue(a:count(T.GAS) < gas0 * 0.2, where .. ": the gas didn't burn (" .. a:count(T.GAS) .. " of " .. gas0 .. ")")
        assertTrue(count(T.BEAM) == 0, where .. ": " .. count(T.BEAM) .. " beam cells left")
        assertTrue(count(T.NUGGET) < gold0 / 2, where .. ": the gold stayed up (" .. count(T.NUGGET) .. " of " .. gold0 .. ")")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: the salt plug - shut until its water barrel bursts, then the water eats the foot away", function()
    local CS = require("src.cell_types").SIZE
    local Barrel = require("src.barrel")
    Rooms.setWidthScale(1.3) -- (what a course before left: the desert's are wider)
    for seed = 1, 6 do
        math.randomseed(seed)
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        local room = Rooms.saltPlug(love.math.newRandomGenerator(seed))
        local where = "seed " .. seed
        local a = roomArena(room)
        a:run(60)
        assertTrue(not pillarOpen(a, room), where .. ": open from the start")
        local b = room.barrels[1]
        local barrel = Barrel.new(a.world, (b.x + 0.5) * CS, (b.y + 1) * CS - 14, "water")
        a.level.barrels = { barrel }
        a:run(30)
        barrel:explode(a.level, require("src.collision").sandToConvert, a.level.barrels, nil)
        a:run(900)
        assertTrue(pillarOpen(a, room), where .. ": still shut")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: the glass floor - a metal ball dropped on it breaks in, a basic ball rolling over doesn't", function()
    local Balls = require("src.balls")
    for seed = 1, 4 do
        Rooms.setHeight(40); Rooms.setOpenness(0.7)
        local room = Rooms.glassFloor(love.math.newRandomGenerator(seed))
        local where = "seed " .. seed
        local function broken(a)
            local n = 0
            for _, i in ipairs(room.lid) do
                local x, y = cellXY(room, i)
                if a.level:getCellType(x, y) ~= T.GLASS then n = n + 1 end
            end
            return n
        end
        local x0 = cellXY(room, room.lid[1])
        local mid = x0 + 5
        local f = room.entry.y
        -- the basic ball: put down on it, rolled across
        local a = roomArena(room)
        local ball = a:addBall(x0 - 4, f - 2, Balls.TYPES.STANDARD)
        a:run(20)
        ball.isLaunched = true
        ball.body:setLinearVelocity(260, 0)
        a:run(120)
        assertTrue(broken(a) == 0, where .. ": the basic ball broke it rolling")
        -- metal, dropped from 12 cells up
        a = roomArena(room)
        a:addBall(mid, f - 12, Balls.TYPES.HEAVY)
        a.ball.isLaunched = true
        for _ = 1, 90 do -- (the game shatters what the ball hit after the step: src/game_update.lua)
            a:step()
            local s = a.ball.pendingShatter
            if s then
                a.ball.pendingShatter = nil
                require("src.glass").shatter(a.level, s.x, s.y, nil, s.vx, s.vy, s.crack)
            end
        end
        assertTrue(broken(a) > 0, where .. ": the metal ball didn't break in")
    end
end)

test("rooms: biome-only rooms (snow slope, salt plug) come up only in their biome", function()
    local function names(theme)
        local seen = {}
        for seed = 1, 40 do
            local p = params({ archetype = "rooms", seed = seed, roomCount = 6, roomGates = 2, theme = theme })
            for _, step in ipairs(Course.plan(love.math.newRandomGenerator(seed), p)) do seen[step.name] = true end
        end
        return seen
    end
    local ice, salt, volcanic = names("ice"), names("salt"), names("volcanic")
    assertTrue(ice["snow slope"] and not salt["snow slope"] and not volcanic["snow slope"], "snow slope")
    assertTrue(salt["salt plug"] and not ice["salt plug"] and not volcanic["salt plug"], "salt plug")
    assertTrue(not ice.dam, "a dam in the ice caves (its outflow freezes)")
    assertTrue(volcanic["lava river"], "no lava river in the fire caves")
end)

test("rooms: the steam chimney - its vent blows in bursts; a wooden ball rides the steam up, the basic one climbs the shelves", function()
    local Balls = require("src.balls")
    local Gas = require("src.gas")
    local CS = require("src.cell_types").SIZE
    for seed = 1, 4 do
        math.randomseed(seed)
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness(0.7)
        local room = Rooms.steamChimney(love.math.newRandomGenerator(seed))
        if seed > 2 then Rooms.mirror(room) end
        local where = "seed " .. seed
        local ch = room.chimney
        -- shelves: no step up is more than 8 rows (the last onto the exit ledge 9)
        local tops = { ch.floor }
        for y = ch.floor - 1, room.exit.y + 1, -1 do
            local row = false
            for cx = 3, room.w - 4 do
                if room.grid:get(cx, y) == T.STONE and room.grid:get(cx, y - 1) == T.EMPTY
                   and (cx - ch.ledge) * (room.exit.side == "left" and -1 or 1) < 0 then row = true end
            end
            if row then tops[#tops + 1] = y end
        end
        tops[#tops + 1] = room.exit.y
        for k = 2, #tops do assertTrue(tops[k - 1] - tops[k] <= 9, where .. ": a step of " .. (tops[k - 1] - tops[k]) .. " rows") end
        local function ride(ballType)
            freshFire(seed)
            local a = roomArena(room)
            a.level.vents = Gas.loadVents(room.vents)
            local ball = a:addBall(math.floor((ch.flue.x0 + ch.flue.x1) / 2), ch.floor - 2, ballType)
            local top = ball.body:getY() / CS
            for _ = 1, 240 do
                a:step()
                Gas.updateVents(a.level, 1 / 60)
                top = math.min(top, ball.body:getY() / CS)
            end
            return ch.floor - top
        end
        local wood, basic = ride(Balls.TYPES.WOOD), ride(Balls.TYPES.STANDARD)
        assertTrue(wood > (ch.floor - ch.ceil) * 0.6, where .. ": the wooden ball rose " .. math.floor(wood) .. " of " .. (ch.floor - ch.ceil) .. " rows")
        assertTrue(basic < 4, where .. ": the basic ball rose " .. math.floor(basic) .. " rows")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: treasure chests with an upgrade stand on rock in hard places (vault, glass floor, chimney) and reach the level", function()
    local seen = {}
    for seed = 1, 24 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness(0.7)
        for _, name in ipairs({ "vault", "glass floor", "steam chimney" }) do
            local room = Rooms.ALL[name](love.math.newRandomGenerator(seed))
            if seed % 3 == 0 then Rooms.mirror(room) end
            for _, c in ipairs(room.chests) do
                local where = name .. " seed " .. seed
                assertTrue(c.content == "upgrade", where .. ": content " .. tostring(c.content))
                assertTrue(room.grid:isSolid(c.x, c.y + 1), where .. ": the chest stands on nothing")
                for dx = -1, 1 do
                    local t = room.grid:get(c.x + dx, c.y)
                    assertTrue(t == T.EMPTY or t == T.GAS, where .. ": the chest is in " .. tostring(t))
                end
                seen[name] = true
            end
        end
    end
    assertTrue(seen.vault and seen["glass floor"] and seen["steam chimney"], "no chests seen")
    -- through the course into the level: the bonus chest is an upgrade
    local r = Course.generate(params({ archetype = "rooms", seed = 3, roomCount = 4, roomGates = 0, bonusChests = 1 }))
    local up = 0
    for _, c in ipairs(r.chests) do if c.content == "upgrade" then up = up + 1 end end
    assertTrue(up >= 1, "no upgrade chest in the level")
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: the flooded gallery - late levels only; room to fly in over the water; under each curtain a gap a ball dives through", function()
    local Balls = require("src.balls")
    local CS = require("src.cell_types").SIZE
    for seed = 1, 6 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness(0.7)
        local room = Rooms.floodedGallery(love.math.newRandomGenerator(seed))
        local gl = room.gallery
        local where = "seed " .. seed
        assertTrue(gl.surf - gl.roof >= 8, where .. ": too little air over the water (" .. (gl.surf - gl.roof) .. ")")
        for _, x in ipairs(gl.curtains) do
            local gap = 0
            for y = gl.bottom - 1, gl.roof, -1 do
                if room.grid:get(x, y) == T.WATER or room.grid:get(x, y) == T.NUGGET then gap = gap + 1 else break end
            end
            assertTrue(gap >= 3, where .. ": a gap of " .. gap .. " under a curtain")
            assertTrue(room.grid:get(x, gl.surf) ~= T.WATER, where .. ": the curtain doesn't reach the water")
        end
        -- a metal ball shot along the bottom goes under the first curtain
        local a = roomArena(room)
        local x0 = gl.curtains[1] - 5
        local ball = a:addBall(x0, gl.bottom - 2, Balls.TYPES.HEAVY)
        a:run(30)
        ball.isLaunched = true
        ball.body:setLinearVelocity(500, 0)
        local maxX = 0
        for _ = 1, 120 do a:step(); maxX = math.max(maxX, ball.body:getX() / CS) end
        assertTrue(maxX > gl.curtains[1] + 4, where .. ": stuck at the curtain (x " .. math.floor(maxX) .. ", curtain " .. gl.curtains[1] .. ")")
    end
    -- only from level 5 of a run on
    local seenEarly, seenLate = false, false
    for seed = 1, 60 do
        for _, stage in ipairs({ 3, 7 }) do
            local plan = Course.plan(love.math.newRandomGenerator(seed), params({ archetype = "rooms", seed = seed, roomCount = 7, roomGates = 0, stage = stage }))
            for _, step in ipairs(plan) do
                if step.name == "flooded gallery" then
                    if stage == 3 then seenEarly = true else seenLate = true end
                end
            end
        end
    end
    assertTrue(seenLate and not seenEarly, "flooded gallery: early " .. tostring(seenEarly) .. ", late " .. tostring(seenLate))
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("course: the first three levels of a run run left to right and down; later ones both ways, some up", function()
    local Run = require("levelgen.run")
    local later = { left = false, up = false }
    for seed = 1, 12 do
        for i = 1, 8 do
            local r = Generator.generate(Run.holeParams(seed, i, seed % 2 == 0 and "story" or "dev"))
            local tee, hole = r.start, r.hole
            local climbs = false
            for _, room in ipairs(r.rooms) do if room.name == "climb shaft" then climbs = true end end
            local first = r.rooms[1]
            if i <= 3 then
                assertTrue(not first.mirrored, "seed " .. seed .. " level " .. i .. ": the first row runs right to left")
                assertTrue(not climbs, "seed " .. seed .. " level " .. i .. ": climbs")
            else
                if first.mirrored then later.left = true end
                if climbs then later.up = true end
            end
        end
    end
    assertTrue(later.left and later.up, "later levels: right to left " .. tostring(later.left) .. ", up " .. tostring(later.up))
end)

test("rooms: the flooded chamber - water over the curtain's foot from the start, or lava under stepping stones; nothing rises", function()
    for _, theme in ipairs({ "classic", "volcanic" }) do
        Rooms.setTheme(theme)
        for seed = 1, 4 do
            Rooms.setHeight(seed % 2 == 0 and 40 or 55)
            local room = Rooms.floodedChamber(love.math.newRandomGenerator(seed))
            if seed > 2 then Rooms.mirror(room) end
            local where = theme .. " seed " .. seed
            local c = room.chamber
            assertTrue(not room.tides or #room.tides == 0, where .. ": a tide")
            local a = roomArena(room)
            a:run(120)
            local mid = math.floor((c.curtain.x0 + c.curtain.x1) / 2)
            if theme == "volcanic" then
                assertTrue(c.lava and a.level:getCellType(mid, c.pit - 1) == T.LAVA, where .. ": no lava under the curtain")
                -- the passage over the stones is dry
                for y = c.pit - 6, c.pit - 4 do
                    assertTrue(a.level:getCellType(mid, y) == T.EMPTY, where .. ": the passage is blocked at row " .. y)
                end
            else
                -- the passage under the curtain is under water, and the water stays in the pit
                assertTrue(a.level:getCellType(mid, c.pit - 6) == T.WATER, where .. ": the passage isn't flooded")
                for x = 0, room.w - 1 do
                    if x < c.a - 1 or x > c.b + 1 then
                        assertTrue(a.level:getCellType(x, c.ledge - 1) ~= T.WATER, where .. ": spilled onto a ledge at " .. x)
                    end
                end
            end
        end
    end
    Rooms.setTheme(nil); Rooms.setHeight(40)
end)

test("hidden chests: off the way - a cavity behind earth, a nook high in a wall; the treasure on the way is gold", function()
    local Course = require("levelgen.course")
    local Grid = require("levelgen.grid")
    local kinds, plugs, shapes = {}, {}, {}
    for seed = 1, 16 do
        local r = Course.generate(params({ archetype = "rooms", seed = seed, roomCount = 6, roomGates = 0,
                                           bonusChests = 1, hiddenChests = 2, decor = 0.8 }))
        local g, where = r.grid, "seed " .. seed
        assertTrue(#r.hidden >= 1, where .. ": no hidden chest")
        -- every cell the ball can reach from the tee without breaking anything
        local w = g.w
        local seen, q = {}, { math.floor(r.start.y) * w + math.floor(r.start.x) + 1 }
        seen[q[1]] = true
        local head = 1
        while head <= #q do
            local i = q[head]; head = head + 1
            local x, y = (i - 1) % w, math.floor((i - 1) / w)
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local nx, ny = x + d[1], y + d[2]
                local j = ny * w + nx + 1
                if not seen[j] and nx >= 0 and ny >= 0 and nx < w and ny < g.h and Grid.PASSABLE[g:get(nx, ny)] then
                    seen[j] = true; q[#q + 1] = j
                end
            end
        end
        for _, c in ipairs(r.chests) do
            local cx, cy = math.floor(c.x / 10), math.floor((c.y + 9) / 10) - 1
            assertTrue(g:get(cx, cy) == T.EMPTY, where .. ": a chest in " .. tostring(g:get(cx, cy)))
            if c.hidden == "cavity" then
                assertTrue(not seen[cy * w + cx + 1], where .. ": the cavity is open to the tee")
            end
        end
        for _, h in ipairs(r.hidden) do
            kinds[h.kind] = true
            if h.kind == "cavity" then
                local pl, ok = h.plug, 0
                local want = ({ earth = T.DIRT, glass = T.GLASS, timber = T.BEAM, salt = T.SALT })[h.plugKind]
                for n = 0, pl.len - 1 do
                    if g:get(pl.sx + pl.dx * n, pl.sy + pl.dy * n) == want then ok = ok + 1 end
                end
                assertTrue(ok == pl.len and pl.len >= 3 and pl.len <= 5, where .. ": the " .. h.plugKind .. " plug is " .. ok .. "/" .. pl.len)
                plugs[h.plugKind], shapes[h.shape] = true, true
            else
                local rise = 0
                local mx = h.side == 1 and h.x0 - 1 or h.x1 + 1
                while g:get(mx, h.y1 + rise + 1) == T.EMPTY do rise = rise + 1 end
                assertTrue(rise >= 10, where .. ": the nook is only " .. rise .. " above the floor")
            end
        end
        -- the treasure room's shelf holds gold, no chest: the upgrades are hidden
        local treasure = 0
        for _, room in ipairs(r.rooms) do
            if room.name == "treasure" then
                treasure = treasure + 1
                for _, c in ipairs(r.chests) do
                    local cx, cy = c.x / 10, c.y / 10
                    assertTrue(c.hidden or not (cx >= room.x and cx < room.x + room.w and cy >= room.y and cy < room.y + room.h),
                        where .. ": a chest in the treasure room")
                end
            end
        end
        assertTrue(treasure == 1, where .. ": " .. treasure .. " treasure rooms")
    end
    local np, ns = 0, 0
    for _ in pairs(plugs) do np = np + 1 end
    for _ in pairs(shapes) do ns = ns + 1 end
    assertTrue(np >= 3 and ns >= 3, "little variety: " .. np .. " plug kinds, " .. ns .. " shapes")
    assertTrue(kinds.cavity and kinds.nook, "not both kinds seen: cavity " .. tostring(kinds.cavity) .. " nook " .. tostring(kinds.nook))
end)

test("rooms: timber - the loft's barrel sets it alight and the ore comes down as nuggets; the barricade burns open", function()
    local CS = require("src.cell_types").SIZE
    local Barrel = require("src.barrel")
    local function blow(a, room)
        local b = room.barrels[1]
        local barrel = Barrel.new(a.world, (b.x + 0.5) * CS, (b.y + 1) * CS - 14, b.kind)
        barrel.armed = true
        a.level.barrels = { barrel }
        a:run(30)
        barrel:explode(a.level, require("src.collision").sandToConvert, a.level.barrels, nil)
    end
    for seed = 1, 8 do
        freshFire(seed)
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        Rooms.setOpenness((seed % 3) / 2)
        local where = "seed " .. seed
        -- the loft
        local room = Rooms.timberLoft(love.math.newRandomGenerator(seed))
        if seed > 4 then Rooms.mirror(room) end
        local sh = room.shelf
        local a = roomArena(room)
        local gold0 = a:count(T.GOLD)
        assertTrue(gold0 >= 12 and a:count(T.BEAM) > 0, where .. ": no load / no timber")
        a:run(120)
        assertTrue(a:count(T.GOLD) == gold0, where .. ": the loft came down by itself")
        blow(a, room)
        a:run(1500) -- (the fire runs along the timber by chance: give the last beam time)
        local up = 0
        for y = sh.loadTop - 1, sh.deck + 1 do
            for x = sh.x0, sh.x1 do
                local t = a.level:getCellType(x, y)
                if t == T.GOLD or t == T.BEAM then up = up + 1 end
            end
        end
        assertTrue(up == 0, where .. ": " .. up .. " cells of the loft still up")
        assertTrue(a:count(T.NUGGET) >= gold0 * 0.5, where .. ": the ore didn't crack (" .. a:count(T.NUGGET) .. " nuggets of " .. gold0 .. " ore)")
        -- the barricade
        freshFire(seed)
        room = Rooms.timberBarricade(love.math.newRandomGenerator(seed))
        if seed > 4 then Rooms.mirror(room) end
        a = roomArena(room)
        local beams0 = a:count(T.BEAM)
        assertTrue(beams0 > 0, where .. ": no barricade")
        a:run(120)
        assertTrue(a:count(T.BEAM) == beams0, where .. ": the barricade went by itself")
        blow(a, room)
        a:run(900)
        -- (bits of it may fall burnt out into the barrel's crater: the way is what counts)
        local bc, left = room.barricade, 0
        for y = bc.ceil + 1, bc.floor - 1 do
            for x = bc.x0, bc.x1 do if a.level:getCellType(x, y) == T.BEAM then left = left + 1 end end
        end
        assertTrue(left == 0, where .. ": " .. left .. " of " .. beams0 .. " timber cells still across the way")
    end
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

test("rooms: a timber shelf now and then - hanging on its timber alone, clear of the ceiling", function()
    local made = 0
    for seed = 1, 30 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 55)
        local room = Rooms.cavern(love.math.newRandomGenerator(seed))
        if Rooms.modify(room, love.math.newRandomGenerator(seed), nil, "timberShelf") then
            made = made + 1
            local sh = room.shelf
            for x = sh.x0 + 2, sh.x1 - 2 do
                assertTrue(room.grid:get(x, sh.loadTop - 1) == T.EMPTY, "seed " .. seed .. ": the load touches the rock")
            end
        end
    end
    assertTrue(made >= 10, "a timber shelf fits only " .. made .. " caverns in 30")
    Rooms.setHeight(40)
end)

test("rooms: the portal is up in the air more often than in the ground - every kind in reach", function()
    local rng = love.math.newRandomGenerator(5)
    local seen, floor = {}, 0
    for i = 1, 300 do
        local v = Rooms.pick(rng, Rooms.GREEN_VARIANTS).name
        seen[v] = (seen[v] or 0) + 1
    end
    assertTrue(seen.floor < 300 * 0.2, "in the ground " .. seen.floor .. " of 300")
    for _, v in ipairs({ "floor", "wall", "air", "ceiling", "glass" }) do
        assertTrue((seen[v] or 0) > 0, v .. " never picked")
        for seed = 1, 6 do
            Rooms.setHeight(seed % 2 == 0 and 40 or 55)
            local room = Rooms.green(love.math.newRandomGenerator(seed), v)
            local h = room.hole
            assertTrue(room.grid:get(h.x, h.y) == T.WIN_HOLE, v .. ": no portal")
            local from = { x = 1, y = room.entry.y - 2 }
            assertTrue(reachable(room.grid, from, { x = h.x, y = h.y - 3 }), v .. " seed " .. seed .. ": not in reach")
            if v == "glass" then
                assertTrue(room.grid:get(h.x, h.y + 3) == T.GLASS and room.grid:get(h.x - 3, h.y) == T.GLASS, "glass: no bowl")
            end
        end
    end
    Rooms.setHeight(40)
end)

test("run: two portals in a level (one up in a room on the way), now and then three late, now and then one with a fork", function()
    local Run = require("levelgen.run")
    local count, levels = {}, 0
    for seed = 1, 6 do
        for i = 2, 12 do
            local p = Run.holeParams(seed, i, "dev")
            p.roomGates = 0
            local r = Generator.generate(p)
            levels = levels + 1
            local n = r.portals and #r.portals or 1
            count[n] = (count[n] or 0) + 1
            -- (an extra portal far from the tee along the way)
            for _, i in ipairs(r.gateCells or {}) do r.grid.cells[i] = T.EMPTY end
            local dist = r.grid:distanceField({ { x = r.start.x, y = r.start.y } },
                function(t) return Grid.PASSABLE[t] or t == T.SAND or t == T.WIN_HOLE end)
            local main = dist[r.hole.y * r.grid.w + r.hole.x + 1] or math.huge
            for _, h in ipairs(r.portals or {}) do
                if h.x ~= r.hole.x or h.y ~= r.hole.y then
                    local d = dist[h.y * r.grid.w + h.x + 1]
                    assertTrue(d and d >= 60 and d >= main * 0.5, "seed " .. seed .. " level " .. i .. ": a portal " .. tostring(d) .. " cells from the tee (the green " .. main .. ")")
                    assertTrue((h.x - r.hole.x) ^ 2 + (h.y - r.hole.y) ^ 2 >= 50 * 50, "seed " .. seed .. " level " .. i .. ": two portals close together")
                end
            end
            for k, h in ipairs(r.portals or { r.hole }) do
                if r.portals and (h.x ~= r.hole.x or h.y ~= r.hole.y) then
                    -- an extra portal floats clear: no rock within 6 cells
                    for y = h.y - 6, h.y + 6 do
                        for x = h.x - 6, h.x + 6 do
                            local t = r.grid:get(x, y)
                            assertTrue(t == T.EMPTY or t == T.WIN_HOLE or t == T.GLASS or t == T.WATER,
                                "seed " .. seed .. " level " .. i .. ": rock (" .. tostring(t) .. ") by the portal at " .. h.x .. "," .. h.y)
                        end
                    end
                end
                assertTrue(r.grid:get(h.x, h.y) == T.WIN_HOLE, "seed " .. seed .. " level " .. i .. ": no portal at " .. h.x .. "," .. h.y)
                assertTrue(connected(r.grid, r.start, { x = h.x, y = h.y - 3 }, r.gateCells),
                    "seed " .. seed .. " level " .. i .. ": the portal at " .. h.x .. "," .. h.y .. " out of reach")
            end
            if p.forceFork then
                local fork = false
                for _, room in ipairs(r.rooms) do if room.name == "fork" then fork = true end end
                assertTrue(fork, "seed " .. seed .. " level " .. i .. ": one portal but no fork")
            end
        end
    end
    assertTrue((count[2] or 0) >= levels * 0.4, "two portals in only " .. tostring(count[2]) .. " of " .. levels)
end)

test("run: the first level has the tee in the middle and a portal each way, both in reach", function()
    local Run = require("levelgen.run")
    local Generator = require("levelgen.generator")
    for seed = 1, 6 do
        local p = Run.holeParams(seed, 1, "story", "course")
        p.theme = "course"
        local r = Generator.generate(p)
        assertTrue(r.portals and #r.portals == 2, "seed " .. seed .. ": portals " .. tostring(r.portals and #r.portals))
        local a, b = r.portals[1], r.portals[2]
        assertTrue((a.x - r.start.x) * (b.x - r.start.x) < 0, "seed " .. seed .. ": both portals on one side")
        local w = r.grid.w
        assertTrue(math.abs(r.start.x - w / 2) < w * 0.2, "seed " .. seed .. ": the tee at " .. r.start.x .. " of " .. w)
        -- a high hall round the tee (behind the menu's title), no bars
        assertTrue(r.start.y >= 80 and r.grid.h - r.start.y >= 80, "seed " .. seed .. ": rows over / under the tee " .. r.start.y .. " / " .. (r.grid.h - r.start.y))
        local tall = 0
        for x = r.start.x - 20, r.start.x + 20, 4 do
            local air = 0
            for y = r.start.y, 0, -1 do if r.grid:get(x, y) == T.EMPTY then air = air + 1 elseif r.grid:get(x, y) == T.STONE or r.grid:get(x, y) == T.DIRT then break end end
            if air >= 45 then tall = tall + 1 end
        end
        assertTrue(tall >= 7, "seed " .. seed .. ": a low hall (" .. tall .. " of 11 columns tall)")
        for _, h in ipairs(r.portals) do
            assertTrue(reachable(r.grid, r.start, { x = h.x, y = h.y - 3 }), "seed " .. seed .. ": no way to the portal at " .. h.x)
        end
        local data = require("levelgen.export").toTable(r.grid, r, {})
        assertTrue(data.portals and #data.portals == 2, "export: the portals")
    end
end)

test("run: the menu's level is the run's first - built ahead (Run.prepare), the same as built at the start", function()
    local Run = require("levelgen.run")
    for _, seed in ipairs({ 11, 1765000000 }) do
        local data = Run.prepare(seed, { mode = "story" })
        assertTrue(Run.pending and Run.pending.prebuilt == data, "kept for Run.start")
        local again = Run.new(seed, { mode = "story" }):buildHole()
        assertTrue(data.startX == again.startX and data.startY == again.startY, "seed " .. seed .. ": another tee")
        for y, row in pairs(data.cells) do
            for x, t in pairs(row) do
                assertTrue(again.cells[y] and again.cells[y][x] == t, "seed " .. seed .. ": another cell at " .. x .. "," .. y)
            end
        end
        Run.pending = nil
    end
end)

test("run: every level from the third has a flavour, never the same twice in a row, and it changes the rooms", function()
    local Run = require("levelgen.run")
    local Course = require("levelgen.course")
    local seen = {}
    for seed = 1, 5 do
        local prev, prevTheme
        for i = 1, 16 do
            local p = Run.holeParams(seed, i, "dev")
            if i < 3 then
                assertTrue(p.flavour == nil, "a flavour on level " .. i)
            else
                assertTrue(p.flavour ~= nil, "no flavour on level " .. i)
                -- (in one biome: a new biome is a change of its own)
                if p.theme == prevTheme then
                    assertTrue(p.flavour ~= prev, "seed " .. seed .. ": " .. p.flavour .. " twice in a row at level " .. i)
                end
                seen[p.flavour] = true
            end
            prev, prevTheme = p.flavour, p.theme
        end
    end
    local n = 0
    for _ in pairs(seen) do n = n + 1 end
    assertTrue(n >= 6, "only " .. n .. " flavours in 70 levels")
    -- two biomes offered for the same levels (the map's branches) mostly differ
    local differ, all = 0, 0
    for seed = 1, 10 do
        for i = 3, 12 do
            all = all + 1
            if Run.pickFlavour(seed, i, "salt") ~= Run.pickFlavour(seed, i, "bog") then differ = differ + 1 end
        end
    end
    assertTrue(differ >= all * 0.6, "the branches share a flavour in " .. (all - differ) .. " of " .. all)
    -- a flooded level has more water rooms than a furnace one
    local function count(id, names)
        local f
        for _, x in ipairs(Run.FLAVOURS) do if x.id == id then f = x end end
        local k = 0
        for seed = 1, 12 do
            local p = Run.holeParams(seed, 6, "dev", "classic")
            p.flavour, p.flavourRooms, p.flavourMod = f.id, f.rooms, f.mod
            for _, r in ipairs(Course.generate(p).rooms) do if names[r.name] then k = k + 1 end end
        end
        return k
    end
    local wet = { lake = true, siphon = true, pond = true, dam = true, ["flooded gallery"] = true, ["flooded chamber"] = true }
    local wetF, wetI = count("flooded", wet), count("inferno", wet)
    assertTrue(wetF > wetI * 1.5, "the flooded halls aren't wetter: " .. wetF .. " wet rooms against " .. wetI)
end)

test("rooms: the great hall - twice as tall, two or three rooms wide, ledges in the air; in every other level of a run", function()
    for seed = 1, 6 do
        Rooms.setHeight(seed % 2 == 0 and 40 or 56)
        local room = Rooms.greatHall(love.math.newRandomGenerator(seed))
        local air = 0
        for i = 1, room.w * room.h do if room.grid.cells[i] == T.EMPTY then air = air + 1 end end
        assertTrue(room.h >= Rooms.H * 2 - 1 and room.w >= 90, "seed " .. seed .. ": " .. room.w .. " x " .. room.h)
        assertTrue(air > room.w * room.h * 0.4, "seed " .. seed .. ": only " .. air .. " cells of air")
    end
    Rooms.setHeight(40)
    local Run = require("levelgen.run")
    local Course = require("levelgen.course")
    local halls, levels = 0, 0
    for seed = 1, 4 do
        for i = 3, 10 do
            levels = levels + 1
            for _, r in ipairs(Course.generate(Run.holeParams(seed, i, "dev")).rooms) do
                if r.name == "great hall" then halls = halls + 1; break end
            end
        end
    end
    assertTrue(halls >= levels * 0.3 and halls <= levels * 0.8, halls .. " great halls in " .. levels .. " levels")
end)

test("rooms: stonework in what the biome has (one material a room, stone some of the time), the way still open", function()
    local Course = require("levelgen.course")
    local allowed = { salt = { [T.SALT] = true, [T.BEAM] = true, [T.GLASS] = true },
                      ice = { [T.ICE] = true, [T.GLASS] = true, [T.BEAM] = true },
                      bog = { [T.BEAM] = true, [T.DIRT] = true } }
    local dressed, total, kinds = 0, 0, {}
    for theme, set in pairs(allowed) do
        for seed = 1, 6 do
            local r = Course.generate(params({ archetype = "rooms", seed = seed, theme = theme, roomCount = 8, roomGates = 0, width = 120 }))
            for _, room in ipairs(r.rooms) do
                -- (of the rooms not left in stone: some have no stonework to rebuild)
                if room.material and room.material ~= T.STONE then total = total + 1 end
                if room.structure then
                    dressed = dressed + 1
                    kinds[room.structure] = true
                    assertTrue(set[room.structure], theme .. ": " .. room.name .. " dressed in " .. room.structure)
                end
            end
            assertTrue(reachable(r.grid, r.start, { x = r.hole.x, y = r.hole.y - 3 }), theme .. " seed " .. seed .. ": no way to the hole")
        end
    end
    Rooms.setTheme(nil)
    assertTrue(dressed >= total * 0.3, "dressed only " .. dressed .. " of " .. total)
    local n = 0
    for _ in pairs(kinds) do n = n + 1 end
    assertTrue(n >= 4, "materials used: " .. n)
    -- nothing that holds water in or a fill up changes
    Rooms.setTheme("ice")
    local rng = love.math.newRandomGenerator(3)
    for _ = 1, 10 do
        local room = Rooms.ALL["great hall"](rng)
        if Rooms.dressStructure(room, rng, T.ICE) then
            local g = room.grid
            for y = 0, room.h - 1 do for x = 0, room.w - 1 do
                if g:get(x, y) == T.ICE then
                    for dy = -1, 1 do for dx = -1, 1 do
                        local t = g:get(x + dx, y + dy)
                        assertTrue(t ~= T.WATER and t ~= T.LAVA and t ~= T.SAND, "ice next to " .. tostring(t) .. " at " .. x .. "," .. y)
                    end end
                end
            end end
        end
    end
    Rooms.setTheme(nil)
end)

test("traps: pillar walls of what the biome has (stone a quarter of the time); each opens to its barrel", function()
    local CS = require("src.cell_types").SIZE
    local Barrel = require("src.barrel")
    -- the mix: stone about a quarter, the biome's own material most
    local own = { glass = T.GLASS, salt = T.SALT, ice = T.ICE }
    for theme, t in pairs(own) do
        Rooms.setTheme(theme)
        local rng = love.math.newRandomGenerator(7)
        local n, stone, mine = 400, 0, 0
        for _ = 1, n do
            local m = Rooms.trapMaterial(rng)
            if m == T.STONE then stone = stone + 1 elseif m == t then mine = mine + 1 end
        end
        assertTrue(stone > n * 0.15 and stone < n * 0.35, theme .. ": stone " .. stone .. " of " .. n)
        assertTrue(mine > n * 0.45, theme .. ": its own material only " .. mine .. " of " .. n)
    end
    -- every material opens to the barrel standing at its foot
    local keepStone, keepList = Rooms.TRAP_STONE, Rooms.TRAP_MATERIALS.default
    Rooms.setTheme(nil)
    Rooms.TRAP_STONE = 0
    for _, m in ipairs({ T.GLASS, T.SALT, T.ICE, T.GOLD, T.DIRT }) do
        Rooms.TRAP_MATERIALS.default = { [m] = 1 }
        local opened = 0
        for seed = 1, 4 do
            freshFire(seed)
            Rooms.setHeight(seed % 2 == 0 and 40 or 55)
            Rooms.setOpenness(0.7)
            local room
            for k = 0, 30 do -- (a solid wall: no joint)
                room = Rooms.rockWall(love.math.newRandomGenerator(seed * 100 + k))
                if room.variant == "rock" then break end
            end
            assertTrue(room.material == m, "material " .. m .. ": built of " .. tostring(room.material))
            local a = roomArena(room)
            a:run(60)
            assertTrue(not pillarOpen(a, room), "material " .. m .. " seed " .. seed .. ": open from the start")
            local b = room.barrels[1]
            local barrel = Barrel.new(a.world, (b.x + 0.5) * CS, (b.y + 1) * CS - 14, b.kind)
            barrel.armed = true
            a.level.barrels = { barrel }
            a:run(20)
            barrel:explode(a.level, require("src.collision").sandToConvert, a.level.barrels, nil)
            a:run(m == T.SALT and 900 or 300)
            if pillarOpen(a, room) then opened = opened + 1 end
        end
        assertTrue(opened >= 3, "material " .. m .. ": the barrel opened " .. opened .. " walls of 4")
    end
    Rooms.TRAP_STONE, Rooms.TRAP_MATERIALS.default = keepStone, keepList
    Rooms.setHeight(40); Rooms.setOpenness(0.7)
end)

return tests
