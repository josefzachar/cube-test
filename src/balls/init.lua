-- balls/init.lua - Entry point for ball types
--
-- A ball is a body (how it moves) plus properties (what it does to the
-- world, src/balls/props.lua). The ball types the game lists (Balls.TYPES)
-- are presets of the two: the ice ball is a standard body with the "ice"
-- property, and so on (Balls.PRESETS). The ball keeps its preset type in
-- ball.ballType (the UI and level files use it) and its body in
-- ball.bodyType; ball.props is the set of its properties.

local BaseBall     = require("src.balls.ball_base")
local StandardBall = require("src.balls.standard_ball")
local HeavyBall    = require("src.balls.heavy_ball")
local StickyBall   = require("src.balls.sticky_ball")
local BulletBall   = require("src.balls.bullet_ball")
local GrowingBall  = require("src.balls.growing_ball")
local WoodBall     = require("src.balls.wood_ball")
local MaterialBall = require("src.balls.material_ball")
local Props        = require("src.balls.props")
local Mutations    = require("src.mutations")

local TYPES = BaseBall.TYPES

-- Bodies by type
local BODIES = {
    [TYPES.STANDARD] = StandardBall,
    [TYPES.HEAVY] = HeavyBall,
    [TYPES.STICKY] = StickyBall,
    [TYPES.BULLET] = BulletBall,
    [TYPES.GROWING_BALL] = GrowingBall,
    [TYPES.WOOD] = WoodBall,
    [TYPES.PUMICE] = MaterialBall.Pumice,
    [TYPES.ICE_BLOCK] = MaterialBall.Ice,
    [TYPES.GLASS] = MaterialBall.Glass,
    [TYPES.SPONGE] = MaterialBall.Sponge,
    [TYPES.SALT] = MaterialBall.Salt,
    [TYPES.CLAY] = MaterialBall.Clay,
    [TYPES.COAL] = MaterialBall.Coal,
}

-- Ball type -> body + properties
local PRESETS = {
    [TYPES.STANDARD]     = { body = TYPES.STANDARD },
    [TYPES.HEAVY]        = { body = TYPES.HEAVY },
    [TYPES.STICKY]       = { body = TYPES.STICKY },
    [TYPES.BULLET]       = { body = TYPES.BULLET },
    [TYPES.GROWING_BALL] = { body = TYPES.GROWING_BALL },
    [TYPES.WOOD]         = { body = TYPES.WOOD },
    [TYPES.PUMICE]       = { body = TYPES.PUMICE },
    [TYPES.ICE_BLOCK]    = { body = TYPES.ICE_BLOCK },
    [TYPES.GLASS]        = { body = TYPES.GLASS },
    [TYPES.SPONGE]       = { body = TYPES.SPONGE },
    [TYPES.SALT]         = { body = TYPES.SALT },
    [TYPES.CLAY]         = { body = TYPES.CLAY },
    [TYPES.COAL]         = { body = TYPES.COAL },
    [TYPES.ICE_BALL]     = { body = TYPES.STANDARD, props = { "ice" } },
    [TYPES.WATER_BALL]   = { body = TYPES.STANDARD, props = { "water" } },
    [TYPES.EXPLODING]    = { body = TYPES.STANDARD, props = { "explosive" } },
    [TYPES.SPRAYING]     = { body = TYPES.STANDARD, props = { "spray" } },
}

local Balls = {
    TYPES = TYPES,
    PRESETS = PRESETS,
    Props = Props,
    StandardBall = StandardBall,
    HeavyBall = HeavyBall,
    StickyBall = StickyBall,
    BulletBall = BulletBall,
    GrowingBall = GrowingBall,
    WoodBall = WoodBall,
    MaterialBall = MaterialBall,
}

-- A new ball of the given type (preset), with the active mutations
function Balls.createBall(world, x, y, ballType)
    local preset = PRESETS[ballType] or PRESETS[TYPES.STANDARD]
    local ball
    if preset.props and preset.body == TYPES.STANDARD then
        -- the former special balls were built on the plain base ball, whose
        -- drag differs a little from the standard ball's: keep them as they were
        ball = BaseBall.new(world, x, y, ballType)
        ball.draw, ball.getColor = StandardBall.draw, StandardBall.getColor -- (looks like the standard ball)
    else
        ball = BODIES[preset.body].new(world, x, y)
    end
    ball.bodyType = preset.body
    ball.ballType = PRESETS[ballType] and ballType or TYPES.STANDARD
    ball.props = {}
    for _, id in ipairs(preset.props or {}) do Props.apply(ball, id) end
    Mutations.applyToBall(ball)
    require("src.balls.materials").apply(ball) -- (its material's bounce)
    return ball
end

-- Replace a ball by one of another type at the same place and speed
function Balls.changeBallType(ball, world, newType)
    local x, y = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local angle = ball.body:getAngle()
    local av = ball.body:getAngularVelocity()
    local isLaunched = ball.isLaunched

    local newBall = Balls.createBall(world, x, y, newType)
    newBall.body:setPosition(x, y)
    newBall.body:setLinearVelocity(vx, vy)
    newBall.body:setAngle(angle)
    newBall.body:setAngularVelocity(av)
    newBall.isLaunched = isLaunched

    -- Water/sand state is not copied: it belongs to the old body's contacts
    -- (ended when that body is destroyed). The new body gets its own contacts
    -- reported by the physics step, so it starts with an empty state.
    return newBall
end

function Balls.has(ball, id) return Props.has(ball, id) end

-- Body names (src/loadout.lua specs) -> types
Balls.BODY_TYPES = {
    standard = TYPES.STANDARD, heavy = TYPES.HEAVY, sticky = TYPES.STICKY,
    bullet = TYPES.BULLET, growing = TYPES.GROWING_BALL, wood = TYPES.WOOD,
    pumice = TYPES.PUMICE, ice_block = TYPES.ICE_BLOCK, glass = TYPES.GLASS, sponge = TYPES.SPONGE,
    salt = TYPES.SALT, clay = TYPES.CLAY, coal = TYPES.COAL,
}

-- The preset that is exactly this spec, if any
local function presetFor(spec)
    local body = Balls.BODY_TYPES[spec.body]
    local props = spec.props or {}
    for ballType, preset in pairs(PRESETS) do
        local pp = preset.props or {}
        if preset.body == body and #pp == #props then
            local same = true
            for i = 1, #pp do if pp[i] ~= props[i] then same = false end end
            if same then return ballType end
        end
    end
end

-- A ball from a spec {body = "heavy", props = {"ice"}} (src/loadout.lua).
-- A spec that is a preset makes exactly that ball; otherwise the body with
-- the properties (ballType = the body's type).
function Balls.createSpec(world, x, y, spec)
    local free = require("src.balls.wand").free(spec.body) -- (the wand variant: what its material has without a slot)
    local preset = presetFor(spec)
    if preset and #free == 0 then return Balls.createBall(world, x, y, preset) end
    local bodyType = Balls.BODY_TYPES[spec.body] or TYPES.STANDARD
    local ball = Balls.createBall(world, x, y, bodyType)
    for _, id in ipairs(spec.props or {}) do Props.apply(ball, id) end
    for _, id in ipairs(free) do Props.apply(ball, id) end
    require("src.balls.materials").apply(ball)
    return ball
end

-- Replace a ball by one made from a spec, at the same place and speed
function Balls.changeToSpec(ball, world, spec)
    local x, y = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local newBall = Balls.createSpec(world, x, y, spec)
    newBall.body:setAngle(ball.body:getAngle())
    newBall.body:setLinearVelocity(vx, vy)
    newBall.body:setAngularVelocity(ball.body:getAngularVelocity())
    newBall.isLaunched = ball.isLaunched
    return newBall
end

return Balls
