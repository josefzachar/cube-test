-- renderer.lua - Cell rendering utilities

local CellTypes = require("src.cell_types")
local Fire = require("src.fire")

local Renderer = {}

-- Initialize sprite batches for efficient rendering
local cellTexture = nil
local spriteBatches = {}
local quadCache = {}

-- Orbit-particle state for win hole (persists across frames)
local orbitSets         = {}   -- per portal on screen ("x,y" of its centre): its orbiting cells
local currentBall       = nil  -- set each frame by Renderer.setBall()
local prevBallHasWon    = false -- edge-detect the moment ball enters hole

-- Called by draw.lua each frame so the win-hole animator can read ball state
Renderer.screenLists = {} -- (drawLevel: the screen's dynamic cells by type)

function Renderer.setBall(ball)
    currentBall = ball
end
function Renderer.getBall() return currentBall end
local ORBIT_COLORS = {
    {0.78, 0.08, 1.00},  -- vivid violet
    {0.92, 0.35, 1.00},  -- lavender
    {0.55, 0.00, 0.88},  -- deep purple
    {1.00, 0.55, 1.00},  -- pink
    {0.45, 0.00, 0.80},  -- indigo
    {0.65, 0.10, 0.95},  -- mid-purple
}

function Renderer.initSpriteBatches()
    -- Create a simple 1x1 white texture
    local imageData = love.image.newImageData(1, 1)
    imageData:setPixel(0, 0, 1, 1, 1, 1)
    cellTexture = love.graphics.newImage(imageData)
    
    -- Create sprite batches for each cell type (max 10000 cells per type)
    spriteBatches[CellTypes.TYPES.SAND]      = love.graphics.newSpriteBatch(cellTexture, 10000, "dynamic")
    spriteBatches[CellTypes.TYPES.STONE]     = love.graphics.newSpriteBatch(cellTexture, 10000, "dynamic")
    spriteBatches[CellTypes.TYPES.WATER]     = love.graphics.newSpriteBatch(cellTexture, 10000, "dynamic")
    spriteBatches[CellTypes.TYPES.SPRAY_WATER] = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.DIRT]      = love.graphics.newSpriteBatch(cellTexture, 10000, "dynamic")
    spriteBatches[CellTypes.TYPES.FIRE]      = love.graphics.newSpriteBatch(cellTexture, 1000, "dynamic")
    spriteBatches[CellTypes.TYPES.SMOKE]     = love.graphics.newSpriteBatch(cellTexture, 1000, "dynamic")
    spriteBatches[CellTypes.TYPES.WIN_HOLE]  = love.graphics.newSpriteBatch(cellTexture, 100, "dynamic")
    spriteBatches[CellTypes.TYPES.ICE]       = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.LAVA]      = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.GOLD]      = love.graphics.newSpriteBatch(cellTexture, 2000, "dynamic")
    spriteBatches[CellTypes.TYPES.NUGGET]    = love.graphics.newSpriteBatch(cellTexture, 2000, "dynamic")
    spriteBatches[CellTypes.TYPES.GLASS]     = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.TURF]      = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.MUD]       = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.PIPE]      = love.graphics.newSpriteBatch(cellTexture, 2000, "dynamic")
    spriteBatches[CellTypes.TYPES.GAS]       = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.SALT]      = love.graphics.newSpriteBatch(cellTexture, 10000, "dynamic")
    spriteBatches[CellTypes.TYPES.SNOW]      = love.graphics.newSpriteBatch(cellTexture, 5000, "dynamic")
    spriteBatches[CellTypes.TYPES.BEAM]      = love.graphics.newSpriteBatch(cellTexture, 2000, "dynamic")
    spriteBatches[CellTypes.TYPES.POWDER]    = love.graphics.newSpriteBatch(cellTexture, 2000, "dynamic")
    
    -- Create quad for a single cell (covers entire 1x1 texture)
    quadCache.cell = love.graphics.newQuad(0, 0, 1, 1, 1, 1)

    -- the fire's glow: a soft round light, added over what's round a flame
    local G = 16
    local gd = love.image.newImageData(G, G)
    for gy = 0, G - 1 do
        for gx = 0, G - 1 do
            local d = math.sqrt(((gx + 0.5) / G - 0.5) ^ 2 + ((gy + 0.5) / G - 0.5) ^ 2) * 2
            local a = math.max(0, 1 - d) ^ 2
            gd:setPixel(gx, gy, 1, 1, 1, a)
        end
    end
    local glowImg = love.graphics.newImage(gd)
    glowImg:setFilter("linear", "linear")
    Renderer.fireGlow = love.graphics.newSpriteBatch(glowImg, 1000, "dynamic")
    Renderer.fireGlowSize = G
end

-- Static solids drawn on the background canvas besides stone, dirt and ice
-- (they never move, so they are not rebuilt every frame): their colour,
-- patterned the same way every time
local EXTRA_STATIC = { CellTypes.TYPES.TURF, CellTypes.TYPES.MUD, CellTypes.TYPES.PIPE, CellTypes.TYPES.SALT, CellTypes.TYPES.SNOW, CellTypes.TYPES.BEAM }
local function staticExtraColor(cell)
    local T = CellTypes.TYPES
    local t, x, y = cell.type, cell.x, cell.y
    local c = CellTypes.COLORS[t]
    local v = cell.colorVariation.r
    if t == T.TURF then
        v = (math.floor(x / 4) % 2 == 0) and 1.08 or 0.92 -- mown stripes
    elseif t == T.PIPE then
        v = (x % 6 == 0 or y % 6 == 0) and 1.2 or ((x * 7 + y * 3) % 11 == 0 and 0.75 or 1) -- rivets, rust
    elseif t == T.SALT then
        v = v * (((x * 3 + y * 5) % 4 == 0) and 1.1 or 0.95) -- crystal faces
    elseif t == T.MUD then
        v = v * (((x * 5 + y * 3) % 7 == 0) and 1.15 or 0.95) -- wet spots
    elseif t == T.SNOW then
        v = ((x * 7 + y * 13) % 17 == 0) and 1.06 or (0.97 + (cell.colorVariation.r - 1) * 0.3) -- sparkles
    elseif t == T.BEAM then -- planks: a dark line every 3 rows, joints, the grain
        v = (y % 3 == 0) and 0.72 or (((x + y * 5) % 9 == 0) and 0.8 or (1 + ((x * 3 + y) % 4) * 0.04))
    end
    return c[1] * v, c[2] * v, c[3] * v, c[4]
end

-- The rock takes the biome's colour (levelgen/themes.lua): sandstone in the
-- desert, blue-grey in the ice, scorched in the fire caves, dark green-blue
-- glassy rock in the glassworks, peaty in the bog
local STONE_TINT = {
    desert = { 1.12, 0.98, 0.78 }, ice = { 0.86, 0.95, 1.12 }, volcanic = { 0.78, 0.62, 0.6 },
    glass = { 0.95, 0.82, 0.7 }, bog = { 0.8, 0.82, 0.68 }, salt = { 1.05, 0.95, 0.97 },
}

-- The earth too: frozen in the ice caves (frosted, grey-blue - the caves
-- looked brown, not icy), fired in the glassworks
local DIRT_MIX = { ice = { { 0.72, 0.8, 0.9 }, 0.6 }, glass = { { 0.55, 0.32, 0.16 }, 0.3 } }
local FROST_GRASS = { 0.62, 0.74, 0.7, 1 } -- (grass below zero: rimed)
local function dirtColor(level)
    local c, m = CellTypes.COLORS[CellTypes.TYPES.DIRT], DIRT_MIX[level.theme or ""]
    if not m then return c end
    local k = m[2]
    return { c[1] + (m[1][1] - c[1]) * k, c[2] + (m[1][2] - c[2]) * k, c[3] + (m[1][3] - c[3]) * k, c[4] }
end
local function stoneColor(level)
    local c, t = CellTypes.COLORS[CellTypes.TYPES.STONE], STONE_TINT[level.theme or ""]
    if not t then return c end
    return { c[1] * t[1], c[2] * t[2], c[3] * t[3], c[4] }
end

-- Darken the level's stone only (the menu: the grass and earth stand out,
-- the buttons read over the rock): a mask of the stone cells, one texel a
-- cell, built once per level, drawn black at `alpha` in world space
local shadeCache = setmetatable({}, { __mode = "k" })
function Renderer.shadeStone(level, alpha)
    if alpha <= 0 or not level.cells then return end
    local img = shadeCache[level]
    if not img then
        local data = love.image.newImageData(level.width, level.height)
        local STONE = CellTypes.TYPES.STONE
        for y = 0, level.height - 1 do
            local row = level.cells[y]
            for x = 0, level.width - 1 do
                if row[x] and row[x].type == STONE then data:setPixel(x, y, 0, 0, 0, 1) end
            end
        end
        img = love.graphics.newImage(data)
        img:setFilter("nearest", "nearest")
        shadeCache[level] = img
    end
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(img, 0, 0, 0, CellTypes.SIZE, CellTypes.SIZE)
end

-- Draw all cells in the level
-- Static background canvas (STONE + DIRT + ICE, rebuilt only when dirty)
Renderer.staticCanvas      = nil
Renderer.staticCanvasLevel = nil

-- Build the static canvas from the level's STONE, DIRT and ICE cells.
-- Only called when level.staticCanvasDirty is true.
function Renderer.buildStaticCanvas(level)
    local Cell     = require("cell")
    local COLORS   = CellTypes.COLORS
    local STONE    = CellTypes.TYPES.STONE
    local ICE      = CellTypes.TYPES.ICE
    local DIRT     = CellTypes.TYPES.DIRT
    local grassColor = {0.2, 0.7, 0.2, 1}
    -- one texel per CELL (every cell is one flat colour): 100x less memory
    -- than one per game pixel - a big level was a 8000x7000 texture before.
    -- Drawn scaled up by Cell.SIZE with nearest filtering.
    local levelW   = level.width
    local levelH   = level.height

    -- (Re-)create canvas when switching levels or first run
    if not Renderer.staticCanvas
       or Renderer.staticCanvas:getWidth()  ~= levelW
       or Renderer.staticCanvas:getHeight() ~= levelH then
        -- dpiscale 1: one texel per cell. The default (the display's DPI
        -- scale) makes the texture 4-9x bigger on phones for no visible gain.
        Renderer.staticCanvas = love.graphics.newCanvas(levelW, levelH, {dpiscale = 1})
        Renderer.staticCanvas:setFilter("nearest", "nearest")
    end

    -- Save the current transform (camera matrix pushed by Camera.apply) so that
    -- love.graphics.origin() below doesn't wipe it, causing a 1-frame flicker.
    love.graphics.push()
    love.graphics.setCanvas(Renderer.staticCanvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.origin()
    love.graphics.scale(1 / Cell.SIZE) -- (cells are drawn at game pixels below)

    -- STONE
    if spriteBatches[STONE] then
        spriteBatches[STONE]:clear()
        local sc = stoneColor(level)
        if level.cellsByType and level.cellsByType[STONE] then
            for _, cd in pairs(level.cellsByType[STONE]) do
                local lc = level.cells[cd.y][cd.x]
                spriteBatches[STONE]:setColor(sc[1]*lc.colorVariation.r, sc[2]*lc.colorVariation.g,
                                              sc[3]*lc.colorVariation.b, sc[4])
                spriteBatches[STONE]:add(quadCache.cell, cd.x*Cell.SIZE, cd.y*Cell.SIZE, 0, Cell.SIZE, Cell.SIZE)
            end
        end
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(spriteBatches[STONE])
    end

    -- ICE
    if spriteBatches[ICE] then
        spriteBatches[ICE]:clear()
        local ic = COLORS[ICE]
        if level.cellsByType and level.cellsByType[ICE] then
            for _, cd in pairs(level.cellsByType[ICE]) do
                local lc = level.cells[cd.y][cd.x]
                spriteBatches[ICE]:setColor(ic[1]*lc.colorVariation.r, ic[2]*lc.colorVariation.g,
                                            ic[3]*lc.colorVariation.b, ic[4])
                spriteBatches[ICE]:add(quadCache.cell, cd.x*Cell.SIZE, cd.y*Cell.SIZE, 0, Cell.SIZE, Cell.SIZE)
            end
        end
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(spriteBatches[ICE])
    end

    -- DIRT (hasGrass splits color, ~350 cells, cheaper than a second batch)
    local dc = dirtColor(level)
    if level.cellsByType and level.cellsByType[DIRT] then
        for _, cd in pairs(level.cellsByType[DIRT]) do
            local lc = level.cells[cd.y][cd.x]
            local c  = lc.hasGrass and ((level.temperature or 15) < 0 and FROST_GRASS or grassColor) or dc
            love.graphics.setColor(c[1]*lc.colorVariation.r, c[2]*lc.colorVariation.g,
                                   c[3]*lc.colorVariation.b, c[4])
            love.graphics.rectangle("fill", cd.x*Cell.SIZE, cd.y*Cell.SIZE, Cell.SIZE, Cell.SIZE)
        end
    end

    -- SAND: on the canvas too - most of it lies still (a desert floor is
    -- thousands of cells: they were all put in a sprite batch every frame);
    -- a grain that moves is repainted where it was and where it is
    -- (level.staticCanvasChanged), so only what moves costs anything
    do
        local sc = COLORS[CellTypes.TYPES.SAND]
        for _, cd in pairs(level.cellsByType and level.cellsByType[CellTypes.TYPES.SAND] or {}) do
            local v = level.cells[cd.y][cd.x].colorVariation.r
            love.graphics.setColor(sc[1]*v, sc[2]*v, sc[3]*v, sc[4])
            love.graphics.rectangle("fill", cd.x*Cell.SIZE, cd.y*Cell.SIZE, Cell.SIZE, Cell.SIZE)
        end
    end

    -- GLASS: on the canvas too (the glassworks is thousands of cells); its
    -- shine moves - a second canvas marks where glass is, a shader lights
    -- the diagonal bands over it (Renderer.drawGlassShine)
    do
        local GLASS = CellTypes.TYPES.GLASS
        local bucket = level.cellsByType and level.cellsByType[GLASS]
        Renderer.glassMaskFor(level, true)
        love.graphics.setCanvas(Renderer.staticCanvas)
        love.graphics.setBlendMode("replace") -- (see-through: its alpha as it is)
        for _, cd in pairs(bucket or {}) do
            love.graphics.setColor(Renderer.glassColor(cd.x, cd.y))
            love.graphics.rectangle("fill", cd.x*Cell.SIZE, cd.y*Cell.SIZE, Cell.SIZE, Cell.SIZE)
        end
        love.graphics.setBlendMode("alpha")
        if Renderer.glassMask then
            love.graphics.setCanvas(Renderer.glassMask)
            love.graphics.clear(0, 0, 0, 0)
            love.graphics.setColor(1, 1, 1, 1)
            for _, cd in pairs(bucket or {}) do
                love.graphics.rectangle("fill", cd.x*Cell.SIZE, cd.y*Cell.SIZE, Cell.SIZE, Cell.SIZE)
            end
            love.graphics.setCanvas(Renderer.staticCanvas)
        end
    end

    -- the other static solids (turf, mud, pipes, salt)
    for _, t in ipairs(EXTRA_STATIC) do
        for _, cd in pairs(level.cellsByType and level.cellsByType[t] or {}) do
            local lc = level.cells[cd.y][cd.x]
            love.graphics.setColor(staticExtraColor(lc))
            love.graphics.rectangle("fill", cd.x*Cell.SIZE, cd.y*Cell.SIZE, Cell.SIZE, Cell.SIZE)
        end
    end

    love.graphics.setCanvas()   -- restore main canvas
    love.graphics.pop()         -- restore camera transform
    love.graphics.setColor(1, 1, 1, 1)
    level.staticCanvasDirty   = false
    level.staticCanvasChanged = {}
    Renderer.staticCanvasLevel = level
end

-- Repaint only the static-layer cells that changed since the canvas was built
-- (craters, explosions), instead of rebuilding the whole canvas.
function Renderer.patchStaticCanvas(level)
    local Cell     = require("cell")
    local COLORS   = CellTypes.COLORS
    local STONE    = CellTypes.TYPES.STONE
    local ICE      = CellTypes.TYPES.ICE
    local DIRT     = CellTypes.TYPES.DIRT
    local grassColor = {0.2, 0.7, 0.2, 1}
    local CS = Cell.SIZE

    love.graphics.push()
    love.graphics.setCanvas(Renderer.staticCanvas)
    love.graphics.origin()
    love.graphics.scale(1 / CS)
    love.graphics.setBlendMode("replace")
    for _, cell in ipairs(level.staticCanvasChanged) do
        local t = cell.type
        local c = nil
        if t == STONE then
            c = stoneColor(level)
        elseif t == ICE then
            c = COLORS[t]
        elseif t == DIRT then
            c = cell.hasGrass and ((level.temperature or 15) < 0 and FROST_GRASS or grassColor) or dirtColor(level)
        end
        if t == CellTypes.TYPES.TURF or t == CellTypes.TYPES.MUD or t == CellTypes.TYPES.PIPE or t == CellTypes.TYPES.SALT
           or t == CellTypes.TYPES.SNOW or t == CellTypes.TYPES.BEAM then
            love.graphics.setColor(staticExtraColor(cell))
        elseif t == CellTypes.TYPES.GLASS then
            love.graphics.setColor(Renderer.glassColor(cell.x, cell.y))
        elseif t == CellTypes.TYPES.SAND then -- (as the dynamic cells were drawn: one shade)
            local s, v = COLORS[t], cell.colorVariation.r
            love.graphics.setColor(s[1]*v, s[2]*v, s[3]*v, s[4])
        elseif c then
            local v = cell.colorVariation
            love.graphics.setColor(c[1]*v.r, c[2]*v.g, c[3]*v.b, c[4])
        else
            love.graphics.setColor(0, 0, 0, 0)
        end
        love.graphics.rectangle("fill", cell.x*CS, cell.y*CS, CS, CS)
    end
    -- (the glass mask: where glass came or went)
    local mask = Renderer.glassMaskFor(level)
    if mask then
        love.graphics.setCanvas(mask)
        local GLASS = CellTypes.TYPES.GLASS
        for _, cell in ipairs(level.staticCanvasChanged) do
            if cell.type == GLASS then love.graphics.setColor(1, 1, 1, 1) else love.graphics.setColor(0, 0, 0, 0) end
            love.graphics.rectangle("fill", cell.x*CS, cell.y*CS, CS, CS)
        end
    end
    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas()
    love.graphics.pop()
    love.graphics.setColor(1, 1, 1, 1)
    level.staticCanvasChanged = {}
end

-- A glass cell's colour on the canvas: bottle green, see-through, a fleck
-- on every seventh diagonal (the moving shine: drawGlassShine)
function Renderer.glassColor(x, y)
    local c = CellTypes.COLORS[CellTypes.TYPES.GLASS]
    local v = ((x + 2 * y) % 7 == 0) and 1.25 or 1
    return c[1] * v, c[2] * v, c[3] * v, c[4]
end

-- The canvas marking glass (one texel a cell), made when the level has any
-- glass (make: when building the static canvas); nil if it has none
function Renderer.glassMaskFor(level, make)
    local n = level.typeCount and level.typeCount[CellTypes.TYPES.GLASS] or 0
    if make then
        if n == 0 then Renderer.glassMask = nil; return nil end
        local m = Renderer.glassMask
        if not m or m:getWidth() ~= level.width or m:getHeight() ~= level.height then
            m = love.graphics.newCanvas(level.width, level.height, { dpiscale = 1 })
            m:setFilter("nearest", "nearest")
            Renderer.glassMask = m
        end
        return m
    end
    if n > 0 and not Renderer.glassMask then level.staticCanvasDirty = true end -- (glass appeared: build it)
    return Renderer.glassMask
end

-- The glass's shine: a bright diagonal band moving across it, one draw
-- (it was a sin per glass cell every frame, all of them in a sprite batch)
local GLASS_SHINE = [[
extern number phase;
extern vec2 size;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    if (Texel(tex, uv).a < 0.5) return vec4(0.0);
    vec2 cell = floor(uv * size);
    float g = sin(phase + (cell.x + cell.y) * 0.45);
    float s = g > 0.9 ? (g - 0.9) * 5.0 : 0.0;
    return vec4(color.rgb * s, 1.0);
}
]]
function Renderer.drawGlassShine(level)
    local mask = Renderer.glassMask
    if not mask or (level.typeCount and (level.typeCount[CellTypes.TYPES.GLASS] or 0) == 0) then return end
    if Renderer.glassShader == nil then
        local ok, sh = pcall(love.graphics.newShader, GLASS_SHINE)
        Renderer.glassShader = ok and sh or false
    end
    local sh = Renderer.glassShader
    if not sh then return end
    local c = CellTypes.COLORS[CellTypes.TYPES.GLASS]
    sh:send("phase", (love.timer.getTime() * 1.2) % (2 * math.pi))
    sh:send("size", { mask:getWidth(), mask:getHeight() })
    love.graphics.setShader(sh)
    love.graphics.setBlendMode("add")
    love.graphics.setColor(c[1] * c[4], c[2] * c[4], c[3] * c[4], 1)
    love.graphics.draw(mask, 0, 0, 0, CellTypes.SIZE, CellTypes.SIZE)
    love.graphics.setBlendMode("alpha")
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
end

-- noCull: when true, draw ALL cells regardless of viewport (used by the editor)
function Renderer.drawLevel(level, debug, noCull)
    -- Get visible area (camera view)
    local screenWidth, screenHeight = love.graphics.getDimensions()
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local Camera = require("src.camera")
    
    -- Calculate visible cell range based on screen size and zoom
    local margin = 10 -- Extra cells to draw outside the visible area to avoid pop-in
    
    local minX, maxX, minY, maxY

    if noCull then
        -- Editor mode: render every cell so nothing is invisible off-screen
        minX = 0
        maxX = level.width  - 1
        minY = 0
        maxY = level.height - 1
    else
        -- Game mode: frustum-cull to visible viewport for performance
        local zoom = GAME_SCALE or ZOOM_LEVEL or 1
        local viewportWidth  = screenWidth  / zoom
        local viewportHeight = screenHeight / zoom
        local cameraX = Camera.x or (level.width  * Cell.SIZE / 2)
        local cameraY = Camera.y or (level.height * Cell.SIZE / 2)
        local viewLeft   = cameraX - viewportWidth  / 2
        local viewRight  = cameraX + viewportWidth  / 2
        local viewTop    = cameraY - viewportHeight / 2
        local viewBottom = cameraY + viewportHeight / 2
        minX = math.max(0,              math.floor(viewLeft   / Cell.SIZE) - margin)
        maxX = math.min(level.width  - 1, math.ceil(viewRight  / Cell.SIZE) + margin)
        minY = math.max(0,              math.floor(viewTop    / Cell.SIZE) - margin)
        maxY = math.min(level.height - 1, math.ceil(viewBottom / Cell.SIZE) + margin)
    end
    
    -- (the profiler tells work on screen from work off it: src/perf_context.lua)
    level.viewMinX, level.viewMinY, level.viewMaxX, level.viewMaxY = minX, minY, maxX, maxY

    -- Initialize sprite batches if not already done
    if not cellTexture then
        Renderer.initSpriteBatches()
    end

    -- ─────────────────────────────────────────────────────────────────────────
    -- EDITOR PATH  (noCull = true):  full grid scan, no static canvas
    -- ─────────────────────────────────────────────────────────────────────────
    if noCull then
        -- Clear all sprite batches
        for _, batch in pairs(spriteBatches) do
            batch:clear()
        end
        local winHoleCells = {}
        for y = minY, maxY do
            for x = minX, maxX do
                if level.cells[y] and level.cells[y][x] then
                    local cell = level.cells[y][x]
                    local cellType = cell.type
                    if cellType == Cell.TYPES.EMPTY then
                        if debug then
                            love.graphics.setColor(0.2, 0.2, 0.2, 0.2)
                            love.graphics.rectangle("line", x*Cell.SIZE, y*Cell.SIZE, Cell.SIZE, Cell.SIZE)
                        end
                    elseif cellType == Cell.TYPES.DIRT then
                        Renderer.drawDirtCell(cell, x, y, Cell.SIZE, debug)
                    elseif cellType == CellTypes.TYPES.WIN_HOLE then
                        table.insert(winHoleCells, {x = x, y = y})
                    elseif spriteBatches[cellType] then
                        local color = COLORS[cellType]
                        spriteBatches[cellType]:setColor(color[1]*cell.colorVariation.r, color[2]*cell.colorVariation.g,
                                                         color[3]*cell.colorVariation.b, color[4])
                        spriteBatches[cellType]:add(quadCache.cell, x*Cell.SIZE, y*Cell.SIZE, 0, Cell.SIZE, Cell.SIZE)
                    end
                end
            end
        end
        love.graphics.setColor(1, 1, 1, 1)
        for _, batch in pairs(spriteBatches) do love.graphics.draw(batch) end
        Renderer.drawWinHoleBatch(level, winHoleCells, debug)
        Renderer.drawVisualSand(level, minX, maxX, minY, maxY, debug)
        if debug then Renderer.drawGrid(minX, maxX, minY, maxY) end

        if level.perfStats then
            level.perfStats.visibleCells = (maxX - minX + 1) * (maxY - minY + 1)
            level.perfStats.totalCells   = level.width * level.height
        end
        return
    end

    -- ─────────────────────────────────────────────────────────────────────────
    -- GAME PATH: static canvas for STONE/DIRT/ICE + sparse iteration for dynamic
    -- ─────────────────────────────────────────────────────────────────────────

    -- 1. Static background canvas (STONE, DIRT, ICE)
    if level.cellsByType then
        local Perf = require("src.perf")
        local t = Perf.now()
        if level.staticCanvasDirty or (Renderer.staticCanvasLevel ~= level) then
            Renderer.buildStaticCanvas(level)
            Perf.add("draw.canvasRebuild", t)
            Perf.note("static canvas rebuilt")
        elseif #level.staticCanvasChanged > 0 then
            Perf.count("canvasPatched", #level.staticCanvasChanged)
            Renderer.patchStaticCanvas(level)
            Perf.add("draw.canvasPatch", t)
        end
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(Renderer.staticCanvas, 0, 0, 0, Cell.SIZE, Cell.SIZE)
        Renderer.drawGlassShine(level)
    end

    -- 2. Dynamic cells via sparse per-type sets — skip the full 34k grid scan
    local SAND        = Cell.TYPES.SAND
    local WATER       = Cell.TYPES.WATER
    local SPRAY_WATER = CellTypes.TYPES.SPRAY_WATER
    local FIRE        = CellTypes.TYPES.FIRE
    local SMOKE       = CellTypes.TYPES.SMOKE
    local WIN_HOLE    = CellTypes.TYPES.WIN_HOLE
    -- Only these types need per-frame sprite batch rebuilding
    local LAVA        = CellTypes.TYPES.LAVA
    local GOLD        = CellTypes.TYPES.GOLD
    local NUGGET      = CellTypes.TYPES.NUGGET
    local GLASS       = CellTypes.TYPES.GLASS
    local TURF        = CellTypes.TYPES.TURF
    local MUD         = CellTypes.TYPES.MUD
    local PIPE        = CellTypes.TYPES.PIPE
    local GAS         = CellTypes.TYPES.GAS
    local SALT        = CellTypes.TYPES.SALT
    local POWDER      = CellTypes.TYPES.POWDER
    local dynamicTypes = {WATER, SPRAY_WATER, LAVA, GOLD, NUGGET, GAS, FIRE, SMOKE, POWDER} -- (sand, glass, turf, mud, pipes, salt: on the static canvas)
    local steamCells = require("src.fire").steamCells or {}
    local smokeCells = require("src.fire").smokeCells or {}
    local fireProps = CellTypes.PROPERTIES[CellTypes.TYPES.FIRE]
    local smokeLife, steamLife = fireProps.smokeLifetime * 0.4, fireProps.smokeLifetime * 0.7
    local now = love.timer.getTime()
    local fireCells = require("src.fire").fireCells or {}
    local fireLife = fireProps.lifetime or 2
    local glow = Renderer.fireGlow
    if glow then glow:clear() end
    local embers = Renderer.embers
    local cellsRowsAll = level.cells

    -- Clear only the dynamic batches
    for _, t in ipairs(dynamicTypes) do
        if spriteBatches[t] then spriteBatches[t]:clear() end
    end

    local winHoleCells = {}
    local visCount = 0

    if level.cellsByType then
        -- Dynamic sprite-batched types. Walking every cell of these types
        -- costs what the whole level holds (the materials lab: 1-4 ms with
        -- nothing moving on screen); when there are more of them than cells
        -- on screen, the screen's rows are scanned instead.
        local onScreen = (maxX - minX + 1) * (maxY - minY + 1)
        local dynamicTotal = 0
        local counts = level.typeCount or {}
        for _, t in ipairs(dynamicTypes) do dynamicTotal = dynamicTotal + (counts[t] or 0) end
        local scan = level.typeCount and dynamicTotal > onScreen
        local cellsRows = level.cells
        -- (one pass over the screen for all the types; the lists are reused)
        local byType = Renderer.screenLists
        if scan then
            for _, t in ipairs(dynamicTypes) do
                local list = byType[t]
                if list then for k = #list, 1, -1 do list[k] = nil end else byType[t] = {} end
            end
            for y = minY, maxY do
                local row = cellsRows[y]
                for x = minX, maxX do
                    local c = row[x]
                    local list = byType[c.type]
                    if list then list[#list + 1] = c end
                end
            end
        end
        for _, cellType in ipairs(dynamicTypes) do
            local batch  = spriteBatches[cellType]
            local bucket = scan and byType[cellType] or level.cellsByType[cellType]
            if batch and bucket then
                local color = COLORS[cellType]
                for _, cd in pairs(bucket) do
                    local x, y = cd.x, cd.y
                    if x >= minX and x <= maxX and y >= minY and y <= maxY then
                        local cell = level.cells[y][x]
                        local v = cell.colorVariation.r
                        if cellType == LAVA then -- slow glow moving through the pool
                            v = 0.82 + 0.18 * math.sin(now * 2.5 + x * 0.55 + y * 0.9) + (v - 1) * 0.5
                        elseif cellType == SMOKE then
                            -- smoke and steam as puffs, not a flat colour:
                            -- each cell its own shade that drifts, thinning
                            -- as it gets old (Fire.smokeCells / steamCells)
                            local key = y * 65536 + x -- (Fire.key)
                            local st = steamCells[key]
                            local sm = not st and smokeCells[key]
                            local life = (st or sm) and (st or sm).lifetime or 1
                            local full = (st or sm) and (st or sm).full or (st and steamLife or smokeLife)
                            local age = 1 - math.max(0, math.min(1, life / full)) -- (0 new .. 1 old)
                            local n = math.sin(now * 1.7 + x * 0.9 + y * 1.3) * 0.5 + math.sin(now * 0.8 - x * 0.4 + y * 0.7) * 0.5
                            if st then -- steam: white-blue, bright and fresh, then thin
                                local b = 0.88 + 0.1 * n
                                batch:setColor(b, b + 0.03, 1, (0.85 - 0.7 * age) * (0.85 + 0.15 * n))
                            else -- smoke: grey-brown fresh (sooty) to light grey, thinning
                                local g = 0.4 + 0.25 * age + 0.07 * n
                                batch:setColor(g * 1.05, g, g * 0.92, (0.85 - 0.7 * age) * (0.85 + 0.15 * n))
                            end
                            batch:add(quadCache.cell, x*Cell.SIZE, y*Cell.SIZE, 0, Cell.SIZE, Cell.SIZE)
                            visCount = visCount + 1
                            goto continue
                        elseif cellType == FIRE then
                            Renderer.addFlame(batch, glow, cellsRowsAll, x, y, fireCells[y * 65536 + x], fireLife, now)
                            visCount = visCount + 1
                            goto continue
                        elseif cellType == SALT then -- crystal faces, a glint now and then
                            local g = math.sin(now * 1.3 + x * 3.1 + y * 2.7)
                            v = v * (((x * 3 + y * 5) % 4 == 0) and 1.08 or 0.96) + (g > 0.97 and 0.3 or 0)
                        elseif cellType == POWDER then -- coarse grains: dark and grey speckles
                            local h = (x * 7 + y * 13) % 5
                            v = h == 0 and 1.9 or (h == 1 and 1.4 or (h == 2 and 0.7 or 1))
                        elseif cellType == GAS then -- a slow shimmer
                            v = 0.85 + 0.3 * math.sin(now * 2 + x * 0.7 + y * 1.1)
                        elseif cellType == PIPE then -- rivets every few cells, a rust patch here and there
                            v = (x % 6 == 0 or y % 6 == 0) and 1.2 or ((x * 7 + y * 3) % 11 == 0 and 0.75 or 1)
                        elseif cellType == MUD then -- wet glints now and then
                            local g = math.sin(now * 1.7 + x * 2.1 + y * 1.3)
                            v = v * 0.95 + (g > 0.95 and 0.35 or 0)
                        elseif cellType == TURF then -- mown stripes
                            v = (math.floor(x / 4) % 2 == 0) and 1.08 or 0.92
                        elseif cellType == GLASS then -- see-through, a diagonal shine moving across
                            local g = math.sin(now * 1.2 + (x + y) * 0.45)
                            v = 1 + (g > 0.9 and (g - 0.9) * 5 or 0) + ((x + 2 * y) % 7 == 0 and 0.25 or 0)
                        elseif cellType == GOLD or cellType == NUGGET then -- a glint now and then
                            local g = math.sin(now * 3 + x * 1.7 + y * 2.3)
                            if g > 0.92 then v = v + (g - 0.92) * 6 end
                        end
                        batch:setColor(color[1]*v, color[2]*v, color[3]*v, color[4])
                        batch:add(quadCache.cell, x*Cell.SIZE, y*Cell.SIZE, 0, Cell.SIZE, Cell.SIZE)
                        visCount = visCount + 1
                    end
                    ::continue::
                end
            end
        end
        -- Win hole (animated — collected separately)
        local whBucket = level.cellsByType[WIN_HOLE]
        if whBucket then
            for _, cd in pairs(whBucket) do
                if cd.x >= minX and cd.x <= maxX and cd.y >= minY and cd.y <= maxY then
                    table.insert(winHoleCells, {x = cd.x, y = cd.y})
                    visCount = visCount + 1
                end
            end
        end
    else
        -- Fallback: cellsByType not built yet — full grid scan for dynamic cells only
        for y = minY, maxY do
            for x = minX, maxX do
                if level.cells[y] and level.cells[y][x] then
                    local cell     = level.cells[y][x]
                    local cellType = cell.type
                    if cellType == WIN_HOLE then
                        table.insert(winHoleCells, {x = x, y = y})
                    elseif spriteBatches[cellType] and cellType ~= CellTypes.TYPES.STONE
                       and cellType ~= Cell.TYPES.DIRT and cellType ~= CellTypes.TYPES.ICE then
                        local color = COLORS[cellType]
                        spriteBatches[cellType]:setColor(color[1]*cell.colorVariation.r, color[2]*cell.colorVariation.g,
                                                         color[3]*cell.colorVariation.b, color[4])
                        spriteBatches[cellType]:add(quadCache.cell, x*Cell.SIZE, y*Cell.SIZE, 0, Cell.SIZE, Cell.SIZE)
                    end
                end
            end
        end
    end

    -- the flames in their layers, the embers flying off them (into the fire's batch)
    Renderer.drawFlames(spriteBatches[FIRE], glow, cellsRowsAll, now)
    Renderer.updateEmbers(spriteBatches[FIRE], level)

    -- Draw dynamic sprite batches
    love.graphics.setColor(1, 1, 1, 1)
    for _, t in ipairs(dynamicTypes) do
        if spriteBatches[t] then love.graphics.draw(spriteBatches[t]) end
    end
    -- the flames' glow, added over all of it
    if glow and glow:getCount() > 0 then
        love.graphics.setBlendMode("add")
        love.graphics.draw(glow)
        love.graphics.setBlendMode("alpha")
    end

    -- Win hole vortex animation
    Renderer.drawWinHoleBatch(level, winHoleCells, debug)

    -- Flying sand/dirt visual particles
    Renderer.drawVisualSand(level, minX, maxX, minY, maxY, debug)

    -- Debug grid
    if debug then Renderer.drawGrid(minX, maxX, minY, maxY) end

    -- Update perf stats: count total non-empty cells (static + dynamic).
    -- Only needed by the debug panel, and it walks every cell, so skip it otherwise.
    if debug and level.perfStats then
        local total = 0
        if level.cellsByType then
            for _, bucket in pairs(level.cellsByType) do
                for _ in pairs(bucket) do total = total + 1 end
            end
        end
        level.perfStats.visibleCells = total  -- all non-empty cells (canvas hides culling detail)
        level.perfStats.totalCells   = level.width * level.height
    end
end


-- Draw sand cells
function Renderer.drawSandBatch(level, sandBatch, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local sandColor = COLORS[Cell.TYPES.SAND]
    local Debug = require("src.debug")
    
    for _, cellPos in ipairs(sandBatch) do
        -- Get the actual cell from the level
        local cell = level.cells[cellPos.y][cellPos.x]
        
        -- Apply color variation
        love.graphics.setColor(
            sandColor[1] * cell.colorVariation.r,
            sandColor[2] * cell.colorVariation.g,
            sandColor[3] * cell.colorVariation.b,
            sandColor[4]
        )
        love.graphics.rectangle("fill", cellPos.x * Cell.SIZE, cellPos.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        
        -- Draw debug info
        if debug then
            -- If debug mode is on and active cells visualization is enabled, 
            -- show which cells are in active clusters
            if Debug.showActiveCells and cellPos.active then
                -- Draw a small indicator for active cells
                love.graphics.setColor(1, 1, 0, 0.7) -- Yellow for active cells
                love.graphics.rectangle("line", cellPos.x * Cell.SIZE, cellPos.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
            else
                -- Regular debug indicator
                love.graphics.setColor(0, 0, 1, 1) -- Blue
                love.graphics.circle("fill", cellPos.x * Cell.SIZE + Cell.SIZE/2, cellPos.y * Cell.SIZE + Cell.SIZE/2, 2)
            end
        end
    end
end

-- Draw stone cells
function Renderer.drawStoneBatch(level, stoneBatch, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local stoneColor = COLORS[Cell.TYPES.STONE]
    
    for _, cellPos in ipairs(stoneBatch) do
        -- Get the actual cell from the level
        local cell = level.cells[cellPos.y][cellPos.x]
        
        -- Apply color variation
        love.graphics.setColor(
            stoneColor[1] * cell.colorVariation.r,
            stoneColor[2] * cell.colorVariation.g,
            stoneColor[3] * cell.colorVariation.b,
            stoneColor[4]
        )
        love.graphics.rectangle("fill", cellPos.x * Cell.SIZE, cellPos.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        
        -- Draw debug info
        if debug then
            love.graphics.setColor(1, 0, 0, 1) -- Red
            love.graphics.circle("fill", cellPos.x * Cell.SIZE + Cell.SIZE/2, cellPos.y * Cell.SIZE + Cell.SIZE/2, 2)
        end
    end
end

-- Draw water cells
function Renderer.drawWaterBatch(level, waterBatch, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local waterColor = COLORS[Cell.TYPES.WATER]
    local Debug = require("src.debug")
    
    for _, cellPos in ipairs(waterBatch) do
        -- Get the actual cell from the level
        local cell = level.cells[cellPos.y][cellPos.x]
        
        -- Apply color variation
        love.graphics.setColor(
            waterColor[1] * cell.colorVariation.r,
            waterColor[2] * cell.colorVariation.g,
            waterColor[3] * cell.colorVariation.b,
            waterColor[4]
        )
        love.graphics.rectangle("fill", cellPos.x * Cell.SIZE, cellPos.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        
        -- Draw debug info
        if debug then
            -- If debug mode is on and active cells visualization is enabled, 
            -- show which cells are in active clusters
            if Debug.showActiveCells and cellPos.active then
                -- Draw a small indicator for active cells
                love.graphics.setColor(1, 1, 0, 0.7) -- Yellow for active cells
                love.graphics.rectangle("line", cellPos.x * Cell.SIZE, cellPos.y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
            else
                -- Regular debug indicator
                love.graphics.setColor(0, 1, 1, 1) -- Cyan
                love.graphics.circle("fill", cellPos.x * Cell.SIZE + Cell.SIZE/2, cellPos.y * Cell.SIZE + Cell.SIZE/2, 2)
            end
        end
    end
end

-- Draw visual particles (sand and dirt)
function Renderer.drawVisualSand(level, minX, maxX, minY, maxY, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    
    if #level.visualSandCells > 0 then
        for _, cell in ipairs(level.visualSandCells) do
            -- Only draw if within visible area
            if cell.visualX >= minX * Cell.SIZE - Cell.SIZE and 
               cell.visualX <= maxX * Cell.SIZE + Cell.SIZE and
               cell.visualY >= minY * Cell.SIZE - Cell.SIZE and
               cell.visualY <= maxY * Cell.SIZE + Cell.SIZE then
                
                -- Get the correct color based on cell type
                -- (crumbs from boulders carry their own colour and size)
                local color = cell.color or COLORS[cell.type]
                if color then
                    -- Apply color variation and alpha for fade out
                    love.graphics.setColor(
                        color[1] * cell.colorVariation.r, 
                        color[2] * cell.colorVariation.g, 
                        color[3] * cell.colorVariation.b, 
                        cell.alpha or 1.0
                    )
                    local size = cell.size or Cell.SIZE
                    love.graphics.rectangle("fill", cell.visualX, cell.visualY, size, size)
                    
                    -- Draw debug info for visual particles
                    if debug then
                        love.graphics.setColor(1, 0, 0, cell.alpha or 1.0)
                        love.graphics.rectangle("line", cell.visualX, cell.visualY, Cell.SIZE, Cell.SIZE)
                    end
                end
            end
        end
    end
end

-- Draw a single dirt cell (helper for optimized renderer)
function Renderer.drawDirtCell(cell, x, y, cellSize, debug)
    local COLORS = CellTypes.COLORS
    local dirtColor = COLORS[require("cell").TYPES.DIRT]
    local grassColor = {0.2, 0.7, 0.2, 1}
    
    -- Choose color based on whether this cell has grass
    local color = cell.hasGrass and grassColor or dirtColor
    
    -- Apply color variation
    love.graphics.setColor(
        color[1] * cell.colorVariation.r,
        color[2] * cell.colorVariation.g,
        color[3] * cell.colorVariation.b,
        color[4]
    )
    love.graphics.rectangle("fill", x * cellSize, y * cellSize, cellSize, cellSize)
end

-- Draw dirt cells
function Renderer.drawDirtBatch(level, dirtBatch, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local dirtColor = COLORS[Cell.TYPES.DIRT]
    -- Define grass color (green)
    local grassColor = {0.2, 0.7, 0.2, 1}
    local Debug = require("src.debug")
    
    for _, cellPos in ipairs(dirtBatch) do
        -- Get the actual cell from the level
        local cell = level.cells[cellPos.y][cellPos.x]
        local x, y = cellPos.x, cellPos.y
        
        -- Choose color based on whether this cell has grass (set during level initialization)
        local color = cell.hasGrass and grassColor or dirtColor
        
        -- Apply color variation
        love.graphics.setColor(
            color[1] * cell.colorVariation.r,
            color[2] * cell.colorVariation.g,
            color[3] * cell.colorVariation.b,
            color[4]
        )
        love.graphics.rectangle("fill", x * Cell.SIZE, y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        
        -- Draw debug info
        if debug then
            -- If debug mode is on and active cells visualization is enabled, 
            -- show which cells are in active clusters
            if Debug.showActiveCells and cellPos.active then
                -- Draw a small indicator for active cells
                love.graphics.setColor(1, 1, 0, 0.7) -- Yellow for active cells
                love.graphics.rectangle("line", x * Cell.SIZE, y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
            else
                -- Regular debug indicator
                love.graphics.setColor(0.8, 0.4, 0, 1) -- Orange
                love.graphics.circle("fill", x * Cell.SIZE + Cell.SIZE/2, y * Cell.SIZE + Cell.SIZE/2, 2)
            end
        end
    end
end

-- Fire, in steps of colour like the rest of the pixel art: white-yellow
-- deep in a flame, yellow, orange, red at the tips, dark red dying
local FLAME = {
    { 1.00, 0.96, 0.72 }, { 1.00, 0.82, 0.26 }, { 1.00, 0.56, 0.12 }, { 0.92, 0.30, 0.07 }, { 0.62, 0.14, 0.05 },
}
local function flameColor(heat)
    if heat >= 0.85 then return FLAME[1] elseif heat >= 0.65 then return FLAME[2]
    elseif heat >= 0.45 then return FLAME[3] elseif heat >= 0.28 then return FLAME[4] end
    return FLAME[5]
end
Renderer.flameColor = flameColor

Renderer.embers = {}
Renderer.EMBERS_MAX = 120
Renderer.EMBER_CHANCE = 0.02  -- per flame tip and frame

-- The fire on screen, drawn in layers over all its cells (so a fire of
-- many cells is one mass of flame, not a grid of squares): first every
-- cell's red outer flame (bigger than the cell: they run together), then
-- the orange, then the yellow-white core where the fire is deep and young;
-- tongues licking up off the cells at a flame's top, flickering. A soft
-- glow round it (added), now and then an ember off a tip.
Renderer.flames = {}
function Renderer.addFlame(batch, glow, rows, x, y, fc, life, now)
    local L = Renderer.flames
    L[#L + 1] = x; L[#L + 1] = y; L[#L + 1] = fc and math.max(0, math.min(1, fc.lifetime / life)) or 0.5
end

local function snap(v) return math.floor(v / 2 + 0.5) * 2 end
function Renderer.drawFlames(batch, glow, rows, now)
    local L = Renderer.flames
    local n = #L
    if n == 0 or not batch then return end
    local CS = 10
    local FIRE = CellTypes.TYPES.FIRE
    local q = quadCache.cell
    -- per cell: its heat, flicker, sway, top or not (computed once)
    local info = Renderer.flameInfo or {}
    Renderer.flameInfo = info
    local k = 0
    for i = 1, n, 3 do
        local x, y, young = L[i], L[i + 1], L[i + 2]
        local r1 = rows[y - 1]
        local up = r1 and r1[x] and r1[x].type == FIRE
        local r2 = up and rows[y - 2]
        local up2 = r2 and r2[x] and r2[x].type == FIRE
        local rd = rows[y + 1]
        local down = rd and rd[x] and rd[x].type == FIRE
        local f = math.sin(now * 11 + x * 1.7 + y * 0.9) * 0.5 + math.sin(now * 7.3 - x * 0.6 + y * 2.1) * 0.5
        local heat = ((up2 and 1 or (up and 0.8 or 0.55)) + (down and 0.1 or 0)) * (0.5 + 0.5 * young) + 0.1 * f
        local sway = math.sin(now * 5 + x * 0.8 + y * 0.3) * 2
        k = k + 1
        local e = info[k] or {}
        info[k] = e
        e.x, e.y, e.f, e.heat, e.sway, e.top, e.young, e.down = x * CS + CS / 2, (y + 1) * CS, f, heat, sway, not up, young, down
    end
    -- 1. the outer flame: red (dark red when it's dying)
    for i = 1, k do
        local e = info[i]
        local c = flameColor(math.min(0.4, e.heat - 0.2))
        batch:setColor(c[1], c[2], c[3], 0.9)
        local w, h = 14, 12 + 4 * e.f
        batch:add(q, snap(e.x - w / 2 + e.sway), snap(e.y - h), 0, w, snap(h))
        if e.top then -- a tongue licking up off it, narrowing
            local t1 = 6 + 4 * (math.sin(now * 13 + e.x * 0.23) * 0.5 + 0.5)
            local t2 = 4 + 6 * (math.sin(now * 9.1 - e.x * 0.11 + e.y) * 0.5 + 0.5)
            local tx = e.x + e.sway * 1.5
            batch:add(q, snap(tx - 3), snap(e.y - h - t1), 0, 6, snap(t1))
            batch:add(q, snap(tx - 1 + e.sway), snap(e.y - h - t1 - t2), 0, 2, snap(t2))
        end
    end
    -- 2. the orange
    for i = 1, k do
        local e = info[i]
        if e.heat > 0.35 then
            local c = flameColor(math.min(0.6, e.heat))
            batch:setColor(c[1], c[2], c[3], 1)
            local w, h = 10, 10 + 3 * e.f
            if e.down or not e.top then h = CS + 4 end -- (inside a flame: no gaps between the cells)
            batch:add(q, snap(e.x - w / 2 + e.sway * 0.6), snap(e.y - h + (e.down and 2 or 0)), 0, w, snap(h))
            if e.top then batch:add(q, snap(e.x - 2 + e.sway), snap(e.y - h - 4), 0, 4, 4) end
        end
    end
    -- 3. the core: yellow, white-yellow deep in a young fire
    for i = 1, k do
        local e = info[i]
        if e.heat > 0.55 then
            local c = flameColor(e.heat + 0.15)
            batch:setColor(c[1], c[2], c[3], 1)
            local w, h = 6, 6 + 2 * e.f
            if e.down and not e.top then h = CS + 2 end
            batch:add(q, snap(e.x - w / 2 + e.sway * 0.3), snap(e.y - h + (e.down and 1 or -1)), 0, w, snap(h))
        end
    end
    -- the glow and the embers
    local G = Renderer.fireGlowSize
    local E = Renderer.embers
    for i = 1, k do
        local e = info[i]
        if glow and i % 2 == 1 then
            local s = 50 / G
            glow:setColor(1, 0.42, 0.1, 0.10 + 0.03 * e.f)
            glow:add(e.x - 25, e.y - 30, 0, s, s)
        end
        if e.top and #E < Renderer.EMBERS_MAX and math.random() < Renderer.EMBER_CHANCE then
            local Lf = 0.6 + math.random() * 0.9
            E[#E + 1] = { x = e.x + math.random(-5, 5), y = e.y - 14, vx = (math.random() - 0.5) * 30,
                          vy = -(40 + math.random() * 50), life = Lf, full = Lf, ph = math.random() * 6 }
        end
    end
    for i = n, 1, -1 do L[i] = nil end
end

-- The embers: up they go, wavering, yellow to red, and out
function Renderer.updateEmbers(batch, level)
    local E = Renderer.embers
    if #E == 0 or not batch then return end
    if Renderer.embersLevel ~= level then Renderer.embersLevel = level; for i = #E, 1, -1 do E[i] = nil end; return end
    local dt = math.min(0.05, love.timer.getDelta())
    local now = love.timer.getTime()
    local k = 1
    for i = 1, #E do
        local e = E[i]
        e.life = e.life - dt
        if e.life > 0 then
            e.x = e.x + (e.vx + math.sin(now * 5 + e.ph) * 14) * dt
            e.y = e.y + e.vy * dt
            local c = flameColor(0.3 + 0.7 * e.life / e.full)
            batch:setColor(c[1], c[2], c[3], math.min(1, e.life * 2))
            batch:add(quadCache.cell, math.floor(e.x / 2) * 2, math.floor(e.y / 2) * 2, 0, 2, 2)
            E[k] = e; k = k + 1
        end
    end
    for i = #E, k, -1 do E[i] = nil end
end

-- Draw fire cells with simple animated effect
function Renderer.drawFireBatch(level, fireBatch, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local fireColor = COLORS[CellTypes.TYPES.FIRE]
    
    for _, cellPos in ipairs(fireBatch) do
        -- Get the actual cell from the level
        local cell = level.cells[cellPos.y][cellPos.x]
        local x, y = cellPos.x, cellPos.y
        
        -- Apply color variation and simple animation
        local time = love.timer.getTime()
        local flicker = math.sin(time * 10 + x * 0.5 + y * 0.7) * 0.2 + 0.8 -- Flickering effect
        
        love.graphics.setColor(
            fireColor[1] * cell.colorVariation.r * flicker,
            fireColor[2] * cell.colorVariation.g * flicker,
            fireColor[3] * cell.colorVariation.b * flicker,
            fireColor[4]
        )
        
        -- Draw main fire cell
        love.graphics.rectangle("fill", x * Cell.SIZE, y * Cell.SIZE, Cell.SIZE, Cell.SIZE)
        
        -- Draw debug info
        if debug then
            love.graphics.setColor(1, 0.5, 0, 1) -- Orange
            love.graphics.circle("fill", x * Cell.SIZE + Cell.SIZE/2, y * Cell.SIZE + Cell.SIZE/2, 2)
        end
    end
end

-- Draw smoke cells with simple rising effect
function Renderer.drawSmokeBatch(level, smokeBatch, debug)
    local Cell = require("cell")
    local COLORS = CellTypes.COLORS
    local smokeColor = COLORS[CellTypes.TYPES.SMOKE]
    
    for _, cellPos in ipairs(smokeBatch) do
        -- Get the actual cell from the level
        local cell = level.cells[cellPos.y][cellPos.x]
        local x, y = cellPos.x, cellPos.y
        
        -- Check if this is steam (from Fire.steamCells) or regular smoke
        local isInSteamTable = Fire and Fire.steamCells and Fire.steamCells[Fire.key(x, y)]
        
        -- Apply color variation and animation
        local time = love.timer.getTime()
        local drift = math.sin(time * 2 + x * 0.3 + y * 0.5) * 0.1 -- Slow drifting effect
        
        -- Determine if this is steam or smoke for coloring
        if isInSteamTable then
            -- Steam is more white/blue tinted
            love.graphics.setColor(0.9, 0.9, 1.0, 0.7)
        else
            -- Regular smoke is gray
            love.graphics.setColor(
                smokeColor[1] * cell.colorVariation.r,
                smokeColor[2] * cell.colorVariation.g,
                smokeColor[3] * cell.colorVariation.b,
                smokeColor[4] * (0.8 + drift) -- Varying opacity
            )
        end
        
        -- Draw smoke with slight offset for drifting effect
        love.graphics.rectangle(
            "fill", 
            x * Cell.SIZE + drift * Cell.SIZE, 
            y * Cell.SIZE, 
            Cell.SIZE, 
            Cell.SIZE
        )
        
        -- Draw debug info
        if debug then
            love.graphics.setColor(0.7, 0.7, 0.7, 1) -- Light gray
            love.graphics.circle("fill", x * Cell.SIZE + Cell.SIZE/2, y * Cell.SIZE + Cell.SIZE/2, 2)
        end
    end
end

local drawPortal

-- Draw the portals: orbiting purple pixel-art cells, like moths around a
-- flame. A level may have more than one (the first level of a run: one each
-- way): the portal cells on screen are grouped (src/portals.lua), each group
-- its own vortex
function Renderer.drawWinHoleBatch(level, winHoleBatch, debug)
    if not winHoleBatch or #winHoleBatch == 0 then
        orbitSets = {}
        return
    end
    local groups = require("src.portals").group(winHoleBatch)
    -- (the ball goes into one: edge-detected once for all of them)
    local ballJustWon = currentBall and currentBall.hasWon and not prevBallHasWon
    prevBallHasWon    = (currentBall and currentBall.hasWon) or false
    local sets = {}
    for _, cells in ipairs(groups) do drawPortal(cells, sets, ballJustWon) end
    orbitSets = sets
end

drawPortal = function(winHoleBatch, sets, ballJustWon)
    local Cell = require("cell")
    local dt   = love.timer.getDelta()
    local time = love.timer.getTime()
    local CS   = Cell.SIZE  -- 10 px

    -- Centroid of the physical hole cells (world pixels)
    local sumX, sumY = 0, 0
    for _, p in ipairs(winHoleBatch) do
        sumX = sumX + p.x
        sumY = sumY + p.y
    end
    local n       = #winHoleBatch
    local centerX = (sumX / n + 0.5) * CS
    local centerY = (sumY / n + 0.5) * CS
    local snapKey = math.floor(centerX) .. "," .. math.floor(centerY)

    -- (Re-)initialise particles when hole appears or level changes
    local orbitParticles = orbitSets[snapKey]
    sets[snapKey] = orbitParticles
    if not orbitParticles then
        orbitParticles  = {}
        sets[snapKey] = orbitParticles
        local TOTAL = 42
        for i = 1, TOTAL do
            -- bias radius toward center: t^1.8 gives high density near 0
            local t          = math.random() ^ 1.8
            local baseRadius = 8 + t * 58
            -- inner particles orbit faster (Kepler-like: faster near centre)
            local clockwise  = (math.random() < 0.25) and -1 or 1
            local speedFactor = 1.0 + (1.0 - t) * 2.0
    table.insert(orbitParticles, {
                angle        = math.random() * math.pi * 2,
                angSpeed     = clockwise * (0.4 + math.random() * 1.6) * speedFactor,
                baseRadius   = baseRadius,
                wobbleAmp    = 2  + t * 16,
                wobbleFreq   = 0.8 + math.random() * 2.5,
                wobbleOff    = math.random() * math.pi * 2,
                stutterAcc   = 0,
                stutterTimer = math.random() * 2.0,
                driftAmp     = 1 + t * 9,
                driftFreq    = 0.4 + math.random() * 1.2,
                driftOff     = math.random() * math.pi * 2,
                col          = ORBIT_COLORS[math.random(#ORBIT_COLORS)],
                pulseFreq    = 2.0 + math.random() * 4.0,
                pulseOff     = math.random() * math.pi * 2,
                scatterRadius = 0,   -- extra outward push on ball impact
                scatterDecay  = 2.5 + math.random() * 2.0,  -- how fast scatter fades (per-particle variation)
            })
        end
    end

    -- Draw the gravity-centre: tiny dark void so the eye has a target
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill",
        math.floor(centerX/CS)*CS - CS,
        math.floor(centerY/CS)*CS - CS,
        CS * 2, CS * 2)
    -- Faint purple glint at centre, slow pulse
    local glint = math.sin(time * 1.8) * 0.5 + 0.5
    love.graphics.setColor(0.6, 0.0, 0.9, 0.35 + glint * 0.35)
    love.graphics.rectangle("fill",
        math.floor(centerX/CS)*CS,
        math.floor(centerY/CS)*CS,
        CS, CS)

    -- Win-spiral progress: 0 when idle, 0→1 as ball animates into the hole
    local winProg = 0
    -- (the portal the ball went into: the one nearest where it falls to)
    local into = currentBall and currentBall.hasWon and (not currentBall.winHoleCenterX
        or (math.abs(currentBall.winHoleCenterX - centerX) < 120 and math.abs((currentBall.winHoleCenterY or centerY) - centerY) < 120))
    ballJustWon = ballJustWon and into
    if into and
       currentBall.winAnimTimer and currentBall.winAnimDuration then
        winProg = math.min(currentBall.winAnimTimer / currentBall.winAnimDuration, 1.0)
    end

    -- The exact frame the ball enters the hole → apply scatter impulse
    if ballJustWon then
        local es = (currentBall and currentBall.winEntrySpeed) or 0
        -- Power curve: gentle tap barely reacts, hard shot strongly reacts
        -- es=50→1px, es=100→4px, es=200→11px, es=300→21px, es=500→45px
        local scatterStrength = math.min(es, 500) ^ 1.5 * 0.004
        for _, p in ipairs(orbitParticles) do
            -- Each particle gets a slightly different kick (inner ones react more)
            local innerFactor = 1.0 + (1.0 - p.baseRadius / 66) * 0.6
            p.scatterRadius = scatterStrength * innerFactor * (0.6 + math.random() * 0.8)
        end
    end

    -- Particles start spiraling in only after ball is 30% through its own animation
    local SPIRAL_DELAY = 0.30
    local delayedProg  = winProg > SPIRAL_DELAY
        and math.min((winProg - SPIRAL_DELAY) / (1.0 - SPIRAL_DELAY), 1.0)
        or  0.0

    -- Update & draw each orbiting cell
    for _, p in ipairs(orbitParticles) do
        -- Stutter kick every few seconds (suppressed during win spiral)
        if winProg == 0 then
            p.stutterTimer = p.stutterTimer - dt
            if p.stutterTimer <= 0 then
                p.stutterAcc   = (math.random() - 0.5) * 6.0
                p.stutterTimer = 1.2 + math.random() * 3.0
            end
            p.stutterAcc = p.stutterAcc * (1 - dt * 8)
        else
            p.stutterAcc = 0
        end

        -- Decay scatter impulse
        if p.scatterRadius > 0.1 then
            p.scatterRadius = p.scatterRadius * (1 - p.scatterDecay * dt)
        else
            p.scatterRadius = 0
        end

        -- During win: radius shrinks to zero using delayedProg (30% lag behind ball)
        local radFrac = delayedProg > 0
            and math.max(0.0, 1.0 - delayedProg ^ 0.75)
            or  1.0
        local effectiveBase = p.baseRadius * radFrac

        -- Angular speed: Kepler-like, faster as radius shrinks
        local speedMult = delayedProg > 0
            and (p.baseRadius / math.max(effectiveBase, 2))
            or  1.0
        p.angle = p.angle + (p.angSpeed + p.stutterAcc) * speedMult * dt

        -- Wobble amplitude also shrinks to zero during win
        local wobble = math.sin(time * p.wobbleFreq + p.wobbleOff)
                       * p.wobbleAmp * radFrac
        local r = effectiveBase + wobble + p.scatterRadius

        -- Perpendicular drift (also shrinks)
        local drift     = math.sin(time * p.driftFreq + p.driftOff)
                          * p.driftAmp * radFrac
        local perpAngle = p.angle + math.pi * 0.5

        local wx = centerX + math.cos(p.angle) * r + math.cos(perpAngle) * drift
        local wy = centerY + math.sin(p.angle) * r + math.sin(perpAngle) * drift

        -- Snap to game pixel grid (cell-aligned like every other block)
        local sx = math.floor(wx / CS) * CS
        local sy = math.floor(wy / CS) * CS

        local pulse  = math.sin(time * p.pulseFreq + p.pulseOff) * 0.5 + 0.5
        local bright = 0.55 + pulse * 0.45
        -- Fade out in the final 30% of win animation (mapped to delayedProg)
        local alpha  = delayedProg > 0.70
            and (1.0 - (delayedProg - 0.70) / 0.30)
            or  1.0

        love.graphics.setColor(
            p.col[1] * bright,
            p.col[2] * bright,
            p.col[3] * bright,
            alpha)
        love.graphics.rectangle("fill", sx, sy, CS, CS)
    end

    -- Pixelated rotating ring just outside the orbiting cloud
    -- Two rings: outer slow clockwise, inner faster counter-clockwise
    local ringAlpha = delayedProg > 0.60
        and (1.0 - (delayedProg - 0.60) / 0.40)
        or  1.0
    local ringScale = delayedProg > 0
        and math.max(0.0, 1.0 - delayedProg ^ 0.75)
        or  1.0

    local rings = {
        { radius = 82,  speed =  0.28, dots = 20, r = 0.50, g = 0.00, b = 0.72, a = 0.55 },
        { radius = 96,  speed = -0.18, dots = 14, r = 0.70, g = 0.10, b = 0.95, a = 0.35 },
    }
    for _, ring in ipairs(rings) do
        local ringRot = time * ring.speed
        local ringR   = ring.radius * ringScale
        local seen    = {}  -- deduplicate snapped positions
        for i = 0, ring.dots - 1 do
            local a = ringRot + (i / ring.dots) * math.pi * 2
            local wx = centerX + math.cos(a) * ringR
            local wy = centerY + math.sin(a) * ringR
            local sx = math.floor(wx / CS) * CS
            local sy = math.floor(wy / CS) * CS
            local key = sx .. "," .. sy
            if not seen[key] then
                seen[key] = true
                -- Individual dot brightness: slow twinkle
                local twinkle = math.sin(time * 3.0 + i * 1.3) * 0.5 + 0.5
                local b = 0.30 + twinkle * 0.55
                love.graphics.setColor(ring.r * b, ring.g * b, ring.b * b,
                                       ring.a * ringAlpha)
                love.graphics.rectangle("fill", sx, sy, CS, CS)
            end
        end
    end
end

-- Draw grid lines
function Renderer.drawGrid(minX, maxX, minY, maxY)
    local Cell = require("cell")
    
    love.graphics.setColor(0.5, 0.5, 0.5, 0.3)
    for x = minX, maxX + 1 do
        love.graphics.line(x * Cell.SIZE, minY * Cell.SIZE, x * Cell.SIZE, (maxY + 1) * Cell.SIZE)
    end
    for y = minY, maxY + 1 do
        love.graphics.line(minX * Cell.SIZE, y * Cell.SIZE, (maxX + 1) * Cell.SIZE, y * Cell.SIZE)
    end
end

return Renderer
