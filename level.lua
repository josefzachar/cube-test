-- level.lua - Level generation and management

local Cell = require("cell")
local Foliage = require("src.foliage")
local CellTypes = require("src.cell_types")
local LevelGenerator = require("src.level_generator")
local Renderer = require("src.renderer")
local Updater = require("src.updater")
local Boulder = require("src.boulder")

local Sand = require("src.sand")
local Water = require("src.water")

local floor = math.floor

local EMPTY       = CellTypes.TYPES.EMPTY
local SMOKE       = CellTypes.TYPES.SMOKE
local SAND        = CellTypes.TYPES.SAND
local WATER       = CellTypes.TYPES.WATER
local SPRAY_WATER = CellTypes.TYPES.SPRAY_WATER
local STONE       = CellTypes.TYPES.STONE
local DIRT        = CellTypes.TYPES.DIRT
local BEDROCK_TYPES = { [STONE] = true, [DIRT] = true } -- (the floor of the world: Level:setCellType)
local ICE         = CellTypes.TYPES.ICE
local GOLD        = CellTypes.TYPES.GOLD
local GLASS       = CellTypes.TYPES.GLASS
local TURF        = CellTypes.TYPES.TURF
local MUD         = CellTypes.TYPES.MUD
local PIPE        = CellTypes.TYPES.PIPE
local SALT        = CellTypes.TYPES.SALT
local SNOW        = CellTypes.TYPES.SNOW
local BEAM        = CellTypes.TYPES.BEAM

-- Side length (in cells) of a dirty-rect chunk
local CHUNK_SIZE = 32

local Level = {}
local Collapse = require("src.collapse")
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
    self.coins    = {} -- Coins to pick up (src/coins.lua)
    self.pendingBlasts = {} -- Explosions to apply to rigid bodies (see queueBlast)
    
    -- Performance optimization variables
    self.ball = nil -- Reference to ball for proximity checks
    self.frameCount = 0 -- Frame counter (used to update each cell at most once per frame)

    -- Dirty-rect chunks (Noita-style): only cells near something that changed are
    -- simulated. Each chunk tracks the rectangle to simulate this frame (cur*), the
    -- rectangle collected for the next frame (next*), the rectangle whose sand/water
    -- physics bodies must be re-evaluated (phys*) and the one whose stone/dirt/ice
    -- bodies must be (solid*; only when a cell became or stopped being solid).
    -- Empty rect = min > max.
    self.chunkSize = CHUNK_SIZE
    self:initChunks()

    -- Cell bodies released this frame, reused by cells of the same kind that need
    -- one before being destroyed (moving a body is much cheaper than destroying +
    -- creating one). Flat lists of body, fixture, shape triples.
    self.spareBodies = { sand = {}, water = {}, stone = {}, dirt = {}, ice = {}, gold = {}, glass = {}, turf = {}, mud = {}, pipe = {}, salt = {}, snow = {}, beam = {} }

    -- Per-type sparse cell sets for fast renderer iteration (avoids scanning full grid)
    -- cellsByType[type][cell] = cell
    self.cellsByType = {}
    self.typeCount = {} -- (how many cells of each type: cellsByType's sizes)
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
                solidMinX = 1, solidMinY = 1, solidMaxX = 0, solidMaxY = 0,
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

-- Wake the whole level (after loading/generating a level) and build the
-- terrain's physics bodies right away.
--
-- Building them now, before the ball, boulders and barrels exist, matters:
-- Box2D orders the two fixtures of a contact by proxy id, and for a square ball
-- sliding over the seams between cell boxes that order decides whether it
-- catches on a seam ("ghost collision"). With the terrain created first the ball
-- rolls the same as when every cell had a body from the moment it was set.
-- Must not be called from inside a Box2D callback (world locked).
function Level:wakeAll()
    self:wakeRect(0, 0, self.width - 1, self.height - 1)
    self:markSolidRect(0, 0, self.width - 1, self.height - 1)
    self:updatePhysicsBodies(nil)
end

-- Mark the rectangle for a stone/dirt/ice body re-check at the end of this frame
function Level:markSolidRect(x1, y1, x2, y2)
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
            if ch.solidMinX > ch.solidMaxX then
                ch.solidMinX, ch.solidMinY, ch.solidMaxX, ch.solidMaxY = ax, ay, bx, by
            else
                if ax < ch.solidMinX then ch.solidMinX = ax end
                if ay < ch.solidMinY then ch.solidMinY = ay end
                if bx > ch.solidMaxX then ch.solidMaxX = bx end
                if by > ch.solidMaxY then ch.solidMaxY = by end
            end
        end
    end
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

-- steps: how many cellular-automaton steps to run this frame (default 1).
-- The game runs the cells at a fixed Level.SIM_HZ (src/game_update.lua): one
-- step per drawn frame made sand and smoke twice as fast on a 120 Hz screen.
Level.SIM_HZ = 60

function Level:update(dt, ball, steps)
    steps = steps or 1
    
    -- Store ball reference for proximity checks
    self.ball = ball
    
    local frameStartTime = love.timer.getTime()
    
    -- Explosions cut into / push boulders (deferred: explosions can happen
    -- inside Box2D callbacks, where bodies can't be changed)
    local Perf = require("src.perf")
    local t = Perf.now()
    self:processBlasts()
    Perf.add("update.blasts", t)

    -- Update visual sand cells
    local startTime = love.timer.getTime()
    Updater.updateVisualSand(self, dt)
    self.perfStats.visualSandUpdate = love.timer.getTime() - startTime
    Perf.add("update.particles", startTime)
    
    -- Update cells in dirty chunk rects
    startTime = love.timer.getTime()
    local simulated, activeChunks = 0, 0
    for _ = 1, steps do
        self.frameCount = self.frameCount + 1
        local n, a = Updater.updateCells(self, 1 / Level.SIM_HZ)
        simulated, activeChunks = simulated + n, a
    end
    self.perfStats.sandWaterUpdate = love.timer.getTime() - startTime
    Perf.add("update.cells", startTime)
    self.perfStats.sandWaterCellsCount = simulated

    -- Glass, ice and snow that lost their hold fall
    t = Perf.now()
    Collapse.update(self)
    Perf.add("update.collapse", t)
    self.perfStats.activeClustersCount = activeChunks
    
    -- Create/remove sand and water physics bodies where cells changed or the ball moved
    startTime = love.timer.getTime()
    self:updatePhysicsBodies(ball)
    self.perfStats.physicsBodyManagement = love.timer.getTime() - startTime
    Perf.add("update.bodies", startTime)
    
    -- Update boulders
    startTime = love.timer.getTime()
    self:updateBoulders(dt)
    self:updateBarrels(dt)
    for _, chest in ipairs(self.chests) do chest:update(dt, ball, self) end
    self.perfStats.bouldersUpdate = love.timer.getTime() - startTime
    Perf.add("update.objects", startTime)
    
    -- Calculate total frame time
    self.perfStats.totalFrameTime = love.timer.getTime() - frameStartTime
end

-- An explosion at world position (x, y) with radius `radius` (px). Applied to
-- rigid bodies (boulders, barrels) at the start of the next Level:update.
function Level:queueBlast(x, y, radius)
    self.pendingBlasts[#self.pendingBlasts + 1] = { x = x, y = y, radius = radius }
end

-- Apply queued explosions: cut pixels out of boulders (pieces that break off
-- become boulders of their own), then push boulders and barrels away
function Level:processBlasts()
    local blasts = self.pendingBlasts
    if #blasts == 0 then return end
    self.pendingBlasts = {}
    for _, b in ipairs(blasts) do
        -- the blast's heat reaches the ball (it lights wood, a fuse;
        -- src/balls/status.lua) - it throws the ball out of its fire at once
        if self.ball then require("src.balls.status").blastHeat(self.ball, b.x, b.y, b.radius) end
        require("src.beam").blastBodies(self, b.x, b.y, b.radius) -- (timber in a falling piece catches)
        local kept = {}
        local Events = require("src.events")
        for _, boulder in ipairs(self.boulders) do
            local wasIntact = boulder.intact
            local pieces, gone = boulder:applyBlast(self, b.x, b.y, b.radius)
            if gone then Events.emit("boulder_destroyed")
            elseif #pieces > 0 then Events.emit("boulder_split")
            elseif wasIntact and not boulder.intact then Events.emit("boulder_chipped") end
            if not gone then kept[#kept + 1] = boulder end
            for _, piece in ipairs(pieces) do kept[#kept + 1] = piece end
        end
        self.boulders = kept
        for _, boulder in ipairs(self.boulders) do
            boulder:pushFromBlast(b.x, b.y, b.radius)
        end
        for _, cart in ipairs(self.carts or {}) do -- (the sunken course's golf carts)
            if cart.body and not cart.body:isDestroyed() then
                local x, y = cart.body:getPosition()
                local dx, dy = x - b.x, y - b.y
                local d = math.sqrt(dx * dx + dy * dy)
                local range = b.radius * Boulder.PUSH_RANGE
                if d < range and d > 0.001 then
                    local dv = (1 - d / range) * Boulder.PUSH_SPEED
                    local m = cart.body:getMass()
                    cart.body:applyLinearImpulse(dx / d * dv * m, (dy / d * dv - dv * 0.4) * m)
                    cart.body:applyAngularImpulse((dx > 0 and 1 or -1) * dv * m * 4)
                end
            end
        end
        for _, barrel in ipairs(self.barrels or {}) do
            if barrel.body and not barrel.exploded then
                local x, y = barrel.body:getPosition()
                local dx, dy = x - b.x, y - b.y
                local d = math.sqrt(dx * dx + dy * dy)
                local range = b.radius * Boulder.PUSH_RANGE
                if d < range and d > 0.001 then
                    local dv = (1 - d / range) * Boulder.PUSH_SPEED
                    local m = barrel.body:getMass()
                    barrel.body:applyLinearImpulse(dx / d * dv * m, (dy / d * dv - dv * 0.3) * m)
                end
            end
        end
    end
end

-- Update boulders
function Level:updateBoulders(dt)
    -- Update boulders
    if self.boulders then
        -- glass pieces that landed hard shatter (src/collapse.lua)
        local kept, shattered = {}, false
        for _, boulder in ipairs(self.boulders) do
            if boulder.pendingShatter and boulder.body then
                boulder:shatterAll(self)
                shattered = true
            elseif boulder.body or not boulder.destroyed then
                kept[#kept + 1] = boulder
            end
        end
        -- (a loose piece that fell out of the world's open bottom is gone)
        local floor = (self.height + 20) * CellTypes.SIZE
        for i = #kept, 1, -1 do
            local b = kept[i]
            if b.body and not b.body:isDestroyed() and select(2, b.body:getPosition()) > floor then
                b.body:destroy(); b.body = nil; b.destroyed = true
                table.remove(kept, i); shattered = true
            end
        end
        if shattered then self.boulders = kept end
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
        -- what the pieces lie in: lava melts glass, ice, salt and lifts them;
        -- a hard landing cracks ore into nuggets (src/piece_react.lua)
        require("src.piece_react").update(self, dt)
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

-- Body kind per cell type. Cells of these types only get a (static) physics
-- body when something can touch them; the rest of the terrain has none.
-- (Like Noita, which builds collision only where rigid bodies can reach.)
local BODY_KIND = {
    [SAND] = "sand", [WATER] = "water", [SPRAY_WATER] = "water",
    [STONE] = "stone", [DIRT] = "dirt", [ICE] = "ice", [GOLD] = "gold", [GLASS] = "glass", [TURF] = "turf", [MUD] = "mud", [PIPE] = "pipe", [SALT] = "salt", [SNOW] = "snow", [BEAM] = "beam",
}
-- cells drawn on the static background canvas (src/renderer.lua): changes
-- to them are repainted there
local STATIC_DRAWN = { [SAND] = true, [GLASS] = true, [STONE] = true, [DIRT] = true, [ICE] = true, [TURF] = true, [MUD] = true, [PIPE] = true, [SALT] = true, [SNOW] = true, [BEAM] = true }
local SOLID = { [STONE] = true, [DIRT] = true, [ICE] = true, [GOLD] = true, [GLASS] = true, [TURF] = true, [MUD] = true, [PIPE] = true, [SALT] = true, [SNOW] = true, [BEAM] = true }
local FLUID_KIND = { [SAND] = "sand", [WATER] = "water", [SPRAY_WATER] = "water" }
local SOLID_KIND = { [STONE] = "stone", [DIRT] = "dirt", [ICE] = "ice", [GOLD] = "gold", [GLASS] = "glass", [TURF] = "turf", [MUD] = "mud", [PIPE] = "pipe", [SALT] = "salt", [SNOW] = "snow", [BEAM] = "beam" }

-- Does the cell at (x, y) of type t need a body?
-- * cells within 12 cells of the ball (it can dig into sand / get buried)
-- * cells on the edge of the map
-- * sand/water: next to empty space (sand also next to water)
-- * stone/dirt/ice: next to anything that is not stone/dirt/ice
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
    if SOLID[t] then
        for ny = y - 1, y + 1 do
            local row = cells[ny]
            for nx = x - 1, x + 1 do
                if not SOLID[row[nx].type] then return true end
            end
        end
        return false
    end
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

-- Detach a cell's body and keep it in the spare list of its kind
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
    else
        cell:createPhysics(level.world, false)
    end
    cell.hasPhysicsBody = true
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

-- Smoothed terrain. The ball is a square and the rock is squares: a corner
-- that sticks out threw it off anywhere, a staircase was a row of teeth.
-- So the cells along the surface collide in the shape of the smoothed
-- surface (cut, never added to: the ball never stands on air):
-- * a floor going down in steps one cell high is a ramp: each step's top is
--   cut to the line from step to step (1:1 a diagonal, 1:4 a gentle slope -
--   up to 4 cells to a step);
-- * the edge of a ledge (a drop more than one cell deep), a ceiling's or an
--   overhang's corner: cut on the diagonal, a bevel.
-- The cells are still drawn square and are still cells to everything else:
-- the body sits where it did, only its fixture's shape changes. Only rock:
-- a cell's shape goes by the rock round it (sand moving next to it doesn't
-- reshape it). Sand stays square: it's dug and ploughed, not rolled on.
Level.SMOOTH_CORNERS = true
Level.RAMP_MAX = 4            -- cells to a one-cell step at most
local CS_ = Cell.SIZE
local cutShapes = {}
local function cutShape(key)
    local s = cutShapes[key]
    if s then return s end
    local h = CS_ / 2
    if key == "BL" then s = love.physics.newPolygonShape(-h, -h, h, -h, h, h)
    elseif key == "BR" then s = love.physics.newPolygonShape(-h, -h, h, -h, -h, h)
    elseif key == "" then s = love.physics.newRectangleShape(CS_, CS_)
    else
        local dL, dR = key:match("^F([%d%.]+),([%d%.]+)$")
        dL, dR = tonumber(dL), tonumber(dR)
        if dL >= CS_ - 0.01 then s = love.physics.newPolygonShape(-h, h, h, h, h, -h + dR)
        elseif dR >= CS_ - 0.01 then s = love.physics.newPolygonShape(-h, -h + dL, -h, h, h, h)
        else s = love.physics.newPolygonShape(-h, -h + dL, h, -h + dR, h, h, -h, h) end
    end
    cutShapes[key] = s
    return s
end
-- the shape a fixture has now (weak: fixtures are destroyed)
local fixtureCut = setmetatable({}, { __mode = "k" })

local function filledIn(cells, fills, cx, cy)
    local row = cells[cy]
    local c = row and row[cx]
    if not c then return true end -- (the map's edge)
    local ct = c.type
    return fills[ct] == true or (fills[ct] ~= nil and ct ~= WATER and ct ~= SPRAY_WATER)
end

-- A step down at cell c of row y (open towards -dir, the floor going on
-- towards +dir): how many cells its ramp takes
local function rampLength(cells, fills, c, y, dir)
    -- (not into a gap narrower than the ball: a hole one or two cells wide
    -- cut into a V held the ball on its two slopes, rocking for ever)
    local gap = 0
    for i = 1, 3 do
        if filledIn(cells, fills, c - dir * i, y) then break end
        gap = gap + 1
    end
    if gap < 3 then return 0 end
    -- (a drop deeper than one cell: a ledge's edge, a bevel)
    if not filledIn(cells, fills, c - dir, y + 1) then return 1 end
    local maxN = Level.RAMP_MAX
    local upper, drops = 0, false
    for i = 0, 2 * maxN - 1 do
        local x = c + dir * i
        if not filledIn(cells, fills, x, y) then drops = true; break end
        if filledIn(cells, fills, x, y - 1) then break end
        upper = upper + 1
    end
    if drops then upper = math.floor(upper / 2) end -- (a ledge between two steps: half each)
    local lower = 0
    for i = 1, maxN do
        local x = c - dir * i
        if not filledIn(cells, fills, x, y + 1) or filledIn(cells, fills, x, y) then break end
        lower = lower + 1
    end
    -- (a pit two cells wide or less below the step: not a staircase)
    if lower < 3 and lower < maxN then
        local x = c - dir * (lower + 1)
        if filledIn(cells, fills, x, y) then return 0 end
    end
    local n = math.min(upper, lower, maxN)
    return n < 1 and 1 or n
end

-- How deep a floor cell's top is cut at its left and right edge (px)
local function floorCut(cells, fills, x, y)
    local dL, dR = 0, 0
    for side = -1, 1, 2 do -- (a step down on the left, then on the right)
        for k = 0, Level.RAMP_MAX - 1 do
            local c = x + side * k
            if not filledIn(cells, fills, c, y) or filledIn(cells, fills, c, y - 1) then break end
            if not filledIn(cells, fills, c + side, y) then
                local n = rampLength(cells, fills, c, y, -side)
                if k < n then
                    local near, far = (n - k) / n * CS_, (n - k - 1) / n * CS_
                    if side < 0 then
                        dL, dR = math.max(dL, near), math.max(dR, far)
                    else
                        dR, dL = math.max(dR, near), math.max(dL, far)
                    end
                end
                break
            end
        end
    end
    return dL, dR
end

local function cornerCut(level, x, y, t)
    if not Level.SMOOTH_CORNERS then return "" end
    local cells = level.cells
    local fills = (t == SAND) and BODY_KIND or SOLID
    local up, down = filledIn(cells, fills, x, y - 1), filledIn(cells, fills, x, y + 1)
    if up == down then return "" end
    local left, right = filledIn(cells, fills, x - 1, y), filledIn(cells, fills, x + 1, y)
    if not up then
        if not left and not right then return "" end -- (a tip: src/collision.lua)
        local dL, dR = floorCut(cells, fills, x, y)
        if dL < 0.01 and dR < 0.01 then return "" end
        return string.format("F%.2f,%.2f", dL, dR)
    end
    if left == right then return "" end
    return left and "BR" or "BL"
end

-- Give the cell's body the fixture of the shape it should have. Not right
-- by the ball: a fixture made new inside it (a cell next to one it just
-- dug out) pushed it out anywhere - through the floor too. Those are done
-- when the ball has gone on (the ball's area is looked at again then).
local function reshapeBody(level, cell, ballGX, ballGY)
    if ballGX and math.abs(cell.x - ballGX) <= 2 and math.abs(cell.y - ballGY) <= 2 then return end
    local fix = cell.fixture
    if not fix or fix:isDestroyed() or fix:isSensor() then return end
    local code = cornerCut(level, cell.x, cell.y, cell.type)
    if (fixtureCut[fix] or "") == code then return end
    local ud, fr, rs, dens = fix:getUserData(), fix:getFriction(), fix:getRestitution(), fix:getDensity()
    local c1, c2, c3 = fix:getFilterData()
    fix:destroy()
    local shape = cutShape(code)
    fix = love.physics.newFixture(cell.body, shape, dens)
    fix:setUserData(ud); fix:setFriction(fr); fix:setRestitution(rs)
    fix:setFilterData(c1, c2, c3)
    fixtureCut[fix] = code
    cell.fixture, cell.shape = fix, shape
end

-- Add or remove the body of one cell as needed
local function syncBody(level, cell, ballGX, ballGY)
    local t = cell.type
    local kind = BODY_KIND[t]
    if not kind then return end
    local want = wantsBody(level, cell.x, cell.y, t, ballGX, ballGY)
    if want and not cell.hasPhysicsBody then
        attachBody(level, cell, kind)
        if SOLID_KIND[t] then reshapeBody(level, cell, ballGX, ballGY) end
    elseif not want and cell.hasPhysicsBody then
        level:parkBody(cell, kind)
    elseif want and SOLID_KIND[t] then
        reshapeBody(level, cell, ballGX, ballGY)
    end
end

-- kinds: which cell types to look at (BODY_KIND, FLUID_KIND or SOLID_KIND)
local function syncBodiesInRect(level, x1, y1, x2, y2, ballGX, ballGY, kinds)
    if x1 < 0 then x1 = 0 end
    if y1 < 0 then y1 = 0 end
    if x2 > level.width - 1 then x2 = level.width - 1 end
    if y2 > level.height - 1 then y2 = level.height - 1 end
    local cells = level.cells
    for y = y1, y2 do
        local row = cells[y]
        for x = x1, x2 do
            local cell = row[x]
            if kinds[cell.type] then
                syncBody(level, cell, ballGX, ballGY)
            end
        end
    end
end

-- Keep cell physics bodies in sync. Only looks at cells that changed this
-- frame (the chunks' phys and solid rects) plus, when the ball has moved to
-- another cell, the area around its old and new position.
-- Sand and water moving around never change whether a stone/dirt/ice cell is
-- exposed, so solids are only re-checked where solid cells appeared/vanished.
local BALL_RESYNC_FRAMES = 5
function Level:updatePhysicsBodies(ball)
    local ballGX, ballGY
    if ball and ball.body then
        ballGX, ballGY = self:getGridCoordinates(ball.body:getPosition())
    end

    -- Cells that changed (and their neighbours)
    for _, ch in ipairs(self.chunks) do
        if ch.physMinX <= ch.physMaxX then
            syncBodiesInRect(self, ch.physMinX, ch.physMinY, ch.physMaxX, ch.physMaxY, ballGX, ballGY, FLUID_KIND)
            ch.physMinX, ch.physMinY, ch.physMaxX, ch.physMaxY = 1, 1, 0, 0
        end
        if ch.solidMinX <= ch.solidMaxX then
            syncBodiesInRect(self, ch.solidMinX, ch.solidMinY, ch.solidMaxX, ch.solidMaxY, ballGX, ballGY, SOLID_KIND)
            ch.solidMinX, ch.solidMinY, ch.solidMaxX, ch.solidMaxY = 1, 1, 0, 0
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
            ballGX, ballGY, BODY_KIND)
        self.bodyBallGX, self.bodyBallGY = ballGX, ballGY
        self.bodyBallFrame = self.frameCount
    end

    self:destroySpareBodies()
end

-- Count cells that currently have a physics body (debug stats only)
function Level:countPhysicsBodies()
    local n = 0
    for _, t in ipairs({SAND, WATER, SPRAY_WATER, STONE, DIRT, ICE, GOLD, GLASS, TURF, MUD, PIPE, SALT, SNOW, BEAM}) do
        for cell in pairs(self.cellsByType[t] or {}) do
            if cell.hasPhysicsBody then n = n + 1 end
        end
    end
    return n
end

function Level:draw(debug, noCull)
    -- Delegate to the Renderer module
    local Perf = require("src.perf")
    local t = Perf.now()
    Renderer.drawLevel(self, debug, noCull)
    require("src.beam").draw(self) -- (burning timber glows)
    Perf.add("draw.cells", t)
    -- grass and roots, behind the objects (src/foliage.lua)
    t = Perf.now()
    require("src.foliage").draw(self, Renderer.getBall())
    Perf.add("draw.foliage", t)
    t = Perf.now()
    -- the materials lab on a desktop: where the mouse points in the world
    -- (the label is drawn by levelgen/run_ui.lua)
    if self.hoverProbe then
        self.hoverX, self.hoverY = love.graphics.inverseTransformPoint(love.mouse.getPosition())
    end
    
    -- the sunken course: old flags, golf carts (src/golfcourse.lua)
    if self.flags then require("src.golfcourse").drawFlags(self.flags) end
    require("src.golfcourse").drawSprinklers(self)
    require("src.gas").drawVents(self)
    require("src.tide").draw(self)
    for _, cart in ipairs(self.carts or {}) do cart:draw() end

    -- Draw boulders
    if self.boulders then
        for _, boulder in ipairs(self.boulders) do
            boulder:draw(debug)
        end
    end

    -- Draw chests and coins
    for _, chest in ipairs(self.chests) do chest:draw() end
    require("src.coins").draw(self)
    require("src.chaos").draw()

    -- Draw barrels
    if self.barrels then
        for _, barrel in ipairs(self.barrels) do
            barrel:draw(debug)
        end
    end
    require("src.creatures").draw(self) -- (bats, spark beetles)
    require("src.wind").draw(self) -- (the desert's dust)
    require("src.icecrack").draw(self) -- (cracks in thin ice under the ball)
    require("src.snowfall").draw(self) -- (the ice caves' flakes)
    require("src.eruption").draw(self) -- (the fire caves' bursts and sparks)
    require("src.bog").draw(self) -- (the bog's bubbles, fireflies)
    require("src.drips").draw(self) -- (the salt mine's drops gathering)
    require("src.resonance").draw(self) -- (the glassworks' rings)
    require("src.glassbridge").draw(self) -- (a bridge being poured, glowing)
    require("src.mushrooms").draw(self) -- (the plain caves' mushrooms)
    require("src.carts").draw(self) -- (the salt mine's carts)
    Perf.add("draw.objects", t)
end

-- Populate cellsByType from the current grid. Call once after a level is fully loaded.
function Level:initCellsByType()
    local EMPTY = Cell.TYPES.EMPTY
    self.cellsByType = {}
    self.typeCount = {} -- (how many cells of each type: cellsByType's sizes)
    for y = 0, self.height - 1 do
        for x = 0, self.width - 1 do
            local t = self.cells[y][x].type
            if t ~= EMPTY then
                if not self.cellsByType[t] then self.cellsByType[t] = {} end
                local cell = self.cells[y][x]
                self.cellsByType[t][cell] = cell
                self.typeCount[t] = (self.typeCount[t] or 0) + 1
            end
        end
    end
    self.staticCanvasDirty = true
end

Level.BEDROCK = 0 -- rows of unbreakable floor at the bottom (none: the user wants the floor breakable too; what falls out is lost)
-- Smoke or steam one cell on into air: setCellType's work for it, the part
-- that applies (no bodies, nothing drawn on the canvas, nothing hangs on it)
-- - a steam jet moves a couple of hundred cells a frame
function Level:moveSmoke(x, y, nx, ny)
    local a, b = self.cells[y][x], self.cells[ny][nx]
    if a.type ~= SMOKE or b.type ~= EMPTY then
        self:setCellType(x, y, EMPTY); self:setCellType(nx, ny, SMOKE)
        return
    end
    a.type, b.type = EMPTY, SMOKE
    local fc = self.frameCount
    a.lastFrame, b.lastFrame = fc, fc
    a.fallSpeed, a.fallAcc, b.fallSpeed, b.fallAcc = nil, nil, nil, nil
    local bucket = self.cellsByType[SMOKE]
    if bucket then bucket[a] = nil else bucket = {}; self.cellsByType[SMOKE] = bucket end
    bucket[b] = b
    if self.foliageDirty then
        Foliage.cellChanged(self, x, y, SMOKE, EMPTY)
        Foliage.cellChanged(self, nx, ny, EMPTY, SMOKE)
    end
    self:wakeRect(math.min(x, nx) - 1, math.min(y, ny) - 1, math.max(x, nx) + 1, math.max(y, ny) + 1)
end

function Level:setCellType(x, y, type)
    -- Set cell type if within bounds
    if x >= 0 and x < self.width and y >= 0 and y < self.height then
        local cell = self.cells[y][x]
        local oldType = cell.type
        if oldType == type then return end
        -- bedrock: the stone and earth of the bottom BEDROCK rows stay - no
        -- drill, crater or blast opens the world's floor into the void
        -- (Level.building: a level being made, a test's scene)
        if y >= self.height - Level.BEDROCK and BEDROCK_TYPES[oldType] and not self.building then return end

        -- Keep the body for reuse. This makes no Box2D calls, so it is safe inside
        -- collision callbacks while the world is locked.
        if cell.body and BODY_KIND[oldType] then
            self:parkBody(cell, BODY_KIND[oldType])
        end

        -- Bodies are created by updatePhysicsBodies at the end of the frame (and
        -- before the next physics step), only where they are needed (surface or
        -- near the ball)
        cell:setType(self.world, type, true)

        -- The content that moved here must not be simulated again this frame
        cell.lastFrame = self.frameCount
        cell.fallSpeed, cell.fallAcc = nil, nil -- (a falling grain's speed: src/sand.lua sets it after a move)

        -- Maintain cellsByType sparse sets
        local cellsByType, typeCount = self.cellsByType, self.typeCount
        if oldType ~= EMPTY and cellsByType[oldType] and cellsByType[oldType][cell] then
            cellsByType[oldType][cell] = nil
            typeCount[oldType] = typeCount[oldType] - 1
        end
        if type ~= EMPTY then
            local bucket = cellsByType[type]
            if not bucket then bucket = {}; cellsByType[type] = bucket end
            bucket[cell] = cell
            typeCount[type] = (typeCount[type] or 0) + 1
        end

        -- the grass and roots here are baked: bake them again (src/foliage.lua)
        -- (only what grass cares about: earth laid or dug, the open space
        -- over or under it filled or opened - not water running over it)
        if self.foliageDirty then Foliage.cellChanged(self, x, y, oldType, type) end

        -- Static cells changed: repaint them on the static background canvas
        -- (unless a full rebuild is pending anyway)
        if (STATIC_DRAWN[oldType] or STATIC_DRAWN[type]) and not self.staticCanvasDirty then
            local changed = self.staticCanvasChanged
            changed[#changed + 1] = cell
            -- (moving sand is on it too: not drawn for a while - the bot, the
            -- tests - the list would only grow; past this a rebuild is cheaper)
            if #changed > 20000 then self.staticCanvasDirty = true; self.staticCanvasChanged = {} end
        end

        -- Neighbours may now be able to move
        self:wakeRect(x - 1, y - 1, x + 1, y + 1)
        -- A solid cell gone: what hung on it may fall (src/collapse.lua)
        if SOLID[oldType] and not SOLID[type] then Collapse.note(self, x, y)
        -- (sand and nuggets hold ice, glass, ore up too, and they run away:
        -- a nugget rolling off left a lone ore cell hanging in the air)
        elseif Collapse.FIRM[oldType] and not Collapse.FIRM[type] and not SOLID[type] then Collapse.note(self, x, y) end
        -- A loose cell that appears in play (settled snow, a grain turned to
        -- glass, frost) must hold on too - it may have come to rest on smoke.
        -- (Not while the level is being built: what it places hangs as designed.)
        if Collapse.LOOSE[type] and not SOLID[oldType] and self.frameCount > 0 then Collapse.note(self, x, y) end
        -- Solid neighbours may now be exposed / covered
        if SOLID[oldType] or SOLID[type] then
            self:markSolidRect(x - 1, y - 1, x + 1, y + 1)
        end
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

    -- Clear carts
    for _, cart in ipairs(self.carts or {}) do cart:destroy() end
    self.carts, self.flags, self.sprinklers, self.pipes, self.vents = {}, nil, nil, nil, nil
    self.tides, self.tideShots = nil, nil
    self.bats, self.beetles = nil, nil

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
    self.coins = {}
    
    -- Reset per-type sparse cell sets and invalidate static canvas
    self.cellsByType      = {}
    self.typeCount        = {}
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
