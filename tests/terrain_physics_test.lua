-- tests/terrain_physics_test.lua - How the ball, boulders and the static terrain
-- (stone, dirt, ice) interact through Box2D.
--
-- These tests pin down gameplay behaviour that must survive changes to how the
-- terrain's physics bodies are built (which cells get a body, when, in what
-- order). They check outcomes the player sees: where the ball comes to rest,
-- that it never ends up inside or below solid terrain, that craters and ice
-- breaking still happen, that friction differs per material.
--
-- The "golden shots" test replays fixed shots on levels/level1.json and compares
-- with tests/golden/terrain_shots.lua. Regenerate after an intentional gameplay
-- change with:  love . --test --update-golden

local Level = require("level")
local Cell = require("cell")
local CellTypes = require("src.cell_types")
local Stone = require("src.stone")
local Collision = require("src.collision")
local Effects = require("src.effects")
local Fire = require("src.fire")
local Balls = require("src.balls")
local Boulder = require("src.boulder")
local Sound = require("src.sound")
local json = require("src.json")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE
local DT = 1 / 60
local SOLID = { [T.STONE] = true, [T.DIRT] = true, [T.ICE] = true }
local FIXTURE_DATA = { [T.STONE] = "stone", [T.DIRT] = "dirt", [T.ICE] = "ice" }

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

---------------------------------------------------------------------------
-- Arena: a level + Box2D world wired up like the game (src/game_update.lua)
---------------------------------------------------------------------------

local soundLog = {}
local function muteSound()
    for _, name in ipairs({ "play", "playExplosion", "playWin", "playNice",
                            "scheduleNiceSound", "startCameraShake" }) do
        Sound[name] = function() end
    end
    Sound.playCollisionSound = function(cellType) soundLog[#soundLog + 1] = cellType or "default" end
end

local Arena = {}
Arena.__index = Arena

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
    require("src.game").level = level -- some balls read the level through Game
    return self
end

function Arena:fill(x1, y1, x2, y2, t)
    for y = y1, y2 do
        for x = x1, x2 do self.level:setCellType(x, y, t) end
    end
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
    for _, c in ipairs(Collision.iceToMelt) do level:setCellType(c.x, c.y, T.WATER) end
    Collision.iceToMelt = {}
    level:updatePhysicsBodies(ball)
    self.world:update(DT)
    local stopped = true
    if ball then
        stopped = ball:update(DT)
        if ball.pendingCrush then
            ball.pendingCrush = false
            ball:crushCells(level)
        end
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

-- The ball's 20x20 square must not overlap the inside of solid terrain:
-- its centre cell may not be solid (a few px of contact overlap is fine)
local function assertBallNotInsideTerrain(arena, msg)
    local gx, gy, x, y = arena:ballCell()
    local t = arena.level:getCellType(gx, gy)
    assertTrue(t ~= nil and not SOLID[t],
        string.format("%s: ball centre (%.1f, %.1f) is inside cell (%d,%d) of type %s",
            msg or "ball", x, y, gx, gy, tostring(t)))
end

---------------------------------------------------------------------------
-- Resting on terrain
---------------------------------------------------------------------------

for _, mat in ipairs({ { T.STONE, "stone" }, { T.DIRT, "dirt" }, { T.ICE, "ice" } }) do
    test("ball dropped on a thick " .. mat[2] .. " slab rests on its top surface", function()
        local a = Arena.new(40, 40)
        a:fill(1, 20, 38, 37, mat[1])          -- 18 rows of material, top at y=20
        a:addBall(20, 5)
        a:runUntilRest(600)
        local _, _, _, y = a:ballCell()
        -- surface at y = 200 px, ball half size 10 => centre ~190
        assertTrue(math.abs(y - 190) < 3, string.format("ball centre y %.2f, expected ~190", y))
        assertBallNotInsideTerrain(a)
    end)
end

test("ball shot hard straight down into thick stone stays above it", function()
    local a = Arena.new(40, 60)
    a:fill(1, 20, 38, 57, T.STONE)
    local ball = a:addBall(20, 10)
    ball:shoot({ x = 0, y = 1 }, 4000)
    a:runUntilRest(600)
    local _, _, _, y = a:ballCell()
    assertTrue(y < 200, string.format("ball tunnelled into stone: y %.1f", y))
    assertBallNotInsideTerrain(a)
end)

test("boulder dropped on dirt rests on the surface", function()
    local a = Arena.new(60, 50)
    a:fill(1, 30, 58, 47, T.DIRT)
    local b = Boulder.new(a.world, 300, 100, 60)
    a.level.boulders = { b }
    a:run(300)
    local _, by = b.body:getPosition()
    assertTrue(by < 300 and by > 230, string.format("boulder centre y %.1f, expected just above 300", by))
end)

---------------------------------------------------------------------------
-- Material properties (friction / restitution come from the cell fixtures)
---------------------------------------------------------------------------

local function rollDistance(mat, power)
    local a = Arena.new(200, 30)
    a:fill(1, 20, 198, 27, mat)
    local ball = a:addBall(10, 18)
    a:run(30) -- settle
    local x0 = ball.body:getPosition()
    ball:shoot({ x = 1, y = 0 }, power or 400)
    a:runUntilRest(900)
    local x1 = ball.body:getPosition()
    return x1 - x0
end

-- Measured on the per-cell-body terrain (tag pre-terrain-colliders):
-- ice 112 px, stone 506 px, dirt 291 px. Note: the ball slides LESS far on
-- ice than on stone (the square ball tumbles on grippy ground, slides and
-- stops on ice). That is current behaviour, kept as is.
local ROLL_BASELINE = { [T.ICE] = 112, [T.STONE] = 506, [T.DIRT] = 291 }

test("roll distance on each material stays as it was", function()
    for mat, base in pairs(ROLL_BASELINE) do
        local d = rollDistance(mat)
        assertTrue(math.abs(d - base) <= base * 0.15,
            string.format("material %d: rolled %.0f px, baseline %d px", mat, d, base))
    end
end)

test("collision sounds report the material that was hit", function()
    for _, mat in ipairs({ T.STONE, T.DIRT }) do
        soundLog = {}
        local a = Arena.new(40, 40)
        a:fill(1, 20, 38, 37, mat)
        a:addBall(20, 5)
        a:run(90)
        local hit = false
        for _, s in ipairs(soundLog) do if s == mat then hit = true end end
        assertTrue(hit, "no collision sound for material " .. mat)
    end
end)

---------------------------------------------------------------------------
-- Destructible terrain
---------------------------------------------------------------------------

-- Note: ball impacts on dirt remove (almost) no cells today. The crater loop in
-- src/collision.lua steps dx/dy from -radius in whole steps, and the radius is
-- fractional, so it visits non-integer cell coordinates that don't exist.
-- That is a separate bug; this test only pins what the ball does.
test("a fast heavy ball hitting dirt stays on top of it", function()
    local a = Arena.new(60, 60)
    a:fill(1, 25, 58, 57, T.DIRT)
    local ball = a:addBall(30, 8, Balls.TYPES.HEAVY)
    ball:shoot({ x = 0, y = 1 }, 3000)
    a:runUntilRest(900)
    assertBallNotInsideTerrain(a)
    local _, gy = a:ballCell()
    assertTrue(gy < 57, "ball fell through the dirt (row " .. gy .. ")")
end)

test("exploding ball blasts a crater into dirt and the ball is not left inside it", function()
    local a = Arena.new(60, 60)
    a:fill(1, 25, 58, 57, T.DIRT)
    local before = a:count(T.DIRT)
    local ball = a:addBall(30, 8, Balls.TYPES.EXPLODING)
    ball:shoot({ x = 0, y = 1 }, 1500)
    a:run(240)
    local removed = before - a:count(T.DIRT)
    assertTrue(removed >= 20, "explosion removed only " .. removed .. " dirt cells")
    if a.ball.body and not a.ball.body:isDestroyed() then assertBallNotInsideTerrain(a) end
end)

test("heavy ball shatters ice into water", function()
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 37, T.STONE)
    a:fill(10, 27, 30, 29, T.ICE)
    local ball = a:addBall(20, 5, Balls.TYPES.HEAVY)
    ball:shoot({ x = 0, y = 1 }, 3000)
    a:run(120)
    assertTrue(a:count(T.ICE) < 63, "no ice broke")
end)

test("a standard ball does not break ice", function()
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 37, T.STONE)
    a:fill(10, 27, 30, 29, T.ICE)
    local ball = a:addBall(20, 5)
    ball:shoot({ x = 0, y = 1 }, 3000)
    a:run(120)
    assertTrue(a:count(T.ICE) == 63, "ice broke: " .. a:count(T.ICE))
end)

test("ball falls into a pit dug under it and rests on the exposed bottom", function()
    local a = Arena.new(40, 50)
    a:fill(1, 20, 38, 47, T.DIRT)
    a:addBall(20, 15)
    a:runUntilRest(300)
    -- dig a 6-wide, 10-deep pit straight under the ball (rows 20..29)
    for y = 20, 29 do
        for x = 17, 22 do a.level:setCellType(x, y, T.EMPTY) end
    end
    a:runUntilRest(600)
    local _, _, _, y = a:ballCell()
    -- pit bottom at y = 300 px
    assertTrue(math.abs(y - 290) < 3, string.format("ball centre y %.2f, expected ~290 (pit bottom)", y))
    assertBallNotInsideTerrain(a)
end)

test("terrain removed from under a resting ball while it sleeps still lets it fall", function()
    local a = Arena.new(40, 50)
    a:fill(1, 20, 38, 47, T.STONE)
    a:addBall(20, 15)
    a:run(400) -- long enough for Box2D to put the ball to sleep
    for y = 20, 25 do
        for x = 16, 23 do a.level:setCellType(x, y, T.EMPTY) end
    end
    a:runUntilRest(600)
    local _, _, _, y = a:ballCell()
    assertTrue(math.abs(y - 250) < 3, string.format("ball centre y %.2f, expected ~250", y))
end)

test("bullet ball drills into dirt and stops inside the level, not below the slab", function()
    local a = Arena.new(60, 80)
    a:fill(1, 20, 58, 77, T.DIRT)
    local ball = a:addBall(30, 10, Balls.TYPES.BULLET)
    ball:shoot({ x = 0, y = 1 }, 1500)
    a:runUntilRest(900)
    local gx, gy = a:ballCell()
    assertTrue(gy > 20, "bullet did not penetrate (row " .. gy .. ")")
    assertTrue(gy < 77, "bullet fell through the slab (row " .. gy .. ")")
    assertBallNotInsideTerrain(a, "bullet")
end)

test("sticky ball sticks to a stone wall", function()
    local a = Arena.new(60, 40)
    a:fill(40, 1, 58, 37, T.STONE)
    local ball = a:addBall(20, 20, Balls.TYPES.STICKY)
    ball:shoot({ x = 1, y = -0.1 }, 1500)
    a:run(120)
    assertTrue(ball.stuck, "sticky ball did not stick")
end)

test("dirt sprayed in front of the ball is solid at once", function()
    -- cells created during play (spraying ball, editor, fire turning into
    -- something) must collide before the next physics step
    local a = Arena.new(40, 40)
    a:fill(1, 30, 38, 37, T.STONE)
    a:addBall(20, 5)
    a:run(5)
    a:fill(10, 20, 30, 22, T.DIRT) -- a shelf appears under the falling ball
    a:runUntilRest(600)
    local _, _, _, y = a:ballCell()
    assertTrue(math.abs(y - 190) < 3, string.format("ball centre y %.2f, expected ~190 (on shelf)", y))
end)

---------------------------------------------------------------------------
-- Body invariants
---------------------------------------------------------------------------

-- Every solid cell that something could touch (a neighbour is not solid, or it
-- is on the map edge) has a fixture of its own material at its own position
local function assertExposedSolidsHaveBodies(level, msg)
    for y = 0, level.height - 1 do
        for x = 0, level.width - 1 do
            local cell = level.cells[y][x]
            if SOLID[cell.type] then
                local exposed = x == 0 or y == 0 or x == level.width - 1 or y == level.height - 1
                if not exposed then
                    for ny = y - 1, y + 1 do
                        for nx = x - 1, x + 1 do
                            if not SOLID[level.cells[ny][nx].type] then exposed = true end
                        end
                    end
                end
                if exposed then
                    assertTrue(cell.fixture and not cell.body:isDestroyed(),
                        string.format("%s: exposed cell (%d,%d) type %d has no body", msg, x, y, cell.type))
                    assertTrue(cell.fixture:getUserData() == FIXTURE_DATA[cell.type],
                        string.format("%s: cell (%d,%d) fixture %s", msg, x, y, tostring(cell.fixture:getUserData())))
                    local bx, by = cell.body:getPosition()
                    assertTrue(math.abs(bx - (x + 0.5) * CS) < 0.01 and math.abs(by - (y + 0.5) * CS) < 0.01,
                        string.format("%s: cell (%d,%d) body at (%.1f,%.1f)", msg, x, y, bx, by))
                end
            end
        end
    end
end

-- No body may be left on a cell that is not solid/sand/water/hole
local function assertNoStrayBodies(level, msg)
    for y = 0, level.height - 1 do
        for x = 0, level.width - 1 do
            local c = level.cells[y][x]
            local t = c.type
            if c.body and not (SOLID[t] or t == T.SAND or t == T.WATER or t == T.SPRAY_WATER or t == T.WIN_HOLE) then
                error(string.format("%s: cell (%d,%d) of type %d still has a body", msg, x, y, t))
            end
        end
    end
end

test("exposed stone/dirt/ice cells always have their own body, also after digging", function()
    local a = Arena.new(60, 50)
    a:fill(1, 20, 58, 47, T.DIRT)
    a:fill(10, 25, 20, 35, T.STONE)
    a:fill(30, 15, 40, 19, T.ICE)
    a:run(2)
    assertExposedSolidsHaveBodies(a.level, "after build")
    -- dig, blast, and change material in the middle of the slab
    for y = 22, 32 do for x = 25, 35 do a.level:setCellType(x, y, T.EMPTY) end end
    a.level:setCellType(12, 30, T.SAND)
    a:run(2)
    assertExposedSolidsHaveBodies(a.level, "after digging")
    assertNoStrayBodies(a.level, "after digging")
    local ball = a:addBall(45, 5, Balls.TYPES.HEAVY)
    ball:shoot({ x = 0, y = 1 }, 3000)
    a:run(120)
    assertExposedSolidsHaveBodies(a.level, "after crater")
    assertNoStrayBodies(a.level, "after crater")
    -- refill the pit
    a:fill(25, 22, 35, 32, T.DIRT)
    a:run(2)
    assertExposedSolidsHaveBodies(a.level, "after refill")
end)

test("interior terrain away from the ball has no bodies", function()
    local a = Arena.new(80, 60)
    a:fill(1, 20, 78, 57, T.DIRT)
    a:fill(30, 30, 50, 45, T.STONE)
    a:addBall(10, 10)
    a:run(5)
    for _, p in ipairs({ { 40, 40 }, { 60, 50 }, { 20, 35 } }) do
        local c = a.level.cells[p[2]][p[1]]
        assertTrue(not c.body, string.format("interior cell (%d,%d) has a body", p[1], p[2]))
    end
    -- 78 x 38 solid cells, only the outline (and the map border) need bodies
    local bodies = a.world:getBodyCount()
    assertTrue(bodies < 600, "too many bodies: " .. bodies)
end)

test("clearing a level destroys every terrain body", function()
    local a = Arena.new(40, 40)
    a:fill(1, 20, 38, 37, T.DIRT)
    a:run(2)
    a.level:clearAllCells()
    assertTrue(a.world:getBodyCount() == 0, "bodies left: " .. a.world:getBodyCount())
end)

---------------------------------------------------------------------------
-- Golden shots on a real level
---------------------------------------------------------------------------

local GOLDEN_FILE = "tests/golden/terrain_shots.lua"

local SHOTS = {
    { ball = "STANDARD", angle = -0.6, power = 1200 },
    { ball = "STANDARD", angle = 0.4, power = 2000 },
    { ball = "STANDARD", angle = math.pi + 0.3, power = 1500 },
    { ball = "HEAVY",    angle = 0.9, power = 2500 },
    { ball = "HEAVY",    angle = -2.5, power = 2000 },
    { ball = "ICE_BALL", angle = 0.1, power = 1800 },
    { ball = "STICKY",   angle = -0.3, power = 1500 },
    { ball = "BULLET",   angle = 1.2, power = 1500 },
    { ball = "EXPLODING", angle = 0.7, power = 1500 },
    { ball = "GROWING_BALL", angle = -0.9, power = 1500 },
}

local function loadLevelFile(arena, path)
    local data = json.decode(love.filesystem.read(path))
    local level = arena.level
    for ys, row in pairs(data.cells) do
        for xs, t in pairs(row) do
            local x, y = tonumber(xs), tonumber(ys)
            if t > 0 and x < level.width and y < level.height then level:setCellType(x, y, t) end
        end
    end
    level:initializeGrass()
    level:wakeAll()
    return data
end

local function playGoldenShot(shot)
    math.randomseed(1234)
    local a = Arena.new(250, 150, true)
    local data = loadLevelFile(a, "levels/level1.json")
    -- let loose sand / water settle a little so every run starts the same
    a:run(60)
    local ball = a:addBall(data.startX, data.startY, Balls.TYPES[shot.ball])
    a:run(20)
    ball:shoot({ x = math.cos(shot.angle), y = math.sin(shot.angle) }, shot.power)
    local frames = a:runUntilRest(720)
    local _, _, x, y = a:ballCell()
    return { x = x, y = y, frames = frames, dirt = a:count(T.DIRT), stone = a:count(T.STONE) }
end

local function updateGoldenRequested()
    for _, v in ipairs(arg or {}) do if v == "--update-golden" then return true end end
    return false
end

test("golden shots on level1 end where they used to", function()
    local results = {}
    for i, shot in ipairs(SHOTS) do results[i] = playGoldenShot(shot) end

    if updateGoldenRequested() then
        local lines = { "-- Generated by `love . --test --update-golden` (tests/terrain_physics_test.lua)", "return {" }
        for i, r in ipairs(results) do
            lines[#lines + 1] = string.format("    { x = %.2f, y = %.2f, frames = %d, dirt = %d, stone = %d }, -- %s %.2f %d",
                r.x, r.y, r.frames, r.dirt, r.stone, SHOTS[i].ball, SHOTS[i].angle, SHOTS[i].power)
        end
        lines[#lines + 1] = "}"
        local src = table.concat(lines, "\n") .. "\n"
        -- write next to the sources (love.filesystem only writes to the save dir)
        local f = assert(io.open(love.filesystem.getSource() .. "/" .. GOLDEN_FILE, "w"))
        f:write(src)
        f:close()
        print("        wrote " .. GOLDEN_FILE)
        return
    end

    local golden = assert(love.filesystem.load(GOLDEN_FILE), "missing " .. GOLDEN_FILE)()
    -- Box2D results depend slightly on body order, so allow small drift:
    -- the ball must end up within 2 cells of where it used to
    local TOL = 2 * CS
    local bad = {}
    for i, r in ipairs(results) do
        local g = golden[i]
        local d = math.sqrt((r.x - g.x) ^ 2 + (r.y - g.y) ^ 2)
        local line = string.format("shot %d %s: (%.1f, %.1f) vs golden (%.1f, %.1f), off %.1f px; dirt %d vs %d",
            i, SHOTS[i].ball, r.x, r.y, g.x, g.y, d, r.dirt, g.dirt)
        print("        " .. line)
        if d > TOL or math.abs(r.dirt - g.dirt) > 40 or r.stone ~= g.stone then bad[#bad + 1] = line end
    end
    assertTrue(#bad == 0, "shots differ from golden:\n" .. table.concat(bad, "\n"))
end)

return tests
