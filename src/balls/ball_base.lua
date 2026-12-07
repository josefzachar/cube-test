-- ball_base.lua - Base class for all ball types

local CellTypes = require("src.cell_types")

local Ball = {}
Ball.__index = Ball

-- Ball types enum
Ball.TYPES = {
    STANDARD = 1,
    HEAVY = 2,
    EXPLODING = 3,
    STICKY = 4,
    SPRAYING = 5,
    BULLET = 6,
    ICE_BALL = 7,
    WATER_BALL = 8,
    GROWING_BALL = 9,
    WOOD = 10,
    PUMICE = 11,
    ICE_BLOCK = 12,
    GLASS = 13,
}

-- Colors
Ball.COLORS = {
    WHITE = {1, 1, 1, 1},
    BLUE_TINT = {0.8, 0.8, 1, 1}, -- Slight blue tint for when ball is in water
    SAND_TINT = {1, 0.9, 0.7, 1}, -- Slight yellow/brown tint for when ball is in sand
    HEAVY_COLOR = {0.6, 0.6, 0.8, 1}, -- Dark blue for heavy ball
    EXPLODING_COLOR = {1, 0.4, 0.2, 1}, -- Orange-red for exploding ball
    STICKY_COLOR = {0.3, 0.8, 0.3, 1}, -- Green for sticky ball
    SPRAYING_COLOR = {0.9, 0.8, 0.3, 1},  -- Yellow-orange for spraying ball
    BULLET_COLOR   = {0.25, 0.25, 0.28, 1}, -- Dark metallic grey for bullet ball
    ICE_COLOR      = {0.5, 0.85, 1.0, 1},   -- Light cyan for ice ball
    WATER_COLOR    = {0.1, 0.55, 1.0, 1},   -- Deep blue for water ball
    GROWING_COLOR  = {0.5, 1.0, 0.1, 1}    -- Lime green for growing ball
}

-- At rest: within REST_BOX px of one spot for REST_TIME s (Ball:update)
Ball.REST_BOX = 10       -- px (half the ball)
Ball.REST_TIME = 0.2      -- s - only while it touches something (the top of a lob isn't rest)
Ball.AFLOAT_SPEED = 40    -- px/s: in water slower than this it's ready
Ball.READY_FLASH = 0.35   -- s: the ring that shows it's ready again

-- How long the ball stays wet after leaving water (seconds)
Ball.WET_TIME = 5

-- Status effects: called every frame by the game loop after Ball:update.
-- * wet: in water, and for WET_TIME seconds after leaving it. A wet ball
--   puts out fire it touches (fire -> steam).
function Ball:updateStatus(dt, level)
    require("src.balls.props").update(self, dt, level)
    if self.inWater then
        self.wet = Ball.WET_TIME
    else
        self.wet = math.max(0, (self.wet or 0) - dt)
    end
    -- heat, burning, a fuse (src/balls/status.lua)
    require("src.balls.status").update(self, dt, level)
    if not self.body then return end
    if self.wet > 0 and level and self.body then
        local Fire = require("src.fire")
        local bx, by = self.body:getPosition()
        local gx, gy = math.floor(bx / CellTypes.SIZE), math.floor(by / CellTypes.SIZE)
        local doused = false
        for y = gy - 2, gy + 1 do
            for x = gx - 2, gx + 1 do
                if Fire.douse(level, x, y) then doused = true end
            end
        end
        if doused then require("src.events").emit("fire_doused") end
    end
end

-- Is it touching anything (ground, a wall, a body)? Sensors don't count.
function Ball:touchingAnything()
    for _, c in ipairs(self.body:getContacts()) do
        if c:isTouching() and c:isEnabled() then
            local a, b = c:getFixtures()
            local other = a:getBody() == self.body and b or a
            if not other:isSensor() then return true end
        end
    end
    return false
end

-- When can I shoot? A white ring flashes out once, the moment the ball is
-- ready after a shot
function Ball:drawReady()
    if not self.readyFlash then return end
    local x, y = self.body:getPosition()
    local r = (self.size or 20) * 0.9
    local k = 1 - self.readyFlash / Ball.READY_FLASH
    love.graphics.setColor(1, 1, 1, 0.8 * (1 - k))
    love.graphics.setLineWidth(3)
    love.graphics.circle("line", x, y, r + k * 14)
    love.graphics.setLineWidth(1)
    self.readyFlash = self.readyFlash - love.timer.getDelta()
    if self.readyFlash <= 0 then self.readyFlash = nil end
end

-- Status icons above the ball (screen-aligned, not rotated with the ball)
function Ball:drawStatus()
    if not self.body or (self.scale and self.scale <= 0) then return end
    require("src.balls.looks").drawAura(self)
    require("src.balls.status").draw(self)
    self:drawReady()
    if self.drawJump then self:drawJump() end
    local wet = self.wet or 0
    if wet <= 0 then return end
    local x, y = self.body:getPosition()
    local a = math.min(1, wet / 1.5)
    -- droplet icon (4 px pixels) above the ball
    local P = 4
    local x0, y0 = math.floor(x / P) * P - P, math.floor((y - 34) / P) * P
    require("src.pixelart").draw({ ".b.", "bbb", "bwb", ".b." }, x0, y0,
        { b = { 0.25, 0.6, 1, 0.9 * a }, w = { 0.75, 0.9, 1, 0.9 * a } }, P)
    -- drips falling off the ball
    local t = love.timer.getTime()
    for k = 0, 1 do
        local phase = (t * 1.6 + k * 0.5) % 1
        love.graphics.setColor(0.3, 0.6, 1, 0.8 * a * (1 - phase))
        love.graphics.rectangle("fill", math.floor((x - 6 + k * 10) / P) * P, math.floor((y + 10 + phase * 14) / P) * P, P, P)
    end
end

-- Base constructor for all ball types
function Ball.new(world, x, y, ballType)
    local self = setmetatable({}, Ball)
    
    -- Set ball type (default to STANDARD if not specified)
    self.ballType = ballType or Ball.TYPES.STANDARD
    
    -- Create the square ball
    self.body = love.physics.newBody(world, x, y, "dynamic")
    self.shape = love.physics.newRectangleShape(20, 20) -- 20x20 square
    
    -- Ensure the ball doesn't float by setting a higher density
    self.body:setMassData(0, 0, 2, 0) -- Increase the mass to prevent floating
    
    -- Default physics properties (will be overridden by specific ball types)
    self.fixture = love.physics.newFixture(self.body, self.shape, 2)
    self.fixture:setRestitution(0.3)
    self.fixture:setFriction(0.5)
    self.fixture:setUserData("ball")
    
    self.isLaunched = false
    self.size = 20 -- Store the ball size for collision detection
    self.inWater = false -- Flag to track if the ball is in water
    self.waterCells = {} -- Table to track which water cells the ball is in
    self.inSand = false -- Flag to track if the ball is in sand
    self.sandCells = {} -- Table to track which sand cells the ball is in
    self.world = world -- Store the world for later use
    
    return self
end

-- Update method - handles physics updates
function Ball:update(dt)
    -- Handle ball winning condition: play a satisfying fall-into-hole animation
    if self.hasWon then
        -- Initialise animation state on the very first frame
        if not self.winAnimTimer then
            self.winAnimTimer = 0
            self.scale        = 1.0
            self.body:setGravityScale(0)
            self.body:setLinearVelocity(0, 0)
            self.body:setLinearDamping(20)
            self.body:setAngularDamping(2)

            -- Determine initial orbit position relative to hole centre
            local bx, by = self.body:getPosition()
            local cx = self.winHoleCenterX or bx
            local cy = self.winHoleCenterY or by
            local odx = bx - cx
            local ody = by - cy
            self.winOrbitStartRadius = math.max(math.sqrt(odx*odx + ody*ody), 18)
            self.winOrbitAngle       = math.atan2(ody, odx)
            self.winOrbitDir         = 1  -- counter-clockwise (matches majority of orbit particles)

            -- Spawn burst particles that shoot outward from ball position
            self.winBurst = {}
            local burstColors = {
                {0.80, 0.20, 1.00}, {0.90, 0.40, 1.00},
                {0.55, 0.05, 0.90}, {1.00, 0.60, 1.00},
                {1.00, 1.00, 1.00},
            }
            local es = self.winEntrySpeed or 0
            local numParticles = es > 280 and 28 or (es > 80 and 20 or 12)
            for i = 1, numParticles do
                local angle = (i / numParticles) * math.pi * 2 + math.random() * 0.6
                local spd   = 100 + math.random() * (100 + es * 0.6)
                local col   = burstColors[math.random(#burstColors)]
                local sz    = (math.random(2) == 1) and 2 or 4
                table.insert(self.winBurst, {
                    x = bx, y = by,
                    vx = math.cos(angle) * spd,
                    vy = math.sin(angle) * spd - 30,  -- slight upward bias
                    life = 0,
                    maxLife = 0.25 + math.random() * 0.35,
                    col = col,
                    sz  = sz,
                })
            end

            -- Animation duration and base orbit speed from entry speed
            if es > 280 then
                self.winAnimDuration = 1.0
                self.winBaseAngSpeed = 2.8
            elseif es > 80 then
                self.winAnimDuration = 1.6
                self.winBaseAngSpeed = 1.8
            else
                self.winAnimDuration = 2.2
                self.winBaseAngSpeed = 1.1
            end
        end

        -- Update burst particles
        if self.winBurst then
            local i = 1
            while i <= #self.winBurst do
                local p = self.winBurst[i]
                p.x    = p.x + p.vx * dt
                p.y    = p.y + p.vy * dt
                p.vy   = p.vy + 400 * dt  -- gravity pulls them back down
                p.life = p.life + dt
                if p.life >= p.maxLife then
                    table.remove(self.winBurst, i)
                else
                    i = i + 1
                end
            end
        end

        self.winAnimTimer = self.winAnimTimer + dt
        local progress    = math.min(self.winAnimTimer / self.winAnimDuration, 1.0)

        -- Spiral orbit: radius shrinks, angular speed grows (conservation of angular momentum)
        local radFrac       = math.max(0.0, 1.0 - progress ^ 0.75)
        local currentRadius = self.winOrbitStartRadius * radFrac

        -- ω ∝ 1/r  (faster spin as it tightens toward the singularity)
        local angSpeed = self.winBaseAngSpeed
            * self.winOrbitStartRadius / math.max(currentRadius, 3)
        self.winOrbitAngle = self.winOrbitAngle + angSpeed * self.winOrbitDir * dt

        -- Teleport ball to its spiral position (physics body, no velocity fighting)
        if self.winHoleCenterX and self.winHoleCenterY then
            local tx = self.winHoleCenterX + math.cos(self.winOrbitAngle) * currentRadius
            local ty = self.winHoleCenterY + math.sin(self.winOrbitAngle) * currentRadius
            self.body:setPosition(tx, ty)
            self.body:setLinearVelocity(0, 0)
        end

        -- Visual rotation matches orbital spin
        self.body:setAngularVelocity(angSpeed * self.winOrbitDir * 3)

        -- Scale shrinks only in the final 40% (ball "absorbs" into singularity)
        local scaleProg = math.max(0.0, (progress - 0.60) / 0.40)
        self.scale      = math.max(0, 1.0 - scaleProg * scaleProg * (3 - 2 * scaleProg))

        if progress >= 1.0 then
            self.scale = 0
            return true  -- animation finished
        end
        return false  -- still animating
    end
    
    -- Get ball velocity
    local vx, vy = self.body:getLinearVelocity()
    local speed = math.sqrt(vx*vx + vy*vy)
    
    -- Apply a small torque to make the square rotate more naturally when moving
    if speed > 50 then
        -- Apply torque proportional to speed and direction
        self.body:applyTorque(vx * 0.1)
    end
    
    -- Water and lava hold it up as much as its material is lighter than
    -- them (src/balls/status.lua; the old fixed "buoyancy" pushed it down)
    require("src.balls.status").liquidForces(self, require("src.game").level)

    -- Apply water resistance if the ball is in water
    if self.inWater and speed > 10 then
        -- Calculate drag force (proportional to velocity squared)
        local dragCoefficient = self:getWaterDragCoefficient()
        self.body:applyForce(-vx * speed * dragCoefficient, -vy * speed * dragCoefficient)
    end
    
    -- Apply sand resistance if the ball is in sand
    if self.inSand and speed > 5 and self:touchesRestingSand() and not require("src.bunker").dragOff(self, dt) then
        -- Calculate drag force (proportional to velocity squared)
        local sandDragCoefficient = self:getSandDragCoefficient()
        
        local dragForceX = -vx * speed * sandDragCoefficient
        local dragForceY = -vy * speed * sandDragCoefficient
        
        -- Apply the forces - no buoyancy in sand, just resistance
        self.body:applyForce(dragForceX, dragForceY)
        
        -- Also apply a damping effect to angular velocity
        local av = self.body:getAngularVelocity()
        self.body:setAngularVelocity(av * 0.99) -- Reduced damping from 0.95 to 0.97
    end
    
    -- Check if ball has stopped: slower than its threshold, or it has stayed
    -- in a small box for a while - bobbing on the water, creeping, shaking on
    -- an edge (its speed never drops below the threshold there, and the ball
    -- couldn't be shot). A whole REST_TIME in the box: the top of a lob is
    -- only a moment.
    local stoppedThreshold = self:getStoppedThreshold()
    local bx, by = self.body:getPosition()
    local win = self.restWin
    if not win or math.abs(bx - win.x) > Ball.REST_BOX or math.abs(by - win.y) > Ball.REST_BOX then
        self.restWin = { x = bx, y = by, t = 0 }
    else
        win.t = win.t + dt
    end

    -- in a liquid it's ready as soon as it hardly moves (floating, bobbing:
    -- played like from the rough, nobody waits for the water to calm)
    local afloat = (self.waterFraction or 0) > 0 and math.abs(vx) < Ball.AFLOAT_SPEED and math.abs(vy) < Ball.AFLOAT_SPEED

    local settled = self.restWin.t >= Ball.REST_TIME and self:touchingAnything()
    if speed < stoppedThreshold or settled or afloat then
        -- (it shows it's ready: once a shot - bobbing on the water flips
        -- ready / not ready, that doesn't flash again)
        if self.isLaunched and not self.readyShown then
            self.readyFlash, self.readyShown = Ball.READY_FLASH, true
        end
        self.isLaunched = false
        return true -- Ball is stationary
    else
        return false -- Ball is still moving
    end
end

-- Check if the ball is colliding with a cell at the given position
function Ball:isCollidingWithCell(cellX, cellY, cellSize)
    local ballX, ballY = self.body:getPosition()
    local ballHalfWidth = self.size / 2
    
    -- Get ball velocity for predictive collision
    local vx, vy = self.body:getLinearVelocity()
    local speed = math.sqrt(vx*vx + vy*vy)
    
    -- For fast-moving balls, use velocity to predict collision
    local predictiveDistance = 0
    if speed > 100 then
        -- Normalize velocity
        local nvx = vx / speed
        local nvy = vy / speed
        
        -- Add a predictive factor based on speed
        predictiveDistance = math.min(speed * 0.05, cellSize * 2)
        
        -- Adjust ball position based on velocity
        ballX = ballX + nvx * predictiveDistance
        ballY = ballY + nvy * predictiveDistance
    end
    
    -- Simple AABB collision check with the predicted position
    local ballLeft = ballX - ballHalfWidth
    local ballRight = ballX + ballHalfWidth
    local ballTop = ballY - ballHalfWidth
    local ballBottom = ballY + ballHalfWidth
    
    local cellLeft = cellX * cellSize
    local cellRight = cellLeft + cellSize
    local cellTop = cellY * cellSize
    local cellBottom = cellTop + cellSize
    
    -- Check for overlap
    return ballRight > cellLeft and
           ballLeft < cellRight and
           ballBottom > cellTop and
           ballTop < cellBottom
end

-- Draw the ball
function Ball:draw(debug)
    -- Skip drawing if the ball has won (disappeared)
    if self.scale and self.scale <= 0 then
        return
    end
    
    love.graphics.push()
    
    -- Get base color based on ball type
    local baseColor = self:getColor()
    
    -- Apply environment tint
    if self.inWater then
        -- Mix with blue tint
        love.graphics.setColor(
            baseColor[1] * 0.8, 
            baseColor[2] * 0.8, 
            baseColor[3] * 1.2, 
            baseColor[4]
        )
    elseif self.inSand then
        -- Mix with sand tint
        love.graphics.setColor(
            baseColor[1] * 1.1, 
            baseColor[2] * 0.9, 
            baseColor[3] * 0.7, 
            baseColor[4]
        )
    else
        love.graphics.setColor(baseColor)
    end
    
    love.graphics.translate(self.body:getX(), self.body:getY())
    love.graphics.rotate(self.body:getAngle())

    -- Shrink visually during win animation
    if self.scale and self.scale < 1.0 and self.scale > 0 then
        love.graphics.scale(self.scale, self.scale)
    end
    -- smaller as it melts / crumbles (src/balls/status.lua)
    if self.matScale and self.matScale ~= 1 then love.graphics.scale(self.matScale, self.matScale) end

    -- Draw the ball
    local Looks = require("src.balls.looks")
    Looks.face(self, function() love.graphics.rectangle("fill", -10, -10, 20, 20) end) -- a filled 20x20 square
    
    -- Draw special indicators based on ball type
    self:drawSpecialIndicator()
    require("src.balls.looks").drawOnBall(self)
    
    -- Draw debug info
    if debug then
        -- Draw a red outline
        love.graphics.setColor(1, 0, 0, 1)
        love.graphics.rectangle("line", -10, -10, 20, 20)
        
        -- Draw axes to show rotation
        love.graphics.setColor(1, 0, 0, 1) -- Red for X axis
        love.graphics.line(0, 0, 15, 0)
        love.graphics.setColor(0, 1, 0, 1) -- Green for Y axis
        love.graphics.line(0, 0, 0, 15)
    end
    
    love.graphics.pop()

    -- Draw win burst particles (world-space, outside the ball transform)
    if self.winBurst and #self.winBurst > 0 then
        for _, p in ipairs(self.winBurst) do
            local frac  = p.life / p.maxLife
            local alpha = 1.0 - frac * frac  -- fast fade
            love.graphics.setColor(p.col[1], p.col[2], p.col[3], alpha)
            local sx = math.floor(p.x / p.sz) * p.sz
            local sy = math.floor(p.y / p.sz) * p.sz
            love.graphics.rectangle("fill", sx, sy, p.sz, p.sz)
        end
    end

    -- Draw additional debug info outside the transform
    if debug then
        local x, y = self.body:getPosition()
        local vx, vy = self.body:getLinearVelocity()
        local speed = math.sqrt(vx*vx + vy*vy)
        local angle = self.body:getAngle() * 180 / math.pi -- Convert to degrees
        
        -- Draw velocity vector
        love.graphics.setColor(1, 1, 0, 1) -- Yellow
        love.graphics.line(x, y, x + vx * 0.1, y + vy * 0.1)
        
        -- Draw bounding box
        love.graphics.setColor(0, 1, 1, 0.5) -- Cyan
        love.graphics.rectangle("line", x - 10, y - 10, 20, 20)
        
        -- Show environment and ball type status
        local yOffset = -20
        
        -- Show ball type
        self:drawDebugInfo(x, y, yOffset)
        yOffset = yOffset - 15
        
        -- Show environment status
        if self.inWater then
            love.graphics.setColor(0, 0.5, 1, 1)
            love.graphics.print("In Water", x + 15, y + yOffset)
        elseif self.inSand then
            love.graphics.setColor(0.9, 0.7, 0.3, 1)
            love.graphics.print("In Sand", x + 15, y + yOffset)
        end
    end
end

-- Shoot the ball
function Ball:shoot(direction, power)
    -- Apply power multiplier based on ball type
    local powerMultiplier = self:getPowerMultiplier()
    -- out of mud: a weak shot (src/mud.lua)
    if self.mudLie or self.inMud then
        local Mud = require("src.mud")
        powerMultiplier = powerMultiplier * Mud.SHOT_POWER
        self.mudShotTime = love.timer.getTime()
        self.mudLie = false
    end
    self.coatingLit = true -- (the shot lights a fiery coating: src/balls/status.lua)
    self.dunked = nil
    self.restWin = nil -- (it starts moving: no rest from before the shot)
    self.readyShown = nil -- (it may show it's ready once more)
    -- out of lava (a heat-proof ball sank in it): a weak shot
    if self.inLava then powerMultiplier = powerMultiplier * require("src.balls.status").LAVA_SHOT end
    -- out of sand: a weaker shot that blasts the sand out with it (src/bunker.lua)
    powerMultiplier = powerMultiplier * require("src.bunker").shot(self, direction.x, direction.y)
    
    -- Apply both linear impulse and angular impulse for more natural movement
    -- (the shot gives every ball the same speed - a heavier ball carries more
    -- momentum, it doesn't fly shorter: src/balls/materials.lua)
    local w = require("src.balls.materials").weight(self)
    self.body:applyLinearImpulse(
        direction.x * power * powerMultiplier * w,
        direction.y * power * powerMultiplier * w
    )
    
    -- Apply angular impulse for rotation
    local angularMultiplier = self:getAngularMultiplier()
    
    self.body:applyAngularImpulse(direction.x * angularMultiplier * w)
    
    self.isLaunched = true
end

-- Reset the ball to the starting position
function Ball:reset(x, y)
    -- Reset the ball to the starting position
    self.body:setPosition(x, y)
    self.body:setLinearVelocity(0, 0)
    self.body:setAngularVelocity(0)
    self.body:setAngle(0) -- Reset rotation
    self.isLaunched = false
end

-- Get the ball's position
function Ball:getPosition()
    return self.body:getPosition()
end

-- Check if the ball is moving
function Ball:isMoving()
    return self.isLaunched
end

-- Add a water cell to the ball's water cells
-- body: the water cell's physics body. Contacts are tracked per body, not per
-- cell position: bodies are reused and moved between cells (see
-- Level:updatePhysicsBodies), so the position at exit may differ from entry.
function Ball:enterWater(cellX, cellY, body)
    local key = body or (cellX .. "," .. cellY)
    self.waterCells[key] = true
    self.inWater = true
end

-- Remove a water cell from the ball's water cells
function Ball:exitWater(cellX, cellY, body)
    local key = body or (cellX .. "," .. cellY)
    self.waterCells[key] = nil
    
    -- Check if the ball is still in any water cells
    local stillInWater = false
    for _, _ in pairs(self.waterCells) do
        stillInWater = true
        break
    end
    
    self.inWater = stillInWater
end

-- Add a sand cell to the ball's sand cells
-- body: the sand cell's physics body. Contacts are tracked per body, not per
-- cell position: bodies are reused and moved between cells (see
-- Level:updatePhysicsBodies), so the position at exit may differ from entry.
function Ball:enterSand(cellX, cellY, body)
    local key = body or (cellX .. "," .. cellY)
    self.sandCells[key] = true
    self.inSand = true
end

-- Remove a sand cell from the ball's sand cells
function Ball:exitSand(cellX, cellY, body)
    local key = body or (cellX .. "," .. cellY)
    self.sandCells[key] = nil
    
    -- Check if the ball is still in any sand cells
    local stillInSand = false
    for _, _ in pairs(self.sandCells) do
        stillInSand = true
        break
    end
    
    self.inSand = stillInSand
end

-- Is any of the sand the ball touches at rest? Grains that started to fall
-- (the ball and the sand under it dropping together) don't brake it.
function Ball:touchesRestingSand()
    local level = require("src.game").level
    if not level then return true end
    local CS = require("src.cell_types").SIZE
    for body in pairs(self.sandCells) do
        if type(body) ~= "userdata" or body:isDestroyed() then return true end
        local x, y = body:getPosition()
        local row = level.cells[math.floor(y / CS)]
        local c = row and row[math.floor(x / CS)]
        if c and not c.fallSpeed then return true end
    end
    return false
end

-- Methods to be overridden by specific ball types
function Ball:getColor()
    return Ball.COLORS.WHITE
end

function Ball:drawSpecialIndicator()
    -- No special indicator for base ball
end

function Ball:drawDebugInfo(x, y, yOffset)
    love.graphics.setColor(Ball.COLORS.WHITE)
    love.graphics.print("Ball", x + 15, y + yOffset)
end

function Ball:getWaterDragCoefficient()
    return 0.01 -- Default water drag coefficient
end


function Ball:getSandDragCoefficient()
    return 0.015 -- (the force; a heavier ball is slowed less by it)
end

-- Speed lost on a hard landing in sand: less the heavier it is
function Ball:getSandCollisionDamping()
    return 0.35 * require("src.balls.materials").weight(self) ^ -0.29
end

function Ball:getStoppedThreshold()
    return 5 -- Default stopped threshold
end

function Ball:getPowerMultiplier()
    return 1.0 -- Default power multiplier
end

function Ball:getAngularMultiplier()
    return 50 -- Default angular multiplier
end

return Ball
