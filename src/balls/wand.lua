-- src/balls/wand.lua - A test variant: the material is the ball's "wand"
-- (Noita's wands). Off by default (progress.json setting "wands"); on, a
-- ball's material decides how many upgrades fit on it, which of them it
-- makes stronger and what it does without a slot:
--
--   slots  upgrade slots it comes with (Loadout.cap without spec.cap)
--   amp    upgrades with this trigger count one copy more (Props.count) -
--          "all": every upgrade (flight / hit / rest / always / tap)
--   free   upgrades it has without a slot (Balls.createSpec)
--
-- Off: everything as it was (Loadout.START_CAP, MAX_PROPS 4, no amp).

local Wand = {}

Wand.MAX_PROPS = 6 -- (on: upgrades a ball can ever hold; off: Loadout's 4)

Wand.STATS = {
    standard  = { slots = 3 },
    heavy     = { slots = 2, amp = "all" },        -- metal: few, all stronger
    sticky    = { slots = 3, amp = "rest" },       -- resin: what it does where it stops
    wood      = { slots = 4 },                     -- light, lots of room
    pumice    = { slots = 4, amp = "flight" },
    ice_block = { slots = 3, amp = "flight", free = { "ice" } },
    glass     = { slots = 2, amp = "hit", free = { "aim" } },
    sponge    = { slots = 5 },
    salt      = { slots = 3, amp = "always" },
    clay      = { slots = 4, amp = "rest" },
    coal      = { slots = 3, amp = "hit", free = { "fiery" } },
    bullet    = { slots = 2, amp = "flight" },
    growing   = { slots = 3 },
}

local on -- (nil: not read yet)

function Wand.on()
    if on == nil then
        local ok, v = pcall(function() return require("src.progress").setting("wands", false) end)
        on = ok and v == true
        Wand.sync()
    end
    return on
end

function Wand.set(v)
    on = v and true or false
    pcall(function() require("src.progress").setSetting("wands", on) end)
    Wand.sync()
end

-- Loadout's limit follows the variant (src/loadout.lua attaches itself)
local Loadout
function Wand.attach(l) Loadout = l; Wand.on(); Wand.sync() end
function Wand.sync()
    if Loadout then Loadout.MAX_PROPS = on and Wand.MAX_PROPS or 4 end
end

-- On or off for now, not saved (the tests)
function Wand.force(v) on = v and true or false; Wand.sync() end

function Wand.stats(body) return Wand.STATS[body or "standard"] or Wand.STATS.standard end

-- Slots a ball of this body comes with (nil: off)
function Wand.slots(body)
    if not Wand.on() then return nil end
    return Wand.stats(body).slots
end

-- Free upgrades of this body (on), a list (maybe empty)
function Wand.free(body)
    if not Wand.on() then return {} end
    return Wand.stats(body).free or {}
end

-- Extra copies the ball's material gives an upgrade with this trigger
local BODY_NAME -- (bodyType -> body name)
function Wand.amp(ball, trigger)
    if not on then return 0 end -- (Wand.on() was read when the ball was made)
    local a = ball._wandAmp
    if a == nil then
        if not BODY_NAME then
            BODY_NAME = {}
            for name, t in pairs(require("src.balls").BODY_TYPES) do BODY_NAME[t] = name end
        end
        a = Wand.stats(BODY_NAME[ball.bodyType]).amp or false
        ball._wandAmp = a
    end
    if a and (a == "all" or a == trigger) then return 1 end
    return 0
end

-- For a card: what the material does as a wand, short ("" when off)
local TRIGGER_WORD = { flight = "in flight", hit = "on a hit", rest = "when it stops", always = "always on", all = "all" }
function Wand.line(body)
    if not Wand.on() then return "" end
    local s = Wand.stats(body)
    local parts = {}
    if s.amp then parts[#parts + 1] = "stronger: " .. TRIGGER_WORD[s.amp] end
    if s.free then
        local Props = require("src.balls.props")
        local names = {}
        for _, id in ipairs(s.free) do names[#names + 1] = Props.byId[id] and Props.byId[id].name or id end
        parts[#parts + 1] = "free: " .. table.concat(names, ", ")
    end
    return table.concat(parts, " · ")
end

return Wand
