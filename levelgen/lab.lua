-- levelgen/lab.lua - Test lab: a gallery of test levels, click one to play it
--
--   love . --lab
--
-- Cards show hand-built scenarios (one mechanic each) and generated levels
-- (level generator presets, levelgen/scenarios.lua). Clicking a card opens the
-- game with that level in a new window (close it to come back); the lab stays
-- open. Generated cards can be rerolled (new seed).
--
-- Lab levels are "session" levels: only the level's balls (plus what its
-- chests give) are available and nothing is saved to the player's progress.
-- The mutation toggles apply to the level you open. START RUN starts the run
-- prototype (levelgen/run.lua) in a new window.
--
-- RUN SETUP tab: jump into any moment of a run - pick the hole to start at,
-- coins and ball slots (or "typical loadout": what a
-- player would have by then), and see the whole run's progression (every
-- hole with its par, rooms and gates) at a glance. In the run, S skips a hole.
--
-- Keys: R reroll generated levels, A toggle "all balls", Tab switch tab, Esc quit

local Scenarios = require("levelgen.scenarios")
local Preview = require("levelgen.preview")
local Export = require("levelgen.export")
local UI = require("levelgen.ui")

local Mutations = require("src.mutations")
local Run = require("levelgen.run")
local Loadout = require("src.loadout")
local Props = require("src.balls.props")


local Lab = {}

local S = {
    cards = {},
    allBalls = false,
    mutations = {},       -- id -> true: mutations for the level you open
    seed = 1,
    message = nil,
    input = { mx = 0, my = 0, down = false, pressed = false, released = false },
    tab = "levels",
    run = { seed = 1, holes = 6, hole = 1, coins = 0,
            slots = { { body = "standard", props = {} } }, previews = nil, previewKey = nil },
}

local TOP = 96
local CARD_W, CARD_H, GAP = 410, 200, 14

local function build(card)
    local ok, r = pcall(card.def.build, card.def.generated and S.seed + card.index or nil)
    if not ok then
        card.result, card.image, card.error = nil, nil, tostring(r)
        print("lab: " .. card.def.name .. ": " .. tostring(r))
        return
    end
    card.result = r
    card.error = (not r.start or not r.hole) and "no tee or hole" or nil
    card.image = Preview.image(r.grid, "cells")
end

local function buildAll(onlyGenerated)
    for _, card in ipairs(S.cards) do
        if not onlyGenerated or card.def.generated then build(card) end
    end
end

-- Open the game with this card's level in a new window
local function play(card)
    if not card.result or card.error then return end
    local r = card.result
    local saved = r.balls
    if S.allBalls then
        r.balls = {}
        for _, b in ipairs({ "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }) do
            r.balls[b] = true
        end
    end
    local name = card.def.name .. (card.def.generated and (" #" .. (S.seed + card.index)) or "")
    local mutationList = {}
    for _, m in ipairs(Mutations.LIST) do if S.mutations[m.id] then mutationList[#mutationList + 1] = m.id end end
    love.filesystem.write("lab_play.json", Export.toJSON(r.grid, r, { name = name, session = true, mutations = mutationList }))
    r.balls = saved
    local path = love.filesystem.getSaveDirectory() .. "/lab_play.json"
    local exe = arg and arg[-2] or "love"
    os.execute(string.format('"%s" "%s" --play-level "%s" &', exe, love.filesystem.getSource(), path))
    S.message = "playing: " .. name .. "  (close the game window to come back)"
end

-- Start a run in a new window. setup: nil = a fresh run, else S.run
local function startRun(setup)
    local exe = arg and arg[-2] or "love"
    local seed = setup and setup.seed or os.time()
    local cmd = string.format('"%s" "%s" --run %d', exe, love.filesystem.getSource(), seed)
    if setup then
        local slots = {}
        for i = 1, Loadout.SLOTS do
            if setup.slots[i] then slots[#slots + 1] = Loadout.toString(setup.slots[i]) end
        end
        cmd = cmd .. string.format(" --holes %d --hole %d --coins %d", setup.holes, setup.hole, setup.coins)
        if #slots > 0 then cmd = cmd .. " --slots " .. table.concat(slots, ",") end
    end
    os.execute(cmd .. " &")
    S.message = setup and string.format("run %d started at hole %d/%d in a new window", seed, setup.hole, setup.holes)
        or ("run started (seed " .. seed .. ") in a new window")
end

---------------------------------------------------------------------------
-- RUN SETUP tab
---------------------------------------------------------------------------

local function refreshPreviews()
    local R = S.run
    local key = R.seed .. ":" .. R.holes
    if R.previewKey == key then return end
    R.previewKey = key
    R.previews = {}
    for i = 1, R.holes do
        local ok, pv = pcall(Run.preview, R.seed, i)
        if ok then
            pv.image = Preview.image(pv.result.grid, "cells")
            R.previews[i] = pv
        else
            R.previews[i] = { error = tostring(pv) }
        end
    end
end

-- What a player would typically have at the start of the chosen hole
local function typicalLoadout()
    local R = S.run
    local run = Run.simulateTo(R.seed, R.hole, R.holes)
    R.coins = run.coins
    R.slots = {}
    for i, spec in pairs(run.slots) do R.slots[i] = Loadout.copy(spec) end
    S.message = string.format("typical loadout for hole %d: holes 1-%d at par, a random pick after each", R.hole, R.hole - 1)
end

local function freshRun()
    local R = S.run
    R.hole, R.coins = 1, 0
    R.slots = { { body = "standard", props = {} } }
end

-- The run's ball slots: a body and up to Loadout.MAX_PROPS properties each
local BODY_SHORT = { standard = "Std", heavy = "Heavy", sticky = "Sticky", bullet = "Bullet", growing = "Grow" }
local PROP_SHORT = { ice = "Ice", water = "Water", explosive = "Boom", spray = "Spray", bouncy = "Bouncy",
                     sand_trail = "Sand", blast_impact = "Blast", digger = "Digger", jump = "Jump",
                     floaty = "Float", acid = "Acid", lava_trail = "Lava", magnet = "Magnet",
                     ghost = "Ghost", seeker = "Seek", grip = "Grip", fiery = "Fiery", greedy = "Greedy" }
local function drawSlotEditor(R, x, y, w)
    for i = 1, Loadout.SLOTS do
        local spec = R.slots[i]
        if spec then require("src.balls.icon").draw(spec, x + 10, y + 11, 1, { still = true }) end
        UI.text(string.format("Ball %d: %s", i, spec and Loadout.name(spec) or "(empty)"), x + (spec and 28 or 0), y + 4, UI.COL.header)
        if i > 1 then
            if UI.button(spec and "remove" or "add", x + w - 70, y, 70, 22) then
                R.slots[i] = not spec and { body = "standard", props = {} } or nil
            end
        end
        y = y + 26
        if spec then
            local bw = (w - 4 * 4) / 5
            for k, b in ipairs(Loadout.BODIES) do
                if UI.button(BODY_SHORT[b], x + (k - 1) * (bw + 4), y, bw, 22, { active = spec.body == b }) then
                    spec.body = b
                end
            end
            y = y + 26
            local pw = (w - 3 * 4) / 4
            for k, p in ipairs(Props.LIST) do
                local px, py = x + ((k - 1) % 4) * (pw + 4), y + math.floor((k - 1) / 4) * 26
                local on = Loadout.hasProp(spec, p.id)
                if UI.button(PROP_SHORT[p.id] or p.name, px, py, pw, 22, { active = on, hint = p.text }) then
                    if on then
                        for j, q in ipairs(spec.props) do if q == p.id then table.remove(spec.props, j) end end
                    elseif Loadout.canAddProp(spec, p.id) then
                        R.slots[i] = Loadout.withProp(spec, p.id)
                    else
                        S.message = "a ball has at most " .. Loadout.MAX_PROPS .. " properties"
                    end
                end
            end
            y = y + math.ceil(#Props.LIST / 4) * 26 + 4
        end
    end
    return y + 4
end

local function drawRunTab()
    local R = S.run
    refreshPreviews()
    local x, y, w = 14, TOP + 14, 300
    love.graphics.setColor(0.13, 0.13, 0.15)
    love.graphics.rectangle("fill", 0, TOP, w + 28, love.graphics.getHeight() - TOP)
    y = y + UI.header("Run", x, y, w)
    local v, changed
    v, changed = UI.slider("seed", { label = "Seed", min = 1, max = 999, step = 1 }, R.seed, x, y, w); R.seed = v; y = y + 40
    v = UI.slider("holes", { label = "Holes", min = 3, max = 10, step = 1, hint = "how many holes the run has" }, R.holes, x, y, w)
    R.holes = v; R.hole = math.min(R.hole, R.holes); y = y + 40
    y = y + UI.header("Where you are", x, y, w)
    R.hole = UI.slider("hole", { label = "Start at hole", min = 1, max = R.holes, step = 1, hint = "or click a hole on the right" }, R.hole, x, y, w); y = y + 40
    R.coins = UI.slider("coins", { label = "Coins", min = 0, max = 200, step = 5 }, R.coins, x, y, w); y = y + 40
    y = drawSlotEditor(R, x, y, w)
    if UI.button("Typical loadout for this hole", x, y, w, 30, { hint = "simulate holes before it at par with a random pick after each" }) then typicalLoadout() end
    y = y + 38
    if UI.button("Fresh run (hole 1)", x, y, w, 30) then freshRun() end
    y = y + 44
    if UI.button(string.format("PLAY FROM HOLE %d", R.hole), x, y, w, 40, { active = true }) then startRun(R) end
    y = y + 50
    UI.text("In the run: S skips a hole (counts as par)", x, y, UI.COL.dim)

    -- progression strip
    local px0, py0 = w + 44, TOP + 14
    local cw, ch = 300, 200
    local cols = math.max(1, math.floor((love.graphics.getWidth() - px0 - 10) / (cw + 12)))
    UI.text("The run, hole by hole (click to start there)", px0, py0, UI.COL.header)
    for i = 1, R.holes do
        local pv = R.previews[i]
        local cx = px0 + ((i - 1) % cols) * (cw + 12)
        local cy = py0 + 24 + math.floor((i - 1) / cols) * (ch + 12)
        local hot = S.input.mx >= cx and S.input.mx < cx + cw and S.input.my >= cy and S.input.my < cy + ch
        local sel = i == R.hole
        local past = i < R.hole
        love.graphics.setColor(sel and { 0.22, 0.22, 0.30 } or (hot and { 0.2, 0.2, 0.24 } or { 0.15, 0.15, 0.18 }))
        love.graphics.rectangle("fill", cx, cy, cw, ch, 6, 6)
        if sel then
            love.graphics.setColor(0.95, 0.75, 0.25)
            love.graphics.setLineWidth(2)
            love.graphics.rectangle("line", cx, cy, cw, ch, 6, 6)
            love.graphics.setLineWidth(1)
        end
        if pv and pv.image then
            UI.text(string.format("Hole %d   par %d   gates %d", i, pv.par, pv.gates), cx + 8, cy + 6,
                past and UI.COL.dim or UI.COL.header)
            local list = table.concat(pv.rooms, " > ")
            love.graphics.setColor(UI.COL.dim)
            love.graphics.printf(list, cx + 8, cy + 24, cw - 16, "left")
            local g = pv.result.grid
            local iy, ih, iw = cy + 60, ch - 66, cw - 16
            local sc = math.min(iw / g.w, ih / g.h)
            Preview.draw(pv.image, pv.result, cx + 8 + (iw - g.w * sc) / 2, iy + (ih - g.h * sc) / 2, sc)
            if past then
                love.graphics.setColor(0.09, 0.09, 0.10, 0.55)
                love.graphics.rectangle("fill", cx, cy, cw, ch, 6, 6)
            end
        elseif pv and pv.error then
            UI.text("Hole " .. i .. ": " .. pv.error, cx + 8, cy + 8, { 1, 0.4, 0.3 })
        end
        if hot and S.input.pressed then R.hole = i end
    end
end

local function layout()
    local sw = love.graphics.getWidth()
    local cols = math.max(1, math.floor((sw - GAP) / (CARD_W + GAP)))
    local x0 = (sw - (cols * (CARD_W + GAP) - GAP)) / 2
    for i, card in ipairs(S.cards) do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        card.x, card.y = x0 + c * (CARD_W + GAP), TOP + GAP + r * (CARD_H + GAP) - (S.scroll or 0)
    end
end

local function drawCard(card)
    local x, y = card.x, card.y
    local hot = S.input.mx >= x and S.input.mx < x + CARD_W and S.input.my >= y and S.input.my < y + CARD_H
    love.graphics.setColor(hot and { 0.22, 0.22, 0.27 } or { 0.15, 0.15, 0.18 })
    love.graphics.rectangle("fill", x, y, CARD_W, CARD_H, 6, 6)
    if hot then
        love.graphics.setColor(0.95, 0.75, 0.25)
        love.graphics.rectangle("line", x, y, CARD_W, CARD_H, 6, 6)
    end
    UI.text(card.index .. ". " .. card.def.name, x + 10, y + 8, UI.COL.header)
    UI.text(card.def.text, x + 10, y + 26, UI.COL.dim)
    local iy, ih, iw = y + 48, CARD_H - 56, CARD_W - 20
    if card.image then
        local g = card.result.grid
        local s = math.min(iw / g.w, ih / g.h)
        local ox = x + 10 + (iw - g.w * s) / 2
        local oy = iy + (ih - g.h * s) / 2
        Preview.draw(card.image, card.result, ox, oy, s)
    end
    if card.error then UI.text(card.error, x + 10, iy + 4, { 1, 0.4, 0.3 }) end
    return hot
end

function Lab.run(args)
    love.window.setMode(1340, 900, { resizable = true, minwidth = 700, minheight = 500, vsync = 1 })
    love.window.setTitle("Square Golf - test lab")
    UI.setFont(love.graphics.newFont(13))
    love.graphics.setFont(UI.font)
    for i, def in ipairs(Scenarios.LIST) do S.cards[i] = { def = def, index = i } end
    buildAll(false)
    S.scroll = 0

    -- `--shot <file>`: save a screenshot after a few frames and quit
    local shotPath, frameNo = nil, 0
    for i, a in ipairs(args or {}) do
        if a == "--shot" then shotPath = args[i + 1] end
        if a == "--tab" then S.tab = args[i + 1] end
    end
    function love.update()
        frameNo = frameNo + 1
        if shotPath and frameNo == 10 then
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
        local clicked
        if S.tab == "levels" then
            layout()
            for _, card in ipairs(S.cards) do
                if drawCard(card) and S.input.pressed and S.input.my > TOP then clicked = card end
            end
        else
            drawRunTab()
        end
        -- top bar
        love.graphics.setColor(0.13, 0.13, 0.15)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), TOP)
        UI.text("TEST LAB", 14, 10, UI.COL.header)
        if UI.button("LEVELS", 90, 6, 90, 26, { active = S.tab == "levels" }) then S.tab = "levels" end
        if UI.button("RUN SETUP", 186, 6, 100, 26, { active = S.tab == "run" }) then S.tab = "run" end
        UI.text(S.message or (S.tab == "levels" and "click a level to play it  -  white square = tee, purple ring = hole, yellow ring = gate"
            or "set where you are in a run, then PLAY FROM HOLE"), 14, 36, UI.COL.dim)
        local bx = love.graphics.getWidth() - 540
        if UI.button("START RUN (fresh)", bx, 12, 170, 30, { active = true }) then startRun() end
        if UI.button("Reroll generated (R)", bx + 180, 12, 170, 30) then S.seed = S.seed + 100; buildAll(true) end
        if UI.button(S.allBalls and "Balls: ALL (A)" or "Balls: level's (A)", bx + 360, 12, 170, 30,
                     { active = S.allBalls }) then
            S.allBalls = not S.allBalls
        end
        -- mutation toggles for the level you open (a run has its ball slots instead)
        local mx = 14
        if S.tab == "levels" then
            UI.text("Mutations (every ball):", 14, 64, UI.COL.dim)
            mx = 14 + UI.font:getWidth("Mutations (every ball):") + 12
            for _, m in ipairs(Mutations.LIST) do
                local w = UI.font:getWidth(m.name) + 14
                if UI.button(m.name, mx, 58, w, 26, { active = S.mutations[m.id], hint = m.text }) then
                    S.mutations[m.id] = not S.mutations[m.id] or nil
                end
                mx = mx + w + 4
            end
        end
        if UI.hint() then UI.text(UI.hint(), mx + 10, 64, UI.COL.accent) end
        UI.endFrame()
        if clicked then play(clicked) end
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
        if S.tab ~= "levels" then return end
        local rows = math.ceil(#S.cards / math.max(1, math.floor((love.graphics.getWidth() - GAP) / (CARD_W + GAP))))
        local maxScroll = math.max(0, TOP + GAP + rows * (CARD_H + GAP) - love.graphics.getHeight())
        S.scroll = math.max(0, math.min(maxScroll, S.scroll - dy * 60))
    end
    function love.keypressed(key)
        if key == "tab" then S.tab = S.tab == "levels" and "run" or "levels"
        elseif key == "r" then S.seed = S.seed + 100; buildAll(true)
        elseif key == "a" then S.allBalls = not S.allBalls
        elseif key == "escape" then love.event.quit()
        end
    end
end

return Lab
