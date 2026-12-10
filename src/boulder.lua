-- boulder.lua - Boulder implementation using Love2D physics
--
-- A boulder is a rigid body made of "pixels" (src/pixel_mask.lua), like the
-- rigid bodies in Noita. Explosions push it and cut pixels out of it:
-- * intact boulders collide as a circle (smooth rolling, as they always have)
-- * the first time an explosion cuts into one it switches to boxes built from
--   its remaining pixels
-- * pieces that are no longer connected become boulders of their own; crumbs
--   too small to be a body fly off and settle as stone cells, so nothing of
--   the boulder just disappears

local CellTypes = require("src.cell_types")
local PixelMask = require("src.pixel_mask")

local Boulder = {}
Boulder.__index = Boulder

local crumble -- (pixels knocked out fly off: below)

-- Boulder colors
Boulder.COLORS = {
    MAIN = {0.5, 0.5, 0.5, 1}, -- Gray color for boulders
    HIGHLIGHT = {0.7, 0.7, 0.7, 1} -- Lighter gray for highlights
}

-- Tuning
Boulder.DENSITY = 8              -- intact boulder (circle) density
Boulder.MIN_PIECE_PIXELS = 6     -- smaller pieces crumble instead of becoming bodies
Boulder.CARVE_FRACTION = 0.6     -- explosions cut out pixels within this part of their radius
Boulder.PUSH_RANGE = 2.0         -- ... and push bodies within this multiple of their radius
Boulder.PUSH_SPEED = 700         -- velocity change (px/s) right at the blast centre

-- The boulder art (from an SVG, 100 x 90 units): rows of grey bands, light on
-- top, dark at the bottom. The pixel mask uses 5 x 5 unit pixels (16 x 18).
local COLS, ROWS, UNIT_PER_PIXEL = 16, 18, 5
local PALETTE = {
    {0.53, 0.53, 0.53}, {0.47, 0.47, 0.47}, {0.40, 0.40, 0.40}, {0.36, 0.36, 0.36},
    {0.30, 0.30, 0.30}, {0.27, 0.27, 0.27}, {0.23, 0.23, 0.23}, {0.20, 0.20, 0.20},
    {0.16, 0.16, 0.16},
    {0.56, 0.56, 0.56}, {0.48, 0.48, 0.48}, -- highlights
}
-- { width in units, top y in units (-50..30), palette index }
local LAYERS = {
    {20, -50, 1}, {40, -40, 2}, {60, -30, 3}, {60, -20, 4}, {80, -10, 5},
    {80, 0, 6}, {80, 10, 7}, {60, 20, 8}, {40, 30, 9},
    {20, -20, 10}, {20, -10, 11}, -- highlights drawn over the bands
}

local function buildMask()
    local m = PixelMask.new(COLS, ROWS)
    for _, l in ipairs(LAYERS) do
        local w, top, colour = l[1], l[2], l[3]
        local r0 = (top + 50) / UNIT_PER_PIXEL
        local c0 = (40 - w / 2) / UNIT_PER_PIXEL
        for r = r0, r0 + 10 / UNIT_PER_PIXEL - 1 do
            for c = c0, c0 + w / UNIT_PER_PIXEL - 1 do
                PixelMask.set(m, c, r, colour)
            end
        end
    end
    return m
end

-- Shared fields of a boulder and its pieces
local function initCommon(self, world, size)
    self.size = size
    local scale = size / 100
    self.pixel = UNIT_PER_PIXEL * scale            -- pixel side in world px
    self.ox = -COLS * self.pixel / 2               -- local position of the mask's corner
    self.oy = -ROWS * self.pixel / 2
    self.inWater = false
    self.waterCells = {}
    self.inSand = false
    self.sandCells = {}
    self.world = world
end

-- Constructor
function Boulder.new(world, x, y, size, density)
    local self = setmetatable({}, Boulder)
    
    -- Default size if not specified
    size = size or 60 -- Increased from 30 to 60 (2x larger)
    initCommon(self, world, size)
    self.mask = buildMask()
    self.intact = true
    
    -- Create the boulder physics body
    self.body = love.physics.newBody(world, x, y, "dynamic")
    
    -- Create a simple circular collision shape for smoother interaction with the ball
    local collisionRadius = size * 0.45 -- 45% of the visual size
    if density then
        -- (rubble: a rough octagon - round stones would pour like water,
        -- a heap of them never stands)
        local pts = {}
        for k = 0, 7 do
            local a = k * math.pi / 4 + math.pi / 8
            local rr = collisionRadius * (0.88 + 0.12 * ((k * 37 + math.floor(x + y)) % 5) / 4)
            pts[#pts + 1] = math.cos(a) * rr; pts[#pts + 1] = math.sin(a) * rr
        end
        self.shape = love.physics.newPolygonShape(pts)
    else
        self.shape = love.physics.newCircleShape(collisionRadius)
    end
    self.collisionRadius = collisionRadius
    
    -- Physics properties
    -- (density: lighter rubble - small loose rocks a shot knocks about)
    self.density = density or Boulder.DENSITY
    self.fixture = love.physics.newFixture(self.body, self.shape, self.density) -- Higher density than ball
    self.fixture:setRestitution(0.1) -- Less bouncy than ball
    self.fixture:setFriction(0.9) -- More friction than ball
    self.fixture:setUserData(self) -- Set the boulder object as user data for collision detection

    -- Density of the pixel boxes once damaged, so the mass per pixel matches
    -- the intact boulder's mass
    local pixelArea = self.mask.count * self.pixel * self.pixel
    self.pixelDensity = self.density * math.pi * collisionRadius * collisionRadius / pixelArea
    
    return self
end

-- Replace the body's fixtures with boxes covering the remaining pixels
function Boulder:rebuildFixtures()
    for _, f in ipairs(self.body:getFixtures()) do f:destroy() end
    self.shape = nil
    self.fixture = nil
    local p = self.pixel
    for _, rc in ipairs(PixelMask.rects(self.mask)) do
        local shape = love.physics.newRectangleShape(
            self.ox + (rc.c + rc.w / 2) * p, self.oy + (rc.r + rc.h / 2) * p, rc.w * p, rc.h * p)
        local fixture = love.physics.newFixture(self.body, shape, self.pixelDensity)
        fixture:setRestitution(0.1)
        fixture:setFriction(0.9)
        fixture:setUserData(self)
        self.fixture = self.fixture or fixture
    end
    -- Bounding circle around the centre of mass (water / sand detection)
    local lcx, lcy = self.body:getLocalCenter()
    local r2 = 0
    for i in pairs(self.mask.cells) do
        local c, r = PixelMask.colRow(self.mask, i)
        for _, corner in ipairs({ { c, r }, { c + 1, r }, { c, r + 1 }, { c + 1, r + 1 } }) do
            local dx = self.ox + corner[1] * p - lcx
            local dy = self.oy + corner[2] * p - lcy
            if dx * dx + dy * dy > r2 then r2 = dx * dx + dy * dy end
        end
    end
    self.collisionRadius = math.sqrt(r2)
end

-- The entries of a pixel table (timber, burning: src/beam.lua) whose pixels
-- are in `mask`
function Boulder.subset(t, mask)
    if not t then return nil end
    local out
    for i, v in pairs(t) do
        if mask.cells[i] ~= nil then out = out or {}; out[i] = v end
    end
    return out
end

-- A piece broken off `parent`: same transform, its own pixels, and the
-- velocity the parent had at the piece's centre of mass
function Boulder.newPiece(parent, mask)
    local self = setmetatable({}, Boulder)
    initCommon(self, parent.world, parent.size)
    -- (the parent's own pixel grid: a piece of the level has one pixel per
    -- cell and its own size - with the stone boulder's grid its pieces were
    -- drawn and placed wrong - and its material)
    self.pixel, self.ox, self.oy = parent.pixel, parent.ox, parent.oy
    self.palette, self.material, self.brittle, self.settleType =
        parent.palette, parent.material, parent.brittle, parent.settleType
    self.colourType = parent.colourType
    if parent.colourType then
        for _, colour in pairs(mask.cells) do
            if parent.colourType[colour] == CellTypes.TYPES.GOLD then self.ore = true; break end
        end
    end
    self.mask = mask
    self.timber, self.burn = Boulder.subset(parent.timber, mask), Boulder.subset(parent.burn, mask)
    self.intact = false
    self.pixelDensity = parent.pixelDensity
    local x, y = parent.body:getPosition()
    self.body = love.physics.newBody(parent.world, x, y, "dynamic")
    self.body:setGravityScale(parent.body:getGravityScale())
    self.body:setAngle(parent.body:getAngle())
    self:rebuildFixtures()
    local wx, wy = self.body:getWorldCenter()
    self.body:setLinearVelocity(parent.body:getLinearVelocityFromWorldPoint(wx, wy))
    self.body:setAngularVelocity(parent.body:getAngularVelocity())
    return self
end

-- A piece of the level that lost its hold (src/collapse.lua): a body made
-- of its cells - one pixel per cell, in the cells' colours. cells: list of
-- { x, y, type } (4-connected).
Boulder.CELL_DENSITY = 2.5
Boulder.SHATTER_SPEED = 260 -- px/s: a glass piece that stops this hard shatters
-- A piece of the level falls with twice the world's gravity: with the
-- world's 63 cells/s² a lump of ice drifted down like a balloon (one cell
-- is a hand's width, the ball's gravity is tuned for long shots)
Boulder.PIECE_GRAVITY = 2
function Boulder.fromCells(level, cells)
    local CS = CellTypes.SIZE
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    local counts = {}
    for _, c in ipairs(cells) do
        minX, minY = math.min(minX, c[1]), math.min(minY, c[2])
        maxX, maxY = math.max(maxX, c[1]), math.max(maxY, c[2])
        counts[c[3]] = (counts[c[3]] or 0) + 1
    end
    local cols, rows = maxX - minX + 1, maxY - minY + 1
    local self = setmetatable({}, Boulder)
    self.size = math.max(cols, rows) * CS
    self.pixel = CS
    self.ox, self.oy = -cols * CS / 2, -rows * CS / 2
    self.inWater, self.waterCells, self.inSand, self.sandCells = false, {}, false, {}
    self.world = level.world
    self.intact = false
    self.pixelDensity = Boulder.CELL_DENSITY
    -- palette: three shades of each material's colour
    self.palette, self.material = {}, nil
    self.colourType = {} -- (palette colour -> the cell type of that pixel: src/piece_react.lua)
    local index = {}
    for t, n in pairs(counts) do
        if not self.material or n > counts[self.material] then self.material = t end
        local c = CellTypes.COLORS[t]
        index[t] = #self.palette + 1
        for k = 0, 2 do self.colourType[index[t] + k] = t end
        for _, k in ipairs({ 1.0, 0.92, 1.08 }) do
            self.palette[#self.palette + 1] = { c[1] * k, c[2] * k, c[3] * k, math.max(0.8, c[4] or 1) }
        end
    end
    self.brittle = self.material == CellTypes.TYPES.GLASS
    self.ore = (counts[CellTypes.TYPES.GOLD] or 0) > 0 -- (a hard landing cracks it into nuggets)
    self.settleType = self.material
    self.mask = PixelMask.new(cols, rows)
    for _, c in ipairs(cells) do
        local shade = (c[1] * 7 + c[2] * 13) % 3
        PixelMask.set(self.mask, c[1] - minX, c[2] - minY, index[c[3]] + shade)
        -- timber in it burns on as a body (src/beam.lua): c[4] = burn time left
        if c[3] == CellTypes.TYPES.BEAM then
            local i = PixelMask.index(self.mask, c[1] - minX, c[2] - minY)
            self.timber = self.timber or {}
            self.timber[i] = true
            if c[4] then self.burn = self.burn or {}; self.burn[i] = { t = c[4], flame = 0 } end
        end
    end
    self.body = love.physics.newBody(level.world, (minX + cols / 2) * CS, (minY + rows / 2) * CS, "dynamic")
    self.body:setGravityScale(Boulder.PIECE_GRAVITY)
    self:rebuildFixtures()
    return self
end

-- A log (the bog): a piece of timber w cells long, 2 thick, its bottom row
-- at row y - it floats on water (Boulder:update: self.floats) and burns.
-- An ice floe (the ice caves) the same of ice (cellType): slippery.
Boulder.FLOAT = 1.6 -- water holds it up this many times its weight
function Boulder.log(level, x, y, w, cellType)
    local cells = {}
    for dx = 0, w - 1 do
        for dy = 0, 1 do cells[#cells + 1] = { x + dx, y - dy, cellType or CellTypes.TYPES.BEAM } end
    end
    local b = Boulder.fromCells(level, cells)
    b.floats = true
    return b
end

-- A glass piece that landed hard: all of it shatters (shards that settle as
-- sand). Outside the physics step.
function Boulder:shatterAll(level)
    if not self.body then return end
    local x, y = self.body:getPosition()
    for i, colour in pairs(self.mask.cells) do
        crumble(level, self, i, colour, x, y, self.size, true)
    end
    level.crumbArea = 0
    self.body:destroy()
    self.body = nil
    self.destroyed = true
    local Sound = require("src.sound")
    if Sound.play then pcall(Sound.play, "stone", 0.7, 2.2) end
    require("src.events").emit("glass_shattered", self.mask.count)
end

-- Update method - handles physics updates
function Boulder:update(dt)
    if not self.body then return true end
    -- Get boulder velocity
    local vx, vy = self.body:getLinearVelocity()
    local speed = math.sqrt(vx*vx + vy*vy)
    -- a log floats: water at its middle pushes it up (more than its weight),
    -- and slows it (it settles on the surface and bobs)
    if self.floats then
        local Game = package.loaded["src.game"]
        local level = Game and Game.level
        if level then
            local x, y = self.body:getPosition()
            local CS = CellTypes.SIZE
            local t = level:getCellType(math.floor(x / CS), math.floor(y / CS))
            if t == CellTypes.TYPES.WATER or t == CellTypes.TYPES.SPRAY_WATER then
                local m = self.body:getMass()
                local gy = select(2, self.body:getWorld():getGravity()) * self.body:getGravityScale()
                self.body:applyForce(0, -m * gy * Boulder.FLOAT)
                self.body:setLinearVelocity(vx * 0.97, vy * 0.9)
                self.body:setAngularVelocity(self.body:getAngularVelocity() * 0.9)
                self.inWater = true
            end
        end
    end
    -- a falling glass piece that comes to a hard stop shatters (Level:updateBoulders)
    -- (an ore piece that lands hard cracks into nuggets - not on sand or in water)
    if self.brittle or self.ore then
        if (self.lastSpeed or 0) > Boulder.SHATTER_SPEED and speed < self.lastSpeed * 0.45 then
            if self.brittle then self.pendingShatter = true
            elseif not (self.inWater or self.inSand) then self.pendingCrack = true end
        end
        self.lastSpeed = speed
    end
    
    -- Apply water resistance if the boulder is in water
    if self.inWater and speed > 10 then
        -- Calculate drag force (proportional to velocity squared)
        local dragCoefficient = self:getWaterDragCoefficient()
        
        local dragForceX = -vx * speed * dragCoefficient
        local dragForceY = -vy * speed * dragCoefficient
        
        -- Apply buoyancy (upward force) - less than ball due to higher density
        local buoyancyForce = self:getBuoyancyForce()
        
        -- Apply the forces
        self.body:applyForce(dragForceX, dragForceY + buoyancyForce)
    end
    
    -- Apply sand resistance if the boulder is in sand
    if self.inSand and speed > 5 then
        -- Calculate drag force (proportional to velocity squared)
        local sandDragCoefficient = self:getSandDragCoefficient()
        
        local dragForceX = -vx * speed * sandDragCoefficient
        local dragForceY = -vy * speed * sandDragCoefficient
        
        -- Apply the forces - no buoyancy in sand, just resistance
        self.body:applyForce(dragForceX, dragForceY)
        
        -- Also apply a damping effect to angular velocity
        local av = self.body:getAngularVelocity()
        self.body:setAngularVelocity(av * 0.97)
    end
    
    -- Check if boulder has stopped
    local stoppedThreshold = 5
    
    if speed < stoppedThreshold then
        return true -- Boulder is stationary
    else
        return false -- Boulder is still moving
    end
end

-- World position of the centre of pixel i
function Boulder:pixelWorldCenter(i)
    local c, r = PixelMask.colRow(self.mask, i)
    return self.body:getWorldPoint(self.ox + (c + 0.5) * self.pixel, self.oy + (r + 0.5) * self.pixel)
end

-- Pixels knocked out of a boulder fly off as small grey crumbs. Every
-- `CELL_AREA` worth of crumbs, one of them settles as a stone cell where it
-- lands, so the boulder's stone stays in the world.
crumble = function(level, boulder, i, colour, bx, by, radius, gentle)
    if not level then return end
    local Cell = require("cell")
    local wx, wy = boulder:pixelWorldCenter(i)
    local dx, dy = wx - bx, wy - by
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 0.001 then dx, dy, d = 0, -1, 1 end
    local impact = math.max(0.2, 1 - d / radius)
    local gx = math.floor(wx / Cell.SIZE)
    local gy = math.floor(wy / Cell.SIZE)
    local crumb = Cell.new(level.world, gx, gy, CellTypes.TYPES.VISUAL_DIRT)
    local p = boulder.pixel
    crumb.visualX, crumb.visualY = wx - p / 2, wy - p / 2
    crumb.velocityX = dx / d * 600 * impact + math.random(-80, 80)
    crumb.velocityY = dy / d * 600 * impact - 250 + math.random(-80, 80)
    local col = (boulder.palette or PALETTE)[colour] or PALETTE[5]
    crumb.color = { col[1], col[2], col[3] }
    if gentle then -- (a piece that shatters where it lies: the shards drop)
        crumb.velocityX = math.random(-90, 90)
        crumb.velocityY = -60 + math.random(-60, 60)
    end
    crumb.size = p

    level.crumbArea = (level.crumbArea or 0) + p * p
    if boulder.brittle then -- (glass: shards that are gone)
        crumb.willSettle = false
        crumb.maxLifetime = 0.9 + math.random() * 0.8
    elseif level.crumbArea >= Cell.SIZE * Cell.SIZE then
        level.crumbArea = level.crumbArea - Cell.SIZE * Cell.SIZE
        crumb.willSettle = true
        -- (its own material - a piece of timber and ore drops timber and
        -- ore - and burning timber settles burning)
        crumb.settleType = (boulder.colourType and boulder.colourType[colour]) or boulder.settleType or CellTypes.TYPES.STONE
        -- (a crumb of ore is loose gold: a nugget, never a cell of ore left
        -- hanging where the body that held it moved on)
        if crumb.settleType == CellTypes.TYPES.GOLD then crumb.settleType = CellTypes.TYPES.NUGGET end
        crumb.burnT = boulder.burn and boulder.burn[i] and boulder.burn[i].t
        -- the rubble that stays drops near the boulder instead of flying away
        crumb.velocityX = crumb.velocityX * 0.35
        crumb.velocityY = crumb.velocityY * 0.35
    else
        crumb.willSettle = false
        crumb.maxLifetime = 2.5
    end
    level.visualSandCells = level.visualSandCells or {}
    table.insert(level.visualSandCells, crumb)
end

-- Cut the pixels within the explosion's carve radius out of this boulder.
-- Returns: list of new pieces (boulders), and true if this boulder is gone.
-- Must be called while the physics world is not locked.
function Boulder:applyBlast(level, bx, by, radius, carveR)
    carveR = carveR or radius * Boulder.CARVE_FRACTION
    -- quick reject with the bounding circle
    local cx, cy = self:getPosition()
    local reach = carveR + (self.intact and self.size * 0.75 or self.collisionRadius)
    if (cx - bx) ^ 2 + (cy - by) ^ 2 > reach * reach then return {}, false end

    local cells = self.mask.cells
    local removed = 0
    for i = 1, self.mask.cols * self.mask.rows do
        if cells[i] ~= nil then
            local wx, wy = self:pixelWorldCenter(i)
            if (wx - bx) ^ 2 + (wy - by) ^ 2 <= carveR * carveR then
                crumble(level, self, i, cells[i], bx, by, radius)
                cells[i] = nil
                self.mask.count = self.mask.count - 1
                removed = removed + 1
            end
        end
    end
    self.lastRemoved = removed -- (pixels cut out: the bullet pays for them)
    if removed == 0 then return {}, false end
    return self:split(level, bx, by, radius)
end

-- Pixels were taken out (a blast, timber burnt away): the pieces that are no
-- longer joined become bodies of their own, crumbs too small for a body fly
-- off. Returns the new pieces and true if this one is gone.
function Boulder:split(level, bx, by, radius)
    self.intact = false
    local pieces = PixelMask.components(self.mask)
    local newPieces = {}
    local keep = nil
    for _, piece in ipairs(pieces) do
        if piece.count >= Boulder.MIN_PIECE_PIXELS then
            if not keep then
                keep = piece
            else
                newPieces[#newPieces + 1] = Boulder.newPiece(self, piece)
            end
        else
            -- too small for a body: crumbles
            for i, colour in pairs(piece.cells) do
                crumble(level, self, i, colour, bx, by, radius)
            end
        end
    end

    if not keep then
        self.body:destroy()
        self.body = nil
        self.destroyed = true
        return newPieces, true
    end
    self.mask = keep
    self.timber, self.burn = Boulder.subset(self.timber, keep), Boulder.subset(self.burn, keep)
    self:rebuildFixtures()
    return newPieces, false
end

-- Push this boulder away from an explosion at (bx, by)
function Boulder:pushFromBlast(bx, by, radius)
    if not self.body then return end
    local range = radius * Boulder.PUSH_RANGE
    local x, y = self.body:getWorldCenter()
    local dx, dy = x - bx, y - by
    local d = math.sqrt(dx * dx + dy * dy)
    if d >= range then return end
    if d < 0.001 then dx, dy, d = 0, -1, 1 end
    local dv = (1 - d / range) * Boulder.PUSH_SPEED
    local m = self.body:getMass()
    self.body:applyLinearImpulse(dx / d * dv * m, (dy / d * dv - dv * 0.3) * m)
end

-- Draw the boulder: one rectangle per run of same-coloured pixels in a row
function Boulder:draw(debug)
    if not self.body then return end
    local x, y = self.body:getPosition()
    local angle = self.body:getAngle()

    -- Environment tint
    local tr, tg, tb = 1, 1, 1
    if self.inWater then
        tr, tg, tb = 0.8, 0.8, 1.2
    elseif self.inSand then
        tr, tg, tb = 1.1, 0.9, 0.7
    end

    love.graphics.push()
    love.graphics.translate(x, y)
    love.graphics.rotate(angle)

    local m, p = self.mask, self.pixel
    local cells, cols = m.cells, m.cols
    for r = 0, m.rows - 1 do
        local c = 0
        while c < cols do
            local colour = cells[r * cols + c + 1]
            if colour then
                local run = 1
                while c + run < cols and cells[r * cols + c + run + 1] == colour do run = run + 1 end
                local col = (self.palette or PALETTE)[colour]
                love.graphics.setColor(col[1] * tr, col[2] * tg, col[3] * tb, col[4] or 1)
                love.graphics.rectangle("fill", self.ox + c * p, self.oy + r * p, run * p, p)
                c = c + run
            else
                c = c + 1
            end
        end
    end

    -- pixels melting in lava (src/piece_react.lua): glowing
    if self.melt then
        for i, acc in pairs(self.melt) do
            if cells[i] ~= nil then
                local c, r = PixelMask.colRow(m, i)
                love.graphics.setColor(1, 0.4, 0.1, math.min(0.8, acc))
                love.graphics.rectangle("fill", self.ox + c * p, self.oy + r * p, p, p)
            end
        end
    end

    -- burning timber (src/beam.lua): glowing, charring as it burns down
    if self.burn then
        local now = love.timer.getTime()
        local BURN = require("src.beam").BURN_TIME
        for i, f in pairs(self.burn) do
            local c, r = PixelMask.colRow(m, i)
            local fl = 0.5 + 0.5 * math.sin(now * 11 + i * 1.7)
            love.graphics.setColor(0.15, 0.08, 0.04, 0.6 * (1 - math.max(0, f.t / BURN)))
            love.graphics.rectangle("fill", self.ox + c * p, self.oy + r * p, p, p)
            love.graphics.setColor(1, 0.45 + 0.3 * fl, 0.1, 0.35 + 0.35 * fl)
            love.graphics.rectangle("fill", self.ox + c * p, self.oy + r * p, p, p)
        end
    end

    if debug then
        love.graphics.setColor(1, 0, 0, 1)
        for _, f in ipairs(self.body:getFixtures()) do
            local shape = f:getShape()
            if shape:getType() == "circle" then
                love.graphics.circle("line", 0, 0, shape:getRadius())
            else
                love.graphics.polygon("line", shape:getPoints())
            end
        end
        -- Draw axes to show rotation
        love.graphics.line(0, 0, self.size / 2, 0)
        love.graphics.setColor(0, 1, 0, 1) -- Green for Y axis
        love.graphics.line(0, 0, 0, self.size / 2)
    end

    love.graphics.pop()

    -- Draw additional debug info outside the transform
    if debug then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print("Boulder", x + self.size / 2 + 5, y - 15)
        
        -- Show environment status
        if self.inWater then
            love.graphics.setColor(0, 0.5, 1, 1)
            love.graphics.print("In Water", x + self.size / 2 + 5, y)
        elseif self.inSand then
            love.graphics.setColor(0.9, 0.7, 0.3, 1)
            love.graphics.print("In Sand", x + self.size / 2 + 5, y)
        end
    end
end

-- Check if the boulder is colliding with a cell at the given position
-- (bounding circle: the collision circle while intact, else around the pieces)
function Boulder:isCollidingWithCell(cellX, cellY, cellSize)
    if not self.body then return false end
    local boulderX, boulderY = self:getPosition()
    local radius = self.collisionRadius
    
    -- Simple circle-rectangle collision check
    local cellLeft = cellX * cellSize
    local cellRight = cellLeft + cellSize
    local cellTop = cellY * cellSize
    local cellBottom = cellTop + cellSize
    
    -- Find the closest point on the rectangle to the circle center
    local closestX = math.max(cellLeft, math.min(boulderX, cellRight))
    local closestY = math.max(cellTop, math.min(boulderY, cellBottom))
    
    -- Calculate the distance between the closest point and the circle center
    local distanceX = boulderX - closestX
    local distanceY = boulderY - closestY
    local distanceSquared = distanceX * distanceX + distanceY * distanceY
    
    -- Check if the distance is less than the radius squared
    return distanceSquared <= (radius * radius)
end

-- Add a water cell to the boulder's water cells
function Boulder:enterWater(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.waterCells[key] = true
    self.inWater = true
end

-- Remove a water cell from the boulder's water cells
function Boulder:exitWater(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.waterCells[key] = nil
    
    -- Check if the boulder is still in any water cells
    local stillInWater = false
    for _, _ in pairs(self.waterCells) do
        stillInWater = true
        break
    end
    
    self.inWater = stillInWater
end

-- Add a sand cell to the boulder's sand cells
function Boulder:enterSand(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.sandCells[key] = true
    self.inSand = true
end

-- Remove a sand cell from the boulder's sand cells
function Boulder:exitSand(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.sandCells[key] = nil
    
    -- Check if the boulder is still in any sand cells
    local stillInSand = false
    for _, _ in pairs(self.sandCells) do
        stillInSand = true
        break
    end
    
    self.inSand = stillInSand
end

-- Get the boulder's position (centre of mass once it is no longer intact:
-- a broken-off piece's body origin can lie outside the piece)
function Boulder:getPosition()
    if self.intact then return self.body:getPosition() end
    return self.body:getWorldCenter()
end

-- Physics property methods
function Boulder:getWaterDragCoefficient()
    return 0.02 -- Higher water drag than ball
end

function Boulder:getBuoyancyForce()
    return 50 -- Lower buoyancy than ball due to higher density
end

function Boulder:getSandDragCoefficient()
    return 0.05 -- Higher sand drag than ball
end

return Boulder
