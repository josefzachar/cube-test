-- src/foliage.lua - Grass tufts on grassy ground and roots / moss hanging from
-- earthy ceilings. Decoration only: the ball goes through it (it only leans
-- away when the ball passes). Drawn in "pixels" of half a cell, like the
-- rest of the world.
--
-- Baked: the level is cut into strips STRIP cells wide (full height), each a
-- SpriteBatch of its pixels, built once and drawn in one call. A strip is
-- built again when a cell in it changes (Foliage.touch: dug, burnt, blown
-- away). Only the top pixel of a blade moves (it sways now and then, it leans
-- away from the ball): that sprite is moved in place when its lean changes.

local CellTypes = require("src.cell_types")

local Foliage = {}

local CS = CellTypes.SIZE
local P = CS / 2 -- one decoration pixel
local T = CellTypes.TYPES
local STRIP = 8
Foliage.STRIP = STRIP

local GREENS = { { 0.18, 0.62, 0.2 }, { 0.25, 0.72, 0.22 }, { 0.32, 0.8, 0.28 }, { 0.15, 0.5, 0.18 } }
local FLOWERS = { { 1, 0.85, 0.3 }, { 0.95, 0.45, 0.6 }, { 0.6, 0.7, 1 } }
local ROOTS = { { 0.42, 0.28, 0.14 }, { 0.35, 0.5, 0.22 }, { 0.3, 0.42, 0.2 } }

local BUSH = { { 0.12, 0.42, 0.16 }, { 0.17, 0.52, 0.2 }, { 0.24, 0.62, 0.24 } }
local BERRIES = { { 0.85, 0.2, 0.25 }, { 0.95, 0.75, 0.25 }, { 0.6, 0.35, 0.85 } }
local STALK = { 0.55, 0.62, 0.3 }
local SEED = { 0.85, 0.75, 0.4 }

local cache = { level = nil, strips = nil }
local pixel -- a 1x1 white image every sprite is drawn from

local function hash(x, y, k)
    local h = math.sin(x * 12.9898 + y * 78.233 + k * 37.719) * 43758.5453
    return h - math.floor(h)
end

-- A lush level (level.lush: the first level of a run, behind the menu) grows
-- it thicker and taller, on the fairway too, with more flowers, tall stalks
-- with seed heads and small bushes with berries.
local function grows(t, lush) return t == T.DIRT or (lush and t == T.TURF) end

-- A cell changed at column x: its strip is built again on the next draw
-- (level.lua setCellType, src/fire.lua burnGrass)
function Foliage.touch(level, x)
    local d = level.foliageDirty
    if d then d[math.floor(x / STRIP)] = true end
end

-- Build strip s: the blades (with the sprite ids of their moving top
-- pixel), roots and bushes in columns s*STRIP .. s*STRIP+STRIP-1
local function buildStrip(level, s, strip)
    local lush = level.lush
    local frost = (level.temperature or 15) < 0
    local tuft, blade, tall, bloom = 0.7, 0.75, 3, 0.06
    if lush then tuft, blade, tall, bloom = 1, 0.95, 5, 0.14 end
    local cells = level.cells
    local x0, x1 = s * STRIP, math.min(level.width - 1, s * STRIP + STRIP - 1)
    -- (straight into the batch: it grows as needed)
    local batch = strip.batch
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
    for y = 1, level.height - 2 do
        local row, above, below = cells[y], cells[y - 1], cells[y + 1]
        for x = x0, x1 do
            local cell = row[x]
            if grows(cell.type, lush) and not cell.burnt then
                local gy = y * CS
                if above[x].type == T.EMPTY and hash(x, y, 1) < tuft then
                    -- 1-3 blades in the two pixel columns of the cell (lush: taller)
                    for col = 0, 1 do
                        if hash(x, y, 2 + col) < blade then
                            local stalk = lush and hash(x, y, 30 + col) < 0.04
                            local h = stalk and (6 + math.floor(hash(x, y, 32) * 3)) or (1 + math.floor(hash(x, y, 4 + col) * tall))
                            local color = tint(stalk and STALK or GREENS[1 + math.floor(hash(x, y, 6 + col) * #GREENS)])
                            local flower = (stalk and SEED)
                                or (hash(x, y, 8 + col) < bloom and FLOWERS[1 + math.floor(hash(x, y, 9) * #FLOWERS)]) or nil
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
                    if lush and hash(x, y, 40) < 0.05 and row[x + 1] and grows(row[x + 1].type, lush)
                       and above[x + 1].type == T.EMPTY then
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
                elseif below and below[x].type == T.EMPTY and hash(x, y, 11) < 0.25 then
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
    strip.batch = batch
    strip.empty = n == 0
    strip.movers = movers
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
        -- (all of it now, while the level starts: no strip built mid-game
        -- as the camera comes to it)
        cache.level, cache.strips = level, {}
        level.foliageDirty = {}
        for s = 0, math.floor((level.width - 1) / STRIP) do
            cache.strips[s] = {}
            buildStrip(level, s, cache.strips[s])
        end
    end
    local strips, dirty = cache.strips, level.foliageDirty
    -- what is on screen
    local x0 = love.graphics.inverseTransformPoint(0, 0)
    local x1 = love.graphics.inverseTransformPoint(love.graphics.getWidth(), love.graphics.getHeight())
    local s0 = math.max(0, math.floor(x0 / CS / STRIP))
    local s1 = math.min(math.floor((level.width - 1) / STRIP), math.floor(x1 / CS / STRIP))
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    local t = love.timer.getTime()
    love.graphics.setColor(1, 1, 1, 1)
    for s = s0, s1 do
        local strip = strips[s]
        if not strip or dirty[s] then
            strip = strip or {}
            strips[s] = strip
            dirty[s] = nil
            local Perf = require("src.perf"); local t0 = Perf.now()
            buildStrip(level, s, strip)
            Perf.add("draw.foliageBuild", t0)
            Perf.count("foliageBuilt", 1)
        end
        local batch = strip.batch
        if batch and not strip.empty then
            -- the top pixel leans away from a ball close by, and sways now and then
            local near = bx and math.abs(bx - (s + 0.5) * STRIP * CS) < STRIP * CS
            for _, m in ipairs(strip.movers) do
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

return Foliage
