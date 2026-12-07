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
--   density     against water = 1, lava = 3: lighter floats
--   bounce      restitution (the basic golf ball bounces most)
--   heatProof   lava doesn't burn it (it sinks in it, or floats)
--   flammable   catches fire when hot: seconds of fuel, then it is burnt up
--   magnetic    (pulled by magnets - later)
Materials.BY_BODY = {
    -- basic: the golf ball, the reference the others are told against
    -- (a real one is 1.13 and sinks)
    standard = { id = "basic",  name = "Basic",  density = 1.13, bounce = 0.4 },
    heavy    = { id = "metal",  name = "Metal",  density = 7.8,  bounce = 0.15, heatProof = true, magnetic = true },
    sticky   = { id = "resin",  name = "Resin",  density = 1.1,  bounce = 0.0,  flammable = 3 },
    bullet   = { id = "steel",  name = "Bullet", density = 7.8,  bounce = 0.0,  heatProof = true, magnetic = true },
    growing  = { id = "growing", name = "Growing", density = 1.15, bounce = 0.3 },
    wood     = { id = "wood",   name = "Wood",   density = 0.6,  bounce = 0.2,  flammable = 6 },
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
--   charge      an explosive charge: set off by a hard hit, or by heat
--               through a fuse (src/balls/status.lua)
Materials.COATINGS = {
    fiery      = { heatSource = 2, heatProof = true },
    lava_trail = { heatProof = true },
    ice        = { coldSource = true },
    water      = { bounce = "none", swims = true },
    bouncy     = { bounce = "more" },
    explosive  = { charge = true },
}

function Materials.of(ball)
    local body = ball and ball.bodyType
    local Balls = require("src.balls")
    for name, t in pairs(Balls.BODY_TYPES) do
        if t == body then return Materials.BY_BODY[name] end
    end
    return Materials.BY_BODY.standard
end

function Materials.forBody(bodyName) return Materials.BY_BODY[bodyName] or Materials.BY_BODY.standard end

-- Does any of the ball's coatings have this field?
function Materials.coating(ball, field)
    if not (ball and ball.props) then return nil end
    for id in pairs(ball.props) do
        local c = Materials.COATINGS[id]
        if c and c[field] then return c[field], id end
    end
    return nil
end

function Materials.heatProof(ball)
    return Materials.of(ball).heatProof == true or Materials.coating(ball, "heatProof") == true
end

-- The ball's bounce: its material's, changed by its coatings
function Materials.bounce(ball)
    local b = Materials.of(ball).bounce
    if Materials.coating(ball, "bounce") == "none" then return 0 end
    if ball.props and ball.props.bouncy then b = b + (1 - b) * 0.75 end
    return b
end

-- Give the ball's fixtures its bounce (after the body and its coatings made them)
function Materials.apply(ball)
    if not (ball and ball.body) then return end
    local b = Materials.bounce(ball)
    for _, f in ipairs(ball.body:getFixtures()) do
        if f:getUserData() == "ball" then f:setRestitution(b) end
    end
end

return Materials
