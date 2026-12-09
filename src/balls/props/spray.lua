-- src/balls/props/spray.lua - Property "spray" (the spraying ball = standard +
-- spray): sprays behind it in flight what it last touched - sand from a
-- bunker, earth, water from a pond, snow, mud, lava (sand till it touched
-- any of them); the ball shows the colour of what it will spray. The
-- sandbox's key still cycles the materials (cycleMaterial).

local BaseBall = require("src.balls.ball_base")
local CellTypes = require("src.cell_types")
local Cell = require("cell")

local SprayingBall = {}


-- Available material types for spraying
SprayingBall.MATERIALS = {
    CellTypes.TYPES.SAND,
    CellTypes.TYPES.WATER,
    CellTypes.TYPES.DIRT,
    CellTypes.TYPES.STONE,
    CellTypes.TYPES.FIRE
}

-- Material names for display
SprayingBall.MATERIAL_NAMES = {
    [CellTypes.TYPES.SAND] = "SAND",
    [CellTypes.TYPES.WATER] = "WATER",
    [CellTypes.TYPES.DIRT] = "DIRT",
    [CellTypes.TYPES.STONE] = "STONE",
    [CellTypes.TYPES.FIRE] = "FIRE"
}

-- Special mode for random material selection
SprayingBall.RANDOM_MODE = "RANDOM"

-- What it picks up from what it touches (a fixture's kind: src/collision.lua)
SprayingBall.PICKS = {
    sand = CellTypes.TYPES.SAND, dirt = CellTypes.TYPES.DIRT, turf = CellTypes.TYPES.DIRT,
    snow = CellTypes.TYPES.SNOW, mud = CellTypes.TYPES.MUD, water = CellTypes.TYPES.WATER,
}
function SprayingBall.touched(ball, kind)
    local t = SprayingBall.PICKS[kind]
    if t then ball.sprayNext = t end
end

-- Override methods to provide spraying ball behavior



-- Cycle to the next material type
function SprayingBall:cycleMaterial()
    if self.materialMode == SprayingBall.RANDOM_MODE then
        -- If in random mode, switch to the first material
        self.materialMode = nil
        self.currentMaterialIndex = 1
        self.currentMaterial = SprayingBall.MATERIALS[self.currentMaterialIndex]
    else
        -- Cycle to the next material, or to random mode if at the end
        self.currentMaterialIndex = self.currentMaterialIndex + 1
        if self.currentMaterialIndex > #SprayingBall.MATERIALS then
            -- Switch to random mode
            self.materialMode = SprayingBall.RANDOM_MODE
            self.currentMaterialIndex = nil
            self.currentMaterial = nil
        else
            self.currentMaterial = SprayingBall.MATERIALS[self.currentMaterialIndex]
        end
    end
    
    print("Switched to " .. (self.materialMode or SprayingBall.MATERIAL_NAMES[self.currentMaterial]) .. " spraying mode")
end

-- Select a random material
function SprayingBall:selectRandomMaterial()
    local randomIndex = math.random(1, #SprayingBall.MATERIALS)
    return SprayingBall.MATERIALS[randomIndex]
end

-- Override update method to add spraying functionality
function SprayingBall:update(dt)
    -- Call parent update method first
    local isStopped = self._spray_update(self, dt)
    -- in water or lava: that is what it picks up
    if (self.waterFraction or 0) > 0.3 then self.sprayNext = CellTypes.TYPES.WATER end
    if self.inLava then self.sprayNext = CellTypes.TYPES.LAVA end
    -- at rest it shows (and will spray) what it last touched
    if isStopped and self.sprayNext and self.materialMode ~= SprayingBall.RANDOM_MODE then
        self.currentMaterial = self.sprayNext
    end
    
    -- If the ball was moving but is now stopped, and we're in random mode, select a new random material
    if isStopped and self.isLaunched and self.materialMode == SprayingBall.RANDOM_MODE then
        -- Only select a new material if the ball was previously moving (isLaunched is true)
        -- and has now stopped
        self.currentMaterial = self:selectRandomMaterial()
        print("Ball stopped, new random material selected: " .. SprayingBall.MATERIAL_NAMES[self.currentMaterial])
        
        -- Reset isLaunched flag so we don't keep selecting new materials while stopped
        self.isLaunched = false
    end
    
    -- Only spray when the ball is moving
    if not isStopped and self.isLaunched then
        -- Get ball velocity
        local vx, vy = self.body:getLinearVelocity()
        local speed = math.sqrt(vx*vx + vy*vy)
        
        -- Only spray if the ball is moving fast enough
        if speed > 50 then
            -- Update spray timer
            self.sprayTimer = self.sprayTimer + dt
            
            -- Spray sand at regular intervals
            if self.sprayTimer >= self.sprayInterval then
                self.sprayTimer = 0
                
                -- Calculate spray direction (opposite to movement direction)
                local dirX = -vx / speed
                local dirY = -vy / speed
                
                -- Get ball position
                local ballX, ballY = self.body:getPosition()
                
                -- Get the level from the game
                local Game = require("src.game")
                local level = Game.level
                
                -- Get grid coordinates
                local gridX, gridY = level:getGridCoordinates(ballX, ballY)
                
                -- Spray sand particles
                self:spraySand(gridX, gridY, dirX, dirY, speed)
            end
        end
    end
    
    return isStopped
end

-- Spray material particles in the specified direction
function SprayingBall:spraySand(gridX, gridY, dirX, dirY, speed)
    -- Get the level from the game
    local Game = require("src.game")
    local level = Game.level
    if not level then return end
    
    -- Use the current material (which is already selected for the entire flight)
    local materialType = self.currentMaterial
    
    -- Spray multiple material cells
    for i = 1, self.sprayRate * math.max(1, require("src.balls.props").count(self, "spray")) do
        -- Calculate spray position (slightly behind the ball in the opposite direction of movement)
        local offsetX = math.random(-self.sprayRadius, self.sprayRadius)
        local offsetY = math.random(-self.sprayRadius, self.sprayRadius)
        
        -- Add directional bias (opposite to movement)
        -- Place cells further away from the ball to avoid immediate collisions
        local sprayX = gridX + math.floor(dirX * 4) + offsetX
        local sprayY = gridY + math.floor(dirY * 4) + offsetY
        
        -- Check if the position is valid and empty
        if sprayX >= 0 and sprayX < level.width and sprayY >= 0 and sprayY < level.height then
            if level:getCellType(sprayX, sprayY) == CellTypes.TYPES.EMPTY then
                -- Special handling for fire
                if materialType == CellTypes.TYPES.FIRE then
                    -- Use the Fire module to create fire properly
                    local Fire = require("src.fire")
                    Fire.createFire(level, sprayX, sprayY)
                else
                    -- Create a normal cell of the current material type
                    level:setCellType(sprayX, sprayY, materialType)
                end
            end
        end
    end
end

-- Override physics properties






-- Constructor (modified to override physics properties)
-- Turn an existing ball (any body) into this kind
function SprayingBall.apply(self)
    
    -- Add spraying ball specific properties
    self.sprayTimer = 0
    self.sprayInterval = 0.03 -- Spray more frequently (was 0.05)
    self.sprayRadius = 2 -- Increased radius of spray (was 1)
    self.sprayRate = 5 -- Increased number of particles per spray (was 3)
    
    -- Initialize material properties
    self.currentMaterialIndex = 1 -- Start with first material (SAND)
    self.currentMaterial = SprayingBall.MATERIALS[self.currentMaterialIndex]
    self.materialMode = nil -- Not in random mode initially
    
    -- (its mass, friction and bounce are its material's)
    return self
end

-- Override shoot method to handle random material selection on shoot
function SprayingBall:shoot(direction, power)
    -- what it last touched, for the whole flight
    if self.sprayNext and self.materialMode ~= SprayingBall.RANDOM_MODE then self.currentMaterial = self.sprayNext end
    -- If in random mode, select a random material for this shot
    if self.materialMode == SprayingBall.RANDOM_MODE then
        self.currentMaterial = self:selectRandomMaterial()
        print("Random material selected: " .. SprayingBall.MATERIAL_NAMES[self.currentMaterial])
    end
    
    -- Call parent method
    self._spray_shoot(self, direction, power)
end

return SprayingBall
