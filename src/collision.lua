-- collision.lua - Collision handling for Square Golf

local Cell = require("cell")
local CellTypes = require("src.cell_types")
local Balls = require("src.balls")
local Sound = require("src.sound")
local Props = require("src.balls.props")
local Materials = require("src.balls.materials")

local Collision = {}

-- Tables to track sand cells
Collision.sandToConvert = {} -- Table to store sand cells that need to be converted to flying sand
Collision.ICE_BREAK_WEIGHT = 3 -- a ball this much heavier than the basic one breaks ice it hits
Collision.THIN_ICE = 2         -- cells: ice this thin (a crust, a pane) any ball breaks through...
Collision.THIN_ICE_SPEED = 320 -- ... hitting it this hard (px/s)

-- How thick the ice is at (gx, gy): the shorter of its run across and its run up and down
function Collision.iceThickness(level, gx, gy)
    local ICE = CellTypes.TYPES.ICE
    local function run(dx, dy)
        local n = 0
        while n < 8 and level:getCellType(gx + dx * (n + 1), gy + dy * (n + 1)) == ICE do n = n + 1 end
        return n
    end
    return math.min(1 + run(0, 1) + run(0, -1), 1 + run(1, 0) + run(-1, 0))
end

-- What a boring ball (the bullet, the steel tip) flies through (it bores it)
Collision.BORED = { sand = true, dirt = true, water = true, ice = true, gold = true, glass = true,
                    turf = true, mud = true, salt = true, snow = true }
Collision.SAND_PLOUGH_SPEED = 150 -- a ball going into sand faster than this ploughs through it
Collision.iceToMelt = {}    -- Table to store ICE cells that need to convert to WATER (deferred, outside physics lock)

function Collision.beginContact(a, b, coll, level, ball)
    -- Don't clear the sandToConvert array here, it's cleared in main.lua
    
    local aData = a:getUserData()
    local bData = b:getUserData()
    
    -- Check if the ball is involved in the collision
    local isBallCollision = (aData == "ball" or bData == "ball" or 
                            (type(aData) == "table" and aData.ballType) or 
                            (type(bData) == "table" and bData.ballType))
    
    -- Handle collisions between ball and any cells
    if isBallCollision then
        -- Get the ball fixture and the other fixture
        local ballFixture, otherFixture
        if aData == "ball" or (type(aData) == "table" and aData.ballType) then
            ballFixture = a
            otherFixture = b
        else
            ballFixture = b
            otherFixture = a
        end
        
        local ballBody = ballFixture:getBody()
        -- Prefer body user-data (set in game_init), fall back to the passed-in ball parameter
        local ball = ballBody:getUserData() or ball
        local otherData = otherFixture:getUserData()
        
        -- Get the ball's velocity
        local vx, vy = ballBody:getLinearVelocity()
        local speed = math.sqrt(vx*vx + vy*vy)
        
        -- Get the ball object to check if it's in water
        local ballObject = ballBody:getUserData()
        local inWater = ballObject and ballObject.inWater

        -- Sand: grains falling past the ball (a pouring hopper, a column the
        -- ball falls with) neither brake it nor get blasted - only sand at rest
        -- does. And what counts is how hard the ball hits it (the speed along
        -- the contact normal), not its speed: rolling over a bunker digs no
        -- craters, a ball dropping in plugs.
        local fallingSand = false
        if otherData == "sand" then
            local sgx, sgy = level:getGridCoordinates(otherFixture:getBody():getPosition())
            local sc = level.cells[sgy] and level.cells[sgy][sgx]
            fallingSand = sc and sc.fallSpeed ~= nil
            local nx, ny = coll:getNormal()
            if nx ~= 0 or ny ~= 0 then speed = math.abs(vx * nx + vy * ny) end
        end

        -- a cave mushroom's cap: it throws the ball up (src/mushrooms.lua)
        if otherData == "cart" then return end -- (a mine cart: just a body)
        if otherData == "mushroom" then
            if type(ballObject) == "table" then require("src.mushrooms").touched(ballObject, ballBody, otherFixture) end
            return
        end
        -- ghost: through a thin wall, no sound, no crater
        if Props.ghostPasses(ballObject, otherData) then return end
        -- how hard it hit: a brittle ball may shatter, pumice crumble
        -- (src/balls/status.lua; boring through cells is no hit)
        if type(ballObject) == "table" and ballObject.bodyType
           and not (Collision.BORED[otherData] and require("src.balls.bullet_ball").boring(ballObject)) then
            local nx, ny = coll:getNormal()
            local impact = (nx ~= 0 or ny ~= 0) and math.abs(vx * nx + vy * ny) or speed
            require("src.balls.status").noteHit(ballObject, impact, otherData)
            require("src.balls.bounce").note(ballObject, coll, otherData, vx, vy, otherFixture) -- (a smooth bounce off rough rock)
            require("src.balls.deposit").noteHit(ballObject, impact)
        end
        if Props.ownTrail(ballObject, otherData, otherFixture) then return end
        -- a ball that collects (resin) picks up the sand / snow it touches
        if (otherData == "sand" or otherData == "snow") and type(ballObject) == "table" and ballObject.bodyType
           and require("src.balls.materials").of(ballObject).collects then
            local gx, gy = level:getGridCoordinates(otherFixture:getBody():getPosition())
            require("src.balls.deposit").pick(ballObject, level, gx, gy)
        end
        -- mud: the ball plugs (src/mud.lua)
        if otherData == "mud" and ballObject then require("src.mud").touch(ballObject, otherFixture:getBody()) end
        -- glass: hit hard enough, it shatters (after the physics step, src/glass.lua)
        if otherData == "glass" and ballObject and not ballObject.pendingShatter
           and speed >= require("src.glass").breakSpeed(ballObject) then
            local gx, gy = level:getGridCoordinates(otherFixture:getBody():getPosition())
            ballObject.pendingShatter = { x = gx, y = gy, vx = vx, vy = vy,
                crack = require("src.glass").crackBudget(ballObject, speed) }
        end
        
        -- the spray picks up what it touches (src/balls/props/spray.lua)
        if ballObject and ballObject.props and ballObject.props.spray and type(otherData) == "string" then
            require("src.balls.props.spray").touched(ballObject, otherData)
        end

        -- Play sound based on the cell type, but only if not in water
        if otherData == "water" and not inWater then
            -- Play water sound only when entering water
            -- For water entry, use a slightly enhanced speed value to make splash more pronounced
            local splashSpeed = math.max(speed, 100) -- Minimum splash volume threshold
            Sound.playCollisionSound(CellTypes.TYPES.WATER, splashSpeed)
        elseif not inWater and not fallingSand then
            -- Play other sounds only if not in water
            if otherData == "sand" or otherData == "snow" then
                Sound.playCollisionSound(CellTypes.TYPES.SAND, otherData == "snow" and speed * 0.5 or speed)
            elseif otherData == "dirt" or otherData == "turf" then
                Sound.playCollisionSound(CellTypes.TYPES.DIRT, speed)
            elseif otherData == "stone" or otherData == "gold" or otherData == "glass" or otherData == "salt" or otherData == "pipe" then
                Sound.playCollisionSound(CellTypes.TYPES.STONE, speed)
            else
                -- Default to grass sound for empty cells or other types
                Sound.playCollisionSound(nil, speed)
            end
        end
        
        -- Handle win hole collisions
        if otherData == "win_hole" then
            -- Get the win hole cell position
            local winHoleBody = otherFixture:getBody()
            local winHoleX, winHoleY = winHoleBody:getPosition()
            local gridX, gridY = level:getGridCoordinates(winHoleX, winHoleY)
            
            -- Set the win flag on the ball (only once)
            if ball and not ball.hasWon then
                ball.hasWon = true

                -- Store the entry speed so the fall-animation can react to it
                ball.winEntrySpeed = speed

                -- Play win sound
                Sound.playWin()

                -- The centre of the portal it went into (src/portals.lua: a
                -- level may have more than one) - the ball falls to it
                local portal = require("src.portals").nearest(level, winHoleX, winHoleY)
                if portal then
                    ball.winHoleCenterX, ball.winHoleCenterY = portal[1], portal[2]
                end

                print("Ball entered win hole! Player wins!")
            end
        -- Handle water collisions
        elseif otherData == "water" then
            -- Get the water cell position
            local waterBody = otherFixture:getBody()
            local waterX, waterY = waterBody:getPosition()
            local gridX, gridY = level:getGridCoordinates(waterX, waterY)
            
            -- Tell the ball it's in water
            -- Special case for water ball - it manages its own water detection via grid scan
            if ball and ball.enterWater then
                if not (Props.has(ball, "water")) then
                    ball:enterWater(gridX, gridY, waterBody)
                end
            end
        -- Handle sand collisions
        elseif otherData == "sand" then
            -- Get the sand cell position
            local sandBody = otherFixture:getBody()
            local sandX, sandY = sandBody:getPosition()
            local gridX, gridY = level:getGridCoordinates(sandX, sandY)
            
            -- Tell the ball it's in sand
            if ball and ball.enterSand then
                -- Special case for spraying ball - don't enter sand if it's a spraying ball
                if not (Props.has(ball, "spray")) then
                    ball:enterSand(gridX, gridY, sandBody)
                end
            end
        end
        -- (the contact is kept - the grain may land - but a falling grain
        -- makes no sound, no crater and doesn't brake the ball)
        if fallingSand then return end
        
        -- Get the ball object
        local ballObject = ballBody:getUserData()
        
        -- Create a crater if the ball hits a material with appropriate speed thresholds
        local createCrater = false
        
        -- Get the cell type from the fixture user data
        local cellType = nil
        if otherData == "sand" then
            cellType = CellTypes.TYPES.SAND
        elseif otherData == "dirt" or otherData == "turf" then
            -- (the fairway is earth with grass on: it digs out the same)
            cellType = CellTypes.TYPES.DIRT
        elseif otherData == "stone" then
            cellType = CellTypes.TYPES.STONE
        elseif otherData == "ice" then
            cellType = CellTypes.TYPES.ICE
        end

        -- Mutations: "blast on impact" remembers the hit; "digger" lowers every
        -- crater threshold (same as hitting harder)
        if cellType then
            local bx, by = ballBody:getPosition()
            Props.onImpact(ballObject, speed, bx, by, vx, vy)
        end
        speed = speed / Props.craterFactor(ballObject)
        -- (a soft ball - the dry sponge - breaks nothing: no crater)
        if ballObject and Materials.soft(ballObject) then speed = 0 end
        
        -- Check if the material has properties
        if cellType and CellTypes.PROPERTIES[cellType] then
            local threshold = CellTypes.PROPERTIES[cellType].displacementThreshold
            
            -- Adjust threshold based on ball type
            if ballObject and ballObject.ballType then
                -- the heavier the ball, the easier it digs in (its weight -
                -- metal ~0.38 - not its name); stone takes the same blow from all
                if cellType ~= CellTypes.TYPES.STONE then
                    threshold = threshold * Materials.weight(ballObject) ^ -0.5
                end
                if ballObject.ballType == Balls.TYPES.STICKY then
                    -- Sticky ball has higher threshold (harder to displace terrain)
                    threshold = threshold * 2.0
                end
                -- a boring ball (the bullet, the steel tip) skips the crater
                -- system: BulletBall.bore does it
                if ballObject.ballType == Balls.TYPES.BULLET or require("src.balls.bullet_ball").boring(ballObject) then
                    threshold = math.huge
                end
            end
            
            -- Check if speed exceeds the adjusted threshold
            if speed > threshold then
                createCrater = true
            end
        end
        
        -- Handle sticky ball sticking - only stick to material cells if it doesn't have attached sand
        if ballObject and ballObject.ballType == Balls.TYPES.STICKY and 
           (otherData == "sand" or otherData == "dirt" or otherData == "stone" or otherData == "gold" or otherData == "turf") then
            
            -- Only stick if no sand / snow coats it (src/balls/deposit.lua)
            if require("src.balls.deposit").count(ballObject) == 0 then
                -- Sticky ball sticks on impact with material cells
                ballObject.stuck = true
                
                -- Immediately stop the ball to simulate sticking
                ballBody:setLinearVelocity(0, 0)
                ballBody:setAngularVelocity(0)
            end
        end
        
        -- Handle exploding ball explosion (on a hit: splashing into water
        -- or dropping into the hole sets nothing off)
        -- (boring through cells isn't a hit: the bullet / steel tip goes on)
        if ballObject and Props.has(ballObject, "explosive") and speed > 100
           and otherData ~= "water" and otherData ~= "win_hole"
           and not (Collision.BORED[otherData] and require("src.balls.bullet_ball").boring(ballObject)) then
            -- Exploding ball explodes on high-speed impact
            ballObject:explode(level, Collision.sandToConvert)
        end
        
        if createCrater then
            -- Get the collision position
            local nx, ny = coll:getNormal()
            local x1, y1, x2, y2 = coll:getPositions()
            
            -- The cell that was hit: the centre of its body. (The contact point lies
            -- on the cell's edge, and floor() often maps it to the empty cell next
            -- to it, so the direct hit removed nothing.) Every sand/dirt/stone/ice
            -- cell has its own body.
            local hitBody = otherFixture:getBody()
            local hitX, hitY = hitBody:getPosition()
            
            local gridX, gridY = level:getGridCoordinates(hitX, hitY)
            
                -- Special case for direct hit: If the hit cell is sand or dirt and meets the direct hit threshold
                local directHitThreshold = CellTypes.PROPERTIES[cellType].directHitThreshold
                
                -- Adjust threshold based on ball type
                if ballObject and ballObject.ballType then
                if cellType ~= CellTypes.TYPES.STONE then -- (by weight, as above)
                    directHitThreshold = directHitThreshold * Materials.weight(ballObject) ^ -0.5
                end
                if ballObject.ballType == Balls.TYPES.STICKY then
                    -- Sticky ball has higher threshold (harder to displace terrain)
                    directHitThreshold = directHitThreshold * 2.0
                    end
                end
                
                -- Only sand, dirt and ice can be displaced on direct hit (stone is never affected)
                -- ICE breaks only under a heavy ball (weight)
                local isHeavyBall = ballObject and Materials.weight(ballObject) >= Collision.ICE_BREAK_WEIGHT
                -- (thin ice - a crust on a pond, a pane - breaks under any ball hitting it hard)
                if ballObject then ballObject.thinIceBreak = nil end
                if ballObject and cellType == CellTypes.TYPES.ICE and not isHeavyBall and speed > Collision.THIN_ICE_SPEED
                   and Collision.iceThickness(level, gridX, gridY) <= Collision.THIN_ICE then
                    isHeavyBall = true
                    ballObject.thinIceBreak = true
                end
                local canDirectHit = (cellType == CellTypes.TYPES.SAND or cellType == CellTypes.TYPES.DIRT or cellType == CellTypes.TYPES.TURF
                                      or (cellType == CellTypes.TYPES.ICE and isHeavyBall))
                
                if canDirectHit and CellTypes.PROPERTIES[cellType] and speed > directHitThreshold then
                
                local cellTypeName = cellType == CellTypes.TYPES.SAND and "sand" or "dirt"
                
                -- Ice shatters back to water instead of becoming a particle
                if cellType == CellTypes.TYPES.ICE then
                    table.insert(Collision.iceToMelt, {x = gridX, y = gridY})
                    require("src.events").emit("ice_shattered")
                else
                -- Clear the cell directly
                level:setCellType(gridX, gridY, CellTypes.TYPES.EMPTY)
                
                -- Only queue up for conversion if speed is above threshold
                if speed > CellTypes.PROPERTIES[cellType].displacementThreshold then
                    -- Queue up for conversion
                    table.insert(Collision.sandToConvert, {
                        x = gridX,
                        y = gridY,
                        vx = 0,
                        vy = 0, -- No upward boost
                        originalType = (cellType == CellTypes.TYPES.TURF) and CellTypes.TYPES.DIRT or cellType, -- Store the original cell type (the fairway flies as earth)
                        shouldConvert = true -- Flag to indicate this cell should be converted
                    })
                end
                end
            end
            
            -- Slow down the ball more when it hits sand
            if otherData == "sand" then
                -- Special case for spraying/bullet balls - don't slow down
                if not (ballObject and (Props.has(ballObject, "spray") or
                                        ballObject.ballType == Balls.TYPES.BULLET
                                        or require("src.balls.bullet_ball").boring(ballObject))) then
                    -- Damping amount is ball-type specific (heavy ball carries more momentum)
                    local dampingFactor = (ballObject and ballObject.getSandCollisionDamping)
                                         and ballObject:getSandCollisionDamping() or 0.35
                    -- (as hard as it hit: a glancing touch hardly brakes)
                    dampingFactor = dampingFactor * math.min(1, speed / 200)
                    local vx, vy = ballBody:getLinearVelocity()
                    ballBody:setLinearVelocity(vx * (1 - dampingFactor), vy * (1 - dampingFactor))
                    
                    -- Also reduce angular velocity
                    local av = ballBody:getAngularVelocity()
                    ballBody:setAngularVelocity(av * (1 - dampingFactor))
                end
            end
            
            -- Create the crater with visual particles
            -- Make the crater size appropriate for the material
            local directRadius = 2 -- Default radius
            
            -- Calculate base crater size from material properties
            if cellType and CellTypes.PROPERTIES[cellType] then
                local props = CellTypes.PROPERTIES[cellType]
                directRadius = props.craterBaseRadius + 
                               math.min(props.craterMaxRadius, 
                                       speed / props.craterSpeedDivisor)
            end

            -- For sand: cap the crater radius to the actual sand density in the area.
            -- This prevents a single grain of sand on dirt from producing a huge blast.
            -- IMPORTANT: always scan at the base (unscaled) radius so the ball-type
            -- multipliers below are not penalised by the density check seeing a larger
            -- sparse scan area (which was causing heavy ball's bonus to be neutralised).
            if cellType == CellTypes.TYPES.SAND then
                local sandCount = 0
                local scanR = math.ceil(directRadius)
                for sy = -scanR, scanR do
                    for sx = -scanR, scanR do
                        local cx2, cy2 = gridX + sx, gridY + sy
                        if cx2 >= 0 and cx2 < level.width and cy2 >= 0 and cy2 < level.height then
                            if level.cells[cy2] and level.cells[cy2][cx2] and
                               level:getCellType(cx2, cy2) == CellTypes.TYPES.SAND then
                                sandCount = sandCount + 1
                            end
                        end
                    end
                end
                -- Radius grows with sqrt of sand volume; minimum 1 so single cells
                -- still get a small displacement effect.
                local densityRadius = math.sqrt(sandCount) * 0.8
                directRadius = math.min(directRadius, math.max(densityRadius, 1))
            end

            -- Apply ball-type multipliers AFTER the density cap so the cap operates
            -- on a fair base value for all ball types.
            -- Heavy ball punches noticeably harder than standard;
            -- standard ball is slightly gentler than the raw baseline.
            -- (a heavier ball punches a bigger crater: metal ~1.7x the basic's)
            if ballObject then directRadius = directRadius * 0.75 * Materials.weight(ballObject) ^ 0.42 end
            -- Whole-cell offsets within the (fractional) radius. Stepping from
            -- -directRadius in steps of 1 visited non-integer cells that don't
            -- exist, so craters only worked when the radius happened to be whole.
            local reach = math.ceil(directRadius)
            for dy = -reach, reach do
                for dx = -reach, reach do
                    local checkX = gridX + dx
                    local checkY = gridY + dy
                    
                    -- Only affect sand and dirt cells within bounds
                    if checkX >= 0 and checkX < level.width and checkY >= 0 and checkY < level.height then
                        -- Make sure the cell exists
                        if level.cells[checkY] and level.cells[checkY][checkX] then
                            local cellType = level:getCellType(checkX, checkY)
                            
                            -- Calculate distance for all cells
                            local distance = math.sqrt(dx*dx + dy*dy)
                            
                            -- Only sand and dirt are displaced by crater physics (stone is never blasted)
                            -- Ice in crater radius also shatters to water, but only for heavy ball
                            local isHeavyBall = ballObject and (Materials.weight(ballObject) >= Collision.ICE_BREAK_WEIGHT or ballObject.thinIceBreak)
                            local canAffectCell = (cellType == CellTypes.TYPES.SAND or cellType == CellTypes.TYPES.DIRT or cellType == CellTypes.TYPES.TURF
                                                   or (cellType == CellTypes.TYPES.ICE and isHeavyBall))
                            
                            if canAffectCell then
                                
                                -- For direct hits, always convert the cell (dx=0, dy=0) regardless of radius
                                -- if it meets the direct hit threshold
                                local shouldConvert = distance <= directRadius
                                
                                -- Check for direct hit on a sand or dirt cell with properties
                                if dx == 0 and dy == 0 and 
                                   (cellType == CellTypes.TYPES.SAND or cellType == CellTypes.TYPES.DIRT or cellType == CellTypes.TYPES.TURF) and
                                   CellTypes.PROPERTIES[cellType] and 
                                   speed > CellTypes.PROPERTIES[cellType].directHitThreshold then
                                    shouldConvert = true
                                end
                                
                                if shouldConvert then
                                    local impactFactor = (1 - distance/directRadius) * math.min(1.0, speed / 300)
                                    
                                    -- Direction away from impact
                                    local dirX = dx
                                    local dirY = dy
                                    if dx == 0 and dy == 0 then
                                        dirX, dirY = 0, -1 -- Default upward
                                    else
                                        local dirLen = math.sqrt(dirX*dirX + dirY*dirY)
                                        dirX = dirX / dirLen
                                        dirY = dirY / dirLen
                                    end
                                    
                                    -- Calculate velocity with much stronger effect
                                    local flyVx = dirX * speed * 1.0 * impactFactor
                                    local flyVy = dirY * speed * 1.0 * impactFactor - 200 -- Extra upward boost
                                    
                                    -- a heavier ball sends it flying harder (metal ~2x)
                                    local heft = ballObject and Materials.weight(ballObject) ^ 0.36 or 1
                                    flyVx = (flyVx + math.random(-50, 50)) * heft
                                    flyVy = (flyVy + math.random(-50, 50)) * heft
                                    
                                    -- Queue up sand/dirt cells for conversion (stone is never converted)
                                    local canConvert = (cellType == CellTypes.TYPES.SAND or cellType == CellTypes.TYPES.DIRT or cellType == CellTypes.TYPES.TURF) and
                                                      CellTypes.PROPERTIES[cellType] and
                                                      speed > CellTypes.PROPERTIES[cellType].displacementThreshold

                                    -- Ice shatters to water inside the crater radius
                                    if cellType == CellTypes.TYPES.ICE and
                                       CellTypes.PROPERTIES[cellType] and
                                       speed > CellTypes.PROPERTIES[cellType].displacementThreshold then
                                        table.insert(Collision.iceToMelt, {x = checkX, y = checkY})
                                        require("src.events").emit("ice_shattered")
                                    end
                                    
                                    if canConvert then
                                        
                                        -- Clear the cell
                                        level:setCellType(checkX, checkY, CellTypes.TYPES.EMPTY)
                                        
                                        -- Queue up for conversion
                                        table.insert(Collision.sandToConvert, {
                                            x = checkX,
                                            y = checkY,
                                            vx = flyVx,
                                            vy = flyVy,
                                            originalType = (cellType == CellTypes.TYPES.TURF) and CellTypes.TYPES.DIRT or cellType, -- Store the original cell type (the fairway flies as earth)
                                            shouldConvert = true -- Flag to indicate this cell should be converted
                                        })
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- ── Barrel collision detection ─────────────────────────────────────────
    -- Determine if a barrel is involved in this contact
    local barrelFixture, otherFixtureB
    if type(aData) == "table" and aData.isBarrel then
        barrelFixture  = a
        otherFixtureB  = b
    elseif type(bData) == "table" and bData.isBarrel then
        barrelFixture  = b
        otherFixtureB  = a
    end

    if barrelFixture then
        local barrel    = barrelFixture:getUserData()
        local otherData = otherFixtureB:getUserData()

        -- Water, fire, smoke and the win hole never trigger the barrel; sand
        -- only cushions it (a hard landing in sand still sets it off).
        -- Hard collisions (ball, boulder, another barrel, solid cells) do.
        local isSoft = (otherData == "water" or
                        otherData == "fire"     or otherData == "smoke" or
                        otherData == "win_hole")
        local threshold = otherData == "sand" and 320 or 160

        if not isSoft and barrel and not barrel.exploded and barrel.armed then
            -- Use relative velocity so a gently-resting barrel is not triggered
            local barrelBody = barrelFixture:getBody()
            local otherBody  = otherFixtureB:getBody()
            local bvx, bvy   = barrelBody:getLinearVelocity()
            local ovx, ovy   = otherBody:getLinearVelocity()
            local relVx, relVy = bvx - ovx, bvy - ovy
            local relSpeed     = math.sqrt(relVx * relVx + relVy * relVy)

            if relSpeed > threshold then
                barrel.pendingExplosion = true
            end
        end
    end
end

function Collision.endContact(a, b, coll, level)
    local aData = a:getUserData()
    local bData = b:getUserData()
    
    -- Check if the ball is involved in the collision
    local isBallCollision = (aData == "ball" or bData == "ball" or 
                            (type(aData) == "table" and aData.ballType) or 
                            (type(bData) == "table" and bData.ballType))
    
    -- Handle collisions between ball and any cells
    if isBallCollision then
        -- Get the ball fixture and the other fixture
        local ballFixture, otherFixture
        if aData == "ball" or (type(aData) == "table" and aData.ballType) then
            ballFixture = a
            otherFixture = b
        else
            ballFixture = b
            otherFixture = a
        end
        
        local ballBody = ballFixture:getBody()
        local ball = ballBody:getUserData() -- Get the ball object
        local otherData = otherFixture:getUserData()

        if otherData == "mud" and type(ball) == "table" then require("src.mud").leave(ball, otherFixture:getBody()) end
        
        -- Handle water collisions
        if otherData == "water" then
            -- Get the water cell position
            local waterBody = otherFixture:getBody()
            local waterX, waterY = waterBody:getPosition()
            local gridX, gridY = level:getGridCoordinates(waterX, waterY)
            
            -- Tell the ball it's exiting water
            -- Special case for water ball - it manages its own water detection via grid scan
            if ball and ball.exitWater then
                if not (Props.has(ball, "water")) then
                    ball:exitWater(gridX, gridY, waterBody)
                end
            end
        -- Handle sand collisions
        elseif otherData == "sand" then
            -- Get the sand cell position
            local sandBody = otherFixture:getBody()
            local sandX, sandY = sandBody:getPosition()
            local gridX, gridY = level:getGridCoordinates(sandX, sandY)
            
            -- Tell the ball it's exiting sand
            if ball and ball.exitSand then
                ball:exitSand(gridX, gridY, sandBody)
            end
        end
    end
end

-- What a tip may be made of (glass, ice and sand have rules of their own)
Collision.TIP_TERRAIN = { stone = true, dirt = true, turf = true, salt = true, gold = true, beam = true }
local OPEN_CELL = {
    [CellTypes.TYPES.EMPTY] = true, [CellTypes.TYPES.WATER] = true, [CellTypes.TYPES.SPRAY_WATER] = true,
    [CellTypes.TYPES.LAVA] = true, [CellTypes.TYPES.FIRE] = true, [CellTypes.TYPES.SMOKE] = true,
    [CellTypes.TYPES.GAS] = true, [CellTypes.TYPES.VISUAL_SAND] = true, [CellTypes.TYPES.VISUAL_DIRT] = true,
}
-- Is the terrain cell of this fixture a tip: open on both sides, open at
-- one end (above or below)?
function Collision.isTip(fixture)
    local level = require("src.game").level
    if not level then return false end
    local CS = CellTypes.SIZE
    local x, y = fixture:getBody():getPosition()
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local function open(cx, cy)
        local row = level.cells[cy]
        local c = row and row[cx]
        return c == nil or OPEN_CELL[c.type] == true
    end
    if not (open(gx - 1, gy) and open(gx + 1, gy)) then return false end
    return open(gx, gy - 1) or open(gx, gy + 1)
end

-- The terrain whose cell faces between two cells are not there for what
-- touches it (src/level.lua gives its cells bodies)
Collision.CELL_TERRAIN = { stone = true, dirt = true, turf = true, salt = true, gold = true, beam = true,
                           ice = true, glass = true, mud = true, snow = true, sand = true, pipe = true }

-- Is the side of this terrain cell that the contact's normal (nx, ny: out
-- of the cell) comes off a side between two cells of hard rock - one inside
-- the rock? A box sliding over a floor of cells, a cart down a ramp of
-- them, caught on the next cell's side ("ghost collisions"; the ball rolled
-- a fifth as far on ice as on stone for it): those sides don't count. Only
-- the sides (what slides along a floor catches on them), only between hard
-- rock: not sand, snow, mud, nor what this ball bores through - what it goes
-- into, it must still meet the rock behind it. (The slopes of a smoothed
-- surface, level.lua, have a slanted normal: never inside.)
local HARD_TYPE = {}
for _, k in ipairs({ "STONE", "DIRT", "TURF", "SALT", "GOLD", "BEAM", "ICE", "GLASS", "PIPE" }) do
    HARD_TYPE[CellTypes.TYPES[k]] = k:lower()
end
function Collision.internalFace(fixture, nx, ny, other, coll, otherBody)
    if math.abs(nx) < 0.9 then return false end
    local body = fixture:getBody()
    if body:getType() ~= "static" then return false end
    local level = require("src.game").level
    if not level then return false end
    local CS = CellTypes.SIZE
    local x, y = body:getPosition()
    -- (only a catch on the corner at the top or the bottom of the side, by
    -- something that is over the cell's row or under it - not a ball that
    -- has gone into the rock: that must be pushed out, never let through)
    local top, bottom = y - CS / 2, y + CS / 2
    local oy = select(2, otherBody:getPosition())
    if oy > top and oy < bottom then return false end
    local x1, y1, x2, y2 = coll:getPositions()
    if not y1 then return false end
    local function atEdge(py) return py and (math.abs(py - top) <= 2.5 or math.abs(py - bottom) <= 2.5) end
    if not atEdge(y1) or (y2 and not atEdge(y2)) then return false end
    local row = level.cells[math.floor(y / CS)]
    local c = row and row[math.floor(x / CS) + ((nx > 0) and 1 or -1)]
    if not (c and c.hasPhysicsBody and HARD_TYPE[c.type]) then return false end
    if Collision.BORED[HARD_TYPE[c.type]] and type(other) == "table" and other.ballType
       and require("src.balls.bullet_ball").boring(other) then return false end
    if c.type == CellTypes.TYPES.GLASS and type(other) == "table" and other.pendingShatter then return false end
    return true
end

function Collision.preSolve(a, b, coll)
    local aData = a:getUserData()
    local bData = b:getUserData()

    -- a face between two cells of the terrain: nothing comes off it
    if Collision.CELL_TERRAIN[aData] or Collision.CELL_TERRAIN[bData] then
        local nx, ny = coll:getNormal() -- (from a to b)
        if Collision.CELL_TERRAIN[aData] and not Collision.CELL_TERRAIN[bData] then
            if Collision.internalFace(a, nx, ny, bData, coll, b:getBody()) then coll:setEnabled(false); return end
        elseif Collision.CELL_TERRAIN[bData] and not Collision.CELL_TERRAIN[aData] then
            if Collision.internalFace(b, -nx, -ny, aData, coll, a:getBody()) then coll:setEnabled(false); return end
        end
    end

    -- a fallen piece of the level (src/collapse.lua) lands dead: Box2D takes
    -- the bouncier of the two, and ice (0.5) threw a falling lump of ice
    -- back up half as high
    if (type(aData) == "table" and aData.material) or (type(bData) == "table" and bData.material) then
        coll:setRestitution(0.05)
    end
    
    -- Check if the ball is involved in the collision
    local isBallCollision = (aData == "ball" or bData == "ball" or 
                            (type(aData) == "table" and aData.ballType) or 
                            (type(bData) == "table" and bData.ballType))
    
    if isBallCollision then
        -- Get the ball fixture and the other fixture
        local ballFixture, otherFixture
        if aData == "ball" or (type(aData) == "table" and aData.ballType) then
            ballFixture = a
            otherFixture = b
        else
            ballFixture = b
            otherFixture = a
        end
        
        local ballBody = ballFixture:getBody()
        local ballObject = ballBody:getUserData() -- Get the ball object
        local otherData = otherFixture:getUserData()

        if Props.ghostPasses(ballObject, otherData) or Props.drills(ballObject, otherData)
           or Props.ownTrail(ballObject, otherData, otherFixture)
           or (otherData == "glass" and ballObject and ballObject.pendingShatter) then -- (smashing through)
            coll:setEnabled(false)
            return
        end
        
        -- The bullet bores through a fallen piece of the level like through
        -- its cells (src/balls/bullet_ball.lua cuts the tunnel)
        if require("src.balls.bullet_ball").bores(ballObject, otherData) then
            coll:setEnabled(false)
            return
        end

        -- If it's a bullet ball that has been launched, disable collisions with
        -- sand, dirt and water so it physically passes through them.
        -- When NOT launched (ball resting on terrain) collisions are kept enabled.
        if require("src.balls.bullet_ball").boring(ballObject) then
            if Collision.BORED[otherData] then
                coll:setEnabled(false)
                return
            end
        end

        -- A tip doesn't throw the ball: the end of a one-cell-wide spike or a
        -- lone bump on a floor (a cell with no rock either side of it and
        -- air at one end) is let through - grazing a single cell of rock
        -- sent the ball off at a wild angle
        if Collision.TIP_TERRAIN[otherData] and Collision.isTip(otherFixture) then
            coll:setEnabled(false)
            return
        end

        -- Snow: a fast ball ploughs in (src/snow.lua)
        if otherData == "snow" and ballObject and ballObject.ballType ~= Balls.TYPES.STICKY
           and require("src.snow").plough(ballObject, ballBody, otherFixture:getBody()) then
            coll:setEnabled(false)
            return
        end

        -- Sand is loose: a ball fast enough to blast it ploughs through instead
        -- of bouncing off it like a wall (the crater in beginContact removes the
        -- cells; the sand damping there slows the ball down until it stops)
        -- Falling grains don't hold the ball up or stop it: it falls with them
        -- (a static body teleported down a cell at a time stopped a ball that
        -- caught up with the grains under it dead)
        if otherData == "sand" then
            local level = require("src.game").level
            if level then
                local CS = CellTypes.SIZE
                local x, y = otherFixture:getBody():getPosition()
                local row = level.cells[math.floor(y / CS)]
                local c = row and row[math.floor(x / CS)]
                if c and c.fallSpeed then
                    coll:setEnabled(false)
                    return
                end
            end
        end

        -- (how fast it goes into the sand counts, not its speed: a ball rolling
        -- fast over a bunker sank into it)
        if otherData == "sand" and ballObject and ballObject.ballType ~= Balls.TYPES.STICKY then
            local vx, vy = ballBody:getLinearVelocity()
            local nx, ny = coll:getNormal()
            local into = (nx ~= 0 or ny ~= 0) and math.abs(vx * nx + vy * ny) or math.sqrt(vx * vx + vy * vy)
            local threshold = Collision.SAND_PLOUGH_SPEED
            threshold = threshold * Materials.weight(ballObject) ^ -0.5 -- (a heavier ball ploughs in sooner)
            if into > threshold then
                coll:setEnabled(false)
                return
            end
        end

        -- If it's a spraying ball, only disable collisions with the material it's currently spraying
        if ballObject and Props.has(ballObject, "spray") then
            -- Get the current material the ball is spraying
            local currentMaterial = ballObject.currentMaterial
            local materialMode = ballObject.materialMode
            
            -- If in random mode, we need to check the current material
            if materialMode == require("src.balls.props.spray").RANDOM_MODE then
                -- In random mode, we still need to collide with the ground
                -- Only disable collisions if we're sure it's a material the ball just sprayed
                -- This is a simplification - we'll only disable sand collisions in random mode
                if otherData == "sand" then
                    coll:setEnabled(false)
                end
            else
                -- Check if the collision is with the material the ball is currently spraying
                local shouldDisable = false
                
                if currentMaterial == CellTypes.TYPES.SAND and otherData == "sand" then
                    shouldDisable = true
                elseif currentMaterial == CellTypes.TYPES.DIRT and otherData == "dirt" then
                    shouldDisable = true
                elseif currentMaterial == CellTypes.TYPES.STONE and otherData == "stone" then
                    shouldDisable = true
                elseif currentMaterial == CellTypes.TYPES.WATER and otherData == "water" then
                    shouldDisable = true
                end
                
                if shouldDisable then
                    coll:setEnabled(false) -- Disable the collision
                end
            end
        end
    end
end

function Collision.postSolve(a, b, coll, normalImpulse, tangentImpulse)
    -- Not used but required by LÖVE
end


return Collision
