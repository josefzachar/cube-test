-- src/benchmark.lua - Deterministic performance benchmark
--
-- Run with:  love . --bench
-- Plays a fixed scenario with a fixed timestep and prints frame-time statistics,
-- then quits. Used to compare performance before/after engine changes.

local Game = require("src.game")
local Draw = require("src.draw")
local CellTypes = require("src.cell_types")

local Benchmark = {}

local SEED = 42
local DT = 1 / 60
local WARMUP_FRAMES = 30

-- Scenario phases (frame counts at 60 fps)
local PHASES = {
    { name = "idle",   frames = 240 },  -- level at rest, ball resting
    { name = "sand",   frames = 480 },  -- sand + water poured over the whole level
    { name = "shots",  frames = 480 },  -- hard shots into the terrain
}

local SHOTS = {  -- frame (within "shots" phase) -> direction
    [1]   = { x =  0.7, y = -0.7 },
    [120] = { x = -0.8, y = -0.6 },
    [240] = { x =  0.9, y =  0.4 },
    [360] = { x = -0.6, y =  0.8 },
}

local function percentile(sorted, p)
    if #sorted == 0 then return 0 end
    local idx = math.max(1, math.min(#sorted, math.ceil(#sorted * p)))
    return sorted[idx]
end

local function summarize(samples)
    local sorted = {}
    local sum = 0
    for i, v in ipairs(samples) do sorted[i] = v; sum = sum + v end
    table.sort(sorted)
    return {
        avg = #samples > 0 and sum / #samples or 0,
        p95 = percentile(sorted, 0.95),
        max = sorted[#sorted] or 0,
    }
end

-- Pour sand and water into every empty cell in a band across the upper part of the level
local function pourMaterials(level)
    local EMPTY = CellTypes.TYPES.EMPTY
    local top = 2
    local bottom = math.floor(level.height * 0.35)
    local count = 0
    for y = top, bottom do
        for x = 1, level.width - 2 do
            if level:getCellType(x, y) == EMPTY and math.random() < 0.35 then
                local t = (math.random() < 0.7) and CellTypes.TYPES.SAND or CellTypes.TYPES.WATER
                level:setCellType(x, y, t)
                count = count + 1
            end
        end
    end
    level:activateFallingMaterialClusters()
    return count
end

function Benchmark.run(args)
    local seed = SEED
    for i, a in ipairs(args or {}) do
        if a == "--seed" and args[i + 1] then seed = tonumber(args[i + 1]) end
    end

    -- Make the level generator deterministic. Cell.new() used to reseed the global
    -- RNG with os.time(), so neutralise reseeding for the duration of the benchmark.
    math.randomseed(seed)
    local realRandomseed = math.randomseed
    math.randomseed = function() end

    io.stdout:setvbuf("no")
    Game.currentMode = Game.MODES.SANDBOX
    local initStart = love.timer.getTime()
    Game.init(Game.MODES.SANDBOX)
    local initMs = (love.timer.getTime() - initStart) * 1000
    Game.mobileUI = nil
    print(string.format("[bench] level %dx%d  init %.1f ms  box2d bodies %d",
        Game.level.width, Game.level.height, initMs, Game.world:getBodyCount()))
    for _, a in ipairs(args or {}) do
        if a == "--debug" then
            Game.debug = true
            require("src.debug").showActiveCells = true
        end
    end

    local state = {
        phaseIndex = 1,
        phaseFrame = 0,
        warmup = WARMUP_FRAMES,
        results = {},
        cur = nil,
    }

    local function startPhase()
        local phase = PHASES[state.phaseIndex]
        state.cur = { name = phase.name, update = {}, draw = {}, level = {}, physics = {}, cells = {}, bodies = {} }
        state.phaseFrame = 0
        if phase.name == "sand" then
            local n = pourMaterials(Game.level)
            state.cur.note = n .. " cells poured"
        end
        collectgarbage("collect")
    end
    startPhase()

    function love.update()
        if state.warmup > 0 then
            state.warmup = state.warmup - 1
            Game.update(DT)
            return
        end

        local phase = PHASES[state.phaseIndex]
        state.phaseFrame = state.phaseFrame + 1

        if phase.name == "shots" and SHOTS[state.phaseFrame] and Game.ball then
            Game.ball:shoot(SHOTS[state.phaseFrame], 2000)
        end

        local t0 = love.timer.getTime()
        Game.update(DT)
        local t1 = love.timer.getTime()

        local cur = state.cur
        cur.update[#cur.update + 1] = (t1 - t0) * 1000
        if state.phaseFrame % 60 == 0 then
            print(string.format("[bench] %s frame %d  update %.2f ms", phase.name, state.phaseFrame, (t1 - t0) * 1000))
        end
        local ps = Game.level and Game.level.perfStats
        if ps then
            cur.level[#cur.level + 1] = (ps.totalFrameTime or 0) * 1000
            cur.physics[#cur.physics + 1] = (ps.physicsStep or 0) * 1000
            cur.cells[#cur.cells + 1] = (ps.sandWaterUpdate or 0) * 1000
            cur.bodies[#cur.bodies + 1] = (ps.physicsBodyManagement or 0) * 1000
        end
    end

    function love.draw()
        if state.warmup > 0 then
            Draw.draw(Game)
            return
        end

        local t0 = love.timer.getTime()
        Draw.draw(Game)
        local t1 = love.timer.getTime()
        local cur = state.cur
        cur.draw[#cur.draw + 1] = (t1 - t0) * 1000
    end

    -- Phase transitions run at the end of each update so the benchmark finishes
    -- even if the OS skips draws (e.g. window hidden)
    local update = love.update
    function love.update(dt)
        update(dt)
        if state.warmup > 0 then return end
        local cur = state.cur
        local phase = PHASES[state.phaseIndex]
        if state.phaseFrame >= phase.frames then
            table.insert(state.results, cur)
            state.phaseIndex = state.phaseIndex + 1
            if state.phaseIndex > #PHASES then
                Benchmark.report(state.results)
                math.randomseed = realRandomseed
                love.event.quit()
            else
                startPhase()
            end
        end
    end
end

function Benchmark.report(results)
    print("")
    print("=== BENCHMARK (ms per frame, fixed dt 1/60) ===")
    print(string.format("%-6s | %-20s | %-20s | %-20s | %-20s | %s",
        "phase", "update avg/p95/max", "  level sim", "  box2d step", "draw (cpu)", "note"))
    local totalUpdate, totalDraw, n = 0, 0, 0
    for _, r in ipairs(results) do
        local u, l, p, d = summarize(r.update), summarize(r.level), summarize(r.physics), summarize(r.draw)
        print(string.format("%-6s | %6.2f %6.2f %6.2f | %6.2f %6.2f %6.2f | %6.2f %6.2f %6.2f | %6.2f %6.2f %6.2f | %s",
            r.name, u.avg, u.p95, u.max, l.avg, l.p95, l.max, p.avg, p.p95, p.max, d.avg, d.p95, d.max, r.note or ""))
        for _, v in ipairs(r.update) do totalUpdate = totalUpdate + v end
        for _, v in ipairs(r.draw) do totalDraw = totalDraw + v end
        n = n + #r.update
    end
    print(string.format("TOTAL  | update avg %.2f ms | draw avg %.2f ms | frames %d",
        totalUpdate / n, totalDraw / n, n))
    print("level sim breakdown (avg/p95): cell simulation | sand/water body sync")
    for _, r in ipairs(results) do
        local c, b = summarize(r.cells), summarize(r.bodies)
        print(string.format("  %-6s %6.2f %6.2f | %6.2f %6.2f", r.name, c.avg, c.p95, b.avg, b.p95))
    end
    print("")
end

return Benchmark
