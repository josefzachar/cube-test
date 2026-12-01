-- levelgen/run.lua - Run prototype: a series of generated holes
--
--   love . --run [seed]        (or "START RUN" in the lab)
--
-- * 5 holes from the room generator, getting longer and gated
-- * strokes are a resource for the whole run; the run is over when they run
--   out before the ball is in the hole
-- * after each hole: coins (Scoring.coins) and a pick of 1 of 3 offers - a
--   ball for the rest of the run, a mutation, or extra strokes; reroll for coins
-- * balls come only from the run (and chests in its holes), nothing is saved
--
-- Run state and logic are plain Lua (tested in levelgen/tests.lua); the
-- overlay screens are drawn on top of the game and take the input while shown.

local Generator = require("levelgen.generator")
local Params = require("levelgen.params")
local Export = require("levelgen.export")
local Mutations = require("src.mutations")

local Run = {}
Run.__index = Run

Run.HOLES = 5
Run.START_STROKES = 14
Run.UNDER_PAR_BONUS = 2    -- strokes back for finishing under par
Run.REROLL_COST = 10
Run.EXTRA_STROKES = 3

local BALLS = { "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }

function Run.new(seed)
    local self = setmetatable({}, Run)
    self.seed = seed or os.time()
    self.rng = love.math.newRandomGenerator(self.seed)
    self.hole = 1
    self.strokes = Run.START_STROKES
    self.coins = 0
    self.owned = { standard = true }
    self.mutations = {}
    self.state = "playing"   -- playing | reward | over | complete
    self.offers = nil
    self.last = nil          -- result of the last hole
    return self
end

-- Generator parameters for hole i: longer courses and more gates later
function Run.holeParams(seed, i)
    local p = Params.defaults()
    p.archetype = "rooms"
    p.seed = seed * 100 + i
    p.roomCount = 1 + i
    p.roomGates = (i >= 5 and 2) or (i >= 3 and 1) or 0
    p.width = 170
    p.barrels = 1 + math.floor(i / 2)
    p.barrelKinds = "mixed"
    p.chestContent = "gate ball"
    return p
end

-- Par estimate for a room course (the bot takes too long to run in the game):
-- about one shot per room, plus tee/green, plus one per gate
function Run.estimatePar(result)
    local rooms, gates = 0, 0
    for _, r in ipairs(result.rooms or {}) do
        if r.name ~= "shaft" and r.name ~= "start" and r.name ~= "green" then rooms = rooms + 1 end
        if r.gate then gates = gates + 1 end
    end
    return 2 + math.floor(rooms * 0.8 + 0.5) + gates
end

-- Level data (game format) for the current hole
function Run:buildHole()
    local r = Generator.generate(Run.holeParams(self.seed, self.hole))
    local mutationList = {}
    for _, m in ipairs(Mutations.LIST) do if self.mutations[m.id] then mutationList[#mutationList + 1] = m.id end end
    local balls = {}
    balls.standard = true
    for _, b in ipairs(BALLS) do balls[b] = self.owned[b] == true end
    r.balls = balls
    return Export.toTable(r.grid, r, {
        name = string.format("Run %d - hole %d/%d", self.seed, self.hole, Run.HOLES),
        par = Run.estimatePar(r), session = true, mutations = mutationList,
    })
end

-- Finished the hole: pay strokes, earn coins, then offers (or the end)
function Run:holeWon(shots, score)
    self.strokes = self.strokes - shots
    if score and score.beatBot then self.strokes = self.strokes + Run.UNDER_PAR_BONUS end
    local coins = score and score.coins or 10
    self.coins = self.coins + coins
    self.last = { shots = shots, par = score and score.par, term = score and score.term, coins = coins,
                  bonus = score and score.beatBot }
    if self.hole >= Run.HOLES then
        self.state = "complete"
    else
        self.state = "reward"
        self.offers = self:makeOffers()
    end
end

-- Out of strokes: the ball is at rest, not in the hole, and every stroke is used
function Run:checkOutOfStrokes(shots, ballMoving, won)
    if self.state == "playing" and not won and not ballMoving and shots >= self.strokes then
        self.state = "over"
        return true
    end
    return false
end

-- 3 different offers from: balls not owned, mutations not active, extra strokes
function Run:makeOffers()
    local pool = {}
    for _, b in ipairs(BALLS) do
        if not self.owned[b] then pool[#pool + 1] = { kind = "ball", id = b } end
    end
    for _, m in ipairs(Mutations.LIST) do
        if not self.mutations[m.id] then
            pool[#pool + 1] = { kind = "mutation", id = m.id }
            pool[#pool + 1] = { kind = "mutation", id = m.id } -- mutations twice as likely
        end
    end
    pool[#pool + 1] = { kind = "strokes", n = Run.EXTRA_STROKES }
    local offers, taken = {}, {}
    while #offers < 3 and #pool > 0 do
        local k = self.rng:random(1, #pool)
        local o = table.remove(pool, k)
        local key = o.kind .. ":" .. tostring(o.id or o.n)
        if not taken[key] then
            taken[key] = true
            offers[#offers + 1] = o
        end
    end
    return offers
end

function Run:reroll()
    if self.state ~= "reward" or self.coins < Run.REROLL_COST then return false end
    self.coins = self.coins - Run.REROLL_COST
    self.offers = self:makeOffers()
    return true
end

function Run:choose(i)
    if self.state ~= "reward" then return false end
    local o = self.offers and self.offers[i]
    if not o then return false end
    if o.kind == "ball" then self.owned[o.id] = true
    elseif o.kind == "mutation" then self.mutations[o.id] = true
    elseif o.kind == "strokes" then self.strokes = self.strokes + o.n end
    self.hole = self.hole + 1
    self.offers = nil
    self.state = "playing"
    return true
end

-- How an offer is shown: title, text, colour
function Run.describe(o)
    if o.kind == "ball" then
        local Chest = require("src.chest")
        return "BALL: " .. string.upper(o.id), "yours for the rest of the run", Chest.BALL_COLORS[o.id] or { 1, 1, 1 }
    elseif o.kind == "mutation" then
        local m = Mutations.byId[o.id]
        return "MUTATION: " .. m.name, m.text .. " (every ball)", m.color
    else
        return "+" .. o.n .. " STROKES", "more shots for the rest of the run", { 0.6, 1, 0.6 }
    end
end

---------------------------------------------------------------------------
-- In the game: load holes, overlay screens, input
---------------------------------------------------------------------------

local current -- the run being played

function Run:startHole()
    local Game = require("src.game")
    local Menu = require("src.menu")
    local data = self:buildHole()
    Menu.loadLevel = function() return data end
    Menu.active = false
    Game.currentMode = Game.MODES.PLAY
    Game.init(Game.MODES.PLAY, 1)
    Game.run = self
    self.state = "playing"
    love.window.setTitle("Square Golf - " .. data.name)
end

-- Called every frame after the game's update
function Run:update()
    local Game = require("src.game")
    if self.state ~= "playing" or not Game.ball then return end
    if Game.gameWon then
        if Game.session then
            for b in pairs(Game.session.owned) do self.owned[b] = true end -- balls from chests
        end
        self:holeWon(Game.attempts, Game.score)
        return
    end
    self:checkOutOfStrokes(Game.attempts, Game.ball.isLaunched, Game.ball.hasWon)
end

local fonts = {}
local function font(size)
    if not fonts[size] then fonts[size] = love.graphics.newFont("fonts/pixel_font.ttf", size) end
    return fonts[size]
end

-- Card rectangles of the reward screen
local function cardRects()
    local sw, sh = love.graphics.getDimensions()
    local w = math.min(300, (sw - 80) / 3)
    local h = 170
    local x0 = (sw - (3 * w + 40)) / 2
    local y = sh / 2 - 40
    local rects = {}
    for i = 1, 3 do rects[i] = { x = x0 + (i - 1) * (w + 20), y = y, w = w, h = h } end
    return rects
end

local function rerollRect()
    local sw, sh = love.graphics.getDimensions()
    return { x = sw / 2 - 130, y = sh / 2 + 150, w = 260, h = 44 }
end

local function inside(r, x, y) return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end

function Run:draw()
    local Game = require("src.game")
    local sw, sh = love.graphics.getDimensions()
    love.graphics.push()
    love.graphics.origin()
    local prev = love.graphics.getFont()

    -- run status line (under the shots counter)
    love.graphics.setFont(font(16))
    local left = self.strokes - (self.state == "playing" and (Game.attempts or 0) or 0)
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", 0, 34, 430, 24)
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.print(string.format("RUN  hole %d/%d   strokes left %d   coins %d",
        self.hole, Run.HOLES, math.max(0, left), self.coins), 6, 38)

    if self.state ~= "playing" then
        love.graphics.setColor(0, 0, 0, 0.8)
        love.graphics.rectangle("fill", 0, 0, sw, sh)
        love.graphics.setFont(font(28))
        local title, sub
        local l = self.last
        if self.state == "reward" then
            title = string.format("HOLE %d CLEARED", self.hole)
            sub = string.format("%d shots%s%s   +%d coins%s", l.shots, l.par and ("  (par " .. l.par .. ")") or "",
                l.term and ("  " .. l.term) or "", l.coins, l.bonus and ("   +" .. Run.UNDER_PAR_BONUS .. " strokes") or "")
        elseif self.state == "complete" then
            title = "RUN COMPLETE!"
            sub = string.format("all %d holes - %d strokes to spare - %d coins.  N: new run", Run.HOLES, self.strokes, self.coins)
        else
            title = "OUT OF STROKES"
            sub = string.format("you reached hole %d of %d with %d coins.  N: new run", self.hole, Run.HOLES, self.coins)
        end
        love.graphics.setColor(1, 0.85, 0.2, 1)
        love.graphics.printf(title, 0, sh / 2 - 190, sw, "center")
        love.graphics.setFont(font(16))
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(sub, 20, sh / 2 - 140, sw - 40, "center")

        if self.state == "reward" then
            love.graphics.printf("PICK ONE  (click or 1/2/3)", 0, sh / 2 - 90, sw, "center")
            local mx, my = love.mouse.getPosition()
            for i, r in ipairs(cardRects()) do
                local o = self.offers[i]
                if o then
                    local t, text, col = Run.describe(o)
                    local hot = inside(r, mx, my)
                    love.graphics.setColor(hot and 0.22 or 0.12, hot and 0.22 or 0.12, hot and 0.3 or 0.18, 1)
                    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 8, 8)
                    love.graphics.setColor(col[1], col[2], col[3], 1)
                    love.graphics.rectangle("fill", r.x, r.y, r.w, 8, 8, 8)
                    love.graphics.setLineWidth(hot and 3 or 1)
                    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 8, 8)
                    love.graphics.setLineWidth(1)
                    love.graphics.setFont(font(16))
                    love.graphics.printf(i .. ".  " .. t, r.x + 12, r.y + 24, r.w - 24, "left")
                    love.graphics.setColor(0.85, 0.85, 0.9, 1)
                    love.graphics.printf(text, r.x + 12, r.y + 80, r.w - 24, "left")
                end
            end
            local rr = rerollRect()
            local can = self.coins >= Run.REROLL_COST
            love.graphics.setColor(can and 0.25 or 0.15, can and 0.25 or 0.15, can and 0.32 or 0.18, 1)
            love.graphics.rectangle("fill", rr.x, rr.y, rr.w, rr.h, 6, 6)
            love.graphics.setColor(can and 1 or 0.5, can and 0.85 or 0.5, can and 0.2 or 0.5, 1)
            love.graphics.printf("REROLL (R) - " .. Run.REROLL_COST .. " coins", rr.x, rr.y + 12, rr.w, "center")
        end
    end
    love.graphics.setFont(prev)
    love.graphics.pop()
end

-- Input while an overlay is shown. Returns true if it was handled.
function Run:pressed(x, y)
    if self.state == "reward" then
        for i, r in ipairs(cardRects()) do
            if inside(r, x, y) then
                if self:choose(i) then self:startHole() end
                return true
            end
        end
        if inside(rerollRect(), x, y) then self:reroll() end
        return true
    end
    return self.state ~= "playing"
end

function Run:key(key)
    if self.state == "reward" then
        local i = tonumber(key)
        if i and self:choose(i) then self:startHole() end
        if key == "r" then self:reroll() end
        return true
    elseif self.state == "over" or self.state == "complete" then
        if key == "n" then Run.start(os.time()) end
        return true
    end
    return false
end

-- Start a run inside the game (main.lua `--run`). Wraps the love callbacks so
-- the run's screens are drawn on top and take the input while shown.
function Run.start(seed)
    local first = current == nil
    current = Run.new(seed)
    current:startHole()
    print("run: seed " .. current.seed)
    if not first then return end
    local update, draw = love.update, love.draw
    local mousepressed, touchpressed, keypressed = love.mousepressed, love.touchpressed, love.keypressed
    function love.update(dt)
        if update then update(dt) end
        current:update()
    end
    function love.draw()
        if draw then draw() end
        current:draw()
    end
    function love.mousepressed(x, y, button, istouch, presses)
        if current.state ~= "playing" then
            if button == 1 and not istouch then current:pressed(x, y) end
            return
        end
        if mousepressed then mousepressed(x, y, button, istouch, presses) end
    end
    function love.touchpressed(id, x, y, ...)
        if current.state ~= "playing" then current:pressed(x, y); return end
        if touchpressed then touchpressed(id, x, y, ...) end
    end
    function love.keypressed(key, ...)
        if current:key(key) then return end
        if keypressed then keypressed(key, ...) end
    end
end

return Run
