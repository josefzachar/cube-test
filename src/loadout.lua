-- src/loadout.lua - The balls a run gives you: a few slots, each a ball
-- spec = a body + up to MAX_PROPS properties (see src/balls/props.lua and
-- docs/BALL_SLOTS.md). Plain data, no physics: the run keeps the slots, the
-- game builds the ball from a spec (Balls.createSpec).
--
--   spec = { body = "standard" | "heavy" | "sticky" | "bullet" | "growing",
--            props = { property ids } }

local Props = require("src.balls.props")
local Wand = require("src.balls.wand")

local Loadout = {}

Loadout.SLOTS = 2
Loadout.MAX_PROPS = 4   -- upgrades a ball can ever hold
Loadout.START_CAP = 2   -- upgrade slots of a ball the run starts with (spec.cap: more later -
                        -- bigger balls in the offers, fusion, "+1 SLOT" in the shop)

-- How many upgrades fit on this ball
-- (a run's balls never go past MAX_PROPS; the materials lab's builder sets
-- more - no slot limit there)
function Loadout.cap(spec)
    -- (the wand variant: the material decides - src/balls/wand.lua)
    return spec and spec.cap or Wand.slots(spec and spec.body) or Loadout.START_CAP
end
Loadout.FUSE_COST = 15

Loadout.BODIES = { "standard", "heavy", "sticky", "bullet", "growing", "wood", "pumice", "ice_block", "glass", "sponge", "salt", "clay", "coal" }
local IS_BODY = {}
for _, b in ipairs(Loadout.BODIES) do IS_BODY[b] = true end

-- The game's ball names (levels, chests, gates, the bot) as specs
Loadout.FROM_NAME = {
    standard = { body = "standard" }, heavy = { body = "heavy" }, sticky = { body = "sticky" },
    bullet = { body = "bullet" }, growing = { body = "growing" },
    ice = { body = "standard", props = { "ice" } }, water = { body = "standard", props = { "water" } },
    exploding = { body = "standard", props = { "explosive" } }, spraying = { body = "standard", props = { "spray" } },
}
Loadout.NAMES = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }

Loadout.BODY_COLORS = {
    standard = { 1, 1, 1 }, heavy = { 0.6, 0.6, 0.8 }, sticky = { 0.3, 0.8, 0.3 },
    bullet = { 0.55, 0.55, 0.6 }, growing = { 0.5, 1.0, 0.1 }, wood = { 0.72, 0.5, 0.28 },
    pumice = { 0.62, 0.6, 0.56 }, ice_block = { 0.72, 0.9, 1 }, glass = { 0.55, 0.85, 0.82 },
    sponge = { 0.95, 0.85, 0.35 }, salt = { 0.93, 0.9, 0.86 }, clay = { 0.7, 0.42, 0.28 },
    coal = { 0.16, 0.15, 0.15 },
}

function Loadout.copy(spec)
    if not spec then return nil end
    local props = {}
    for i, p in ipairs(spec.props or {}) do props[i] = p end
    return { body = spec.body or "standard", props = props, cap = spec.cap }
end

function Loadout.fromName(name)
    return Loadout.copy(Loadout.FROM_NAME[name])
end

function Loadout.isBody(id) return IS_BODY[id] == true end

function Loadout.hasProp(spec, id)
    for _, p in ipairs(spec.props or {}) do if p == id then return true end end
    return false
end

-- Copies of upgrade id on the ball (upgrades stack: src/balls/props.lua
-- MAX_STACK, each copy in a slot of its own - a repeated id in props)
function Loadout.count(spec, id)
    local n = 0
    for _, p in ipairs(spec and spec.props or {}) do if p == id then n = n + 1 end end
    return n
end

-- Can upgrade id go on (another copy of it: stronger, if it stacks)?
-- Returns ok, reason
function Loadout.canAddProp(spec, id)
    local n = Loadout.count(spec, id)
    if n > 0 then
        if not Props.byId[id].stacks then return false, "already has it" end
        if n >= Props.MAX_STACK then return false, "already x" .. Props.MAX_STACK end
    end
    if #(spec.props or {}) >= Loadout.cap(spec) then return false, "full (" .. Loadout.cap(spec) .. " upgrades)" end
    return true
end

-- A copy of spec with property id added (props kept in Props.LIST order)
function Loadout.withProp(spec, id)
    local s = Loadout.copy(spec)
    s.props[#s.props + 1] = id
    table.sort(s.props, function(a, b) return Props.byId[a].index < Props.byId[b].index end)
    return s
end

-- The upgrades once each, with their counts: { { id, n }, ... } (LIST order)
function Loadout.grouped(spec)
    local list, at = {}, {}
    for _, p in ipairs(spec and spec.props or {}) do
        if at[p] then list[at[p]].n = list[at[p]].n + 1
        else list[#list + 1] = { id = p, n = 1 }; at[p] = #list end
    end
    return list
end

-- "METAL + ICE", "BASIC + EXPLOSIVE x2" (always the material first: an upgrade is
-- never a kind of ball), "BASIC"
function Loadout.bodyName(body)
    return string.upper(require("src.balls.materials").forBody(body).name)
end

function Loadout.name(spec)
    if not spec then return "-" end
    local parts = {}
    -- (the body by its material: rubber, metal, resin - src/balls/materials.lua)
    parts[1] = Loadout.bodyName(spec.body)
    for _, p in ipairs(Loadout.grouped(spec)) do
        parts[#parts + 1] = string.upper(Props.byId[p.id].name) .. (p.n > 1 and (" x" .. p.n) or "")
    end
    return table.concat(parts, " + ")
end

function Loadout.color(spec)
    if spec and spec.props and spec.props[1] then return Props.byId[spec.props[1]].color end
    return Loadout.BODY_COLORS[spec and spec.body or "standard"]
end

-- Does the ball do what the game's ball `name` does (a gate that needs the
-- ice ball is opened by anything with "ice")?
function Loadout.satisfies(spec, name)
    local need = Loadout.FROM_NAME[name]
    if not (spec and need) then return false end
    if need.body ~= "standard" and spec.body ~= need.body then return false end
    for _, p in ipairs(need.props or {}) do
        if not Loadout.hasProp(spec, p) then return false end
    end
    return true
end

-- name -> true for every game ball some slot can stand in for
function Loadout.names(slots)
    local set = { standard = true }
    for _, spec in pairs(slots) do
        for _, n in ipairs(Loadout.NAMES) do
            if Loadout.satisfies(spec, n) then set[n] = true end
        end
    end
    return set
end

-- Fuse two balls: the body of `keep`, the properties of both.
-- Returns the spec, or nil and why not.
-- The fused ball has the bigger of the two balls' slot counts - and room
-- for all the upgrades of both, up to MAX_PROPS (fusing doesn't throw
-- anything away: it must not hold back trying things)
function Loadout.fuse(keep, other)
    local s = Loadout.copy(keep)
    s.cap = Loadout.MAX_PROPS -- (while merging)
    -- (the copies add up - a stacking upgrade up to MAX_STACK; one that
    -- doesn't stack once)
    for _, p in ipairs(other.props or {}) do
        local n = Loadout.count(s, p)
        local room = Props.byId[p].stacks and Props.MAX_STACK or 1
        if n < room then
            if #s.props >= Loadout.MAX_PROPS then
                return nil, "too many upgrades (max " .. Loadout.MAX_PROPS .. ")"
            end
            s = Loadout.withProp(s, p)
        end
    end
    s.cap = math.max(Loadout.cap(keep), Loadout.cap(other), #s.props)
    if s.cap <= Loadout.START_CAP and not keep.cap and not other.cap then s.cap = nil end
    return s
end

-- "heavy:ice+bouncy" <-> spec (command line, lab)
function Loadout.toString(spec)
    local s = spec.body
    if #(spec.props or {}) > 0 then
        local parts = {}
        for _, p in ipairs(Loadout.grouped(spec)) do parts[#parts + 1] = p.id .. (p.n > 1 and ("*" .. p.n) or "") end
        s = s .. ":" .. table.concat(parts, "+")
    end
    if spec.cap then s = s .. "/" .. spec.cap end -- (its upgrade slots)
    return s
end

function Loadout.parse(str)
    local cap = tonumber(str:match("/(%d+)$"))
    str = str:gsub("/%d+$", "")
    local body, rest = str:match("^([%w_]+):?(.*)$")
    if not body then return nil end
    if not IS_BODY[body] then
        -- a game ball name ("ice") is fine too
        local s = Loadout.fromName(body)
        if not s then return nil end
        body = s.body
        rest = table.concat(s.props, "+") .. (rest ~= "" and ("+" .. rest) or "")
    end
    -- (no slot count given - the command line, the lab: room for what it lists)
    local spec = { body = body, props = {}, cap = cap or Loadout.MAX_PROPS }
    for tok in rest:gmatch("[^+]+") do
        -- ("explosive*2": two copies; a repeated id too)
        local id, n = tok:match("^([%w_]+)%*(%d+)$")
        id, n = Props.resolve(id or tok), tonumber(n) or 1
        for _ = 1, n do
            if id and Loadout.canAddProp(spec, id) then spec = Loadout.withProp(spec, id) end
        end
    end
    if not cap then spec.cap = #spec.props > Loadout.START_CAP and #spec.props or nil end
    return spec
end

---------------------------------------------------------------------------
-- In the game (a run's hole): Game.session.slots, Game.session.slot,
-- Game.session.chestBall (a ball from a chest, for this hole only)
---------------------------------------------------------------------------

-- The balls to pick from in this level: the slots, then the chest's ball,
-- then - once every one of them is lost - the basic ball (item.lost: why it
-- was lost, src/balls/status.lua)
function Loadout.gameBalls(Game)
    local s = Game.session
    if not (s and s.slots) then return nil end
    local list = {}
    local lost = s.lost or {}
    for i = 1, math.max(Loadout.SLOTS, #s.slots) do
        if s.slots[i] then list[#list + 1] = { spec = s.slots[i], index = i, lost = lost[i] } end
    end
    if s.chestBall then list[#list + 1] = { spec = s.chestBall, index = "chest", lost = lost.chest } end
    if s.fallback then list[#list + 1] = { spec = s.fallback, index = "basic" } end
    return list
end

-- The ball in play is lost (burnt up, shattered, melted) for the rest of the
-- level: its slot greys out, the next ball that isn't lost comes into play
-- (the basic ball if none is left: the player is never without a ball).
-- Returns true if it switched.
function Loadout.loseSlot(Game, why)
    local s = Game.session
    if not (s and s.slots) then return false end
    s.lost = s.lost or {}
    if s.slot ~= "basic" then s.lost[s.slot] = why end
    for _, item in ipairs(Loadout.gameBalls(Game)) do
        if not item.lost and item.index ~= s.slot then return Loadout.selectSlot(Game, item.index, true) end
    end
    s.fallback = { body = "standard", props = {} }
    return Loadout.selectSlot(Game, "basic", true)
end

-- Switch the ball to slot i (a number, or "chest"), any time - also in
-- flight (the new ball keeps the speed) or while a sticky ball hangs on a
-- wall (the new one falls off). Not while it drops into the hole or falls
-- out of the level. Returns true if switched.
function Loadout.selectSlot(Game, i, force)
    local s = Game.session
    if not (s and s.slots and Game.ball and Game.ball.body) then return false end
    local spec = (i == "chest" and s.chestBall) or (i == "basic" and s.fallback) or s.slots[i]
    if not spec then return false end
    if s.lost and s.lost[i] then return false end -- (lost for this level)
    if not force and (Game.ball.hasWon or Game.ball.voided) then return false end
    if i == s.slot and not force then return false end
    -- a sticky ball lets go of the sand it carries
    if Game.level then require("src.balls.deposit").drop(Game.ball, Game.level) end
    local Balls = require("src.balls")
    local newBall = Balls.changeToSpec(Game.ball, Game.world, spec)
    Game.ball.body:destroy()
    Game.ball = newBall
    Game.ball.body:setUserData(Game.ball)
    Game.currentBallType = newBall.ballType
    -- (upgrades from a chest for this level go on every ball)
    for _, id in ipairs(s.levelProps or {}) do require("src.balls.props").apply(newBall, id) end
    s.slot = i
    return true
end

Wand.attach(Loadout)

return Loadout
