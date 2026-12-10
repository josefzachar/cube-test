-- fire.lua - Fire and smoke behavior for Square Golf

local CellTypes = require("src.cell_types")

local Fire = {}

-- Table to track fire cells and their lifetimes
Fire.fireCells = {}

-- The tables' key of a cell (a number: a string per lookup was an
-- allocation each - a steam jet is a thousand cells a frame)
function Fire.key(x, y) return y * 65536 + x end
local key_ = Fire.key

-- Table to track smoke cells and their lifetimes
Fire.smokeCells = {}

-- Table to track steam cells and their lifetimes
Fire.steamCells = {}

-- Initialize fire at a specific position
function Fire.createFire(level, x, y)
    -- (a portal never burns: a blast's flames go round it)
    if level:getCellType(x, y) == CellTypes.TYPES.WIN_HOLE then return end
    -- Set the cell type to fire
    level:setCellType(x, y, CellTypes.TYPES.FIRE)
    
    -- Add to fire cells table with lifetime
    local key = key_(x, y)
    Fire.fireCells[key] = {
        x = x,
        y = y,
        lifetime = CellTypes.PROPERTIES[CellTypes.TYPES.FIRE].lifetime
    }
end

-- Put out the fire at (x, y): it turns into steam. Returns true if there was fire.
function Fire.douse(level, x, y)
    if level:getCellType(x, y) ~= CellTypes.TYPES.FIRE then return false end
    Fire.fireCells[key_(x, y)] = nil
    Fire.createSteam(level, x, y)
    return true
end

-- Create steam at a specific position
function Fire.createSteam(level, x, y, jet)
    -- Set the cell type to smoke (we'll use smoke for steam too)
    level:setCellType(x, y, CellTypes.TYPES.SMOKE)
    
    -- Add to steam cells table with lifetime
    -- (each cell its own life, 45-155 % of the usual: a cloud thins out
    -- cell by cell, it isn't gone all at once; full: what the renderer
    -- fades it over)
    local key = key_(x, y)
    local life = CellTypes.PROPERTIES[CellTypes.TYPES.FIRE].smokeLifetime * 0.7 * Fire.lifeSpread() -- Steam dissipates faster
    -- (jet: the steam vent's column it was blown into - src/gas.lua: while
    -- it blows, steam in the column stays put, the vent keeps it full)
    Fire.steamCells[key] = { x = x, y = y, lifetime = life, full = life, isRising = true, jet = jet }
end

-- Create smoke at a specific position
function Fire.createSmoke(level, x, y)
    -- Set the cell type to smoke
    level:setCellType(x, y, CellTypes.TYPES.SMOKE)
    
    -- Add to smoke cells table with much shorter lifetime
    local key = key_(x, y)
    local life = CellTypes.PROPERTIES[CellTypes.TYPES.FIRE].smokeLifetime * 0.4 * Fire.lifeSpread() -- 60% shorter lifetime
    Fire.smokeCells[key] = { x = x, y = y, lifetime = life, full = life }
end

-- A smoke / steam cell's life against the usual: 0.45 .. 1.55, most near 1
-- (two randoms: a cloud thins out over a while, a few puffs linger)
function Fire.lifeSpread()
    return 0.45 + 0.55 * (math.random() + math.random())
end

-- Create a fire explosion at a specific position with a given radius
function Fire.createExplosion(level, x, y, radius)
    -- Create fire in a circular pattern
    for dy = -radius, radius do
        for dx = -radius, radius do
            local checkX = x + dx
            local checkY = y + dy
            
            -- Calculate distance from center
            local distance = math.sqrt(dx*dx + dy*dy)
            
            -- Only affect cells within the explosion radius
            if distance <= radius and
               checkX >= 0 and checkX < level.width and 
               checkY >= 0 and checkY < level.height then
                
                -- Get the cell type
                local cellType = level:getCellType(checkX, checkY)
                
                -- Handle different cell types
                if cellType == CellTypes.TYPES.SNOW then
                    -- snow: melts near the blast, blown away further out
                    if distance <= radius * 0.5 then
                        level:setCellType(checkX, checkY, CellTypes.TYPES.WATER)
                    else
                        level:setCellType(checkX, checkY, CellTypes.TYPES.EMPTY)
                        local len = math.max(distance, 0.5)
                        table.insert(require("src.collision").sandToConvert, {
                            x = checkX, y = checkY, originalType = CellTypes.TYPES.SNOW, shouldConvert = true,
                            vx = dx / len * 350 + math.random(-60, 60), vy = dy / len * 350 - 150 + math.random(-60, 60),
                        })
                    end
                elseif cellType == CellTypes.TYPES.ICE then
                    -- the blast's heat melts ice (an ice cave floods)
                    if math.random() < 0.7 then level:setCellType(checkX, checkY, CellTypes.TYPES.WATER) end
                elseif cellType == CellTypes.TYPES.SAND and distance > radius * 0.5 and math.random() < 0.5 then
                    -- sand round the blast fuses to glass
                    level:setCellType(checkX, checkY, CellTypes.TYPES.GLASS)
                elseif cellType == CellTypes.TYPES.GLASS and distance > radius * 0.7 then
                    -- glass round the blast cracks on (src/glass.lua)
                    require("src.glass").crack(level, { { checkX, checkY } }, 6)
                elseif cellType == CellTypes.TYPES.WATER then
                    -- Water has a chance to be boiled away by fire
                    if math.random() < CellTypes.PROPERTIES[CellTypes.TYPES.FIRE].waterBoilRate then
                        level:setCellType(checkX, checkY, CellTypes.TYPES.EMPTY)
                        -- Create steam where water was
                        Fire.createSteam(level, checkX, checkY)
                    end
                elseif cellType == CellTypes.TYPES.BEAM then
                    -- timber catches (src/beam.lua: it burns away)
                    require("src.beam").ignite(level, checkX, checkY)
                elseif cellType == CellTypes.TYPES.EMPTY then
                    -- flames in the air at the centre and the edge of the blast
                    -- (only in the air: a flame put in a rock cell took the
                    -- cell - a small blast left the rock round it eaten in a
                    -- chequer, every other cell, and the rest hard to blow)
                    if distance <= radius * 0.3 or (distance > radius * 0.7 and distance <= radius) then
                        Fire.createFire(level, checkX, checkY)
                    end
                end
            end
        end
    end
end

-- Maximum lifetime for fire and smoke cells (in seconds)
Fire.MAX_FIRE_LIFETIME = 5.0
Fire.MELT_CHANCE = 0.04 -- per step (1/60 s) and ice neighbour: it melts to water
Fire.FUSE_CHANCE = 0.01 -- per step and sand neighbour: it fuses to glass
Fire.GRASS_CHANCE = 0.2  -- per step and grassy neighbour (grass, fairway): it catches -- (0.1: a run of fire stopped after ~17 cells on average, by chance)
Fire.GRASS_HOLD = 0.45   -- s a grass fire keeps to the ground before it rises

-- The grass on the earth at (x, y) burns (a fairway burns down to bare
-- earth): the flame sits on it a moment, so a grass fire runs along the ground
function Fire.burnGrass(level, x, y)
    local cell = level.cells[y] and level.cells[y][x]
    if not cell then return end
    if cell.type == CellTypes.TYPES.TURF then level:setCellType(x, y, CellTypes.TYPES.DIRT) end
    cell = level.cells[y][x]
    cell.hasGrass, cell.burnt = false, true
    require("src.foliage").touch(level, x, y)
    if not level.staticCanvasDirty and level.staticCanvasChanged then
        level.staticCanvasChanged[#level.staticCanvasChanged + 1] = cell
    end
    if level:getCellType(x, y - 1) == CellTypes.TYPES.EMPTY then
        Fire.createFire(level, x, y - 1)
        Fire.fireCells[key_(x, y - 1)].hold = Fire.GRASS_HOLD
    end
    require("src.events").emit("grass_burned")
end
Fire.MAX_SMOKE_LIFETIME = 2.0

-- Update fire and smoke behavior
function Fire.update(dt, level)
    -- Update fire cells
    local firesToRemove = {}
    local grassToBurn = {}
    local powderToLight = {}
    for key, fireCell in pairs(Fire.fireCells) do
        -- Reduce lifetime
        fireCell.lifetime = fireCell.lifetime - dt
        
        -- Check if fire should turn to smoke
        if fireCell.lifetime <= 0 then
            -- Mark for removal
            table.insert(firesToRemove, key)
            
            -- Turn into smoke if the cell is still fire
            if level:getCellType(fireCell.x, fireCell.y) == CellTypes.TYPES.FIRE then
                Fire.createSmoke(level, fireCell.x, fireCell.y)
            end
        else
            -- (the gas round it - 2 cells: src/gas.lua - checks the flame:
            -- sleeping gas a flame jumped to past the 3x3 a new cell wakes
            -- never caught, and a cloud burned only now and then)
            level:wakeRect(fireCell.x - 2, fireCell.y - 2, fireCell.x + 2, fireCell.y + 2)
            -- Fire rises upward (a grass fire keeps to the ground a moment)
            if fireCell.hold and fireCell.hold > 0 then
                fireCell.hold = fireCell.hold - dt
            elseif fireCell.y > 0 and math.random() < 0.2 then
                local aboveType = level:getCellType(fireCell.x, fireCell.y - 1)
                if aboveType == CellTypes.TYPES.EMPTY then
                    -- Move fire upward
                    level:setCellType(fireCell.x, fireCell.y, CellTypes.TYPES.EMPTY)
                    level:setCellType(fireCell.x, fireCell.y - 1, CellTypes.TYPES.FIRE)
                    
                    -- Update position in fire cells table
                    Fire.fireCells[key] = nil
                    local newKey = key_(fireCell.x, fireCell.y - 1)
                    Fire.fireCells[newKey] = {
                        x = fireCell.x,
                        y = fireCell.y - 1,
                        lifetime = fireCell.lifetime
                    }
                    
                    -- Skip the rest of this iteration
                    goto continue_fire
                end
            end
            
            -- Fire has a reduced chance to burn out and turn to smoke
            -- (a grass fire burns on while it holds to the ground)
            if not (fireCell.hold and fireCell.hold > 0) and math.random() < 0.03 then -- Reduced from 0.05 to 0.03
                -- Mark for removal
                table.insert(firesToRemove, key)
                
                -- Only 50% chance to create smoke when fire burns out
                if math.random() < 0.5 and level:getCellType(fireCell.x, fireCell.y) == CellTypes.TYPES.FIRE then
                    Fire.createSmoke(level, fireCell.x, fireCell.y)
                else
                    -- Just remove the fire without creating smoke
                    level:setCellType(fireCell.x, fireCell.y, CellTypes.TYPES.EMPTY)
                end
                
                -- Skip the rest of this iteration
                goto continue_fire
            end
            
            -- Fire evaporates water
            for dy = -1, 1 do
                for dx = -1, 1 do
                    if dx ~= 0 or dy ~= 0 then -- Skip the fire cell itself
                        local newX, newY = fireCell.x + dx, fireCell.y + dy
                        
                        -- Check if the position is valid
                        if newX >= 0 and newX < level.width and newY >= 0 and newY < level.height then
                            local cellType = level:getCellType(newX, newY)
                            
                            -- fire melts ice and fuses sand to glass; it runs
                            -- along gunpowder (after the loop: new keys)
                            if cellType == CellTypes.TYPES.POWDER then
                                if math.random() < require("src.powder").SPREAD_CHANCE then powderToLight[#powderToLight + 1] = { newX, newY } end
                            elseif cellType == CellTypes.TYPES.BEAM then
                                if math.random() < require("src.beam").CATCH_CHANCE then powderToLight[#powderToLight + 1] = { newX, newY, beam = true } end
                            elseif cellType == CellTypes.TYPES.SNOW and math.random() < Fire.MELT_CHANCE * 4 then
                                require("src.snow").melt(level, newX, newY)
                            elseif cellType == CellTypes.TYPES.ICE and math.random() < Fire.MELT_CHANCE then
                                level:setCellType(newX, newY, CellTypes.TYPES.WATER)
                                require("src.events").emit("ice_melted")
                            elseif cellType == CellTypes.TYPES.SAND and math.random() < Fire.FUSE_CHANCE then
                                level:setCellType(newX, newY, CellTypes.TYPES.GLASS)
                                require("src.events").emit("sand_fused")
                            elseif (cellType == CellTypes.TYPES.TURF or (cellType == CellTypes.TYPES.DIRT
                                    and level.cells[newY][newX].hasGrass)) and math.random() < Fire.GRASS_CHANCE then
                                grassToBurn[#grassToBurn + 1] = { newX, newY } -- (after the loop: no new keys while in pairs)
                            elseif cellType == CellTypes.TYPES.WATER then
                                -- Water has a chance to be boiled away by fire
                                if math.random() < 0.3 then
                                    level:setCellType(newX, newY, CellTypes.TYPES.EMPTY)
                                    -- Create steam where water was
                                    Fire.createSteam(level, newX, newY)
                                    
                                    -- Fire is consumed when it evaporates water
                                    level:setCellType(fireCell.x, fireCell.y, CellTypes.TYPES.EMPTY)
                                    table.insert(firesToRemove, key)
                                    
                                    -- Skip the rest of this iteration
                                    goto continue_fire
                                end
                            end
                        end
                    end
                end
            end
        end
        
        ::continue_fire::
    end
    
    -- Remove expired fire cells
    for _, key in ipairs(firesToRemove) do
        Fire.fireCells[key] = nil
    end
    for _, g in ipairs(powderToLight) do
        if g.beam then require("src.beam").ignite(level, g[1], g[2]) else require("src.powder").ignite(level, g[1], g[2]) end
    end
    require("src.beam").update(dt, level)
    for _, g in ipairs(grassToBurn) do
        if level.cells[g[2]][g[1]].hasGrass or level:getCellType(g[1], g[2]) == CellTypes.TYPES.TURF then
            Fire.burnGrass(level, g[1], g[2])
        end
    end
    
    -- Update steam cells
    -- (moves are applied after the loop: a key added to a table while
    -- pairs() runs over it is undefined - the steam that rose was met again
    -- the same frame, the table rehashed: frames of 20-40 ms over a vent)
    local steamsToRemove, steamMoved = {}, {}
    local SMOKE, EMPTY, WATER, SPRAY = CellTypes.TYPES.SMOKE, CellTypes.TYPES.EMPTY, CellTypes.TYPES.WATER, CellTypes.TYPES.SPRAY_WATER
    -- (far from the camera it moves one step in FAR_EVERY, as the cells do:
    -- src/updater.lua - a steam vent nobody watches costs a third)
    local Updater = require("src.updater")
    local every, frame = Updater.FAR_EVERY, level.frameCount or 0
    local vx0, vy0, vx1, vy1
    if level.viewMinX and every > 1 then
        local m = Updater.FAR_MARGIN
        vx0, vy0, vx1, vy1 = level.viewMinX - m, level.viewMinY - m, level.viewMaxX + m, level.viewMaxY + m
    end
    local nSteam = 0
    for key, steamCell in pairs(Fire.steamCells) do
        nSteam = nSteam + 1
        local x, y = steamCell.x, steamCell.y
        local far = vx0 and (x < vx0 or x > vx1 or y < vy0 or y > vy1)
        if far and (frame + x) % every ~= 0 then goto next_steam end
        steamCell.lifetime = steamCell.lifetime - (far and dt * every or dt)
        if steamCell.lifetime <= 0 then
            steamsToRemove[#steamsToRemove + 1] = key
            if level:getCellType(x, y) == SMOKE then level:setCellType(x, y, EMPTY) end
        elseif steamCell.jet and steamCell.jet.on and x >= steamCell.jet.x0 and x <= steamCell.jet.x1
               and y > steamCell.jet.top + 3 then
            -- (in a blowing jet's column, under its top: held there - it would
            -- only bump into the steam over it; the top rows spill a plume)
        else
            local nx, ny, leave
            -- steam rises faster than smoke: straight up half the time
            -- (through water too: it bubbles up, the water sinks)
            if math.random() < 0.5 and y - 1 >= 0 then
                local above = level:getCellType(x, y - 1)
                if above == EMPTY then nx, ny, leave = x, y - 1, EMPTY
                elseif above == WATER or above == SPRAY then nx, ny, leave = x, y - 1, above end
            end
            -- or diagonally up
            if not nx and steamCell.isRising and y > 0 then
                local leftClear = x > 0 and level:getCellType(x - 1, y - 1) == EMPTY
                local rightClear = x < level.width - 1 and level:getCellType(x + 1, y - 1) == EMPTY
                if leftClear and rightClear then
                    nx = math.random() < 0.5 and x - 1 or x + 1
                elseif leftClear then nx = x - 1
                elseif rightClear then nx = x + 1 end
                if nx then ny, leave = y - 1, EMPTY end
            end
            if nx then
                if leave == EMPTY then level:moveSmoke(x, y, nx, ny)
                else level:setCellType(x, y, leave); level:setCellType(nx, ny, SMOKE) end
                steamCell.x, steamCell.y = nx, ny
                steamsToRemove[#steamsToRemove + 1] = key
                steamMoved[#steamMoved + 1] = steamCell
            end
        end
        ::next_steam::
    end
    -- (the old places first: a cell may have moved into one just left)
    for _, key in ipairs(steamsToRemove) do Fire.steamCells[key] = nil end
    for _, c in ipairs(steamMoved) do Fire.steamCells[key_(c.x, c.y)] = c end
    require("src.perf").count("steam", nSteam)

    -- Update smoke cells
    local smokesToRemove, smokeMoved = {}, {}
    for key, smokeCell in pairs(Fire.smokeCells) do
        -- Reduce lifetime faster
        smokeCell.lifetime = smokeCell.lifetime - dt * 2.5 -- Make smoke disappear faster
        
        -- Check if smoke should disappear
        if smokeCell.lifetime <= 0 then
            -- Mark for removal
            table.insert(smokesToRemove, key)
            
            -- Remove smoke if the cell is still smoke
            if level:getCellType(smokeCell.x, smokeCell.y) == CellTypes.TYPES.SMOKE then
                level:setCellType(smokeCell.x, smokeCell.y, CellTypes.TYPES.EMPTY)
            end
        else
            -- Smoke rises upward
            local riseChance = 0.25 -- (per 1/60 s step: about 15 cells a second)
            if math.random() < riseChance then
                local newY = smokeCell.y - 1 -- Move up
                
                -- Check if the position is valid and empty
                if newY >= 0 and level:getCellType(smokeCell.x, newY) == CellTypes.TYPES.EMPTY then
                    -- Move smoke upward
                    level:moveSmoke(smokeCell.x, smokeCell.y, smokeCell.x, newY)
                    
                    -- (moved after the walk: a key added while pairs() runs is undefined)
                    smokesToRemove[#smokesToRemove + 1] = key
                    smokeCell.y = newY
                    smokeCell.lifetime = smokeCell.lifetime * 0.9 -- Further reduce lifetime as it rises
                    smokeMoved[#smokeMoved + 1] = smokeCell
                end
            end
        end
    end
    
    -- Remove expired smoke cells
    for _, key in ipairs(smokesToRemove) do
        Fire.smokeCells[key] = nil
    end
    for _, c in ipairs(smokeMoved) do Fire.smokeCells[key_(c.x, c.y)] = c end
    
    -- Scan for and clean up any stray fire or smoke cells
    Fire.cleanupStrayCells(level)
end

-- Fire and smoke cells that aren't being tracked (set by other code, or
-- left behind) are taken in or removed, so they don't get stuck. Every 30
-- steps; it walks only the fire and smoke cells (level.cellsByType) - it
-- used to scan a quarter of the whole level each time: 7 ms on a Mac twice a
-- second with nothing burning (the materials lab), the frame drops that came
-- from nowhere.
function Fire.cleanupStrayCells(level)
    Fire.cleanupCounter = (Fire.cleanupCounter or 0) + 1
    if Fire.cleanupCounter < 30 then
        return
    end
    Fire.cleanupCounter = 0
    local byType = level.cellsByType
    if not byType then return end
    local FIRE, SMOKE = CellTypes.TYPES.FIRE, CellTypes.TYPES.SMOKE
    local stray = {}
    for _, cell in pairs(byType[FIRE] or {}) do
        local key = key_(cell.x, cell.y)
        -- untracked fire: tracked, with a short lifetime so it goes out soon
        if not Fire.fireCells[key] then
            Fire.fireCells[key] = { x = cell.x, y = cell.y, lifetime = 0.5 }
        end
    end
    for _, cell in pairs(byType[SMOKE] or {}) do
        local key = key_(cell.x, cell.y)
        if not Fire.smokeCells[key] and not Fire.steamCells[key] then stray[#stray + 1] = cell end
    end
    -- untracked smoke: tracked, a short life of its own each - it thins out,
    -- not every cell of it gone on the same frame
    for _, cell in ipairs(stray) do
        local life = 0.6 * Fire.lifeSpread()
        Fire.smokeCells[key_(cell.x, cell.y)] = { x = cell.x, y = cell.y, lifetime = life, full = life }
    end
end

return Fire
