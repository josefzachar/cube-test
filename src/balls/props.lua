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
Props.LIST = {
    { id = "ice",          name = "Ice",             text = "slides, freezes water and cools lava it touches", color = { 0.6, 0.9, 1.0 },
      module = "src.balls.props.ice", mutation = true },
    { id = "water",        name = "Water",           text = "sprays water in flight, swims up out of water",   color = { 0.3, 0.55, 1.0 },
      module = "src.balls.props.water", mutation = true },
    { id = "explosive",    name = "Explosive",       text = "one big explosion on a hard hit",                color = { 1.0, 0.4, 0.2 },
      module = "src.balls.props.explosive" },
    { id = "spray",        name = "Spray",           text = "sprays a material behind it in flight",          color = { 0.9, 0.8, 0.3 },
      module = "src.balls.props.spray" },
    { id = "bouncy",       name = "Bouncy",          text = "bounces much more",                              color = { 0.95, 0.5, 0.9 },
      mutation = true },
    { id = "sand_trail",   name = "Sand trail",      text = "drops sand behind it in flight",                 color = { 0.95, 0.85, 0.5 },
      mutation = true },
    { id = "blast_impact", name = "Blast on impact", text = "a hard hit makes a small explosion",             color = { 1.0, 0.45, 0.15 },
      mutation = true },
    { id = "digger",       name = "Digger",          text = "knocks out sand and dirt more easily",           color = { 0.7, 0.5, 0.3 },
      mutation = true },
    { id = "jump",         name = "Double jump",     text = "click while it flies: one more kick, towards the click", color = { 0.6, 1.0, 0.6 },
      module = "src.balls.props.jump", mutation = true },
    { id = "floaty",       name = "Floaty",          text = "light as a balloon: long slow flights",          color = { 1.0, 0.6, 0.75 },
      mutation = true },
    { id = "acid",         name = "Acid",            text = "eats the sand and dirt it touches",              color = { 0.55, 1.0, 0.2 },
      mutation = true },
    { id = "lava_trail",   name = "Lava trail",      text = "drops lava behind it in flight (ice turns it to stone)", color = { 1.0, 0.36, 0.06 },
      mutation = true },
    { id = "magnet",       name = "Magnet",          text = "pulls coins in from far around",                 color = { 0.85, 0.85, 0.95 },
      mutation = true },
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

function Props.has(ball, id)
    return ball ~= nil and type(ball) == "table" and ball.props ~= nil and ball.props[id] == true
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
    if ball.props[id] then return end
    ball.props[id] = true
    local def = byId[id]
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
    -- (after any fixture a property made)
    if ball.props.bouncy then
        for _, f in ipairs(ball.body:getFixtures()) do f:setRestitution(0.85) end
    end
end

---------------------------------------------------------------------------
-- Hook properties
---------------------------------------------------------------------------

-- Thresholds for knocking terrain loose are multiplied by this
function Props.craterFactor(ball)
    return Props.has(ball, "digger") and 0.45 or 1
end

-- Called from the collision callback (world locked): only remember the hit
function Props.onImpact(ball, speed, x, y, vx, vy)
    if not Props.has(ball, "blast_impact") then return end
    if speed > 320 and (ball.blastCooldown or 0) <= 0 then
        -- centre the blast where the ball hit (a ball half-size ahead)
        if vx and speed > 0 then x, y = x + vx / speed * 10, y + vy / speed * 10 end
        ball.pendingBlast = { x = x, y = y }
        ball.blastCooldown = 0.6
    end
end

-- A small explosion: knocks out sand, dirt and ice (not stone), pushes and
-- cuts rigid bodies a little, sets off barrels
function Props.smallBlast(level, wx, wy)
    local R = 4
    local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
    local Collision = require("src.collision")
    local Fire = require("src.fire")
    for dy = -R, R do
        for dx = -R, R do
            local d = math.sqrt(dx * dx + dy * dy)
            local cx, cy = gx + dx, gy + dy
            local t = level:getCellType(cx, cy)
            if d <= R and t == T.GOLD then
                require("src.gold").breakOre(level, cx, cy)
            elseif d <= R and (t == T.SAND or t == T.DIRT or t == T.ICE) then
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
local function cellBehind(ball)
    local x, y = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    if sp < 150 then return nil end
    return math.floor((x - vx / sp * 18) / CS), math.floor((y - vy / sp * 18) / CS)
end

function Props.update(ball, dt, level)
    if not level or not ball.body or not ball.props then return end
    ball.blastCooldown = math.max(0, (ball.blastCooldown or 0) - dt)

    if ball.pendingBlast then
        local b = ball.pendingBlast
        ball.pendingBlast = nil
        Props.smallBlast(level, b.x, b.y)
    end

    require("src.balls.looks").update(ball, dt)

    if not ball.isLaunched then return end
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
                ball.trailTimer = trail == T.LAVA and 0.06 or 0.04
                -- an icy ball cools its own lava at once: a stone trail
                if trail == T.LAVA and ball.props.ice then
                    trail = T.STONE
                    Events.emit("lava_cooled")
                end
                level:setCellType(cx, cy, trail)
            end
        end
    end
    if ball.props.acid then Props.dissolve(ball, level) end
end

-- Acid: the sand and dirt right around the ball dissolve (a few cells a frame,
-- with a puff of smoke), so it eats its way through
Props.ACID_PER_FRAME = 3
local ACID = { [T.SAND] = true, [T.DIRT] = true }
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
