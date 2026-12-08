-- water.lua - Water cell behavior and utilities

local CellTypes = require("src.cell_types")
local WATER = CellTypes.TYPES.WATER
local SPRAY_WATER = CellTypes.TYPES.SPRAY_WATER
local EMPTY = CellTypes.TYPES.EMPTY
local SALT = CellTypes.TYPES.SALT
local Salt, Frost, Mud -- (required at the first update: src/salt.lua requires nothing of this, but keep the load order free)

local Water = {}

-- Add a pool of water at the specified position
function Water.createPool(level, x, y, width, height)
    -- Create a rectangular pool of water
    local startX = x - math.floor(width / 2)
    local endX = startX + width - 1
    local startY = y - math.floor(height / 2)
    local endY = startY + height - 1
    
    for py = startY, endY do
        for px = startX, endX do
            if px >= 0 and px < level.width and py >= 0 and py < level.height then
                level:setCellType(px, py, WATER)
            end
        end
    end
end

-- Create water physics for a cell
function Water.createPhysics(cell, world, skipBody)
    if skipBody then
        -- Don't create physics body for interior cells
        cell.body = nil
        cell.shape = nil
        cell.fixture = nil
        cell.hasPhysicsBody = false
        return
    end
    
    -- Water cells are static but have special properties
    cell.body = love.physics.newBody(world, cell.x * cell.SIZE + cell.SIZE/2, cell.y * cell.SIZE + cell.SIZE/2, "static")
    cell.shape = love.physics.newRectangleShape(cell.SIZE, cell.SIZE)
    cell.fixture = love.physics.newFixture(cell.body, cell.shape)
    cell.fixture:setUserData("water")
    cell.hasPhysicsBody = true
    
    -- Make water very slippery with medium restitution
    cell.fixture:setFriction(0.05)
    cell.fixture:setRestitution(0.3)
    
    -- Set sensor to true so the ball can pass through but still detect collisions
    cell.fixture:setSensor(true)
end

-- Update water cell behavior
-- Works for both WATER and SPRAY_WATER: the moved copy keeps the source type.
Water.DISPERSION = 6 -- cells water runs sideways in one step (toward a drop)
Water.LOOK = 32      -- how far along it sees a drop (lower water, an edge)
Water.WAKE = 4       -- cells along a move wakes (the water there may see a drop now)

-- Pressure: water running out of the bottom of a body of water (a hole in a
-- tank) is pushed out by the whole body - the surface sinks level, it isn't
-- a well drained down the column over the hole (that made a funnel, the
-- water poured out like sand). The cell (x, y) it left is filled at once and
-- the gap goes to the surface: a surface cell of the same body (along the
-- surface row, within PRESS_REACH) goes instead.
Water.PRESS_REACH = 40
function Water.press(level, x, y)
    if level:getCellType(x, y - 1) ~= WATER then return end -- (not under water)
    local ty = y - 1
    while ty > 0 and level:getCellType(x, ty - 1) == WATER do ty = ty - 1 end
    if ty == y - 1 then return end -- (a single cell: nothing presses)
    -- a surface cell along the top row, either way, the body all the way
    local d = math.random() < 0.5 and -1 or 1
    local pick
    for pass = 1, 2 do
        local dd = pass == 1 and d or -d
        local reach = math.random(1, Water.PRESS_REACH)
        for k = 1, reach do
            local cx = x + dd * k
            if level:getCellType(cx, ty) ~= WATER then break end
            if level:getCellType(cx, ty - 1) == EMPTY then pick = cx end
        end
        if pick then break end
    end
    if not pick then
        if level:getCellType(x, ty - 1) ~= EMPTY then return end
        pick = x
    end
    level:setCellType(pick, ty, EMPTY)
    level:setCellType(x, y, WATER)
    level:wakeRect(pick - Water.WAKE, ty - 1, pick + Water.WAKE, ty)
end

-- Water from (x, y) to (nx, ny), flowing d; the water along its row may
-- see a way down now
function Water.move(level, x, y, nx, ny, d, t)
    level:setCellType(x, y, EMPTY)
    level:setCellType(nx, ny, t)
    level.cells[ny][nx].flowDir = d
    level:wakeRect(x - Water.WAKE, y - 1, x + Water.WAKE, y)
    return true
end

function Water.update(cell, dt, level)
    -- Cache level properties
    local levelHeight = level.height
    local levelWidth = level.width
    local x, y = cell.x, cell.y
    local myType = cell.type  -- preserve WATER or SPRAY_WATER when moving

    -- (the modules, once: a require per water update cost more than the rest)
    if not Salt then Salt, Frost, Mud = require("src.salt"), require("src.frost"), require("src.mud") end

    -- Water dissolves rock salt (src/salt.lua) - only where there is salt
    local counts = level.typeCount
    if (not counts or (counts[SALT] or 0) > 0) and Salt.dissolve(level, x, y) then return true end

    -- Below zero (src/frost.lua): sprayed drops fall as snow, running water
    -- runs a while and then sets
    if (level.temperature or 15) < 0 then
        if myType == SPRAY_WATER and Frost.spray(level, x, y) then return true end
        if Frost.water(level, x, y, dt) then return true end
    end

    -- Sprayed water (sprinklers, the water ball) soaks into the sand it
    -- lands on: mud (src/mud.lua). (Pooled water leaves sand alone.)
    if myType == SPRAY_WATER and Mud.soak(level, x, y) then return true end

    -- Early return if at bottom of level
    if y >= levelHeight - 1 then
        return false
    end

    -- Get cell types
    local belowType = level.cells[y + 1][x].type

    -- Check if there's empty space below
    if belowType == EMPTY then
        -- Fall straight down
        level:setCellType(x, y, EMPTY)
        level:setCellType(x, y + 1, myType)
        level.cells[y + 1][x].fellAt = level.frameCount -- (a falling stream: src/water.lua below)
        Water.press(level, x, y)
        -- (the water along its row - as far as water looks for a drop -
        -- may see the way down open now: a 3x3 wake left it asleep beside
        -- a hole)
        -- (only where it leaves a body of water: a falling stream doesn't
        -- wake a wide strip every step)
        local row = level.cells[y]
        local l, r = row[x - 1], row[x + 1]
        if (l and (l.type == WATER or l.type == SPRAY_WATER)) or (r and (r.type == WATER or r.type == SPRAY_WATER)) then
            level:wakeRect(x - Water.LOOK, y - 1, x + Water.LOOK, y)
        end
        return true -- Cell changed
    end

    -- Water runs, it doesn't pour like sand: it keeps the way it flows
    -- (cell.flowDir) and runs up to DISPERSION cells that way in a step -
    -- so a stream landing spreads flat instead of piling up in two mounds,
    -- and a tank emptying through a hole sinks level instead of draining
    -- as a funnel. Blocked, it turns round.
    local dir = cell.flowDir or (math.random() < 0.5 and -1 or 1)
    local cells = level.cells
    local below = cells[y + 1]
    -- on top of water that is falling (a stream): it falls with it next
    -- step - it doesn't run off sideways in mid-air (each cell of a thin
    -- stream stepped aside and the stream from a small hole sprayed out)
    local under = below[x]
    if (under.type == WATER or under.type == SPRAY_WATER) and under.fellAt
       and level.frameCount - under.fellAt <= 1 then
        cell.fellAt = level.frameCount -- (part of the stream: the water above waits too)
        level:wakeRect(x, y, x, y)
        return false
    end
    -- down a slope: diagonally, the way it flows first
    for pass = 1, 2 do
        local d = pass == 1 and dir or -dir
        local nx = x + d
        if nx >= 0 and nx < levelWidth and below[nx].type == EMPTY then
            return Water.move(level, x, y, nx, y + 1, d, myType)
        end
    end
    -- along, toward somewhere lower: a drop (air under the run) within
    -- LOOK cells - it runs up to DISPERSION cells toward it in a step. No
    -- drop in reach: it stays (a level surface rests - a gap of a cell in
    -- the top row doesn't shimmer for ever; a mound has drops beside it: it
    -- flattens)
    local row = cells[y]
    -- under water (water above it) and held in a body (something - water,
    -- a wall - on the other side): pressed into an empty cell beside it - a
    -- hole in the deep (salt dissolved, a wall broken) fills. (Not a falling
    -- stream: air on both sides - each cell of it stepped aside and the thin
    -- stream from a small hole sprayed out sideways.)
    local above = cells[y - 1] and cells[y - 1][x]
    if above and (above.type == WATER or above.type == SPRAY_WATER) then
        for pass = 1, 2 do
            local d = pass == 1 and dir or -dir
            local side, back = row[x + d], row[x - d]
            if side and side.type == EMPTY and back and back.type ~= EMPTY then
                return Water.move(level, x, y, x + d, y, d, myType)
            end
        end
    end
    local waiting = false
    for pass = 1, 2 do
        local d = pass == 1 and dir or -dir
        for k = 1, Water.LOOK do
            local nx = x + d * k
            if nx < 0 or nx >= levelWidth then break end
            local t = row[nx].type
            if t ~= EMPTY then
                -- (water in the way that is about to fall: the way opens
                -- next step - stay awake to see it)
                if (t == WATER or t == SPRAY_WATER) and below[nx].type == EMPTY then waiting = true
                elseif k > 1 and below[nx].type == EMPTY then
                    -- a hollow under what blocks the way: up to it, it
                    -- falls in diagonally
                    return Water.move(level, x, y, x + d * (k - 1 < Water.DISPERSION and k - 1 or Water.DISPERSION), y, d, myType)
                end
                break
            end
            if below[nx].type == EMPTY then
                return Water.move(level, x, y, x + d * (k < Water.DISPERSION and k or Water.DISPERSION), y, d, myType)
            end
        end
    end
    if waiting then level:wakeRect(x, y, x, y) end
    cell.flowDir = nil -- (still: a new way when it moves again)

    -- SPRAY_WATER that can't move anymore has settled → promote to real WATER
    -- so the ball can float on it just like level-placed water.
    if myType == SPRAY_WATER then
        level:setCellType(x, y, WATER)
        return true
    end

    return false -- Water didn't move
end

-- Note: conversion of settled SPRAY_WATER → WATER happens here so the ball
-- can eventually float on water it sprayed once it has come to rest.

-- Ensure cell has a physics body
function Water.ensurePhysicsBody(cell, world)
    if not cell.hasPhysicsBody then
        Water.createPhysics(cell, world, false)
    end
end

-- Remove physics body from cell
function Water.removePhysicsBody(cell)
    if cell.hasPhysicsBody then
        if cell.fixture then cell.fixture:destroy() end
        if cell.body then cell.body:destroy() end
        cell.body = nil
        cell.shape = nil
        cell.fixture = nil
        cell.hasPhysicsBody = false
    end
end

return Water
