local HudTile = require("src.hud_tile")
-- src/discoveries.lua - Journal of things the player found out by experimenting
--
-- Each discovery is unlocked the first time its event happens (src/events.lua),
-- saved with the player's progress, and announced with a short banner. Turns
-- trying things out into progress, and tells the player what just happened
-- and why (the "communication" idea from Noita's GDC talk).

local Events = require("src.events")
local Progress = require("src.progress")

local Discoveries = {}

-- id = event name that unlocks it
Discoveries.LIST = {
    { id = "water_frozen",      title = "ICE BRIDGE",       text = "frozen water: ice you can roll on" },
    { id = "ice_shattered",     title = "SHATTER",          text = "the heavy ball breaks ice" },
    { id = "barrel_chain",      title = "CHAIN REACTION",   text = "one barrel set off another" },
    { id = "barrel_burst_sand", title = "SANDSTORM",        text = "a sand barrel showers sand around" },
    { id = "barrel_burst_water", title = "SPLASH",          text = "a water barrel floods the area" },
    { id = "boulder_chipped",   title = "CHIPPED",          text = "explosions cut boulders" },
    { id = "boulder_split",     title = "SPLIT",            text = "a boulder broke in pieces" },
    { id = "boulder_destroyed", title = "RUBBLE",           text = "a boulder blown to bits" },
    { id = "stone_drilled",     title = "DRILL",            text = "the bullet ball bores through stone" },
    { id = "bunker_shot",       title = "SPLASH SHOT",      text = "a shot out of sand throws the sand out too (a bit weaker)" },
    { id = "sand_stuck",        title = "STICKY SITUATION", text = "sand sticks to the sticky ball" },
    { id = "lava_cooled",       title = "OBSIDIAN",         text = "water (or frost) turns lava to stone" },
    { id = "lava_burned",       title = "TOO HOT",          text = "lava burns the ball: back to its last spot, +1 shot" },
    { id = "gold_collected",    title = "GOLD RUSH",        text = "blast gold ore loose, fly through the nuggets: coins" },
    { id = "fire_doused",       title = "STEAM",            text = "a wet ball puts out fire" },
    { id = "glass_made",        title = "GLASSBLOWER",      text = "lava melts sand into glass" },
    { id = "glass_shattered",   title = "SMASH",            text = "a fast or heavy ball breaks glass" },
    { id = "mud_made",          title = "MUDDY LIE",        text = "sprayed water turns sand to mud: the ball plugs, the shot out is weak" },
    { id = "pipe_burst",        title = "BURST PIPE",       text = "a blast broke an old pipe: water gushes out" },
    { id = "gas_burned",        title = "SWAMP FIRE",       text = "bog gas burns in a flash" },
    { id = "salt_dissolved",    title = "SALT WATER",       text = "water dissolves rock salt" },
    { id = "grass_burned",      title = "WILDFIRE",         text = "fire runs along the grass" },
    { id = "pond_froze",        title = "FREEZING",         text = "in the ice caves still water freezes over" },
    { id = "ice_melted",        title = "THAW",             text = "fire melts ice: the cave floods" },
    { id = "snow_ploughed",     title = "SNOWBANK",         text = "a fast ball ploughs into snow and is caught" },
    { id = "snow_melted",       title = "SLUSH",            text = "heat melts snow to water" },
    { id = "cave_in",           title = "CAVE-IN",          text = "glass, ice, snow, salt and ore that lose their hold fall" },
    { id = "sand_fused",        title = "FIRED",            text = "fire fuses sand into glass" },
    { id = "beetle_squashed",   title = "SQUASHED",         text = "hit a spark beetle before it reaches a barrel: +1 coin" },
    { id = "beetle_lit_barrel", title = "FUSE BUG",         text = "a spark beetle got to the barrel" },
    { id = "ball_voided",       title = "INTO THE VOID",    text = "out of the level: back on the last spot with a plaster" },
    { id = "hole_in_one",       title = "ONE SHOT",         text = "into the portal at the first shot" },
}

local byId = {}
for i, d in ipairs(Discoveries.LIST) do d.index = i; byId[d.id] = d end

-- Banners waiting to be shown / being shown: { text, time }
Discoveries.toasts = {}
local TOAST_TIME = 3.0

function Discoveries.total() return #Discoveries.LIST end

function Discoveries.count()
    local n = 0
    for _, d in ipairs(Discoveries.LIST) do
        if Progress.isDiscovered(d.id) then n = n + 1 end
    end
    return n
end

-- The banners waiting: one showing and at most QUEUE_MAX - 1 after it (a
-- run of the same thing - burning in lava again and again - doesn't line up
-- banners for the next minute, nor into the next level)
Discoveries.QUEUE_MAX = 3
local function queue(t)
    local list = Discoveries.toasts
    for _, q in ipairs(list) do if q.text == t.text then return end end -- (the same one is there already)
    while #list >= Discoveries.QUEUE_MAX do table.remove(list, 2) end -- (the oldest waiting goes)
    list[#list + 1] = t
end

-- A new level: no banners left over from the last one
function Discoveries.clear()
    Discoveries.toasts = {}
end

-- Unlock a discovery; returns true if it is new (and queues its banner)
function Discoveries.unlock(id)
    local d = byId[id]
    if not d or not Progress.discover(id) then return false end
    queue({
        text = string.format("DISCOVERY %d/%d: %s - %s", Discoveries.count(), Discoveries.total(), d.title, d.text),
        time = 0,
    })
    return true
end

-- A banner that is not a discovery (e.g. "burned in lava, +1 shot")
-- kind: a toast that replaces any of the same kind still queued or showing
-- (the level's name: a level skipped or a new run started before its banner
-- went - the old one never shows over the new level)
function Discoveries.toast(text, kind)
    if kind then
        for i = #Discoveries.toasts, 1, -1 do
            if Discoveries.toasts[i].kind == kind then table.remove(Discoveries.toasts, i) end
        end
    end
    queue({ text = text, time = 0, kind = kind })
end

-- Events that unlock discoveries
for _, d in ipairs(Discoveries.LIST) do
    if d.id ~= "hole_in_one" then
        Events.on(d.id, function() Discoveries.unlock(d.id) end)
    end
end
Events.on("hole_won", function(score)
    if not score then return end
    if score.holeInOne then Discoveries.unlock("hole_in_one") end
end)

-- Show banners one after another
function Discoveries.update(dt)
    local t = Discoveries.toasts[1]
    if not t then return end
    t.time = t.time + dt
    if t.time >= TOAST_TIME then table.remove(Discoveries.toasts, 1) end
end

function Discoveries.draw(font)
    local t = Discoveries.toasts[1]
    if not t then return end
    local alpha = math.min(1, t.time * 4) * math.min(1, (TOAST_TIME - t.time) * 2)
    local prevFont = love.graphics.getFont()
    if font then love.graphics.setFont(font) end
    local f = love.graphics.getFont()
    local sw = love.graphics.getWidth()
    local w = math.min(sw - 20, f:getWidth(t.text) + 40)
    local x, y = (sw - w) / 2, 120
    love.graphics.setColor(0.05, 0.05, 0.15, 0.85 * alpha)
    HudTile.box(x, y, w, f:getHeight() + 20, HudTile.px())
    love.graphics.setColor(1, 0.85, 0.2, alpha)
    love.graphics.printf(t.text, x + 20, y + 10, w - 40, "center")
    love.graphics.setFont(prevFont)
end

return Discoveries
