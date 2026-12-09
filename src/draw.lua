-- draw.lua - Drawing and rendering functions

local Debug = require("src.debug")
local Sound = require("src.sound")
local Editor = require("src.editor")
local Menu = require("src.menu")
local UI = require("src.ui")
local Camera = require("src.camera")
local Cell = require("cell")
local Renderer = require("src.renderer")
local Chest = require("src.chest")
local Perf = require("src.perf")

local Draw = {}

-- Draw the game
function Draw.draw(Game)
    -- Track rendering time
    local renderStart = love.timer.getTime()
    
    -- If menu is active, use the level background color for clearing
    if Game.currentMode == Game.MODES.MENU then
        love.graphics.clear(Game.LEVEL_BACKGROUND_COLOR[1], Game.LEVEL_BACKGROUND_COLOR[2], 
                           Game.LEVEL_BACKGROUND_COLOR[3], Game.LEVEL_BACKGROUND_COLOR[4])
    else
        -- Draw gradient background
        love.graphics.clear(0, 0, 0, 1) -- Clear with black first
    end
    
    -- If menu is active, draw menu (Menu.draw handles its own transformations)
    if Game.currentMode == Game.MODES.MENU then
        -- Get screen dimensions
        local width, height = love.graphics.getDimensions()
        
        -- Store the scale for other modules to use
        GAME_SCALE = ZOOM_LEVEL
        
        -- Store the offsets for other modules to use
        GAME_OFFSET_X = 0
        GAME_OFFSET_Y = 0
        
        -- Draw menu (handles its own transformations for background and UI)
        Menu.draw()
        return
    end
    
    -- Update camera position if we have a ball
    if Game.ball then
        local ballX, ballY = Game.ball:getPosition()
        -- (the first level, come from the menu: until the first shot the
        -- camera looks a little over the ball - the cave over it, not the
        -- rock under it - and while the ball falls in it never climbs above
        -- where the menu looked: no rise and fall)
        local intro = Game.introView
        if intro then
            if Game.ball.isLaunched then
                Game.introView = nil
            else
                ballY = math.max(ballY - intro.lift, intro.y)
                if not Game.dropTee then intro.y = -math.huge end
            end
        end
        Camera.update(ballX, ballY, love.timer.getDelta())
        Camera.updateZoom(Game.level, Game.ball, love.timer.getDelta()) -- (tall rooms: ease out)
    end
    
    -- Apply camera transformation (includes scaling, centering, and camera position)
    Camera.apply(Game)
    require("src.popup_clamp").begin() -- (popups held on the screen stack afresh)
    
    -- Get screen dimensions
    local screenWidth, screenHeight = love.graphics.getDimensions()
    
    -- Get level dimensions
    local levelWidth = Game.level.width * Cell.SIZE
    local levelHeight = Game.level.height * Cell.SIZE
    
    -- The cave wall behind the level (src/backdrop.lua)
    local t = Perf.now()
    require("src.backdrop").draw(Game.level)
    Perf.add("draw.backdrop", t)
    
    
    -- If editor is active, draw editor
    if Editor.active then
        Editor.draw()
        -- Pop the transformation stack before returning
        love.graphics.pop()
        return
    end
    
    -- Give the renderer a reference to the ball (needed for win-hole animation)
    Renderer.setBall(Game.ball)
    -- Draw the level (only if editor is not active)
    Game.level:draw(Game.debug) -- Pass debug flag to level:draw
    Menu.drawDim(Game.level) -- (just after Play: the menu's darker rock lifting)
    t = Perf.now()
    require("src.ambient").draw()
    
    -- Draw input (aim line, power indicator) BEFORE the ball so ball appears on top
    Game.input:draw(Game.ball, Game.attempts)
    if Game.touchInput then
        Game.touchInput:draw(Game.ball)
    end
    
    -- Draw the ball on top of everything
    local VoidFall = require("src.void_fall")
    if Game.ball.voided then
        VoidFall.draw(Game.ball, Game.debug) -- (fell out of the level)
    else
        Game.ball:draw(Game.debug) -- Pass debug flag to ball:draw
        VoidFall.drawOver(Game.ball)
        require("src.hint").draw(Game) -- (the first hole of a run: how to shoot)
        require("src.darkness").draw(Game)
        if Game.ball.drawStatus then Game.ball:drawStatus() end
    end
    require("src.gold").drawPopups()
    Perf.add("draw.ballDarkness", t)

    -- While the ball is at rest (the player is about to shoot), show how far
    -- the blast of nearby armed barrels reaches
    if not Game.ball:isMoving() and Game.level.barrels then
        local bx, by = Game.ball.body:getPosition()
        for _, barrel in ipairs(Game.level.barrels) do
            if barrel.armed and barrel.body then
                local x, y = barrel.body:getPosition()
                local d = math.sqrt((x - bx) ^ 2 + (y - by) ^ 2)
                if d < 600 then barrel:drawBlastHint(1 - d / 600) end
            end
        end
    end
    
    -- Draw world-space debug overlays: cluster highlights, cell coords (needs world-space)
    Debug.drawWorldOverlays(Game.level, Game.debug)
    
    -- Reset camera transformation before drawing UI
    love.graphics.pop()
    t = Perf.now()
    
    -- Debug info sidebar (drawn in screen space, after camera transform reset)
    Debug.drawDebugInfo(Game.level, Game.ball, Game.attempts, Game.debug)
    
    -- Draw FPS counter in absolute screen coordinates (sticky to top left corner)
    love.graphics.push()
    love.graphics.origin() -- Reset all transformations to ensure absolute positioning
    love.graphics.setColor(Game.WHITE)
    local sx, sy = 0, 0 -- (inside a phone's safe area)
    if love.window and love.window.getSafeArea then sx, sy = love.window.getSafeArea() end
    love.graphics.print("FPS: " .. love.timer.getFPS(), sx, sy)
    love.graphics.pop()
    
    -- The zoom level: top left under the FPS (and a run's status line); the
    -- top centre is the money's (levelgen/run_ui.lua)
    if not Editor.active then
        love.graphics.push()
        love.graphics.origin()
        if not Game.zoomSmallFont then
            Game.zoomSmallFont = love.graphics.newFont("fonts/pixel_font.ttf", 14)
        end
        local currentFont = love.graphics.getFont()
        love.graphics.setFont(Game.zoomSmallFont)
        local w, h = love.graphics.getDimensions()
        local s = math.min(1, h / 640, w / 1000) -- (the run UI's scale)
        local zy = Game.run and (sy + 34 + 28 * s) or (sy + 34)
        love.graphics.setColor(1, 1, 1, 0.75)
        love.graphics.print(string.format("ZOOM %.1fx", ZOOM_LEVEL), sx + 6 * s, zy)
        love.graphics.setFont(currentFont)
        love.graphics.pop()
    end
    -- (Game.zoomFont: the chest's banner below)
    if not Game.zoomFont then
        Game.zoomFont = love.graphics.newFont("fonts/pixel_font.ttf", 24)
    end
    
    -- Display test play indicator when in editor test play mode
    if Game.currentMode == Game.MODES.EDITOR and Game.testPlayMode then
        love.graphics.push()
        love.graphics.origin()
        love.graphics.setColor(Game.WHITE)
        love.graphics.print("TEST PLAY", 10, 50)
        love.graphics.pop()
    end
    
    
    -- Draw UI (UI is drawn at screen coordinates, not scaled)
    if not Editor.active then
        -- Draw UI based on game mode
        UI.draw()
        
        -- Draw mobile UI if available
        if Game.mobileUI then
            Game.mobileUI.draw(Game)
        end

        -- "New ball" banner after opening a chest
        Chest.drawPopup(Game.zoomFont)

        -- Discovery banners
        if not Game.toastFont then Game.toastFont = love.graphics.newFont("fonts/pixel_font.ttf", 16) end
        require("src.discoveries").draw(Game.toastFont)
        require("src.mutations").drawHUD(Game.toastFont)
    end
    
    -- Black underlay: visible during fade AND while modal is shown
    local fadeAlpha = Game.winFadeAlpha or 0
    if Game.winFadeTimer then
        local FADE_DURATION = 0.65
        local a = math.min(Game.winFadeTimer / FADE_DURATION, 1.0)
        fadeAlpha = a * a
    end
    if fadeAlpha > 0 then
        love.graphics.setColor(0, 0, 0, fadeAlpha)
        local sw, sh = love.graphics.getDimensions()
        love.graphics.rectangle("fill", 0, 0, sw, sh)
    end

    -- Draw win message if the game is won
    if Game.gameWon and Game.winMessageTimer > 0 and not Game.run then -- (a run shows its own screen)
        Draw.drawWinScreen(Game)
    end
    
    Perf.add("draw.ui", t)
    -- Store rendering time
    if Game.level and Game.level.perfStats then
        Game.level.perfStats.renderingTime = love.timer.getTime() - renderStart
    end
end

-- Draw the win screen
function Draw.drawWinScreen(Game)
    -- Load the win screen font if not already loaded
    if not Game.winFont then
        Game.winFont = love.graphics.newFont("fonts/pixel_font.ttf", 32)
    end
    if not Game.winFontSmall then
        Game.winFontSmall = love.graphics.newFont("fonts/pixel_font.ttf", 24)
    end
    
    -- Get screen dimensions
    local screenWidth, screenHeight = love.graphics.getDimensions()
    
    -- Draw a retro-styled background panel
    -- (full-screen black is already drawn by the win-fade underlay)
    
    -- Draw a centered terminal-like window
    local windowWidth = 600
    local windowHeight = 400
    local windowX = (screenWidth - windowWidth) / 2
    local windowY = (screenHeight - windowHeight) / 2
    
    -- Window background
    love.graphics.setColor(0.05, 0.05, 0.15, 0.95)
    love.graphics.rectangle("fill", windowX, windowY, windowWidth, windowHeight, 0, 0) -- No rounded corners
    
    -- Window border
    love.graphics.setColor(0, 0.8, 0.8, 1) -- Cyan border
    love.graphics.setLineWidth(3)
    love.graphics.rectangle("line", windowX, windowY, windowWidth, windowHeight, 0, 0)
    love.graphics.setLineWidth(1)
    
    -- Window header
    love.graphics.setColor(0.2, 0.2, 0.4, 1)
    love.graphics.rectangle("fill", windowX, windowY, windowWidth, 40, 0, 0)
    
    -- Header text
    love.graphics.setFont(Game.winFont)
    love.graphics.setColor(0, 1, 1, 1) -- Cyan text
    local headerText = "MISSION COMPLETE"
    local headerWidth = Game.winFont:getWidth(headerText)
    love.graphics.print(headerText, windowX + (windowWidth - headerWidth) / 2, windowY + 5)
    
    -- Content
    love.graphics.setFont(Game.winFontSmall)
    
    -- Display current difficulty
    local difficultyName = "EASY"
    if currentDifficulty == 2 then
        difficultyName = "MEDIUM"
    elseif currentDifficulty == 3 then
        difficultyName = "HARD"
    elseif currentDifficulty == 4 then
        difficultyName = "EXPERT"
    elseif currentDifficulty == 5 then
        difficultyName = "INSANE"
    end
    
    -- Stats section
    local textY = windowY + 70
    local textX = windowX + 50
    local lineHeight = 35
    
    love.graphics.setColor(1, 0.5, 0, 1) -- Orange for headers
    love.graphics.print("MISSION STATS:", textX, textY)
    textY = textY + lineHeight
    
    love.graphics.setColor(0, 1, 1, 1) -- Cyan for text
    local score = Game.score
    love.graphics.print("SHOTS FIRED: " .. Game.attempts .. (score and score.holeInOne and "   HOLE IN ONE!" or ""), textX, textY)
    textY = textY + lineHeight
    if score and score.coins then
        love.graphics.setColor(1, 0.85, 0.2, 1)
        love.graphics.print("COINS +" .. score.coins, textX, textY)
        love.graphics.setColor(0, 1, 1, 1)
        textY = textY + lineHeight
    end
    
    love.graphics.print("DIFFICULTY: " .. difficultyName, textX, textY)
    textY = textY + lineHeight * 1.5
    
    -- Next difficulty message
    if currentDifficulty < 5 then
        local nextDifficultyName = "MEDIUM"
        if currentDifficulty == 2 then
            nextDifficultyName = "HARD"
        elseif currentDifficulty == 3 then
            nextDifficultyName = "EXPERT"
        elseif currentDifficulty == 4 then
            nextDifficultyName = "INSANE"
        end
        
        love.graphics.setColor(1, 0.5, 0, 1) -- Orange for headers
        love.graphics.print("NEXT MISSION:", textX, textY)
        textY = textY + lineHeight
        
        love.graphics.setColor(0, 1, 1, 1) -- Cyan for text
        love.graphics.print("DIFFICULTY: " .. nextDifficultyName, textX, textY)
    else
        love.graphics.setColor(1, 0.5, 0, 1) -- Orange for headers
        love.graphics.print("MAXIMUM DIFFICULTY REACHED", textX, textY)
    end
    
    -- Draw buttons
    local buttonWidth = 200
    local buttonHeight = 50
    local buttonX = windowX + (windowWidth - buttonWidth) / 2
    local buttonY = windowY + windowHeight - buttonHeight - 40
    
    -- If in test play mode, show "Return to Editor" button
    if Game.testPlayMode then
        -- Draw "RETURN TO EDITOR" button
        love.graphics.setColor(0.2, 0.2, 0.4, 1) -- Button background
        love.graphics.rectangle("fill", buttonX, buttonY, buttonWidth, buttonHeight, 0, 0)
        
        -- Button border
        love.graphics.setColor(0, 0.8, 0.8, 1) -- Cyan border
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", buttonX, buttonY, buttonWidth, buttonHeight, 0, 0)
        love.graphics.setLineWidth(1)
        
        -- Button highlight
        love.graphics.setColor(0, 1, 1, 0.3) -- Cyan highlight
        love.graphics.rectangle("fill", buttonX, buttonY, buttonWidth, 2)
        love.graphics.rectangle("fill", buttonX, buttonY, 2, buttonHeight)
        
        -- Button text
        love.graphics.setColor(0, 1, 1, 1) -- Cyan text
        local buttonText = "TO EDITOR"
        local buttonTextWidth = Game.winFontSmall:getWidth(buttonText)
        love.graphics.print(buttonText, buttonX + (buttonWidth - buttonTextWidth) / 2, buttonY + (buttonHeight - Game.winFontSmall:getHeight()) / 2)
    else
        -- Draw "CONTINUE" button
        love.graphics.setColor(0.2, 0.2, 0.4, 1) -- Button background
        love.graphics.rectangle("fill", buttonX, buttonY, buttonWidth, buttonHeight, 0, 0)
        
        -- Button border
        love.graphics.setColor(0, 0.8, 0.8, 1) -- Cyan border
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", buttonX, buttonY, buttonWidth, buttonHeight, 0, 0)
        love.graphics.setLineWidth(1)
        
        -- Button highlight
        love.graphics.setColor(0, 1, 1, 0.3) -- Cyan highlight
        love.graphics.rectangle("fill", buttonX, buttonY, buttonWidth, 2)
        love.graphics.rectangle("fill", buttonX, buttonY, 2, buttonHeight)
        
        -- Button text
        love.graphics.setColor(0, 1, 1, 1) -- Cyan text
        local buttonText = "CONTINUE [R]"
        local buttonTextWidth = Game.winFontSmall:getWidth(buttonText)
        love.graphics.print(buttonText, buttonX + (buttonWidth - buttonTextWidth) / 2, buttonY + (buttonHeight - Game.winFontSmall:getHeight()) / 2)
    end
end

return Draw
