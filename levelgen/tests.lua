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

return tests
