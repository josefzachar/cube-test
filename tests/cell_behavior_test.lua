-- tests/cell_behavior_test.lua - Behavioural tests for the cellular automata
--
-- These tests check properties that must hold regardless of how the simulation
-- is scheduled internally (update order, chunking, sleeping), so they guard
-- against regressions when optimising the engine.

local Level = require("level")
local Cell = require("cell")
local CellTypes = require("src.cell_types")
local Stone = require("src.stone")

local T = CellTypes.TYPES
local DT = 1 / 60

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function newLevel(w, h)
    local world = love.physics.newWorld(0, 9.81 * 64, true)
    local level = Level.new(world, w, h)
    Stone.createWalls(level) -- floor is rows h-2 and h-1, walls at x=0 and x=w-1
    return level
end

-- A stand-in for the ball: the simulation only reads ball.body:getPosition()
local function fakeBall(level, gx, gy)
    local body = love.physics.newBody(level.world, (gx + 0.5) * Cell.SIZE, (gy + 0.5) * Cell.SIZE, "static")
    return { body = body }
end

local function step(level, frames, ball)
    for _ = 1, frames do level:update(DT, ball) end
end

local function fill(level, x1, y1, x2, y2, t)
    for y = y1, y2 do
        for x = x1, x2 do level:setCellType(x, y, t) end
    end
    level:activateFallingMaterialClusters()
end

local function count(level, t)
    local n = 0
    for y = 0, level.height - 1 do
        for x = 0, level.width - 1 do
            if level.cells[y][x].type == t then n = n + 1 end
        end
    end
    return n
end

local function snapshot(level)
    local rows = {}
    for y = 0, level.height - 1 do
        local row = {}
        for x = 0, level.width - 1 do row[#row + 1] = string.format("%x", level.cells[y][x].type) end
        rows[#rows + 1] = table.concat(row)
    end
    return table.concat(rows, "\n")
end

-- Returns nil if every sand/water cell rests on something, otherwise a description
local function unsettledCell(level)
    for y = 0, level.height - 2 do
        for x = 0, level.width - 1 do
            local t = level.cells[y][x].type
            local below = level.cells[y + 1][x].type
            if (t == T.SAND or t == T.WATER or t == T.SPRAY_WATER) and below == T.EMPTY then
                return string.format("%d at (%d,%d) has empty below", t, x, y)
            end
            if t == T.SAND and (below == T.WATER or below == T.SPRAY_WATER) then
                return string.format("sand at (%d,%d) floats on water", x, y)
            end
        end
    end
    return nil
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", msg or "assertEq", tostring(expected), tostring(actual)), 2)
    end
end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

---------------------------------------------------------------------------
-- Movement
---------------------------------------------------------------------------

test("single sand grain falls straight down onto the floor", function()
    local level = newLevel(40, 30)
    fill(level, 20, 3, 20, 3, T.SAND)
    step(level, 60)
    assertEq(level:getCellType(20, 3), T.EMPTY, "start cell")
    assertEq(level:getCellType(20, 27), T.SAND, "cell on floor")
    assertEq(count(level, T.SAND), 1, "sand count")
end)

test("sand block keeps its mass and settles into a supported pile", function()
    local level = newLevel(60, 40)
    fill(level, 25, 3, 34, 12, T.SAND)
    step(level, 400)
    assertEq(count(level, T.SAND), 100, "sand count")
    assertEq(unsettledCell(level), nil, "unsettled cell")
    -- a pile spreads out: the bottom row is wider than the original block
    local bottomRow = 0
    for x = 1, 58 do if level:getCellType(x, 37) == T.SAND then bottomRow = bottomRow + 1 end end
    assertTrue(bottomRow > 10, "pile should spread wider than 10 cells, got " .. bottomRow)
end)

test("water keeps its mass and levels out in a basin", function()
    local level = newLevel(30, 40)
    -- interior of the basin is x=1..28 (28 wide); 56 cells = two rows
    fill(level, 10, 5, 16, 12, T.WATER)
    step(level, 900)
    assertEq(count(level, T.WATER), 56, "water count")
    for x = 1, 28 do
        assertEq(level:getCellType(x, 37), T.WATER, "bottom row x=" .. x)
    end
    -- the last few drops may still be wandering along the surface looking for a gap
    for y = 1, 34 do
        for x = 1, 28 do
            assertEq(level:getCellType(x, y), T.EMPTY, string.format("cell above surface (%d,%d)", x, y))
        end
    end
end)

test("sand sinks through water and both are conserved", function()
    local level = newLevel(30, 40)
    fill(level, 1, 34, 28, 37, T.WATER)      -- 4 rows of water
    fill(level, 12, 10, 17, 14, T.SAND)      -- 30 sand above it
    step(level, 600)
    assertEq(count(level, T.WATER), 112, "water count")
    assertEq(count(level, T.SAND), 30, "sand count")
    assertEq(unsettledCell(level), nil, "unsettled cell")
end)

test("dirt placed on water sinks to the bottom", function()
    local level = newLevel(20, 30)
    fill(level, 1, 22, 18, 27, T.WATER)      -- 6 rows of water
    fill(level, 9, 21, 9, 21, T.DIRT)        -- dirt resting on the surface
    step(level, 120)
    assertEq(level:getCellType(9, 27), T.DIRT, "dirt at bottom")
    assertEq(count(level, T.DIRT), 1, "dirt count")
    assertEq(count(level, T.WATER), 108, "water count")
end)

test("spray water settles and turns into regular water", function()
    local level = newLevel(30, 30)
    -- narrow stone basin (interior x=11..14) so the water can fully come to rest
    fill(level, 10, 20, 10, 27, T.STONE)
    fill(level, 15, 20, 15, 27, T.STONE)
    fill(level, 12, 5, 13, 8, T.SPRAY_WATER)
    step(level, 300)
    assertEq(count(level, T.SPRAY_WATER), 0, "spray water left")
    assertEq(count(level, T.WATER), 8, "water count")
end)

test("flying visual sand grain settles back into the grid", function()
    local level = newLevel(40, 30)
    local grain = Cell.new(level.world, 20, 5, T.VISUAL_SAND)
    grain.velocityX, grain.velocityY = 0, 100
    grain.willSettle = true
    table.insert(level.visualSandCells, grain)
    step(level, 240)
    assertEq(#level.visualSandCells, 0, "grains left in flight")
    assertEq(count(level, T.SAND), 1, "sand count")
    assertEq(unsettledCell(level), nil, "unsettled cell")
end)

---------------------------------------------------------------------------
-- Activity / sleeping
---------------------------------------------------------------------------

test("settled level stays unchanged", function()
    local level = newLevel(60, 40)
    fill(level, 20, 5, 39, 14, T.SAND)
    step(level, 500)
    assertEq(unsettledCell(level), nil, "unsettled cell before check")
    local before = snapshot(level)
    step(level, 120)
    assertEq(snapshot(level), before, "grid changed after settling")
end)

test("material far away from the ball still falls", function()
    local level = newLevel(220, 60)
    local ball = fakeBall(level, 5, 55)
    fill(level, 190, 5, 199, 9, T.SAND)
    fill(level, 160, 5, 169, 9, T.WATER)
    step(level, 400, ball)
    assertEq(count(level, T.SAND), 50, "sand count")
    assertEq(count(level, T.WATER), 50, "water count")
    assertEq(unsettledCell(level), nil, "unsettled cell")
end)

test("settled sand wakes up when its support is removed far from the ball", function()
    local level = newLevel(120, 50)
    local ball = fakeBall(level, 5, 45)
    fill(level, 80, 20, 90, 20, T.DIRT)      -- floating dirt shelf
    fill(level, 84, 15, 86, 19, T.SAND)      -- sand resting on it
    step(level, 200, ball)
    assertEq(level:getCellType(85, 19), T.SAND, "sand resting on shelf")

    step(level, 200, ball)                   -- long idle period
    for x = 80, 90 do level:setCellType(x, 20, T.EMPTY) end
    step(level, 300, ball)
    assertEq(count(level, T.SAND), 15, "sand count")
    assertEq(unsettledCell(level), nil, "unsettled cell")
    assertEq(level:getCellType(85, 19), T.EMPTY, "sand should have fallen off the shelf")
end)

---------------------------------------------------------------------------
-- Physics bodies
---------------------------------------------------------------------------

local function isSurface(level, x, y, solidNeighbours)
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local nx, ny = x + dx, y + dy
                if nx < 0 or ny < 0 or nx >= level.width or ny >= level.height then return true end
                local t = level.cells[ny][nx].type
                if not solidNeighbours[t] then return true end
            end
        end
    end
    return false
end

local function checkBodies(level, ballGX, ballGY)
    for y = 0, level.height - 1 do
        for x = 0, level.width - 1 do
            local c = level.cells[y][x]
            local t = c.type
            local where = string.format(" at (%d,%d) type %d", x, y, t)
            if c.hasPhysicsBody or c.body then
                assertTrue(c.body and c.fixture, "half-created body" .. where)
                local bx, by = c.body:getPosition()
                assertTrue(math.abs(bx - (x + 0.5) * Cell.SIZE) < 0.01, "body x" .. where)
                assertTrue(math.abs(by - (y + 0.5) * Cell.SIZE) < 0.01, "body y" .. where)
            end
            if t == T.EMPTY then
                assertTrue(not c.body, "empty cell has a body" .. where)
            elseif t == T.STONE or t == T.DIRT or t == T.ICE then
                assertTrue(c.body ~= nil, "static cell without body" .. where)
            elseif t == T.SAND or t == T.WATER then
                local nearBall = ballGX and ((x - ballGX) ^ 2 + (y - ballGY) ^ 2) <= 144
                local surface
                if t == T.SAND then
                    surface = isSurface(level, x, y, { [T.SAND] = true, [T.STONE] = true, [T.DIRT] = true, [T.ICE] = true })
                else
                    surface = isSurface(level, x, y, { [T.WATER] = true, [T.SAND] = true, [T.STONE] = true, [T.DIRT] = true, [T.ICE] = true, [T.SPRAY_WATER] = true })
                end
                local want = nearBall or surface
                if want then
                    assertTrue(c.body ~= nil, "surface/near-ball cell without body" .. where)
                else
                    assertTrue(c.body == nil, "interior cell far from ball has a body" .. where)
                end
            end
        end
    end
end

test("sand and water bodies exist on surfaces and near the ball only", function()
    local level = newLevel(100, 40)
    local ball = fakeBall(level, 20, 30)
    fill(level, 1, 30, 40, 37, T.SAND)       -- sand bed, partly near the ball
    fill(level, 60, 30, 98, 37, T.WATER)     -- water pool far from the ball
    step(level, 300, ball)
    assertEq(unsettledCell(level), nil, "unsettled cell")
    checkBodies(level, 20, 30)
end)

test("bodies follow sand that has moved", function()
    local level = newLevel(60, 40)
    local ball = fakeBall(level, 30, 20)
    fill(level, 25, 3, 34, 12, T.SAND)
    step(level, 400, ball)
    assertEq(unsettledCell(level), nil, "unsettled cell")
    checkBodies(level, 30, 20)
end)

-- Ball in water / sand bookkeeping must survive bodies being recycled
local function ballInPool(material)
    local Balls = require("src.balls")
    local Collision = require("src.collision")
    local level = newLevel(60, 40)
    local ball
    level.world:setCallbacks(
        function(a, b, coll) Collision.beginContact(a, b, coll, level, ball) end,
        function(a, b, coll) Collision.endContact(a, b, coll, level) end,
        Collision.preSolve, Collision.postSolve)
    fill(level, 10, 30, 30, 37, material)
    step(level, 5)
    ball = Balls.createBall(level.world, 200, 330, Balls.TYPES.STANDARD)
    ball.body:setUserData(ball)
    ball.body:setGravityScale(0)      -- keep it in place inside the pool
    for _ = 1, 5 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    return level, ball
end

test("ball leaves water when the water around it is gone", function()
    local level, ball = ballInPool(T.WATER)
    assertTrue(ball.inWater, "ball should be in water")
    -- Remove the pool and pour water far away in the same frame, so the pool's
    -- bodies get reused for the new water
    for y = 30, 37 do for x = 10, 30 do level:setCellType(x, y, T.EMPTY) end end
    fill(level, 40, 30, 58, 37, T.WATER)
    for _ = 1, 5 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    assertTrue(not ball.inWater, "ball still thinks it is in water")
end)

test("ball leaves water when a touching water body moved next to it first", function()
    local Balls = require("src.balls")
    local Collision = require("src.collision")
    local level = newLevel(40, 40)
    local ball
    level.world:setCallbacks(
        function(a, b, coll) Collision.beginContact(a, b, coll, level, ball) end,
        function(a, b, coll) Collision.endContact(a, b, coll, level) end,
        Collision.preSolve, Collision.postSolve)
    -- a small block of water exactly where the ball is (ball covers cells 19-20, 34-35)
    for y = 34, 35 do for x = 19, 20 do level:setCellType(x, y, T.WATER) end end
    ball = Balls.createBall(level.world, 200, 350, Balls.TYPES.STANDARD)
    ball.body:setUserData(ball)
    ball.body:setGravityScale(0)
    for _ = 1, 3 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    assertTrue(ball.inWater, "ball should be in water")
    -- water moves from a cell under the ball to a cell it still touches: the
    -- body is reused there and its contact with the ball never ends
    level:setCellType(19, 34, T.EMPTY)
    level:setCellType(21, 34, T.WATER)
    for _ = 1, 3 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    -- now all the water goes away
    for y = 33, 36 do for x = 17, 22 do level:setCellType(x, y, T.EMPTY) end end
    for _ = 1, 3 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    assertTrue(not ball.inWater, "ball still thinks it is in water")
end)

test("switching the ball type keeps the water state right", function()
    local Balls = require("src.balls")
    local level, ball = ballInPool(T.WATER)
    local function switch(t)
        local newBall = Balls.changeBallType(ball, level.world, t)
        ball.body:destroy()
        ball = newBall
        ball.body:setUserData(ball)
        ball.body:setGravityScale(0)
    end
    -- the world callbacks read the ball through this upvalue-free lookup
    level.world:setCallbacks(
        function(a, b, coll) require("src.collision").beginContact(a, b, coll, level, ball) end,
        function(a, b, coll) require("src.collision").endContact(a, b, coll, level) end)
    switch(Balls.TYPES.HEAVY)
    for _ = 1, 3 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    assertTrue(ball.inWater, "new ball should be in water")
    for y = 30, 37 do for x = 10, 30 do level:setCellType(x, y, T.EMPTY) end end
    for _ = 1, 3 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    assertTrue(not ball.inWater, "new ball still thinks it is in water")
end)

test("ball leaves sand when the sand around it is gone", function()
    local level, ball = ballInPool(T.SAND)
    assertTrue(ball.inSand, "ball should be in sand")
    for y = 30, 37 do for x = 10, 30 do level:setCellType(x, y, T.EMPTY) end end
    fill(level, 40, 30, 58, 37, T.SAND)
    for _ = 1, 5 do level:updatePhysicsBodies(ball); level.world:update(DT) end
    assertTrue(not ball.inSand, "ball still thinks it is in sand")
end)

---------------------------------------------------------------------------
-- Renderer bookkeeping
---------------------------------------------------------------------------

test("per-type render sets match the grid", function()
    local level = newLevel(60, 40)
    fill(level, 20, 5, 30, 12, T.SAND)
    fill(level, 35, 5, 45, 12, T.WATER)
    fill(level, 10, 30, 15, 31, T.DIRT)
    step(level, 150)

    local seen = {}
    for t, bucket in pairs(level.cellsByType) do
        for k, v in pairs(bucket) do
            local c = type(v) == "table" and v or k
            assertEq(level.cells[c.y][c.x].type, t, string.format("render set type at (%d,%d)", c.x, c.y))
            local key = c.y * level.width + c.x
            assertTrue(not seen[key], "cell listed twice in render sets")
            seen[key] = true
        end
    end
    for y = 0, level.height - 1 do
        for x = 0, level.width - 1 do
            if level.cells[y][x].type ~= T.EMPTY then
                assertTrue(seen[y * level.width + x], string.format("cell (%d,%d) missing from render sets", x, y))
            end
        end
    end
end)

test("static canvas repaint of changed cells matches a full rebuild", function()
    local Renderer = require("src.renderer")
    Renderer.initSpriteBatches()
    local level = newLevel(40, 30)
    fill(level, 5, 15, 34, 27, T.DIRT)
    fill(level, 15, 10, 20, 14, T.STONE)
    fill(level, 25, 12, 28, 14, T.ICE)
    level:initializeGrass()
    Renderer.buildStaticCanvas(level)

    -- carve a crater, remove stone and ice, add new static cells
    for y = 14, 20 do for x = 8, 14 do level:setCellType(x, y, T.EMPTY) end end
    level:setCellType(17, 12, T.EMPTY)
    level:setCellType(26, 13, T.WATER)
    level:setCellType(30, 5, T.STONE)
    level:setCellType(31, 5, T.DIRT)
    assertTrue(#level.staticCanvasChanged > 0, "changes should be queued for repaint")
    Renderer.patchStaticCanvas(level)
    local patched = Renderer.staticCanvas:newImageData()

    level.staticCanvasDirty = true
    Renderer.buildStaticCanvas(level)
    local full = Renderer.staticCanvas:newImageData()

    for py = 0, full:getHeight() - 1 do
        for px = 0, full:getWidth() - 1 do
            local r1, g1, b1, a1 = patched:getPixel(px, py)
            local r2, g2, b2, a2 = full:getPixel(px, py)
            local d = math.max(math.abs(r1 - r2), math.abs(g1 - g2), math.abs(b1 - b2), math.abs(a1 - a2))
            assertTrue(d <= 1 / 255 + 1e-6, string.format("pixel (%d,%d) differs", px, py))
        end
    end
end)

return tests
