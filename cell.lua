-- cell.lua - Cell implementation with cellular automata behavior

local CellTypes = require("src.cell_types")
local Sand = require("src.sand")
local Water = require("src.water")
local Stone = require("src.stone")
local Lava = require("src.lava")
local Gold = require("src.gold")
local Dirt = require("dirt") -- Use dirt.lua from root directory

local Cell = {}
Cell.__index = Cell

-- Import cell types and properties from CellTypes module
Cell.TYPES = CellTypes.TYPES
Cell.SIZE = CellTypes.SIZE
local COLORS = CellTypes.COLORS

function Cell.new(world, x, y, type)
    local self = setmetatable({}, Cell)
    
    self.x = x
    self.y = y
    self.type = type or Cell.TYPES.EMPTY
    
    -- Visual sand properties
    self.visualX = x * Cell.SIZE  -- Actual pixel position for visual sand
    self.visualY = y * Cell.SIZE
    self.velocityX = 0
    self.velocityY = 0
    self.lifetime = 0
    self.maxLifetime = 6.0  -- Visual sand has enough time to arc and land
    self.alpha = 1.0        -- For fade out effect
    
    -- Flag to indicate if this dirt cell should be rendered as grass
    -- This will be set when the level is loaded
    self.hasGrass = false
    
    -- Color variation (unique to each cell)
    -- Deterministic pseudo-random value from the coordinates, so the same cell
    -- always gets the same brightness. Computed from a hash instead of reseeding
    -- math.random, which was slow and reset the global RNG on every new cell.
    local h = math.sin(x * 12.9898 + y * 78.233) * 43758.5453
    local brightnessVariation = 0.95 + 0.2 * (h - math.floor(h))
    
    self.colorVariation = {
        -- Same variation for all RGB components to maintain the same hue
        r = brightnessVariation,
        g = brightnessVariation,
        b = brightnessVariation
    }
    
    -- Physics body for stone and temp_stone only
    self.body = nil
    self.shape = nil
    self.fixture = nil
    self.hasPhysicsBody = false
    
    -- Create physics bodies for stone and dirt (always need bodies)
    -- Sand and water bodies are created dynamically based on surface detection
    if self.type == Cell.TYPES.STONE or self.type == Cell.TYPES.DIRT or self.type == Cell.TYPES.ICE
       or self.type == Cell.TYPES.GOLD or self.type == Cell.TYPES.GLASS or self.type == Cell.TYPES.TURF
       or self.type == Cell.TYPES.MUD or self.type == Cell.TYPES.PIPE or self.type == Cell.TYPES.SALT or self.type == Cell.TYPES.SNOW
       or self.type == Cell.TYPES.BEAM then
        self:createPhysics(world)
    elseif self.type == Cell.TYPES.SAND or self.type == Cell.TYPES.WATER or self.type == Cell.TYPES.SPRAY_WATER then
        -- Skip body creation initially - will be created dynamically
        self:createPhysics(world, true)
    end
    
    return self
end

-- skipBody: don't create a body now. The level gives sand, water, stone, dirt
-- and ice cells a body only where something can touch them (see
-- Level:updatePhysicsBodies).
function Cell:createPhysics(world, skipBody)
    local t = self.type
    if skipBody and (t == Cell.TYPES.STONE or t == Cell.TYPES.DIRT or t == Cell.TYPES.ICE or t == Cell.TYPES.GOLD
                     or t == Cell.TYPES.GLASS or t == Cell.TYPES.TURF or t == Cell.TYPES.MUD
                     or t == Cell.TYPES.PIPE or t == Cell.TYPES.SALT or t == Cell.TYPES.SNOW
                     or t == Cell.TYPES.BEAM) then
        self.body, self.shape, self.fixture = nil, nil, nil
        self.hasPhysicsBody = false
        return
    end

    -- Create physics body based on cell type
    if self.type == Cell.TYPES.STONE then
        Stone.createPhysics(self, world)
    elseif self.type == Cell.TYPES.GOLD then
        Stone.createPhysics(self, world) -- gold ore is as hard as stone,
        self.fixture:setUserData("gold") -- but the bullet ball drills it
    elseif self.type == Cell.TYPES.SALT then
        Stone.createPhysics(self, world) -- rock salt: hard, water dissolves it (src/salt.lua)
        self.fixture:setUserData("salt")
        self.fixture:setFriction(0.4)
    elseif self.type == Cell.TYPES.SNOW then
        Stone.createPhysics(self, world) -- snow: soft, deadens the ball (src/snow.lua)
        self.fixture:setUserData("snow")
        self.fixture:setFriction(0.9)
        self.fixture:setRestitution(0)
    elseif self.type == Cell.TYPES.BEAM then
        Stone.createPhysics(self, world) -- timber: solid, it burns (src/beam.lua)
        self.fixture:setUserData("beam")
        self.fixture:setFriction(0.6)
        self.fixture:setRestitution(0.2)
    elseif self.type == Cell.TYPES.PIPE then
        Stone.createPhysics(self, world) -- an old pipe: hard like stone
        self.fixture:setUserData("stone")
    elseif self.type == Cell.TYPES.MUD then
        Stone.createPhysics(self, world) -- mud: the ball plugs in it (src/mud.lua)
        self.fixture:setUserData("mud")
        self.fixture:setFriction(1.0)
        self.fixture:setRestitution(0)
    elseif self.type == Cell.TYPES.TURF then
        Stone.createPhysics(self, world) -- fairway: lands dead, rolls true
        self.fixture:setUserData("turf")
        self.fixture:setFriction(0.3)
        self.fixture:setRestitution(0.05)
    elseif self.type == Cell.TYPES.GLASS then
        Stone.createPhysics(self, world) -- glass: hard, smooth, brittle (src/glass.lua)
        self.fixture:setUserData("glass")
        self.fixture:setFriction(0.15)
    elseif self.type == Cell.TYPES.SAND then
        Sand.createPhysics(self, world, skipBody)
    elseif self.type == Cell.TYPES.WATER or self.type == Cell.TYPES.SPRAY_WATER then
        Water.createPhysics(self, world, skipBody)
    elseif self.type == Cell.TYPES.DIRT then
        Dirt.createPhysics(self, world)
    elseif self.type == Cell.TYPES.ICE then
        -- ICE: static like stone but extremely slippery
        self.body = love.physics.newBody(world, self.x * self.SIZE + self.SIZE/2, self.y * self.SIZE + self.SIZE/2, "static")
        self.shape = love.physics.newRectangleShape(self.SIZE, self.SIZE)
        self.fixture = love.physics.newFixture(self.body, self.shape)
        self.fixture:setFriction(0.02)    -- Nearly frictionless
        self.fixture:setRestitution(0.5)  -- Slight bounce
        self.fixture:setUserData("ice")  -- Treated as ice for collision (breakable)
        self.hasPhysicsBody = true
    end
end

function Cell:draw(debug)
    if self.type == Cell.TYPES.EMPTY then
        -- Only draw empty cells in debug mode
        if debug then
            love.graphics.setColor(0.2, 0.2, 0.2, 0.2)
            love.graphics.rectangle("line", self.x * Cell.SIZE, self.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        end
        return
    end
    
    if self.type == Cell.TYPES.VISUAL_SAND or self.type == Cell.TYPES.VISUAL_DIRT then
        -- Draw visual particles at their actual position with alpha for fade out
        local color = COLORS[self.type]
        -- Apply color variation
        love.graphics.setColor(
            color[1] * self.colorVariation.r, 
            color[2] * self.colorVariation.g, 
            color[3] * self.colorVariation.b, 
            self.alpha
        )
        love.graphics.rectangle("fill", self.visualX, self.visualY, Cell.SIZE, Cell.SIZE)
        
        -- Draw debug info for visual particles
        if debug then
            love.graphics.setColor(1, 0, 0, self.alpha)
            love.graphics.rectangle("line", self.visualX, self.visualY, Cell.SIZE, Cell.SIZE)
        end
    else
        -- Draw regular cells
        local color = COLORS[self.type]
        -- Apply color variation
        love.graphics.setColor(
            color[1] * self.colorVariation.r, 
            color[2] * self.colorVariation.g, 
            color[3] * self.colorVariation.b, 
            color[4]
        )
        
        -- All cells except win holes are drawn here
        -- Win holes are drawn in the renderer.lua file
        if self.type ~= Cell.TYPES.WIN_HOLE then
            love.graphics.rectangle("fill", self.x * Cell.SIZE, self.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        end
        
        -- Draw cell type indicators only in debug mode
        if debug then
            if self.type == Cell.TYPES.SAND then
                love.graphics.setColor(0, 0, 1, 1) -- Blue
                love.graphics.circle("fill", self.x * Cell.SIZE + Cell.SIZE/2, self.y * Cell.SIZE + Cell.SIZE/2, 2)
            elseif self.type == Cell.TYPES.STONE then
                love.graphics.setColor(1, 0, 0, 1) -- Red
                love.graphics.circle("fill", self.x * Cell.SIZE + Cell.SIZE/2, self.y * Cell.SIZE + Cell.SIZE/2, 2)
            elseif self.type == Cell.TYPES.WATER then
                love.graphics.setColor(0, 1, 1, 1) -- Cyan
                love.graphics.circle("fill", self.x * Cell.SIZE + Cell.SIZE/2, self.y * Cell.SIZE + Cell.SIZE/2, 2)
            elseif self.type == Cell.TYPES.DIRT then
                love.graphics.setColor(0.8, 0.4, 0, 1) -- Orange
                love.graphics.circle("fill", self.x * Cell.SIZE + Cell.SIZE/2, self.y * Cell.SIZE + Cell.SIZE/2, 2)
            elseif self.type == Cell.TYPES.WIN_HOLE then
                love.graphics.setColor(0, 1, 0, 1) -- Green
                love.graphics.circle("fill", self.x * Cell.SIZE + Cell.SIZE/2, self.y * Cell.SIZE + Cell.SIZE/2, 2)
            end
        end
        
        -- Draw cell coordinates in debug mode
        if debug then
            love.graphics.setColor(1, 1, 1, 0.5)
            love.graphics.rectangle("line", self.x * Cell.SIZE, self.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
            
            -- Draw coordinates in tiny font
            love.graphics.setColor(1, 1, 1, 0.7)
            local coordText = self.x .. "," .. self.y
            love.graphics.print(coordText, self.x * Cell.SIZE + 1, self.y * Cell.SIZE + 1, 0, 0.4, 0.4)
        end
    end
end

-- Cache for faster lookups
local EMPTY = CellTypes.TYPES.EMPTY
local SAND = CellTypes.TYPES.SAND
local STONE = CellTypes.TYPES.STONE
local VISUAL_SAND = CellTypes.TYPES.VISUAL_SAND
local VISUAL_DIRT = CellTypes.TYPES.VISUAL_DIRT
local WATER = CellTypes.TYPES.WATER
local SPRAY_WATER = CellTypes.TYPES.SPRAY_WATER
local DIRT = CellTypes.TYPES.DIRT
local WIN_HOLE = CellTypes.TYPES.WIN_HOLE
local LAVA = CellTypes.TYPES.LAVA
local NUGGET = CellTypes.TYPES.NUGGET
local GLASS = CellTypes.TYPES.GLASS
local TURF = CellTypes.TYPES.TURF
local MUD = CellTypes.TYPES.MUD
local PIPE = CellTypes.TYPES.PIPE
local GAS = CellTypes.TYPES.GAS
local SALT = CellTypes.TYPES.SALT
local SNOW = CellTypes.TYPES.SNOW
local BEAM = CellTypes.TYPES.BEAM
local POWDER = CellTypes.TYPES.POWDER

function Cell:update(dt, level)
    local cellType = self.type
    
    -- Fast return for static cells (dirt is static but can displace water)
    if cellType == EMPTY or cellType == STONE or cellType == GLASS or cellType == TURF or cellType == MUD or cellType == PIPE
       or cellType == SALT or cellType == SNOW or cellType == BEAM then
        return false -- No update needed for empty, stone or glass cells
    end
    
    -- Handle dirt
    if cellType == DIRT then
        return Dirt.update(self, dt, level)
    end
    
    if cellType == LAVA then
        return Lava.update(self, dt, level)
    end
    if cellType == GAS then
        return require("src.gas").update(self, dt, level)
    end
    if cellType == NUGGET then
        return Gold.updateNugget(self, dt, level)
    end
    if cellType == POWDER then
        return require("src.powder").update(self, dt, level)
    end

    -- Handle water (SPRAY_WATER flows identically to WATER)
    if cellType == WATER or cellType == SPRAY_WATER then
        return Water.update(self, dt, level)
    end
    
    -- Handle visual flying sand and dirt
    if cellType == VISUAL_SAND then
        return Sand.updateVisual(self, dt, level)
    elseif cellType == VISUAL_DIRT then
        -- Use the same visual update logic as sand for dirt
        return Sand.updateVisual(self, dt, level)
    
    -- Handle regular sand (cellular automata)
    elseif cellType == SAND then
        return Sand.update(self, dt, level)
    end
    
    return false -- Cell didn't change
end

function Cell:destroy(world)
    if self.fixture and self.body then
        self.fixture:destroy()
        self.body:destroy()
        self.fixture = nil
        self.body = nil
    end
    self.shape = nil
    self.hasPhysicsBody = false
end

-- skipBody: for sand, water, stone, dirt and ice, don't create a physics body
-- now (the level decides which of those cells need one, see
-- Level:updatePhysicsBodies)
function Cell:setType(world, newType, skipBody)
    -- Change cell type
    if self.type == newType then
        return -- No change needed
    end
    
    -- Debug output for dirt cells removed
    
    -- Store old type for reference
    local oldType = self.type
    
    -- Destroy old physics if exists
    if self.fixture or self.body then
        -- Removed debug print
        self:destroy(world)
    end
    
    -- Set new type
    self.type = newType
    
    -- Create physics if needed
    if self.type == Cell.TYPES.STONE or self.type == Cell.TYPES.DIRT or self.type == Cell.TYPES.ICE
       or self.type == Cell.TYPES.GOLD or self.type == Cell.TYPES.GLASS or self.type == Cell.TYPES.TURF
       or self.type == Cell.TYPES.MUD or self.type == Cell.TYPES.PIPE or self.type == Cell.TYPES.SALT or self.type == Cell.TYPES.SNOW or self.type == Cell.TYPES.BEAM
       or self.type == Cell.TYPES.SAND or self.type == Cell.TYPES.WATER or self.type == Cell.TYPES.SPRAY_WATER then
        self:createPhysics(world, skipBody)
    end
    
    -- Initialize visual particle properties
    if self.type == Cell.TYPES.VISUAL_SAND or self.type == Cell.TYPES.VISUAL_DIRT then
        self.visualX = self.x * Cell.SIZE
        self.visualY = self.y * Cell.SIZE
        self.lifetime = 0
        self.alpha = 1.0
    end
    
    -- Force update the cell in the level's grid
    -- Debug output removed
end

-- Convert a sand cell to visual flying sand with initial velocity
function Cell:convertToVisualSand(velocityX, velocityY)
    -- Only convert sand cells
    if self.type ~= Cell.TYPES.SAND then
        -- Debug output removed
        return
    end
    
    -- Use the Sand module to convert to visual sand
    Sand.convertToVisual(self, velocityX, velocityY)
    
    -- Debug output removed
end

return Cell
