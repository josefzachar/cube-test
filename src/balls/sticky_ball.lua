-- sticky_ball.lua - Sticky ball implementation

local BaseBall = require("src.balls.ball_base")
local CellTypes = require("src.cell_types")

local StickyBall = {}
StickyBall.__index = StickyBall
setmetatable(StickyBall, BaseBall) -- Inherit from BaseBall

-- Constructor
function StickyBall.new(world, x, y)
    local self = BaseBall.new(world, x, y, BaseBall.TYPES.STICKY)
    
    -- Override physics properties for sticky ball - similar to standard ball in the air
    self.fixture:destroy() -- Remove default fixture
    self.fixture = love.physics.newFixture(self.body, self.shape, 1)
    self.fixture:setRestitution(0.0) -- No bounce when it hits something
    self.fixture:setFriction(10.0) -- Extremely high friction to stick to surfaces
    self.fixture:setUserData("ball")
    
    -- No linear damping while in the air - behaves like standard ball
    self.body:setLinearDamping(0.0)
    
    -- Flag to track if we've made contact with any cells
    self.hasContactedCell = false
    
    -- Add sticky ball specific properties
    self.stuck = false -- Track if the ball is stuck
    
    return setmetatable(self, StickyBall)
end

-- Override methods to provide sticky ball behavior
function StickyBall:getColor()
    return BaseBall.COLORS.STICKY_COLOR
end

function StickyBall:drawSpecialIndicator()
    -- sticky dots (4 px pixels)
    require("src.pixelart").draw({ ".....", ".x.x.", ".....", ".x.x.", "....." }, -10, -10, { x = { 0.1, 0.5, 0.1, 1 } }, 4)
    
    -- (sand / snow it picked up: src/balls/deposit.lua, drawn by src/balls/looks.lua)
end

function StickyBall:drawDebugInfo(x, y, yOffset)
    love.graphics.setColor(BaseBall.COLORS.STICKY_COLOR)
    love.graphics.print("Sticky Ball", x + 15, y + yOffset)
end

function StickyBall:update(dt)
    -- Handle sticky ball special case
    -- Skip the stuck-freeze when the win animation is running — BaseBall.update owns movement then
    if self.stuck and not self.hasWon then
        -- If the sticky ball is stuck, force it to stop completely
        self.body:setLinearVelocity(0, 0)
        self.body:setAngularVelocity(0)
        return true -- Ball is stationary
    end
    
    -- Call parent update method
    local stopped = BaseBall.update(self, dt)
    
    -- Check if the ball should become stuck
    -- Only stick if the ball doesn't have attached sand cells
    local vx, vy = self.body:getLinearVelocity()
    local speed = math.sqrt(vx*vx + vy*vy)
    
    -- (only touching something: slow at the top of a lob, or spawned in the
    -- air, it used to stick to nothing and hang there)
    if speed < 20 and not self.stuck and require("src.balls.deposit").count(self) == 0 and self:touchesSolid() then
        self.stuck = true
    end
    
    return stopped
end

-- Is it touching anything solid (not water)?
function StickyBall:touchesSolid()
    for _, c in ipairs(self.body:getContacts()) do
        if c:isTouching() and c:isEnabled() then
            local a, b = c:getFixtures()
            local other = a:getBody() == self.body and b or a
            local d = other:getUserData()
            if not other:isSensor() and d ~= "water" and d ~= "win_hole" then return true end
        end
    end
    return false
end

function StickyBall:isMoving()
    -- For sticky ball, if it's stuck, it's not considered moving
    if self.stuck then
        return false
    end
    return self.isLaunched
end

function StickyBall:getPowerMultiplier()
    return 1.6 -- (the speed it always had: its old light fixture doubled its 0.8)
end

function StickyBall:getAngularMultiplier()
    return 30 -- Less rotation
end

function StickyBall:shoot(direction, power)
    -- Reset stuck state when shot
    self.stuck = false
    
    -- Call parent method
    BaseBall.shoot(self, direction, power)
end

function StickyBall:reset(x, y)
    -- Reset stuck state
    self.stuck = false
    
    self.deposit = nil
    -- Call parent method
    BaseBall.reset(self, x, y)
end

return StickyBall
