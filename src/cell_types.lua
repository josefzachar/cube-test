-- cell_types.lua - Cell types and properties for Square Golf

local CellTypes = {}

-- Cell types
CellTypes.TYPES = {
    EMPTY = 0,
    SAND = 1,
    STONE = 2,
    VISUAL_SAND = 3,  -- Visual effect for flying sand (no physics)
    WATER = 4,        -- Water that flows and has different physics properties
    DIRT = 5,         -- Dirt that doesn't fall but can be displaced like sand
    VISUAL_DIRT = 6,  -- Visual effect for flying dirt (no physics)
    FIRE = 7,         -- Fire that acts as an energy type
    SMOKE = 8,        -- Visual effect for smoke from fire
    WIN_HOLE = 9,     -- Win hole that makes the player win when the ball enters it
    ICE = 10,         -- Frozen water (static, slippery)
    SPRAY_WATER = 11, -- Water sprayed by WaterBall; flows like WATER but doesn't trigger ball floating
    LAVA = 12,        -- Slow liquid that eats sand/dirt and burns the ball (src/lava.lua)
    GOLD = 13,        -- Gold ore: hard as stone, explosions break it into nuggets (src/gold.lua)
    NUGGET = 14,      -- Loose gold: falls like sand, the ball picks it up for coins
    GLASS = 15,       -- Lava + sand: hard and smooth, but a heavy or fast ball shatters it (src/glass.lua)
    TURF = 16,        -- Fairway: mown grass on earth, the ball lands dead and rolls true (biome "course")
    MUD = 17,         -- Water + sand: the ball plugs in it (no bounce, no roll) and comes out weak (src/mud.lua)
    PIPE = 18,        -- An old irrigation pipe in the rock: hard, but a blast bursts it - water gushes out (src/golfcourse.lua)
    GAS = 19,         -- Bog gas: rises, gathers under ceilings, burns in a flash with small blasts (src/gas.lua)
    SALT = 20,        -- Rock salt: hard, but water dissolves it - water digs its way through (src/salt.lua)
    SNOW = 21,        -- Snow (the ice caves): soft, a fast ball ploughs in and is caught; heat melts it (src/snow.lua)
    BEAM = 23,        -- A wooden beam (props, supports): solid, but it burns away - what stood on it falls (src/beam.lua)
    POWDER = 22       -- Gunpowder: dark loose grains, a fuse - fire runs along it fast; wet it won't burn (src/powder.lua)
}

-- Colors
CellTypes.COLORS = {
    [CellTypes.TYPES.EMPTY] = {0.7, 0.8, 1.0, 1.0}, -- Bluish sky color
    [CellTypes.TYPES.SAND] = {0.9, 0.8, 0.5, 1}, -- Sand color
    [CellTypes.TYPES.STONE] = {0.5, 0.5, 0.5, 1}, -- Stone color
    [CellTypes.TYPES.VISUAL_SAND] = {1.0, 0.9, 0.6, 1}, -- Brighter sand for visual effect
    [CellTypes.TYPES.WATER] = {0.2, 0.4, 0.8, 0.8}, -- Blue with some transparency for water
    [CellTypes.TYPES.SPRAY_WATER] = {0.2, 0.4, 0.8, 0.8}, -- Same color as water (indistinguishable visually)
    [CellTypes.TYPES.DIRT] = {0.6, 0.4, 0.2, 1}, -- Brown for dirt
    [CellTypes.TYPES.VISUAL_DIRT] = {0.7, 0.5, 0.3, 1}, -- Brighter dirt for visual effect
    [CellTypes.TYPES.FIRE] = {1.0, 0.3, 0.1, 0.9}, -- Bright orange-red for fire with some transparency
    [CellTypes.TYPES.SMOKE] = {0.45, 0.45, 0.45, 0.55}, -- Medium dark gray smoke
    [CellTypes.TYPES.WIN_HOLE] = {0.0, 0.0, 0.0, 1.0}, -- Black for the win hole
    [CellTypes.TYPES.ICE] = {0.6, 0.9, 1.0, 1.0},       -- Light cyan for ice
    [CellTypes.TYPES.LAVA] = {1.0, 0.36, 0.06, 1.0},    -- Glowing orange (the renderer makes it flicker)
    [CellTypes.TYPES.GOLD] = {0.78, 0.62, 0.22, 1.0},   -- Gold ore in the rock (the renderer makes it glint)
    [CellTypes.TYPES.NUGGET] = {1.0, 0.84, 0.2, 1.0},   -- Bright gold
    [CellTypes.TYPES.GLASS] = {0.42, 0.78, 0.55, 0.62}, -- Bottle green, see-through (not ice's pale blue)
    [CellTypes.TYPES.TURF] = {0.3, 0.62, 0.24, 1.0},    -- Fairway green (the renderer mows stripes)
    [CellTypes.TYPES.MUD] = {0.34, 0.24, 0.14, 1.0},    -- Wet dark brown (the renderer adds wet glints)
    [CellTypes.TYPES.PIPE] = {0.42, 0.47, 0.5, 1.0},    -- Old galvanised steel (the renderer adds rivets and rust)
    [CellTypes.TYPES.GAS] = {0.72, 0.92, 0.38, 0.45},   -- A sickly yellow-green haze
    [CellTypes.TYPES.SALT] = {0.86, 0.76, 0.76, 1.0},   -- Pinkish rock salt (the renderer adds crystal glints)
    [CellTypes.TYPES.SNOW] = {0.92, 0.95, 1.0, 1.0},    -- Snow, a little blue in the shade
    [CellTypes.TYPES.POWDER] = {0.2, 0.19, 0.2, 1.0},    -- Gunpowder: near black grains (the renderer speckles them)
    [CellTypes.TYPES.BEAM] = {0.56, 0.37, 0.19, 1.0}     -- Timber: planks and joints (the renderer draws the grain)
}

-- Material properties for physics and displacement
CellTypes.PROPERTIES = {
    -- Snow: only its puffs use this (src/snow.lua)
    [CellTypes.TYPES.SNOW] = { velocityMultiplier = 0.6 },
    -- Glass: only its shards use this (src/glass.lua)
    [CellTypes.TYPES.GLASS] = { velocityMultiplier = 1.0 },
    [CellTypes.TYPES.SALT] = { velocityMultiplier = 1.0 },
    -- Sand properties
    [CellTypes.TYPES.SAND] = {
        -- Displacement properties
        displacementThreshold = 120,    -- How hard the ball must hit (into the sand) to dig a crater
                                        -- (was 50: a drop of half a cell dug the ball down to the rock)
        directHitThreshold = 120,       -- Speed threshold for direct hit conversion
        
        -- Crater size properties
        craterBaseRadius = 0.5,         -- Base radius for craters
        craterMaxRadius = 3.5,          -- Maximum additional radius
        craterSpeedDivisor = 150,       -- Divisor for speed to radius conversion
        
        -- Visual properties
        velocityMultiplier = 2.0        -- Multiplier for visual particle velocity
    },
    
    -- Dirt properties
    [CellTypes.TYPES.DIRT] = {
        -- Displacement properties
        -- (a plain fall of ~15 cells hits at ~430 px/s and must not dig in;
        -- a hard shot does, the heavy ball's factor 0.35 makes it easy)
        displacementThreshold = 550,    -- Speed threshold for creating craters
        directHitThreshold = 650,       -- Speed threshold for direct hit conversion
        
        -- Crater size properties
        craterBaseRadius = 0.3,         -- Base radius for craters
        craterMaxRadius = 0.7,          -- Maximum additional radius
        craterSpeedDivisor = 250,       -- Divisor for speed to radius conversion
        
        -- Visual properties
        velocityMultiplier = 1.2        -- Multiplier for visual particle velocity
    },
    
    -- Stone properties
    [CellTypes.TYPES.STONE] = {
        -- Displacement properties
        displacementThreshold = 300,    -- Speed threshold for creating craters
        directHitThreshold = 500,       -- Speed threshold for direct hit conversion
        
        -- Crater size properties
        craterBaseRadius = 0.2,         -- Base radius for craters
        craterMaxRadius = 0.5,          -- Maximum additional radius
        craterSpeedDivisor = 300,       -- Divisor for speed to radius conversion
        
        -- Visual properties
        velocityMultiplier = 0.8        -- Multiplier for visual particle velocity
    },

    -- Ice properties (breakable by heavy ball only, shatters back to water)
    [CellTypes.TYPES.ICE] = {
        -- Low thresholds so heavy ball (with 0.35 multiplier → effective ~52) easily triggers crater.
        -- Standard ball entering crater code is harmless — isHeavyBall guard prevents actual shattering.
        displacementThreshold = 150,
        directHitThreshold = 150,

        -- Crater size properties
        craterBaseRadius = 0.3,
        craterMaxRadius = 0.6,
        craterSpeedDivisor = 250,

        -- Visual properties
        velocityMultiplier = 0.5
    },
    
    -- Fire properties
    [CellTypes.TYPES.FIRE] = {
        -- Displacement properties
        displacementThreshold = 10,     -- Very low threshold - fire is easily displaced
        directHitThreshold = 20,        -- Very low threshold - fire is easily displaced
        
        -- Crater size properties
        craterBaseRadius = 0.1,         -- Small base radius
        craterMaxRadius = 0.2,          -- Small max radius
        craterSpeedDivisor = 500,       -- High divisor - small craters
        
        -- Visual properties
        velocityMultiplier = 3.0,       -- High multiplier - fire particles move fast
        
        -- Fire specific properties
        lifetime = 2.0,                 -- How long fire lasts in seconds before turning to smoke
        smokeRiseSpeed = 50,            -- How fast smoke rises
        smokeLifetime = 3.0,            -- How long smoke lasts before disappearing
        waterBoilRate = 0.8             -- Chance of boiling water per update
    }
}
-- the fairway digs out as the earth under it does (a shot knocks it out)
CellTypes.PROPERTIES[CellTypes.TYPES.TURF] = CellTypes.PROPERTIES[CellTypes.TYPES.DIRT]

-- Cell size (half the size of the ball)
CellTypes.SIZE = 10

return CellTypes
