-- tests/boulder_test.lua - Destructible boulders: explosions push them and cut
-- pixels out of them; pieces that break off become boulders of their own.

local Arena = require("tests.arena")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Boulder = require("src.boulder")
local Barrel = require("src.barrel")
local PixelMask = require("src.pixel_mask")

local T = CellTypes.TYPES
local FULL = 208 -- pixels in an intact boulder (16 x 18 mask)

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

-- 80 x 50 arena, stone floor from row 40, one boulder resting on it at x=400
local function boulderArena()
    local a = Arena.new(80, 50)
    a:fill(1, 40, 78, 47, T.STONE)
    local b = Boulder.new(a.world, 400, 360, 60)
    a.level.boulders = { b }
    a:run(120) -- settle
    return a, b
end

local function totalPixels(level)
    local n = 0
    for _, b in ipairs(level.boulders) do n = n + b.mask.count end
    return n
end

---------------------------------------------------------------------------
-- Pixel masks
---------------------------------------------------------------------------

test("pixel mask: components split pieces and rects cover every pixel once", function()
    local m = PixelMask.new(6, 4)
    -- two blobs: an L on the left, a bar on the right
    for _, p in ipairs({ { 0, 0 }, { 0, 1 }, { 0, 2 }, { 1, 2 }, { 4, 0 }, { 4, 1 }, { 4, 2 }, { 4, 3 } }) do
        PixelMask.set(m, p[1], p[2], 1)
    end
    local pieces = PixelMask.components(m)
    assertTrue(#pieces == 2, "pieces " .. #pieces)
    assertTrue(pieces[1].count == 4 and pieces[2].count == 4, "piece sizes")
    local covered = 0
    for _, r in ipairs(PixelMask.rects(m)) do covered = covered + r.w * r.h end
    assertTrue(covered == m.count, "rects cover " .. covered .. " of " .. m.count)
end)

test("an intact boulder keeps its circle collider and looks like the old art", function()
    local a, b = boulderArena()
    assertTrue(b.intact, "should be intact")
    local fixtures = b.body:getFixtures()
    assertTrue(#fixtures == 1 and fixtures[1]:getShape():getType() == "circle", "intact boulder must be a circle")
    -- the art is 80 x 90 units: 16 x 18 pixels with the outline of the SVG bands
    assertTrue(b.mask.count == FULL, "pixel count " .. b.mask.count)
    local _, by = b.body:getPosition()
    -- circle radius 27 resting on the floor at y=400
    assertTrue(math.abs(by - 373) < 2, string.format("rests at y %.1f", by))
end)

---------------------------------------------------------------------------
-- Explosions
---------------------------------------------------------------------------

test("a distant explosion does nothing to a boulder", function()
    local a, b = boulderArena()
    a.level:queueBlast(100, 300, 80)
    a:run(1)
    assertTrue(b.intact and b.mask.count == FULL, "boulder changed")
    local vx, vy = b.body:getLinearVelocity()
    assertTrue(math.abs(vx) < 1 and math.abs(vy) < 1, "boulder moved")
end)

test("an explosion just out of carving reach pushes the boulder away", function()
    local a, b = boulderArena()
    a.level:queueBlast(300, 370, 80) -- 100 px to the left: pushes, doesn't cut
    a:run(1)
    assertTrue(b.intact, "should not be cut")
    local vx, vy = b.body:getLinearVelocity()
    assertTrue(vx > 50, string.format("pushed right, vx %.1f", vx))
    assertTrue(vy < 0, string.format("lifted, vy %.1f", vy))
end)

test("an explosion at the edge cuts pixels out, the rest stays one boulder", function()
    local a, b = boulderArena()
    local massBefore = b.body:getMass()
    a.level:queueBlast(340, 370, 80) -- carve radius 48 reaches ~12 px into the boulder
    a:run(1)
    assertTrue(not b.intact, "should be damaged")
    assertTrue(b.mask.count < FULL and b.mask.count > 120, "pixels left " .. b.mask.count)
    assertTrue(#a.level.boulders == 1, "pieces " .. #a.level.boulders)
    for _, f in ipairs(b.body:getFixtures()) do
        assertTrue(f:getShape():getType() == "polygon", "damaged boulder must be built from boxes")
        assertTrue(f:getUserData() == b, "fixture user data")
    end
    -- mass shrinks with the pixels (same mass per pixel as the intact boulder)
    local expected = massBefore * b.mask.count / FULL
    assertTrue(math.abs(b.body:getMass() - expected) < expected * 0.02,
        string.format("mass %.3f, expected %.3f", b.body:getMass(), expected))
    assertTrue(#a.level.visualSandCells > 0, "no crumbs flew off")
end)

test("a blast through the middle splits the boulder into pieces that land on the floor", function()
    local a = Arena.new(80, 50)
    a:fill(1, 40, 78, 47, T.STONE)
    local b = Boulder.new(a.world, 400, 360, 60)
    a.level.boulders = { b }
    a:run(120)
    -- a thin vertical cut: tiny blasts down the middle column
    for y = 330, 400, 4 do a.level:queueBlast(400, y, 6) end
    a:run(1)
    assertTrue(#a.level.boulders >= 2, "boulder did not split: " .. #a.level.boulders)
    assertTrue(totalPixels(a.level) < FULL, "pixels should be removed")
    a:run(240)
    for i, piece in ipairs(a.level.boulders) do
        local x, y = piece:getPosition()
        assertTrue(y < 400 and y > 300, string.format("piece %d at (%.1f, %.1f) is not on the floor", i, x, y))
        assertTrue(not piece.intact, "piece should be damaged")
    end
end)

test("a blast right on the boulder destroys it; crumbs keep its stone in the world", function()
    local a, b = boulderArena()
    local stoneBefore = a:count(T.STONE)
    a.level:queueBlast(400, 370, 150) -- carve radius 90 covers the whole boulder
    a:run(1)
    assertTrue(#a.level.boulders == 0, "boulder should be gone")
    assertTrue(b.body == nil, "body should be destroyed")
    a:run(400) -- crumbs fly, fall and settle
    local settled = a:count(T.STONE) - stoneBefore
    -- 208 pixels of 3x3 px = 1872 px^2 = ~18 cells; a crumb that lands on
    -- another crumb's spot or flies off the map is lost, most should land
    assertTrue(settled >= 9, "only " .. settled .. " stone cells settled from the crumbs")
end)

test("an exploding ball cuts into a boulder it hits", function()
    local a, b = boulderArena()
    local ball = a:addBall(25, 36, Balls.TYPES.EXPLODING)
    ball:shoot({ x = 1, y = 0 }, 1500)
    a:run(120)
    local cut = (#a.level.boulders ~= 1) or (not a.level.boulders[1].intact)
    assertTrue(cut, "boulder untouched by the exploding ball")
end)

test("an exploding barrel next to a boulder cuts and pushes it", function()
    local a, b = boulderArena()
    local barrel = Barrel.new(a.world, 350, 380)
    a.level.barrels = { barrel }
    a:run(30)
    barrel.armed = true
    barrel.pendingExplosion = true
    a:run(2)
    assertTrue(not b.intact, "barrel did not cut the boulder")
    local vx = b.body and b.body:getLinearVelocity() or 0
    local moved = false
    for _, piece in ipairs(a.level.boulders) do
        local pvx = piece.body:getLinearVelocity()
        if pvx > 30 then moved = true end
    end
    assertTrue(moved, "no boulder piece pushed away from the barrel (vx " .. vx .. ")")
end)

test("boulders and their pieces draw without errors", function()
    local a, b = boulderArena()
    b:draw(false)
    a.level:queueBlast(370, 370, 80)
    a:run(1)
    for _, piece in ipairs(a.level.boulders) do piece:draw(true) end
end)

return tests
