-- menu.lua - Main menu for Square Golf

local Menu = {}
local Camera = require("src.camera")
local Cell = require("cell")
local Renderer = require("src.renderer")

-- Function to detect if running on a mobile device
function Menu.isMobileDevice()
    -- Check if love.system is available (added in LÖVE 0.9.0)
    if love.system then
        -- Check if running on Android or iOS
        local os = love.system.getOS()
        if os == "Android" or os == "iOS" then
            return true
        end
        
        -- Also check screen dimensions - small screens are likely mobile
        local width, height = love.graphics.getDimensions()
        -- If either dimension is less than 600 pixels, it's likely a mobile device
        if width < 600 or height < 600 then
            return true
        end
    end
    
    -- Default to false if we can't determine
    return false
end

-- Menu state
Menu.active = false
Menu.selectedOption = 1

-- Create menu options based on device type
Menu.options = {
    { text = "Play" },    -- a run: a roguelike series of levels, starting with ones that teach (levelgen/run.lua) - its first level is the one behind the menu
    { text = "Dev run" }, -- the same with everything from the first hole (testing the generator)
    { text = "Wands: off", id = "wands" }, -- the test variant: the material is the wand (src/balls/wand.lua), from the next run
    { text = "Biomes" },    -- pick a biome, play its levels straight away (testing them)
    { text = "Materials" }, -- one level with every material and a ball for each (levelgen/showcase.lua)
    { text = "Balls" },     -- the materials unlocked between runs, and what unlocks the next (src/unlocks.lua)
}

-- The hand-made levels, the editor and the sandbox: not on a phone
if not Menu.isMobileDevice() then
    table.insert(Menu.options, { text = "Levels" }) -- (levels/levelN.json)
    table.insert(Menu.options, { text = "Editor" })
    table.insert(Menu.options, { text = "Sandbox" })
end

-- Current level in play mode
Menu.currentLevel = 1
Menu.totalLevels = 0

-- Button dimensions
Menu.buttonWidth = 200
Menu.buttonHeight = 40
Menu.buttonSpacing = 10

-- Background level
Menu.DIM = 0.55       -- how much darker the rock is behind the menu
Menu.REST_LIFT = 0.15 -- after Play, until the first shot, the camera looks this much over the ball
Menu.LOOK_UP = 0.3    -- the menu looks this much of the screen's height over the tee (the ground low on the screen)
Menu.DIM_LIFT = 0.7   -- seconds it takes to lift once Play starts it
Menu.backgroundLevel = nil
Menu.backgroundLevelLoaded = false

-- Initialize the menu
function Menu.init()
    -- Load the menu font if not already loaded
    if not Menu.titleFont then
        Menu.titleFont = love.graphics.newFont("fonts/pixel_font.ttf", 48)
    end
    
    if not Menu.optionFont then
        Menu.optionFont = love.graphics.newFont("fonts/pixel_font.ttf", 24)
    end
    
    if not Menu.descriptionFont then
        Menu.descriptionFont = love.graphics.newFont("fonts/pixel_font.ttf", 18)
    end
    
    Menu.wandsText()

    -- Count available levels
    Menu.refreshLevelCount()
    
    -- Calculate button positions
    Menu.calculateButtonPositions()
    
    -- Load background level if not already loaded
    if not Menu.backgroundLevelLoaded then
        Menu.loadBackgroundLevel()
    end
end

-- Behind the menu: the first level of the run Play starts (built now, with
-- its seed kept: levelgen/run.lua Run.prepare), so on Play the ball comes in
-- right where the menu is looking and the backdrop fades in behind (no cut).
-- level1.json if the run can't be built.
function Menu.loadBackgroundLevel()
    local last = Menu.runSeed
    Menu.runSeed = os.time()
    if last and Menu.runSeed <= last then Menu.runSeed = last + 1 end -- (back in the menu within a second: still a new run)
    local ok, levelData = pcall(require("levelgen.run").prepare, Menu.runSeed, { mode = "story" })
    if not ok or not levelData then
        print("menu: no run level behind the menu: " .. tostring(levelData))
        Menu.runSeed, levelData = nil, Menu.loadLevel(1)
    end
    if levelData then
        -- Create a level object to store the background
        local Level = require("level")
        local world = love.physics.newWorld(0, 0, true) -- Create a dummy physics world with no gravity
        
        -- Create the level with dimensions from the level file
        local levelWidth = tonumber(levelData.width) or 200
        local levelHeight = tonumber(levelData.height) or 100
        Menu.backgroundLevel = Level.new(world, levelWidth, levelHeight)
        
        -- Set level properties
        for y = 0, levelHeight - 1 do
            for x = 0, levelWidth - 1 do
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
                
                Menu.backgroundLevel:setCellType(x, y, cellType)
            end
        end
        
        -- as the game will have it (the hand-off on Play shows no change)
        Menu.backgroundLevel.theme = levelData.theme
        Menu.backgroundLevel.temperature = levelData.temperature
        Menu.backgroundLevel.lush = levelData.lush
        -- Initialize grass on top of dirt cells
        Menu.backgroundLevel:initializeGrass()
        
        -- Activate clusters with falling materials
        Menu.backgroundLevel:activateFallingMaterialClusters()
        
        -- Store ball starting position for camera centering
        Menu.ballStartX = levelData.startX * Cell.SIZE
        Menu.ballStartY = levelData.startY * Cell.SIZE
        
        -- Initialize camera to ball starting position
        Camera.init(Menu.ballStartX, Menu.ballStartY)
        
        Menu.backgroundLevelLoaded = true
    else
        Menu.backgroundFailed = true -- (nothing to show: the plain colour, don't try every frame)
    end
end

-- Calculate button positions
function Menu.calculateButtonPositions()
    -- Get screen dimensions
    local width, height = love.graphics.getDimensions()
    
    -- Calculate button positions
    for i, option in ipairs(Menu.options) do
        -- Set width and height
        option.width = Menu.buttonWidth
        option.height = Menu.buttonHeight
        
        -- Position at bottom left
        option.x = 50
        
        -- Set vertical position with proper spacing from bottom
        option.y = height - ((#Menu.options - i + 1) * (Menu.buttonHeight + Menu.buttonSpacing)) - 20
    end
end

-- Refresh the count of available levels
function Menu.refreshLevelCount()
    -- Check for level files in the project directory
    local projectLevelsDir = love.filesystem.getSourceBaseDirectory() .. "/cube-test/levels"
    print("Looking for levels in: " .. projectLevelsDir)
    local levelCount = 0
    
    -- Use io.popen to list files in the project directory
    local projectDir = io.popen('ls "' .. projectLevelsDir .. '"')
    if projectDir then
        for file in projectDir:lines() do
            if string.match(file, "^level%d+%.json$") then
                local levelNumber = tonumber(string.match(file, "level(%d+)"))
                if levelNumber and levelNumber > levelCount then
                    levelCount = levelNumber
                end
            end
        end
        projectDir:close()
    end
    
    Menu.totalLevels = levelCount
    print("Found " .. levelCount .. " levels")
end

-- Draw the menu
-- The BALLS page: every material - unlocked ones with what they do, locked
-- ones as a shadow with the task that unlocks them (src/unlocks.lua)
function Menu.drawBalls()
    local Unlocks = require("src.unlocks")
    local Materials = require("src.balls.materials")
    local Loadout = require("src.loadout")
    local BallIcon = require("src.balls.icon")
    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0, 0, 0, 0.85)
    love.graphics.rectangle("fill", 0, 0, w, h)
    local tasks = {}
    for _, t in ipairs(Unlocks.TASKS) do tasks[t.body] = t end
    local nextTask = Unlocks.next()
    Menu.ballsFonts = Menu.ballsFonts or { love.graphics.newFont("fonts/pixel_font.ttf", 16), love.graphics.newFont("fonts/pixel_font.ttf", 12) } -- (the game's pixel font)
    local prev = love.graphics.getFont()
    local cols = math.max(1, math.min(3, math.floor((w - 40) / 260)))
    local cw = math.min(320, (w - 40) / cols)
    local bodies = {} -- (lab-only bodies aren't collected)
    for _, b in ipairs(Loadout.BODIES) do if not Materials.forBody(b).lab then bodies[#bodies + 1] = b end end
    local rows = math.ceil(#bodies / cols)
    local ch = math.min(84, (h - 70) / rows)
    local x0, y0 = (w - cols * cw) / 2, math.max(40, (h - rows * ch) / 2 + 10)
    love.graphics.setFont(Menu.ballsFonts[1])
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.printf("BALLS", 0, y0 - 26, w, "center")
    for i, b in ipairs(bodies) do
        local cx = x0 + ((i - 1) % cols) * cw
        local cy = y0 + math.floor((i - 1) / cols) * ch
        local open = Unlocks.isUnlocked(b)
        love.graphics.setColor(0.15, 0.15, 0.2, 0.95)
        require("src.hud_tile").box(cx + 3, cy + 3, cw - 6, ch - 6, require("src.hud_tile").px())
        if b == (nextTask and nextTask.body) then -- (the next one to unlock: a gold strip along its foot)
            love.graphics.setColor(1, 0.85, 0.2, 1)
            require("src.hud_tile").foot(cx + 3, cy + 3, cw - 6, ch - 6, require("src.hud_tile").px(), require("src.hud_tile").px())
        end
        if open then
            BallIcon.draw({ body = b, props = {} }, cx + 34, cy + ch / 2, 2, { still = true })
        else -- (a shadow: what it is shows once unlocked)
            love.graphics.setColor(0.3, 0.3, 0.36, 1)
            love.graphics.rectangle("fill", cx + 14, cy + ch / 2 - 20, 40, 40)
            love.graphics.setColor(0.55, 0.55, 0.62, 1)
            love.graphics.printf("?", cx + 14, cy + ch / 2 - 8, 40, "center")
        end
        love.graphics.setFont(Menu.ballsFonts[1])
        love.graphics.setColor(1, 1, 1, open and 1 or 0.65)
        love.graphics.print(Loadout.bodyName(b), cx + 66, cy + 10)
        love.graphics.setFont(Menu.ballsFonts[2])
        love.graphics.setColor(0.75, 0.8, 0.9, open and 1 or 0.8)
        local text = open and Materials.traitLine(b) or ("to unlock: " .. (tasks[b] and tasks[b].text or "?"))
        love.graphics.printf(text, cx + 66, cy + 30, cw - 76, "left")
    end
    love.graphics.setFont(prev)
end

-- The biomes, a tile each: tap one, its levels start (a dev run in it only)
function Menu.biomeRects()
    local Themes = require("levelgen.themes")
    local w, h = love.graphics.getDimensions()
    local list = { Themes.FIRST }
    for _, t in ipairs(Themes.LIST) do list[#list + 1] = t end
    local cols = math.max(1, math.min(4, math.floor((w - 40) / 200)))
    local cw = math.min(260, (w - 40) / cols)
    local rows = math.ceil(#list / cols)
    local ch = math.min(70, (h - 80) / rows)
    local x0, y0 = (w - cols * cw) / 2, math.max(44, (h - rows * ch) / 2 + 10)
    local rects = {}
    for i, t in ipairs(list) do
        rects[i] = { id = t, x = x0 + ((i - 1) % cols) * cw + 3, y = y0 + math.floor((i - 1) / cols) * ch + 3, w = cw - 6, h = ch - 6 }
    end
    return rects, y0
end

function Menu.drawBiomes()
    local Themes = require("levelgen.themes")
    local HudTile = require("src.hud_tile")
    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0, 0, 0, 0.85)
    love.graphics.rectangle("fill", 0, 0, w, h)
    Menu.ballsFonts = Menu.ballsFonts or { love.graphics.newFont("fonts/pixel_font.ttf", 16), love.graphics.newFont("fonts/pixel_font.ttf", 12) } -- (the game's pixel font)
    local prev = love.graphics.getFont()
    local rects, y0 = Menu.biomeRects()
    love.graphics.setFont(Menu.ballsFonts[1])
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.printf("BIOMES", 0, y0 - 26, w, "center")
    local mx, my = love.mouse.getPosition()
    for _, r in ipairs(rects) do
        local hot = mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
        love.graphics.setColor(hot and 0.24 or 0.15, hot and 0.22 or 0.15, hot and 0.3 or 0.2, 0.95)
        HudTile.box(r.x, r.y, r.w, r.h, HudTile.px())
        love.graphics.setFont(Menu.ballsFonts[1])
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print(Themes.TITLE[r.id] or string.upper(r.id), r.x + 12, r.y + 8)
        love.graphics.setFont(Menu.ballsFonts[2])
        love.graphics.setColor(0.75, 0.8, 0.9, 1)
        love.graphics.printf(Themes.BLURB[r.id] or "", r.x + 12, r.y + 28, r.w - 24, "left")
    end
    love.graphics.setFont(prev)
end

function Menu.draw()
    -- Get screen dimensions
    local width, height = love.graphics.getDimensions()
    
    -- Draw background level if loaded (with zoom)
    if Menu.backgroundLevel and Menu.backgroundLevelLoaded then
        -- Apply camera transformation with zoom
        love.graphics.push()
        
        -- Get level dimensions
        local levelWidth = Menu.backgroundLevel.width * Cell.SIZE
        local levelHeight = Menu.backgroundLevel.height * Cell.SIZE
        
        -- Apply zoom level to scale
        local scale = ZOOM_LEVEL -- Use the global zoom level
        
        -- Apply scaling transformation
        love.graphics.scale(scale, scale)
        
        -- Adjust width and height for scaled coordinates
        local scaledWidth = width / scale
        local scaledHeight = height / scale
        
        -- Center the game in the window
        local offsetX = (scaledWidth - levelWidth) / 2
        local offsetY = (scaledHeight - levelHeight) / 2
        
        -- Calculate camera offset to center on where the menu looks
        local lookX, lookY = Menu.lookAt()
        local cameraOffsetX = levelWidth / 2 - lookX
        local cameraOffsetY = levelHeight / 2 - lookY
        
        -- Apply camera transformation with offsets
        love.graphics.translate(offsetX + cameraOffsetX, offsetY + cameraOffsetY)
        
        -- Draw the level
        Menu.backgroundLevel:draw(false)
        -- its rock darker, so the grass and the buttons stand out (on Play
        -- it lifts as the level starts: Menu.drawDim in src/draw.lua)
        Renderer.shadeStone(Menu.backgroundLevel, Menu.DIM)
        
        -- Reset transformation
        love.graphics.pop()
    else
        -- Fallback background if level not loaded - use same dark navy blue as PLAY mode
        local GameState = require("src.game_state")
        
        -- Draw solid dark navy blue background to match PLAY mode level background
        love.graphics.setColor(GameState.LEVEL_BACKGROUND_COLOR[1], GameState.LEVEL_BACKGROUND_COLOR[2], 
                              GameState.LEVEL_BACKGROUND_COLOR[3], GameState.LEVEL_BACKGROUND_COLOR[4])
        love.graphics.rectangle("fill", 0, 0, width, height)
    end
    
    -- Draw UI elements without scaling
    Menu.drawUI(width, height)
    if Menu.page == "balls" then
        Menu.drawBalls()
        require("src.menu_button").draw("BACK", true) -- (any tap closes the page; the button says so)
    elseif Menu.page == "biomes" then
        Menu.drawBiomes()
        require("src.menu_button").draw("BACK", true)
    end
end

-- Draw menu UI elements (without scaling)
function Menu.drawUI(width, height)
    -- The title: the logo built of square pixels like the cells
    -- (src/logo_art.lua), whole pixels only, at most 3 screen units each
    local art = require("src.logo_art")
    local cols, rows = 0, #art.rows
    for _, line in ipairs(art.rows) do cols = math.max(cols, #line) end
    local p = math.max(1, math.min(3, math.floor(width * 0.9 / cols)))
    local lx, ly = math.floor((width - cols * p) / 2), 50 + math.floor((134 - rows * p) / 2)
    Menu.drawLogoFill(art, lx, ly, p)
    -- the leaves sway in a draught, each at its own pace: a shear round the
    -- pixel it grows from (whole pixels, no gaps), the tip moving most
    local t = love.timer.getTime()
    for i, leaf in ipairs(art.leaves or {}) do
        local lean = math.sin(t * (1.3 + i * 0.37) + i * 2.1) * 0.22 + math.sin(t * 3.1 + i) * 0.05
        for _, px in ipairs(leaf.pixels) do
            local dx = math.floor((leaf.pivot[2] - px[2]) * lean + 0.5)
            local c = art.palette[px[3]]
            love.graphics.setColor(c[1], c[2], c[3], 1)
            love.graphics.rectangle("fill", lx + (px[1] + dx) * p, ly + px[2] * p, p, p)
        end
    end
    
    -- Draw options
    love.graphics.setFont(Menu.optionFont)
    for i, option in ipairs(Menu.options) do
        -- Highlight selected option
        if i == Menu.selectedOption then
            love.graphics.setColor(0.3, 0.3, 0.6, 1)
        else
            love.graphics.setColor(0.2, 0.2, 0.4, 1)
        end
        
        -- Draw button background
        -- love.graphics.rectangle("fill", option.x, option.y, option.width, option.height)
        
        -- Draw button border
        -- love.graphics.setColor(0, 0.8, 0.8, 1)
        -- love.graphics.rectangle("line", option.x, option.y, option.width, option.height)
        
        -- Draw button text
        if i == Menu.selectedOption then
            love.graphics.setColor(1, 1, 0, 1)
        else
            love.graphics.setColor(1, 1, 1, 1)
        end
        
        -- (a dark pixel outline: readable over grass, sand or rock behind)
        local r, g, b, a = love.graphics.getColor()
        love.graphics.setColor(0.06, 0.04, 0.12, 0.9)
        for _, d in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 }, { -2, -2 }, { 2, 2 }, { -2, 2 }, { 2, -2 } }) do
            love.graphics.print(option.text, option.x + 30 + d[1], option.y + 8 + d[2])
        end
        love.graphics.setColor(r, g, b, a)
        love.graphics.print(option.text, option.x + 30, option.y + 8)
    end
    -- (no zoom label here: it belongs to play - src/draw.lua)
end

-- The menu's darker rock, lifting after Play (world space, right after
-- the level is drawn)
function Menu.drawDim(level)
    if not Menu.dimFrom then return end
    if Menu.dimFrom == true then Menu.dimFrom = love.timer.getTime() end
    local k = (love.timer.getTime() - Menu.dimFrom) / Menu.DIM_LIFT
    if k >= 1 then Menu.dimFrom = nil; return end
    Renderer.shadeStone(level, Menu.DIM * (1 - k) * (1 - k))
end

-- Where the menu looks: over the tee, so the ground sits low on the screen
-- (the game's camera starts there on Play and comes down to the ball)
function Menu.lookAt()
    local _, h = love.graphics.getDimensions()
    return Menu.ballStartX, Menu.ballStartY - h * Menu.LOOK_UP / ZOOM_LEVEL
end

-- The title's letters: the outline as it is, the fill boiling like a lava
-- lamp - bubbles of lighter pixels rise up through the letters (small quick
-- ones, now and then a slow fat blob), each from the bottom of its letter's
-- column till it reaches the top of the fill and is gone
Menu.BUBBLES = 22
local fillMask, fillColumns
local bubbles = {}
local lastT
local function lightOf(c) return c[1] * 0.3 + c[2] * 0.55 + c[3] * 0.15 end

local function buildMask(art)
    fillMask, fillColumns = {}, {}
    for r, line in ipairs(art.rows) do
        fillMask[r] = {}
        for c = 1, #line do
            local col = art.palette[line:sub(c, c)]
            if col and lightOf(col) > 0.45 then
                fillMask[r][c] = true
                fillColumns[#fillColumns + 1] = c -- (a column more often the more fill it has)
            end
        end
    end
end

-- a new bubble at the bottom of the fill in a random column
local function spawn(b)
    local c = fillColumns[math.random(1, #fillColumns)]
    local bottom
    for r = #fillMask, 1, -1 do if fillMask[r][c] then bottom = r; break end end
    b.c, b.y = c, (bottom or 1) + math.random() * 2
    b.big = math.random() < 0.18
    b.speed = b.big and (1.2 + math.random() * 1.2) or (3 + math.random() * 4) -- rows per second
    b.drift = (math.random() < 0.5 and -1 or 1) * (b.big and 0 or 1)
end

function Menu.drawLogoFill(art, lx, ly, p)
    if not fillMask then buildMask(art) end
    local t = love.timer.getTime()
    local dt = math.min(0.1, lastT and (t - lastT) or 0)
    lastT = t
    -- the letters as they are
    for r, line in ipairs(art.rows) do
        local c, n = 1, #line
        while c <= n do
            local ch = line:sub(c, c)
            local col = art.palette[ch]
            if col then
                local run = 1
                while c + run <= n and line:sub(c + run, c + run) == ch do run = run + 1 end
                love.graphics.setColor(col[1], col[2], col[3], col[4] or 1)
                love.graphics.rectangle("fill", lx + (c - 1) * p, ly + (r - 1) * p, run * p, p)
                c = c + run
            else
                c = c + 1
            end
        end
    end
    -- the bubbles: they rise, wobble a pixel now and then, pop at the top
    for k = 1, Menu.BUBBLES do
        local b = bubbles[k]
        if not b then b = {}; bubbles[k] = b; spawn(b); b.y = b.y - math.random() * 20 end
        b.y = b.y - b.speed * dt
        local r = math.floor(b.y)
        local c = b.c
        if b.drift ~= 0 and math.random() < dt * 1.5 then
            local nc = c + b.drift
            if fillMask[r] and fillMask[r][nc] then b.c = nc; c = nc end
            b.drift = -b.drift
        end
        if r < 1 or not (fillMask[r] and fillMask[r][c]) then
            -- (above the bottom of the fill: up through the gap - only fill shows)
            if r < 1 or (fillMask[r + 1] and fillMask[r + 1][c] and not (fillMask[r] and fillMask[r][c])) then spawn(b) end
        else
            local line = art.rows[r]
            local base = art.palette[line:sub(c, c)]
            local lift = b.big and 0.16 or 0.22
            local cells = b.big and { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } or { { 0, 0 } }
            for _, d in ipairs(cells) do
                local rr, cc = r + d[2], c + d[1]
                if fillMask[rr] and fillMask[rr][cc] then
                    local bc = art.palette[art.rows[rr]:sub(cc, cc)] or base
                    love.graphics.setColor(math.min(1, bc[1] * 1.15 + lift * 0.6), math.min(1, bc[2] * 1.12 + lift),
                                           math.min(1, bc[3] * 1.12 + lift * 0.9), 1)
                    love.graphics.rectangle("fill", lx + (cc - 1) * p, ly + (rr - 1) * p, p, p)
                end
            end
        end
    end
end

-- Update the menu
function Menu.update(dt)
    Menu.calculateButtonPositions()
    
    -- (Play took the level behind: build the next run's)
    if not Menu.backgroundLevelLoaded and not Menu.backgroundFailed then Menu.loadBackgroundLevel() end
    -- Update camera if needed
    if Menu.backgroundLevelLoaded and Menu.ballStartX and Menu.ballStartY then
        Camera.update(Menu.ballStartX, Menu.ballStartY, dt)
    end
end

-- Handle key press in menu
function Menu.handleKeyPressed(key)
    if Menu.page then Menu.page = nil; return true end
    if key == "up" then
        Menu.selectedOption = Menu.selectedOption - 1
        if Menu.selectedOption < 1 then
            Menu.selectedOption = #Menu.options
        end
        return true
    elseif key == "down" then
        Menu.selectedOption = Menu.selectedOption + 1
        if Menu.selectedOption > #Menu.options then
            Menu.selectedOption = 1
        end
        return true
    elseif key == "return" or key == "space" then
        -- Execute the selected option
        return Menu.executeOption(Menu.selectedOption)
    elseif key == "escape" then
        -- Exit menu
        Menu.active = false
        return { action = "sandbox" } -- Default to sandbox mode
    elseif key == "=" or key == "+" then
        -- Increase zoom level
        local GameState = require("src.game_state")
        GameState.increaseZoom()
        return true
    elseif key == "-" then
        -- Decrease zoom level
        local GameState = require("src.game_state")
        GameState.decreaseZoom()
        return true
    elseif key == "0" then
        -- Reset zoom level to default
        local GameState = require("src.game_state")
        GameState.resetZoom()
        return true
    end
    
    return false
end

-- Handle mouse press in menu
function Menu.handleMousePressed(x, y, button)
    if button ~= 1 then return false end -- Only handle left mouse button
    if Menu.page == "biomes" then -- (a biome tapped: its levels; elsewhere: back)
        Menu.page = nil
        for _, r in ipairs(Menu.biomeRects()) do
            if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
                Menu.active = false
                return { action = "biome", biome = r.id }
            end
        end
        return true
    end
    if Menu.page then Menu.page = nil; return true end
    
    -- Convert screen coordinates to game coordinates
    local gameX, gameY = x, y
    
    -- Check if clicking on a menu option
    for i, option in ipairs(Menu.options) do
        if gameX >= option.x and gameX <= option.x + option.width and
           gameY >= option.y and gameY <= option.y + option.height then
            Menu.selectedOption = i
            return Menu.executeOption(i)
        end
    end
    
    return false
end

-- Handle mouse wheel in menu
function Menu.handleMouseWheel(x, y)
    -- Use mouse wheel for zooming
    local GameState = require("src.game_state")
    if y > 0 then
        -- Scroll up - zoom in
        GameState.increaseZoom()
    elseif y < 0 then
        -- Scroll down - zoom out
        GameState.decreaseZoom()
    end
    return true
end

-- The wands toggle's label follows the setting
function Menu.wandsText()
    local Wand = require("src.balls.wand")
    for _, o in ipairs(Menu.options) do
        if o.id == "wands" then o.text = Wand.on() and "Wands: on" or "Wands: off" end
    end
end

-- Execute the selected option
function Menu.executeOption(optionIndex)
    local selectedOption = Menu.options[optionIndex]
    
    if not selectedOption then
        return true
    end
    
    if selectedOption.id == "wands" then
        local Wand = require("src.balls.wand")
        Wand.set(not Wand.on())
        Menu.wandsText()
        return true
    end
    if selectedOption.text == "Levels" then
        Menu.active = false
        return { action = "play", level = Menu.currentLevel }
    elseif selectedOption.text == "Play" then
        -- the run whose first level is behind the menu (the next time the
        -- menu shows, a new one)
        Menu.active = false
        Menu.backgroundLevelLoaded = false
        Menu.dimFrom = true -- (the dark lifts off the level from its first frame)
        local lx, ly = Menu.lookAt()
        Menu.handOff = { x = lx, y = ly } -- (the game's camera starts where the menu looked)
        return { action = "run", seed = Menu.runSeed }
    elseif selectedOption.text == "Dev run" then
        Menu.active = false
        return { action = "devrun" }
    elseif selectedOption.text == "Biomes" then
        Menu.page = "biomes" -- (drawn over the menu: tap a biome)
        return true
    elseif selectedOption.text == "Balls" then
        Menu.page = "balls" -- (drawn over the menu; any key / click closes it)
        return true
    elseif selectedOption.text == "Materials" then
        Menu.active = false
        return { action = "materials" }
    elseif selectedOption.text == "Editor" then
        -- EDITOR
        Menu.active = false
        return { action = "editor" }
    elseif selectedOption.text == "Sandbox" then
        -- SANDBOX
        Menu.active = false
        return { action = "sandbox" }
    end
    return true
end

-- Load a specific level for play mode
function Menu.loadLevel(levelNumber)
    local filename = "levels/level" .. levelNumber .. ".json"
    local contents
    
    -- First try to load from the project directory
    local projectFilename = love.filesystem.getSourceBaseDirectory() .. "/cube-test/levels/level" .. levelNumber .. ".json"
    print("Trying to load level from project directory: " .. projectFilename)
    
    local file = io.open(projectFilename, "r")
    if file then
        contents = file:read("*all")
        file:close()
        print("Level loaded from project directory: " .. projectFilename)
    else
        -- If not found in project directory, try LÖVE save directory
        print("Level not found in project directory, trying LÖVE save directory")
        
        -- Check if the file exists in LÖVE save directory
        if not love.filesystem.getInfo(filename) then
            print("Level file not found: " .. filename)
            return nil
        end
        
        -- Read file from LÖVE save directory
        contents, size = love.filesystem.read(filename)
        
        if not contents then
            print("Failed to read level file: " .. filename)
            return nil
        end
        
        print("Level loaded from LÖVE save directory: " .. filename)
    end
    
    -- Parse JSON
    local json = require("src.json")
    local levelData = json.decode(contents)
    
    return levelData
end

return Menu
