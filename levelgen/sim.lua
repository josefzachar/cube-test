-- levelgen/sim.lua - Runs generated levels in the real game engine (headless)
--
-- * Sim.newWorld(grid, result) builds a game Level + Box2D world from a grid
-- * sim:settle() lets sand and water fall into place (coroutine friendly)
-- * sim:shot(...) plays one shot and returns where the ball came to rest
--
-- Cell changes made during a shot are logged so the level can be put back
-- exactly, which lets the bot replay many shots on one world.

local Level = require("level")
local CellTypes = require("src.cell_types")
local Collision = require("src.collision")
local Effects = require("src.effects")
local Fire = require("src.fire")
local Lava = require("src.lava")
local Balls = require("src.balls")
local Boulder = require("src.boulder")
local Barrel = require("src.barrel")
local Chest = require("src.chest")
local Sound = require("src.sound")
local WinHoleGenerator = require("src.win_hole_generator")
local Grid = require("levelgen.grid")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE
local DT = 1 / 60

local Sim = {}
Sim.__index = Sim

-- The bot plays thousands of shots: keep it quiet
local function muteSound()
    for _, name in ipairs({ "play", "playCollisionSound", "playExplosion", "playWin", "playNice",
                            "scheduleNiceSound", "startCameraShake" }) do
        Sound[name] = function() end
    end
end

function Sim.newWorld(grid, result)
    muteSound()
    local self = setmetatable({}, Sim)
    self.grid = grid
    self.result = result
    self.world = love.physics.newWorld(0, 9.81 * 64, true)
    local level = Level.new(self.world, grid.w, grid.h)
    self.level = level
    for y = 0, grid.h - 1 do
        for x = 0, grid.w - 1 do
            local t = grid.cells[y * grid.w + x + 1]
            if t ~= T.EMPTY then level:setCellType(x, y, t) end
        end
    end
    level:initializeGrass()
    level:wakeAll()
    if result and result.hole then
        WinHoleGenerator.createDiamondWinHole(level, result.hole.x, result.hole.y)
    end

    self.ball = nil
    self.world:setCallbacks(
        function(a, b, coll) Collision.beginContact(a, b, coll, level, self.ball) end,
        function(a, b, coll) Collision.endContact(a, b, coll, level) end,
        Collision.preSolve,
        Collision.postSolve
    )

    -- Some balls read the level through the Game module
    require("src.game").level = level

    -- Change log: cell index -> type before the first change
    local origSet = Level.setCellType
    self.log = nil
    level.setCellType = function(lvl, x, y, t)
        local log = self.log
        if log and x >= 0 and y >= 0 and x < lvl.width and y < lvl.height then
            local i = y * lvl.width + x + 1
            if log[i] == nil then log[i] = lvl.cells[y][x].type end
        end
        origSet(lvl, x, y, t)
    end
    self.origSet = origSet
    -- (smoke drifting into the air is moved without setCellType: log it too)
    local origMoveSmoke = Level.moveSmoke
    level.moveSmoke = function(lvl, x, y, nx, ny)
        local log = self.log
        if log then
            local w = lvl.width
            local i, j = y * w + x + 1, ny * w + nx + 1
            if log[i] == nil then log[i] = lvl.cells[y][x].type end
            if log[j] == nil then log[j] = lvl.cells[ny][nx].type end
        end
        origMoveSmoke(lvl, x, y, nx, ny)
    end
    return self
end

-- Read the level back into a Grid
function Sim:toGrid()
    local g = Grid.new(self.level.width, self.level.height)
    for y = 0, g.h - 1 do
        local row = self.level.cells[y]
        for x = 0, g.w - 1 do g.cells[y * g.w + x + 1] = row[x].type end
    end
    return g
end

-- Let sand and water settle. Yields every `yieldEvery` frames if called from a
-- coroutine. Returns the number of frames simulated.
function Sim:settle(maxFrames, yieldEvery)
    maxFrames = maxFrames or 900
    local quiet = 0
    for frame = 1, maxFrames do
        self.level:update(DT, nil)
        if (self.level.perfStats.activeClustersCount or 0) == 0 then
            quiet = quiet + 1
            if quiet >= 3 then return frame end
        else
            quiet = 0
        end
        if yieldEvery and frame % yieldEvery == 0 and coroutine.running() then coroutine.yield(frame) end
    end
    return maxFrames
end

-- One physics + simulation step, same order as src/game_update.lua
function Sim:step(ball)
    local level = self.level
    Effects.processSandConversion(Collision.sandToConvert, level)
    Collision.sandToConvert = {}
    for _, cell in ipairs(Collision.iceToMelt) do level:setCellType(cell.x, cell.y, T.WATER) end
    Collision.iceToMelt = {}

    level:updatePhysicsBodies(ball)
    self.world:update(DT)

    local stopped = true
    if ball then
        stopped = ball:update(DT)
        if ball.updateStatus then ball:updateStatus(DT, level) end
        if ball.pendingCrush then
            ball.pendingCrush = false
            ball:crushCells(level)
        end
    end

    for _ = 1, 30 do
        local pending = false
        for _, barrel in ipairs(level.barrels) do
            if barrel.pendingExplosion and not barrel.exploded then
                barrel:explode(level, Collision.sandToConvert, level.barrels, ball)
                pending = true
            end
        end
        if not pending then break end
    end

    level:update(DT, ball)
    Fire.update(DT, level)
    return stopped
end

local function resetTransientState(level)
    level.visualSandCells = {}
    level.pendingBlasts = {}
    level.crumbArea = 0
    Collision.sandToConvert = {}
    Collision.iceToMelt = {}
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
end

local function destroyObjects(level)
    for _, list in ipairs({ level.boulders, level.barrels }) do
        for _, o in ipairs(list) do
            if o.body and not o.body:isDestroyed() then o.body:destroy() end
        end
    end
    level.boulders, level.barrels = {}, {}
end

local function createObjects(self)
    local level, r = self.level, self.result
    for _, b in ipairs(r.boulders or {}) do
        level.boulders[#level.boulders + 1] = Boulder.new(self.world, b.x, b.y, b.size or 60, b.density)
    end
    for _, b in ipairs(r.barrels or {}) do
        local barrel = Barrel.new(self.world, b.x, b.y, b.kind)
        -- in the game a barrel arms 0.5 s after the level starts, long before
        -- the ball gets there; a fresh barrel per shot must not be unarmed
        barrel.armed = true
        level.barrels[#level.barrels + 1] = barrel
    end
    -- Chests opened earlier in this line of play stay open
    level.chests = {}
    for i, c in ipairs(r.chests or {}) do
        local chest = Chest.new(c.x, c.y, c.ball)
        chest.index = i
        chest.opened = self.openedChests and self.openedChests[i] or false
        level.chests[i] = chest
    end
end

-- Same rule as the game: the win-hole sensor fired, or a hole cell is in the
-- 3x3 cells around the ball (src/game_update.lua)
local function inHole(self, ball)
    if ball.hasWon then return true end
    local bx, by = ball.body:getPosition()
    local gx, gy = math.floor(bx / CS), math.floor(by / CS)
    local cells = self.level.cells
    for y = gy - 1, gy + 1 do
        local row = cells[y]
        if row then
            for x = gx - 1, gx + 1 do
                if row[x] and row[x].type == T.WIN_HOLE then return true end
            end
        end
    end
    return false
end

-- Play one shot.
--   delta: cell index -> type to apply first (terrain changed by earlier shots)
--   opts:  ballType, x, y (pixels), angle, power, record (collect a trajectory),
--          openedChests (index -> true), growth ({sizeScale, numSides} of the
--          growing ball from earlier shots)
-- Returns {won, lost, x, y, delta, path, frames}
function Sim:shot(delta, opts)
    local level, grid = self.level, self.grid
    local w = grid.w
    self.openedChests = opts.openedChests
    local openedNow = {}
    level.onChestOpened = function(chest) openedNow[#openedNow + 1] = chest.index end
    resetTransientState(level)
    destroyObjects(level)
    createObjects(self)

    self.log = {}
    for i, t in pairs(delta) do
        local x, y = (i - 1) % w, math.floor((i - 1) / w)
        level:setCellType(x, y, t)
    end

    local ball = Balls.createBall(self.world, opts.x, opts.y, opts.ballType)
    ball.body:setUserData(ball)
    if opts.growth and ball.applySize then
        ball.sizeScale, ball.numSides = opts.growth.sizeScale, opts.growth.numSides
        ball:applySize()
    end
    self.ball = ball
    ball:shoot({ x = math.cos(opts.angle), y = math.sin(opts.angle) }, opts.power)

    local path = opts.record and {} or nil
    local restFrames, won, lost = 0, false, false
    local maxFrames = opts.maxFrames or 720
    local frame = 0
    while frame < maxFrames do
        frame = frame + 1
        local stopped = self:step(ball)
        local bx, by = ball.body:getPosition()
        if path and frame % 3 == 0 then path[#path + 1] = bx; path[#path + 1] = by end
        if inHole(self, ball) then won = true; break end
        if Lava.ballBurns(level, ball) then lost = true; break end
        if bx < 0 or by < 0 or bx > level.width * CS or by > level.height * CS then lost = true; break end
        if stopped then restFrames = restFrames + 1 else restFrames = 0 end
        if restFrames >= 20 and frame > 15 then break end
        if frame % 60 == 0 and coroutine.running() then coroutine.yield() end
    end

    local bx, by = ball.body:getPosition()
    local growth = ball.sizeScale and { sizeScale = ball.sizeScale, numSides = ball.numSides } or nil
    self.ball = nil
    ball.body:destroy()

    -- Terrain after the shot, relative to the settled grid
    local newDelta = {}
    for i in pairs(self.log) do
        local x, y = (i - 1) % w, math.floor((i - 1) / w)
        local t = level.cells[y][x].type
        if t == T.VISUAL_SAND or t == T.VISUAL_DIRT or t == T.FIRE or t == T.SMOKE then t = T.EMPTY end
        if t ~= grid.cells[i] then newDelta[i] = t end
    end

    -- Put the level back
    local log = self.log
    self.log = nil
    for i, t in pairs(log) do
        local x, y = (i - 1) % w, math.floor((i - 1) / w)
        self.origSet(level, x, y, t)
    end
    resetTransientState(level)

    level.onChestOpened = nil
    return { won = won, lost = lost, x = bx, y = by, delta = newDelta, path = path, frames = frame,
             openedChests = openedNow, growth = growth }
end

return Sim
