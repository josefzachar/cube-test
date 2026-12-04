-- src/backdrop.lua - Behind the level: a cave seen in depth. Layers of rock
-- (far pillars and arches, nearer stalactites and stalagmites, then dark
-- strata) move slower than the level as the camera moves: parallax. Each
-- layer is a small tileable image (one pixel = several world px, coarser the
-- farther it is), coloured from the level's theme. Glowing crystals grow out
-- of the walls of the level itself.

local CellTypes = require("src.cell_types")

local Backdrop = {}

local cache = { level = nil }

local BASE = { 0.074, 0.039, 0.137 } -- Game.LEVEL_BACKGROUND_COLOR
-- the wall and its crystals by the level's theme (levelgen/themes.lua)
Backdrop.THEMES = {
    desert = { wall = { 0.13, 0.075, 0.04 }, crystals = { { 1, 0.75, 0.3 }, { 1, 0.55, 0.25 }, { 0.95, 0.9, 0.5 } } },
    ice = { wall = { 0.035, 0.075, 0.15 }, crystals = { { 0.6, 0.9, 1 }, { 0.85, 0.97, 1 }, { 0.5, 0.7, 1 } } },
    volcanic = { wall = { 0.13, 0.03, 0.03 }, crystals = { { 1, 0.4, 0.1 }, { 1, 0.7, 0.2 }, { 1, 0.25, 0.2 } } },
}

-- The layers, far to near: f = how much it moves with the level (0 = fixed
-- on the screen, 1 = fixed to the level), px = world px per layer pixel
Backdrop.LAYERS = {
    { f = 0.15, px = 10, kind = "far" },
    { f = 0.35, px = 7, kind = "mid" },
    { f = 0.6, px = 5, kind = "near" },
}
local TW, TH = 128, 96 -- layer tile size in pixels (it repeats both ways)

-- A layer tile is one storey of cave: a rock band at its top and bottom
-- (the tiles stack, so a floor meets the ceiling of the storey below) with
-- shapes hanging down and standing up. Shapes, not noise: they read as rock.
local function buildLayer(kind, base, seed)
    local rng = love.math.newRandomGenerator(math.floor(seed * 1000) + #kind)
    local data = love.image.newImageData(TW, TH)
    local rock = {} -- [y][x] = true
    for y = 0, TH - 1 do rock[y] = {} end
    local function put(x, y)
        if y >= 0 and y < TH then rock[y][x % TW] = true end
    end
    local function wobble(x, y, f) return love.math.noise(x * f + seed, y * f - seed) end
    -- the bands: a smooth, slightly wavy edge
    local band = ({ far = 7, mid = 10, near = 13 })[kind]
    for x = 0, TW - 1 do
        local a = x / TW * math.pi * 2
        local top = band + math.floor(3 * math.sin(a * 2 + seed) + 2 * math.sin(a * 5 + seed * 2) + 0.5)
        local bot = band + math.floor(3 * math.sin(a * 3 - seed) + 2 * math.sin(a * 7 + seed) + 0.5)
        for y = 0, top - 1 do put(x, y) end
        for y = TH - bot, TH - 1 do put(x, y) end
    end
    -- hanging and standing spikes (a pair can meet into a column)
    local count = ({ far = 6, mid = 11, near = 4 })[kind]
    for _ = 1, count do
        local cx = rng:random(0, TW - 1)
        local wide = ({ far = rng:random(5, 9), mid = rng:random(2, 5), near = rng:random(6, 10) })[kind]
        local column = kind == "far" and rng:random() < 0.6
        local downLen = column and TH or rng:random(math.floor(TH * 0.15), math.floor(TH * 0.45))
        local upLen = column and TH or rng:random(math.floor(TH * 0.1), math.floor(TH * 0.35))
        if kind == "near" and rng:random() < 0.5 then upLen = 0 end
        for y = 0, TH - 1 do
            -- distance from the top / bottom, tapering
            local fromTop, fromBot = y, TH - 1 - y
            local w = 0
            if fromTop < downLen then w = math.max(w, wide * (1 - fromTop / downLen) ^ 0.7) end
            if fromBot < upLen then w = math.max(w, wide * (1 - fromBot / upLen) ^ 0.7) end
            if column then w = math.max(w, wide * 0.45) end
            if w > 0.4 then
                local jitter = (wobble(cx, y, 0.25) - 0.5) * 2
                for x = math.floor(cx - w + jitter), math.floor(cx + w + jitter) do put(x, y) end
            end
        end
    end
    -- colour: far lighter (haze), near darker; light from above on the top
    -- edges, faint strata
    local k = ({ far = 2.0, mid = 1.45, near = 0.7 })[kind]
    for y = 0, TH - 1 do
        for x = 0, TW - 1 do
            if rock[y][x] then
                local lit = not rock[(y - 1) % TH][x]
                local strata = 1 + 0.06 * math.sin(y * 0.8 + wobble(x, y, 0.05) * 5)
                local m = k * strata * (lit and 1.3 or 1)
                data:setPixel(x, y, math.min(1, base[1] * m), math.min(1, base[2] * m), math.min(1, base[3] * m), 1)
            else
                data:setPixel(x, y, 0, 0, 0, 0)
            end
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    image:setWrap("repeat", "repeat")
    return image
end

function Backdrop.build(level)
    local th = Backdrop.THEMES[level.theme or ""]
    local base = th and th.wall or BASE
    local seed = ((level.width * 7919 + level.height * 104729) % 1000) / 10
    local layers = {}
    for i, l in ipairs(Backdrop.LAYERS) do
        layers[i] = { f = l.f, px = l.px, image = buildLayer(l.kind, base, seed + i * 17) }
    end
    return { base = base, layers = layers }
end

-- Glowing crystals growing out of the walls (in open cells next to rock):
-- about one per 140 open wall cells, a few colours. Built of half-cell
-- pixels like everything else.
local P = CellTypes.SIZE / 2
local CRYSTAL_COLORS = { { 0.45, 0.85, 1.0 }, { 0.75, 0.5, 1.0 }, { 0.4, 1.0, 0.7 } }
function Backdrop.crystals(level)
    local th = Backdrop.THEMES[level.theme or ""]
    local colors = th and th.crystals or CRYSTAL_COLORS
    local T = CellTypes.TYPES
    local CS = CellTypes.SIZE
    local list = {}
    local rng = love.math.newRandomGenerator(level.width * 31 + level.height)
    local function rock(x, y) local t = level.cells[y][x].type; return t == T.STONE or t == T.DIRT end
    for y = 1, level.height - 2 do
        for x = 1, level.width - 2 do
            if level.cells[y][x].type == T.EMPTY then
                local dirs = {}
                if rock(x - 1, y) then dirs[#dirs + 1] = { 1, 0, x * CS, y * CS } end
                if rock(x + 1, y) then dirs[#dirs + 1] = { -1, 0, x * CS + P, y * CS } end
                if rock(x, y - 1) then dirs[#dirs + 1] = { 0, 1, x * CS, y * CS } end
                if #dirs > 0 and rng:random() < 1 / 140 then
                    local d = dirs[rng:random(1, #dirs)]
                    local shift = rng:random(0, 1) * P -- which pixel row / column of the cell
                    list[#list + 1] = {
                        x = d[3] + (d[1] ~= 0 and 0 or shift), y = d[4] + (d[2] ~= 0 and 0 or shift),
                        dx = d[1], dy = d[2], len = rng:random(2, 4), color = colors[rng:random(1, #colors)],
                        side = rng:random() < 0.5 and 1 or -1, phase = rng:random() * 6.28,
                    }
                end
            end
        end
    end
    return list
end

-- A shard: `len` pixels out from the wall, a shorter one beside it; a faint
-- glowing pixel halo that pulses
local function drawCrystal(c, t)
    local glow = 0.55 + 0.45 * math.sin(t * 1.5 + c.phase)
    local px, py = -c.dy * c.side, c.dx * c.side -- beside the shard
    local col = c.color
    local function pixel(k, s, r, g, b, a)
        love.graphics.setColor(r, g, b, a)
        love.graphics.rectangle("fill", c.x + (c.dx * k + px * s) * P, c.y + (c.dy * k + py * s) * P, P, P)
    end
    -- halo
    for k = 0, c.len do
        pixel(k, -1, col[1], col[2], col[3], 0.12 * glow)
        pixel(k, 2, col[1], col[2], col[3], 0.12 * glow)
    end
    pixel(c.len, 0, col[1], col[2], col[3], 0.15 * glow)
    -- the main shard: dark at the root, bright at the tip
    for k = 0, c.len - 1 do
        local f = 0.55 + 0.45 * (k + 1) / c.len
        pixel(k, 0, col[1] * f, col[2] * f, col[3] * f, 1)
    end
    pixel(c.len - 1, 0, col[1] + (1 - col[1]) * glow * 0.6, col[2] + (1 - col[2]) * glow * 0.6, col[3] + (1 - col[3]) * glow * 0.6, 1)
    -- a shorter one beside it
    for k = 0, math.max(0, c.len - 2) do pixel(k, 1, col[1] * 0.6, col[2] * 0.6, col[3] * 0.6, 1) end
end

-- Draw the cave behind this level (world space, before the level)
function Backdrop.draw(level)
    if cache.level ~= level or not cache.back then
        cache.level, cache.back = level, Backdrop.build(level)
        cache.crystals = Backdrop.crystals(level)
    end
    local back = cache.back
    -- what is on screen, and the camera (its centre)
    local sw, sh = love.graphics.getDimensions()
    local x0, y0 = love.graphics.inverseTransformPoint(0, 0)
    local x1, y1 = love.graphics.inverseTransformPoint(sw, sh)
    local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    -- only inside the level (outside it is the void)
    x0, y0 = math.max(x0, 0), math.max(y0, 0)
    x1, y1 = math.min(x1, level.width * CellTypes.SIZE), math.min(y1, level.height * CellTypes.SIZE)
    if x1 <= x0 or y1 <= y0 then return end
    -- the darkest: the far wall
    local b = back.base
    love.graphics.setColor(b[1] * 0.8, b[2] * 0.8, b[3] * 0.8, 1)
    love.graphics.rectangle("fill", x0, y0, x1 - x0, y1 - y0)
    love.graphics.setColor(1, 1, 1, 1)
    for _, l in ipairs(back.layers) do
        -- the layer sits at an offset that follows the camera by (1 - f)
        local ox, oy = cx * (1 - l.f), cy * (1 - l.f)
        local px = l.px
        local u0, v0 = math.floor((x0 - ox) / px), math.floor((y0 - oy) / px)
        local w, h = math.ceil((x1 - x0) / px) + 2, math.ceil((y1 - y0) / px) + 2
        l.quad = l.quad or love.graphics.newQuad(0, 0, 1, 1, TW, TH)
        l.quad:setViewport(u0, v0, w, h, TW, TH)
        -- (cut at the level's edge)
        local sx0, sy0 = love.graphics.transformPoint(x0, y0)
        local sx1, sy1 = love.graphics.transformPoint(x1, y1)
        love.graphics.intersectScissor(math.floor(sx0), math.floor(sy0), math.ceil(sx1 - sx0), math.ceil(sy1 - sy0))
        love.graphics.draw(l.image, l.quad, ox + u0 * px, oy + v0 * px, 0, px, px)
        love.graphics.setScissor()
    end
    local t = love.timer.getTime()
    for _, c in ipairs(cache.crystals) do drawCrystal(c, t) end
end

return Backdrop
