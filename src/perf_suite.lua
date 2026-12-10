-- src/perf_suite.lua - Performance scenarios: `love . --perf [name ...]`
--
-- Plays scripted scenarios in the real game (real levels, real drawing, a
-- fixed 1/60 s step) with the frame profiler (src/perf.lua) on, then prints
-- a report: per scenario the frame times (avg / p95 / max), the sections
-- that cost the most, the counters (cells simulated, chunks awake on and off
-- screen, bodies, contacts, memory the frames allocate), the worst frames
-- with what was going on in them, and whether it fits the budgets.
-- The report is also saved as perf_report.txt in the save directory.
--
-- Synthetic scenarios isolate one thing (an idle level, a pan across it,
-- everything at once); the "run" scenarios are game tests: a bot plays the
-- first holes of story runs (it shoots at the hole whenever the ball rests).
--
-- Budgets are for a desktop Mac: a phone is about 3-4x slower, so a frame
-- here should fit in a quarter of the 16.7 ms (DESKTOP_BUDGET).

local Perf = require("src.perf")

local Suite = {}

local DT = 1 / 60
local WARMUP = 20                 -- frames after a scenario starts (level build) not measured
Suite.DESKTOP_BUDGET = 4.5        -- ms of update + draw a desktop frame may take (p95)
Suite.SPIKE_MS = 8                -- ms: a frame this long here is a dropped frame on a phone

local function Game() return require("src.game") end

-- ---------------------------------------------------------------------------
-- The bot: whenever the ball rests, a shot towards the hole

local function botShoot(state, frame)
    local G = Game()
    local ball, level = G.ball, G.level
    if not ball or not ball.body or ball.voided or ball.hasWon or G.gameWon then return end
    if G.run and G.run.state ~= "playing" then return end
    if ball:isMoving() then state.restFrames = 0; return end
    state.restFrames = (state.restFrames or 0) + 1
    if state.restFrames < 20 then return end
    state.restFrames = 0
    local CS = require("src.cell_types").SIZE
    local bx, by = ball.body:getPosition()
    local hx, hy = level.winHoleX, level.winHoleY
    if not hx then
        local data = G.run and G.run.data
        hx, hy = data and data.winHoleX * CS, data and data.winHoleY * CS
    end
    hx, hy = hx or bx + 500, hy or by
    local dx, dy = hx - bx, hy - by
    local dist = math.sqrt(dx * dx + dy * dy)
    dy = dy - dist * (0.4 + math.random() * 0.4) -- (lob it)
    local len = math.sqrt(dx * dx + dy * dy)
    local power = math.max(400, math.min(2000, dist * (0.9 + math.random() * 0.6)))
    ball:shoot({ x = dx / len, y = dy / len }, power)
    G.attempts = (G.attempts or 0) + 1
end

-- ---------------------------------------------------------------------------
-- Scenarios

local function lab() require("levelgen.run").startLab() end

local function labChaos(frame)
    if frame ~= 60 then return end
    local L = Game().level
    for _, b in ipairs(L.barrels) do if b.kind == "explosive" then b.pendingExplosion = true end end
    require("src.glass").shatter(L, 226, 55, 6, 0, 0, 80)             -- the sand hopper's glass floor
    for x = 310, 330 do for y = 55, 57 do L:setCellType(x, y, 4) end end -- the water tank's ice floor
    require("src.fire").createFire(L, 480, 86)                         -- the bog gas
    for x = 145, 149 do L:setCellType(x, 43, 0) end                      -- the glass neck
    for x = 556, 560 do L:setCellType(x, 44, 0) end                      -- the salt neck
    for x = 356, 410, 3 do L:setCellType(x, 15, 0) end                    -- icicle roots
    Perf.note("chaos: barrels, hopper, tank, gas fire, necks, icicles")
end

Suite.SCENARIOS = {
    { name = "lab-idle", frames = 600,
      about = "the materials lab at rest, the ball on the tee: nothing should cost anything",
      setup = lab },
    { name = "lab-gc", frames = 900,
      about = "the lab at rest with the garbage collector running all the time (setpause 100): what its steps cost in a big heap",
      setup = function() lab(); collectgarbage("setpause", 100) end,
      teardown = function() collectgarbage("setpause", 200) end },
    { name = "lab-pan", frames = 900,
      about = "the ball (and the camera) jumps along the lab every second: drawing new places, bodies around the ball",
      setup = lab,
      act = function(frame)
          if frame % 60 ~= 1 then return end
          local G = Game()
          local CS = require("src.cell_types").SIZE
          local x = 16 + math.floor(frame / 60) * 40
          if x < 630 then G.ball:reset((x + 0.5) * CS, 120 * CS) end
      end },
    { name = "lab-chaos", frames = 900,
      about = "everything in the lab set off at once (frame 60), the camera in the middle (the ice)",
      setup = lab,
      act = function(frame)
          if frame == 1 then
              local CS = require("src.cell_types").SIZE
              Game().ball:reset(330.5 * CS, 140 * CS)
          end
          labChaos(frame)
      end },
    { name = "lab-chaos-far", frames = 900,
      about = "the same chaos, the camera far away at the tee: the cost of work nobody sees",
      setup = lab, act = labChaos },
}

-- Rooms of the later levels built on their own (a level of the rooms named,
-- the theme named, at `stage`): the bot plays through them
local function roomsLevel(plan, theme, stage)
    return function()
        local Run = require("levelgen.run")
        local orig, origFlavour = Run.holeParams, Run.applyFlavour
        -- (no level flavour: its shape tuning and modifier are noise for a
        -- fixed room plan)
        Run.applyFlavour = function() end
        Run.holeParams = function(...)
            local p = orig(...)
            p.roomPlan, p.theme, p.stage, p.surprise = plan, theme, stage or 6, nil
            p.flavour, p.flavourRooms, p.flavourMod, p.bigRoom = nil, nil, nil, nil
            return p
        end
        -- (the named theme wins: the run's biome for the hole's stretch -
        -- Run:buildHole builds a hole in the biome chosen for it)
        local origNew = Run.new
        Run.new = function(...)
            local r = origNew(...)
            if theme then r.biomes = { [r:actOf(3)] = theme } end
            return r
        end
        local ok, err = pcall(Run.start, 5, { mode = "dev", hole = 3 })
        Run.new = origNew
        Run.holeParams, Run.applyFlavour = orig, origFlavour
        if not ok then error(err) end
    end
end
table.insert(Suite.SCENARIOS, { name = "rooms-water", frames = 1200, run = true,
    about = "a level of a flooded chamber, a steam chimney, a flooded gallery, a lake (volcanic): the bot shoots",
    setup = roomsLevel("flooded chamber,steam chimney,flooded gallery,lake", "volcanic"),
    act = function(frame, state) botShoot(state, frame) end })
table.insert(Suite.SCENARIOS, { name = "rooms-hall", frames = 1200, run = true,
    about = "two great halls (~110 rows tall, a lake, ledges in the air) and a cavern: the bot shoots across them",
    setup = roomsLevel("great hall,cavern,great hall", "classic"),
    act = function(frame, state)
        if frame == 200 or frame == 700 then love.graphics.captureScreenshot(string.format("perf_hall_%d.png", frame)) end
        botShoot(state, frame)
    end })
table.insert(Suite.SCENARIOS, { name = "rooms-flooded", frames = 900, run = true,
    about = "two flooded chambers (water) and a pond, then the same deep in the fire caves (lava under stepping stones): the bot shoots",
    setup = roomsLevel("flooded chamber,pond,flooded chamber", "classic"),
    act = function(frame, state) botShoot(state, frame) end })
table.insert(Suite.SCENARIOS, { name = "rooms-lava", frames = 900, run = true,
    about = "a flooded chamber of lava (level 9), a lava river: lava under stepping stones, the bot shoots",
    setup = roomsLevel("flooded chamber,lava river,flooded chamber", "volcanic", 9),
    act = function(frame, state)
        if frame == 120 then love.graphics.captureScreenshot("perf_lava_120.png") end
        botShoot(state, frame)
    end })

-- The desert (src/wind.lua): dunes, gusts every 2-3 s here (not 7-13) so the
-- 900 frames see several - the wind's sand sampling at its worst
local windCalm
table.insert(Suite.SCENARIOS, { name = "rooms-desert", frames = 900, run = true,
    about = "a desert level (dunes, a bunker, a sand hopper, a cavern), a gust every 2-3 s: the bot shoots",
    setup = function()
        local Wind = require("src.wind")
        windCalm = Wind.CALM
        Wind.CALM = { 2, 3 }
        roomsLevel("cavern,bunker,sand hopper,cavern", "desert")()
    end,
    teardown = function() require("src.wind").CALM = windCalm end,
    act = function(frame, state)
        if frame == 300 then love.graphics.captureScreenshot("perf_desert_300.png") end
        botShoot(state, frame)
    end })

-- A biome as the menu's Biomes plays it (its own shape, rules, weather)
for _, b in ipairs({ "ice", "volcanic", "bog", "salt", "glass" }) do
    table.insert(Suite.SCENARIOS, { name = "biome-" .. b, frames = (b == "bog" or b == "salt") and 2400 or 900, run = true, -- (the bog's gas, the salt mine's drips gather over a while)
        about = "a level of the " .. b .. " biome (Biomes menu, hole 3): the bot shoots",
        setup = function() require("levelgen.run").start(7, { mode = "dev", biome = b, hole = 3 }) end,
        act = function(frame, state)
            if frame == 300 then love.graphics.captureScreenshot("perf_" .. b .. "_300.png") end
            botShoot(state, frame)
        end })
end

-- Game tests: the bot plays holes of a story run
for _, seed in ipairs({ 1, 2 }) do
    for hole = 1, 6 do
        table.insert(Suite.SCENARIOS, {
            name = string.format("run%d-hole%d", seed, hole), frames = 900, run = true,
            about = string.format("story run seed %d, hole %d: the bot shoots at the hole", seed, hole),
            setup = function()
                local Run = require("levelgen.run")
                Run.start(seed, { mode = "story", hole = hole })
            end,
            act = function(frame, state) botShoot(state, frame) end,
        })
    end
end

-- ---------------------------------------------------------------------------
-- Statistics

local function stats(list)
    local n = #list
    if n == 0 then return { avg = 0, p95 = 0, max = 0 } end
    local sorted, sum = {}, 0
    for i, v in ipairs(list) do sorted[i] = v; sum = sum + v end
    table.sort(sorted)
    return { avg = sum / n, p95 = sorted[math.max(1, math.ceil(n * 0.95))], max = sorted[n] }
end

local function ms(x) return string.format("%6.2f", x) end

local function summarize(sc, frames)
    local r = { name = sc.name, about = sc.about, frames = #frames }
    local work, upd, drw, pres = {}, {}, {}, {}
    local sections, counters = {}, {}
    local gcs, alloc = 0, 0
    for i, f in ipairs(frames) do
        local u, d = (f.s.update or 0) * 1000, (f.s.draw or 0) * 1000
        work[i], upd[i], drw[i], pres[i] = u + d, u, d, (f.s.present or 0) * 1000
        for name, v in pairs(f.s) do
            if name:find("%.") then
                local sec = sections[name] or { name = name, list = {} }
                sections[name] = sec
                sec.list[#sec.list + 1] = v * 1000
            end
        end
        for k, v in pairs(f.c) do
            if type(v) == "number" then
                local c = counters[k] or { sum = 0, max = -math.huge }
                counters[k] = c
                c.sum, c.max = c.sum + v, math.max(c.max, v)
            end
        end
        if f.gc then gcs = gcs + 1 end
        alloc = alloc + (f.c.allocKB or 0)
    end
    r.work, r.update, r.draw, r.present = stats(work), stats(upd), stats(drw), stats(pres)
    r.sections = {}
    for _, sec in pairs(sections) do
        -- (a section missing in a frame cost nothing there)
        while #sec.list < #frames do sec.list[#sec.list + 1] = 0 end
        local st = stats(sec.list)
        st.name = sec.name
        r.sections[#r.sections + 1] = st
    end
    table.sort(r.sections, function(a, b) return a.p95 + a.max * 0.1 > b.p95 + b.max * 0.1 end)
    r.counters = counters
    r.gcs, r.allocPerFrame = gcs, alloc / math.max(1, #frames)
    -- the worst frames (by update + draw)
    local idx = {}
    for i = 1, #frames do idx[i] = i end
    table.sort(idx, function(a, b) return work[a] > work[b] end)
    r.worst = {}
    for k = 1, math.min(3, #idx) do
        local f = frames[idx[k]]
        r.worst[k] = { frame = f.suiteFrame, work = work[idx[k]], text = Perf.describe(f) }
    end
    r.spikes = 0
    for _, w in ipairs(work) do if w > Suite.SPIKE_MS then r.spikes = r.spikes + 1 end end
    r.ok = r.work.p95 <= Suite.DESKTOP_BUDGET and r.spikes <= math.max(1, #frames * 0.01)
    return r
end

local function report(results)
    local out = {}
    local function p(fmt, ...) out[#out + 1] = string.format(fmt, ...) end
    p("=== PERF SUITE (ms; desktop budget: update+draw p95 <= %.1f, frames over %.0f ms <= 1%%) ===",
        Suite.DESKTOP_BUDGET, Suite.SPIKE_MS)
    p("%-15s %-4s | %-20s | %-20s | %-20s | %6s | %-14s | %s", "scenario", "", "update+draw avg p95 max",
        "update avg p95 max", "draw avg p95 max", "spikes", "alloc KB/frame", "heap MB, full GC ms")
    for _, r in ipairs(results) do
        p("%-15s %-4s | %s %s %s | %s %s %s | %s %s %s | %6d | %14.0f | %.0f, %.0f", r.name, r.ok and "ok" or "SLOW",
            ms(r.work.avg), ms(r.work.p95), ms(r.work.max), ms(r.update.avg), ms(r.update.p95), ms(r.update.max),
            ms(r.draw.avg), ms(r.draw.p95), ms(r.draw.max), r.spikes, r.allocPerFrame, r.heapMB or 0, r.fullGC or 0)
    end
    for _, r in ipairs(results) do
        p("")
        p("--- %s: %s", r.name, r.about)
        p("  sections (avg / p95 / max ms):")
        for k = 1, math.min(8, #r.sections) do
            local s = r.sections[k]
            if s.max >= 0.05 then p("    %-24s %s %s %s", s.name, ms(s.avg), ms(s.p95), ms(s.max)) end
        end
        local keys = {}
        for k in pairs(r.counters) do keys[#keys + 1] = k end
        table.sort(keys)
        local cs = {}
        for _, k in ipairs(keys) do
            local c = r.counters[k]
            cs[#cs + 1] = string.format("%s %.0f/%.0f", k, c.sum / r.frames, c.max)
        end
        p("  counters (avg/max): %s", table.concat(cs, "  "))
        p("  heap after the scenario %.0f MB, a full garbage collection of it %.1f ms", r.heapMB or 0, r.fullGC or 0)
        p("  worst frames:")
        for _, w in ipairs(r.worst) do p("    #%d %s", w.frame or 0, w.text) end
    end
    local text = table.concat(out, "\n")
    print("\n" .. text .. "\n")
    pcall(love.filesystem.write, "perf_report.txt", text .. "\n")
    print("(saved to " .. love.filesystem.getSaveDirectory() .. "/perf_report.txt)")
end

-- ---------------------------------------------------------------------------

function Suite.run(args)
    io.stdout:setvbuf("no")
    local wanted = {}
    local after = false
    for _, a in ipairs(args or {}) do
        if after and not a:find("^%-%-") then wanted[#wanted + 1] = a end
        if a == "--perf" then after = true end
    end
    local list = {}
    for _, sc in ipairs(Suite.SCENARIOS) do
        local pick = #wanted == 0
        for _, w in ipairs(wanted) do if sc.name:find(w, 1, true) then pick = true end end
        if pick then list[#list + 1] = sc end
    end
    if #list == 0 then print("perf: no scenario matches"); love.event.quit(); return end

    love.window.setVSync(0)
    Perf.SPIKE_FACTOR = math.huge -- (the suite counts its own spikes; no log lines)
    -- the run's wrappers go around main.lua's callbacks (levelgen/run.lua):
    -- start one first, then drive what they wrap
    require("levelgen.run").start(1, { mode = "story" })
    local baseUpdate, baseDraw = love.update, love.draw
    local results = {}
    local i, frame, state, frames = 0, 0, nil, nil
    local sc
    local function nextScenario()
        if sc then
            if sc.teardown then sc.teardown() end
            local r = summarize(sc, frames)
            -- what a full garbage collection of this level's heap costs (the
            -- incremental collector spreads it, but its last step can't be)
            local t = Perf.now()
            collectgarbage("collect")
            r.fullGC = (Perf.now() - t) * 1000
            r.heapMB = collectgarbage("count") / 1024
            results[#results + 1] = r
        end
        i = i + 1
        sc = list[i]
        if not sc then
            report(results)
            love.event.quit()
            return
        end
        print(string.format("[perf] %d/%d %s", i, #list, sc.name))
        math.randomseed(1234 + i)
        sc.setup()
        frame, state, frames = 0, {}, {}
        collectgarbage("collect")
    end
    Perf.onFrame = function(f)
        if sc and frame > WARMUP then
            f.suiteFrame = frame
            frames[#frames + 1] = f
        end
    end
    function love.update()
        if not sc then return end
        frame = frame + 1
        if sc.act then sc.act(frame, state) end
        baseUpdate(DT)
        if frame >= sc.frames + WARMUP then nextScenario() end
    end
    function love.draw()
        if sc then baseDraw() end
    end
    nextScenario()
end

return Suite
