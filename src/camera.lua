-- camera.lua - Camera system for following the ball

local Camera = {
    -- Camera position
    x = 0,
    y = 0,
    
    -- Target position (ball position)
    targetX = 0,
    targetY = 0,
    
    -- Smoothing factor (lower = smoother/slower)
    smoothing = 0.1,
    
    -- Deadzone (camera won't move if ball moves less than this distance)
    deadzone = 5,
    
    -- Last known ball position for deadzone calculation
    lastBallX = 0,
    lastBallY = 0,
    
    -- Flag to track if camera has been initialized
    initialized = false,
    
    -- Flag to enable/disable automatic scaling
    enableScaling = true,

    -- Aim-look offset: smoothly shifts the camera in the aim direction while aiming
    aimOffsetX = 0,
    aimOffsetY = 0,
    aimTargetX = 0,   -- set by input each frame while aiming
    aimTargetY = 0,
    aimSmoothing = 0.08  -- separate (slightly slower) smoothing for the aim shift
}

-- Tall rooms (the great hall, caverns): the camera eases out so the
-- room's height fits the screen - down to MIN_SCALE on the screen - and
-- back in a normal room. A zoom of the player's own (pinch, keys) wins
-- until the next shot. autoFactor multiplies ZOOM_LEVEL.
Camera.autoFactor = 1
Camera.MIN_SCALE = 0.45
Camera.AUTO_RATE = 1.5       -- per s: how fast it eases
Camera.FIT = 0.85            -- of the screen's height the room may fill
Camera.manual = false

-- How tall the open space round (x, y) px is (cells: the air above and
-- below the ball, a few columns either side), nil without a level
local OPEN = nil
function Camera.roomHeight(level, x, y)
    local CS = require("src.cell_types").SIZE
    local T = require("src.cell_types").TYPES
    OPEN = OPEN or { [T.EMPTY] = true, [T.WATER] = true, [T.SPRAY_WATER] = true, [T.SMOKE] = true,
                     [T.FIRE] = true, [T.GAS] = true, [T.VISUAL_SAND] = true, [T.VISUAL_DIRT] = true, [T.LAVA] = true }
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local best = 0
    for _, dx in ipairs({ -12, -6, 0, 6, 12 }) do
        local cx = gx + dx
        if cx >= 0 and cx < level.width then
            local top, bottom = gy, gy
            while top > 0 and OPEN[level:getCellType(cx, top - 1)] and gy - top < 200 do top = top - 1 end
            while bottom < level.height - 1 and OPEN[level:getCellType(cx, bottom + 1)] and bottom - gy < 200 do bottom = bottom + 1 end
            if OPEN[level:getCellType(cx, gy)] then best = math.max(best, bottom - top + 1) end
        end
    end
    return best * CS
end

-- The factor the room asks for (1: it fits)
function Camera.autoTarget(level, x, y, screenH)
    if not level then return 1 end
    local h = Camera.roomHeight(level, x, y)
    local base = ZOOM_LEVEL or 1
    if h <= 0 or h * base <= screenH * Camera.FIT then return 1 end
    local f = screenH * Camera.FIT / (h * base)
    return math.min(1, math.max(Camera.MIN_SCALE / base, f))
end

-- A zoom of the player's own: it takes what is on the screen now and wins
-- until the next shot (src/game_state.lua calls this before it zooms)
function Camera.onManualZoom()
    if Camera.autoFactor ~= 1 then ZOOM_LEVEL = (ZOOM_LEVEL or 1) * Camera.autoFactor end
    Camera.autoFactor = 1
    Camera.manual = true
end

-- Every frame (src/draw.lua): ease towards what the room asks for
function Camera.updateZoom(level, ball, dt)
    if not (level and ball and ball.body) then return end
    local launched = ball.isLaunched
    if launched and not Camera.wasLaunched then Camera.manual = false end -- (a shot: auto again)
    Camera.wasLaunched = launched
    local target = 1
    if not Camera.manual then
        local x, y = ball.body:getPosition()
        target = Camera.autoTarget(level, x, y, love.graphics.getHeight())
    end
    local k = math.min(1, Camera.AUTO_RATE * (dt or 0))
    Camera.autoFactor = Camera.autoFactor + (target - Camera.autoFactor) * k
    if math.abs(Camera.autoFactor - target) < 0.002 then Camera.autoFactor = target end
end

-- Initialize the camera with the ball's position
function Camera.init(ballX, ballY)
    Camera.x = ballX
    Camera.y = ballY
    Camera.targetX = ballX
    Camera.targetY = ballY
    Camera.lastBallX = ballX
    Camera.lastBallY = ballY
    Camera.initialized = true
end

-- Update the camera position based on the ball's position
function Camera.update(ballX, ballY, dt)
    -- Initialize camera if not already initialized
    if not Camera.initialized then
        Camera.init(ballX, ballY)
        return
    end
    
    -- Calculate distance ball has moved since last frame
    local dx = math.abs(ballX - Camera.lastBallX)
    local dy = math.abs(ballY - Camera.lastBallY)
    
    -- Only update target if ball has moved beyond deadzone
    if dx > Camera.deadzone or dy > Camera.deadzone then
        Camera.targetX = ballX
        Camera.targetY = ballY
        
        -- Update last known position
        Camera.lastBallX = ballX
        Camera.lastBallY = ballY
    end
    
    -- Smoothly move camera toward target position (a long frame - the level
    -- handed over on Play - moves it as a short one: never past the target)
    dt = math.min(dt, 1 / 30)
    local k = math.min(1, Camera.smoothing * (dt * 60)) -- Normalize by framerate
    Camera.x = Camera.x + (Camera.targetX - Camera.x) * k
    Camera.y = Camera.y + (Camera.targetY - Camera.y) * k

    -- Smoothly move aim offset toward its target
    Camera.aimOffsetX = Camera.aimOffsetX + (Camera.aimTargetX - Camera.aimOffsetX) * Camera.aimSmoothing * (dt * 60)
    Camera.aimOffsetY = Camera.aimOffsetY + (Camera.aimTargetY - Camera.aimOffsetY) * Camera.aimSmoothing * (dt * 60)
end

-- Apply camera transformation
function Camera.apply(Game)
    -- Get screen dimensions
    local width, height = love.graphics.getDimensions()
    
    -- Get level dimensions
    local Cell = require("cell")
    local levelWidth = Game.level.width * Cell.SIZE
    local levelHeight = Game.level.height * Cell.SIZE
    
    -- Apply zoom level to scale (only for game content, not UI)
    local scale = ZOOM_LEVEL * (Camera.autoFactor or 1) -- (the player's zoom, eased out in a tall room)
    
    -- We're completely disabling automatic scaling
    Camera.enableScaling = false
    
    -- Store the scale for other modules to use (but UI won't use it for scaling)
    GAME_SCALE = scale
    
    -- Apply scaling transformation
    love.graphics.push()
    love.graphics.scale(scale, scale)
    
    -- Adjust width and height for scaled coordinates
    local scaledWidth = width / scale
    local scaledHeight = height / scale
    
    -- Center the game in the window
    local offsetX = (scaledWidth - levelWidth) / 2
    local offsetY = (scaledHeight - levelHeight) / 2
    
    -- Store the offsets for other modules to use
    GAME_OFFSET_X = offsetX
    GAME_OFFSET_Y = offsetY
    
    -- Calculate camera offset to center the ball (plus aim look-ahead)
    local cameraOffsetX = levelWidth / 2 - Camera.x - Camera.aimOffsetX
    local cameraOffsetY = levelHeight / 2 - Camera.y - Camera.aimOffsetY
    
    -- Apply camera transformation with offsets
    love.graphics.translate(offsetX + cameraOffsetX, offsetY + cameraOffsetY)
    
    -- Apply camera shake offset if active
    local Sound = require("src.sound")
    if Sound.cameraShake and Sound.cameraShake.active then
        love.graphics.translate(Sound.cameraShake.offsetX, Sound.cameraShake.offsetY)
    end
end

-- Reset the camera
function Camera.reset()
    Camera.initialized = false
    Camera.autoFactor, Camera.manual = 1, false
end

return Camera
