-- src/balls/props/ice.lua - Property "ice" (the ice ball = standard + ice)
-- Slides on surfaces (very low friction), freezes water it touches into ICE
-- and cools lava it touches to stone. Applied to a ball by src/balls/props.lua.

local BaseBall  = require("src.balls.ball_base")
local CellTypes = require("src.cell_types")
local Events    = require("src.events")

local IceBall = {}


-- Radius (in cells) around the ball that gets frozen each update while launched
IceBall.FREEZE_RADIUS = 2

-- Constructor
-- Turn an existing ball (any body) into this kind
function IceBall.apply(self)

    self.fixture:destroy()
    self.fixture = love.physics.newFixture(self.body, self.shape, 1.2)
    self.fixture:setRestitution(0.1)  -- lands dead and skids on (ice slides, it does not bounce)
    self.fixture:setFriction(0.04)    -- Extremely slippery
    self.fixture:setUserData("ball")

    self.body:setLinearDamping(0.0)

    return self
end

-- ── Appearance ────────────────────────────────────────────────────────────────




-- ── Physics overrides ─────────────────────────────────────────────────────────

function IceBall:getPowerMultiplier()
    return 1.1
end

function IceBall:getAngularMultiplier()
    return 35
end

function IceBall:getWaterDragCoefficient()
    return 0.006
end


function IceBall:getSandDragCoefficient()
    return 0.012 -- Slides over sand somewhat better
end

function IceBall:getStoppedThreshold()
    return 4  -- Keeps sliding longer before "stopping"
end

-- ── Update – freeze water ─────────────────────────────────────────────────────

-- The water connected to (x, y) turns to ice (up to MAX_DEEP cells)
IceBall.MAX_DEEP = 3000
function IceBall.freezeAll(level, x, y)
    local W = CellTypes.TYPES.WATER
    local queue, head, n = { { x, y } }, 1, 0
    while head <= #queue and n < IceBall.MAX_DEEP do
        local c = queue[head]; head = head + 1
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local nx, ny = c[1] + d[1], c[2] + d[2]
            if level:getCellType(nx, ny) == W then
                level:setCellType(nx, ny, CellTypes.TYPES.ICE)
                n = n + 1
                queue[#queue + 1] = { nx, ny }
            end
        end
    end
    return n
end

function IceBall:update(dt)
    if self.isLaunched then
        local Game  = require("src.game")
        local level = Game.level

        if level then
            local bx, by = self.body:getPosition()
            local gx = math.floor(bx / CellTypes.SIZE)
            local gy = math.floor(by / CellTypes.SIZE)
            local r  = IceBall.FREEZE_RADIUS

            for dy = -r, r do
                for dx = -r, r do
                    local cx, cy = gx + dx, gy + dy
                    if cx >= 0 and cx < level.width and cy >= 0 and cy < level.height then
                        local t = level:getCellType(cx, cy)
                        if t == CellTypes.TYPES.WATER then
                            level:setCellType(cx, cy, CellTypes.TYPES.ICE)
                            Events.emit("water_frozen")
                            -- below zero the cold runs on: the whole pond
                            -- sets at once, to the bottom (src/frost.lua)
                            if require("src.frost").cold(level) then IceBall.freezeAll(level, cx, cy) end
                        elseif t == CellTypes.TYPES.LAVA then
                            level:setCellType(cx, cy, CellTypes.TYPES.STONE)
                            Events.emit("lava_cooled")
                        end
                    end
                end
            end
        end
    end

    return self._ice_update(self, dt)
end

return IceBall
