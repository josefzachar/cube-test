-- levelgen/run.lua - Run prototype: a series of generated holes
--
--   love . --run [seed]        (or "START RUN" in the lab)
--
-- * 5 holes from the room generator, getting longer and gated
-- * no shot limit: take as many shots as you need. A level pays the same
--   coins however many it took (Scoring.coins)
-- * coins hang around the holes (src/coins.lua): fly through them
-- * your balls are SLOTS (src/loadout.lua, docs/BALL_SLOTS.md): 2 balls, each
--   a body + up to 4 properties; you start with a standard ball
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

local Run = {}
Run.__index = Run

-- A run is endless for now: it goes on until the player leaves it (MENU).
-- Run.HOLES / STORY_HOLES are the pace things are spread over (the views
-- going down, bigger balls on the cards); past it the difficulty stays at
-- its top. A run given `holes` (the lab, tests) ends after them.
Run.HOLES = 6               -- the pace of a dev run
Run.STORY_HOLES = 8         -- the pace of a normal run
Run.ENDLESS = math.huge
Run.REROLL_COST = 4 -- (the first reroll in a shop; each one more in the same shop costs REROLL_GROWTH x the last)
Run.REROLL_GROWTH = 3
-- Holes go in stretches of this many in one biome: the same theme (sand,
-- ice, fire caves) and the same view behind; then deeper and a new one
Run.HOLES_PER_BIOME = 2

-- (an endless run: the views go down over 5 stretches and start again at
-- the surface)
local function paced(i, n)
    if n ~= Run.ENDLESS then return i, n end
    local cycle = 5 * Run.HOLES_PER_BIOME
    return (i - 1) % cycle + 1, cycle
end

-- How deep hole i of n is, 0..1, a step per stretch
function Run.depth(i, n)
    i, n = paced(i, n)
    local per = Run.HOLES_PER_BIOME
    local acts = math.ceil(n / per)
    return math.floor((i - 1) / per) / math.max(1, acts - 1)
end

-- What shows behind hole i of n (src/backdrop.lua): one view per stretch,
-- going down; a run always starts at the surface and ends in magma, the
-- views between as many as there are stretches for
local VIEWS = {
    [1] = { "cave" },
    [2] = { "surface", "magma" },
    [3] = { "surface", "cave", "magma" },
    [4] = { "surface", "dusk", "cave", "magma" },
    [5] = { "surface", "dusk", "cave", "deep", "magma" },
}
function Run.view(i, n)
    i, n = paced(i, n)
    local per = Run.HOLES_PER_BIOME
    local acts = math.ceil(n / per)
    local act = math.floor((i - 1) / per) + 1
    local list = VIEWS[math.min(5, acts)]
    return list[math.min(#list, act)]
end
-- The shop between levels: 3 cards, nothing is free. Prices go by DEPTH -
-- the level just cleared - never by what you own (going by the upgrades your
-- balls had, swapping a ball full of upgrades for a new one made the next
-- upgrade cheap). An upgrade: PRICE_BASE at level 2, PRICE_STEP more a level
-- up to level PRICE_KNEE, then PRICE_LATE a level; a new ball and "+1 SLOT"
-- the same curve, dearer. Fitted with tools/economy_sim.py so a player
-- owns about as many upgrades by level 5 / 10 / 15 as with the old prices
-- (keep them in sync).
Run.PRICE_BASE, Run.PRICE_STEP, Run.PRICE_LATE, Run.PRICE_KNEE = 18, 6, 5, 10
Run.BODY_FACTOR = 1.5 -- (a new ball: half as dear again as an upgrade; +10 a slot more)
Run.SLOT_FACTOR = 1.65 -- "+1 SLOT": one more upgrade fits on a ball (dear)
function Run.price(kind, level, cap)
    level = math.max(2, level or 2)
    local p = Run.PRICE_BASE + Run.PRICE_STEP * (math.min(level, Run.PRICE_KNEE) - 2)
        + Run.PRICE_LATE * math.max(0, level - Run.PRICE_KNEE)
    if kind == "body" then return math.floor(p * Run.BODY_FACTOR + 0.5) + ((cap or Loadout.START_CAP) - Loadout.START_CAP) * 10 end
    if kind == "slot" then return math.floor(p * Run.SLOT_FACTOR + 0.5) end
    if kind == "ballslot" then return math.floor(p * Run.BALLSLOT_FACTOR + 0.5) end
    return p
end
Run.SLOT_WEIGHT = 0.7 -- (how often it is among the cards, against an upgrade's 1)
-- "3RD BALL": room for one more ball (a plain one comes in it). Rare and
-- dear: from level BALLSLOT_FROM a shop has it BALLSLOT_CHANCE of the time,
-- at BALLSLOT_FACTOR x an upgrade. tools/economy_sim.py (third_ball): a
-- player who saves for it once it shows gets it by level 15 in ~12 / 25 /
-- 32 % of runs (weak / average / good), giving up ~1.5 upgrades; one who
-- doesn't save hardly ever can pay for it.
Run.BALLSLOT_FACTOR, Run.BALLSLOT_CHANCE, Run.BALLSLOT_FROM = 2.0, 0.15, 5
Run.MAX_BALLS = 3

-- opts (all optional, for the lab: start anywhere in a run):
--   hole, holes, coins, slots = {specs}
--   (old style: balls = {names} and mutations = {property ids} fill the slots)
function Run.new(seed, opts)
    opts = opts or {}
    local self = setmetatable({}, Run)
    self.seed = seed or os.time()
    self.rng = love.math.newRandomGenerator(self.seed)
    -- "story" (the menu's Run): it starts with holes that teach the game, then
    -- they get bigger and harder; "dev" (Dev run, the tools): everything from
    -- the first hole
    self.mode = opts.mode or "dev"
    self.biome = opts.biome -- (the menu's Biomes: every hole in this one, no choice of the next)
    self.pace = opts.holes or (self.mode == "story" and Run.STORY_HOLES or Run.HOLES)
    self.holes = opts.holes or Run.ENDLESS
    self.hole = math.max(1, math.min(self.holes, opts.hole or 1))
    self.coins = opts.coins or 0
    self.maxBalls = opts.maxBalls -- (nil: Loadout.SLOTS; a "3RD BALL" card makes it 3)
    self.slots = {}
    for i, spec in ipairs(opts.slots or {}) do
        if i <= (opts.maxSlots or Loadout.SLOTS) then self.slots[i] = Loadout.copy(spec) end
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

-- The first holes of a story run: each shows one thing, no words needed
--   1  the tee in a high domed hall in the middle (the menu shows it
--      behind the title), a tunnel or a cave each way to a portal at each
--      end: nothing hard, but too far for one shot - try the controls (a
--      hand shows how)
--   2  one obstacle on the way (a pond or a bunker), coins to fly through
--   3  a wall with a barrel in front of it: blow it up
--   4  lava: jump it or put it out
-- then generated holes, a room and a bit wider each time, gates from hole 6
local LESSONS = {
    { rooms = { { "cavern", "pond" }, { "corridor", "bunker" }, { "pond", "cavern" }, { "bunker", "corridor" } },
      start = "centre", twin = true, green = "air", rows = 110, drop = 45, coins = 7, width = 1.5, height = 150, open = 0.9 },
    -- (no small levels: four rooms on the way at least; one portal - two
    -- would sit close together in a level this size)
    { rooms = { { "corridor", "pond", "cavern", "bunker" }, { "bunker", "corridor", "pond", "cavern" }, { "cavern", "pond", "corridor", "bunker" } },
      start = "flat", portals = 1, coins = 6, width = 1.4 },
    { rooms = { { "corridor", "rock wall", "cavern", "pond" }, { "cavern", "drop", "rock wall", "corridor" } }, green = "wall", portals = 1, coins = 6, width = 1.3 },
    { rooms = { { "lava pit", "corridor", "cavern", "pond" }, { "corridor", "dam", "cavern", "lava pit" }, { "climb", "lava pit", "corridor", "bunker" } },
      green = "ceiling", portals = 1, coins = 7, width = 1.3 },
}
Run.LESSONS = LESSONS

local function storyParams(p, seed, i)
    local lesson = LESSONS[i]
    if lesson then
        p.roomPlan = #lesson.rooms > 0 and lesson.rooms[(seed + i) % #lesson.rooms + 1] or {}
        p.startVariant = lesson.start
        p.twinPortals = lesson.twin -- (the tee in the middle, a portal each way: the menu shows it)
        p.viewRows = lesson.rows
        p.portals = lesson.portals or p.portals
        p.lush = lesson.twin -- (the first level, behind the menu: grass grows thick)
        p.dropIn = lesson.drop -- (the ball falls in from this many rows over the tee)
        if lesson.twin then -- (the way left: another pair of rooms)
            p.wingPlan = lesson.rooms[(seed + i + 1) % #lesson.rooms + 1]
        end
        p.greenVariant = lesson.green or "floor" -- (the harder portals come later)
        p.roomWidth = lesson.width
        p.roomGates = 0
        p.barrels = 0
        p.coins = lesson.coins
        p.decor = 0.4
        p.height = lesson.height or 130
        p.openness = lesson.open or 0.75
        p.width = 400 -- (one row)
        p.bonusChests = i == 4 and 1 or 0 -- (a chest shows up once before the generated holes)
        return p
    end
    local k = i - #LESSONS -- 1, 2, 3 ...
    -- (after the lessons the holes get big at once: 5 rooms, then one more
    -- each hole - 2 rooms made the first generated holes short "noodles")
    p.roomCount = math.min(9, 4 + k)
    p.roomGates = (k >= 5 and 2) or (k >= 2 and 1) or 0
    -- long rows (fewer shafts down), tall open rooms
    p.width = math.min(420, 260 + k * 30)
    p.height = math.min(160, 120 + k * 10)
    p.openness = 0.85
    p.roomWidth = math.min(1.7, 1.3 + k * 0.08)
    p.barrels = 1 + math.floor(math.min(k, 8) / 2) -- (an endless run: the top from level 12 on)
    p.coins = 4 + math.min(k, 8)
    p.bonusChests = ((seed + i) % 3 ~= 0) and 1 or 0 -- two holes in three
    -- upgrades hide off the way (levelgen/hidden.lua): one a level, two later
    p.hiddenChests = (k >= 4 and (seed + i) % 2 == 0) and 2 or 1
    p.modifiers = 0.35
    p.bigRoom = 0.5
    -- rooms stretched taller (levelgen/rooms.lua Rooms.stretch): fewer tight corridors
    p.stretch = 0.45
    p.stretchRows = { 8, 18 }
    Run.pickLayout(p, seed, i)
    Run.applyFlavour(p, seed, i)
    Run.applySurprise(p, seed, i)
    return p
end

-- Surprises: now and then a hole is special (not the first ones of a story
-- run). Each has a chance per hole; at most one.
--   golden    the hole pays double
--   hoard     three times the coins hanging around
--   powder    barrels everywhere (and the chaos bonus cap doubled)
--   treasure  an extra chest
--   dark      the cave is dark: light only around the ball and the hole
--             (src/darkness.lua)
Run.SURPRISES = {
    { id = "golden", chance = 0.07, title = "GOLDEN LEVEL: it pays double" },
    { id = "hoard", chance = 0.08, title = "A HOARD: coins everywhere" },
    { id = "powder", chance = 0.07, title = "POWDER CAVE: barrels everywhere" },
    { id = "treasure", chance = 0.06, title = "TREASURE: one more chest" },
    { id = "dark", chance = 0.05, title = "DARK CAVE: only the ball gives light" },
}
function Run.pickSurprise(seed, i)
    local rng = love.math.newRandomGenerator(seed * 97 + i * 13)
    local roll = rng:random()
    for _, s in ipairs(Run.SURPRISES) do
        if roll < s.chance then return s end
        roll = roll - s.chance
    end
end
function Run.applySurprise(p, seed, i)
    local s = Run.pickSurprise(seed, i)
    if not s then return end
    p.surprise = s.id
    if s.id == "hoard" then p.coins = (p.coins or 3) * 3
    elseif s.id == "powder" then p.barrels = (p.barrels or 2) * 3 + 3
    elseif s.id == "treasure" then p.bonusChests = (p.bonusChests or 0) + 1 end
end

-- The shape of a hole: one long row, a snake of rows, or a descent (short
-- rows: more ways down). Sets p.width; p.layout says which.
Run.LAYOUTS = { { "long", 2 }, { "snake", 5 }, { "descent", 2 } }
function Run.pickLayout(p, seed, i)
    local rng = love.math.newRandomGenerator(seed * 53 + i * 11)
    local total = 0
    for _, l in ipairs(Run.LAYOUTS) do total = total + l[2] end
    local roll, pick = rng:random() * total, "snake"
    for _, l in ipairs(Run.LAYOUTS) do
        roll = roll - l[2]
        if roll <= 0 then pick = l[1]; break end
    end
    p.layout = pick
    if pick == "long" then p.width = 4000
    elseif pick == "descent" then p.width = 130 end
    return pick
end

-- Flavours: every level from the third on has a character of its own, so
-- the levels of a long run don't run together - its rooms weighted
-- (rooms: name -> multiplier, gates too), its room twist (mod: a
-- levelgen/rooms.lua modifier, most of the time), its shape (tune: params).
-- It depends on the level's biome too (two branches of the map differ);
-- two levels in a row of one biome never share one. Its name shows when the
-- level starts.
Run.FLAVOURS = {
    { id = "flooded", title = "FLOODED HALLS", weight = 1, mod = "flooded",
      rooms = { lake = 4, siphon = 4, pond = 3, ["flooded gallery"] = 4, dam = 3, ["frozen dam"] = 2, ["flooded chamber"] = 3, ["salt plug"] = 2 } },
    { id = "inferno", title = "THE FURNACE", weight = 1, mod = "timberShelf",
      rooms = { ["lava river"] = 4, ["lava pit"] = 4, ["gas dome"] = 3, ["timber loft"] = 3, ["timber barricade"] = 4, ["steam chimney"] = 3, ["barrel chain"] = 3 },
      tune = function(p) p.barrels = (p.barrels or 2) + 2 end },
    { id = "falling", title = "LOOSE CEILINGS", weight = 1, mod = "sandCeiling",
      rooms = { ["sand hopper"] = 4, ["glass hopper"] = 4, ["ice bridge"] = 3, ["glass floor"] = 3, ["boulder slope"] = 4, ["timber loft"] = 2, ["glass wall"] = 3 } },
    { id = "caverns", title = "GREAT CAVERNS", weight = 1, mod = "boulders",
      rooms = { cavern = 5, lake = 3, chasm = 3, ["lava river"] = 2 },
      tune = function(p) p.roomWidth = 1.7; p.openness = 1; p.height = 165; p.layout = "long"; p.width = 4000; p.bigRoom = 1 end },
    { id = "tunnels", title = "THE WARRENS", weight = 1,
      rooms = { corridor = 4, bunker = 3, fork = 4, drop = 2, climb = 2, ["dirt plug"] = 3, ["rock wall"] = 2 },
      tune = function(p) p.openness = 0.55; p.height = 120; p.roomGates = (p.roomGates or 0) + 1; p.layout = "snake"; p.bigRoom = 0 end },
    { id = "depths", title = "THE SHAFTS", weight = 1,
      rooms = { drop = 3, climb = 3, chasm = 3, fork = 2 },
      tune = function(p) p.layout = "descent"; p.width = 130; p.climbChance = 0.6 end },
    { id = "hoard", title = "THE HOARD", weight = 0.7, mod = "timberShelf",
      rooms = { vault = 5, ["glass floor"] = 3, ["timber loft"] = 3, ["gas dome"] = 2 },
      tune = function(p) p.hiddenChests = (p.hiddenChests or 0) + 1; p.goldVeins = 4; p.coins = math.floor((p.coins or 4) * 1.5) end },
    { id = "mixed", title = nil, weight = 0.8, rooms = {} },
}
local flavourMemo = {}
function Run.pickFlavour(seed, i, theme)
    if i < 3 then return nil end
    local key = seed .. ":" .. i .. ":" .. tostring(theme)
    if flavourMemo[key] ~= nil then return flavourMemo[key] or nil end
    local prev = Run.pickFlavour(seed, i - 1, theme)
    local salt = 0
    for c in tostring(theme or ""):gmatch(".") do salt = (salt * 31 + c:byte()) % 100003 end
    local rng = love.math.newRandomGenerator(seed * 131 + i * 17 + salt * 7919)
    local total = 0
    for _, f in ipairs(Run.FLAVOURS) do if f ~= prev then total = total + f.weight end end
    local roll, pick = rng:random() * total, nil
    for _, f in ipairs(Run.FLAVOURS) do
        if f ~= prev then
            roll = roll - f.weight
            if roll <= 0 then pick = f; break end
        end
    end
    pick = pick or Run.FLAVOURS[#Run.FLAVOURS]
    flavourMemo[key] = pick
    return pick
end
function Run.applyFlavour(p, seed, i)
    local f = Run.pickFlavour(seed, i, p.theme)
    if not f then return end
    p.flavour = f.id
    p.flavourRooms, p.flavourMod = f.rooms, f.mod
    if f.tune then f.tune(p) end
end

-- Generator parameters for hole i: longer courses and more gates later
-- (theme: the biome chosen for the level, if known - its flavour goes by it)
function Run.holeParams(seed, i, mode, theme)
    local p = Params.defaults()
    p.archetype = "rooms"
    p.seed = seed * 100 + i
    p.stage = i -- (which level of the run: some rooms only come late, levelgen/rooms.lua minStage)
    p.roomCount = math.min(8, 1 + i)
    p.roomGates = (i >= 7 and 3) or (i >= 5 and 2) or (i >= 3 and 1) or 0
    p.width = 260 + math.min(140, i * 20)
    p.height = 140
    p.openness = 0.85
    p.bonusChests = (i >= 2 and (seed + i) % 2 == 0) and 1 or 0
    -- upgrades hide off the way (levelgen/hidden.lua): one a level from the
    -- second, now and then two later
    p.hiddenChests = (i >= 6 and (seed + i) % 2 == 0 and 2) or (i >= 2 and 1) or 0
    p.barrels = 2 + math.floor(math.min(i, 8) / 2)
    p.decor = 0.8                -- stalactites, rocks, sand piles, ledges
    p.barrelKinds = "mixed"
    p.chestContent = "gate ball"
    -- the first hole is short, so make it count: its middle room has
    -- something to play with (pond, bunker, boulder, a wall to blow up)
    p.featureFirst = i == 1
    -- coins hanging around the hole (src/coins.lua)
    p.coins = 2 + math.min(i, 8)
    -- portals: two in a level (one at the end, one up in a room on the way);
    -- in the big late levels now and then three; now and then just one, with
    -- two ways to it (a fork)
    -- a trader now and then from the third level (src/creatures.lua)
    p.trader = i >= 3 and 0.25 or 0
    local roll = love.math.newRandomGenerator(seed * 7717 + i * 31 + 5):random()
    p.portals = 2
    if i >= 8 and roll < 0.15 then
        p.portals = 3
    elseif i >= 4 and roll > 0.9 then
        p.portals, p.forceFork = 1, true
    end
    if mode == "story" then
        p.featureFirst = false
        p.theme = theme or require("levelgen.themes").pick(seed, i, #LESSONS + 1, Run.HOLES_PER_BIOME)
        p = storyParams(p, seed, i)
        if not LESSONS[i] then require("levelgen.themes").shape(p) end -- (the biome's own shape)
        return p
    end
    p.theme = theme or require("levelgen.themes").pick(seed, i, 2, Run.HOLES_PER_BIOME)
    p.modifiers = 0.4
    p.bigRoom = i >= 3 and 0.5 or 0 -- (a great hall in every other level: room to fly)
    Run.pickLayout(p, seed, i)
    Run.applyFlavour(p, seed, i)
    if i >= 2 then Run.applySurprise(p, seed, i) end
    require("levelgen.themes").shape(p) -- (the biome's own shape)
    return p
end

-- Par estimate for a room course - a developer's number only (the level
-- generator's lab, levelgen/lab.lua: Run.preview); the game has no par.
-- about one shot per room, plus tee/green, plus one per gate
function Run.estimatePar(result)
    local rooms, gates, climb = 0, 0, 0
    for _, r in ipairs(result.rooms or {}) do
        if r.name == "climb shaft" then
            -- (climbing: about a shot a shelf, one every 11 rows)
            climb = climb + math.ceil((r.h or 0) / 11)
        elseif r.name ~= "shaft" and r.name ~= "start" and r.name ~= "green" then rooms = rooms + 1 end
        if r.gate then gates = gates + 1 end
    end
    return 2 + math.floor(rooms * 0.8 + 0.5) + gates + climb
end

-- Level data (game format) for the current hole
function Run:buildHole()
    -- the materials lab: one hand-built level, a ball for every reaction
    if self.mode == "lab" then return require("levelgen.showcase").build() end
    local p = Run.holeParams(self.seed, self.hole, self.mode, self:themeFor(self.hole))
    p.avoidRooms = self.lastRooms -- (the last hole's rooms come up less)
    p.theme = self:themeFor(self.hole) -- (the biome chosen for this stretch)
    local r = Generator.generate(p)
    self.lastRooms = {}
    for _, room in ipairs(r.rooms or {}) do self.lastRooms[room.name] = true end
    -- the game balls the slots stand in for (gates, chests)
    local names = Loadout.names(self.slots)
    local balls = {}
    for _, b in ipairs(Loadout.NAMES) do balls[b] = names[b] == true end
    r.balls = balls
    local slots = {}
    for i, spec in ipairs(self.slots) do slots[i] = Loadout.toString(spec) end
    return Export.toTable(r.grid, r, {
        name = string.format("%s %d - level %d", self.mode == "story" and "Run" or "Dev run", self.seed, self.hole),
        session = true, mutations = {}, slots = slots, theme = r.theme, surprise = p.surprise, flavour = p.flavour,
        temperature = require("levelgen.themes").temperature(r.theme),
        depth = Run.depth(self.hole, self.holes), scene = Run.view(self.hole, self.holes), -- (what shows behind: src/backdrop.lua)
        lush = p.lush, -- (thick grass, flowers, bushes: src/foliage.lua)
        dropIn = p.dropIn, -- (the ball's first fall: src/game_init.lua)
    })
end

-- What hole i of a run looks like (for the lab's progression strip)
function Run.preview(seed, i, mode)
    local r = Generator.generate(Run.holeParams(seed, i, mode))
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
function Run.simulateTo(seed, n, holes, mode)
    local run = Run.new(seed, { holes = holes, mode = mode })
    local Scoring = require("src.scoring")
    while run.hole < n do
        run:holeWon(3, Scoring.result(3))
        if run.state ~= "reward" then break end
        -- buy what it can pay for: the first place that adds something
        for i = #run.offers, 1, -1 do
            if run:choose(i) then
                local opts = run:placeOptions()
                local pick = #opts
                for k, o in ipairs(opts) do
                    if o.kind == "add" or o.kind == "new" then pick = k; break end
                end
                run:place(pick)
            end
        end
        run:continue()
    end
    return run
end

-- Skip the current hole (lab: see the progression quickly): counts as par
function Run:skip()
    if self.state ~= "playing" then return false end
    self:holeWon(3, require("src.scoring").result(3))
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
        elseif a == "--story" then opts.mode = "story"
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

-- Finished the level: its coins; then offers (or the end)
function Run:holeWon(shots, score)
    if self.mode == "lab" then self:startHole(); return end -- (the lab just starts again)
    local coins = score and score.coins or 10
    if self.surprise == "golden" then coins = coins * 2 end
    self.coins = self.coins + coins
    self.last = { shots = shots, term = score and score.term, coins = coins,
                  found = self.goldThisHole or 0 }
    -- the run's scorecard
    self.card = self.card or {}
    self.card[#self.card + 1] = { hole = self.hole, theme = self.data and self.data.theme, shots = shots,
                                  coins = coins + (self.goldThisHole or 0) }
    -- the deepest level reached (the map's "best run")
    pcall(function()
        local Progress = require("src.progress")
        if self.hole > (tonumber(Progress.setting("bestLevel", 0)) or 0) then Progress.setSetting("bestLevel", self.hole) end
    end)
    if self.hole >= self.holes then
        self.state = "complete"
        require("src.events").emit("run_complete")
    else
        self.state = "reward"
        self.rerolls = 0 -- (a new shop: rerolls from the base price again)
        self:offerBiomes()
        self.offers = self:makeOffers()
    end
end

-- What offer o costs now
-- How many balls you can have
function Run:ballSlots() return self.maxBalls or Loadout.SLOTS end

function Run:priceOf(o)
    -- (by how deep the run is - nothing you own changes it)
    return Run.price(o.kind, self.hole, o.cap)
end

-- Biomes: holes go in stretches (Run.HOLES_PER_BIOME) from `themeFrom` on;
-- before that the lessons / the first holes (the sunken course)
function Run:themeFrom() return self.mode == "story" and #LESSONS + 1 or 2 end
function Run:actOf(i)
    local from = self:themeFrom()
    if i < from then return -1 end
    return math.floor((i - from) / Run.HOLES_PER_BIOME)
end

-- The theme of hole i: the biome chosen for its stretch, else the run's own
function Run:themeFor(i)
    if self.biome then return self.biome end
    local act = self:actOf(i)
    if self.biomes and self.biomes[act] then return self.biomes[act] end
    return Run.holeParams(self.seed, i, self.mode).theme
end

-- Before a new stretch: a choice of two biomes for it (the run's own and
-- another one, never the one just played); the first one until chosen
function Run:offerBiomes()
    self.biomeChoice = nil
    if self.biome then return end -- (one biome only)
    local nextHole = self.hole + 1
    local act = self:actOf(nextHole)
    -- (the first biome too: when the first levels end, the way down forks
    -- - no biome just appears)
    if nextHole > self.holes or act < 0 or act == self:actOf(self.hole) then return end
    local Themes = require("levelgen.themes")
    local current = self:themeFor(self.hole)
    local a = Run.holeParams(self.seed, nextHole, self.mode).theme
    if a == current then a = nil end
    local pool = {}
    for _, t in ipairs(Themes.LIST) do if t ~= current and t ~= a then pool[#pool + 1] = t end end
    local rng = love.math.newRandomGenerator(self.seed * 71 + nextHole)
    if not a then a = table.remove(pool, rng:random(1, #pool)) end
    local b = pool[rng:random(1, #pool)]
    self.biomeChoice = { act = act, options = { a, b }, chosen = 1 }
    self.biomes = self.biomes or {}
    self.biomes[act] = a
end

-- Pick biome k (1 / 2) of the choice. The cards stay (choosing is not a
-- reroll); only their "good for" marks follow the choice.
function Run:chooseBiome(k)
    local c = self.biomeChoice
    if not (c and c.options[k]) or self.state == "playing" then return false end
    c.chosen = k
    self.biomes[c.act] = c.options[k]
    local favours = Run.SHOP_FAVOURS[c.options[k]] or {}
    local matFav = Run.MATERIAL_FAVOURS[c.options[k]] or {}
    for _, o in ipairs(self.offers or {}) do
        local fav = (o.kind == "body" and matFav[o.id]) or favours[o.id]
        o.goodFor = fav and c.options[k] or nil
    end
    return true
end

-- What helps in a biome: the stand offers it more often (marked "good for ...")
-- Materials a biome brings to the cards more often (x3)
Run.MATERIAL_FAVOURS = {
    volcanic = { pumice = true, heavy = true, coal = true }, ice = { ice_block = true, salt = true }, glass = { glass = true },
    bog = { wood = true, sponge = true, clay = true }, desert = { glass = true }, classic = { sponge = true },
    salt = { salt = true },
}

Run.SHOP_FAVOURS = {
    glass = { heavy = true, bullet = true, fiery = true, grip = true, heavy_hit = true, hop = true },
    ice = { fiery = true, grip = true, heavy = true, heavy_hit = true, wind = true },
    volcanic = { ice = true, water = true, floaty = true, jump = true, gravity = true, recall = true },
    desert = { digger = true, bouncy = true, floaty = true, explosive = true, wind = true, lucky = true },
    classic = { magnet = true, seeker = true, jump = true, split = true, lucky = true },
    bog = { floaty = true, jump = true, fiery = true, explosive = true, wind = true, powder_trail = true },
    salt = { water = true, spray = true, digger = true, explosive = true, heavy_hit = true, recall = true },
}

-- Upgrade slots of a ball in the offers: bigger later in the run (3, 4)
function Run:bodyCap()
    if require("src.balls.wand").on() then return nil end -- (the wand variant: its material's)
    local p = math.min(1, self.hole / math.max(1, self.pace or self.holes))
    local roll = self.rng:random()
    if roll < p * 0.25 then return 4 end
    if roll < p * 0.6 then return 3 end
    return nil -- (Loadout.START_CAP)
end

-- The theme of the next hole (what the stand prepares for)
function Run:nextTheme()
    if self.hole >= self.holes then return nil end
    return self:themeFor(self.hole + 1)
end

-- The stand's 3 cards: bodies no slot has, properties; things that help in
-- the next hole's biome come up four times as often
function Run:makeOffers()
    local theme = self:nextTheme()
    local favours = Run.SHOP_FAVOURS[theme or ""] or {}
    local haveBody = {}
    for _, spec in pairs(self.slots) do haveBody[spec.body] = true end
    local pool, total = {}, 0
    -- (not the cards of the last shop again: runs differ more)
    local last = self.lastOffered or {}
    local function add(kind, id)
        if last[id] then return end
        local w = (favours[id] and 4 or 1) * Props.tier(id).weight -- (rare, legendary: seldom)
        pool[#pool + 1] = { kind = kind, id = id, w = w }
        total = total + w
    end
    -- new balls: their material's rarity (glass, ice rarer), the biome's
    -- materials three times as often
    local matFav = Run.MATERIAL_FAVOURS[theme or ""] or {}
    local Unlocks = require("src.unlocks")
    for _, b in ipairs(Loadout.BODIES) do
        if not haveBody[b] and Unlocks.isUnlocked(b) -- (materials unlocked between runs)
           and not require("src.balls.materials").forBody(b).lab then -- (lab-only bodies: never on a card)
            local w = (require("src.balls.materials").forBody(b).rarity or 1) * ((matFav[b] or favours[b]) and 3 or 1)
            pool[#pool + 1] = { kind = "body", id = b, w = w }
            total = total + w
        end
    end
    for _, p in ipairs(Props.LIST) do
        -- (not one every ball has and can't take more of: a non-stacking
        -- upgrade is never offered again for the ball that has it)
        local takes = false
        for _, spec in pairs(self.slots) do
            local n = Loadout.count(spec, p.id)
            if n == 0 or (p.stacks and n < Props.MAX_STACK) then takes = true end
        end
        if takes then add("prop", p.id) end
    end
    -- "+1 SLOT" while a ball has room to grow
    local grow = false
    for _, spec in pairs(self.slots) do if Loadout.cap(spec) < Loadout.MAX_PROPS then grow = true end end
    if grow then
        pool[#pool + 1] = { kind = "slot", id = "slot", w = Run.SLOT_WEIGHT }
        total = total + Run.SLOT_WEIGHT
    end
    local offers = {}
    while #offers < 3 and #pool > 0 do
        local roll = self.rng:random() * total
        local k = #pool
        for i, o in ipairs(pool) do
            roll = roll - o.w
            if roll <= 0 then k = i; break end
        end
        local o = table.remove(pool, k)
        total = total - o.w
        local fav = (o.kind == "body" and matFav[o.id]) or favours[o.id]
        offers[#offers + 1] = { kind = o.kind, id = o.id, goodFor = fav and theme or nil,
                                cap = o.kind == "body" and self:bodyCap() or nil }
    end
    -- now and then, deep enough: room for a third ball (in place of the last card)
    if self:ballSlots() < Run.MAX_BALLS and self.hole >= Run.BALLSLOT_FROM and self.rng:random() < Run.BALLSLOT_CHANCE then
        offers[math.min(3, #offers + 1)] = { kind = "ballslot", id = "ballslot" }
    end
    self.lastOffered = {}
    for _, o in ipairs(offers) do if o.kind == "prop" then self.lastOffered[o.id] = true end end
    return offers
end

-- What the next reroll costs: 4, 12, 36... in one shop (the next shop:
-- from 4 again)
function Run:rerollCost()
    return Run.REROLL_COST * Run.REROLL_GROWTH ^ (self.rerolls or 0)
end

function Run:reroll()
    local cost = self:rerollCost()
    if self.state ~= "reward" or self.coins < cost then return false end
    self.coins = self.coins - cost
    self.rerolls = (self.rerolls or 0) + 1
    self.offers = self:makeOffers()
    return true
end

local function nextHole(self)
    self.hole = self.hole + 1
    self.bought = nil
    self.offers, self.pending = nil, nil
    self.state = "playing"
end

-- A treasure chest opened in a level (src/chest.lua, content "upgrade"): 3
-- upgrades the ball in play hasn't got; the one picked goes on it for the
-- rest of the run (a full ball gets a slot more for it). Returns true if the
-- choice is shown.
Run.TREASURE_CARDS = 3
function Run:openTreasure()
    if self.state ~= "playing" then return false end
    local Game = require("src.game")
    local slot = Game.session and type(Game.session.slot) == "number" and Game.session.slot or 1
    local spec = self.slots[slot]
    if not spec then return false end
    local pool = {}
    for _, p in ipairs(Props.LIST) do
        if not Loadout.hasProp(spec, p.id) then pool[#pool + 1] = p.id end
    end
    if #pool == 0 or #spec.props >= Loadout.MAX_PROPS then return false end
    local offers = {}
    while #offers < Run.TREASURE_CARDS and #pool > 0 do
        offers[#offers + 1] = { kind = "prop", id = table.remove(pool, self.rng:random(1, #pool)) }
    end
    self.treasure = { slot = slot, offers = offers }
    self.state = "treasure"
    return true
end

-- A chest that holds an upgrade for this level only (a full ball's chest,
-- a gate's chest): shown first - TAKE it (the card) or LEAVE it. ids: the
-- upgrades it holds (all of them go on together)
function Run:offerLevelUpgrade(ids)
    if self.state ~= "playing" or not ids or #ids == 0 then return false end
    local offers = {}
    for _, id in ipairs(ids) do offers[#offers + 1] = { kind = "prop", id = id } end
    self.treasure = { level = true, ids = ids, offers = offers }
    self.state = "treasure"
    return true
end

-- Take treasure card i (on the ball in play, for the rest of the run; a
-- level's chest: its upgrades for this level)
function Run:takeTreasure(i)
    local t = self.treasure
    if self.state ~= "treasure" or not (t and t.offers[i]) then return false end
    if t.level then
        self.treasure, self.state = nil, "playing"
        for _, id in ipairs(t.ids) do require("src.chest").levelUpgrade(id) end
        return true
    end
    local Game = require("src.game")
    local spec = Loadout.copy(self.slots[t.slot])
    if #spec.props >= Loadout.cap(spec) then spec.cap = math.min(Loadout.MAX_PROPS, Loadout.cap(spec) + 1) end
    spec = Loadout.withProp(spec, t.offers[i].id)
    self.slots[t.slot] = spec
    if Game.session and Game.session.slots then
        Game.session.slots[t.slot] = Loadout.copy(spec)
        if Game.session.slot == t.slot then Loadout.selectSlot(Game, t.slot, true) end
    end
    self.treasure, self.state = nil, "playing"
    require("src.discoveries").toast("TREASURE: " .. Loadout.name(spec) .. " for the rest of the run")
    return true
end

-- The trickster trader (a mole in the level, Events "trader_met"):
-- your ball for its mystery ball - a random material with two or more
-- random upgrades (sometimes three, now and then four), unseen till taken
function Run:mysteryBall()
    local rng = self.rng
    local Materials = require("src.balls.materials")
    local Unlocks = require("src.unlocks")
    local bodies = {}
    for _, b in ipairs(Loadout.BODIES) do
        if Unlocks.isUnlocked(b) and not Materials.forBody(b).lab then bodies[#bodies + 1] = b end
    end
    local spec = { body = bodies[rng:random(1, #bodies)] or "standard", props = {} }
    local n = 2
    if rng:random() < 0.35 then n = n + 1 end
    if rng:random() < 0.12 then n = n + 1 end
    n = math.min(n, Loadout.MAX_PROPS)
    spec.cap = math.max(Loadout.START_CAP, n)
    for _ = 1, 40 do
        if #spec.props >= n then break end
        local p = Props.LIST[rng:random(1, #Props.LIST)]
        local have = Loadout.count(spec, p.id)
        if have == 0 or (p.stacks and have < Props.MAX_STACK) then spec = Loadout.withProp(spec, p.id) end
    end
    spec.cap = math.max(Loadout.START_CAP, #spec.props)
    return spec
end

function Run:offerTrade(trader)
    if self.state ~= "playing" then return false end
    self.trade = { spec = self:mysteryBall(), trader = trader }
    self.state = "trade"
    return true
end

-- Swap ball `slot` for the mystery ball
function Run:takeTrade(slot)
    local t = self.trade
    if self.state ~= "trade" or not t or not self.slots[slot] then return false end
    local Game = require("src.game")
    self.slots[slot] = Loadout.copy(t.spec)
    require("src.unlocks").markSeen(t.spec.body)
    if Game.session and Game.session.slots then
        Game.session.slots[slot] = Loadout.copy(t.spec)
        if Game.session.lost then Game.session.lost[slot] = nil end
        if Game.session.slot == slot then Loadout.selectSlot(Game, slot, true) end
    end
    if t.trader then t.trader.leaving = true end -- (it trots off)
    self.trade, self.state = nil, "playing"
    require("src.discoveries").toast("SWAPPED: " .. Loadout.name(t.spec))
    return true
end

function Run:leaveTrade()
    if self.state ~= "trade" then return false end
    if self.trade and self.trade.trader then self.trade.trader.leaving = true end
    self.trade, self.state = nil, "playing"
    return true
end

require("src.events").on("trader_met", function(info)
    local run = require("src.game").run
    if run and run.offerTrade then run:offerTrade(info and info.trader) end
end)

-- Leave a treasure chest without taking anything (back to playing)
function Run:leaveTreasure()
    if self.state ~= "treasure" then return false end
    self.treasure, self.state = nil, "playing"
    return true
end

-- Leave the stand: on to the next hole (the caller starts it)
function Run:continue()
    if self.state ~= "reward" then return false end
    nextHole(self)
    return true
end

-- Pick offer i (if you can pay for it): off to the "place" screen (where
-- does it go?); paid when it is placed
function Run:choose(i)
    if self.state ~= "reward" then return false end
    local o = self.offers and self.offers[i]
    if not o or self.coins < self:priceOf(o) then return false end
    self.pending, self.pendingIndex, self.pendingPrice = o, i, self:priceOf(o)
    self.state = "place"
    return true
end

-- Where the pending body / property (or offer o) can go: list of
-- {kind = "add" | "new" | "replace" | "skip", slot, spec, label}
function Run:placeOptions(o)
    o = o or self.pending
    if not o then return {} end
    local list = {}
    local n = self:ballSlots()
    if o.kind == "ballslot" then -- room for one more ball: a plain one comes in it
        local new = { body = "standard", props = {} }
        list[#list + 1] = { kind = "new", slot = n + 1, spec = new, grow = true, short = "NEW BALL",
                            icons = { { spec = new } }, label = string.format("BALL %d:  %s", n + 1, Loadout.name(new)) }
        list[#list + 1] = { kind = "skip", label = "LEAVE IT", short = "LEAVE" }
        return list
    end
    if o.kind == "slot" then -- one more upgrade slot on a ball
        for i = 1, n do
            local spec = self.slots[i]
            if spec and Loadout.cap(spec) < Loadout.MAX_PROPS then
                local s = Loadout.copy(spec)
                s.cap = Loadout.cap(spec) + 1
                list[#list + 1] = { kind = "add", slot = i, spec = s, short = "+1 SLOT",
                                    icons = { { spec = spec }, "->", { spec = s } },
                                    label = string.format("+1 SLOT ON BALL %d:  %d -> %d upgrades", i, Loadout.cap(spec), s.cap) }
            end
        end
        list[#list + 1] = { kind = "skip", label = "LEAVE IT", short = "LEAVE" }
        return list
    end
    -- an upgrade goes ON a ball - onto a free place, or in place of one of
    -- its upgrades (a full ball: its last, or its first); never a ball of
    -- its own (a ball is a material: only a material card makes one)
    if o.kind == "prop" then
        local def = Props.byId[o.id]
        for i = 1, n do
            local spec = self.slots[i]
            local n = spec and Loadout.count(spec, o.id) or 0
            local name = string.upper(def.name)
            if spec and Loadout.canAddProp(spec, o.id) then
                -- (one it has: another copy - stronger)
                local s = Loadout.withProp(spec, o.id)
                list[#list + 1] = { kind = "add", slot = i, spec = s,
                                    short = n > 0 and ("x" .. (n + 1)) or "ADD",
                                    icons = { { spec = spec }, "->", { spec = s } },
                                    label = n > 0 and string.format("BALL %d: %s x%d", i, name, n + 1)
                                        or string.format("ADD TO BALL %d:  %s  ->  %s", i, Loadout.name(spec), Loadout.name(s)) }
            elseif spec and #spec.props > 0 and (n == 0 or (def.stacks and n < Props.MAX_STACK)) then
                -- a full ball: in place of one of its other upgrades (its last, or its first)
                local others = {}
                for k, p in ipairs(spec.props) do if p ~= o.id then others[#others + 1] = k end end
                local picks = #others > 1 and { others[#others], others[1] } or others
                for _, k in ipairs(picks) do
                    local s = Loadout.copy(spec)
                    local old = table.remove(s.props, k)
                    s = Loadout.withProp(s, o.id)
                    s.cap = spec.cap
                    local oldName = string.upper(Props.byId[old].name)
                    list[#list + 1] = { kind = "swap", slot = i, spec = s,
                                        short = (n > 0 and ("x" .. (n + 1) .. " FOR ") or "SWAP ") .. oldName,
                                        icons = { { spec = spec }, "->", { spec = s } },
                                        label = string.format("BALL %d: %s%s INSTEAD OF %s", i, name, n > 0 and (" x" .. (n + 1)) or "", oldName) }
                end
            end
        end
        list[#list + 1] = { kind = "skip", label = "LEAVE IT", short = "LEAVE" }
        return list
    end
    local new = { body = o.id, props = {}, cap = o.cap }
    local free
    for i = 1, n do if not self.slots[i] then free = free or i end end
    if free then
        list[#list + 1] = { kind = "new", slot = free, spec = new, short = "NEW BALL",
                            icons = { { spec = new } },
                            label = string.format("NEW BALL %d:  %s", free, Loadout.name(new)) }
    else
        for i = 1, n do
            list[#list + 1] = { kind = "replace", slot = i, spec = new, short = "THROW AWAY",
                                icons = { { spec = self.slots[i], dim = true }, "->", { spec = new } },
                                label = string.format("THROW AWAY BALL %d (%s) FOR %s", i, Loadout.name(self.slots[i]), Loadout.name(new)) }
        end
    end
    list[#list + 1] = { kind = "skip", label = "LEAVE IT", short = "LEAVE" }
    return list
end

function Run:place(i)
    if self.state ~= "place" then return false end
    local opt = self:placeOptions()[i]
    if not opt then return false end
    if opt.spec then
        if opt.grow then self.maxBalls = opt.slot end -- (room for one more ball)
        self.slots[opt.slot] = opt.spec
        require("src.unlocks").markSeen(opt.spec.body) -- (a ball had: no longer NEW on a card)
        self.coins = self.coins - self.pendingPrice
        table.remove(self.offers, self.pendingIndex)
        self.bought = true
    end
    self.pending, self.pendingIndex, self.pendingPrice, self.state = nil, nil, nil, "reward"
    return true
end

-- Back: from the place screen or fusion to the stand
function Run:back()
    if self.state == "build" then self.state = "playing"; return true end -- (the lab's builder)
    if self.state == "map" then self.state = "reward"; return true end
    if self.state == "trade" then return self:leaveTrade() end -- (the trader: leave it)
    if self.state == "treasure" then return self:leaveTreasure() end -- (a chest: leave it) -- (the way down: back to the shop)
    if self.state == "place" or self.state == "fuse" then
        self.state, self.pending = "reward", nil
        return true
    end
    return false
end

-- An upgrade moved from one ball to another in the shop (free): the copy in
-- slot s of ball a goes onto ball b - only into a free slot, never past what
-- b can take (a material's own upgrades, src/balls/wand.lua's free, aren't
-- in props: they stay). Returns ok, reason
function Run:canMoveProp(a, s, b)
    local from, to = self.slots[a], self.slots[b]
    if self.state ~= "reward" or a == b or not from or not to then return false end
    local id = from.props[s]
    if not id then return false end
    return Loadout.canAddProp(to, id)
end

function Run:moveProp(a, s, b)
    if not self:canMoveProp(a, s, b) then return false end
    local from = self.slots[a]
    local id = table.remove(from.props, s)
    self.slots[b].props = Loadout.withProp(self.slots[b], id).props
    return true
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
        list[k] = { spec = spec, keep = k, icons = icons, short = "KEEP", why = why,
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
        local cap = Loadout.cap({ body = o.id, cap = o.cap })
        local wand = require("src.balls.wand").line(o.id)
        -- (what it does, from its material's numbers: src/balls/materials.lua)
        return "BALL: " .. Loadout.bodyName(o.id),
            require("src.balls.materials").traitLine(o.id) .. string.format("\n%d upgrade slots", cap)
                .. (wand ~= "" and ("\n" .. wand) or ""),
            Loadout.BODY_COLORS[o.id] or { 1, 1, 1 }
    elseif o.kind == "slot" then
        return "+1 SLOT", "one more upgrade fits on a ball (up to " .. Loadout.MAX_PROPS .. ")", { 0.9, 0.9, 1 }
    elseif o.kind == "ballslot" then
        return "3RD BALL", "room for one more ball", { 1, 0.85, 0.2 }
    elseif o.kind == "mystery" then
        return "", "", { 0.75, 0.5, 1 }
    elseif o.kind == "prop" then
        local p = Props.byId[o.id]
        return string.upper(p.name), p.text, p.color
    else
        return "+" .. o.n .. " SPARE STROKES", "more shots for the rest of the run", { 0.6, 1, 0.6 }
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

Run.SPONGE_LEVEL = 10 -- reaching it in a run unlocks the sponge (src/unlocks.lua)
function Run:startHole()
    local Game = require("src.game")
    if self.mode ~= "lab" and self.hole >= Run.SPONGE_LEVEL then require("src.events").emit("run_level_10") end
    local Menu = require("src.menu")
    local data = self.prebuilt or self:buildHole()
    self.prebuilt = nil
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
    -- the materials lab on a desktop: the material under the mouse is named
    if self.mode == "lab" and Game.level and not require("src.menu").isMobileDevice() then
        Game.level.hoverProbe = true
    end
    self.goldThisHole = 0
    love.window.setTitle("Square Golf - " .. data.name)
    if data.theme and data.theme ~= "classic" then
        local Themes = require("levelgen.themes")
        local blurb = Themes.BLURB[data.theme]
        local fl
        for _, f in ipairs(Run.FLAVOURS) do if f.id == data.flavour then fl = f.title end end
        require("src.discoveries").toast(string.format("LEVEL %d: %s%s%s", self.hole, Themes.TITLE[data.theme],
            fl and (" - " .. fl) or "",
            (blurb and self:actOf(self.hole) ~= self:actOf(self.hole - 1)) and (" - " .. blurb) or ""), "level")
    end
    self.surprise = data.surprise
    for _, s in ipairs(Run.SURPRISES) do
        if s.id == data.surprise then require("src.discoveries").toast(s.title) end
    end
    require("src.chaos").CAP = data.surprise == "powder" and 60 or 30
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
    if self.state ~= "playing" or not Game.ball or (self.ui and self.ui.outro) then return end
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

require("levelgen.run_ui")(Run) -- the screens: drawing, animations, input

-- The materials lab (menu "Materials", `love . --materials`): one long level
-- with every material and a ball for each reaction (levelgen/showcase.lua)
function Run.startLab()
    local Showcase = require("levelgen.showcase")
    -- (the balls built in it keep: levelgen/lab_build.lua)
    local slots = require("levelgen.lab_build").load()
    if not slots then
        slots = {}
        for _, s in ipairs(Showcase.SLOTS) do slots[#slots + 1] = Loadout.parse(s) end
    end
    Run.start(1, { mode = "lab", holes = 1, slots = slots, maxSlots = require("levelgen.lab_build").MAX_SLOTS })
    require("src.discoveries").toast("MATERIALS LAB")
end

-- The first level of a run, built but not started: the menu shows it behind
-- its buttons (src/menu.lua) and Run.start with the same seed and mode plays
-- that very level - the ball comes in where the menu was looking
function Run.prepare(seed, opts)
    local run = Run.new(seed, opts)
    run.prebuilt = run:buildHole()
    Run.pending = run
    return run.prebuilt
end

-- Start a run inside the game (main.lua `--run`). Wraps the love callbacks so
-- the run's screens are drawn on top and take the input while shown.
function Run.start(seed, opts)
    local first = current == nil
    -- (the menu built this one to show behind it: play it as it is)
    local pending = Run.pending
    Run.pending = nil
    if pending and pending.seed == seed and pending.mode == ((opts or {}).mode or "dev") then
        current = pending
    else
        current = Run.new(seed, opts)
    end
    current:startHole()
    print("run: seed " .. current.seed)
    if not first then return end
    local update, draw = love.update, love.draw
    local mousepressed, touchpressed, keypressed = love.mousepressed, love.touchpressed, love.keypressed
    local mousereleased, touchreleased = love.mousereleased, love.touchreleased
    local mousemoved, touchmoved = love.mousemoved, love.touchmoved
    function love.update(dt)
        -- (the lab's ball builder is open: the lab waits)
        -- (the lab's ball builder open, a chest's or the trader's offer open:
        -- the level waits)
        local waits = active() and (current.state == "build" or current.state == "treasure" or current.state == "trade")
        if update and not waits then update(dt) end
        local Perf = require("src.perf")
        local t = Perf.now()
        if active() then
            current:animate(dt)
            local Game = require("src.game")
            if Game.currentMode == Game.MODES.PLAY then
                if Game.run ~= current then current:levelReset() end -- (a level reset clears it)
                current:update()
            end
        end
        Perf.add("update.run", t)
    end
    function love.draw()
        if draw then draw() end
        local Perf = require("src.perf")
        local t = Perf.now()
        if active() then current:draw() end
        Perf.add("draw.runUI", t)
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
    function love.mousereleased(x, y, button, istouch, presses)
        if active() and button == 1 and not istouch and current:released(x, y) then return end
        if mousereleased then mousereleased(x, y, button, istouch, presses) end
    end
    function love.touchreleased(id, x, y, ...)
        if active() and current:released(x, y) then return end
        if touchreleased then touchreleased(id, x, y, ...) end
    end
    function love.mousemoved(x, y, ...)
        if active() then current:moved(x, y) end
        if mousemoved then mousemoved(x, y, ...) end
    end
    function love.touchmoved(id, x, y, ...)
        if active() then current:moved(x, y, true) end
        if touchmoved then touchmoved(id, x, y, ...) end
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
