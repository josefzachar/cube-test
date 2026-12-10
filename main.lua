-- Square Golf Game
-- A simple golf game where the ball is a square and the level is made of cells

-- Load core modules
local Game = require("src.game")
local Menu = require("src.menu")
local Draw = require("src.draw")
local Editor = require("src.editor")
local TouchInput = require("src.touch_input")
local InputUtils = require("src.input_utils")
local MobileUI = require("src.mobile_ui")
local PinchZoom = require("src.pinch_zoom")
local Perf = require("src.perf")
require("src.unlocks") -- (materials unlocked between runs: listens to the game's events)

-- Started by tools/love_bg.sh (tests, perf, level sheets - nobody watching):
-- an error is printed and LÖVE quits, no blue error screen left open
if os.getenv("LOVE_BG") == "1" then
    function love.errorhandler(msg)
        print("Error: " .. tostring(msg))
        print(debug.traceback("", 2))
        io.stdout:flush()
        return nil -- (quit at once)
    end
end
-- LOVE_BG_TIMEOUT=n: this instance quits itself after n seconds (a probe's
-- guard - never kill LÖVE by name: that closes the player's own game too)
local bgDeadline = tonumber(os.getenv("LOVE_BG_TIMEOUT") or "")

-- love's loop with every part of the frame timed: spikes are found, logged
-- and shown with F3 (src/perf.lua)
love.run = Perf.run

-- FPS counter for performance monitoring
local fpsCounter = {
    value = 0,
    timer = 0,
    frames = 0
}

function love.load(args)
    require("src.sound").isMuted() -- (the sound is off unless turned on: applies the saved setting)
    -- Performance benchmark mode: `love . --bench`
    local playLevelPath, runSeed, materials
    Perf.context = function() return require("src.perf_context")(Game) end
    for i, a in ipairs(args or {}) do
        if a == "--bench" then
            require("src.benchmark").run(args)
            return
        elseif a == "--perf" then
            -- Performance scenarios and game tests (src/perf_suite.lua)
            Menu.init()
            Game.init(Game.MODES.SANDBOX)
            require("src.perf_suite").run(args)
            return
        elseif a == "--test" then
            require("tests.run").run()
            return
        elseif a == "--levelgen" or a == "--lab" then
            -- Level generator tool (levelgen/)
            require("levelgen").run(args)
            return
        elseif a == "--materials" then
            materials = true
        elseif a == "--play-level" then
            playLevelPath = args[i + 1]
        elseif a == "--run" then
            -- Run prototype (levelgen/run.lua): a series of generated holes
            runSeed = tonumber(args[i + 1]) or os.time()
        end
    end

    -- On phones, cap the frame rate to the display refresh: rendering extra frames
    -- only heats the device up, and thermal throttling then lowers FPS
    local os = love.system.getOS()
    if os == "Android" or os == "iOS" then
        love.window.setVSync(1)
        require("src.debug").vsyncEnabled = true
    end

    -- Initialize the menu
    Menu.init()
    Menu.active = true
    Game.currentMode = Game.MODES.MENU
    
    -- Initialize the game in sandbox mode (default)
    Game.init(Game.MODES.SANDBOX)
    
    -- Initialize touch input
    Game.touchInput = TouchInput.new()
    
    -- Initialize mobile UI
    MobileUI.init()
    Game.mobileUI = MobileUI
    
    -- Initialize pinch zoom
    PinchZoom.init()

    -- Start straight in a level file (used by the level generator tool)
    if playLevelPath then
        require("levelgen.play").start(playLevelPath)
    end
    if runSeed then
        local Run = require("levelgen.run")
        Run.start(runSeed, Run.optsFromArgs(args))
    end
    if materials then require("levelgen.run").startLab() end
end

function love.update(dt)
    if bgDeadline and love.timer.getTime() > bgDeadline then love.event.quit(); return end
    -- Update FPS counter
    fpsCounter.frames = fpsCounter.frames + 1
    fpsCounter.timer = fpsCounter.timer + dt
    if fpsCounter.timer >= 1 then
        fpsCounter.value = fpsCounter.frames
        fpsCounter.frames = 0
        fpsCounter.timer = fpsCounter.timer - 1
    end
    
    -- Update the game
    Game.update(dt)
    
    -- Update touch input
    if Game.touchInput then
        Game.touchInput:update(Game.ball, Game.level, dt)
    end
    
    -- Update mobile UI
    if Game.mobileUI then
        Game.mobileUI.update(Game, dt)
    end
end

function love.keypressed(key)
    if key == "f3" then Perf.showGraph = not Perf.showGraph; return end
    -- Handle key presses
    Game.handleKeyPressed(key)
end

function love.keyreleased(key)
    -- Handle key releases
    if Editor.active then
        Editor.handleKeyReleased(key)
    end
end

function love.textinput(text)
    -- If editor is active, handle editor text input
    if Editor.active then
        Editor.handleTextInput(text)
    end
end

function love.draw()
    -- Draw the game
    Draw.draw(Game)
    if not Editor.active then
        require("src.menu_button").draw() -- (back to the menu: phones have no Esc)
        require("src.sound").drawButton()
        require("src.stats_toggle").drawButton()
    end
    
    -- Draw FPS counter in debug mode
    if Game.debug then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print("FPS: " .. fpsCounter.value, 10, love.graphics.getHeight() - 20)
    end
end

-- On touch screens LÖVE also emits emulated mouse events for every touch.
-- Touches are handled by the love.touch* callbacks, so ignore those duplicates
-- (otherwise a touch also starts mouse aiming and a release shoots twice).
-- The editor still relies on the emulated mouse events.
function love.mousepressed(x, y, button, istouch)
    if istouch and not Editor.active then return end
    if not Editor.active and require("src.sound").pressed(x, y) then return end
    if not Editor.active and require("src.stats_toggle").pressed(x, y) then return end
    if not Editor.active and require("src.menu_button").pressed(x, y) then return end
    Game.handleMousePressed(x, y, button)
end

function love.mousereleased(x, y, button, istouch)
    if istouch and not Editor.active then return end
    Game.handleMouseReleased(x, y, button)
end

function love.wheelmoved(x, y)
    -- Handle mouse wheel movement
    Game.handleMouseWheel(x, y)
end

function love.resize(width, height)
    -- Handle window resize
    -- This is important to refresh UI and cursor position after resizing
    if Editor.active then
        -- Recreate UI elements to adjust to new window size
        local EditorUI = require("src.editor.ui")
        EditorUI.createUI()
    end
end

-- Touch event callbacks for touch devices
local menuButtonTouch -- (the touch that pressed the MENU button: its move and release do nothing)
function love.touchpressed(id, x, y, dx, dy, pressure)
    -- three fingers: the frame profiler's graph (src/perf.lua; F3 on a keyboard)
    if #love.touch.getTouches() == 3 then Perf.showGraph = not Perf.showGraph; return end
    if require("src.sound").pressed(x, y) then return end
    if not Editor.active and require("src.stats_toggle").pressed(x, y) then
        menuButtonTouch = id -- (its release mustn't shoot or aim)
        return
    end
    if not Editor.active and require("src.menu_button").pressed(x, y) then
        menuButtonTouch = id -- (its release mustn't shoot or aim)
        return
    end
    -- Handle pinch zoom (always process this first to track all touches)
    PinchZoom.touchPressed(id, x, y)
    
    -- If menu is active, handle menu touch presses
    if Game.currentMode == Game.MODES.MENU then
        local result = Menu.handleMousePressed(x, y, 1) -- Treat as left mouse button
        if result and type(result) == "table" then
            if result.action == "play" then
                Game.currentMode = Game.MODES.PLAY
                Game.init(Game.MODES.PLAY, result.level)
            elseif result.action == "editor" then
                Game.currentMode = Game.MODES.EDITOR
                Game.init(Game.MODES.SANDBOX)
                Editor.active = true
            elseif result.action == "run" then
                require("levelgen.run").start(result.seed or os.time(), { mode = "story" })
            elseif result.action == "devrun" then
                require("levelgen.run").start(os.time(), { mode = "dev" })
            elseif result.action == "biome" then -- (Biomes: a dev run in that biome only)
                require("levelgen.run").start(os.time(), { mode = "dev", biome = result.biome, hole = 2 })
            elseif result.action == "materials" then
                require("levelgen.run").startLab()
            elseif result.action == "sandbox" then
                Game.currentMode = Game.MODES.SANDBOX
                Game.init(Game.MODES.SANDBOX)
            end
        end
        return
    end
    
    -- If editor is active, handle editor touch presses
    if Editor.active then
        Editor.handleMousePressed(x, y, 1) -- Treat as left mouse button
        return
    end
    
    -- Check if we're in the win screen
    if Game.gameWon and Game.winMessageTimer > 0 then
        -- Get screen dimensions
        local screenWidth, screenHeight = love.graphics.getDimensions()
        
        -- Button dimensions
        local windowWidth = 600
        local windowHeight = 400
        local windowX = (screenWidth - windowWidth) / 2
        local windowY = (screenHeight - windowHeight) / 2
        local buttonWidth = 200
        local buttonHeight = 50
        local buttonX = windowX + (windowWidth - buttonWidth) / 2
        local buttonY = windowY + windowHeight - buttonHeight - 40
        
        -- Check if touch is on the continue button
        if x >= buttonX and x <= buttonX + buttonWidth and
           y >= buttonY and y <= buttonY + buttonHeight then
            if Game.testPlayMode then
                -- Return to editor
                local Editor = require("src.editor")
                Editor.returnFromTestPlay()
                Game.testPlayMode = false
                return
            else
                -- Increase difficulty if not at max
                if currentDifficulty < 5 then
                    currentDifficulty = currentDifficulty + 1
                    print("Difficulty increased to:", currentDifficulty)
                end
                
                -- Reload the level with the next level number
                if Game.currentMode == Game.MODES.PLAY then
                    Game.init(Game.currentMode, Menu.currentLevel)
                else
                    Game.init(Game.currentMode)
                end
                return
            end
        end
        
        return -- Don't process other touches when win screen is active
    end
    
    -- Check if mobile UI handled the touch
    if Game.mobileUI and Game.mobileUI.handleTouchPressed(id, x, y, Game) then
        return -- Mobile UI handled the press, don't process further
    end
    
    -- Get UI module
    local UI = require("src.ui")
    
    -- Check if UI handled the touch
    if UI.handlePress(x, y) then
        return -- UI handled the press, don't process further
    end
    
    -- A ball that can do something in the air (double jump) gets the tap
    if Game.ball and Game.ball.isLaunched and not Game.ball.voided then
        local wx, wy = require("src.game_input").screenToGameCoords(x, y)
        if require("src.balls.props").airClick(Game.ball, wx, wy) then return end
    end

    -- Otherwise, let the touch input system handle it
    if Game.touchInput and Game.touchInput:handleTouchPressed(id, x, y, Game.ball, Game.level) then
        Game.attempts = Game.attempts + 1
    end
end

function love.touchmoved(id, x, y, dx, dy, pressure)
    if id == menuButtonTouch then return end
    -- Handle pinch zoom (always process this first)
    if PinchZoom.touchMoved(id, x, y) then
        return -- Pinch zoom handled the move, don't process further
    end
    
    if Game.touchInput then
        Game.touchInput:handleTouchMoved(id, x, y)
    end
end

function love.touchreleased(id, x, y, dx, dy, pressure)
    if id == menuButtonTouch then
        menuButtonTouch = nil
        PinchZoom.touchReleased(id)
        return
    end
    -- Handle pinch zoom (always process this first)
    PinchZoom.touchReleased(id)
    
    -- Check if mobile UI handled the touch release
    if Game.mobileUI and Game.mobileUI.handleTouchReleased(id, x, y, Game) then
        return -- Mobile UI handled the release, don't process further
    end
    
    -- Let the touch input system handle it
    if Game.touchInput and Game.touchInput:handleTouchReleased(id, x, y, Game.ball) then
        Game.attempts = Game.attempts + 1
    end
end

-- Global function to create a diamond-shaped win hole (used by debug.lua)
_G.createDiamondWinHole = function(level)
    local WinHoleGenerator = require("src.win_hole_generator")
    WinHoleGenerator.createDiamondWinHole(level, nil, nil, 20, 20)
end

-- Function to convert screen coordinates to game coordinates
function screenToGameCoords(screenX, screenY)
    -- Use our InputUtils module
    return InputUtils.screenToGameCoords(screenX, screenY)
end
