-- src/balls/props/explosive.lua - Property "explosive" (the exploding ball =
-- standard + explosive): one big explosion on a hard hit (or on demand)

local BaseBall = require("src.balls.ball_base")
local CellTypes = require("src.cell_types")
local Fire = require("src.fire")

local ExplodingBall = {}

-- Drawn as a coloured square with its marker, not the standard ball's image
ExplodingBall.draw = BaseBall.draw

-- Turn an existing ball (any body) into this kind
function ExplodingBall.apply(self)
    
    -- Override physics properties for exploding ball
    self.fixture:destroy() -- Remove default fixture
    self.fixture = love.physics.newFixture(self.body, self.shape, 2)
    self.fixture:setRestitution(0.3)
    self.fixture:setFriction(0.5)
    self.fixture:setUserData("ball")
    
    -- Add exploding ball specific properties
    self.exploded = false -- Track if the ball has exploded
    
    return self
end

-- Override methods to provide exploding ball behavior
function ExplodingBall:getColor()
    return BaseBall.COLORS.EXPLODING_COLOR
end

function ExplodingBall:drawSpecialIndicator()
    -- an X (4 px pixels)
    require("src.pixelart").draw({ ".....", ".x.x.", "..x..", ".x.x.", "....." }, -10, -10, { x = { 0.9, 0.1, 0.1, 1 } }, 4)
end

function ExplodingBall:drawDebugInfo(x, y, yOffset)
    love.graphics.setColor(BaseBall.COLORS.EXPLODING_COLOR)
    love.graphics.print("Exploding Ball", x + 15, y + yOffset)
end

function ExplodingBall:getPowerMultiplier()
    return 1.2 -- Slightly more power
end

function ExplodingBall:shoot(direction, power)
    -- Reset explosion state when shot
    self.exploded = false
    
    -- Call parent method
    self._explosive_shoot(self, direction, power)
end

function ExplodingBall:reset(x, y)
    -- Reset explosion state
    self.exploded = false
    
    -- Call parent method
    self._explosive_reset(self, x, y)
end

-- Handle explosion for exploding ball
function ExplodingBall:explode(level, sandToConvert)
    if self.exploded then
        return false -- Already exploded
    end
    
    -- Mark as exploded
    self.exploded = true
    
    -- Get ball position
    local x, y = self.body:getPosition()
    local gridX, gridY = level:getGridCoordinates(x, y)
    
    -- Explosion radius
    local explosionRadius = 12 -- Much larger radius for more dramatic effect
    
    -- Play explosion sound and trigger camera shake
    -- The intensity of the shake is proportional to the explosion radius
    local Sound = require("src.sound")
    Sound.playExplosion(explosionRadius * 1.5)
    
    -- Create fire explosion at the ball's position
    Fire.createExplosion(level, gridX, gridY, explosionRadius)

    -- Rigid bodies: cut into and push boulders / barrels. Queued, because this
    -- runs inside a Box2D contact callback where bodies can't be changed.
    if level.queueBlast then level:queueBlast(x, y, explosionRadius * CellTypes.SIZE) end
    
    -- Create additional fire at the center of the explosion
    for dy = -2, 2 do
        for dx = -2, 2 do
            local centerX = gridX + dx
            local centerY = gridY + dy
            
            -- Calculate distance from center
            local distance = math.sqrt(dx*dx + dy*dy)
            
            -- Only affect cells within the center radius
            if distance <= 2 and
               centerX >= 0 and centerX < level.width and 
               centerY >= 0 and centerY < level.height then
                
                -- Create fire at the center
                Fire.createFire(level, centerX, centerY)
            end
        end
    end
    
    -- Create explosion effect with particles
    for dy = -explosionRadius, explosionRadius do
        for dx = -explosionRadius, explosionRadius do
            local checkX = gridX + dx
            local checkY = gridY + dy
            
            -- Calculate distance from center
            local distance = math.sqrt(dx*dx + dy*dy)
            
            -- Only affect cells within the explosion radius
            if distance <= explosionRadius and
               checkX >= 0 and checkX < level.width and 
               checkY >= 0 and checkY < level.height then
                
                -- Get the cell type
                local cellType = level:getCellType(checkX, checkY)
                -- gold ore breaks into nuggets that stay where they are
                if require("src.gold").breakOre(level, checkX, checkY) then cellType = CellTypes.TYPES.NUGGET end
                
                -- Only affect certain cell types (not empty, fire, smoke, water, or win hole)
                if cellType ~= CellTypes.TYPES.EMPTY and 
                   cellType ~= CellTypes.TYPES.WATER and
                   cellType ~= CellTypes.TYPES.LAVA and
                   cellType ~= CellTypes.TYPES.NUGGET and
                   cellType ~= CellTypes.TYPES.FIRE and
                   cellType ~= CellTypes.TYPES.SMOKE and
                   cellType ~= CellTypes.TYPES.WIN_HOLE then
                    
                    -- Direction away from explosion center
                    local dirX = dx
                    local dirY = dy
                    if dx == 0 and dy == 0 then
                        dirX, dirY = 0, -1 -- Default upward
                    else
                        local dirLen = math.sqrt(dirX*dirX + dirY*dirY)
                        dirX = dirX / dirLen
                        dirY = dirY / dirLen
                    end
                    
                    -- Calculate velocity based on distance from center
                    local impactFactor = (1 - distance/explosionRadius)
                    local flyVx = dirX * 700 * impactFactor -- Increased velocity
                    local flyVy = dirY * 700 * impactFactor - 300 -- Extra upward boost
                    
                    -- Add randomness
                    flyVx = flyVx + math.random(-100, 100)
                    flyVy = flyVy + math.random(-100, 100)
                    
                    -- Clear the cell
                    level:setCellType(checkX, checkY, CellTypes.TYPES.EMPTY)
                    
                    -- Queue up for conversion to visual particles
                    table.insert(sandToConvert, {
                        x = checkX,
                        y = checkY,
                        vx = flyVx,
                        vy = flyVy,
                        originalType = cellType,
                        shouldConvert = true
                    })
                end
            end
        end
    end
    
    -- Switch to standard ball after explosion
    -- We'll return a special value to indicate that the ball should be switched

    -- Chain reaction: trigger any barrels caught within the blast radius
    if level.barrels then
        local blastWorldRadius = explosionRadius * CellTypes.SIZE
        for _, barrel in ipairs(level.barrels) do
            if not barrel.exploded then
                local bx, by = barrel.body:getPosition()
                local dist   = math.sqrt((bx - x) ^ 2 + (by - y) ^ 2)
                if dist <= blastWorldRadius then
                    barrel.pendingExplosion = true
                end
            end
        end
    end

    return "switch_to_standard"
end

return ExplodingBall
