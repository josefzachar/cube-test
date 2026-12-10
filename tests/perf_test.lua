-- tests/perf_test.lua - The frame profiler (src/perf.lua) and the fixes it
-- led to: no work that grows with the level's size while nothing happens,
-- an old level is let go when the next one starts

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Perf = require("src.perf")

local T = CellTypes.TYPES

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

test("profiler: sections add up per frame, a long frame is a spike with its top section named", function()
    local saved = { Perf.onFrame, Perf.onSpike, Perf.budget, Perf.SPIKE_FACTOR, Perf.LOG_FILE, Perf.context }
    Perf.reset()
    Perf.context = nil
    Perf.LOG_FILE = "perf_spikes_test.log"
    Perf.budget, Perf.SPIKE_FACTOR = 0.001, 2
    local seen
    Perf.onSpike = function(f) seen = f end
    local function busy(s) local t = Perf.now(); while Perf.now() - t < s do end end
    for i = 1, 35 do
        Perf.frameBegin()
        local t = Perf.now()
        local t2 = Perf.now()
        busy(i == 35 and 0.004 or 0)
        Perf.add("update.slowThing", t2)
        Perf.add("update", t)
        Perf.count("cellsSim", 7)
        Perf.frameEnd()
    end
    local f = Perf.history()[#Perf.history()]
    Perf.onFrame, Perf.onSpike, Perf.budget, Perf.SPIKE_FACTOR, Perf.LOG_FILE, Perf.context = unpack(saved)
    love.filesystem.remove("perf_spikes_test.log")
    assertTrue(seen == f, "the slow frame wasn't a spike")
    assertTrue(f.s["update.slowThing"] >= 0.004 and f.s.update >= f.s["update.slowThing"], "sections")
    assertTrue(f.total >= f.s.update and f.c.cellsSim == 7, "total / counters")
    assertTrue(Perf.describe(f):find("update.slowThing", 1, true), "the report doesn't name the slow section")
    Perf.reset()
end)

test("fire: the stray-cell cleanup walks only fire and smoke, not the level (no work in a big quiet level)", function()
    local Fire = require("src.fire")
    local a = Arena.new(400, 200)
    a:fill(1, 190, 398, 197, T.STONE)
    a.level:setCellType(100, 50, T.SMOKE)                 -- untracked smoke: tracked (thins out soon)
    a.level:setCellType(300, 150, T.FIRE)                 -- untracked fire: tracked (goes out soon)
    -- (cells are never read through level.cells by the cleanup: count reads)
    local reads = 0
    local cells = a.level.cells
    local proxy = setmetatable({}, { __index = function(_, y) reads = reads + 1; return cells[y] end })
    Fire.cleanupCounter = 29
    a.level.cells = proxy
    local ok, err = pcall(Fire.cleanupStrayCells, a.level)
    a.level.cells = cells
    assertTrue(ok, tostring(err))
    assertTrue(reads < 100, "the cleanup read " .. reads .. " rows")
    local sm = Fire.smokeCells[Fire.key(100, 50)]
    assertTrue(sm and sm.lifetime > 0 and sm.lifetime < 1, "stray smoke not tracked")
    Fire.smokeCells[Fire.key(100, 50)] = nil
    assertTrue(Fire.fireCells[Fire.key(300, 150)], "stray fire not tracked")
end)

test("a new hole lets the old level go (its Box2D world is destroyed)", function()
    local Game = require("src.game")
    local probe = setmetatable({}, { __mode = "k" })
    Game.init(Game.MODES.PLAY, 1)
    probe[Game.level] = true
    Game.init(Game.MODES.PLAY, 1)
    collectgarbage("collect"); collectgarbage("collect")
    assertTrue(next(probe) == nil, "the old level is still referenced")
end)

test("drawing: scanning the screen draws the same picture as walking every cell of a type", function()
    local Renderer = require("src.renderer")
    local Camera = require("src.camera")
    local a = Arena.new(120, 60)
    a:fill(1, 50, 118, 57, T.STONE)
    a:fill(10, 30, 40, 49, T.WATER)
    a:fill(50, 40, 70, 49, T.SAND)
    a:fill(80, 20, 90, 49, T.GLASS)
    a:fill(95, 45, 100, 49, T.LAVA)
    a:run(1)
    local level = a.level
    Camera.x, Camera.y = 600, 300
    local function shot(forceScan)
        local saved = level.typeCount
        if forceScan then level.typeCount = { [T.WATER] = 1e9 } end
        local canvas = love.graphics.newCanvas(1200, 600)
        love.graphics.push("all")
        love.graphics.setCanvas(canvas)
        love.graphics.clear(0, 0, 0, 1)
        Renderer.drawLevel(level, false)
        love.graphics.pop()
        level.typeCount = saved
        return canvas:newImageData()
    end
    shot(false) -- (the first draw builds the static canvas, switching canvases)
    local walk, scan = shot(false), shot(true)
    local diff = 0
    for y = 0, 599, 3 do
        for x = 0, 1199, 3 do
            local r1, g1, b1 = walk:getPixel(x, y)
            local r2, g2, b2 = scan:getPixel(x, y)
            if math.abs(r1 - r2) + math.abs(g1 - g2) + math.abs(b1 - b2) > 0.02 then diff = diff + 1 end
        end
    end
    assertTrue(diff == 0, diff .. " pixels differ")
end)

return tests
