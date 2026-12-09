-- effects.lua - Visual effects for Square Golf

local Cell = require("cell")
local CellTypes = require("src.cell_types")

local Effects = {}

-- Process sand and dirt cells that need to be converted to visual particles
function Effects.processSandConversion(sandToConvert, level)
    if #sandToConvert > 0 then
        -- Initialize the visual particles table once
        level.visualSandCells = level.visualSandCells or {}
        
        -- Process all cells
        for i, cell in ipairs(sandToConvert) do
            -- Skip cells that shouldn't be converted
            -- Only process cells that have shouldConvert set to true
            if not cell.shouldConvert then
                goto continue
            end
            
            -- Get the cell type - use originalType if provided, otherwise check the current cell
            local cellType = cell.originalType or level:getCellType(cell.x, cell.y)
            local cellTypeName = "unknown"
            local visualType = CellTypes.TYPES.VISUAL_SAND -- Default to visual sand
            
            -- Determine the visual type based on the cell type
            if cellType == CellTypes.TYPES.SAND then
                cellTypeName = "sand"
                visualType = CellTypes.TYPES.VISUAL_SAND
            elseif cellType == CellTypes.TYPES.DIRT then
                cellTypeName = "dirt"
                visualType = CellTypes.TYPES.VISUAL_DIRT
            elseif cellType == CellTypes.TYPES.SNOW then
                cellTypeName = "snow"
            elseif cellType == CellTypes.TYPES.GLASS then
                cellTypeName = "glass"
            elseif cellType == CellTypes.TYPES.SALT then
                cellTypeName = "salt"

            elseif cellType == CellTypes.TYPES.EMPTY then
                -- For cells that are already empty, check if we have an originalType
                -- Otherwise, skip this cell as we don't know what type it was
                if not cell.originalType then
                    -- Debug output removed
                    goto continue
                end
            end
            
            -- Debug output removed
            
            -- Get the cell at this position
            if level.cells[cell.y] and level.cells[cell.y][cell.x] then
                -- Debug output removed
                
                -- The material knocked out leaves its cell (collision.lua
                -- empties it at once; snow and others are emptied here).
                -- Something else that has moved in since - water running
                -- into the crater - stays: clearing it deleted that water, a
                -- pond on sand or earth drained at every hard shot into it
                if level:getCellType(cell.x, cell.y) == cellType and cellType ~= CellTypes.TYPES.EMPTY then
                    level:setCellType(cell.x, cell.y, CellTypes.TYPES.EMPTY)
                end
                
                -- Only create visual particles if the speed is above the threshold
                -- AND the cell has a non-zero velocity
                if cell.shouldConvert and (cell.vx ~= 0 or cell.vy ~= 0) then
                    -- Create a visual effect of flying particle
                    -- We'll just create a new cell at the same position with the appropriate visual type
                    local visualParticle = Cell.new(level.world, cell.x, cell.y, visualType)
                    
                    -- Adjust velocity based on material properties
                    if CellTypes.PROPERTIES[cellType] then
                        -- Use the velocity multiplier from material properties
                        local multiplier = CellTypes.PROPERTIES[cellType].velocityMultiplier
                        visualParticle.velocityX = cell.vx * multiplier
                        visualParticle.velocityY = cell.vy * multiplier
                    else
                        -- Default behavior if no properties are defined
                        visualParticle.velocityX = cell.vx
                        visualParticle.velocityY = cell.vy
                    end
                    
                    -- ~40 % of grains settle back as real cells; the rest just fly away and fade
                    visualParticle.willSettle = math.random() < 0.40
                    if cellType == CellTypes.TYPES.GLASS then
                        -- shards of glass: they glitter, fall and are gone
                        local c = CellTypes.COLORS[CellTypes.TYPES.GLASS]
                        local k = math.random() < 0.25 and 1.35 or (0.85 + math.random() * 0.3)
                        visualParticle.color = { math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k) }
                        visualParticle.willSettle = false
                        visualParticle.maxLifetime = 0.9 + math.random() * 0.8
                        visualParticle.size = math.random() < 0.5 and 5 or nil
                    end
                    if cellType == CellTypes.TYPES.STONE then
                        -- blown rock: grey dust that flies and is gone (it
                        -- settled as sand before - rock doesn't turn to sand),
                        -- (no settling)
                        local c = CellTypes.COLORS[CellTypes.TYPES.STONE]
                        local k = 0.8 + math.random() * 0.4
                        visualParticle.color = { c[1] * k, c[2] * k, c[3] * k }
                        visualParticle.willSettle = false
                        visualParticle.maxLifetime = 0.6 + math.random() * 0.9
                    end
                    if cellType == CellTypes.TYPES.GOLD then -- (crumbs of ore: they land as nuggets)
                        local c = CellTypes.COLORS[CellTypes.TYPES.GOLD]
                        visualParticle.color = { c[1], c[2], c[3] }
                        visualParticle.settleType = CellTypes.TYPES.NUGGET
                        visualParticle.willSettle = true
                    end
                    if cellType == CellTypes.TYPES.SALT then -- (salt crumbs: gone)
                        local c = CellTypes.COLORS[CellTypes.TYPES.SALT]
                        visualParticle.color = { c[1], c[2], c[3] }
                        visualParticle.willSettle = false
                        visualParticle.maxLifetime = 1.5
                    end
                    if cellType == CellTypes.TYPES.SNOW then -- (a white puff that settles as snow)
                        local c = require("src.snow").COLOR
                        visualParticle.color = { c[1], c[2], c[3] }
                        visualParticle.settleType = CellTypes.TYPES.SNOW
                        visualParticle.willSettle = math.random() < 0.5
                    end

                    -- Add the visual particle to the level's cells array
                    table.insert(level.visualSandCells, visualParticle)
                end
            end
            
            ::continue::
        end
    end
end

-- We no longer need to handle ball-sand collision specially since sand cells now have physics bodies

return Effects
