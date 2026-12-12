-- src/game_init.lua - Handles game initialization logic

local Balls = require("src.balls")
local Cell = require("cell")
local Level = require("level")
local Input = require("input")
local Collision = require("src.collision")
local Sound = require("src.sound")
local Editor = require("src.editor")
local Menu = require("src.menu")
local WinHoleGenerator = require("src.win_hole_generator")
local Camera = require("src.camera")
local UI = require("src.ui")
local WinHole = require("src.win_hole")
local GameState      = require("src.game_state")       -- Add require for GameState
local LevelGenerator = require("src.level_generator")  -- Used for varying level dimensions
local Chest          = require("src.chest")
local Progress       = require("src.progress")

local GameInit = {}

-- Initialize the game
function GameInit.init(Game, mode, levelNumber)
    require("src.discoveries").clear() -- (a new level: no banners left over)
    -- Lab / run levels (session) and mutations come from the level data;
    -- everything else starts without them
    Game.session = nil
    Game.run = nil
    require("src.mutations").set({})
    -- Initialize sound system
    Sound.load()

    -- Reset camera
    Camera.reset()

    -- The previous level's world goes: LÖVE keeps whatever was given to
    -- setUserData (balls, boulders, barrels... and through them the whole old
    -- level) until the world is destroyed - every new hole kept the old one
    -- (the materials lab: +70 MB each time, the garbage collector walking it all)
    if Game.world and not Game.testPlayMode and not Game.world:isDestroyed() then
        Game.world:destroy()
    end

    -- Set up the physics world with gravity
    Game.world = love.physics.newWorld(0, 9.81 * 64, true)

    -- Set up collision callbacks
    Game.world:setCallbacks(
        function(a, b, coll) Collision.beginContact(a, b, coll, Game.level, Game.ball) end,
        function(a, b, coll) Collision.endContact(a, b, coll, Game.level) end,
        Collision.preSolve,
        Collision.postSolve
    )

    -- If we're in test play mode, we should already have a level set by the editor
    -- So we don't need to create a new one or modify the existing one
    if Game.testPlayMode then
        print("Test play mode - using editor level with dimensions: " .. Game.level.width .. "x" .. Game.level.height)

        -- Create the square ball at the starting position
        local Editor = require("src.editor") -- Re-require locally if needed
        Game.ball = Balls.createBall(Game.world, Editor.startX * Cell.SIZE, Editor.startY * Cell.SIZE, Game.currentBallType)

        -- Set the ball as the user data for the ball body
        Game.ball.body:setUserData(Game.ball)

        -- In test play mode, all balls are available
        UI.availableBalls = {
            [Balls.TYPES.STANDARD] = true,
            [Balls.TYPES.HEAVY] = true,
            [Balls.TYPES.EXPLODING] = true,
            [Balls.TYPES.STICKY] = true,
            [Balls.TYPES.SPRAYING] = true,
            [Balls.TYPES.BULLET] = true,
            [Balls.TYPES.ICE_BALL] = true,
            [Balls.TYPES.WATER_BALL] = true
        }

        -- Initialize camera with ball position
        local ballX, ballY = Game.ball:getPosition()
        Camera.init(ballX, ballY)
        -- (from the menu's Play: start where the menu looked, come down to the ball)
        local handOff = require("src.menu").handOff
        Game.introView = nil
        if handOff then
            Camera.x, Camera.y = handOff.x, handOff.y
            require("src.menu").handOff = nil
            -- (no easing out for a tall room as the ball comes in: the zoom
            -- stays the menu's until the first shot)
            Camera.autoFactor, Camera.manual = 1, true
            -- (the view while the ball comes in and rests before the first
            -- shot: src/draw.lua)
            local _, sh = love.graphics.getDimensions()
            Game.introView = { y = handOff.y, lift = sh * require("src.menu").REST_LIFT / (ZOOM_LEVEL or 1) }
        end

        -- Create input handler
        Game.input = Input.new()

        -- Reset game state
        Game.gameWon = false
        Game.winFadeTimer = nil
        Game.winFadeAlpha = 0
        Game.winMessageTimer = 0
        Game.attempts = 0
        Game.lie, Game.tee, Game.lies = nil, nil, nil
        Game.coinsCollected = 0

        -- Initialize editor
        Editor.init(Game.level, Game.world)

        -- Initialize UI
        if not UI.initialized then
            -- Set up UI callbacks
            UI.onBallTypeChange = function(ballTypeIndex)
                local ballTypes = {
                    Balls.TYPES.STANDARD,
                    Balls.TYPES.HEAVY,
                    Balls.TYPES.EXPLODING,
                    Balls.TYPES.STICKY,
                    Balls.TYPES.SPRAYING,
                    Balls.TYPES.BULLET,
                    Balls.TYPES.ICE_BALL,
                    Balls.TYPES.WATER_BALL,
                    Balls.TYPES.GROWING_BALL
                }

                Game.currentBallType = ballTypes[ballTypeIndex]
                local newBall = Balls.changeBallType(Game.ball, Game.world, Game.currentBallType)
                Game.ball.body:destroy() -- Destroy old ball's body
                Game.ball = newBall
                Game.ball.body:setUserData(Game.ball) -- Set the ball as the user data for the ball body

                local ballTypeNames = {"Standard", "Heavy", "Exploding", "Sticky", "Spraying", "Bullet", "Ice", "Water", "Growing"}
                print("Switched to " .. ballTypeNames[ballTypeIndex] .. " Ball")
            end

            UI.onAddWinHole = function()
                local x, y = Game.ball.body:getPosition()
                local gridX, gridY = Game.level:getGridCoordinates(x, y)
                WinHole.createWinHoleArea(Game.level, gridX, gridY, 3, 3)
                print("Added a win hole at ball position")
            end

            UI.init()
            UI.initialized = true
        end
        
        -- Ensure per-type cell sets are populated for the renderer (the editor level
        -- may not have had initializeGrass called since the last cell change)
        Game.level:initCellsByType()

        -- We no longer need to set the level as the user data for the world
        -- The sticky ball has been modified to not rely on this

        return
    end

    if mode == GameState.MODES.PLAY then -- Use GameState.MODES for comparison
        -- Load the specified level
        local levelData = Menu.loadLevel(levelNumber)
        -- Lab / run level: balls come only from the level and its chests
        -- (nothing saved), mutations from the level data
        if levelData and levelData.session then
            Game.session = { owned = {} }
            for name, on in pairs(levelData.availableBalls or {}) do
                if on then Game.session.owned[name] = true end
            end
            Game.session.owned.standard = true
        end
        require("src.mutations").set(levelData and levelData.mutations or {})
        if levelData then
            -- Always use the dimensions from the level file, no fallbacks
            local levelWidth = tonumber(levelData.width)
            local levelHeight = tonumber(levelData.height)

            if not levelWidth or not levelHeight then
                print("ERROR: Invalid level dimensions in level file: width=" .. tostring(levelData.width) .. ", height=" .. tostring(levelData.height))
                -- Use reasonable defaults if dimensions are invalid
                levelWidth = 160
                levelHeight = 100
            end

            print("Using level file dimensions: " .. levelWidth .. "x" .. levelHeight)
            Game.level = Level.new(Game.world, levelWidth, levelHeight)
            require("src.beam").reset()

            -- Set level properties
            local cellCount = 0
            local height = tonumber(levelData.height) or 100
            local width = tonumber(levelData.width) or 160

            for y = 0, height - 1 do
                for x = 0, width - 1 do
                    local cellType = 0

                    -- Check if cells is an array or an object
                    if type(levelData.cells) == "table" then
                        if type(levelData.cells[0]) == "table" then
                            -- Array of arrays format
                            if levelData.cells[y] and levelData.cells[y][x] then
                                cellType = levelData.cells[y][x]
                            end
                        else
                            -- Object format with y-coordinates as keys
                            if levelData.cells[tostring(y)] and levelData.cells[tostring(y)][tostring(x)] then
                                cellType = levelData.cells[tostring(y)][tostring(x)]
                            end
                        end
                    end

                    if cellType > 0 then -- Only count non-empty cells
                        cellCount = cellCount + 1
                        -- print("Loading cell at", x, y, "with type", cellType) -- Removed for brevity
                    end

                    Game.level:setCellType(x, y, cellType)
                end
            end
            print("Loaded", cellCount, "non-empty cells from level file")

            -- Initialize grass on top of dirt cells
            Game.level:initializeGrass()

            -- Build per-type sparse cell sets for the renderer (avoids full-grid scan each frame)
            Game.level:initCellsByType()
            
            -- Activate clusters with falling materials
            Game.level:activateFallingMaterialClusters()

            -- Load boulders if they exist in the level data
            if levelData.boulders and type(levelData.boulders) == "table" then
                Game.level.boulders = {}
                for i, boulderData in ipairs(levelData.boulders) do
                    if boulderData.x and boulderData.y then
                        local Boulder = require("src.boulder")
                        local boulder = Boulder.new(Game.world, boulderData.x, boulderData.y, boulderData.size or 60, boulderData.density)
                        table.insert(Game.level.boulders, boulder)
                        print("Loaded boulder at", boulderData.x, boulderData.y)
                    end
                end
                print("Loaded", #Game.level.boulders, "boulders from level file")
            end

            -- logs floating on the water (the bog: src/boulder.lua Boulder.log)
            for _, lg in ipairs(levelData.logs or {}) do
                Game.level.boulders = Game.level.boulders or {}
                local T = require("src.cell_types").TYPES
                table.insert(Game.level.boulders, require("src.boulder").log(Game.level, lg.x, lg.y, lg.w, lg.kind == "ice" and T.ICE or nil))
            end

            -- Load barrels if they exist in the level data
            if levelData.barrels and type(levelData.barrels) == "table" then
                Game.level.barrels = {}
                for i, barrelData in ipairs(levelData.barrels) do
                    if barrelData.x and barrelData.y then
                        local Barrel = require("src.barrel")
                        local barrel = Barrel.new(Game.world, barrelData.x, barrelData.y, barrelData.kind)
                        table.insert(Game.level.barrels, barrel)
                        print("Loaded barrel at", barrelData.x, barrelData.y)
                    end
                end
                print("Loaded", #Game.level.barrels, "barrels from level file")
            end

            -- Coins to pick up
            Game.level.coins = require("src.coins").load(levelData.coins)
            Game.level.theme = levelData.theme -- (the cave wall's colour, src/backdrop.lua)
            Game.level.frost = levelData.frost -- (still water freezes over, src/frost.lua)
            Game.level.temperature = levelData.temperature -- (below zero: water freezes, src/frost.lua)
            Game.level.dark = levelData.surprise == "dark" -- (src/darkness.lua)
            Game.level.depth = levelData.depth -- (how deep the run is: what shows behind, src/backdrop.lua)
            Game.level.scene = levelData.scene
            Game.level.lush = levelData.lush -- (src/foliage.lua)
            -- the sunken course: golf carts and old flags (src/golfcourse.lua)
            Game.level.flags = levelData.flags
            Game.level.sprinklers = require("src.golfcourse").loadSprinklers(levelData.sprinklers)
            Game.level.pipes = require("src.golfcourse").loadPipes(levelData.pipes)
            Game.level.vents = require("src.gas").loadVents(levelData.vents) -- (the bog)
            Game.level.tides = require("src.tide").load(levelData.tides) -- (rising with every shot)
            Game.level.sinks = require("src.sinkhole").load(levelData.sinks) -- (the desert's sinkholes)
            Game.level.icicles = require("src.icefall").load(levelData.icicles) -- (the ice caves' icicles)
            Game.level.crusts = levelData.crusts -- (the fire caves' lava crusts: src/icecrack.lua)
            Game.level.drippers = levelData.drippers -- (cracks dripping on one spot: src/drips.lua)
            Game.level.glassBridges = require("src.glassbridge").load(levelData.glassBridges) -- (the glassworks' bridges)
            require("src.mushrooms").load(Game.level, levelData.mushrooms) -- (the plain caves' mushrooms)
            require("src.carts").load(Game.level, levelData.mineCarts) -- (the salt mine's carts)
            Game.level.avalanches = levelData.avalanches -- (the ice caves' snow slopes: src/avalanche.lua)
            require("src.creatures").load(Game.level, levelData) -- (bats, spark beetles)
            Game.level.carts = {}
            for _, c in ipairs(levelData.carts or {}) do
                if c.x and c.y then
                    table.insert(Game.level.carts, require("src.golfcourse").Cart.new(Game.world, c.x, c.y))
                end
            end

            -- Load chests
            if type(levelData.chests) == "table" then
                for _, c in ipairs(levelData.chests) do
                    if c.x and c.y then
                        table.insert(Game.level.chests, Chest.new(c.x, c.y, c.ball, c.content))
                    end
                end
            end

        -- Create the ball at the specified starting position
        -- (levelData.dropIn: the ball falls in from high over the tee - the
        -- first level of a run; only as high as the air over it goes)
        local dropY = levelData.startY
        if levelData.dropIn then
            local air = 0
            while air < levelData.dropIn + 3 and Game.level:getCellType(levelData.startX, levelData.startY - air - 1) == 0 do air = air + 1 end
            dropY = levelData.startY - math.max(0, math.min(levelData.dropIn, air - 3))
        end
        Game.ball = Balls.createBall(Game.world, levelData.startX * Cell.SIZE, dropY * Cell.SIZE, Balls.TYPES.STANDARD)
        Game.dropTee = dropY < levelData.startY and { x = levelData.startX * Cell.SIZE, y = levelData.startY * Cell.SIZE } or nil

        -- Create the win hole using the exact position from the level data
        local WinHoleGenerator = require("src.win_hole_generator") -- Re-require locally
        WinHoleGenerator.createDiamondWinHole(Game.level, levelData.winHoleX, levelData.winHoleY, levelData.startX, levelData.startY)
        -- (a level with more than one portal: the others' physics too - only
        -- where its cells are, else it would make a new one)
        for _, h in ipairs(levelData.portals or {}) do
            if (h.x ~= levelData.winHoleX or h.y ~= levelData.winHoleY)
               and Game.level:getCellType(h.x, h.y) == require("src.cell_types").TYPES.WIN_HOLE then
                WinHoleGenerator.createDiamondWinHole(Game.level, h.x, h.y, levelData.startX, levelData.startY)
            end
        end

        -- Only allow balls specified in the level
        if levelData.availableBalls then
            -- Convert string keys to numeric enum values
            UI.availableBalls = {
                [Balls.TYPES.STANDARD] = levelData.availableBalls.standard or true,
                [Balls.TYPES.HEAVY] = levelData.availableBalls.heavy or false,
                [Balls.TYPES.EXPLODING] = levelData.availableBalls.exploding or false,
                [Balls.TYPES.STICKY] = levelData.availableBalls.sticky or false,
                [Balls.TYPES.SPRAYING] = levelData.availableBalls.spraying or false,
                [Balls.TYPES.BULLET] = levelData.availableBalls.bullet or false,
                [Balls.TYPES.ICE_BALL] = levelData.availableBalls.ice or false,
                [Balls.TYPES.WATER_BALL] = levelData.availableBalls.water or false,
                [Balls.TYPES.GROWING_BALL] = levelData.availableBalls.growing or false
            }
        else
            -- Default values if not specified
            UI.availableBalls = {
                [Balls.TYPES.STANDARD] = true,
                [Balls.TYPES.HEAVY] = false,
                [Balls.TYPES.EXPLODING] = false,
                [Balls.TYPES.STICKY] = false,
                [Balls.TYPES.SPRAYING] = false,
                [Balls.TYPES.BULLET] = false,
                [Balls.TYPES.ICE_BALL] = false,
                [Balls.TYPES.WATER_BALL] = false,
                [Balls.TYPES.GROWING_BALL] = false
            }
        end
        
        -- A run's hole: the balls are the run's slots (src/loadout.lua); the
        -- run draws its own slot bar, so the ball buttons are hidden
        if Game.session and levelData.slots then
            local Loadout = require("src.loadout")
            Game.session.slots = {}
            for i, str in ipairs(levelData.slots) do Game.session.slots[i] = Loadout.parse(str) end
            Game.session.slot = 1
            for t in pairs(UI.availableBalls) do UI.availableBalls[t] = false end
            Loadout.selectSlot(Game, 1, true)
        end

        -- Debug logging for UI.availableBalls
        print("UI.availableBalls set to:", UI.availableBalls)
        for ballType, isAvailable in pairs(UI.availableBalls) do
            print("Ball type", ballType, "is available:", isAvailable)
        end
        else
            -- Fallback: procedural level if level file not found
            local procW, procH = LevelGenerator.getProceduralDimensions(currentDifficulty)
            Game.level = Level.new(Game.world, procW, procH)
            require("src.beam").reset()
            local margin = math.max(8, math.min(22, math.floor(math.min(procW, procH) * 0.15)))
            local cornerCandidates = {
                {x = margin,         y = margin},
                {x = procW - margin, y = margin},
                {x = margin,         y = procH - margin},
                {x = procW - margin, y = procH - margin},
            }
            local sc = cornerCandidates[math.random(1, #cornerCandidates)]
            Game.level:createProceduralLevel(currentDifficulty, sc.x, sc.y)
            WinHoleGenerator.createDiamondWinHole(Game.level, nil, nil, sc.x, sc.y)
            local sgx = Game.level._procStartX or sc.x
            local sgy = Game.level._procStartY or sc.y
            Game.ball = Balls.createBall(Game.world, sgx * Cell.SIZE, sgy * Cell.SIZE, Balls.TYPES.STANDARD)
            UI.availableBalls = {
                [Balls.TYPES.STANDARD] = true,
                [Balls.TYPES.HEAVY] = false,
                [Balls.TYPES.EXPLODING] = false,
                [Balls.TYPES.STICKY] = false,
                [Balls.TYPES.SPRAYING] = false,
                [Balls.TYPES.BULLET] = false,
                [Balls.TYPES.ICE_BALL] = false,
                [Balls.TYPES.WATER_BALL] = false
            }
        end
    else
        -- Check if we're in test play mode (already handled above, but keep structure)
        if Game.testPlayMode then
             -- This block is technically unreachable due to the check at the start,
             -- but kept for structural consistency with the original code.
             print("Test play mode - using editor level with dimensions: " .. Game.level.width .. "x" .. Game.level.height)
        else
            -- Always use the editor's level dimensions if available
            local Editor = require("src.editor") -- Re-require locally

            -- Always use procedural dimensions so level size varies every game
            local procW, procH = LevelGenerator.getProceduralDimensions(currentDifficulty)
            print("Using procedural level size " .. procW .. "x" .. procH)
            Game.level = Level.new(Game.world, procW, procH)
            require("src.beam").reset()

            -- Pick a random ball start from the 4 corner regions.
            -- Margin is adaptive so narrow levels still have well-separated corners.
            local margin = math.max(8, math.min(22, math.floor(math.min(procW, procH) * 0.15)))
            local cornerCandidates = {
                {x = margin,         y = margin},
                {x = procW - margin, y = margin},
                {x = margin,         y = procH - margin},
                {x = procW - margin, y = procH - margin},
            }
            local startCandidate = cornerCandidates[math.random(1, #cornerCandidates)]
            local startGridX = startCandidate.x
            local startGridY = startCandidate.y

            -- Create a procedural level with the current difficulty and the chosen start
            print("Creating level with difficulty:", currentDifficulty, "start:", startGridX, startGridY)
            Game.level:createProceduralLevel(currentDifficulty, startGridX, startGridY)

            -- Place the win hole, passing the start so the generator can avoid it
            WinHoleGenerator.createDiamondWinHole(Game.level, nil, nil, startGridX, startGridY)
        end

        -- Create the square ball at the chosen start position
        local _startGX = (Game.level._procStartX or 20)
        local _startGY = (Game.level._procStartY or 20)
        Game.ball = Balls.createBall(Game.world, _startGX * Cell.SIZE, _startGY * Cell.SIZE, Game.currentBallType)

        -- In sandbox mode, all balls are available
        UI.availableBalls = {
            [Balls.TYPES.STANDARD] = true,
            [Balls.TYPES.HEAVY] = true,
            [Balls.TYPES.EXPLODING] = true,
            [Balls.TYPES.STICKY] = true,
            [Balls.TYPES.SPRAYING] = true,
            [Balls.TYPES.BULLET] = true,
            [Balls.TYPES.ICE_BALL] = true,
            [Balls.TYPES.WATER_BALL] = true
        }
    end

    -- Chests give the player a ball when opened
    if Game.level then
        Game.level.onChestOpened = Chest.grant
    end

    -- Balls unlocked from chests in earlier levels are available in every level
    if mode == GameState.MODES.PLAY and UI.availableBalls and not Game.session then
        local ballTypes = {
            heavy = Balls.TYPES.HEAVY, exploding = Balls.TYPES.EXPLODING, sticky = Balls.TYPES.STICKY,
            spraying = Balls.TYPES.SPRAYING, bullet = Balls.TYPES.BULLET, ice = Balls.TYPES.ICE_BALL,
            water = Balls.TYPES.WATER_BALL, growing = Balls.TYPES.GROWING_BALL,
        }
        for _, name in ipairs(Progress.unlockedNames()) do
            if ballTypes[name] then UI.availableBalls[ballTypes[name]] = true end
        end
    end

    -- Set the ball as the user data for the ball body
    if Game.ball and Game.ball.body then
        Game.ball.body:setUserData(Game.ball)
    else
        print("ERROR: Ball or ball body not created during initialization!")
    end

    -- We no longer need to set the level as the user data for the world
    -- The sticky ball has been modified to not rely on this

    -- Initialize camera with ball position
    if Game.ball then
        local ballX, ballY = Game.ball:getPosition()
        Camera.init(ballX, ballY)
        -- (from the menu's Play: start where the menu looked, come down to the ball)
        local handOff = require("src.menu").handOff
        Game.introView = nil
        if handOff then
            Camera.x, Camera.y = handOff.x, handOff.y
            require("src.menu").handOff = nil
            -- (no easing out for a tall room as the ball comes in: the zoom
            -- stays the menu's until the first shot)
            Camera.autoFactor, Camera.manual = 1, true
            -- (the view while the ball comes in and rests before the first
            -- shot: src/draw.lua)
            local _, sh = love.graphics.getDimensions()
            Game.introView = { y = handOff.y, lift = sh * require("src.menu").REST_LIFT / (ZOOM_LEVEL or 1) }
        end
    else
        Camera.init(0, 0) -- Fallback camera init
    end


    -- Create input handler
    Game.input = Input.new()

    -- Reset game state
    Game.gameWon = false
    Game.winFadeTimer = nil
    Game.winFadeAlpha = 0
    Game.winMessageTimer = 0
    Game.attempts = 0
    Game.lie, Game.tee = nil, nil -- (src/game_update.lua: where the ball goes back after lava)
    Game.coinsCollected = 0       -- coins (and gold nuggets) picked up in this level
    require("src.gold").popups = {}
    require("src.coins").popups = {}
    Game.score = nil

    -- Initialize editor
    Editor.init(Game.level, Game.world)

    -- Initialize UI
    if not UI.initialized then
        -- Set up UI callbacks
        UI.onBallTypeChange = function(ballTypeIndex)
            local ballTypes = {
                Balls.TYPES.STANDARD,
                Balls.TYPES.HEAVY,
                Balls.TYPES.EXPLODING,
                Balls.TYPES.STICKY,
                Balls.TYPES.SPRAYING,
                Balls.TYPES.BULLET,
                Balls.TYPES.ICE_BALL,
                Balls.TYPES.WATER_BALL
            }

            Game.currentBallType = ballTypes[ballTypeIndex]
            local newBall = Balls.changeBallType(Game.ball, Game.world, Game.currentBallType)
            if Game.ball and Game.ball.body then Game.ball.body:destroy() end -- Destroy old ball's body
            Game.ball = newBall
            if Game.ball and Game.ball.body then Game.ball.body:setUserData(Game.ball) end -- Set the ball as the user data for the ball body

            local ballTypeNames = {"Standard", "Heavy", "Exploding", "Sticky", "Spraying", "Bullet", "Ice", "Water"}
            print("Switched to " .. ballTypeNames[ballTypeIndex] .. " Ball")
        end

        UI.onAddWinHole = function()
            if Game.ball then
                local x, y = Game.ball.body:getPosition()
                local gridX, gridY = Game.level:getGridCoordinates(x, y)
                WinHole.createWinHoleArea(Game.level, gridX, gridY, 3, 3)
                print("Added a win hole at ball position")
            end
        end

        UI.init()
        UI.initialized = true
    end
end

return GameInit
