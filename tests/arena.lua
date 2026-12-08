-- tests/arena.lua - A level + Box2D world wired up like the game
-- (src/game_update.lua), for tests that need the ball, boulders and barrels.

local Level = require("level")
local CellTypes = require("src.cell_types")
local Stone = require("src.stone")
local Collision = require("src.collision")
local Effects = require("src.effects")
local Fire = require("src.fire")
local Balls = require("src.balls")
local Sound = require("src.sound")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE
local DT = 1 / 60

local Arena = {}
Arena.__index = Arena

-- Collision sounds played (cell type or "default"), cleared by the tests
Arena.soundLog = {}

local function muteSound()
    for _, name in ipairs({ "play", "playExplosion", "playWin", "playNice",
                            "scheduleNiceSound", "startCameraShake" }) do
        Sound[name] = function() end
    end
    Sound.playCollisionSound = function(cellType) Arena.soundLog[#Arena.soundLog + 1] = cellType or "default" end
end

-- w x h level with stone walls (floor = rows h-2, h-1)
function Arena.new(w, h, noWalls)
    muteSound()
    local self = setmetatable({}, Arena)
    self.world = love.physics.newWorld(0, 9.81 * 64, true)
    self.level = Level.new(self.world, w, h)
    if not noWalls then Stone.createWalls(self.level) end
    local level = self.level
    self.world:setCallbacks(
        function(a, b, coll) Collision.beginContact(a, b, coll, level, self.ball) end,
        function(a, b, coll) Collision.endContact(a, b, coll, level) end,
        Collision.preSolve,
        Collision.postSolve
    )
    Collision.sandToConvert, Collision.iceToMelt = {}, {}
    Fire.fireCells, Fire.smokeCells, Fire.steamCells = {}, {}, {}
    require("src.beam").reset()
    require("src.game").level = level -- some balls read the level through Game
    return self
end

function Arena:fill(x1, y1, x2, y2, t)
    self.level.building = true -- (the scene is made: the bedrock too)
    for y = y1, y2 do
        for x = x1, x2 do self.level:setCellType(x, y, t) end
    end
    self.level.building = nil
    self.level:wakeAll()
end

-- Ball centred on grid cell (gx, gy)
function Arena:addBall(gx, gy, ballType)
    local ball = Balls.createBall(self.world, (gx + 0.5) * CS, (gy + 0.5) * CS, ballType or Balls.TYPES.STANDARD)
    ball.body:setUserData(ball)
    self.ball = ball
    return ball
end

-- One frame in the same order as src/game_update.lua
function Arena:step()
    local level, ball = self.level, self.ball
    Effects.processSandConversion(Collision.sandToConvert, level)
    Collision.sandToConvert = {}
    require("src.snow").flush()
    for _, c in ipairs(Collision.iceToMelt) do level:setCellType(c.x, c.y, T.WATER) end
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
        -- glass the ball hit hard shatters, the ball goes on slower (as in
        -- src/game_update.lua)
        if ball.pendingShatter then
            local s = ball.pendingShatter
            ball.pendingShatter = nil
            if require("src.glass").shatter(level, s.x, s.y, nil, s.vx, s.vy, s.crack) > 0 and ball.body then
                local vx, vy = ball.body:getLinearVelocity()
                ball.body:setLinearVelocity(vx * 0.75, vy * 0.75)
            end
        end
    end
    for _ = 1, 30 do -- barrel chain reactions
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

function Arena:run(frames)
    for _ = 1, frames do self:step() end
end

-- Run until the ball has been still for 20 frames (or maxFrames)
function Arena:runUntilRest(maxFrames)
    local rest = 0
    for frame = 1, maxFrames or 900 do
        if self:step() then rest = rest + 1 else rest = 0 end
        if rest >= 20 and frame > 15 then return frame end
    end
    return maxFrames
end

function Arena:ballCell()
    local x, y = self.ball.body:getPosition()
    return math.floor(x / CS), math.floor(y / CS), x, y
end

function Arena:count(t)
    local n = 0
    for y = 0, self.level.height - 1 do
        for x = 0, self.level.width - 1 do
            if self.level.cells[y][x].type == t then n = n + 1 end
        end
    end
    return n
end

return Arena
