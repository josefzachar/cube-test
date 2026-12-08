-- bullet_ball.lua - Bullet ball implementation
-- Fires like a projectile: punches through sand/dirt based on shot power,
-- buries itself when it runs out of penetration energy.

local BaseBall  = require("src.balls.ball_base")
local CellTypes = require("src.cell_types")
local Fire      = require("src.fire")
local Events    = require("src.events")

local BulletBall = {}
BulletBall.__index = BulletBall
setmetatable(BulletBall, BaseBall)

-- Speed cost (px/s) subtracted from ballspeed each time a material cell is removed.
-- Note: tunnel is 3 cells wide so effective drain is 3× this per column.
-- Higher value = harder to penetrate.
BulletBall.HARDNESS = {
    [CellTypes.TYPES.SAND]  = 12,   -- Easy – punches through many sand cells
    [CellTypes.TYPES.DIRT]  = 40,   -- Medium – punches several dirt cells
    [CellTypes.TYPES.ICE]   = 25,   -- Between sand and dirt – ice cracks but slows bullet
    [CellTypes.TYPES.STONE] = 1200, -- Very hard – only a max-power shot can crack it
    [CellTypes.TYPES.GOLD]  = 300,  -- Gold ore: the bullet knocks the nuggets loose
    [CellTypes.TYPES.GLASS] = 15,   -- Glass: brittle, the bullet goes right through
    [CellTypes.TYPES.TURF]  = 40,   -- Fairway: earth with grass
    [CellTypes.TYPES.MUD]   = 30,   -- Mud
    [CellTypes.TYPES.PIPE]  = 400,  -- An old pipe
    [CellTypes.TYPES.SALT]  = 60,   -- Rock salt
    [CellTypes.TYPES.SNOW]  = 5,    -- Snow
}

-- A fallen piece of the level (src/collapse.lua: a body of glass, ice, salt,
-- gold ore) is bored through like its cells: the bullet cuts a tunnel of
-- this radius (px) through the piece's pixels and pays its hardness per cell
BulletBall.BORE_RADIUS = 15

-- Can the bullet bore through this fixture's body? (src/collision.lua)
-- Is the ball boring now (the bullet, or a ball with the steel tip, in
-- flight with energy left)?
function BulletBall.boring(ball)
    return ball ~= nil and type(ball) == "table" and ball.isLaunched and (ball.penetrationEnergy or 0) > 0
        and (ball.ballType == BaseBall.TYPES.BULLET or require("src.balls.props").has(ball, "tip"))
end

function BulletBall.bores(ball, data)
    return BulletBall.boring(ball)
        and type(data) == "table" and data.material and BulletBall.HARDNESS[data.material] ~= nil
        and data.material ~= CellTypes.TYPES.STONE
end

-- Cut the pieces in the way: returns the speed it cost
local function borePieces(self, level, x, y)
    local boulders = level.boulders
    if not boulders or #boulders == 0 then return 0 end
    local drain, kept, changed = 0, {}, false
    for _, b in ipairs(boulders) do
        local hardness = b.body and BulletBall.bores(self, b) and BulletBall.HARDNESS[b.material]
        local pieces, gone = {}, false
        if hardness then
            b.lastRemoved = 0
            -- (what it bores out is gone, like the cells it bores: chips that fade)
            local brittle = b.brittle
            b.brittle = true
            pieces, gone = b:applyBlast(level, x, y, BulletBall.BORE_RADIUS, BulletBall.BORE_RADIUS)
            b.brittle = brittle
            for _, piece in ipairs(pieces) do piece.brittle = brittle end
            local cells = (b.lastRemoved or 0) * (b.pixel / CellTypes.SIZE) ^ 2
            if cells > 0 then
                drain = drain + hardness * cells
                changed = true
                if b.material == CellTypes.TYPES.ICE then Events.emit("ice_shattered") end
            end
        end
        if not gone then kept[#kept + 1] = b end
        for _, piece in ipairs(pieces) do kept[#kept + 1] = piece end
    end
    if changed then level.boulders = kept end
    return drain
end

-- Constructor
function BulletBall.new(world, x, y)
    local self = BaseBall.new(world, x, y, BaseBall.TYPES.BULLET)

    self.fixture:destroy()
    self.fixture = love.physics.newFixture(self.body, self.shape, 3) -- dense
    self.fixture:setRestitution(0.0)  -- No bounce – buries itself
    self.fixture:setFriction(0.8)
    self.fixture:setUserData("ball")

    self.body:setLinearDamping(0.0)

    -- Tracks remaining penetration energy (set when shot)
    self.penetrationEnergy = 0

    return setmetatable(self, BulletBall)
end

-- ── Appearance ────────────────────────────────────────────────────────────────

function BulletBall:getColor()
    return BaseBall.COLORS.BULLET_COLOR
end

function BulletBall:drawSpecialIndicator()
    -- bullet tip pointing right (4 px pixels)
    require("src.pixelart").draw({ ".....", "..x..", "..xx.", "..x..", "....." }, -10, -10, { x = { 0.6, 0.6, 0.65, 1 } }, 4)
end

function BulletBall:drawDebugInfo(x, y, yOffset)
    love.graphics.setColor(BaseBall.COLORS.BULLET_COLOR)
    love.graphics.print(string.format("Bullet Ball (E:%.0f)", self.penetrationEnergy or 0),
                        x + 15, y + yOffset)
end

-- ── Physics overrides ─────────────────────────────────────────────────────────

-- (the speed a shot gives it, against the basic ball: as fast as it flew
-- when it was lighter in Box2D; its energy to bore is ENERGY per power)
BulletBall.ENERGY = 2.2
function BulletBall:getPowerMultiplier()
    return 1.47
end

function BulletBall:getAngularMultiplier()
    return 20    -- Less spin
end

function BulletBall:getWaterDragCoefficient()
    return 0.004 -- Cuts through water
end


function BulletBall:getSandDragCoefficient()
    return 0.0   -- Sand drag handled by the penetration energy system
end

function BulletBall:getStoppedThreshold()
    return 8
end

-- Prevent sand-physics state from being set (bullet ignores sand drag)
function BulletBall:enterSand(cellX, cellY) end
function BulletBall:exitSand(cellX, cellY)  end

-- ── Shoot ─────────────────────────────────────────────────────────────────────

function BulletBall:shoot(direction, power)
    -- Reset pen-energy; base it on the shot power so weak shots penetrate less
    self.penetrationEnergy = power * BulletBall.ENERGY
    BaseBall.shoot(self, direction, power)
end

function BulletBall:reset(x, y)
    self.penetrationEnergy = 0
    BaseBall.reset(self, x, y)
end

-- ── Update ────────────────────────────────────────────────────────────────────

-- Bore: the cells (and fallen pieces) in front of a flying ball with
-- penetration energy go, the energy pays their hardness. The bullet's own
-- update and the steel tip upgrade (src/balls/props/tip.lua) run it.
function BulletBall.bore(self, dt)
    if self.isLaunched and (self.penetrationEnergy or 0) > 0 then
        local Game  = require("src.game")
        local level = Game.level

        if level then
            local vx, vy = self.body:getLinearVelocity()
            local speed  = math.sqrt(vx * vx + vy * vy)

            if speed > 20 then
                local bx, by = self.body:getPosition()
                local nx, ny = vx / speed, vy / speed
                local SIZE   = CellTypes.SIZE

                -- Scan ½-cell behind (handles tunnelling) and 1 cell ahead.
                -- Also sweep 1 cell on each side perpendicular to velocity (3-cell wide tunnel).
                -- De-duplicate by grid coordinates so the same cell is charged once.
                local px_perp = -ny  -- perpendicular direction
                local py_perp =  nx
                local visited = {}
                local totalDrain = 0

                for _, scale in ipairs({ -0.5, 0, 0.7, 1.3 }) do
                    for _, side in ipairs({ -1, 0, 1 }) do
                        local px = bx + nx * SIZE * scale + px_perp * SIZE * side
                        local py = by + ny * SIZE * scale + py_perp * SIZE * side
                        local gx = math.floor(px / SIZE)
                        local gy = math.floor(py / SIZE)
                        local key = gx .. "," .. gy

                        if not visited[key] then
                            visited[key] = true

                            if gx >= 0 and gx < level.width and gy >= 0 and gy < level.height then
                                local ct      = level:getCellType(gx, gy)
                                local hardness = BulletBall.HARDNESS[ct]

                                if hardness then
                                    if ct == CellTypes.TYPES.STONE then Events.emit("stone_drilled") end
                                    if not require("src.gold").breakOre(level, gx, gy) then
                                        level:setCellType(gx, gy, CellTypes.TYPES.EMPTY)
                                        Fire.createSmoke(level, gx, gy)
                                    end
                                    totalDrain = totalDrain + hardness
                                end
                            end
                        end
                    end
                end

                -- fallen pieces in the way (bodies, not cells)
                -- (along the way it came this frame: fast, it moves more than a tunnel's width)
                local back = speed * dt
                local steps = math.max(1, math.ceil(back / SIZE))
                for k = 0, steps - 1 do
                    local d = SIZE * 0.5 - back * k / steps
                    totalDrain = totalDrain + borePieces(self, level, bx + nx * d, by + ny * d)
                end

                if totalDrain > 0 then
                    -- Drain penetration energy
                    self.penetrationEnergy = math.max(0, self.penetrationEnergy - totalDrain)

                    -- Place a small fire plume 2-3 cells ahead of the bullet
                    for _, fireScale in ipairs({ 1.8, 2.5 }) do
                        local fx = math.floor((bx + nx * SIZE * fireScale) / SIZE)
                        local fy = math.floor((by + ny * SIZE * fireScale) / SIZE)
                        if fx >= 0 and fx < level.width and fy >= 0 and fy < level.height then
                            local fct = level:getCellType(fx, fy)
                            -- Only place fire in empty cells or penetrable material
                            if fct == CellTypes.TYPES.EMPTY or (BulletBall.HARDNESS[fct] and fct ~= CellTypes.TYPES.GOLD) then
                                Fire.createFire(level, fx, fy)
                            end
                        end
                    end

                    -- Also reduce actual speed proportionally
                    local newSpeed = math.max(0, speed - totalDrain)
                    if newSpeed > 0 then
                        self.body:setLinearVelocity(vx * newSpeed / speed,
                                                    vy * newSpeed / speed)
                    else
                        self.body:setLinearVelocity(0, 0)
                    end
                end
            end
        end
    end

end

function BulletBall:update(dt)
    BulletBall.bore(self, dt)
    return BaseBall.update(self, dt)
end

return BulletBall
