-- levelgen/app.lua - Interactive level generator tool
--
-- Left: parameters. Right: live preview (sand and water settle in the real
-- engine right after generation). The bot plays the level in the background.
--
-- Keys: N / space new seed, Left/Right seed -/+1, B run/stop bot,
--       P play in the game, E export, V switch view

local Params = require("levelgen.params")
local Generator = require("levelgen.generator")
local Sim = require("levelgen.sim")
local Bot = require("levelgen.bot")
local Preview = require("levelgen.preview")
local Export = require("levelgen.export")
local UI = require("levelgen.ui")

local App = {}

local PANEL_W = 340
local VIEWS = { "cells", "effort", "depth" }

local S = {
    params = nil,
    result = nil,
    grid = nil,          -- grid shown in the preview
    settled = nil,       -- grid after settling (nil while settling)
    settleSim = nil,
    settleCo = nil,
    settleFrames = 0,
    bot = nil,
    image = nil,
    imageDirty = true,
    view = "cells",
    field = nil,
    scroll = 0,
    contentH = 0,
    message = nil,
    messageTime = 0,
    pendingRegen = false,
    lastRegen = 0,
    input = { mx = 0, my = 0, down = false, pressed = false, released = false },
}

local function say(msg)
    S.message = msg
    S.messageTime = love.timer.getTime()
    print("levelgen: " .. msg)
end

local function regenerate()
    S.bot = nil
    S.result = Generator.generate(S.params)
    S.grid = S.result.grid
    S.settled = nil
    S.field = nil
    S.imageDirty = true
    S.lastRegen = love.timer.getTime()
    if S.result.start then
        S.settleSim = Sim.newWorld(S.result.grid, S.result)
        S.settleFrames = 0
        S.settleCo = coroutine.create(function()
            S.settleFrames = S.settleSim:settle(900, 6)
        end)
    else
        S.settleCo = nil
    end
end

local function updateSettle()
    if not S.settleCo then return end
    local ok, frames = coroutine.resume(S.settleCo)
    if not ok then
        say("settle error: " .. tostring(frames))
        S.settleCo = nil
        return
    end
    if type(frames) == "number" then S.settleFrames = frames end
    S.grid = S.settleSim:toGrid()
    S.imageDirty = true
    if coroutine.status(S.settleCo) == "dead" then
        S.settleCo = nil
        S.settled = S.grid
        S.settleSim = nil
        S.field = nil
    end
end

local function levelName()
    return string.format("%s_%d", S.result.meta.archetype, S.params.seed)
end

local function exportTable()
    local extra = {
        name = levelName(),
        generator = { params = S.params, archetype = S.result.meta.archetype },
    }
    if S.bot and S.bot.par then extra.par = S.bot.par end
    return Export.toJSON(S.settled or S.grid, S.result, extra)
end

local function canExport()
    return S.result and S.result.start and S.result.hole
end

local function play()
    if not canExport() then return say("level has no tee or hole") end
    love.filesystem.write("levelgen_play.json", exportTable())
    local path = love.filesystem.getSaveDirectory() .. "/levelgen_play.json"
    local exe = arg and arg[-2] or "love"
    local cmd = string.format('"%s" "%s" --play-level "%s" &', exe, love.filesystem.getSource(), path)
    os.execute(cmd)
    say("started the game with " .. levelName())
end

local function export()
    if not canExport() then return say("level has no tee or hole") end
    local dir = love.filesystem.getSource() .. "/levelgen/output"
    os.execute(string.format('mkdir -p "%s"', dir))
    local path = string.format("%s/%s.json", dir, levelName())
    local f = io.open(path, "w")
    if not f then return say("cannot write " .. path) end
    f:write(exportTable())
    f:close()
    say("exported levelgen/output/" .. levelName() .. ".json")
end

local function toggleBot()
    if S.bot and not S.bot:isDone() then
        S.bot = nil
        return say("bot stopped")
    end
    if not S.settled then return say("wait until the level has settled") end
    if not S.result.hole then return say("level has no hole") end
    S.bot = Bot.new(S.result, S.settled, S.params)
end

local function newSeed()
    S.params.seed = love.math.random(1, 99999)
    regenerate()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function previewRect()
    local sw, sh = love.graphics.getDimensions()
    local x, y, w, h = PANEL_W + 20, 20, sw - PANEL_W - 40, sh - 120
    local grid = S.grid
    local s = math.min(w / grid.w, h / grid.h)
    return x + (w - grid.w * s) / 2, y + (h - grid.h * s) / 2, s
end

local function refreshImage()
    if not S.imageDirty and S.image then return end
    local grid = S.grid
    local field
    if S.view ~= "cells" then
        if not S.field then
            local src = S.settled or grid
            if S.view == "effort" and S.result.hole then
                S.field = Bot.effortField(src, S.result.hole)
            elseif S.view == "depth" then
                S.field = src:depthField()
            end
        end
        field = S.field
    end
    S.image = Preview.image(grid, S.view, field)
    S.imageDirty = false
end

local function drawPanel()
    local sw, sh = love.graphics.getDimensions()
    love.graphics.setColor(UI.COL.panel)
    love.graphics.rectangle("fill", 0, 0, PANEL_W, sh)

    local x, w = 16, PANEL_W - 32

    -- Action buttons (fixed at the top)
    local bw = (w - 16) / 3
    if UI.button("New seed", x, 12, bw, 28, { hint = "N / Space" }) then newSeed() end
    if UI.button("Play", x + bw + 8, 12, bw, 28, { hint = "P - opens the game with this level", disabled = not canExport() }) then play() end
    if UI.button("Export", x + 2 * (bw + 8), 12, bw, 28, { hint = "E - saves JSON to levelgen/output/", disabled = not canExport() }) then export() end
    local running = S.bot and not S.bot:isDone()
    if UI.button(running and "Stop bot" or "Run bot", x, 46, bw * 2 + 8, 28,
        { hint = "B - plays the level to check it and find par", active = running }) then toggleBot() end
    local vi = 1
    for i, v in ipairs(VIEWS) do if v == S.view then vi = i end end
    if UI.button("View: " .. S.view, x + 2 * (bw + 8), 46, bw, 28, { hint = "V - cells / bot effort heat map / depth" }) then
        S.view = VIEWS[vi % #VIEWS + 1]; S.field = nil; S.imageDirty = true
    end

    -- Scrollable parameter list
    local top = 88
    love.graphics.setScissor(0, top, PANEL_W, sh - top - 60)
    local y = top + 4 - S.scroll
    for _, def in ipairs(Params.SCHEMA) do
        if def.group then
            y = y + UI.header(def.group, x, y, w)
        else
            local v = S.params[def.id]
            local changed, committed, h
            if def.type == "slider" then
                v, changed, committed, h = UI.slider(def.id, def, v, x, y, w)
            elseif def.type == "select" then
                v, changed, h = UI.select(def, v, x, y, w)
                committed = changed
            else
                v, changed, h = UI.toggle(def, v, x, y, w)
                committed = changed
            end
            if changed or committed then
                S.params[def.id] = v
                if def.regen ~= false then
                    if committed then regenerate() else S.pendingRegen = true end
                end
            end
            y = y + h + 6
        end
    end
    S.contentH = y + S.scroll - top
    love.graphics.setScissor()

    -- Hint area
    local hint = UI.hint()
    if hint then
        love.graphics.setColor(UI.COL.panel)
        love.graphics.rectangle("fill", 0, sh - 58, PANEL_W, 58)
        love.graphics.setColor(UI.COL.dim)
        love.graphics.printf(hint, x, sh - 52, w)
    end
end

local function cellName(t)
    for name, v in pairs(require("src.cell_types").TYPES) do
        if v == t then return name end
    end
    return tostring(t)
end

local function drawStatus()
    local sw, sh = love.graphics.getDimensions()
    local x, y = PANEL_W + 20, sh - 92
    local r = S.result
    local lines = {}
    lines[#lines + 1] = string.format("%s  %dx%d  seed %d   generated in %.0f ms   %s",
        r.meta.archetype, S.grid.w, S.grid.h, S.params.seed, r.meta.totalMs or 0,
        S.settleCo and ("settling... " .. S.settleFrames) or ("settled (" .. S.settleFrames .. " frames)"))

    local b = S.bot
    if b then
        local elapsed = b.elapsed or (love.timer.getTime() - b.startTime)
        if b.par then
            lines[#lines + 1] = string.format("BOT: solved, par %d   (%d shots simulated, %.1f s)", b.par, b.shots, elapsed)
        else
            lines[#lines + 1] = string.format("BOT: %s   shot depth %d/%d   %d shots simulated   %.1f s",
                b.status, b.depth, S.params.botMaxShots, b.shots, elapsed)
        end
    else
        lines[#lines + 1] = "BOT: not run (B)"
    end
    if #r.meta.warnings > 0 then lines[#lines + 1] = "! " .. table.concat(r.meta.warnings, "; ") end

    -- Cell under the mouse
    local ox, oy, s = previewRect()
    local gx = math.floor((S.input.mx - ox) / s)
    local gy = math.floor((S.input.my - oy) / s)
    if S.grid:inBounds(gx, gy) then
        local extra = ""
        if S.field and S.field[gy * S.grid.w + gx + 1] then extra = string.format("  value %.0f", S.field[gy * S.grid.w + gx + 1]) end
        lines[#lines + 1] = string.format("cell %d,%d  %s%s", gx, gy, cellName(S.grid:get(gx, gy)), extra)
    end

    for i, l in ipairs(lines) do
        UI.text(l, x, y + (i - 1) * 18, l:sub(1, 1) == "!" and { 1, 0.6, 0.3 } or UI.COL.text)
    end
    if S.message and love.timer.getTime() - S.messageTime < 4 then
        UI.text(S.message, x, 8, UI.COL.accent)
    end
end

---------------------------------------------------------------------------
-- LÖVE callbacks
---------------------------------------------------------------------------

function App.run(args)
    love.window.setMode(1440, 900, { resizable = true, minwidth = 900, minheight = 600, vsync = 1 })
    love.window.setTitle("Square Golf - level generator")
    UI.setFont(love.graphics.newFont(13))
    love.graphics.setFont(UI.font)
    S.params = Params.applyArgs(Params.defaults(), args)
    regenerate()

    -- `--shot <file> [--frames N]`: save a screenshot after N frames and quit
    local shotPath, shotFrames, frameNo = nil, 120, 0
    for i, a in ipairs(args or {}) do
        if a == "--shot" then shotPath = args[i + 1] end
        if a == "--frames" then shotFrames = tonumber(args[i + 1]) end
        if a == "--bot" then S.autoBot = true end
    end

    function love.update(dt)
        -- Live regeneration while dragging a slider, if generation is quick
        if S.pendingRegen and love.timer.getTime() - S.lastRegen > 0.12 then
            S.pendingRegen = false
            regenerate()
        end
        local t0 = love.timer.getTime()
        while S.settleCo and love.timer.getTime() - t0 < 0.010 do updateSettle() end
        if S.bot and not S.bot:isDone() then S.bot:update(0.012) end
        if S.autoBot and S.settled and not S.bot then toggleBot() end
        frameNo = frameNo + 1
        if shotPath and frameNo == shotFrames then
            love.graphics.captureScreenshot(function(img)
                local f = io.open(shotPath, "wb")
                f:write(img:encode("png"):getString())
                f:close()
                love.event.quit()
            end)
        end
    end

    function love.draw()
        love.graphics.clear(0.09, 0.09, 0.10)
        UI.beginFrame(S.input)
        refreshImage()
        local ox, oy, s = previewRect()
        Preview.draw(S.image, S.result, ox, oy, s, S.bot)
        drawStatus()
        drawPanel()
        UI.endFrame()
        S.input.pressed, S.input.released = false, false
    end

    function love.mousemoved(x, y) S.input.mx, S.input.my = x, y end
    function love.mousepressed(x, y, button)
        if button == 1 then S.input.down = true; S.input.pressed = true end
    end
    function love.mousereleased(x, y, button)
        if button == 1 then S.input.down = false; S.input.released = true end
    end
    function love.wheelmoved(_, dy)
        if S.input.mx < PANEL_W then
            local maxScroll = math.max(0, S.contentH - (love.graphics.getHeight() - 160))
            S.scroll = math.max(0, math.min(maxScroll, S.scroll - dy * 40))
        end
    end
    function love.keypressed(key)
        if key == "n" or key == "space" then newSeed()
        elseif key == "left" then S.params.seed = math.max(1, S.params.seed - 1); regenerate()
        elseif key == "right" then S.params.seed = S.params.seed + 1; regenerate()
        elseif key == "b" then toggleBot()
        elseif key == "p" then play()
        elseif key == "e" then export()
        elseif key == "v" then
            for i, v in ipairs(VIEWS) do
                if v == S.view then S.view = VIEWS[i % #VIEWS + 1]; break end
            end
            S.field = nil; S.imageDirty = true
        elseif key == "escape" then love.event.quit()
        end
    end
end

return App
