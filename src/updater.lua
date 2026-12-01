-- updater.lua - Cell update utilities

local CellTypes = require("src.cell_types")
local Cell = require("cell")

local Updater = {}

local EMPTY = CellTypes.TYPES.EMPTY
local STONE = CellTypes.TYPES.STONE

-- Simulate the cells inside the chunks' dirty rects (Noita-style).
-- Rects collected during the previous frame (cell changes wake their 3x3
-- neighbourhood, see Level:wakeRect) become this frame's work; chunks with an
-- empty rect sleep. Rows are processed bottom to top across the whole level so
-- falling material behaves the same as a full-grid scan, alternating the
-- horizontal direction per row and frame to avoid a left/right bias.
-- Returns the number of cells simulated and the number of active chunks.
function Updater.updateCells(level, dt)
    local chunks, cols, rows = level.chunks, level.chunkCols, level.chunkRows
    local cells = level.cells
    local frame = level.frameCount

    -- Promote next-frame rects to current and reset them
    local activeChunks = 0
    for i = 1, #chunks do
        local ch = chunks[i]
        ch.curMinX, ch.curMinY, ch.curMaxX, ch.curMaxY = ch.nextMinX, ch.nextMinY, ch.nextMaxX, ch.nextMaxY
        ch.nextMinX, ch.nextMinY, ch.nextMaxX, ch.nextMaxY = 1, 1, 0, 0
        if ch.curMinX <= ch.curMaxX then activeChunks = activeChunks + 1 end
    end
    if activeChunks == 0 then return 0, 0 end

    local simulated = 0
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
                            cell:update(dt, level)
                            simulated = simulated + 1
                        end
                    end
                end
            end
        end
    end

    return simulated, activeChunks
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

            local isSolid = ct ~= nil and
                            ct ~= CellTypes.TYPES.EMPTY and
                            ct ~= CellTypes.TYPES.WATER and
                            ct ~= CellTypes.TYPES.VISUAL_SAND and
                            ct ~= CellTypes.TYPES.VISUAL_DIRT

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
                    belowSolid = bt ~= nil and
                                 bt ~= CellTypes.TYPES.EMPTY and
                                 bt ~= CellTypes.TYPES.WATER and
                                 bt ~= CellTypes.TYPES.VISUAL_SAND and
                                 bt ~= CellTypes.TYPES.VISUAL_DIRT
                end
                if belowSolid then
                    shouldSettle = true
                end
            end
        end

        -- Safety fallback: discard when lifetime expires (grain never found a surface)
        local shouldRemove = outOfBounds or (cell.lifetime >= maxLifetime)

        if shouldSettle then
            settleSandGrain(level, gx, gy, cell.type, cell.settleType)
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
