-- sound.lua - Sound management for Square Golf

local CellTypes = require("src.cell_types")

local Sound = {}

-- Table to store sound effects
Sound.sounds = {}

-- Flag to check if sounds are loaded
Sound.loaded = false

-- Volume settings
Sound.volume = 0.7 -- Default volume (0.0 to 1.0)

-- Camera shake effect
Sound.cameraShake = {
    active = false,
    duration = 0,
    intensity = 0,
    timer = 0,
    offsetX = 0,
    offsetY = 0
}

-- Function to load all sound effects
function Sound.load()
    -- Only load sounds once
    if Sound.loaded then
        return
    end
    
    -- Create a sounds directory if it doesn't exist
    if not love.filesystem.getInfo("sounds") then
        love.filesystem.createDirectory("sounds")
        print("Created sounds directory. Please add sound files.")
    end
    
    -- Try to load sound files (supports both WAV and MP3)
    local soundFiles = {
        grass = {"sounds/grass_hit.mp3"},
        dirt = {"sounds/dirt_hit.mp3"},
        sand = {"sounds/sand_hit.mp3"},
        water = {"sounds/water_hit.mp3"},
        stone = {"sounds/stone_hit.mp3"},
        explosion = {"sounds/explosion.mp3"},
        win = {"sounds/win.mp3"},
        nice = {"sounds/nice.mp3"}
    }
    
    -- Load each sound file if it exists
    for name, paths in pairs(soundFiles) do
        local loaded = false
        
        -- Try each file format (MP3 first, then WAV)
        for _, path in ipairs(paths) do
            if love.filesystem.getInfo(path) then
                Sound.sounds[name] = love.audio.newSource(path, "static")
                Sound.sounds[name]:setVolume(Sound.volume)
                print("Loaded sound: " .. name .. " from " .. path)
                loaded = true
                break -- Stop after finding the first valid file
            end
        end
        
        -- If no file was found, create a placeholder
        if not loaded then
            print("Warning: Sound file not found for: " .. name)
            -- Create a placeholder sound (1 second of silence)
            local silenceData = love.sound.newSoundData(44100, 44100, 16, 1)
            Sound.sounds[name] = love.audio.newSource(silenceData)
            Sound.sounds[name]:setVolume(0) -- Mute the placeholder
        end
    end
    
    Sound.sounds.coin = love.audio.newSource(Sound.makeCoin())
    Sound.loaded = true
    print("Sound system initialized")
end

-- A coin's soft "cink": two short, mellow bell tones (a fourth apart, an
-- octave lower than a classic arcade coin, pure sines with a soft attack);
-- made here, no sound file
function Sound.makeCoin()
    local rate = 44100
    local len = math.floor(rate * 0.28)
    local data = love.sound.newSoundData(len, rate, 16, 1)
    local split = math.floor(rate * 0.06)
    for i = 0, len - 1 do
        local second = i >= split
        local t0 = second and (i - split) / rate or i / rate
        local f = second and 1174.7 or 880.0 -- A5, then D6
        local env = math.exp(-t0 * (second and 16 or 45)) * math.min(1, t0 / 0.006)
        local v = math.sin(2 * math.pi * f * t0) + 0.15 * math.sin(2 * math.pi * f * 2 * t0)
        data:setSample(i, 0.22 * env * v)
    end
    return data
end

-- Function to play a sound with optional parameters
function Sound.play(name, volume, pitch)
    if Sound.isMuted() then return end
    -- Check if sounds are loaded
    if not Sound.loaded then
        Sound.load()
    end
    
    -- Check if the sound exists
    if not Sound.sounds[name] then
        print("Warning: Sound not found: " .. name)
        return
    end
    
    -- Clone the source to allow overlapping sounds
    local source = Sound.sounds[name]:clone()
    
    -- Apply volume if provided
    if volume then
        source:setVolume(volume * Sound.volume)
    end
    
    -- Apply pitch if provided
    if pitch then
        source:setPitch(pitch)
    end
    
    -- Play the sound
    source:play()
    
    return source
end

-- Function to play a sound based on the cell type
function Sound.playCollisionSound(cellType, speed)
    -- Calculate volume based on impact speed with improved scaling
    -- Minimum speed threshold to play any sound
    local minSpeedThreshold = 20
    
    -- No sound for very low speeds
    if speed < minSpeedThreshold then
        return
    end
    
    -- Adjust speed to be relative to the threshold
    local adjustedSpeed = speed - minSpeedThreshold
    
    -- Use a non-linear (quadratic) curve for more dynamic volume scaling
    -- This makes soft impacts quieter and hard impacts louder
    local volumeScale = (adjustedSpeed / 380) ^ 1.5
    
    -- Clamp volume between 0.1 (very quiet) and 1.0 (full volume)
    local volume = math.max(0.1, math.min(1.0, volumeScale))
    
    -- Adjust pitch slightly based on speed - faster impacts have higher pitch
    local pitchVariation = math.random() * 0.2 - 0.1 -- Random variation of ±0.1
    local speedPitchFactor = math.min(0.2, speed / 1000) -- Up to 0.2 higher pitch for fast impacts
    local pitch = 1.0 + pitchVariation + speedPitchFactor
    
    -- Play different sounds based on cell type
    if cellType == CellTypes.TYPES.SAND then
        Sound.play("sand", volume, pitch)
    elseif cellType == CellTypes.TYPES.DIRT then
        Sound.play("dirt", volume, pitch)
    elseif cellType == CellTypes.TYPES.STONE then
        Sound.play("stone", volume, pitch)
    elseif cellType == CellTypes.TYPES.WATER then
        Sound.play("water", volume, pitch)
    else
        -- Default to grass sound for empty cells or other types
        Sound.play("grass", volume, pitch)
    end
end

-- Function to set the master volume
function Sound.setVolume(volume)
    Sound.volume = math.max(0, math.min(1, volume))
    
    -- Update volume for all loaded sounds
    for _, source in pairs(Sound.sounds) do
        source:setVolume(Sound.volume)
    end
end

-- Function to trigger camera shake
function Sound.startCameraShake(duration, intensity)
    Sound.cameraShake.active = true
    Sound.cameraShake.duration = duration or 0.5 -- Default 0.5 seconds
    Sound.cameraShake.intensity = intensity or 10 -- Default intensity of 10 pixels
    Sound.cameraShake.timer = Sound.cameraShake.duration
    Sound.cameraShake.offsetX = 0
    Sound.cameraShake.offsetY = 0
end

-- Function to update camera shake
function Sound.updateCameraShake(dt)
    if not Sound.cameraShake.active then
        return 0, 0 -- No shake, return zero offset
    end
    
    -- Update timer
    Sound.cameraShake.timer = Sound.cameraShake.timer - dt
    
    -- Check if shake is complete
    if Sound.cameraShake.timer <= 0 then
        Sound.cameraShake.active = false
        Sound.cameraShake.offsetX = 0
        Sound.cameraShake.offsetY = 0
        return 0, 0
    end
    
    -- Calculate intensity based on remaining time (fade out)
    local currentIntensity = Sound.cameraShake.intensity * (Sound.cameraShake.timer / Sound.cameraShake.duration)
    
    -- Generate random offset
    Sound.cameraShake.offsetX = (math.random() * 2 - 1) * currentIntensity
    Sound.cameraShake.offsetY = (math.random() * 2 - 1) * currentIntensity
    
    return Sound.cameraShake.offsetX, Sound.cameraShake.offsetY
end

-- Function to play explosion sound with camera shake
function Sound.playExplosion(intensity)
    -- Play explosion sound at full volume with slight pitch variation
    local pitchVariation = 0.9 + math.random() * 0.2 -- Random pitch between 0.9 and 1.1
    Sound.play("explosion", 1.0, pitchVariation)
    
    -- Start camera shake with intensity based on explosion size
    Sound.startCameraShake(0.5, intensity or 15)
end

-- Function to play win sound
function Sound.playWin()
    -- Add a small camera shake for feedback
    Sound.startCameraShake(0.3, 5)

    -- (no win sound any more)
end

-- Timer for the nice sound
Sound.niceTimer = 0
Sound.niceScheduled = false

-- Function to schedule the nice sound to play after a delay
function Sound.scheduleNiceSound(delay)
    Sound.niceTimer = delay
    Sound.niceScheduled = true
    print("Nice sound scheduled to play in " .. delay .. " seconds")
end

-- Function to play nice sound
function Sound.playNice()
    -- (was a voice clip; now a lower coin chime - a chest opened)
    Sound.play("coin", 0.5, 0.8)
end

-- Function to update timers
function Sound.update(dt)
    -- Update nice sound timer if scheduled
    if Sound.niceScheduled then
        Sound.niceTimer = Sound.niceTimer - dt
        if Sound.niceTimer <= 0 then
            Sound.playNice()
            Sound.niceScheduled = false
        end
    end
end

---------------------------------------------------------------------------
-- Sound on / off: off by default (testing in quiet); the speaker button in
-- the top right corner, under MENU, turns it on (saved with the progress)
---------------------------------------------------------------------------

local muted -- (nil: not read from the save yet)
function Sound.isMuted()
    if muted == nil then
        local ok, on = pcall(function() return require("src.progress").setting("sound", false) end)
        muted = not (ok and on)
        if love.audio then love.audio.setVolume(muted and 0 or 1) end
    end
    return muted
end

function Sound.setMuted(m)
    muted = m
    if love.audio then love.audio.setVolume(m and 0 or 1) end
    pcall(function() require("src.progress").setSetting("sound", not m) end)
end

-- The button (screen pixels): top right, under the MENU button of a run
function Sound.buttonRect()
    local w, h = love.graphics.getDimensions()
    local s = math.min(1, h / 640, w / 1000)
    local x, y, sw = 0, 0, w
    if love.window and love.window.getSafeArea then x, y, sw = love.window.getSafeArea() end
    local size = 40 * s
    return { x = x + sw - 10 * s - size, y = y + 56 * s, w = size, h = size }
end

-- A press at (x, y): on the button it toggles the sound. Returns true if so.
function Sound.pressed(x, y)
    local r = Sound.buttonRect()
    if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
        Sound.setMuted(not Sound.isMuted())
        return true
    end
    return false
end

function Sound.drawButton()
    local r = Sound.buttonRect()
    local s = r.w / 40
    local g = love.graphics
    g.push("all")
    g.origin()
    g.setColor(0.06, 0.06, 0.09, 0.7)
    require("src.hud_tile").box(r.x, r.y, r.w, r.h, math.max(2, math.floor(require("src.hud_tile").NOTCH * s)))
    local on = not Sound.isMuted()
    g.setColor(1, 1, 1, on and 0.9 or 0.45)
    -- a speaker: a box and a cone
    local cx, cy = r.x + 15 * s, r.y + r.h / 2
    g.rectangle("fill", cx - 7 * s, cy - 4 * s, 5 * s, 8 * s)
    g.polygon("fill", cx - 2 * s, cy - 4 * s, cx + 5 * s, cy - 10 * s, cx + 5 * s, cy + 10 * s, cx - 2 * s, cy + 4 * s)
    g.setLineWidth(2 * s)
    if on then -- waves
        g.arc("line", "open", cx + 6 * s, cy, 6 * s, -0.8, 0.8)
        g.arc("line", "open", cx + 6 * s, cy, 11 * s, -0.8, 0.8)
    else -- a cross
        g.setColor(1, 0.4, 0.35, 0.9)
        g.line(cx + 9 * s, cy - 5 * s, cx + 17 * s, cy + 5 * s)
        g.line(cx + 17 * s, cy - 5 * s, cx + 9 * s, cy + 5 * s)
    end
    g.pop()
end

return Sound
