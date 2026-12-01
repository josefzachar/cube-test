-- level.lua - Level generation and management

local Cell = require("cell")
local CellTypes = require("src.cell_types")
local LevelGenerator = require("src.level_generator")
local Renderer = require("src.renderer")
local Updater = require("src.updater")
local Boulder = require("src.boulder")

local Sand = require("src.sand")
local Water = require("src.water")

local floor = math.floor

local EMPTY       = CellTypes.TYPES.EMPTY
local SAND        = CellTypes.TYPES.SAND
local WATER       = CellTypes.TYPES.WATER
local SPRAY_WATER = CellTypes.TYPES.SPRAY_WATER
local STONE       = CellTypes.TYPES.STONE
local DIRT        = CellTypes.TYPES.DIRT
local ICE         = CellTypes.TYPES.ICE

-- Side length (in cells) of a dirty-rect chunk
local CHUNK_SIZE = 32

local Level = {}
Level.__index = Level

function Level.new(world, width, height)
    local self = setmetatable({}, Level)
    
    self.world = world
    self.width = width
    self.height = height
    self.cells = {}
    self.visualSandCells = {} -- Array to store visual sand cells
    self.boulders = {} -- Array to store boulders
    self.barrels  = {} -- Array to store explosive barrels
    self.chests   = {} -- Treasure chests (src/chest.lua)
    
    -- Performance optimization variables
    self.ball = nil -- Reference to ball for proximity checks
    self.frameCount = 0 -- Frame counter (used to update each cell at most once per frame)

    -- Dirty-rect chunks (Noita-style): only cells near something that changed are
    -- simulated. Each chunk tracks the rectangle to simulate this frame (cur*), the
    -- rectangle collected for the next frame (next*) and the rectangle whose sand/water
    -- physics bodies must be re-evaluated (phys*). Empty rect = min > max.
    self.chunkSize = CHUNK_SIZE
    self:initChunks()

    -- Sand/water bodies released this frame, reused by cells that need one before
    -- being destroyed (moving a body is much cheaper than destroying + creating one).
    -- Flat lists of body, fixture, shape triples.
    self.spareBodies = { sand = {}, water = {} }

    -- Per-type sparse cell sets for fast renderer iteration (avoids scanning full grid)
    -- cellsByType[type][cell] = cell
    self.cellsByType = {}
    -- Flag: true when the static canvas (STONE/DIRT/ICE) must be rebuilt from scratch
    self.staticCanvasDirty = true
    -- Static cells changed since the canvas was built; repainted individually
    self.staticCanvasChanged = {}

    -- Performance profiling
    self.perfStats = {
        sandWaterUpdate = 0,
        visualSandUpdate = 0,
        bouldersUpdate = 0,
        physicsBodyManagement = 0,
        totalFrameTime = 0,
        activeClustersCount = 0,
        sandWaterCellsCount = 0,
        physicsBodyCount = 0,
    }
    
    -- Initialize empty grid
    for y = 0, height - 1 do
        self.cells[y] = {}
        for x = 0, width - 1 do
            self.cells[y][x] = Cell.new(world, x, y, Cell.TYPES.EMPTY)
        end
    end
    
    return self
end

-- Create the chunk grid with all rects empty
function Level:initChunks()
    local cs = self.chunkSize
    self.chunkCols = math.ceil(self.width / cs)
    self.chunkRows = math.ceil(self.height / cs)
    self.chunks = {}
    for cy = 0, self.chunkRows - 1 do
        for cx = 0, self.chunkCols - 1 do
            local x0, y0 = cx * cs, cy * cs
            self.chunks[cy * self.chunkCols + cx + 1] = {
                x0 = x0, y0 = y0,
                x1 = math.min(x0 + cs - 1, self.width - 1),
                y1 = math.min(y0 + cs - 1, self.height - 1),
                curMinX = 1, curMinY = 1, curMaxX = 0, curMaxY = 0,
                nextMinX = 1, nextMinY = 1, nextMaxX = 0, nextMaxY = 0,
                physMinX = 1, physMinY = 1, physMaxX = 0, physMaxY = 0,
            }
        end
    end
end

-- Mark the rectangle (x1,y1)-(x2,y2) for simulation next frame and for a
-- physics body re-check at the end of this frame
function Level:wakeRect(x1, y1, x2, y2)
    if x1 < 0 then x1 = 0 end
    if y1 < 0 then y1 = 0 end
    if x2 > self.width - 1 then x2 = self.width - 1 end
    if y2 > self.height - 1 then y2 = self.height - 1 end
    if x1 > x2 or y1 > y2 then return end

    local cs, cols, chunks = self.chunkSize, self.chunkCols, self.chunks
    for cy = floor(y1 / cs), floor(y2 / cs) do
        for cx = floor(x1 / cs), floor(x2 / cs) do
            local ch = chunks[cy * cols + cx + 1]
            local ax = x1 > ch.x0 and x1 or ch.x0
            local ay = y1 > ch.y0 and y1 or ch.y0
            local bx = x2 < ch.x1 and x2 or ch.x1
            local by = y2 < ch.y1 and y2 or ch.y1

            if ch.nextMinX > ch.nextMaxX then
                ch.nextMinX, ch.nextMinY, ch.nextMaxX, ch.nextMaxY = ax, ay, bx, by
            else
                if ax < ch.nextMinX then ch.nextMinX = ax end
                if ay < ch.nextMinY then ch.nextMinY = ay end
                if bx > ch.nextMaxX then ch.nextMaxX = bx end
                if by > ch.nextMaxY then ch.nextMaxY = by end
            end

            if ch.physMinX > ch.physMaxX then
                ch.physMinX, ch.physMinY, ch.physMaxX, ch.physMaxY = ax, ay, bx, by
            else
                if ax < ch.physMinX then ch.physMinX = ax end
                if ay < ch.physMinY then ch.physMinY = ay end
                if bx > ch.physMaxX then ch.physMaxX = bx end
                if by > ch.physMaxY then ch.physMaxY = by end
            end
        end
    end
end

-- Wake the whole level (after loading/generating a level)
function Level:wakeAll()
    self:wakeRect(0, 0, self.width - 1, self.height - 1)
end

-- Initialize grass flags for dirt cells
-- This should be called after the level is created and filled with content
function Level:initializeGrass()
    local EMPTY = Cell.TYPES.EMPTY
    local DIRT = Cell.TYPES.DIRT
    
    -- Loop through all cells
    for y = 0, self.height - 1 do
        for x = 0, self.width - 1 do
            -- Check if this is a dirt cell
            if self.cells[y][x].type == DIRT then
                -- Check if there's empty space above
                if y > 0 and self.cells[y-1][x].type == EMPTY then
                    -- Mark this dirt cell as having grass
                    self.cells[y][x].hasGrass = true
                end
            end
        end
    end
    -- Rebuild per-type sparse cell sets so the renderer is in sync
    self:initCellsByType()
end

-- Make sure everything settles after a level was built or loaded.
-- (Name kept for existing callers; with dirty-rect chunks this just wakes the level.)
function Level:activateFallingMaterialClusters()
    self:wakeAll()
end

function Level:update(dt, ball)
    -- Increment frame counter
    self.frameCount = self.frameCount + 1
    
    -- Store ball reference for proximity checks
    self.ball = ball
    
    local frameStartTime = love.timer.getTime()
    
    -- Update visual sand cells
    local startTime = love.timer.getTime()
    Updater.updateVisualSand(self, dt)
    self.perfStats.visualSandUpdate = love.timer.getTime() - startTime
    
    -- Update cells in dirty chunk rects
    startTime = love.timer.getTime()
    local simulated, activeChunks = Updater.updateCells(self, dt)
    self.perfStats.sandWaterUpdate = love.timer.getTime() - startTime
    self.perfStats.sandWaterCellsCount = simulated
    self.perfStats.activeClustersCount = activeChunks
    
    -- Create/remove sand and water physics bodies where cells changed or the ball moved
    startTime = love.timer.getTime()
    self:updatePhysicsBodies(ball)
    self.perfStats.physicsBodyManagement = love.timer.getTime() - startTime
    
    -- Update boulders
    startTime = love.timer.getTime()
    self:updateBoulders(dt)
    self:updateBarrels(dt)
    for _, chest in ipairs(self.chests) do chest:update(dt, ball, self) end
    self.perfStats.bouldersUpdate = love.timer.getTime() - startTime
    
    -- Calculate total frame time
    self.perfStats.totalFrameTime = love.timer.getTime() - frameStartTime
end

-- Update boulders
function Level:updateBoulders(dt)
    -- Update boulders
    if self.boulders then
        for _, boulder in ipairs(self.boulders) do
            boulder:update(dt)
            
            -- Check for boulder interaction with cells
            local boulderX, boulderY = boulder:getPosition()
            local gridX, gridY = self:getGridCoordinates(boulderX, boulderY)
            
            -- Check surrounding cells for water and sand
            for y = gridY - 2, gridY + 2 do
                for x = gridX - 2, gridX + 2 do
                    if x >= 0 and x < self.width and y >= 0 and y < self.height then
                        local cellType = self:getCellType(x, y)
                        
                        -- Check if boulder is colliding with this cell
                        if boulder:isCollidingWithCell(x, y, Cell.SIZE) then
                            if cellType == CellTypes.TYPES.WATER then
                                boulder:enterWater(x, y)
                            elseif cellType == CellTypes.TYPES.SAND then
                                boulder:enterSand(x, y)
                            end
                        else
                            -- If not colliding, check if we need to exit water/sand
                            if cellType == CellTypes.TYPES.WATER then
                                boulder:exitWater(x, y)
                            elseif cellType == CellTypes.TYPES.SAND then
                                boulder:exitSand(x, y)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Update barrels (identical pattern to updateBoulders)
function Level:updateBarrels(dt)
    if not self.barrels then return end
    for _, barrel in ipairs(self.barrels) do
        if not barrel.exploded then
            barrel:update(dt)

            -- Check surrounding cells for water and sand
            local bx, by = barrel:getPosition()
            local gridX, gridY = self:getGridCoordinates(bx, by)

            for y = gridY - 2, gridY + 2 do
                for x = gridX - 2, gridX + 2 do
                    if x >= 0 and x < self.width and y >= 0 and y < self.height then
                        local cellType = self:getCellType(x, y)
                        if barrel:isCollidingWithCell(x, y, Cell.SIZE) then
                            if cellType == CellTypes.TYPES.WATER then
                                barrel:enterWater(x, y)
                            elseif cellType == CellTypes.TYPES.SAND then
                                barrel:enterSand(x, y)
                            end
                        else
                            if cellType == CellTypes.TYPES.WATER then
                                barrel:exitWater(x, y)
                            elseif cellType == CellTypes.TYPES.SAND then
                                barrel:exitSand(x, y)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Sand and water cells only get a (static) physics body when something can touch
-- them: surface cells (next to empty space, or water for sand) and cells within
-- 12 cells of the ball. Returns true if the cell at (x, y) needs one.
local BODY_BALL_RADIUS_SQ = 12 * 12
local function wantsBody(level, x, y, t, ballGX, ballGY)
    if ballGX then
        local dx, dy = x - ballGX, y - ballGY
        if dx * dx + dy * dy <= BODY_BALL_RADIUS_SQ then return true end
    end
    if x == 0 or y == 0 or x == level.width - 1 or y == level.height - 1 then
        return true -- edge of map counts as surface
    end
    local cells = level.cells
    local sandCell = (t == SAND)
    for ny = y - 1, y + 1 do
        local row = cells[ny]
        for nx = x - 1, x + 1 do
            local nt = row[nx].type
            if nt == EMPTY or (sandCell and nt == WATER) then return true end
        end
    end
    return false
end

-- Detach a sand/water cell's body and keep it in the spare list of its kind
function Level:parkBody(cell, kind)
    local spare = self.spareBodies[kind]
    local n = #spare
    spare[n + 1], spare[n + 2], spare[n + 3] = cell.body, cell.fixture, cell.shape
    cell.body, cell.fixture, cell.shape = nil, nil, nil
    cell.hasPhysicsBody = false
end

-- Give a cell a body of the given kind, reusing a spare one when available
local function attachBody(level, cell, kind)
    local spare = level.spareBodies[kind]
    local n = #spare
    if n > 0 then
        cell.body, cell.fixture, cell.shape = spare[n - 2], spare[n - 1], spare[n]
        spare[n], spare[n - 1], spare[n - 2] = nil, nil, nil
        cell.body:setPosition(cell.x * Cell.SIZE + Cell.SIZE / 2, cell.y * Cell.SIZE + Cell.SIZE / 2)
        cell.hasPhysicsBody = true
    elseif kind == "sand" then
        Sand.ensurePhysicsBody(cell, level.world)
    else
        Water.ensurePhysicsBody(cell, level.world)
    end
end

-- Destroy spare bodies nobody reused
function Level:destroySpareBodies()
    for _, spare in pairs(self.spareBodies) do
        for i = #spare, 1, -3 do
            spare[i - 1]:destroy() -- fixture
            spare[i - 2]:destroy() -- body
            spare[i], spare[i - 1], spare[i - 2] = nil, nil, nil
        end
    end
end

-- Add or remove the body of one sand/water cell as needed
local function syncBody(level, cell, ballGX, ballGY)
    local t = cell.type
    local kind
    if t == SAND then
        kind = "sand"
    elseif t == WATER or t == SPRAY_WATER then
        kind = "water"
    else
        return
    end
    local want = wantsBody(level, cell.x, cell.y, t, ballGX, ballGY)
    if want and not cell.hasPhysicsBody then
        attachBody(level, cell, kind)
    elseif not want and cell.hasPhysicsBody then
        level:parkBody(cell, kind)
    end
end

local function syncBodiesInRect(level, x1, y1, x2, y2, ballGX, ballGY)
    if x1 < 0 then x1 = 0 end
    if y1 < 0 then y1 = 0 end
    if x2 > level.width - 1 then x2 = level.width - 1 end
    if y2 > level.height - 1 then y2 = level.height - 1 end
    local cells = level.cells
    for y = y1, y2 do
        local row = cells[y]
        for x = x1, x2 do
            local cell = row[x]
            local t = cell.type
            if t == SAND or t == WATER or t == SPRAY_WATER then
                syncBody(level, cell, ballGX, ballGY)
            end
        end
    end
end

-- Keep sand/water physics bodies in sync. Only looks at cells that changed this
-- frame (the chunks' phys rects) plus, when the ball has moved to another cell,
-- the area around its old and new position.
local BALL_RESYNC_FRAMES = 5
function Level:updatePhysicsBodies(ball)
    local ballGX, ballGY
    if ball and ball.body then
        ballGX, ballGY = self:getGridCoordinates(ball.body:getPosition())
    end

    -- Cells that changed (and their neighbours)
    for _, ch in ipairs(self.chunks) do
        if ch.physMinX <= ch.physMaxX then
            syncBodiesInRect(self, ch.physMinX, ch.physMinY, ch.physMaxX, ch.physMaxY, ballGX, ballGY)
            ch.physMinX, ch.physMinY, ch.physMaxX, ch.physMaxY = 1, 1, 0, 0
        end
    end

    -- Area around the ball when it has moved
    if ballGX and (ballGX ~= self.bodyBallGX or ballGY ~= self.bodyBallGY)
       and self.frameCount - (self.bodyBallFrame or -math.huge) >= BALL_RESYNC_FRAMES then
        local r = 13
        local oldX, oldY = self.bodyBallGX or ballGX, self.bodyBallGY or ballGY
        syncBodiesInRect(self,
            math.min(oldX, ballGX) - r, math.min(oldY, ballGY) - r,
            math.max(oldX, ballGX) + r, math.max(oldY, ballGY) + r,
            ballGX, ballGY)
        self.bodyBallGX, self.bodyBallGY = ballGX, ballGY
        self.bodyBallFrame = self.frameCount
    end

    self:destroySpareBodies()
end

-- Count sand/water cells that currently have a physics body (debug stats only)
function Level:countPhysicsBodies()
    local n = 0
    for _, t in ipairs({SAND, WATER, SPRAY_WATER}) do
        for cell in pairs(self.cellsByType[t] or {}) do
            if cell.hasPhysicsBody then n = n + 1 end
        end
    end
    return n
end

function Level:draw(debug, noCull)
    -- Delegate to the Renderer module
    Renderer.drawLevel(self, debug, noCull)
    
    -- Draw boulders
    if self.boulders then
        for _, boulder in ipairs(self.boulders) do
            boulder:draw(debug)
        end
    end

    -- Draw chests
    for _, chest in ipairs(self.chests) do chest:draw() end

    -- Draw barrels
    if self.barrels then
        for _, barrel in ipairs(self.barrels) do
            barrel:draw(debug)
        end
    end
end

-- Populate cellsByType from the current grid. Call once after a level is fully loaded.
function Level:initCellsByType()
    local EMPTY = Cell.TYPES.EMPTY
    self.cellsByType = {}
    for y = 0, self.height - 1 do
        for x = 0, self.width - 1 do
            local t = self.cells[y][x].type
            if t ~= EMPTY then
                if not self.cellsByType[t] then self.cellsByType[t] = {} end
                local cell = self.cells[y][x]
                self.cellsByType[t][cell] = cell
            end
        end
    end
    self.staticCanvasDirty = true
end

function Level:setCellType(x, y, type)
    -- Set cell type if within bounds
    if x >= 0 and x < self.width and y >= 0 and y < self.height then
        local cell = self.cells[y][x]
        local oldType = cell.type
        if oldType == type then return end

        -- Keep the sand/water body for reuse. This makes no Box2D calls, so it is
        -- safe inside collision callbacks while the world is locked.
        if cell.body and (oldType == SAND or oldType == WATER or oldType == SPRAY_WATER) then
            self:parkBody(cell, oldType == SAND and "sand" or "water")
        end

        -- Sand/water bodies are created by updatePhysicsBodies at the end of the
        -- frame, only where they are needed (surface or near the ball)
        cell:setType(self.world, type, true)

        -- The content that moved here must not be simulated again this frame
        cell.lastFrame = self.frameCount

        -- Maintain cellsByType sparse sets
        local cellsByType = self.cellsByType
        if oldType ~= EMPTY and cellsByType[oldType] then
            cellsByType[oldType][cell] = nil
        end
        if type ~= EMPTY then
            local bucket = cellsByType[type]
            if not bucket then bucket = {}; cellsByType[type] = bucket end
            bucket[cell] = cell
        end

        -- Static cells changed: repaint them on the static background canvas
        -- (unless a full rebuild is pending anyway)
        if (oldType == STONE or oldType == DIRT or oldType == ICE
            or type == STONE or type == DIRT or type == ICE)
           and not self.staticCanvasDirty then
            local changed = self.staticCanvasChanged
            changed[#changed + 1] = cell
        end

        -- Neighbours may now be able to move
        self:wakeRect(x - 1, y - 1, x + 1, y + 1)
    end
end

-- This function is no longer needed since we're using visual sand
-- The conversion is done directly in main.lua

function Level:getCellType(x, y)
    -- Get cell type if within bounds
    if x >= 0 and x < self.width and y >= 0 and y < self.height then
        return self.cells[y][x].type
    end
    return nil
end

function Level:createTestLevel()
    -- Clear all existing cells first
    self:clearAllCells()
    
    -- Create a simple test level with various elements
    LevelGenerator.createTestLevel(self)
end

-- Add a pile of sand at the specified position
function Level:addSandPile(x, y, width, height)
    -- Delegate to the LevelGenerator
    local Sand = require("src.sand")
    Sand.createPile(self, x, y, width, height)
end

-- Add a pool of water at the specified position
function Level:addWaterPool(x, y, width, height)
    -- Delegate to the LevelGenerator
    local Water = require("src.water")
    Water.createPool(self, x, y, width, height)
end

-- Add a dirt block at the specified position
function Level:addDirtBlock(x, y, width, height)
    -- Delegate to the LevelGenerator
    local Dirt = require("dirt") -- Use dirt.lua from root directory
    Dirt.createBlock(self, x, y, width, height)
end

-- Add a win hole at the specified position
function Level:addWinHole(x, y, width, height)
    -- Delegate to the WinHole module
    local WinHole = require("src.win_hole")
    WinHole.createWinHoleArea(self, x, y, width, height)
end

-- Add a large amount of sand for performance testing
function Level:addLotsOfSand(amount)
    -- Clear all existing cells first
    self:clearAllCells()
    
    -- Delegate to the LevelGenerator
    LevelGenerator.createSandTestLevel(self, amount)
end

-- Create a level for testing dirt and water interaction
function Level:createDirtWaterTestLevel()
    -- Clear all existing cells first
    self:clearAllCells()
    
    -- Delegate to the LevelGenerator
    LevelGenerator.createDirtWaterTestLevel(self)
end

-- Create a level with water for testing fluid dynamics
function Level:createWaterTestLevel()
    -- Clear all existing cells first
    self:clearAllCells()
    
    -- Delegate to the LevelGenerator
    LevelGenerator.createWaterTestLevel(self)
end

-- Clear all cells in the level, completely destroying and recreating them
function Level:clearAllCells()
    self:destroySpareBodies()

    -- First destroy all existing cells
    for y = 0, self.height - 1 do
        for x = 0, self.width - 1 do
            if self.cells[y] and self.cells[y][x] then
                -- Destroy the cell's physics body
                self.cells[y][x]:destroy(self.world)
            end
        end
    end
    
    -- Recreate all cells as empty
    for y = 0, self.height - 1 do
        self.cells[y] = {}
        for x = 0, self.width - 1 do
            self.cells[y][x] = Cell.new(self.world, x, y, Cell.TYPES.EMPTY)
        end
    end
    
    -- Clear visual sand cells
    self.visualSandCells = {}
    
    -- Clear boulders
    if self.boulders then
        for _, boulder in ipairs(self.boulders) do
            if boulder.body then
                boulder.body:destroy()
            end
        end
        self.boulders = {}
    end

    -- Clear barrels
    if self.barrels then
        for _, barrel in ipairs(self.barrels) do
            if barrel.body then
                barrel.body:destroy()
            end
        end
        self.barrels = {}
    end

    self.chests = {}
    
    -- Reset per-type sparse cell sets and invalidate static canvas
    self.cellsByType      = {}
    self.staticCanvasDirty = true
    
    -- Reset dirty rects
    self:initChunks()
    
    -- Force a garbage collection to clean up any lingering references
    collectgarbage("collect")
end

-- Create a procedural level with tunnels, dirt, stone, water ponds, and sand traps
-- difficulty: 1 = easy, 2 = medium, 3 = hard, 4 = expert, 5 = insane
function Level:createProceduralLevel(difficulty, startX, startY)
    -- Clear all existing cells first
    self:clearAllCells()

    -- Ensure physics-object tables exist before the generator runs
    self.boulders = self.boulders or {}
    self.barrels  = self.barrels  or {}

    -- Delegate to the LevelGenerator with the specified difficulty and start position
    LevelGenerator.createProceduralLevel(self, difficulty, startX, startY)
end

function Level:getWorldCoordinates(gridX, gridY)
    return gridX * Cell.SIZE + Cell.SIZE/2, gridY * Cell.SIZE + Cell.SIZE/2
end

function Level:getGridCoordinates(worldX, worldY)
    return math.floor(worldX / Cell.SIZE), math.floor(worldY / Cell.SIZE)
end

function Level:destroy()
    self:destroySpareBodies()

    -- Destroy all cells
    for y = 0, self.height - 1 do
        for x = 0, self.width - 1 do
            if self.cells[y] and self.cells[y][x] then
                self.cells[y][x]:destroy(self.world)
            end
        end
    end
    
    -- Destroy all boulders
    if self.boulders then
        for _, boulder in ipairs(self.boulders) do
            if boulder.body then
                boulder.body:destroy()
            end
        end
        self.boulders = {}
    end

    -- Destroy all barrels
    if self.barrels then
        for _, barrel in ipairs(self.barrels) do
            if barrel.body then
                barrel.body:destroy()
            end
        end
        self.barrels = {}
    end
end

return Level
