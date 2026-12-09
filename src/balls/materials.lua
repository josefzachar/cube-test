-- src/balls/materials.lua - What a ball is made of (docs/BALL_MATERIALS.md)
--
-- The world reacts to a ball's PROPERTIES, never to its name: a ball floats
-- because it is lighter than water, burns because it is flammable and hot.
-- No code may ask "is it the metal ball with the fiery coating?" - every
-- combination of material and coating follows from these numbers and the
-- rules in src/balls/status.lua, so it behaves as one expects (even when it
-- is of no use).
--
-- A material belongs to a body (src/loadout.lua: Loadout.BODIES). The
-- coatings (src/balls/props.lua) have their own entries below, in the same
-- words.

local Materials = {}

-- Liquids, in the same units (water = 1)
Materials.WATER_DENSITY = 1
Materials.LAVA_DENSITY = 3

--   name        shown in the game
--   density     against water = 1, lava = 3: lighter floats - and the ball's
--               mass in Box2D (MASS_SCALE: the basic ball as it always was)
--   bounce      restitution (the basic golf ball bounces most)
--   friction    its grip on the ground (resin sticks)
--   heatProof   lava doesn't burn it (it sinks in it, or floats)
--   flammable   catches fire when hot: seconds of fuel, then it is burnt up
--   magnetic    (pulled by magnets - later)
--   rarity      how often it is among the run's cards (1 = like an upgrade)
--   absorbs, soakedDensity  water cells it drinks, its density full (the sponge)
--   roll        rolling resistance: on the ground it slows by roll x gravity
--               (friction only acts on a ball that slides - a rough ball
--               rolled as far as the basic one); not in flight, nor in water
--   soft        dry, it breaks nothing: no craters, no glass, no ice (the
--               sponge - soaked half full it hits like any ball)
--   swells      its size full of water (the sponge: up to x1.4)
--   collects    sand and snow it touches stick to it (a deposit, src/balls/deposit.lua)
--   thaws       the snow and ice it touches turn to water (salt)
--   dissolves   size lost per s under water; what it loses settles as rock
--               salt round it - too small, it's gone (salt)
--   bakes       heat turns it into this material (Materials.FORMS) for the
--               level - a one-way change (clay -> ceramic)
--   smoulders   lit (fire, lava, a blast), it stays hot this many seconds -
--               an ember: it lights what it touches, never burns away;
--               water puts it out (coal)
--   bores, grows  what its body does (the bullet, the growing ball): for its card
--   lab         only in the materials lab, never among a run's cards (the
--               growing ball: the sponge will take its place; the bullet:
--               tried as the steel tip upgrade)
Materials.BY_BODY = {
    -- basic: the golf ball, the reference the others are told against
    -- (a real one is 1.13 and sinks)
    standard = { id = "basic",  name = "Basic",  density = 1.13, bounce = 0.4,  friction = 0.5, roll = 0 },
    heavy    = { id = "metal",  name = "Metal",  density = 7.8,  bounce = 0.15, friction = 0.5, roll = 0, heatProof = true, magnetic = true, rarity = 1 },
    sticky   = { id = "resin",  name = "Resin",  density = 1.1,  bounce = 0.0,  friction = 10, roll = 0.3,  flammable = 3, rarity = 1, collects = true },
    bullet   = { id = "steel",  name = "Bullet", density = 7.8,  bounce = 0.0,  friction = 0.8, roll = 0, heatProof = true, magnetic = true, rarity = 0.8, bores = true, lab = true },
    growing  = { id = "growing", name = "Growing", density = 1.13, bounce = 0.3, friction = 0.5, roll = 0, rarity = 0.8, grows = true, lab = true },
    wood     = { id = "wood",   name = "Wood",   density = 0.6,  bounce = 0.2,  friction = 0.6, roll = 0.08, flammable = 6, rarity = 1 },
    -- pumice: volcanic stone full of air - light (floats on water and on
    -- lava, digs no craters, breaks no ice, a blast blows it away), rough
    -- (hardly rolls), lava doesn't burn it. Nothing more: its drawbacks come
    -- from the numbers. (A row may have crumbles = speed: a hard hit knocks a
    -- bit off - the rule is in src/balls/status.lua, no material uses it now.)
    pumice   = { id = "pumice", name = "Pumice", density = 0.8,  bounce = 0.15, friction = 0.8, roll = 0.3, heatProof = true, rarity = 0.8 },
    -- ice: slides on everything; heat melts it (smaller, dripping water) -
    -- in lava it melts fast instead of burning
    ice_block = { id = "ice",   name = "Ice",    density = 0.9,  bounce = 0.15, friction = 0.02, roll = 0, melts = true, rarity = 0.5 },
    -- glass: bounces, heavy; a hard landing on rock shatters it - sand, snow,
    -- water, mud take it softly
    -- sponge: light and dry, it drinks the water it touches (absorbs: cells)
    -- and gets heavy - full, it sinks (soakedDensity); a hard hit squirts
    -- some out, heat boils it off
    sponge   = { id = "sponge", name = "Sponge", density = 0.4,  bounce = 0.05, friction = 0.9, roll = 0.5, absorbs = 25, soakedDensity = 1.4, soft = true, swells = 1.4, rarity = 1 },
    glass    = { id = "glass",  name = "Glass",  density = 2.5,  bounce = 0.35, friction = 0.2, roll = 0.02, brittle = 450, rarity = 0.5 },
    -- salt (the salt mine, the ice caves): heavy, rough; it melts the snow
    -- and ice it touches - and water dissolves it
    salt     = { id = "salt",   name = "Salt",   density = 2.2,  bounce = 0.1,  friction = 0.85, roll = 0.25, thaws = true, dissolves = 0.04, rarity = 0.7 },
    -- clay (the bog): soft - no bounce - and heavy-ish, sand and mud stick
    -- to it; fire bakes it into ceramic
    clay     = { id = "clay",   name = "Clay",   density = 1.8,  bounce = 0.0,  friction = 0.7, roll = 0.3, collects = true, bakes = "ceramic", rarity = 0.8 },
    -- coal (the fire caves): lit, it glows for a long time - a moving fuse
    -- for gas, powder, beams; lava doesn't burn it, it floats there and lights
    coal     = { id = "coal",   name = "Coal",   density = 1.3,  bounce = 0.2,  friction = 0.6, roll = 0.08, heatProof = true, smoulders = 20, rarity = 0.8 },
}

-- What a material turns into (bakes): not a ball of its own, never on a card
Materials.FORMS = {
    -- ceramic: fired clay - bounces, lava doesn't burn it, but a hard
    -- landing on rock shatters it
    ceramic  = { id = "ceramic", name = "Ceramic", density = 1.8, bounce = 0.38, friction = 0.45, roll = 0.05, heatProof = true, brittle = 420 },
}

-- Coatings, in the same words. Only what they change in the ball itself;
-- what they do to the world is in src/balls/props.lua.
--   heatSource  keeps the ball this hot (fiery: red hot, 2) from its first
--               shot until it is reset (lost, a new level)
--   coldSource  keeps it cold (heat 0)
--   heatProof   lava doesn't burn it
--   bounce      "none" (the water coating: no bounce off the water) or
--               "more" (bouncy)
--   swims       it swims up out of water itself (the water coating)
--   friction    its grip instead of the material's (ice: slides)
--   charge      an explosive charge: set off by a hard hit, or by heat
--               through a fuse (src/balls/status.lua)
Materials.COATINGS = {
    fiery      = { heatSource = 2, heatProof = true },
    lava_trail = { heatProof = true },
    ice        = { coldSource = true, friction = 0.04 },
    water      = { bounce = "none", swims = true },
    bouncy     = { bounce = "more" },
    explosive  = { charge = true },
}

function Materials.of(ball)
    local body = ball and ball.bodyType
    local Balls = require("src.balls")
    for name, t in pairs(Balls.BODY_TYPES) do
        if t == body then
            local m = Materials.BY_BODY[name]
            -- (baked: the material it turned into)
            if ball.baked and m.bakes then return Materials.FORMS[m.bakes] end
            return m
        end
    end
    return Materials.BY_BODY.standard
end

function Materials.forBody(bodyName) return Materials.BY_BODY[bodyName] or Materials.BY_BODY.standard end

-- Does any of the ball's coatings have this field? (In the upgrade list's
-- order - never the order they came in, nor Lua's order of a table.)
function Materials.coating(ball, field)
    if not (ball and ball.props) then return nil end
    for _, p in ipairs(require("src.balls.props").LIST) do
        local c = ball.props[p.id] and Materials.COATINGS[p.id]
        if c and c[field] then return c[field], p.id end
    end
    return nil
end

-- Does any coating have field == value?
local function anyCoating(ball, field, value)
    if not (ball and ball.props) then return false end
    for id in pairs(ball.props) do
        local c = Materials.COATINGS[id]
        if c and c[field] == value then return true end
    end
    return false
end

function Materials.heatProof(ball)
    return Materials.of(ball).heatProof == true or Materials.coating(ball, "heatProof") == true
end

-- The ball's bounce: its material's, changed by its coatings
function Materials.bounce(ball)
    local b = Materials.of(ball).bounce
    if anyCoating(ball, "bounce", "none") then return 0 end -- (no bounce wins over more)
    if ball.props and ball.props.bouncy then
        -- (each copy more takes the rest of the way three quarters again)
        b = b + (1 - b) * (1 - 0.25 ^ require("src.balls.props").count(ball, "bouncy"))
    end
    return b
end

-- What a material does, in a few words, read from its row (never written
-- per material): its card in the run - the player must not be surprised.
-- Returns a list of { word, risky }.
function Materials.traits(body)
    local m = Materials.forBody(body)
    local basic = Materials.BY_BODY.standard
    local t = {}
    local function add(w, risky) t[#t + 1] = { w, risky or false } end
    if m.density < Materials.WATER_DENSITY then add("floats") else add("sinks") end
    if m.density >= 2 then add("heavy") elseif m.density < basic.density * 0.8 then add("light") end
    if m.heatProof then add(m.density < Materials.LAVA_DENSITY and "floats on lava" or "lava-proof") end
    if m.flammable then add("burns", true) end
    if m.melts then add("melts", true) end
    if m.brittle then add("shatters on rock", true) end
    if m.crumbles then add("crumbles", true) end
    if m.friction <= 0.1 then add("slides") elseif m.friction >= 5 then add("sticks") elseif (m.roll or 0) >= 0.2 then add("rough") end
    if m.bounce <= 0.02 and m.friction < 5 then add("no bounce") end
    if m.absorbs then add("drinks water") end
    if m.soft then add("soft when dry") end
    if m.swells then add("swells with water") end
    if m.collects then add("picks up sand") end
    if m.thaws then add("melts snow & ice") end
    if m.dissolves then add("dissolves in water", true) end
    if m.bakes then add("fire bakes it hard") end
    if m.smoulders then add("lit, it glows & lights things") end
    if m.bores then add("bores") end
    if m.grows then add("grows") end
    return t
end

-- A body's numbers as name / value rows (src/balls/stats.lua)
function Materials.stats(body) return require("src.balls.stats").body(body) end

function Materials.traitLine(body)
    local words = {}
    for _, w in ipairs(Materials.traits(body)) do words[#words + 1] = w[1] end
    return table.concat(words, " · ")
end

-- Box2D density per unit of material density: the basic ball (1.13) keeps
-- the density 2 it always had
Materials.MASS_SCALE = 2 / 1.13

-- How heavy the ball is against the basic ball (its material: coatings
-- don't change it). What weight does - digging in, breaking glass,
-- carrying through sand - is read from this, never from the ball's name.
-- Its density now: a sponge's grows with the water it holds
function Materials.density(ball)
    local m = Materials.of(ball)
    if m.absorbs and ball and ball.soaked then
        return m.density + (m.soakedDensity - m.density) * math.min(1, ball.soaked / m.absorbs)
    end
    return m.density
end

-- Soft (the dry sponge): it breaks nothing - soaked half full it hits as
-- any ball does
function Materials.soft(ball)
    local m = Materials.of(ball)
    if not m.soft then return false end
    return not (m.absorbs and (ball.soaked or 0) >= m.absorbs * 0.5)
end

function Materials.weight(ball)
    return Materials.density(ball) / Materials.BY_BODY.standard.density
        * (1 + require("src.balls.deposit").extra(ball, "mass")) -- (a deposit weighs too)
        * require("src.balls.props.tricks").weightFactor(ball) -- (heavy hit: metal for a moment)
end

function Materials.friction(ball)
    return Materials.coating(ball, "friction") or Materials.of(ball).friction or 0.5
end

-- Give the ball's fixtures its material: mass, grip and bounce, as its
-- coatings change them - the same whatever order they came in
function Materials.apply(ball)
    if not (ball and ball.body) then return end
    -- (a deposit - mud, sand: src/balls/deposit.lua - adds mass, takes bounce)
    local Deposit = require("src.balls.deposit")
    local b, fr = math.max(0, Materials.bounce(ball) + Deposit.extra(ball, "bounce")), Materials.friction(ball)
    local d = Materials.density(ball) * Materials.MASS_SCALE * (1 + Deposit.extra(ball, "mass"))
    for _, f in ipairs(ball.body:getFixtures()) do
        if f:getUserData() == "ball" then
            f:setRestitution(b)
            f:setFriction(fr)
            f:setDensity(d)
        end
    end
    ball.body:resetMassData()
end

return Materials
