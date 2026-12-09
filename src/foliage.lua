-- src/foliage.lua - Grass tufts on grassy ground and roots / moss hanging from
-- earthy ceilings. Decoration only: the ball goes through it (it only leans
-- away when the ball passes). Drawn in "pixels" of half a cell, like the
-- rest of the world.
--
-- Baked: the level is cut into tiles TW x TH cells, each a SpriteBatch of
-- its pixels, built when it first comes on screen and drawn in one call. A
-- tile is built again only when something grass cares about changes in it
-- (Foliage.cellChanged: earth dug or laid, the air over it filled or opened;
-- Foliage.touch: burnt) - water or sand running over the grass doesn't. Only
-- the top pixel of a blade moves (it sways now and then, it leans away from
-- the ball): that sprite is moved in place when its lean changes.

local CellTypes = require("src.cell_types")

local Foliage = {}

local CS = CellTypes.SIZE
local P = CS / 2 -- one decoration pixel
local T = CellTypes.TYPES
local TW, TH = 8, 16 -- a tile, in cells

local GREENS = { { 0.18, 0.62, 0.2 }, { 0.25, 0.72, 0.22 }, { 0.32, 0.8, 0.28 }, { 0.15, 0.5, 0.18 } }
local FLOWERS = { { 1, 0.85, 0.3 }, { 0.95, 0.45, 0.6 }, { 0.6, 0.7, 1 } }
local ROOTS = { { 0.42, 0.28, 0.14 }, { 0.35, 0.5, 0.22 }, { 0.3, 0.42, 0.2 } }

local BUSH = { { 0.12, 0.42, 0.16 }, { 0.17, 0.52, 0.2 }, { 0.24, 0.62, 0.24 } }
local BERRIES = { { 0.85, 0.2, 0.25 }, { 0.95, 0.75, 0.25 }, { 0.6, 0.35, 0.85 } }
local STALK = { 0.55, 0.62, 0.3 }
local SEED = { 0.85, 0.75, 0.4 }

local cache = { level = nil, tiles = nil }
local pixel -- a 1x1 white image every sprite is drawn from

local function hash(x, y, k)
    local h = math.sin(x * 12.9898 + y * 78.233 + k * 37.719) * 43758.5453
    return h - math.floor(h)
end

-- A lush level (level.lush: the first level of a run, behind the menu) grows
-- it thicker and taller, on the fairway too, with more flowers, tall stalks
-- with seed heads and small bushes with berries.
local function grows(t, lush) return t == T.DIRT or (lush and t == T.TURF) end
local GROUND = { [T.DIRT] = true, [T.TURF] = true }
-- what grass grows up into and roots hang down into (under water it still shows)
local OPEN = { [T.EMPTY] = true, [T.WATER] = true, [T.SPRAY_WATER] = true, [T.SMOKE] = true, [T.FIRE] = true,
               [T.GAS] = true, [T.VISUAL_SAND] = true, [T.VISUAL_DIRT] = true }

local WET = { [T.WATER] = true, [T.SPRAY_WATER] = true }
local UNDERWATER = { 0.12, 0.38, 0.48 } -- (grass under water: towards the water's blue-green)
Foliage.WET_REBUILD = 0.5 -- s: water coming or going over grass rebuilds its tile at most this often

local function key(level, tx, ty) return ty * 4096 + tx end
local function mark(level, x, y)
    if y < 0 or y >= level.height then return end
    level.foliageDirty[key(level, math.floor(x / TW), math.floor(y / TH))] = true
end

-- A cell changed (level.lua setCellType): the tiles whose grass or roots
-- it touches are built again on the next draw - only if it was or became
-- earth, or the open space over / under earth was filled or opened
function Foliage.cellChanged(level, x, y, old, new)
    if not level.foliageDirty then return end
    if GROUND[old] == GROUND[new] and OPEN[old] == OPEN[new] then
        -- water came or went right over grass: its colour changes (not at once:
        -- water running over it would rebuild the tile every frame)
        if WET[old] ~= WET[new] and y + 1 < level.height and GROUND[level.cells[y + 1][x].type] then
            level.foliageWet[key(level, math.floor(x / TW), math.floor((y + 1) / TH))] = true
        end
        return
    end
    mark(level, x, y)
    mark(level, x, y - 1)
    mark(level, x, y + 1)
end

-- The grass on (x, y) burnt (src/fire.lua burnGrass)
function Foliage.touch(level, x, y)
    if level.foliageDirty then mark(level, x, y or 0) end
end

-- Build a tile: the blades (with the sprite ids of their moving top pixel),
-- roots and bushes growing from its cells
local function buildTile(level, tx, ty, tile)
    local lush = level.lush
    local frost = (level.temperature or 15) < 0
    local tuft, blade, tall, bloom = 0.7, 0.75, 3, 0.06
    if lush then tuft, blade, tall, bloom = 0.8, 0.8, 4, 0.1 end
    local cells = level.cells
    local x0, x1 = tx * TW, math.min(level.width - 1, tx * TW + TW - 1)
    local y0, y1 = math.max(1, ty * TH), math.min(level.height - 2, ty * TH + TH - 1)
    -- (straight into the batch: it grows as needed)
    local batch = tile.batch
    if batch then batch:clear() else batch = love.graphics.newSpriteBatch(pixel, 256, "dynamic") end
    local movers, n = {}, 0
    local function put(px, py, c)
        n = n + 1
        batch:setColor(c[1], c[2], c[3], 1)
        return batch:add(px, py, 0, P, P)
    end
    local function tint(c)
        if frost then return { c[1] * 0.35 + 0.55, c[2] * 0.35 + 0.6, c[3] * 0.35 + 0.65 } end
        return c
    end
    for y = y0, y1 do
        local row, above, below = cells[y], cells[y - 1], cells[y + 1]
        for x = x0, x1 do
            local cell = row[x]
            if grows(cell.type, lush) and not cell.burnt then
                local gy = y * CS
                if OPEN[above[x].type] and hash(x, y, 1) < tuft then
                    -- 1-3 blades in the two pixel columns of the cell (lush: taller)
                    for col = 0, 1 do
                        if hash(x, y, 2 + col) < blade then
                            local stalk = lush and hash(x, y, 30 + col) < 0.04
                            local h = stalk and (6 + math.floor(hash(x, y, 32) * 3)) or (1 + math.floor(hash(x, y, 4 + col) * tall))
                            local color = tint(stalk and STALK or GREENS[1 + math.floor(hash(x, y, 6 + col) * #GREENS)])
                            local flower = (stalk and SEED)
                                or (hash(x, y, 8 + col) < bloom and FLOWERS[1 + math.floor(hash(x, y, 9) * #FLOWERS)]) or nil
                            if WET[above[x].type] then
                                -- under water: darker, blue-green, no flowers
                                color = { color[1] * 0.45 + UNDERWATER[1] * 0.55, color[2] * 0.45 + UNDERWATER[2] * 0.55,
                                          color[3] * 0.45 + UNDERWATER[3] * 0.55 }
                                flower = nil
                            end
                            local px = x * CS + col * P
                            for k = 1, h - 1 do put(px, gy - k * P, color) end
                            local top = put(px, gy - h * P, color)
                            local bloomId = flower and put(px, gy - (h + 1) * P, flower) or nil
                            if h > 1 or flower then
                                movers[#movers + 1] = {
                                    px = px, gy = gy, h = h, top = top, flower = bloomId,
                                    sway = hash(x, y, 20) < 0.3, phase = x * 0.4, lean = 0,
                                    color = color, bloom = flower,
                                }
                            end
                        end
                    end
                    -- a bush now and then where the ground runs flat
                    if lush and hash(x, y, 40) < 0.03 and row[x + 1] and grows(row[x + 1].type, lush)
                       and OPEN[above[x + 1].type] then
                        local w = 3 + math.floor(hash(x, y, 41) * 3) -- 3-5 pixels
                        local hh = 2 + math.floor(hash(x, y, 42) * 2)
                        for i = 0, w - 1 do
                            local edge = (i == 0 or i == w - 1)
                            for j = 1, edge and hh - 1 or hh do
                                local c = BUSH[1 + math.floor(hash(x + i, y + j, 43) * #BUSH)]
                                if j == hh and not edge then c = BUSH[3] end -- (lit from above)
                                put(x * CS + i * P, gy - j * P, tint(c))
                            end
                            if not edge and hash(x + i, y, 44) < 0.3 then
                                put(x * CS + i * P, gy - (hh - 1) * P, BERRIES[1 + math.floor(hash(x, y, 45) * #BERRIES)])
                            end
                        end
                    end
                elseif below and OPEN[below[x].type] and hash(x, y, 11) < 0.25 then
                    -- a root hanging from an earthy ceiling, wiggling a pixel halfway down
                    local c = ROOTS[1 + math.floor(hash(x, y, 14) * #ROOTS)]
                    local px = x * CS + math.floor(hash(x, y, 12) * 2) * P
                    local len = 1 + math.floor(hash(x, y, 13) * 4)
                    for k = 0, len - 1 do
                        local off = (k >= 2 and hash(x, y, 15) < 0.5) and P or 0
                        local f = 1 - k * 0.08
                        put(px + off, (y + 1) * CS + k * P, { c[1] * f, c[2] * f, c[3] * f })
                    end
                end
            end
        end
    end
    tile.batch = batch
    tile.empty = n == 0
    tile.movers = movers
end

-- Move a blade's top pixel (and its flower) to a lean
local function setLean(batch, m, lean)
    m.lean = lean
    local off = m.h > 1 and lean or 0
    batch:setColor(m.color[1], m.color[2], m.color[3], 1)
    batch:set(m.top, m.px + off, m.gy - m.h * P, 0, P, P)
    if m.flower then
        batch:setColor(m.bloom[1], m.bloom[2], m.bloom[3], 1)
        batch:set(m.flower, m.px + off, m.gy - (m.h + 1) * P, 0, P, P)
    end
end

-- World space, after the terrain, before the ball
function Foliage.draw(level, ball)
    if not level or not level.cells then return end
    if not pixel then
        local data = love.image.newImageData(1, 1)
        data:setPixel(0, 0, 1, 1, 1, 1)
        pixel = love.graphics.newImage(data)
    end
    if cache.level ~= level then
        cache.level, cache.tiles = level, {}
        level.foliageDirty, level.foliageWet = {}, {}
    end
    local tiles, dirty, wet = cache.tiles, level.foliageDirty, level.foliageWet
    -- the tiles on screen (a tile row more above: blades and stalks grow up
    -- out of their tile, roots hang down out of it)
    local x0, y0 = love.graphics.inverseTransformPoint(0, 0)
    local x1, y1 = love.graphics.inverseTransformPoint(love.graphics.getWidth(), love.graphics.getHeight())
    local tx0 = math.max(0, math.floor(x0 / CS / TW))
    local tx1 = math.min(math.floor((level.width - 1) / TW), math.floor(x1 / CS / TW))
    local ty0 = math.max(0, math.floor(y0 / CS / TH) - 1)
    local ty1 = math.min(math.floor((level.height - 1) / TH), math.floor(y1 / CS / TH) + 1)
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    local t = love.timer.getTime()
    local Perf = require("src.perf")
    love.graphics.setColor(1, 1, 1, 1)
    for ty = ty0, ty1 do
        for tx = tx0, tx1 do
            local k = key(level, tx, ty)
            local tile = tiles[k]
            if wet[k] and tile and not dirty[k] and t - (tile.builtAt or 0) >= Foliage.WET_REBUILD then
                dirty[k], wet[k] = true, nil
            end
            if not tile or dirty[k] then
                tile = tile or {}
                tiles[k] = tile
                dirty[k], wet[k] = nil, nil
                tile.builtAt = t
                local t0 = Perf.now()
                buildTile(level, tx, ty, tile)
                Perf.add("draw.foliageBuild", t0)
                Perf.count("foliageBuilt", 1)
            end
            local batch = tile.batch
            if batch and not tile.empty then
                -- the top pixel leans away from a ball close by, and sways now and then
                local near = bx and math.abs(bx - (tx + 0.5) * TW * CS) < TW * CS and math.abs(by - (ty + 0.5) * TH * CS) < TH * CS
                for _, m in ipairs(tile.movers) do
                    local lean = 0
                    if near and math.abs(bx - m.px) < 18 and by < m.gy and m.gy - by < 30 then
                        lean = bx < m.px + P / 2 and P or -P
                    elseif m.sway and math.sin(t * 1.3 + m.phase) > 0.85 then
                        lean = P
                    end
                    if lean ~= m.lean then setLean(batch, m, lean) end
                end
                love.graphics.draw(batch)
            end
        end
    end
end

return Foliage
