-- levelgen/params.lua - Generator parameters, grouped for the tool's side panel
--
-- type: "slider" (min, max, step), "select" (options), "toggle"
-- regen: false for parameters that don't affect the generated terrain (bot settings)

local Params = {}

Params.ARCHETYPES = { "mixed", "rooms", "islands", "landscape", "caverns", "terraces", "shaft", "archipelago", "mountain", "mine", "canyon" }
Params.GATES = { "none", "random", "ice wall", "rock plug", "buried in sand", "buried in dirt", "underwater", "high pillar" }
Params.BALL_SETS = { "auto", "standard only", "all" }
Params.BOT_BALLS = { "auto", "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }
Params.CHEST_CONTENT = { "gate ball", "random" }
Params.BARREL_KINDS = { "mixed", "explosive", "sand", "water" }

Params.SCHEMA = {
    { group = "General" },
    { id = "seed",       label = "Seed",        type = "slider", min = 1, max = 99999, step = 1, default = 1 },
    { id = "archetype",  label = "Archetype",   type = "select", options = Params.ARCHETYPES, default = "mixed" },
    { id = "width",      label = "Width",       type = "slider", min = 80, max = 320, step = 10, default = 200,
      hint = "rooms: length of a row before the course turns down a shaft" },
    { id = "height",     label = "Height",      type = "slider", min = 60, max = 220, step = 10, default = 120,
      hint = "rooms: room height (height / 2.5, 30-64 cells)" },

    { group = "Rooms", hint = "archetype rooms only" },
    { id = "roomCount",  label = "Rooms",       type = "slider", min = 1, max = 10, step = 1, default = 5,
      hint = "rooms between the tee and the green (archetype rooms)" },
    { id = "roomWidth",  label = "Room width",  type = "slider", min = 0.6, max = 2.5, step = 0.1, default = 1.3,
      hint = "rooms: room widths are multiplied by this" },
    { id = "openness",   label = "Openness",    type = "slider", min = 0, max = 1, step = 0.05, default = 0.7,
      hint = "rooms: 0 = low chambers with small doors, 1 = chambers as tall as the room, doors as tall as the chambers" },
    { id = "roomGates",  label = "Gate rooms",  type = "slider", min = 0, max = 3, step = 1, default = 1,
      hint = "how many of them are gates: rock wall (blow it up with the barrel) or dirt plug (needs exploding/bullet; the ball is in a treasure room before it)" },

    { group = "Terrain" },
    { id = "density",    label = "Density",     type = "slider", min = 0, max = 1, step = 0.05, default = 0.5,
      hint = "islands: shelves & thickness, landscape: ground height, caverns: rock fill, terraces: step count" },
    { id = "roughness",  label = "Roughness",   type = "slider", min = 0, max = 1, step = 0.05, default = 0.5 },
    { id = "scale",      label = "Feature size", type = "slider", min = 0.3, max = 3, step = 0.1, default = 1 },
    { id = "overhangs",  label = "Overhangs",   type = "slider", min = 0, max = 1, step = 0.05, default = 0.3,
      hint = "arches, caves under the surface, floating islands" },
    { id = "smoothing",  label = "Smoothing",   type = "slider", min = 0, max = 6, step = 1, default = 2 },
    { id = "dirtDepth",  label = "Dirt depth",  type = "slider", min = 1, max = 16, step = 1, default = 8 },
    { id = "stoneCore",  label = "Stone core",  type = "slider", min = 0, max = 1, step = 0.05, default = 0.35 },
    { id = "outcrops",   label = "Rock outcrops", type = "slider", min = 0, max = 1, step = 0.05, default = 0.3 },

    { group = "Layout" },
    { id = "holeDistance", label = "Hole distance", type = "slider", min = 0, max = 1, step = 0.05, default = 0.9,
      hint = "0 = near the start, 1 = farthest reachable spot" },

    { group = "Hazards" },
    { id = "bunkers",    label = "Sand bunkers", type = "slider", min = 0, max = 8, step = 1, default = 2 },
    { id = "bunkerSize", label = "Bunker size",  type = "slider", min = 0, max = 1, step = 0.05, default = 0.5 },
    { id = "ponds",      label = "Ponds",        type = "slider", min = 0, max = 6, step = 1, default = 1 },
    { id = "pondSize",   label = "Pond size",    type = "slider", min = 0, max = 1, step = 0.05, default = 0.5 },
    { id = "frozenPonds", label = "Frozen ponds", type = "toggle", default = false },
    { id = "icePatches", label = "Ice patches",  type = "slider", min = 0, max = 8, step = 1, default = 0 },
    { id = "looseSand",  label = "Loose sand",   type = "slider", min = 0, max = 1, step = 0.05, default = 0.2,
      hint = "sand piles dropped on ledges (they slide when settling)" },
    { id = "boulders",   label = "Boulders",     type = "slider", min = 0, max = 6, step = 1, default = 1 },
    { id = "barrels",    label = "Barrels",      type = "slider", min = 0, max = 6, step = 1, default = 1,
      hint = "rooms: barrels put on the floor of ordinary rooms (gate rooms have their own)" },
    { id = "decor",      label = "Decoration",   type = "slider", min = 0, max = 1, step = 0.05, default = 0.6,
      hint = "rooms: stalactites, rocks, sand piles on the floor, stone ledges in big chambers" },
    { id = "coins",      label = "Coin groups",  type = "slider", min = 0, max = 10, step = 1, default = 0,
      hint = "rooms: coins hanging in the air - arcs to fly through, coins over lava, coins under the ceiling" },
    { id = "goldVeins",  label = "Gold veins",   type = "slider", min = 0, max = 8, step = 1, default = 0,
      hint = "rooms: gold ore in the rock by the chambers (blast it, fly through the nuggets: coins); half near a barrel" },
    { id = "barrelKinds", label = "Barrel kinds", type = "select", options = Params.BARREL_KINDS, default = "mixed",
      hint = "explosive: blasts terrain; sand: showers sand around; water: floods the area; mixed: half explosive, a quarter each sand/water" },

    { group = "Special balls" },
    { id = "gate",       label = "Gate",         type = "select", options = Params.GATES, default = "none",
      hint = "ice wall: heavy/exploding/bullet; rock plug: exploding/bullet; buried in sand: heavy/bullet/exploding; buried in dirt: heavy/bullet/exploding/growing; underwater: any but the water ball; high pillar: a precision shot, no special ball needed" },
    { id = "ballSet",    label = "Balls",        type = "select", options = Params.BALL_SETS, default = "auto",
      hint = "auto: standard, plus the gate's ball unless a chest holds it" },

    { group = "Chests" },
    { id = "chests",     label = "Chests",       type = "slider", min = 0, max = 4, step = 1, default = 1,
      hint = "placed off the main route (side branches, dead ends, ledges)" },
    { id = "chestContent", label = "Content",    type = "select", options = Params.CHEST_CONTENT, default = "gate ball",
      hint = "gate ball: the first chest holds the ball needed for the gate (the level can't be finished without it); random: decided when opened" },

    { group = "Bot", regen = false },
    { id = "botBall",    label = "Bot ball",     type = "select", options = Params.BOT_BALLS, default = "auto", regen = false },
    { id = "botAngles",  label = "Angles",       type = "slider", min = 6, max = 36, step = 2, default = 16, regen = false },
    { id = "botPowers",  label = "Powers",       type = "slider", min = 2, max = 8, step = 1, default = 4, regen = false },
    { id = "botBeam",    label = "Beam width",   type = "slider", min = 1, max = 8, step = 1, default = 3, regen = false },
    { id = "botMaxShots", label = "Max shots",   type = "slider", min = 1, max = 10, step = 1, default = 6, regen = false },
}

function Params.defaults()
    local p = {}
    for _, def in ipairs(Params.SCHEMA) do
        if def.id then p[def.id] = def.default end
    end
    return p
end

-- Apply command line overrides: --seed N, --arch NAME, --set name=value
function Params.applyArgs(p, args)
    for i, a in ipairs(args or {}) do
        local v = args[i + 1]
        if a == "--seed" and v then p.seed = tonumber(v) or p.seed
        elseif a == "--arch" and v then p.archetype = v
        elseif a == "--set" and v then
            local key, value = v:match("^([%w]+)=(.+)$")
            if key then
                if value == "true" then value = true
                elseif value == "false" then value = false
                else value = tonumber(value) or value end
                p[key] = value
            end
        end
    end
    return p
end

function Params.byId(id)
    for _, def in ipairs(Params.SCHEMA) do
        if def.id == id then return def end
    end
end

return Params
