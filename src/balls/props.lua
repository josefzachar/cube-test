-- src/balls/props.lua - Ball properties: what a ball does to the world
--
-- A ball = a BODY (how it moves: standard, heavy, sticky, bullet, growing -
-- the classes in src/balls/) + PROPERTIES (what it does: ice, water,
-- explosive, ...). The old special balls are presets: the ice ball is a
-- standard body with "ice", the exploding ball a standard body with
-- "explosive" (see src/balls/init.lua). The run's former "mutations" are the
-- same properties given to every ball (src/mutations.lua).
--
-- Two kinds of property:
-- * module properties (ice, water, explosive, spray): a table of methods
--   copied onto the ball (src/balls/props/<id>.lua). Its update / shoot /
--   reset run around the body's own: the body's version is kept in
--   ball._<id>_<name> and the property calls it.
-- * hook properties (bouncy, sand_trail, blast_impact, digger): small
--   effects run from the hooks below.
--
-- Hooks (called by the game):
--   Props.apply(ball, id)                    give a ball a property
--   Props.update(ball, dt, level)            every frame (Ball:updateStatus)
--   Props.onImpact(ball, speed, x, y, vx, vy) the ball hits terrain (collision; world locked)
--   Props.craterFactor(ball)                 multiplies crater speed thresholds

local CellTypes = require("src.cell_types")
local Events = require("src.events")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Props = {}

-- mutation = true: the run can give it to every ball (src/mutations.lua)
-- trigger: when it acts - "flight" (while it flies), "hit" (when it hits
-- something), "rest" (when it stops: Props.onRest), "always" - shown on its
-- card (Props.TRIGGERS)
Props.LIST = {
    { id = "ice",          name = "Ice",             text = "slides, freezes water and cools lava it touches", color = { 0.6, 0.9, 1.0 }, trigger = "always", stacks = true,
      module = "src.balls.props.ice", mutation = true },
    { id = "water",        name = "Water",           text = "sprays water in flight, swims up out of water",   color = { 0.3, 0.55, 1.0 }, trigger = "flight", stacks = false,
      module = "src.balls.props.water", mutation = true },
    { id = "explosive",    name = "Explosive",       text = "one big explosion on a hard hit",                color = { 1.0, 0.4, 0.2 }, trigger = "hit", stacks = true,
      module = "src.balls.props.explosive" },
    { id = "spray",        name = "Spray",           text = "sprays behind it what it last touched",          color = { 0.9, 0.8, 0.3 }, trigger = "flight", stacks = true,
      module = "src.balls.props.spray" },
    { id = "bouncy",       name = "Bouncy",          text = "bounces much more",                              color = { 0.95, 0.5, 0.9 }, trigger = "hit", stacks = true,
      mutation = true },
    { id = "sand_trail",   name = "Sand trail",      text = "drops sand behind it in flight",                 color = { 0.95, 0.85, 0.5 }, trigger = "flight", stacks = true,
      mutation = true },
    { id = "blast_impact", name = "Blast on impact", text = "a hard hit makes a small explosion",             color = { 1.0, 0.45, 0.15 }, trigger = "hit", stacks = true,
      mutation = true },
    { id = "digger",       name = "Digger",          text = "drills through sand and dirt while it flies fast", color = { 0.7, 0.5, 0.3 }, trigger = "flight", stacks = true,
      mutation = true },
    { id = "jump",         name = "Double jump",     text = "tap while it flies: one more kick, away from the tap", color = { 0.6, 1.0, 0.6 }, trigger = "flight", stacks = true,
      module = "src.balls.props.jump", mutation = true },
    { id = "floaty",       name = "Floaty",          text = "light as a balloon: long slow flights",          color = { 1.0, 0.6, 0.75 }, trigger = "always", stacks = false,
      mutation = true },
    { id = "acid",         name = "Acid",            text = "eats the sand, dirt and grass it touches",              color = { 0.55, 1.0, 0.2 }, trigger = "always", stacks = true,
      mutation = true },
    { id = "lava_trail",   name = "Lava trail",      text = "drops lava behind it in flight (ice turns it to stone); lava can't burn it", color = { 1.0, 0.36, 0.06 }, trigger = "flight", stacks = true,
      mutation = true },
    { id = "magnet",       name = "Magnet",          text = "pulls coins in from far around",                 color = { 0.85, 0.85, 0.95 }, trigger = "always", stacks = true,
      mutation = true },
    { id = "ghost",        name = "Ghost",           text = "once a shot it flies through a thin wall",       color = { 0.78, 0.72, 1.0 }, trigger = "flight", stacks = true,
      module = "src.balls.props.ghost", mutation = true },
    { id = "seeker",       name = "Seeker",          text = "curves towards the portal, gold, coins and chests near it",  color = { 0.3, 1.0, 0.85 }, trigger = "flight", stacks = true,
      mutation = true },
    { id = "grip",         name = "Grip",            text = "the first hit stops it: stays where it lands",   color = { 0.5, 0.5, 0.56 }, trigger = "hit", stacks = true,
      module = "src.balls.props.grip", mutation = true },
    { id = "fiery",        name = "Fiery",           text = "red hot: melts ice, fuses sand to glass, lights barrels", color = { 1.0, 0.22, 0.3 }, trigger = "flight", stacks = true,
      mutation = true },
    { id = "greedy",       name = "Greedy",          text = "every coin it picks up counts twice",            color = { 1.0, 0.82, 0.15 }, trigger = "always", stacks = false,
      mutation = true },
    { id = "freezer",      name = "Freezer",         text = "when it stops: the water round it freezes",      color = { 0.75, 0.95, 1.0 },
      trigger = "rest", stacks = true },
    { id = "charge",       name = "Charge",          text = "when it stops: a small explosion under it",       color = { 1.0, 0.55, 0.25 },
      trigger = "rest", stacks = true },
    { id = "anchor",       name = "Anchor",          text = "when it stops it holds fast - on a slope too - till the next shot", color = { 0.55, 0.6, 0.75 },
      module = "src.balls.props.anchor", trigger = "rest", stacks = false },
    { id = "tip",          name = "Steel tip",       text = "bores through sand, earth, ice, glass while its shot lasts", color = { 0.62, 0.64, 0.7 }, trigger = "flight", stacks = false,
      module = "src.balls.props.tip" },
    -- (tricks: src/balls/props/tricks.lua - a tap in flight, a hit, a trail)
    { id = "recall",       name = "Recall",          text = "tap in flight: it flies back to where you shot it from", color = { 0.55, 0.95, 1.0 }, trigger = "tap", stacks = true, tier = "rare" },
    { id = "hop",          name = "Portal hop",      text = "tap in flight: it jumps ahead along its flight - through anything", color = { 0.75, 0.35, 1.0 }, trigger = "tap", stacks = true, tier = "legendary" },
    { id = "gravity",      name = "Gravity flip",    text = "tap in flight: it falls upward for a second", color = { 0.45, 0.6, 1.0 }, trigger = "tap", stacks = true, tier = "legendary" },
    { id = "split",        name = "Split",           text = "the first hit throws off shards that do what the ball does", color = { 1.0, 0.75, 0.4 }, trigger = "hit", stacks = true, tier = "legendary" },
    { id = "heavy_hit",    name = "Heavy hit",       text = "a hit lands like metal: breaks glass, ice, sand", color = { 0.6, 0.62, 0.75 }, trigger = "hit", stacks = false, tier = "rare" },
    { id = "powder_trail", name = "Powder trail",    text = "lays a gunpowder fuse; the next shot lights it", color = { 0.45, 0.4, 0.38 }, trigger = "flight", stacks = false, tier = "common" },
    { id = "wind",         name = "Wind",            text = "tap in flight: a gust blows sand, water and gas away", color = { 0.8, 0.95, 0.9 }, trigger = "tap", stacks = true, tier = "rare" },
    { id = "lucky",        name = "Lucky",           text = "a hard hit may knock out a few gold nuggets", color = { 0.4, 1.0, 0.5 }, trigger = "hit", stacks = true, tier = "common" },
    { id = "aim",          name = "Aim",             text = "shows where the shot flies", color = { 0.95, 0.95, 0.7 }, trigger = "always", stacks = false, tier = "rare" },
    { id = "bomber",       name = "Bomber",          text = "drops bombs as it flies", color = { 0.5, 0.45, 0.4 }, trigger = "flight", stacks = true, tier = "rare" },
}
-- How rare an upgrade is (LIST tier, default common): how often it is on a
-- card, and the card's colour
Props.TIERS = {
    common    = { weight = 1,    label = "COMMON",    color = { 0.75, 0.75, 0.8 } },
    rare      = { weight = 0.5,  label = "RARE",      color = { 0.45, 0.75, 1 } },
    legendary = { weight = 0.15, label = "LEGENDARY", color = { 1, 0.7, 0.2 } },
}
for _, id in ipairs({ "ghost", "seeker", "tip", "jump", "anchor" }) do
    for _, p in ipairs(Props.LIST) do if p.id == id then p.tier = "rare" end end
end
-- An upgrade's numbers for n copies, as name / value rows (src/balls/stats.lua)
function Props.stats(id, n) return require("src.balls.stats").prop(id, n) end
function Props.tier(id) return Props.TIERS[(Props.byId[id] and Props.byId[id].tier) or "common"] end
-- what the cards say for a trigger (short: a phone's card)
Props.TRIGGERS = {
    flight = { label = "IN FLIGHT", color = { 0.55, 0.8, 1 } },
    hit    = { label = "ON A HIT", color = { 1, 0.6, 0.35 } },
    rest   = { label = "WHEN IT STOPS", color = { 0.6, 1, 0.6 } },
    always = { label = "ALWAYS", color = { 0.85, 0.85, 0.9 } },
    tap    = { label = "TAP IN FLIGHT", color = { 0.75, 0.6, 1 } },
}
local byId = {}
for i, p in ipairs(Props.LIST) do p.index = i; byId[p.id] = p end
Props.byId = byId

-- Old ids (saved lab / run setups, command lines) -> current ones
Props.ALIASES = { frost = "ice", water_trail = "water" }
function Props.resolve(id) return byId[id] and id or Props.ALIASES[id] end

-- The methods a module property wraps around the body's own
local WRAPPED = { update = true, shoot = true, reset = true }
-- The body keeps its own look; properties show through src/balls/looks.lua
local VISUAL = { draw = true, getColor = true, drawSpecialIndicator = true, drawDebugInfo = true }

-- Upgrades stack: the same one on a ball up to MAX_STACK times, each copy
-- in a slot of its own and stronger (`stacks` in LIST: false - one is all
-- there is). ball.props[id] = how many copies.
Props.MAX_STACK = 3

local function rawCount(ball, id)
    local v = type(ball) == "table" and ball.props and ball.props[id]
    if v == true then return 1 end
    return tonumber(v) or 0
end

-- (the wand variant: the ball's material makes some upgrades one copy
-- stronger - src/balls/wand.lua)
local Wand = require("src.balls.wand")
function Props.count(ball, id)
    local n = rawCount(ball, id)
    if n > 0 and ball.bodyType then
        local def = Props.byId[id]
        n = n + Wand.amp(ball, def and def.trigger)
    end
    return n
end

function Props.has(ball, id)
    return ball ~= nil and type(ball) == "table" and ball.props ~= nil and Props.count(ball, id) > 0
end

-- x for 1 copy, times `per` for each copy more (a stacked upgrade's strength)
function Props.stacked(ball, id, x, per)
    return x * per ^ math.max(0, Props.count(ball, id) - 1)
end

-- Ids of the ball's properties in LIST order
function Props.list(ball)
    local list = {}
    if not (ball and ball.props) then return list end
    for _, p in ipairs(Props.LIST) do
        if ball.props[p.id] then list[#list + 1] = p.id end
    end
    return list
end

function Props.apply(ball, id)
    id = Props.resolve(id)
    if not (ball and ball.body and id) then return end
    ball.props = ball.props or {}
    local def = byId[id]
    if ball.props[id] then
        -- another copy: stronger (the effects read Props.count)
        if def.stacks then
            ball.props[id] = math.min(Props.MAX_STACK, rawCount(ball, id) + 1)
            if ball.onStack then ball:onStack(id) end
            if ball.bodyType then require("src.balls.materials").apply(ball) end
        end
        return
    end
    ball.props[id] = 1
    if def.module then
        local m = require(def.module)
        for name, fn in pairs(m) do
            if type(fn) == "function" and name ~= "apply" and not VISUAL[name] then
                if WRAPPED[name] then
                    ball["_" .. id .. "_" .. name] = ball[name] -- the body's version (or a previous property's)
                end
                ball[name] = fn
            end
        end
        m.apply(ball)
    end
    if id == "floaty" then
        ball.body:setGravityScale(0.35)
        ball.body:setLinearDamping(math.max(ball.body:getLinearDamping(), 0.35))
    end
    -- (after any fixture a property made: the material's bounce, as the
    -- coatings change it - src/balls/materials.lua)
    if ball.bodyType then require("src.balls.materials").apply(ball) end
end

---------------------------------------------------------------------------
-- Hook properties
---------------------------------------------------------------------------

-- Thresholds for knocking terrain loose are multiplied by this
function Props.craterFactor(ball)
    return Props.has(ball, "digger") and Props.stacked(ball, "digger", 0.45, 0.7) or 1
end

-- Called from the collision callback (world locked): only remember the hit
function Props.onImpact(ball, speed, x, y, vx, vy)
    require("src.balls.props.tricks").impact(ball, speed, x, y, vx, vy) -- (split, heavy hit, lucky)
    require("src.resonance").impact(ball, speed, x, y) -- (the glassworks: a hard hit rings)
    if Props.has(ball, "grip") and ball.isLaunched and not ball.gripActive and speed > 60 then
        ball.gripHit = true
    end
    if not Props.has(ball, "blast_impact") then return end
    if speed > 320 and (ball.blastCooldown or 0) <= 0 then
        -- centre the blast where the ball hit (a ball half-size ahead)
        if vx and speed > 0 then x, y = x + vx / speed * 10, y + vy / speed * 10 end
        ball.pendingBlast = { x = x, y = y, r = Props.stacked(ball, "blast_impact", 4, 1.35) }
        ball.blastCooldown = 0.6
    end
end

-- A small explosion: knocks out sand, dirt and ice (not stone), pushes and
-- cuts rigid bodies a little, sets off barrels
function Props.smallBlast(level, wx, wy, R)
    R = math.floor((R or 4) + 0.5)
    local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
    local Collision = require("src.collision")
    local Fire = require("src.fire")
    local glassHit = false
    for dy = -R, R do
        for dx = -R, R do
            local d = math.sqrt(dx * dx + dy * dy)
            local cx, cy = gx + dx, gy + dy
            local t = level:getCellType(cx, cy)
            if d <= R and t == T.GOLD then
                require("src.gold").breakOre(level, cx, cy)
            elseif d <= R and t == T.GLASS then
                glassHit = true
            elseif d <= R and (t == T.SAND or t == T.DIRT or t == T.ICE or t == T.SNOW) then
                level:setCellType(cx, cy, T.EMPTY)
                if t ~= T.ICE then
                    local len = math.max(d, 0.5)
                    table.insert(Collision.sandToConvert, {
                        x = cx, y = cy, originalType = t, shouldConvert = true,
                        vx = dx / len * 300 + math.random(-60, 60), vy = dy / len * 300 - 200 + math.random(-60, 60),
                    })
                end
            end
        end
    end
    if glassHit then require("src.glass").shatter(level, gx, gy, R, 0, 0, 12) end
    require("src.powder").igniteAround(level, gx, gy, R + 1)
    Fire.createExplosion(level, gx, gy, 2)
    if level.queueBlast then level:queueBlast(wx, wy, R * CS) end
    for _, barrel in ipairs(level.barrels or {}) do
        if barrel.body and not barrel.exploded and barrel.armed then
            local bx, by = barrel.body:getPosition()
            if (bx - wx) ^ 2 + (by - wy) ^ 2 < (R * CS * 2) ^ 2 then barrel.pendingExplosion = true end
        end
    end
    local Sound = require("src.sound")
    if Sound.playExplosion then Sound.playExplosion(R) end
    Events.emit("mutation_blast")
end

-- Cell right behind the ball (opposite to its velocity), or nil
-- Where a trail drops its cell: behind the ball, clear of it. Going slowly
-- (the top of a lob) it still drops, sideways behind it.
local function cellBehind(ball)
    local x, y = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    if sp < 60 then return nil end
    local r = (ball.size or 20) * 0.75 + 10 -- (past the corners)
    return math.floor((x - vx / sp * r) / CS), math.floor((y - vy / sp * r) / CS)
end

Props.cellBehind = cellBehind

-- A tap while the ball flies (src/game_input.lua, main.lua): the double
-- jump and every tap upgrade (src/balls/props/tricks.lua). Returns true if
-- the ball did something with it.
function Props.airClick(ball, x, y)
    if not (ball and ball.body and ball.isLaunched) then return false end
    local used = false
    if ball.onAirClick and ball:onAirClick(x, y) then used = true end
    if require("src.balls.props.tricks").tap(ball, x, y) then used = true end
    return used
end

-- A sand trail ball in flight doesn't catch the sand it drops: sand level
-- with or above it (falling from its trail) lets it through; sand below
-- (a bunker it lands in) is ground as usual
function Props.ownTrail(ball, otherData, otherFixture)
    if otherData ~= "sand" or not (ball and ball.props and ball.props.sand_trail and ball.isLaunched and ball.body) then return false end
    local _, sy = otherFixture:getBody():getPosition()
    local _, by = ball.body:getPosition()
    return sy < by + 4
end

-- The ball stopped after a shot (once a shot): freezer, charge, anchor
Props.FREEZE_RADIUS = 4
function Props.onRest(ball, level)
    if not (ball.body and ball.props) or ball.hasWon or ball.voided then return end
    local x, y = ball.body:getPosition()
    if ball.props.freezer then
        local gx, gy, r = math.floor(x / CS), math.floor(y / CS), Props.FREEZE_RADIUS + 2 * (Props.count(ball, "freezer") - 1)
        local n = 0
        for dy = -r, r do
            for dx = -r, r do
                local t = level:getCellType(gx + dx, gy + dy)
                if dx * dx + dy * dy <= r * r + 1 and (t == T.WATER or t == T.SPRAY_WATER) then
                    level:setCellType(gx + dx, gy + dy, T.ICE); n = n + 1
                end
            end
        end
        if n > 0 then Events.emit("water_frozen") end
    end
    if ball.props.charge then Props.smallBlast(level, x, y + (ball.size or 20) / 2, Props.stacked(ball, "charge", 4, 1.35)) end
    if ball.props.anchor then require("src.balls.props.anchor").hold(ball) end
end

function Props.update(ball, dt, level)
    if not level or not ball.body or not ball.props then return end
    ball.level = level -- (the contact callbacks need it: ghost)
    ball.blastCooldown = math.max(0, (ball.blastCooldown or 0) - dt)

    -- the ball came to rest after a shot: "when it stops" properties
    if ball.isLaunched then ball.restDue = true
    elseif ball.restDue then
        ball.restDue = false
        Props.onRest(ball, level)
    end

    if ball.gripHit then
        -- grip: the first hit takes the speed, damping holds the ball there
        ball.gripHit, ball.gripActive = false, true
        ball.gripBase = { ball.body:getLinearDamping(), ball.body:getAngularDamping() }
        local vx, vy = ball.body:getLinearVelocity()
        local n = Props.count(ball, "grip") -- (more copies: it holds harder)
        local keep = 0.2 / n
        ball.body:setLinearVelocity(vx * keep, math.max(vy * keep, -40))
        ball.body:setAngularVelocity(ball.body:getAngularVelocity() * keep)
        ball.body:setLinearDamping(5 * n)
        ball.body:setAngularDamping(8 * n)
    end
    if ball.ghosting then Props.ghostUpdate(ball, level, dt) end
    require("src.mud").update(ball, dt)
    -- what the ball does to the cells runs at the cells' fixed rate (one
    -- step per 1/60 s, also on a 120 Hz screen; see Level.SIM_HZ)
    ball.cellAcc = (ball.cellAcc or 0) + dt * 60
    local ticks = math.min(2, math.floor(ball.cellAcc))
    ball.cellAcc = math.min(1, ball.cellAcc - ticks)
    -- (the fiery coating's heat: src/balls/status.lua - the ball is hot)

    if ball.pendingBlast then
        local b = ball.pendingBlast
        ball.pendingBlast = nil
        Props.smallBlast(level, b.x, b.y, b.r)
    end

    require("src.balls.looks").update(ball, dt)
    require("src.balls.props.tricks").update(ball, dt, level) -- (taps, split, powder trail, lucky)

    ball.seeking = false
    if not ball.isLaunched then return end
    Props.flying(ball, dt, level, ticks)
end

-- What it does to the world while it flies: the trails, acid, the drill,
-- the seeker's pull, the fiery heat (a split's shards do the same, src/balls/props/tricks.lua)
function Props.flying(ball, dt, level, ticks)
    local trail = (ball.props.sand_trail and T.SAND) or (ball.props.lava_trail and T.LAVA)
    if trail then
        ball.trailTimer = (ball.trailTimer or 0) - dt
        if ball.trailTimer <= 0 then
            local cx, cy = cellBehind(ball)
            if cx and level:getCellType(cx, cy) == T.EMPTY then
                -- both trails: alternate
                if ball.props.sand_trail and ball.props.lava_trail then
                    ball.trailFlip = not ball.trailFlip
                    trail = ball.trailFlip and T.LAVA or T.SAND
                end
                ball.trailTimer = (trail == T.LAVA and 0.06 or 0.04) / math.max(1, Props.count(ball, trail == T.LAVA and "lava_trail" or "sand_trail"))
                -- an icy ball cools its own lava at once: a stone trail
                if trail == T.LAVA and ball.props.ice then
                    trail = T.STONE
                    Events.emit("lava_cooled")
                end
                level:setCellType(cx, cy, trail)
            end
        end
    end
    if ball.props.acid then for _ = 1, ticks * Props.count(ball, "acid") do Props.dissolve(ball, level) end end
    if ball.props.digger then Props.drill(ball, level) end
    if ball.props.seeker then Props.seek(ball, level) end
    if ball.shard and ball.props.fiery then Props.heat(ball, level) end -- (a ball's heat: src/balls/status.lua)
end

---------------------------------------------------------------------------
-- Digger: drills through sand and dirt while it is fast
---------------------------------------------------------------------------

Props.DRILL_SPEED = 140     -- slower than this it bumps like any ball
Props.DRILL_PER_FRAME = 8
Props.DRILL_DRAG = 0.012    -- speed lost per cell drilled
local DRILLED = { [T.SAND] = true, [T.DIRT] = true, [T.TURF] = true, [T.MUD] = true, [T.SALT] = true, [T.SNOW] = true }

-- Does the digger go through this contact (src/collision.lua preSolve)?
function Props.drills(ball, otherData)
    if not (ball and ball.props and ball.props.digger and ball.isLaunched) then return false end
    if otherData ~= "sand" and otherData ~= "dirt" and otherData ~= "turf" and otherData ~= "mud" and otherData ~= "salt" and otherData ~= "snow" then return false end
    local vx, vy = ball.body:getLinearVelocity()
    return vx * vx + vy * vy > Props.DRILL_SPEED ^ 2
end

-- The cells in front of and around the ball go: some fly off as debris
function Props.drill(ball, level)
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    if sp < Props.DRILL_SPEED then return end
    local x, y = ball.body:getPosition()
    x, y = x + vx / sp * 6, y + vy / sp * 6 -- a little ahead
    local r = (ball.size or 20) / 2 + 3
    local n = 0
    local Collision = require("src.collision")
    for gy = math.floor((y - r) / CS), math.floor((y + r) / CS) do
        for gx = math.floor((x - r) / CS), math.floor((x + r) / CS) do
            local t = level:getCellType(gx, gy)
            if n < Props.DRILL_PER_FRAME * math.max(1, Props.count(ball, "digger")) and DRILLED[t] then
                level:setCellType(gx, gy, T.EMPTY)
                n = n + 1
                if n % 2 == 1 then
                    -- thrown aside and back
                    local side = (math.random() < 0.5) and 1 or -1
                    table.insert(Collision.sandToConvert, {
                        x = gx, y = gy, originalType = t, shouldConvert = true,
                        vx = -vx * 0.2 - vy / sp * side * 160, vy = -vy * 0.2 + vx / sp * side * 160 - 80,
                    })
                end
            end
        end
    end
    if n > 0 then
        local k = math.max(0.6, 1 - Props.DRILL_DRAG * n)
        ball.body:setLinearVelocity(vx * k, vy * k)
        ball.drilling = 0.15
        Events.emit("ball_drilled", n)
    end
end

---------------------------------------------------------------------------
-- Ghost: once a shot, through a thin wall
---------------------------------------------------------------------------

Props.GHOST_THICK = 5   -- the thickest wall it goes through, in cells
local GHOST_SOLID = { [T.STONE] = true, [T.DIRT] = true, [T.ICE] = true, [T.GOLD] = true, [T.GLASS] = true, [T.TURF] = true, [T.MUD] = true, [T.PIPE] = true, [T.SALT] = true, [T.SNOW] = true, [T.BEAM] = true }
local GHOST_DATA = { stone = true, dirt = true, ice = true, gold = true }

local function solidAround(level, x, y, half)
    for gy = math.floor((y - half) / CS), math.floor((y + half - 0.01) / CS) do
        for gx = math.floor((x - half) / CS), math.floor((x + half - 0.01) / CS) do
            if GHOST_SOLID[level:getCellType(gx, gy)] then return true end
        end
    end
    return false
end

-- From the contact callbacks: should the ball pass through this terrain?
-- Starts a pass when the wall ahead is thin and there is room behind it.
function Props.ghostPasses(ball, otherData)
    if not (ball and ball.props and ball.props.ghost and GHOST_DATA[otherData]) then return false end
    if ball.ghosting then return true end
    local level = ball.level
    if not (level and ball.isLaunched and (ball.ghostLeft or 0) > 0) then return false end
    local x, y = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    if sp < 120 then return false end
    local dx, dy = vx / sp, vy / sp
    local half = (ball.size or 20) / 2
    -- walk ahead in half-cell steps: wall, then room for the whole ball
    local step, inWall, wallLen, room = CS / 2, false, 0, 0
    local thick = Props.GHOST_THICK + 3 * (Props.count(ball, "ghost") - 1) -- (5, 8, 11 cells)
    for k = 1, (thick + 6) * 2 do
        local px, py = x + dx * k * step, y + dy * k * step
        if solidAround(level, px, py, half) then
            if room > 0 then return false end -- a second wall
            inWall, wallLen = true, wallLen + step
            if wallLen > (thick + 2) * CS then return false end
        elseif inWall then
            room = room + step
            if room >= CS * 2 then
                ball.ghosting, ball.ghostLeft, ball.ghostDir = true, ball.ghostLeft - 1, { dx, dy, math.max(sp, 200) }
                ball.ghostEntered, ball.ghostTime = false, 0
                Events.emit("ball_ghosted")
                return true
            end
        end
    end
    return false
end

-- While passing: keep it moving through, stop when it is out on the other
-- side (or if it never got in)
function Props.ghostUpdate(ball, level, dt)
    local x, y = ball.body:getPosition()
    ball.ghostTime = (ball.ghostTime or 0) + (dt or 0)
    if solidAround(level, x, y, (ball.size or 20) / 2) then
        ball.ghostEntered = true
    elseif ball.ghostEntered or ball.ghostTime > 0.4 then
        ball.ghosting = false
        return
    end
    local d = ball.ghostDir
    local vx, vy = ball.body:getLinearVelocity()
    if vx * d[1] + vy * d[2] < d[3] * 0.8 then
        ball.body:setLinearVelocity(d[1] * d[3], d[2] * d[3])
    end
end

---------------------------------------------------------------------------
-- Seeker: a pull towards the hole
---------------------------------------------------------------------------

Props.SEEK_RANGE = 260
Props.SEEK_ACCEL = 900

-- The portal's centre in pixels: the one nearest (px, py) when the level has
-- more than one (src/portals.lua)
function Props.holeCenter(level, px, py)
    return require("src.portals").nearest(level, px, py)
end

-- What the seeker homes on: the nearest of the portals, gold (nuggets and
-- ore), coins and closed chests within SEEK_RANGE - looked for a few times a
-- second (ball.seekTarget), the portal a little preferred
Props.SEEK_LOOK = 0.15 -- s between looks
local function seekTarget(ball, level, x, y)
    local R = Props.SEEK_RANGE
    local best, bd
    local function consider(tx, ty, bias)
        local d = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
        if d <= R and d >= 4 then
            d = d * bias
            if not bd or d < bd then best, bd = { tx, ty }, d end
        end
    end
    for _, p in ipairs(require("src.portals").list(level)) do consider(p[1], p[2], 0.8) end
    for _, c in ipairs(level.coins or {}) do if not c.taken then consider(c.x, c.y, 1) end end
    for _, c in ipairs(level.chests or {}) do if not c.opened then consider(c.x, c.y, 1) end end
    -- gold: the nearest nugget or ore cell (every other cell: cheap enough)
    local gx, gy, r = math.floor(x / CS), math.floor(y / CS), math.floor(R / CS)
    for cy = gy - r, gy + r, 2 do
        local row = level.cells[cy]
        if row then
            for cx = gx - r, gx + r, 2 do
                local cell = row[cx]
                if cell and (cell.type == T.NUGGET or cell.type == T.GOLD) then consider((cx + 0.5) * CS, (cy + 0.5) * CS, 1) end
            end
        end
    end
    return best
end

function Props.seek(ball, level)
    local x, y = ball.body:getPosition()
    local now = love.timer.getTime()
    if not ball.seekAt or now - ball.seekAt >= Props.SEEK_LOOK then
        ball.seekAt, ball.seekTarget = now, seekTarget(ball, level, x, y)
    end
    local h = ball.seekTarget
    if not h then return end
    local dx, dy = h[1] - x, h[2] - y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 4 or d > Props.SEEK_RANGE then return end
    local m = ball.body:getMass()
    local a = Props.stacked(ball, "seeker", Props.SEEK_ACCEL, 1.5) * (0.4 + 0.6 * (1 - d / Props.SEEK_RANGE))
    ball.body:applyForce(dx / d * a * m, dy / d * a * m)
    ball.seeking = true
end

---------------------------------------------------------------------------
-- Fiery: heat around the ball
---------------------------------------------------------------------------

Props.HEAT_PER_FRAME = 4
function Props.heat(ball, level, max)
    local n = math.max(1, Props.count(ball, "fiery")) -- (stacked fiery: hotter, further)
    max = max or Props.HEAT_PER_FRAME * n
    local x, y = ball.body:getPosition()
    local r = (ball.size or 20) / 2 + CS * 0.8 * n
    local n = 0
    local Fire = require("src.fire")
    for gy = math.floor((y - r) / CS), math.floor((y + r) / CS) do
        for gx = math.floor((x - r) / CS), math.floor((x + r) / CS) do
            if n < max then
                local t = level:getCellType(gx, gy)
                if t == T.ICE or t == T.SNOW then
                    level:setCellType(gx, gy, T.WATER); n = n + 1
                elseif t == T.SAND and math.random() < 0.15 then
                    level:setCellType(gx, gy, T.GLASS); n = n + 1 -- (red hot: the sand it lies in fuses)
                elseif t == T.WATER or t == T.SPRAY_WATER then
                    Fire.createSteam(level, gx, gy); n = n + 1
                elseif t == T.GAS then
                    require("src.gas").ignite(level, gx, gy); n = n + 1
                elseif t == T.POWDER then
                    if require("src.powder").ignite(level, gx, gy) then n = n + 1 end
                elseif t == T.BEAM and math.random() < 0.05 then
                    if require("src.beam").ignite(level, gx, gy) then n = n + 1 end
                end
            end
        end
    end
    if n > 0 then Events.emit("ball_heated") end
    for _, barrel in ipairs(level.barrels or {}) do
        if barrel.body and not barrel.exploded and barrel.armed then
            local bx, by = barrel.body:getPosition()
            if (bx - x) ^ 2 + (by - y) ^ 2 < (r + 16) ^ 2 then barrel.pendingExplosion = true end
        end
    end
    return n
end

-- Acid: the sand and dirt right around the ball dissolve (a few cells a frame,
-- with a puff of smoke), so it eats its way through
Props.ACID_PER_FRAME = 3
local ACID = { [T.SAND] = true, [T.DIRT] = true, [T.TURF] = true, [T.MUD] = true } -- (grass: dirt with grass, the fairway's turf)
function Props.dissolve(ball, level)
    local x, y = ball.body:getPosition()
    local r = (ball.size or 20) / 2 + CS * 0.8
    local n = 0
    for gy = math.floor((y - r) / CS), math.floor((y + r) / CS) do
        for gx = math.floor((x - r) / CS), math.floor((x + r) / CS) do
            if n < Props.ACID_PER_FRAME and ACID[level:getCellType(gx, gy)] then
                level:setCellType(gx, gy, T.EMPTY)
                if math.random() < 0.3 then require("src.fire").createSmoke(level, gx, gy) end
                n = n + 1
            end
        end
    end
    if n > 0 then Events.emit("acid_ate") end
end

return Props
