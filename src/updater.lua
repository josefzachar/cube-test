-- updater.lua - Cell update utilities

local CellTypes = require("src.cell_types")
local Cell = require("cell")

local Updater = {}

local EMPTY = CellTypes.TYPES.EMPTY
local STONE = CellTypes.TYPES.STONE

-- The world's bottom edge is open: loose stuff reaching the bottom row falls
-- out of the world and is gone (a pit bored down to the void kept a pile of
-- gold nobody could reach - the ball is lost there - and water pooled on the
-- edge for ever). Generated levels end in a row of stone: only what fell
-- there gets here.
do
    local T = CellTypes.TYPES
    Updater.FALLS_OUT = { [T.SAND] = true, [T.WATER] = true, [T.SPRAY_WATER] = true, [T.NUGGET] = true,
                          [T.POWDER] = true, [T.LAVA] = true }
end
local PUFF = { [CellTypes.TYPES.SAND] = true, [CellTypes.TYPES.NUGGET] = true, [CellTypes.TYPES.POWDER] = true }
function Updater.fallOut(level, x, y, t)
    level:setCellType(x, y, EMPTY)
    level:wakeRect(x - 1, y - 1, x + 1, y)
    if t == CellTypes.TYPES.NUGGET then require("src.gold").lost(x, y) end
    -- (a puff of dust where loose grains drop out: seen, not every grain)
    if PUFF[t] and math.random() < 0.3 and level:getCellType(x, y - 1) == EMPTY then
        require("src.fire").createSmoke(level, x, y - 1)
    end
end

-- Simulate the cells inside the chunks' dirty rects (Noita-style).
-- Rects collected during the previous frame (cell changes wake their 3x3
-- neighbourhood, see Level:wakeRect) become this frame's work; chunks with an
-- empty rect sleep. Rows are processed bottom to top across the whole level so
-- falling material behaves the same as a full-grid scan, alternating the
-- horizontal direction per row and frame to avoid a left/right bias.
-- Returns the number of cells simulated and the number of active chunks.
-- Far from the camera the world runs slower: a chunk more than FAR_MARGIN
-- cells off the screen (the renderer's view: level.viewMinX...) is
-- simulated one step in FAR_EVERY - its work waits in its rect, nothing is
-- lost, it only happens slower where nobody sees it. Without a view (tests,
-- the bot's simulations) everything runs every step.
Updater.FAR_MARGIN = 24
Updater.FAR_EVERY = 3

function Updater.updateCells(level, dt)
    local chunks, cols, rows = level.chunks, level.chunkCols, level.chunkRows
    local cells = level.cells
    local frame = level.frameCount
    local vx0, vy0, vx1, vy1
    if level.viewMinX and Updater.FAR_EVERY > 1 then
        local m = Updater.FAR_MARGIN
        vx0, vy0, vx1, vy1 = level.viewMinX - m, level.viewMinY - m, level.viewMaxX + m, level.viewMaxY + m
    end

    -- Promote next-frame rects to current and reset them (a far chunk out
    -- of its turn keeps its rect for later)
    local activeChunks = 0
    for i = 1, #chunks do
        local ch = chunks[i]
        local far = vx0 and ch.nextMinX <= ch.nextMaxX and (frame + i) % Updater.FAR_EVERY ~= 0
            and (ch.nextMaxX < vx0 or ch.nextMinX > vx1 or ch.nextMaxY < vy0 or ch.nextMinY > vy1)
        if far then
            ch.curMinX, ch.curMinY, ch.curMaxX, ch.curMaxY = 1, 1, 0, 0
        else
            ch.curMinX, ch.curMinY, ch.curMaxX, ch.curMaxY = ch.nextMinX, ch.nextMinY, ch.nextMaxX, ch.nextMaxY
            ch.nextMinX, ch.nextMinY, ch.nextMaxX, ch.nextMaxY = 1, 1, 0, 0
        end
        if ch.curMinX <= ch.curMaxX then activeChunks = activeChunks + 1 end
    end
    if activeChunks == 0 then return 0, 0 end

    local simulated = 0
    local lastRow, FALLS_OUT = level.height - 1, Updater.FALLS_OUT
    for cr = rows - 1, 0, -1 do
        local base = cr * cols
        -- Vertical extent of the dirty rects in this chunk row
        local top, bottom = math.huge, -1
        for cc = 1, cols do
            local ch = chunks[base + cc]
            if ch.curMinX <= ch.curMaxX then
                if ch.curMinY < top then top = ch.curMinY end
                if ch.curMaxY > bottom then bottom = ch.curMaxY end
            end
        end

        for y = bottom, top, -1 do
            local row = cells[y]
            local leftToRight = (y + frame) % 2 == 0
            local ccFrom, ccTo, ccStep = 1, cols, 1
            if not leftToRight then ccFrom, ccTo, ccStep = cols, 1, -1 end
            for cc = ccFrom, ccTo, ccStep do
                local ch = chunks[base + cc]
                if ch.curMinX <= ch.curMaxX and y >= ch.curMinY and y <= ch.curMaxY then
                    local xFrom, xTo, xStep = ch.curMinX, ch.curMaxX, 1
                    if not leftToRight then xFrom, xTo, xStep = ch.curMaxX, ch.curMinX, -1 end
                    for x = xFrom, xTo, xStep do
                        local cell = row[x]
                        local t = cell.type
                        if t ~= EMPTY and t ~= STONE and cell.lastFrame ~= frame then
                            cell.lastFrame = frame
                            if y == lastRow and FALLS_OUT[t] then
                                Updater.fallOut(level, x, y, t)
                            else
                                cell:update(dt, level)
                            end
                            simulated = simulated + 1
                        end
                    end
                end
            end
        end
    end

    return simulated, activeChunks
end

-- What a flying grain can't come to rest on: air, liquids, smoke and steam,
-- fire, gas (snow settled on steam stayed hanging in the air when it rose)
local NO_REST = {}
do
    local T = require("src.cell_types").TYPES
    for _, t in ipairs({ T.EMPTY, T.WATER, T.SPRAY_WATER, T.VISUAL_SAND, T.VISUAL_DIRT,
                         T.SMOKE, T.FIRE, T.GAS }) do
        if t then NO_REST[t] = true end
    end
end

-- Try to place a sand grain back into the grid exactly at (gx, gy).
-- Only places if that cell is currently empty (no upward stacking that causes towers).
-- settleType: what the grain becomes (default: sand, or dirt for dirt grains)
local function settleSandGrain(level, gx, gy, cellType, settleType)
    local CellTypes = require("src.cell_types")
    local realType = CellTypes.TYPES.SAND
    if cellType == CellTypes.TYPES.VISUAL_DIRT then
        realType = CellTypes.TYPES.DIRT
    end
    realType = settleType or realType

    if gx < 0 or gx >= level.width or gy < 0 or gy >= level.height then
        return false
    end

    if level.cells[gy] and level.cells[gy][gx] then
        if level:getCellType(gx, gy) == CellTypes.TYPES.EMPTY then
            level:setCellType(gx, gy, realType)
            return true
        end
    end
    return false
end

-- Update visual sand cells with optimized boundary checks
function Updater.updateVisualSand(level, dt)
    local levelWidth = level.width * Cell.SIZE
    local levelHeight = level.height * Cell.SIZE
    local gravity = 500
    local CellTypes = require("src.cell_types")

    local i = 1
    while i <= #level.visualSandCells do
        local cell = level.visualSandCells[i]
        local maxLifetime = cell.maxLifetime or 6.0

        -- Update position
        cell.visualX = cell.visualX + cell.velocityX * dt
        cell.visualY = cell.visualY + cell.velocityY * dt

        -- Apply gravity
        cell.velocityY = cell.velocityY + gravity * dt

        -- Fade alpha over lifetime
        cell.lifetime = (cell.lifetime or 0) + dt
        cell.alpha = math.max(0, 1 - (cell.lifetime / maxLifetime))

        -- Current grid position
        local gx = math.floor(cell.visualX / Cell.SIZE)
        local gy = math.floor(cell.visualY / Cell.SIZE)

        local outOfBounds = cell.visualX < 0 or cell.visualX >= levelWidth or
                            cell.visualY >= levelHeight

        local shouldSettle = false

        if not outOfBounds and cell.velocityY > 50 and cell.willSettle then
            -- Only settle when the grain is mostly falling vertically.
            -- Grains still flying sideways (freshly launched) will skip this
            -- and only get another chance once gravity has curved them downward.
            local spd = math.sqrt(cell.velocityX * cell.velocityX + cell.velocityY * cell.velocityY)
            local verticalFraction = (spd > 0) and (cell.velocityY / spd) or 0
            if verticalFraction < 0.7 then
                i = i + 1
                goto continueVisualSand
            end

            -- Determine type of the grain's current grid cell
            local ct = nil
            if gy >= 0 and gy < level.height and gx >= 0 and gx < level.width then
                local cur = level.cells[gy] and level.cells[gy][gx]
                ct = cur and level:getCellType(gx, gy)
            end

            local isSolid = ct ~= nil and not NO_REST[ct]

            if isSolid then
                -- Grain tunnelled into solid (fast movement) — back up one row
                local aboveY = gy - 1
                if aboveY >= 0 and aboveY < level.height then
                    local aboveCell = level.cells[aboveY] and level.cells[aboveY][gx]
                    local at = aboveCell and level:getCellType(gx, aboveY)
                    if at == CellTypes.TYPES.EMPTY then
                        shouldSettle = true
                        gy = aboveY -- settle one row above the solid
                    end
                end
            elseif ct == CellTypes.TYPES.EMPTY then
                -- Normal case: grain is in empty air, check one row below
                local belowY = gy + 1
                local belowSolid = false
                if belowY >= level.height then
                    belowSolid = true
                elseif belowY >= 0 and gx >= 0 and gx < level.width then
                    local belowCell = level.cells[belowY] and level.cells[belowY][gx]
                    local bt = belowCell and level:getCellType(gx, belowY)
                    belowSolid = bt ~= nil and not NO_REST[bt]
                end
                if belowSolid then
                    shouldSettle = true
                end
            end
        end

        -- Safety fallback: discard when lifetime expires (grain never found a surface)
        local shouldRemove = outOfBounds or (cell.lifetime >= maxLifetime)

        if shouldSettle then
            local placed = settleSandGrain(level, gx, gy, cell.type, cell.settleType)
            -- (a burning crumb of timber settles burning: src/beam.lua)
            if placed and cell.burnT and level:getCellType(gx, gy) == CellTypes.TYPES.BEAM then
                local Beam = require("src.beam")
                if Beam.ignite(level, gx, gy) and Beam.burning[gx .. "," .. gy] then Beam.burning[gx .. "," .. gy].t = cell.burnT end
            end
            shouldRemove = true
        end

        if shouldRemove then
            local lastIndex = #level.visualSandCells
            if i < lastIndex then
                level.visualSandCells[i] = level.visualSandCells[lastIndex]
                level.visualSandCells[lastIndex] = nil
            else
                level.visualSandCells[i] = nil
            end
        else
            i = i + 1
        end
        ::continueVisualSand::
    end
end

return Updater
