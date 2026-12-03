-- levelgen/run.lua - Run prototype: a series of generated holes
--
--   love . --run [seed]        (or "START RUN" in the lab)
--
-- * 5 holes from the room generator, getting longer and gated
-- * no shot limit: take as many shots as you need. Par only pays: a hole
--   gives coins, more for shots under par (Scoring.coins)
-- * coins hang around the holes (src/coins.lua): fly through them
-- * your balls are SLOTS (src/loadout.lua, docs/BALL_SLOTS.md): 2 balls, each
--   a body + up to 2 properties; you start with a standard ball
-- * after each hole: coins (Scoring.coins) and a pick of 1 of 3 offers - a
--   new body or a property; reroll for coins. A body or a
--   property has to go somewhere: a free slot, onto a ball (a property), or
--   in place of a ball. FUSE (coins) makes one ball of two: the body of one,
--   the properties of both, and frees a slot
-- * a chest in a hole gives a ball for that hole only
-- * nothing is saved
--
-- Run state and logic are plain Lua (tested in levelgen/tests.lua); the
-- overlay screens are drawn on top of the game and take the input while shown.

local Generator = require("levelgen.generator")
local Params = require("levelgen.params")
local Export = require("levelgen.export")
local Loadout = require("src.loadout")
local Props = require("src.balls.props")
local BallIcon = require("src.balls.icon")

local Run = {}
Run.__index = Run

Run.HOLES = 6               -- default number of holes (a run can set its own)
Run.REROLL_COST = 10

-- opts (all optional, for the lab: start anywhere in a run):
--   hole, holes, coins, slots = {specs}
--   (old style: balls = {names} and mutations = {property ids} fill the slots)
function Run.new(seed, opts)
    opts = opts or {}
    local self = setmetatable({}, Run)
    self.seed = seed or os.time()
    self.rng = love.math.newRandomGenerator(self.seed)
    self.holes = opts.holes or Run.HOLES
    self.hole = math.max(1, math.min(self.holes, opts.hole or 1))
    self.coins = opts.coins or 0
    self.slots = {}
    for i, spec in ipairs(opts.slots or {}) do
        if i <= Loadout.SLOTS then self.slots[i] = Loadout.copy(spec) end
    end
    for _, b in ipairs(opts.balls or {}) do
        local spec = Loadout.fromName(b)
        if spec and #self.slots < Loadout.SLOTS then self.slots[#self.slots + 1] = spec end
    end
    if #self.slots == 0 then self.slots[1] = { body = "standard", props = {} } end
    for _, m in ipairs(opts.mutations or {}) do
        local id = Props.resolve(m) -- (old ids: frost -> ice)
        for i = 1, #self.slots do
            if id and Loadout.canAddProp(self.slots[i], id) then
                self.slots[i] = Loadout.withProp(self.slots[i], id)
                break
            end
        end
    end
    self.state = "playing"   -- playing | reward | place | fuse | complete
    self.offers = nil
    self.last = nil          -- result of the last hole
    return self
end

-- Generator parameters for hole i: longer courses and more gates later
function Run.holeParams(seed, i)
    local p = Params.defaults()
    p.archetype = "rooms"
    p.seed = seed * 100 + i
    p.roomCount = math.min(8, 1 + i)
    p.roomGates = (i >= 7 and 3) or (i >= 5 and 2) or (i >= 3 and 1) or 0
    p.width = 160 + math.min(80, i * 10)
    p.barrels = 2 + math.floor(i / 2)
    p.decor = 0.8                -- stalactites, rocks, sand piles, ledges
    p.barrelKinds = "mixed"
    p.chestContent = "gate ball"
    -- the first hole is short, so make it count: its middle room has
    -- something to play with (pond, bunker, boulder, a wall to blow up)
    p.featureFirst = i == 1
    -- coins hanging around the hole (src/coins.lua)
    p.coins = 2 + i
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
    -- the game balls the slots stand in for (gates, chests)
    local names = Loadout.names(self.slots)
    local balls = {}
    for _, b in ipairs(Loadout.NAMES) do balls[b] = names[b] == true end
    r.balls = balls
    local slots = {}
    for i, spec in ipairs(self.slots) do slots[i] = Loadout.toString(spec) end
    return Export.toTable(r.grid, r, {
        name = string.format("Run %d - hole %d/%d", self.seed, self.hole, self.holes),
        par = Run.estimatePar(r), session = true, mutations = {}, slots = slots,
    })
end

-- What hole i of a run looks like (for the lab's progression strip)
function Run.preview(seed, i)
    local r = Generator.generate(Run.holeParams(seed, i))
    local names, gates = {}, 0
    for _, room in ipairs(r.rooms or {}) do
        if room.name == "start" and room.variant then
            names[#names + 1] = "start (" .. room.variant .. ")"
        elseif room.name ~= "shaft" then
            names[#names + 1] = room.name
        end
        if room.gate then gates = gates + 1 end
    end
    return { result = r, par = Run.estimatePar(r), rooms = names, gates = gates }
end

-- A plausible state at the start of hole n: holes 1..n-1 played at par and a
-- random offer taken after each (the lab's "typical loadout")
function Run.simulateTo(seed, n, holes)
    local run = Run.new(seed, { holes = holes })
    local Scoring = require("src.scoring")
    while run.hole < n do
        local par = Run.estimatePar(Generator.generate(Run.holeParams(seed, run.hole)))
        run:holeWon(par, Scoring.result(par, par))
        if run.state ~= "reward" then break end
        run:choose(run.rng:random(1, #run.offers))
        if run.state == "place" then
            -- take the first place that adds something, else let it go
            local opts = run:placeOptions()
            local pick = #opts
            for i, o in ipairs(opts) do
                if o.kind == "add" or o.kind == "new" then pick = i; break end
            end
            run:place(pick)
        end
    end
    return run
end

-- Skip the current hole (lab: see the progression quickly): counts as par
function Run:skip()
    if self.state ~= "playing" then return false end
    local par = self.par or 4
    self:holeWon(par, require("src.scoring").result(par, par))
    return true
end

-- Options from the command line: --hole N --holes N --coins N
-- --slots heavy:ice+bouncy,standard   (or old style --balls a,b --mutations a,b)
function Run.optsFromArgs(args)
    local opts = {}
    local function list(v)
        local t = {}
        for item in (v or ""):gmatch("[^,]+") do t[#t + 1] = item end
        return t
    end
    for i, a in ipairs(args or {}) do
        local v = args[i + 1]
        if a == "--hole" then opts.hole = tonumber(v)
        elseif a == "--holes" then opts.holes = tonumber(v)
        elseif a == "--coins" then opts.coins = tonumber(v)
        elseif a == "--slots" then
            opts.slots = {}
            for _, str in ipairs(list(v)) do opts.slots[#opts.slots + 1] = Loadout.parse(str) end
        elseif a == "--balls" then opts.balls = list(v)
        elseif a == "--mutations" then opts.mutations = list(v) end
    end
    return opts
end

-- Finished the hole: coins (more under par); then offers (or the end)
function Run:holeWon(shots, score)
    local coins = score and score.coins or 10
    self.coins = self.coins + coins
    self.last = { shots = shots, par = score and score.par, term = score and score.term, coins = coins,
                  found = self.goldThisHole or 0 }
    if self.hole >= self.holes then
        self.state = "complete"
    else
        self.state = "reward"
        self.offers = self:makeOffers()
    end
end

-- 3 different offers from: bodies no slot has, properties
function Run:makeOffers()
    local pool = {}
    local haveBody = {}
    for _, spec in pairs(self.slots) do haveBody[spec.body] = true end
    for _, b in ipairs(Loadout.BODIES) do
        if not haveBody[b] then pool[#pool + 1] = { kind = "body", id = b } end
    end
    for _, p in ipairs(Props.LIST) do
        pool[#pool + 1] = { kind = "prop", id = p.id }
    end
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

local function nextHole(self)
    self.hole = self.hole + 1
    self.offers, self.pending = nil, nil
    self.state = "playing"
end

-- Pick offer i: a body or property goes to the "place" screen (where does
-- it go?)
function Run:choose(i)
    if self.state ~= "reward" then return false end
    local o = self.offers and self.offers[i]
    if not o then return false end
    self.pending = o
    self.state = "place"
    return true
end

-- Where the pending body / property can go: list of
-- {kind = "add" | "new" | "replace" | "skip", slot, spec, label}
function Run:placeOptions()
    local o = self.pending
    if not o then return {} end
    local list = {}
    local new = o.kind == "body" and { body = o.id, props = {} } or Loadout.withProp({ body = "standard", props = {} }, o.id)
    if o.kind == "prop" then
        for i = 1, Loadout.SLOTS do
            local spec = self.slots[i]
            if spec and Loadout.canAddProp(spec, o.id) then
                local s = Loadout.withProp(spec, o.id)
                list[#list + 1] = { kind = "add", slot = i, spec = s, short = "ADD TO BALL " .. i,
                                    icons = { { spec = spec }, "->", { spec = s } },
                                    label = string.format("ADD TO BALL %d:  %s  ->  %s", i, Loadout.name(spec), Loadout.name(s)) }
            end
        end
    end
    local free
    for i = 1, Loadout.SLOTS do if not self.slots[i] then free = free or i end end
    if free then
        list[#list + 1] = { kind = "new", slot = free, spec = new, short = "NEW BALL " .. free,
                            icons = { { spec = new } },
                            label = string.format("NEW BALL %d:  %s", free, Loadout.name(new)) }
    else
        for i = 1, Loadout.SLOTS do
            list[#list + 1] = { kind = "replace", slot = i, spec = new, short = "THROW AWAY BALL " .. i,
                                icons = { { spec = self.slots[i], dim = true }, "->", { spec = new } },
                                label = string.format("THROW AWAY BALL %d (%s) FOR %s", i, Loadout.name(self.slots[i]), Loadout.name(new)) }
        end
    end
    list[#list + 1] = { kind = "skip", label = "LEAVE IT", short = "LEAVE IT" }
    return list
end

function Run:place(i)
    if self.state ~= "place" then return false end
    local opt = self:placeOptions()[i]
    if not opt then return false end
    if opt.spec then self.slots[opt.slot] = opt.spec end
    nextHole(self)
    return true
end

-- Back from the place screen to the offers
function Run:back()
    if self.state == "place" or self.state == "fuse" then
        self.state, self.pending = "reward", nil
        return true
    end
    return false
end

-- Fusion: both slots full and enough coins? Returns ok, reason
function Run:canFuse()
    if not (self.slots[1] and self.slots[2]) then return false, "needs two balls" end
    if self.coins < Loadout.FUSE_COST then return false, "needs " .. Loadout.FUSE_COST .. " coins" end
    if not (Loadout.fuse(self.slots[1], self.slots[2]) or Loadout.fuse(self.slots[2], self.slots[1])) then
        local _, why = Loadout.fuse(self.slots[1], self.slots[2])
        return false, why
    end
    return true
end

function Run:startFuse()
    if self.state ~= "reward" or not self:canFuse() then return false end
    self.state = "fuse"
    return true
end

-- The two ways to fuse: keep the body of ball 1 or of ball 2
function Run:fuseOptions()
    local list = {}
    for k = 1, 2 do
        local keep, other = self.slots[k], self.slots[3 - k]
        local spec, why = Loadout.fuse(keep, other)
        local icons = { { spec = keep }, "+", { spec = other } }
        if spec then icons[4], icons[5] = "->", { spec = spec } end
        list[k] = { spec = spec, keep = k, icons = icons, short = "KEEP THE BODY OF BALL " .. k, why = why,
                    label = spec and string.format("BODY OF BALL %d:  %s", k, Loadout.name(spec))
                        or string.format("BODY OF BALL %d: %s", k, why) }
    end
    list[3] = { label = "BACK", short = "BACK" }
    return list
end

function Run:fuse(i)
    if self.state ~= "fuse" then return false end
    local opt = self:fuseOptions()[i]
    if not opt then return false end
    if opt.spec then
        self.coins = self.coins - Loadout.FUSE_COST
        self.slots = { opt.spec }
    end
    self.state = "reward"
    return true
end

-- How an offer is shown: title, text, colour
function Run.describe(o)
    if o.kind == "body" then
        return "BALL: " .. string.upper(o.id), "a new body (how the ball moves); keeps no properties",
            Loadout.BODY_COLORS[o.id] or { 1, 1, 1 }
    elseif o.kind == "prop" then
        local p = Props.byId[o.id]
        return "PROPERTY: " .. string.upper(p.name), p.text .. " - put it on a ball or start a new one", p.color
    else
        return "+" .. o.n .. " SPARE STROKES", "more shots over par allowed for the rest of the run", { 0.6, 1, 0.6 }
    end
end

---------------------------------------------------------------------------
-- In the game: load holes, overlay screens, input
---------------------------------------------------------------------------

local current -- the run being played

-- While a run is on screen the game loads its hole instead of a level file
-- (also when the level is reset); otherwise the menu's levels as before
local loaderInstalled = false
local function installLoader()
    if loaderInstalled then return end
    loaderInstalled = true
    local Menu = require("src.menu")
    local original = Menu.loadLevel
    Menu.loadLevel = function(n)
        if current and current.inGame and current.data then return current.data end
        return original(n)
    end
end

-- Is the run on screen (not left to the menu)?
local function active() return current ~= nil and current.inGame end
Run.isActive = active

function Run:startHole()
    local Game = require("src.game")
    local Menu = require("src.menu")
    local data = self:buildHole()
    self.par = data.par
    self.data = data
    self.inGame = true
    if current and current ~= self then current.inGame = false end
    current = self
    installLoader()
    Menu.active = false
    Game.currentMode = Game.MODES.PLAY
    Game.init(Game.MODES.PLAY, 1)
    Game.run = self
    self.state = "playing"
    self.shotsTaken = 0
    self.goldThisHole = 0
    love.window.setTitle("Square Golf - " .. data.name)
end

-- The level was reset (Game.init cleared Game.run and the shot counter): the
-- terrain comes back, but the shots already taken still count, otherwise a
-- reset would get around the run's stroke limit
function Run:levelReset()
    local Game = require("src.game")
    Game.run = self
    if self.state == "playing" then Game.attempts = self.shotsTaken or 0 end
end

-- Called every frame after the game's update
function Run:update()
    local Game = require("src.game")
    if self.state ~= "playing" or not Game.ball then return end
    -- coins picked up in this hole. A level reset puts them back: only
    -- coins beyond what this hole already paid count.
    local gold = Game.coinsCollected or 0
    if gold > (self.goldThisHole or 0) then
        self.coins = self.coins + gold - (self.goldThisHole or 0)
        self.goldThisHole = gold
    end
    if Game.gameWon then
        self:holeWon(Game.attempts, Game.score)
        return
    end
    self.shotsTaken = Game.attempts
end

local fonts = {}
local function font(size)
    if not fonts[size] then fonts[size] = love.graphics.newFont("fonts/pixel_font.ttf", size) end
    return fonts[size]
end

-- Screen layout of the overlays (reward / place / fuse), from the top:
-- title, result line, your balls, then the offers or the options
local function top() return math.max(10, love.graphics.getHeight() / 2 - 300) end

-- Card rectangles of the reward screen
local function cardRects()
    local sw = love.graphics.getWidth()
    local w = math.min(300, (sw - 80) / 3)
    local h = 230
    local x0 = (sw - (3 * w + 40)) / 2
    local y = top() + 220
    local rects = {}
    for i = 1, 3 do rects[i] = { x = x0 + (i - 1) * (w + 20), y = y, w = w, h = h } end
    return rects
end

local function rerollRect()
    local sw = love.graphics.getWidth()
    return { x = sw / 2 - 270, y = top() + 470, w = 260, h = 48 }
end

local function fuseRect()
    local sw = love.graphics.getWidth()
    return { x = sw / 2 + 10, y = top() + 470, w = 260, h = 48 }
end

-- Rows of the place / fuse screens, one under the other
local function listRects(n)
    local sw = love.graphics.getWidth()
    local w = math.min(680, sw - 40)
    local rects = {}
    for i = 1, n do rects[i] = { x = (sw - w) / 2, y = top() + 222 + (i - 1) * 72, w = w, h = 64 } end
    return rects
end

-- The ball buttons while playing a hole (bottom left)
local function slotRects(n)
    local _, sh = love.graphics.getDimensions()
    local rects = {}
    for i = 1, n do rects[i] = { x = 16 + (i - 1) * 252, y = sh - 76, w = 240, h = 60 } end
    return rects
end

local function inside(r, x, y) return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end

local function drawButton(r, label, col, hot, enabled, textX)
    if enabled == nil then enabled = true end
    love.graphics.setColor(hot and enabled and 0.24 or 0.13, hot and enabled and 0.24 or 0.13, hot and enabled and 0.32 or 0.18, 0.95)
    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 6, 6)
    col = col or { 1, 1, 1 }
    local a = enabled and 1 or 0.4
    love.graphics.setColor(col[1], col[2], col[3], a)
    love.graphics.rectangle("fill", r.x, r.y, 6, r.h, 6, 6)
    love.graphics.setLineWidth(hot and enabled and 2 or 1)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 6, 6)
    love.graphics.setLineWidth(1)
    if label then
        love.graphics.setColor(1, 1, 1, a)
        local tx = textX or (r.x + 14)
        love.graphics.printf(label, tx, r.y + (r.h - love.graphics.getFont():getHeight()) / 2, r.x + r.w - tx - 8, "left")
    end
end

-- Your balls, as text (tests, the console)
function Run:slotsText()
    local parts = {}
    for i = 1, Loadout.SLOTS do
        parts[#parts + 1] = i .. ": " .. (self.slots[i] and Loadout.name(self.slots[i]) or "(empty)")
    end
    return "YOUR BALLS   " .. table.concat(parts, "     ")
end

-- Your balls, drawn: one box per slot with the ball and its name
function Run:drawSlots(y)
    local sw = love.graphics.getWidth()
    local w, gap = 300, 20
    local x0 = (sw - (Loadout.SLOTS * w + (Loadout.SLOTS - 1) * gap)) / 2
    love.graphics.setFont(font(16))
    love.graphics.setColor(0.7, 0.7, 0.75, 1)
    love.graphics.printf("YOUR BALLS", 0, y, sw, "center")
    y = y + 22
    for i = 1, Loadout.SLOTS do
        local spec = self.slots[i]
        local r = { x = x0 + (i - 1) * (w + gap), y = y, w = w, h = 64 }
        love.graphics.setColor(0.12, 0.12, 0.17, 0.95)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 6, 6)
        love.graphics.setColor(0.35, 0.35, 0.45, 1)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 6, 6)
        if spec then
            BallIcon.draw(spec, r.x + 40, r.y + 32, 2)
            love.graphics.setColor(1, 1, 1, 1)
            local f = love.graphics.getFont()
            local _, lines = f:getWrap(Loadout.name(spec), r.w - 104)
            local ty = r.y + (r.h - #lines * f:getHeight()) / 2
            love.graphics.print(i .. ".", r.x + 76, ty)
            love.graphics.printf(Loadout.name(spec), r.x + 96, ty, r.w - 104, "left")
        else
            love.graphics.setColor(0.4, 0.4, 0.45, 1)
            love.graphics.rectangle("line", r.x + 20, r.y + 12, 40, 40)
            love.graphics.print(i .. ".  (empty)", r.x + 76, r.y + 22)
        end
    end
end

-- A row of ball icons and signs ("->", "+") from (x, cy); returns the end x
local function drawIcons(icons, x, cy, scale)
    for _, ic in ipairs(icons or {}) do
        if type(ic) == "string" then
            love.graphics.setColor(1, 0.85, 0.2, 1)
            local f = love.graphics.getFont()
            love.graphics.print(ic, x, cy - f:getHeight() / 2)
            x = x + f:getWidth(ic) + 14
        else
            BallIcon.draw(ic.spec, x + 10 * scale, cy, scale, { alpha = ic.dim and 0.45 or nil })
            x = x + 20 * scale + 18
        end
    end
    return x
end

-- Ball bar while playing: the slots (and a chest's ball), click or 1/2/3
local function drawSlotBar()
    local Game = require("src.game")
    local list = Loadout.gameBalls(Game)
    if not list then return end
    local mx, my = love.mouse.getPosition()
    love.graphics.setFont(font(16))
    for i, r in ipairs(slotRects(#list)) do
        local item = list[i]
        local sel = Game.session.slot == item.index
        drawButton(r, nil, Loadout.color(item.spec), sel or inside(r, mx, my), true)
        BallIcon.draw(item.spec, r.x + 36, r.y + r.h / 2, 1.6)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print(tostring(i), r.x + 12, r.y + 4)
        local label = Loadout.name(item.spec) .. (item.index == "chest" and "  (this hole)" or "")
        local f = love.graphics.getFont()
        local _, lines = f:getWrap(label, r.w - 74)
        love.graphics.printf(label, r.x + 66, r.y + (r.h - #lines * f:getHeight()) / 2, r.w - 74, "left")
        if sel then
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.setLineWidth(3)
            love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 6, 6)
            love.graphics.setLineWidth(1)
        end
    end
end

-- An offer card: the ball it gives you (a property is shown on a plain ball)
local function drawCard(r, i, o, hot)
    local t, text, col = Run.describe(o)
    love.graphics.setColor(hot and 0.22 or 0.12, hot and 0.22 or 0.12, hot and 0.3 or 0.18, 1)
    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 8, 8)
    love.graphics.setColor(col[1], col[2], col[3], 1)
    love.graphics.rectangle("fill", r.x, r.y, r.w, 8, 8, 8)
    love.graphics.setLineWidth(hot and 3 or 1)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 8, 8)
    love.graphics.setLineWidth(1)
    -- the ball on a little backdrop
    local cx, cy = r.x + r.w / 2, r.y + 62
    love.graphics.setColor(0.06, 0.06, 0.09, 1)
    love.graphics.rectangle("fill", cx - 60, cy - 46, 120, 92, 6, 6)
    local spec = o.kind == "body" and { body = o.id, props = {} } or { body = "standard", props = { o.id } }
    BallIcon.draw(spec, cx, cy, hot and 3.4 or 3)
    love.graphics.setFont(font(16))
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(i .. ".  " .. t, r.x + 12, r.y + 120, r.w - 24, "center")
    love.graphics.setColor(0.8, 0.8, 0.86, 1)
    love.graphics.printf(text, r.x + 14, r.y + 150, r.w - 28, "center")
end

function Run:draw()
    local Game = require("src.game")
    local sw, sh = love.graphics.getDimensions()
    love.graphics.push()
    love.graphics.origin()
    local prev = love.graphics.getFont()

    -- run status line (under the shots counter)
    love.graphics.setFont(font(16))
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", 0, 34, 420, 24)
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.print(string.format("RUN  hole %d/%d   par %d   coins %d    S: skip",
        self.hole, self.holes, self.par or 0, self.coins), 6, 38)

    if self.state == "playing" then drawSlotBar() end

    if self.state ~= "playing" then
        local y0 = top()
        love.graphics.setColor(0, 0, 0, 0.82)
        love.graphics.rectangle("fill", 0, 0, sw, sh)
        love.graphics.setFont(font(28))
        local title, sub
        local l = self.last
        local screens = self.state == "reward" or self.state == "place" or self.state == "fuse"
        if screens then
            title = string.format("HOLE %d CLEARED", self.hole)
            sub = string.format("%d shots%s%s   +%d coins for the hole%s   (%d coins)", l.shots, l.par and ("  (par " .. l.par .. ")") or "",
                l.term and ("  " .. l.term) or "", l.coins,
                (l.found or 0) > 0 and string.format(", +%d picked up", l.found) or "", self.coins)
        else
            title = "RUN COMPLETE!"
            sub = string.format("all %d holes - %d coins.  N: new run", self.holes, self.coins)
        end
        love.graphics.setColor(1, 0.85, 0.2, 1)
        love.graphics.printf(title, 0, screens and y0 or sh / 2 - 60, sw, "center")
        love.graphics.setFont(font(16))
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(sub, 20, (screens and y0 or sh / 2 - 60) + 40, sw - 40, "center")
        if screens then self:drawSlots(y0 + 74) end

        if self.state == "reward" then
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.printf("PICK ONE  (click or 1/2/3)", 0, y0 + 192, sw, "center")
            local mx, my = love.mouse.getPosition()
            for i, r in ipairs(cardRects()) do
                local o = self.offers[i]
                if o then drawCard(r, i, o, inside(r, mx, my)) end
            end
            local rr = rerollRect()
            local can = self.coins >= Run.REROLL_COST
            drawButton(rr, nil, { 1, 0.85, 0.2 }, can and inside(rr, mx, my), can)
            love.graphics.setColor(can and 1 or 0.5, can and 0.85 or 0.5, can and 0.2 or 0.5, 1)
            love.graphics.printf("REROLL (R) - " .. Run.REROLL_COST .. " coins", rr.x, rr.y + 6, rr.w, "center")
            love.graphics.setColor(0.7, 0.7, 0.75, can and 1 or 0.5)
            love.graphics.printf("three new offers", rr.x, rr.y + 26, rr.w, "center")
            local fr = fuseRect()
            local okF, why = self:canFuse()
            drawButton(fr, nil, { 1, 0.85, 0.2 }, okF and inside(fr, mx, my), okF)
            love.graphics.setColor(okF and 1 or 0.5, okF and 0.85 or 0.5, okF and 0.2 or 0.5, 1)
            love.graphics.printf("FUSE (F) - " .. Loadout.FUSE_COST .. " coins", fr.x, fr.y + 6, fr.w, "center")
            love.graphics.setColor(0.7, 0.7, 0.75, okF and 1 or 0.5)
            love.graphics.printf(okF and "one ball from both: frees a slot" or why, fr.x, fr.y + 26, fr.w, "center")
        elseif self.state == "place" or self.state == "fuse" then
            local opts, head
            if self.state == "place" then
                local t = Run.describe(self.pending)
                opts, head = self:placeOptions(), "WHERE DOES IT GO?   " .. t
            else
                opts, head = self:fuseOptions(), string.format("FUSE YOUR BALLS (%d coins): KEEP WHICH BODY?", Loadout.FUSE_COST)
            end
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.printf(head .. "   (click or 1-" .. #opts .. ", Esc/Backspace: back)", 20, y0 + 192, sw - 40, "center")
            local mx, my = love.mouse.getPosition()
            for i, r in ipairs(listRects(#opts)) do
                local o = opts[i]
                local enabled = o.spec ~= nil or o.kind == "skip" or o.short == "BACK"
                drawButton(r, nil, o.spec and Loadout.color(o.spec) or { 0.5, 0.5, 0.55 }, inside(r, mx, my), enabled)
                love.graphics.setColor(1, 1, 1, enabled and 1 or 0.5)
                love.graphics.print(tostring(i), r.x + 16, r.y + r.h / 2 - 9)
                local x = drawIcons(o.icons, r.x + 40, r.y + r.h / 2, 2)
                if not o.icons then x = r.x + 40 end
                love.graphics.setColor(1, 1, 1, enabled and 1 or 0.5)
                local second = o.spec and Loadout.name(o.spec) or o.why
                love.graphics.printf(o.short or o.label, x + 6, r.y + (second and 12 or r.h / 2 - 9), r.x + r.w - x - 14, "left")
                if second then
                    love.graphics.setColor(0.75, 0.75, 0.8, enabled and 1 or 0.6)
                    love.graphics.printf(second, x + 6, r.y + 34, r.x + r.w - x - 14, "left")
                end
            end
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
                if self:choose(i) and self.state == "playing" then self:startHole() end
                return true
            end
        end
        if inside(rerollRect(), x, y) then self:reroll() end
        if inside(fuseRect(), x, y) then self:startFuse() end
        return true
    elseif self.state == "place" or self.state == "fuse" then
        local n = self.state == "place" and #self:placeOptions() or #self:fuseOptions()
        for i, r in ipairs(listRects(n)) do
            if inside(r, x, y) then self:pickListed(i); return true end
        end
        return true
    elseif self.state == "playing" then
        -- the ball bar
        local Game = require("src.game")
        local list = Loadout.gameBalls(Game)
        if list then
            for i, r in ipairs(slotRects(#list)) do
                if inside(r, x, y) then
                    Loadout.selectSlot(Game, list[i].index)
                    return true
                end
            end
        end
        return false
    end
    return true
end

-- Option i of the place / fuse screen
function Run:pickListed(i)
    if self.state == "place" then
        if self:place(i) then self:startHole() end
    elseif self.state == "fuse" then
        local opt = self:fuseOptions()[i]
        if opt and (opt.spec or opt.label == "BACK") then self:fuse(i) end
    end
end

function Run:key(key)
    if self.state == "playing" and key == "s" then
        self:skip()
        return true
    end
    if self.state == "playing" then
        local i = tonumber(key)
        local Game = require("src.game")
        local list = Loadout.gameBalls(Game)
        if i and list and list[i] then
            Loadout.selectSlot(Game, list[i].index)
            return true
        end
        return false
    end
    if self.state == "reward" then
        local i = tonumber(key)
        if i and self:choose(i) and self.state == "playing" then self:startHole() end
        if key == "r" then self:reroll() end
        if key == "f" then self:startFuse() end
        return true
    elseif self.state == "place" or self.state == "fuse" then
        local i = tonumber(key)
        if i then self:pickListed(i) end
        if key == "backspace" then self:back() end
        return true
    elseif self.state == "complete" then
        if key == "n" then Run.start(os.time()) end
        return true
    end
    return false
end

-- Start a run inside the game (main.lua `--run`). Wraps the love callbacks so
-- the run's screens are drawn on top and take the input while shown.
function Run.start(seed, opts)
    local first = current == nil
    current = Run.new(seed, opts)
    current:startHole()
    print("run: seed " .. current.seed)
    if not first then return end
    local update, draw = love.update, love.draw
    local mousepressed, touchpressed, keypressed = love.mousepressed, love.touchpressed, love.keypressed
    function love.update(dt)
        if update then update(dt) end
        if active() then
            local Game = require("src.game")
            if Game.currentMode == Game.MODES.PLAY then
                if Game.run ~= current then current:levelReset() end -- (a level reset clears it)
                current:update()
            end
        end
    end
    function love.draw()
        if draw then draw() end
        if active() then current:draw() end
    end
    function love.mousepressed(x, y, button, istouch, presses)
        if active() and current.state ~= "playing" then
            if button == 1 and not istouch then current:pressed(x, y) end
            return
        end
        if active() and button == 1 and not istouch and current:pressed(x, y) then return end -- (the ball bar)
        if mousepressed then mousepressed(x, y, button, istouch, presses) end
    end
    function love.touchpressed(id, x, y, ...)
        if active() and current.state ~= "playing" then current:pressed(x, y); return end
        if active() and current:pressed(x, y) then return end -- (the ball bar)
        if touchpressed then touchpressed(id, x, y, ...) end
    end
    function love.keypressed(key, ...)
        if active() then
            if key == "escape" and current:back() then
                return
            elseif key == "escape" then
                current.inGame = false -- back to the menu: the run stops
            elseif current:key(key) then
                return
            end
        end
        if keypressed then keypressed(key, ...) end
    end
end

return Run
