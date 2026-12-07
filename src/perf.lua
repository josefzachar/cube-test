-- src/perf.lua - Frame profiler: where each frame's time goes, and the frames
-- that took too long (spikes), with what was going on at that moment.
--
-- Always on (a section costs two clock reads). love.run (Perf.run) splits
-- each frame - from one loop pass to the next - into
--   events    input and window events (love.handlers)
--   update    love.update; update.* its sections (src/game_update.lua, level.lua)
--   draw      love.draw; draw.* its sections (src/draw.lua, src/renderer.lua)
--   present   love.graphics.present: the GPU finishing the frame (and the vsync wait)
--   sleep     love's 1 ms sleep
--   other     the rest of the frame: what none of these saw (the OS, love itself)
-- and counters (cells simulated, active chunks on / off screen, Box2D bodies
-- and contacts, particles, Lua memory and how much the frame allocated).
--
-- A frame is a spike when it took longer than SPIKE_FACTOR frame budgets
-- (the display's refresh). Each spike is kept (Perf.spikes), printed to the
-- console and appended to perf_spikes.log in the save directory (on the
-- phone: copy it out with devicectl, see docs/PERF.md). F3 shows the graph.
--
-- Rules for the code: wrap anything that can cost more than ~0.1 ms in
--   local t = Perf.now() ... Perf.add("update.something", t)
-- and give counters for the amount of work (Perf.count).

local Perf = {}

Perf.now = love.timer.getTime
Perf.HISTORY = 300          -- frames kept for the graph
Perf.SPIKE_FACTOR = 1.6     -- a spike: a frame longer than 1.6 frame budgets
Perf.MAX_SPIKES = 60
Perf.LOG_FILE = "perf_spikes.log"
Perf.budget = 1 / 60        -- s (set from the display's refresh rate)

local frames = {}           -- ring buffer of frame records
local head = 0
local cur                   -- the frame being measured
local logged = 0            -- spikes written to the log this session
local lastLogTime = -math.huge

Perf.spikes = {}
Perf.showGraph = false
Perf.totals = { frames = 0, spikes = 0 }

local function newFrame()
    return { s = {}, c = {}, t0 = Perf.now(), mem0 = collectgarbage("count") }
end

-- The start of a loop pass (Perf.run)
function Perf.frameBegin()
    cur = newFrame()
end

-- Time a top-level part of the frame (Perf.run)
local function timed(name, fn, ...)
    local t, m = Perf.now(), collectgarbage("count")
    fn(...)
    if cur then
        cur.s[name] = (cur.s[name] or 0) + (Perf.now() - t)
        -- memory the part allocated (KB; below zero when the collector freed more)
        cur.c[name .. "KB"] = math.floor(collectgarbage("count") - m)
    end
end

function Perf.add(name, t0)
    if not cur then return end
    local s = cur.s
    s[name] = (s[name] or 0) + (Perf.now() - t0)
end

function Perf.count(name, n)
    if cur then cur.c[name] = n end
end

-- A note on the frame (what happened: "explosion", "collapse 1200 cells"...)
function Perf.note(text)
    if not cur then return end
    cur.notes = cur.notes or {}
    if #cur.notes < 8 then cur.notes[#cur.notes + 1] = text end
end

-- The frame's total: from this loop pass to the next
local function total(f) return f.total or 0 end
Perf.total = total
Perf.TOP = { "events", "update", "draw", "present", "sleep", "other" }

-- Context the spike report shows (set by the game: level, ball...)
Perf.context = nil -- function() return { ... } end

local function sortedSections(f, n)
    local list = {}
    for name, v in pairs(f.s) do
        if name:find("%.") then list[#list + 1] = { name = name, ms = v * 1000 } end
    end
    table.sort(list, function(a, b) return a.ms > b.ms end)
    while #list > (n or 8) do list[#list] = nil end
    return list
end
Perf.sortedSections = sortedSections

function Perf.describe(f)
    local parts = {}
    for _, k in ipairs(Perf.TOP) do
        if f.s[k] and f.s[k] >= 0.0001 then parts[#parts + 1] = string.format("%s %.1f", k, f.s[k] * 1000) end
    end
    local top = {}
    for _, s in ipairs(sortedSections(f, 6)) do
        if s.ms >= 0.2 then top[#top + 1] = string.format("%s %.1f", s.name, s.ms) end
    end
    local counters = {}
    local keys = {}
    for k in pairs(f.c) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do counters[#counters + 1] = k .. "=" .. tostring(f.c[k]) end
    return string.format("%.1f ms [%s] top: %s | %s%s%s",
        total(f) * 1000, table.concat(parts, ", "), table.concat(top, ", "),
        table.concat(counters, " "),
        f.gc and string.format(" | GC ran (-%d KB)", f.gc) or "",
        f.notes and (" | " .. table.concat(f.notes, "; ")) or "")
end

local function logSpike(f)
    local line = string.format("[perf] spike %s", Perf.describe(f))
    print(line)
    if logged >= 500 then return end -- (the log stays small)
    logged = logged + 1
    if love.filesystem and love.filesystem.append then
        pcall(love.filesystem.append, Perf.LOG_FILE, os.date("%H:%M:%S ") .. line .. "\n")
    end
end

-- The end of a loop pass (Perf.run)
function Perf.frameEnd()
    local f = cur
    if not f then return end
    cur = nil
    f.total = Perf.now() - f.t0
    local known = 0
    for _, k in ipairs(Perf.TOP) do known = known + (f.s[k] or 0) end
    f.s.other = math.max(0, f.total - known)
    -- what the sections of update / draw didn't cover: update.other, draw.other
    local covered = {}
    for name, v in pairs(f.s) do
        local parent = name:match("^(%a+)%.[^.]+$")
        if parent then covered[parent] = (covered[parent] or 0) + v end
    end
    for _, k in ipairs({ "update", "draw" }) do
        if f.s[k] then f.s[k .. ".other"] = math.max(0, f.s[k] - (covered[k] or 0)) end
    end
    local mem = collectgarbage("count")
    f.c.memKB = math.floor(mem)
    if mem < f.mem0 - 16 then f.gc = math.floor(f.mem0 - mem) end -- (the collector ran this frame)
    f.c.allocKB = math.max(0, math.floor(mem - f.mem0))
    if Perf.context then
        local ok, ctx = pcall(Perf.context)
        if ok and ctx then for k, v in pairs(ctx) do f.c[k] = v end end
    end
    head = head % Perf.HISTORY + 1
    frames[head] = f
    Perf.totals.frames = Perf.totals.frames + 1
    if Perf.onFrame then Perf.onFrame(f) end
    if f.total > Perf.budget * Perf.SPIKE_FACTOR and Perf.totals.frames > 30 then
        f.spike = true
        Perf.totals.spikes = Perf.totals.spikes + 1
        table.insert(Perf.spikes, f)
        if #Perf.spikes > Perf.MAX_SPIKES then table.remove(Perf.spikes, 1) end
        if Perf.onSpike then Perf.onSpike(f) end
        local now = Perf.now()
        if now - lastLogTime > 0.25 then lastLogTime = now; logSpike(f) end
    end
end

-- The frames kept, oldest first
function Perf.history()
    local list = {}
    for i = 1, Perf.HISTORY do
        local f = frames[(head + i - 1) % Perf.HISTORY + 1]
        if f then list[#list + 1] = f end
    end
    return list
end

function Perf.reset()
    frames, head, cur = {}, 0, nil
    Perf.spikes = {}
    Perf.totals = { frames = 0, spikes = 0 }
end

-- love.run: love 11's own loop, each part timed (main.lua installs it)
function Perf.run()
    if love.load then love.load(love.arg.parseGameArguments(arg), arg) end
    if love.timer then love.timer.step() end
    local ok, _, _, mode = pcall(love.window.getMode)
    local hz = ok and mode and mode.refreshrate
    if hz and hz >= 30 then Perf.budget = 1 / hz end
    local dt = 0
    local function events()
        love.event.pump()
        for name, a, b, c, d, e, f in love.event.poll() do
            if name == "quit" then
                if not love.quit or not love.quit() then return a or 0 end
            end
            love.handlers[name](a, b, c, d, e, f)
        end
    end
    local quit
    local function pollEvents() quit = events() end
    local function drawFrame()
        love.graphics.origin()
        love.graphics.clear(love.graphics.getBackgroundColor())
        if love.draw then love.draw() end
        if Perf.showGraph then Perf.drawGraph() end
    end
    return function()
        Perf.frameBegin()
        if love.event then
            timed("events", pollEvents)
            if quit then return quit end
        end
        if love.timer then dt = love.timer.step() end
        if love.update then timed("update", love.update, dt) end
        if love.graphics and love.graphics.isActive() then
            timed("draw", drawFrame)
            timed("present", love.graphics.present)
        end
        if love.timer then timed("sleep", love.timer.sleep, 0.001) end
        Perf.frameEnd()
    end
end

-- ---------------------------------------------------------------------------
-- The graph (F3): the last frames as stacked bars, the budget line, the spikes

local COLORS = {
    events = { 0.8, 0.8, 0.3 }, update = { 0.95, 0.6, 0.2 }, draw = { 0.3, 0.7, 1 },
    present = { 0.6, 0.6, 0.6 }, sleep = { 0.25, 0.25, 0.25 }, other = { 0.9, 0.2, 0.2 },
}

function Perf.drawGraph()
    if not Perf.showGraph then return end
    local lg = love.graphics
    lg.push("all")
    lg.origin()
    local W = lg.getWidth()
    local font = lg.getFont()
    local fh = font:getHeight()
    local x0, y0 = 10, 120 -- (under the run's HUD)
    local w, h = math.min(W - 20, 900), 100
    local list = Perf.history()
    local last = list[#list]
    -- the text under the bars, wrapped to the panel's width
    local lines = { { 1, 1, 1 }, string.format(
        "budget %.1f ms   frames %d   spikes %d   orange update, blue draw, grey present, red other, pink GC",
        Perf.budget * 1000, Perf.totals.frames, Perf.totals.spikes) }
    if last then lines[#lines + 1] = { 1, 1, 1 }; lines[#lines + 1] = "now " .. Perf.describe(last) end
    for i = #Perf.spikes, math.max(1, #Perf.spikes - 3), -1 do
        lines[#lines + 1] = { 1, 0.75, 0.6 }
        lines[#lines + 1] = "spike " .. Perf.describe(Perf.spikes[i])
    end
    local textH = 0
    for i = 2, #lines, 2 do
        local _, wrapped = font:getWrap(lines[i], w)
        textH = textH + #wrapped * fh + 2
    end
    lg.setColor(0, 0, 0, 0.75)
    lg.rectangle("fill", x0 - 6, y0 - 6, w + 12, h + textH + 22)
    local scale = h / (Perf.budget * 3) -- (3 budgets tall)
    local bw = w / Perf.HISTORY
    for i, f in ipairs(list) do
        local x = x0 + (i - 1) * bw
        local y = y0 + h
        for _, k in ipairs(Perf.TOP) do
            local v = f.s[k]
            if v and k ~= "sleep" then
                local bh = math.min(v * scale, y - y0)
                lg.setColor(COLORS[k])
                lg.rectangle("fill", x, y - bh, math.max(1, bw - 0.5), bh)
                y = y - bh
            end
        end
        if f.gc then lg.setColor(1, 0.2, 0.8); lg.rectangle("fill", x, y0 + h + 2, math.max(1, bw), 3) end
    end
    lg.setColor(1, 0.3, 0.3, 0.9)
    local by = y0 + h - Perf.budget * scale
    lg.line(x0, by, x0 + w, by)
    local y = y0 + h + 10
    for i = 1, #lines, 2 do
        lg.setColor(lines[i])
        lg.printf(lines[i + 1], x0, y, w)
        local _, wrapped = font:getWrap(lines[i + 1], w)
        y = y + #wrapped * fh + 2
    end
    lg.pop()
end

return Perf
