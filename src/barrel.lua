-- src/barrel.lua - Barrels: hit one hard and it goes off
--
-- One object, three contents (kind):
-- * "explosive": explodes - fire, blasts terrain, cuts boulders, sets off
--   other barrels nearby
-- * "sand":  bursts and showers sand around (piles up, can bury or build)
-- * "water": bursts and floods the area (puts out fire, fills pits)

local CellTypes = require("src.cell_types")
local Fire      = require("src.fire")

local Barrel = {}
Barrel.__index = Barrel

-- Visual dimensions (pixels)
Barrel.WIDTH  = 24
Barrel.HEIGHT = 32

-- Physics dimensions (slightly smaller than visual)
local PHYS_W = 20
local PHYS_H = 27

-- Colors per kind
local BAND = {0.20, 0.13, 0.08, 1}       -- Very dark metal hoop
Barrel.KINDS = {
    explosive = {
        BODY      = {0.55, 0.18, 0.15, 1},   -- Dark rust-red body
        CAP       = {0.42, 0.13, 0.11, 1},   -- Slightly darker cap / rim
        BAND      = BAND,
        DANGER    = {1.00, 0.55, 0.00, 1},   -- Orange X danger marking
        HIGHLIGHT = {0.68, 0.28, 0.22, 1},   -- Left-edge highlight streak
    },
    sand = {
        BODY      = {0.70, 0.56, 0.30, 1},
        CAP       = {0.55, 0.43, 0.22, 1},
        BAND      = BAND,
        DANGER    = {0.96, 0.86, 0.55, 1},   -- sand-coloured grains
        HIGHLIGHT = {0.82, 0.68, 0.40, 1},
        material  = CellTypes.TYPES.SAND,
    },
    water = {
        BODY      = {0.16, 0.36, 0.70, 1},
        CAP       = {0.11, 0.26, 0.52, 1},
        BAND      = BAND,
        DANGER    = {0.55, 0.85, 1.00, 1},   -- light-blue droplet
        HIGHLIGHT = {0.30, 0.50, 0.85, 1},
        material  = CellTypes.TYPES.WATER,
    },
}
Barrel.KIND_NAMES = { "explosive", "sand", "water" }

-- Burst (sand / water barrels): how much material comes out. The burst fills
-- the open space around the barrel (it does not pass through walls) up to
-- BURST_CELLS cells within BURST_RADIUS, and throws BURST_SPRAY more grains
-- that land and settle as the same material.
Barrel.BURST_RADIUS = 12
Barrel.BURST_CELLS = 220
Barrel.BURST_SPRAY = 70

-- Constructor (kind: "explosive" (default), "sand" or "water")
function Barrel.new(world, x, y, kind)
    local self = setmetatable({}, Barrel)

    self.isBarrel = true   -- Marker used by collision detection
    self.kind = Barrel.KINDS[kind] and kind or "explosive"
    local COLORS = Barrel.KINDS[self.kind]

    self.body    = love.physics.newBody(world, x, y, "dynamic")
    self.shape   = love.physics.newRectangleShape(PHYS_W, PHYS_H)
    self.fixture = love.physics.newFixture(self.body, self.shape, 3)  -- density 3
    self.fixture:setRestitution(0.20)
    self.fixture:setFriction(0.70)
    self.fixture:setUserData(self)   -- barrel object as fixture user-data
    self.body:setUserData(self)      -- also on the body for easy retrieval

    -- Explosion state
    self.exploded         = false
    self.pendingExplosion = false
    self.armed            = false    -- becomes true after armTimer seconds
    self.armTimer         = 0.5     -- grace period before barrel can be triggered

    -- Environment state (identical pattern to boulder.lua)
    self.inWater   = false
    self.waterCells = {}
    self.inSand    = false
    self.sandCells  = {}
    self.world = world

    return self
end

-- ──────────────────────────────────────────────────────────────────────────────
-- Update
-- ──────────────────────────────────────────────────────────────────────────────
function Barrel:update(dt)
    if self.exploded then return true end

    -- Arm timer: ignore collisions right after placement so the barrel
    -- doesn't immediately explode from the initial physics settling.
    if not self.armed then
        self.armTimer = self.armTimer - dt
        if self.armTimer <= 0 then
            self.armed = true
        end
    end

    local vx, vy = self.body:getLinearVelocity()
    local speed  = math.sqrt(vx * vx + vy * vy)

    -- Water drag + slight buoyancy
    if self.inWater and speed > 10 then
        local drag = 0.025
        self.body:applyForce(-vx * speed * drag, -vy * speed * drag + 35)
    end

    -- Sand drag
    if self.inSand and speed > 5 then
        local drag = 0.06
        self.body:applyForce(-vx * speed * drag, -vy * speed * drag)
        local av = self.body:getAngularVelocity()
        self.body:setAngularVelocity(av * 0.97)
    end

    return speed < 5
end

-- ──────────────────────────────────────────────────────────────────────────────
-- Draw
-- ──────────────────────────────────────────────────────────────────────────────
function Barrel:draw(debug)
    if self.exploded then return end

    love.graphics.push()

    local x, y = self.body:getPosition()
    love.graphics.translate(x, y)
    love.graphics.rotate(self.body:getAngle())

    local hw = Barrel.WIDTH  / 2   -- 12
    local hh = Barrel.HEIGHT / 2   -- 16

    local COLORS = Barrel.KINDS[self.kind]

    -- Environment tint multipliers
    local tr, tg, tb = 1, 1, 1
    if self.inWater then
        tr, tg, tb = 0.78, 0.82, 1.20
    elseif self.inSand then
        tr, tg, tb = 1.10, 0.90, 0.70
    end

    local function setCol(c)
        love.graphics.setColor(c[1] * tr, c[2] * tg, c[3] * tb, c[4])
    end

    -- ── main body ──────────────────────────────────────────────────────────
    setCol(COLORS.BODY)
    love.graphics.rectangle("fill", -hw, -hh, Barrel.WIDTH, Barrel.HEIGHT, 2, 2)

    -- ── top and bottom caps ───────────────────────────────────────────────
    setCol(COLORS.CAP)
    love.graphics.rectangle("fill", -hw, -hh,    Barrel.WIDTH, 5)   -- top
    love.graphics.rectangle("fill", -hw,  hh - 5, Barrel.WIDTH, 5)  -- bottom

    -- ── metal hoops ────────────────────────────────────────────────────────
    setCol(COLORS.BAND)
    love.graphics.rectangle("fill", -hw, -hh + 7,  Barrel.WIDTH, 3)  -- upper hoop
    love.graphics.rectangle("fill", -hw,        -2, Barrel.WIDTH, 4)  -- centre hoop
    love.graphics.rectangle("fill", -hw,  hh - 10, Barrel.WIDTH, 3)  -- lower hoop

    -- ── marker (centred in the upper belly): what's inside ────────────────
    setCol(COLORS.DANGER)
    if self.kind == "explosive" then
        love.graphics.setLineWidth(2)
        local mx, my = 7, 5
        -- X centred at (0, -6) in local coords
        love.graphics.line(-mx, -6 - my,  mx, -6 + my)
        love.graphics.line( mx, -6 - my, -mx, -6 + my)
        love.graphics.setLineWidth(1)
    elseif self.kind == "sand" then
        for _, g in ipairs({ { -5, -9 }, { 1, -10 }, { 5, -6 }, { -3, -4 }, { 2, -2 }, { -7, -3 } }) do
            love.graphics.rectangle("fill", g[1], g[2], 2, 2)
        end
    else
        love.graphics.circle("fill", 0, -4, 4)
        love.graphics.polygon("fill", -4, -5, 4, -5, 0, -12)
    end

    -- ── left-edge highlight streak ─────────────────────────────────────────
    setCol(COLORS.HIGHLIGHT)
    love.graphics.rectangle("fill", -hw, -hh + 5, 2, Barrel.HEIGHT - 10)

    -- ── debug physics shape ────────────────────────────────────────────────
    if debug and self.body then
        love.graphics.setColor(1, 0, 0, 0.8)
        love.graphics.rectangle("line", -PHYS_W / 2, -PHYS_H / 2, PHYS_W, PHYS_H)
        love.graphics.setColor(1, 0, 0, 1)
        love.graphics.line(0, 0, PHYS_W / 2, 0)
        love.graphics.setColor(0, 1, 0, 1)
        love.graphics.line(0, 0, 0, PHYS_H / 2)
    end

    -- ── fuse light: blinks once the barrel is armed (a hit sets it off) ────
    if self.armed then
        local blink = 0.5 + 0.5 * math.sin(love.timer.getTime() * 7)
        love.graphics.setColor(1, 0.15 + 0.5 * blink, 0.1, 0.6 + 0.4 * blink)
        love.graphics.rectangle("fill", -2, -hh - 4, 4, 4)
    end

    love.graphics.pop()

    -- Labels rendered outside the local transform
    if debug then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print("Barrel", x + hw + 3, y - 15)
        if self.pendingExplosion then
            love.graphics.setColor(1, 0.2, 0.2, 1)
            love.graphics.print("BOOM!", x + hw + 3, y)
        end
    end
end

-- Sand / water barrel goes off: the barrel breaks, its contents shower the
-- area. Half fills the empty cells around it (dense in the middle), half flies
-- out as grains / drops that land and become sand / water where they fall.
function Barrel:burst(level, ball)
    local Cell = require("cell")
    local Sound = require("src.sound")
    local kind = Barrel.KINDS[self.kind]
    local mat = kind.material
    local wx, wy = self.body:getPosition()
    if self.fixture then self.fixture:destroy(); self.fixture = nil end
    self.body:destroy()
    self.body = nil

    local gx, gy = math.floor(wx / Cell.SIZE), math.floor(wy / Cell.SIZE)
    local R = Barrel.BURST_RADIUS
    local T = CellTypes.TYPES
    local function inside(cx, cy) return cx >= 0 and cy >= 0 and cx < level.width and cy < level.height end
    -- breadth-first through the open cells from the barrel outwards, so the
    -- material fills the room around it and does not leak through walls
    local seen, queue, head, placed = {}, { { gx, gy } }, 1, 0
    seen[gy * level.width + gx] = true
    while head <= #queue and placed < Barrel.BURST_CELLS do
        local cx, cy = queue[head][1], queue[head][2]
        head = head + 1
        local t = level:getCellType(cx, cy)
        local open = t == T.EMPTY or t == T.SMOKE
        if t == T.FIRE and mat == T.WATER then
            Fire.douse(level, cx, cy)
            open = true
        end
        if open or (cx == gx and cy == gy) then -- (a half-buried barrel still bursts out)
            local dx, dy = cx - gx, cy - gy
            local d = math.sqrt(dx * dx + dy * dy)
            if (t == T.EMPTY or t == T.SMOKE) and math.random() < 0.95 - 0.35 * d / R then
                level:setCellType(cx, cy, mat)
                placed = placed + 1
            end
            for _, n in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local nx, ny = cx + n[1], cy + n[2]
                local k = ny * level.width + nx
                if inside(nx, ny) and not seen[k] and (nx - gx) ^ 2 + (ny - gy) ^ 2 <= R * R then
                    seen[k] = true
                    queue[#queue + 1] = { nx, ny }
                end
            end
        end
    end
    -- water also puts out fire just beyond the flood
    if mat == T.WATER then
        for dy = -R, R do
            for dx = -R, R do
                local cx, cy = gx + dx, gy + dy
                if inside(cx, cy) and dx * dx + dy * dy <= R * R and level:getCellType(cx, cy) == T.FIRE then
                    Fire.douse(level, cx, cy)
                end
            end
        end
    end
    -- the shower
    level.visualSandCells = level.visualSandCells or {}
    local col = kind.DANGER
    local N = Barrel.BURST_SPRAY
    for i = 1, N do
        local a = (i / N) * math.pi * 2 + math.random() * 0.2
        local speed = 250 + math.random() * 350
        local p = Cell.new(level.world, gx, gy, T.VISUAL_SAND)
        p.visualX, p.visualY = wx, wy
        p.velocityX = math.cos(a) * speed
        p.velocityY = math.sin(a) * speed - 250
        p.color = { col[1], col[2], col[3] }
        p.willSettle = true
        p.settleType = mat
        table.insert(level.visualSandCells, p)
    end

    -- a soft push for the ball
    if ball and ball.body then
        local bx, by = ball.body:getPosition()
        local dist = math.sqrt((bx - wx) ^ 2 + (by - wy) ^ 2)
        local range = 5 * Cell.SIZE * 2.5
        if dist < range and dist > 0 then
            local force = (1 - dist / range) * 1500
            ball.body:applyLinearImpulse((bx - wx) / dist * force, (by - wy) / dist * force - force * 0.3)
        end
    end

    Sound.playCollisionSound(mat, 600)
    require("src.events").emit(mat == T.SAND and "barrel_burst_sand" or "barrel_burst_water")
    return true
end

-- Explosion radius in grid cells, and in px (the aiming hint, boulders)
Barrel.EXPLOSION_RADIUS = 11
Barrel.BLAST_RADIUS = Barrel.EXPLOSION_RADIUS * 10
-- Push on the ball at the centre of the blast (falls off with distance)
Barrel.BALL_PUSH = 5500

-- Faint dashed ring showing how far the blast reaches (drawn while the
-- player aims, for barrels near the ball)
function Barrel:drawBlastHint(alpha)
    if self.exploded or not self.body or self.kind ~= "explosive" then return end
    local x, y = self.body:getPosition()
    local r = Barrel.BLAST_RADIUS
    love.graphics.setColor(1, 0.4, 0.1, 0.35 * (alpha or 1))
    local segs = 28
    for i = 0, segs - 1, 2 do
        local a0, a1 = i / segs * math.pi * 2, (i + 1) / segs * math.pi * 2
        love.graphics.line(x + math.cos(a0) * r, y + math.sin(a0) * r, x + math.cos(a1) * r, y + math.sin(a1) * r)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- Explode
--   level         – the Level object (for cell manipulation)
--   sandToConvert – Collision.sandToConvert table (particle queue)
--   allBarrels    – level.barrels list (for chain reactions)
--   ball          – the player ball (receives physics impulse)
-- ──────────────────────────────────────────────────────────────────────────────
function Barrel:explode(level, sandToConvert, allBarrels, ball)
    if self.exploded then return false end

    self.exploded         = true
    self.pendingExplosion = false
    local Events = require("src.events")
    if self.kind ~= "explosive" then return self:burst(level, ball) end
    Events.emit("barrel_exploded")
    if self.chainTriggered then Events.emit("barrel_chain") end

    -- Grab world position BEFORE destroying the body
    local wx, wy = self.body:getPosition()

    -- Destroy physics body completely so no invisible obstacle remains.
    -- setSensor + setActive is not enough in Love2D/Box2D – the fixture
    -- can still block queries. Full destroy is the only safe option here.
    if self.fixture then
        self.fixture:destroy()
        self.fixture = nil
    end
    self.body:destroy()
    self.body = nil

    local Cell    = require("cell")
    local gridX   = math.floor(wx / Cell.SIZE)
    local gridY   = math.floor(wy / Cell.SIZE)
    local radius  = Barrel.EXPLOSION_RADIUS

    -- ── Sound & camera shake ───────────────────────────────────────────────
    local Sound = require("src.sound")
    Sound.playExplosion(radius * 1.5)

    -- ── Fire wave ──────────────────────────────────────────────────────────
    Fire.createExplosion(level, gridX, gridY, radius)

    -- ── Rigid bodies: cut into and push boulders / barrels ────────────────
    if level.queueBlast then level:queueBlast(wx, wy, radius * Cell.SIZE) end

    -- Dense fire at the centre
    for dy = -2, 2 do
        for dx = -2, 2 do
            local cx, cy = gridX + dx, gridY + dy
            if math.sqrt(dx * dx + dy * dy) <= 2 and
               cx >= 0 and cx < level.width and
               cy >= 0 and cy < level.height then
                Fire.createFire(level, cx, cy)
            end
        end
    end

    -- ── Destroy cells & create flying particles ────────────────────────────
    for dy = -radius, radius do
        for dx = -radius, radius do
            local cx, cy   = gridX + dx, gridY + dy
            local distance = math.sqrt(dx * dx + dy * dy)

            if distance <= radius and
               cx >= 0 and cx < level.width and
               cy >= 0 and cy < level.height then

                local cellType = level:getCellType(cx, cy)
                -- gold ore breaks into nuggets that stay where they are
                if require("src.gold").breakOre(level, cx, cy) then cellType = CellTypes.TYPES.NUGGET end

                -- Only blast material cells; leave water/fire/smoke/win_hole alone
                if cellType ~= CellTypes.TYPES.EMPTY    and
                   cellType ~= CellTypes.TYPES.WATER    and
                   cellType ~= CellTypes.TYPES.LAVA     and
                   cellType ~= CellTypes.TYPES.NUGGET   and
                   cellType ~= CellTypes.TYPES.FIRE     and
                   cellType ~= CellTypes.TYPES.SMOKE    and
                   cellType ~= CellTypes.TYPES.WIN_HOLE then

                    local dirX, dirY = dx, dy
                    if dx == 0 and dy == 0 then
                        dirX, dirY = 0, -1
                    else
                        local len = math.sqrt(dirX * dirX + dirY * dirY)
                        dirX = dirX / len
                        dirY = dirY / len
                    end

                    local impact = 1 - distance / radius
                    local flyVx  = dirX * 700 * impact + math.random(-100, 100)
                    local flyVy  = dirY * 700 * impact - 300 + math.random(-100, 100)

                    level:setCellType(cx, cy, CellTypes.TYPES.EMPTY)
                    table.insert(sandToConvert, {
                        x            = cx,
                        y            = cy,
                        vx           = flyVx,
                        vy           = flyVy,
                        originalType = cellType,
                        shouldConvert = true,
                    })
                end
            end
        end
    end

    -- ── Push the ball away ─────────────────────────────────────────────────
    if ball and ball.body then
        local bx, by     = ball.body:getPosition()
        local dist       = math.sqrt((bx - wx) ^ 2 + (by - wy) ^ 2)
        local blastRange = radius * Cell.SIZE * 2.0
        if dist < blastRange and dist > 0 then
            local force = (1 - dist / blastRange) * Barrel.BALL_PUSH
            local nx    = (bx - wx) / dist
            local ny    = (by - wy) / dist
            ball.body:applyLinearImpulse(nx * force, ny * force - force * 0.3)
        end
    end

    -- ── Chain reaction: mark nearby barrels ───────────────────────────────
    if allBarrels then
        local blastRange = radius * Cell.SIZE * 1.5
        for _, other in ipairs(allBarrels) do
            if other ~= self and not other.exploded then
                local bx, by = other.body:getPosition()
                local dist   = math.sqrt((bx - wx) ^ 2 + (by - wy) ^ 2)
                if dist <= blastRange then
                    other.pendingExplosion = true
                    other.chainTriggered = true
                end
            end
        end
    end

    return true
end

-- ──────────────────────────────────────────────────────────────────────────────
-- Environment helpers  (identical contract to boulder.lua)
-- ──────────────────────────────────────────────────────────────────────────────

function Barrel:isCollidingWithCell(cellX, cellY, cellSize)
    if not self.body then return false end
    local bx, by     = self.body:getPosition()
    local hw, hh     = PHYS_W / 2, PHYS_H / 2
    local cellLeft   = cellX * cellSize
    local cellRight  = cellLeft + cellSize
    local cellTop    = cellY * cellSize
    local cellBottom = cellTop + cellSize
    return not (bx + hw < cellLeft  or bx - hw > cellRight or
                by + hh < cellTop   or by - hh > cellBottom)
end

function Barrel:getPosition()
    if not self.body then return 0, 0 end
    return self.body:getPosition()
end

function Barrel:enterWater(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.waterCells[key] = true
    self.inWater = true
end

function Barrel:exitWater(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.waterCells[key] = nil
    local sw = false
    for _ in pairs(self.waterCells) do sw = true; break end
    self.inWater = sw
end

function Barrel:enterSand(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.sandCells[key] = true
    self.inSand = true
end

function Barrel:exitSand(cellX, cellY)
    local key = cellX .. "," .. cellY
    self.sandCells[key] = nil
    local ss = false
    for _ in pairs(self.sandCells) do ss = true; break end
    self.inSand = ss
end

return Barrel
