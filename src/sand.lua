-- sand.lua - Sand cell behavior and utilities

local CellTypes = require("src.cell_types")
local SAND = CellTypes.TYPES.SAND
local EMPTY = CellTypes.TYPES.EMPTY
local WATER = CellTypes.TYPES.WATER
local VISUAL_SAND = CellTypes.TYPES.VISUAL_SAND

local Sand = {}

-- Add a pile of sand at the specified position
function Sand.createPile(level, x, y, width, height)
    -- Create a triangular pile of sand
    for py = 0, height - 1 do
        local rowWidth = math.floor(width * (1 - py / height))
        local startX = x - math.floor(rowWidth / 2)
        local endX = startX + rowWidth - 1
        
        for px = startX, endX do
            if px >= 0 and px < level.width and y - py >= 0 and py < level.height then
                level:setCellType(px, y - py, SAND)
            end
        end
    end
end

-- Create sand physics for a cell
function Sand.createPhysics(cell, world, skipBody)
    if skipBody then
        -- Don't create physics body for interior cells
        cell.body = nil
        cell.shape = nil
        cell.fixture = nil
        cell.hasPhysicsBody = false
        return
    end
    
    -- Sand cells are static but can be displaced
    cell.body = love.physics.newBody(world, cell.x * cell.SIZE + cell.SIZE/2, cell.y * cell.SIZE + cell.SIZE/2, "static")
    cell.shape = love.physics.newRectangleShape(cell.SIZE, cell.SIZE)
    cell.fixture = love.physics.newFixture(cell.body, cell.shape)
    cell.fixture:setUserData("sand")
    cell.hasPhysicsBody = true
    
    -- Make sand have less friction and higher restitution to be more easily displaced
    cell.fixture:setFriction(0.4)       -- Decreased from 0.8 to 0.4
    cell.fixture:setRestitution(0.15)   -- Increased from 0.05 to 0.15
end

-- Update sand cell behavior
-- Falling speed, in cells per step (Level.SIM_HZ steps a second): from
-- rest a grain needs ~18 steps (0.3 s, ~8 cells) to reach its top speed of
-- 40 cells (400 px) a second; in water it sinks at a third of that
Sand.FALL_START = 0.1
Sand.FALL_GRAVITY = 0.035
Sand.FALL_MAX = 0.67
Sand.SINK_MAX = 0.22

function Sand.update(cell, dt, level)
    -- Cache level properties
    local levelHeight = level.height
    local levelWidth = level.width
    local x, y = cell.x, cell.y
    
    -- Early return if at bottom of level
    if y >= levelHeight - 1 then
        return false
    end
    
    -- Get cell types
    local cells = level.cells
    local belowRow = cells[y + 1]
    local belowType = belowRow[x].type
    
    -- Falling straight down (through air, or sinking through water): a
    -- grain picks up speed - it starts slowly and falls faster and faster up
    -- to a top speed (it used to fall a whole cell every step from the
    -- start: a pile came down at once, like a curtain)
    if belowType == SAND then
        -- the grain under it is still falling: follow it (no sliding off
        -- sideways in mid-air, no gap opening while the column falls)
        local below = level.cells[y + 1][x]
        if below.fallSpeed then
            cell.fallSpeed = math.min(cell.fallSpeed or below.fallSpeed, below.fallSpeed)
            level:wakeRect(x, y, x, y)
            return false
        end
    end
    if belowType == EMPTY or belowType == WATER then
        -- each grain a little different (start, pull): grains that start
        -- together don't move in step - that drew falling sand as rows
        local v = cell.fallSpeed
        if not v then
            v = Sand.FALL_START * 4 * math.random()
            cell.fallAcc = math.random()
        end
        v = v + Sand.FALL_GRAVITY * (0.75 + math.random() * 0.5)
        local max = belowType == WATER and Sand.SINK_MAX or Sand.FALL_MAX
        if v > max then v = max end
        local acc = (cell.fallAcc or 0) + v
        if acc < 1 then
            cell.fallSpeed, cell.fallAcc = v, acc
            level:wakeRect(x, y, x, y) -- (still falling: stay awake)
            return false
        end
        level:setCellType(x, y, belowType)
        level:setCellType(x, y + 1, SAND)
        cell.fallSpeed, cell.fallAcc = nil, nil
        local dest = level.cells[y + 1][x]
        dest.fallSpeed, dest.fallAcc = v, acc - 1
        return true -- Cell changed
    end
    cell.fallSpeed, cell.fallAcc = nil, nil -- (landed)
    
    -- Check if we're at the edges
    local canCheckLeft = x > 0
    local canCheckRight = x < levelWidth - 1
    
    -- Get diagonal cell types
    local leftType = canCheckLeft and belowRow[x - 1].type
    local rightType = canCheckRight and belowRow[x + 1].type
    
    local leftEmpty = leftType == EMPTY
    local rightEmpty = rightType == EMPTY
    
    local leftWater = leftType == WATER
    local rightWater = rightType == WATER
    
    -- Handle empty spaces diagonally
    if (leftEmpty and rightEmpty) or (leftEmpty and rightWater) or (leftWater and rightEmpty) or (leftWater and rightWater) then
        -- Both diagonal spaces are empty or water, choose randomly
        if math.random() < 0.5 then
            -- Fall diagonally left
            if leftEmpty then
                level:setCellType(x, y, EMPTY)
                level:setCellType(x - 1, y + 1, SAND)
            else -- leftWater
                level:setCellType(x, y, WATER)
                level:setCellType(x - 1, y + 1, SAND)
            end
        else
            -- Fall diagonally right
            if rightEmpty then
                level:setCellType(x, y, EMPTY)
                level:setCellType(x + 1, y + 1, SAND)
            else -- rightWater
                level:setCellType(x, y, WATER)
                level:setCellType(x + 1, y + 1, SAND)
            end
        end
        
        return true -- Cell changed
    elseif leftEmpty then
        -- Fall diagonally left
        level:setCellType(x, y, EMPTY)
        level:setCellType(x - 1, y + 1, SAND)
        
        return true -- Cell changed
    elseif rightEmpty then
        -- Fall diagonally right
        level:setCellType(x, y, EMPTY)
        level:setCellType(x + 1, y + 1, SAND)
        
        return true -- Cell changed
    elseif leftWater then
        -- Fall diagonally left through water
        level:setCellType(x, y, WATER)
        level:setCellType(x - 1, y + 1, SAND)
        
        return true -- Cell changed
    elseif rightWater then
        -- Fall diagonally right through water
        level:setCellType(x, y, WATER)
        level:setCellType(x + 1, y + 1, SAND)
        
        return true -- Cell changed
    end
    
    return false -- Sand didn't move
end

-- Convert a sand cell to visual flying sand with initial velocity
function Sand.convertToVisual(cell, velocityX, velocityY)
    -- Change type to VISUAL_SAND
    cell.type = VISUAL_SAND
    
    -- Set initial velocity
    cell.velocityX = velocityX
    cell.velocityY = velocityY
    
    -- Initialize visual position
    cell.visualX = cell.x * cell.SIZE
    cell.visualY = cell.y * cell.SIZE
    
    -- Reset lifetime
    cell.lifetime = 0
    cell.alpha = 1.0
    
    -- Color variation is already set in Cell.new() and persists through type changes
    -- No need to copy it as it's already a property of the cell
end

-- Update visual sand behavior
function Sand.updateVisual(cell, dt, level)
    -- Update position based on velocity
    cell.visualX = cell.visualX + cell.velocityX * dt
    cell.visualY = cell.visualY + cell.velocityY * dt
    cell.velocityY = cell.velocityY + 500 * dt  -- Gravity
    
    -- Update lifetime and alpha
    cell.lifetime = cell.lifetime + dt
    cell.alpha = math.max(0, 1 - (cell.lifetime / cell.maxLifetime))
    
    -- Check if the visual sand should disappear
    if cell.lifetime >= cell.maxLifetime or
       cell.visualX < 0 or cell.visualX >= level.width * cell.SIZE or 
       cell.visualY < 0 or cell.visualY >= level.height * cell.SIZE then
        -- Remove the visual sand
        level:setCellType(cell.x, cell.y, EMPTY)
        return true -- Cell changed
    end
    
    return true -- Visual sand always changes (moves)
end

-- Ensure cell has a physics body
function Sand.ensurePhysicsBody(cell, world)
    if not cell.hasPhysicsBody then
        Sand.createPhysics(cell, world, false)
    end
end

-- Remove physics body from cell
function Sand.removePhysicsBody(cell)
    if cell.hasPhysicsBody then
        if cell.fixture then cell.fixture:destroy() end
        if cell.body then cell.body:destroy() end
        cell.body = nil
        cell.shape = nil
        cell.fixture = nil
        cell.hasPhysicsBody = false
    end
end

return Sand
