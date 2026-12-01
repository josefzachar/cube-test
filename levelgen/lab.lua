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
-- Keys: R reroll generated levels, A toggle "all balls", Esc quit

local Scenarios = require("levelgen.scenarios")
local Preview = require("levelgen.preview")
local Export = require("levelgen.export")
local UI = require("levelgen.ui")

local Mutations = require("src.mutations")

local Lab = {}

local S = {
    cards = {},
    allBalls = false,
    mutations = {},       -- id -> true: mutations for the level you open
    seed = 1,
    message = nil,
    input = { mx = 0, my = 0, down = false, pressed = false, released = false },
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

local function startRun()
    local exe = arg and arg[-2] or "love"
    local seed = os.time()
    os.execute(string.format('"%s" "%s" --run %d &', exe, love.filesystem.getSource(), seed))
    S.message = "run started (seed " .. seed .. ") in a new window"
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
    for i, a in ipairs(args or {}) do if a == "--shot" then shotPath = args[i + 1] end end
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
        layout()
        local clicked
        for _, card in ipairs(S.cards) do
            if drawCard(card) and S.input.pressed and S.input.my > TOP then clicked = card end
        end
        -- top bar
        love.graphics.setColor(0.13, 0.13, 0.15)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), TOP)
        UI.text("TEST LAB - click a level to play it", 14, 10, UI.COL.header)
        UI.text(S.message or "white square = tee, purple ring = hole, yellow ring = gate", 14, 30, UI.COL.dim)
        local bx = love.graphics.getWidth() - 540
        if UI.button("START RUN (5 holes)", bx, 12, 170, 30, { active = true }) then startRun() end
        if UI.button("Reroll generated (R)", bx + 180, 12, 170, 30) then S.seed = S.seed + 100; buildAll(true) end
        if UI.button(S.allBalls and "Balls: ALL (A)" or "Balls: level's (A)", bx + 360, 12, 170, 30,
                     { active = S.allBalls }) then
            S.allBalls = not S.allBalls
        end
        -- mutation toggles for the level you open
        UI.text("Mutations:", 14, 64, UI.COL.dim)
        local mx = 90
        for _, m in ipairs(Mutations.LIST) do
            local w = UI.font:getWidth(m.name) + 24
            if UI.button(m.name, mx, 58, w, 26, { active = S.mutations[m.id], hint = m.text }) then
                S.mutations[m.id] = not S.mutations[m.id] or nil
            end
            mx = mx + w + 8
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
        local rows = math.ceil(#S.cards / math.max(1, math.floor((love.graphics.getWidth() - GAP) / (CARD_W + GAP))))
        local maxScroll = math.max(0, TOP + GAP + rows * (CARD_H + GAP) - love.graphics.getHeight())
        S.scroll = math.max(0, math.min(maxScroll, S.scroll - dy * 60))
    end
    function love.keypressed(key)
        if key == "r" then S.seed = S.seed + 100; buildAll(true)
        elseif key == "a" then S.allBalls = not S.allBalls
        elseif key == "escape" then love.event.quit()
        end
    end
end

return Lab
