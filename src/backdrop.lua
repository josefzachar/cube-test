-- src/backdrop.lua - Behind the level, in parallax layers that move slower
-- than the level as the camera moves. What is back there shows how deep the
-- run has gone (level.depth, 0 = the first hole .. 1 = the last):
--
--   surface   sky, mountains, wooded hills       (the first holes)
--   dusk      a dusky sky over a rocky canyon
--   cave      pillars, stalactites, dark rock
--   deep      darker, glowing crystals far back
--   magma     red rock, glowing cracks, heat from below
--
-- Landscape layers are strips that repeat sideways; cave layers are tiles
-- that repeat both ways (one pixel = several world px, coarser the farther).
-- The theme of the hole (sand, ice, fire) tints them. Glowing crystals grow
-- out of the walls of the level itself.

local CellTypes = require("src.cell_types")

local Backdrop = {}

local cache = { level = nil }

local BASE = { 0.074, 0.039, 0.137 } -- Game.LEVEL_BACKGROUND_COLOR
-- the wall and its crystals by the level's theme (levelgen/themes.lua)
Backdrop.THEMES = {
    desert = { wall = { 0.13, 0.075, 0.04 }, crystals = { { 1, 0.75, 0.3 }, { 1, 0.55, 0.25 }, { 0.95, 0.9, 0.5 } } },
    ice = { wall = { 0.035, 0.075, 0.15 }, crystals = { { 0.6, 0.9, 1 }, { 0.85, 0.97, 1 }, { 0.5, 0.7, 1 } } },
    volcanic = { wall = { 0.13, 0.03, 0.03 }, crystals = { { 1, 0.4, 0.1 }, { 1, 0.7, 0.2 }, { 1, 0.25, 0.2 } } },
    salt = { wall = { 0.1, 0.07, 0.08 }, crystals = { { 1, 0.85, 0.9 }, { 0.95, 0.95, 1 }, { 1, 0.7, 0.75 } } },
    bog = { wall = { 0.06, 0.08, 0.04 }, crystals = { { 0.7, 0.9, 0.35 }, { 0.9, 0.95, 0.5 }, { 0.5, 0.8, 0.4 } } },
    course = { wall = { 0.05, 0.08, 0.05 }, crystals = { { 0.6, 1, 0.5 }, { 1, 0.95, 0.6 }, { 0.5, 0.9, 0.7 } } },
    -- the glassworks: a furnace - warm dark walls, amber glow, green glass
    glass = { wall = { 0.1, 0.06, 0.035 }, crystals = { { 1, 0.62, 0.22 }, { 0.45, 0.85, 0.55 }, { 1, 0.8, 0.4 } } },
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
local function buildLayer(kind, base, seed, scene)
    scene = scene or {}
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
                local edge = lit or not rock[(y + 1) % TH][x] or not rock[y][(x + 1) % TW] or not rock[y][(x - 1) % TW]
                if scene.crystals and kind ~= "near" and edge and rng:random() < 0.05 then
                    -- a crystal glinting far back
                    local c = rng:random() < 0.5 and { 0.5, 0.85, 1 } or { 0.8, 0.55, 1 }
                    data:setPixel(x, y, c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, 1)
                elseif scene.cracks and kind == "near" and edge and rng:random() < 0.3 then
                    -- glowing cracks in the near rock
                    data:setPixel(x, y, 0.9, 0.3 + rng:random() * 0.2, 0.05, 1)
                else
                    data:setPixel(x, y, math.min(1, base[1] * m), math.min(1, base[2] * m), math.min(1, base[3] * m), 1)
                end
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

-- Landscape strips: SW x SH pixels, sky (transparent) above a silhouette
local SW, SH = 160, 64

local function mix(c, d, t) return { c[1] + (d[1] - c[1]) * t, c[2] + (d[2] - c[2]) * t, c[3] + (d[3] - c[3]) * t } end
local function shade(c, k) return { math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k) } end

local function buildStrip(kind, col, seed, extra)
    local rng = love.math.newRandomGenerator(math.floor(seed * 1000) + #kind)
    local data = love.image.newImageData(SW, SH)
    local fill = {} -- [x] = top row of the silhouette
    local over = {} -- extra pixels: [y * SW + x] = colour
    local TAU = math.pi * 2
    for x = 0, SW - 1 do
        local a = x / SW * TAU
        local h
        if kind == "mountains" then
            h = SH * (0.5 + 0.22 * math.sin(a * 2 + seed) + 0.12 * math.sin(a * 5 + seed * 2) + 0.05 * math.sin(a * 13 + seed))
            h = h - math.abs(math.sin(a * 9 + seed)) * 4 -- (sharper peaks)
        elseif kind == "hills" then
            h = SH * (0.3 + 0.1 * math.sin(a * 3 + seed) + 0.05 * math.sin(a * 7 + seed * 3))
        elseif kind == "forest" then
            h = SH * (0.16 + 0.04 * math.sin(a * 4 + seed))
        elseif kind == "mesas" then
            -- flat tops, steep sides: stepped
            local v = 0.5 + 0.3 * math.sin(a * 2 + seed) + 0.2 * math.sin(a * 5 + seed * 2)
            h = SH * (0.2 + 0.12 * math.floor(v * 4) )
        else -- "rocks": a ragged near ridge
            h = SH * (0.22 + 0.06 * math.sin(a * 6 + seed) + 0.04 * math.sin(a * 17 + seed))
        end
        fill[x] = math.max(1, math.min(SH - 1, SH - math.floor(h)))
    end
    -- trees on the hills and in the forest, dead trees on the rocks
    local function put(x, y, c) if y >= 0 and y < SH then over[y * SW + (x % SW)] = c end end
    if kind == "hills" or kind == "forest" then
        local n = kind == "hills" and 26 or 12
        for _ = 1, n do
            local tx = rng:random(0, SW - 1)
            local base = fill[tx]
            local th = kind == "hills" and rng:random(5, 9) or rng:random(12, 20)
            for k = 0, th - 1 do
                local half = math.floor((th - k) / (kind == "hills" and 2.2 or 2.6))
                for dx = -half, half do put(tx + dx, base - k, col) end
            end
            if kind == "forest" then for k = 0, 3 do put(tx, base + k - 1, shade(col, 0.8)) end end
        end
    elseif kind == "rocks" then
        for _ = 1, 4 do
            local tx = rng:random(0, SW - 1)
            local base = fill[tx]
            for k = 0, 9 do put(tx, base - k, col) end
            for k = 0, 3 do put(tx + k, base - 6 - k, col); put(tx - k, base - 4 - k, col) end
        end
    end
    local snow = extra and extra.snow
    for y = 0, SH - 1 do
        for x = 0, SW - 1 do
            local c = over[y * SW + x]
            if not c and y >= fill[x] then
                c = col
                if snow and y - fill[x] < 2 then c = snow end
                if kind == "mesas" and (y - fill[x]) % 7 == 3 then c = shade(col, 1.12) end -- (strata)
            end
            if c then data:setPixel(x, y, c[1], c[2], c[3], 1) else data:setPixel(x, y, 0, 0, 0, 0) end
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    image:setWrap("repeat", "clampzero")
    return image
end

-- The scenes by depth; each: sky (top, bottom colours) or nil, layers
-- (strips: kind, f, px, colour, lift = world px above the horizon line;
-- tiles: the cave kinds with a base colour), glow from below (magma)
local SCENES = {
    surface = {
        -- in half light: a dim evening sky, dark mountains
        sky = { { 0.12, 0.17, 0.3 }, { 0.32, 0.38, 0.5 } },
        strips = {
            { kind = "mountains", f = 0.08, px = 10, col = { 0.17, 0.2, 0.28 }, lift = 120 },
            { kind = "hills", f = 0.2, px = 8, col = { 0.09, 0.15, 0.14 }, lift = 60 },
            { kind = "forest", f = 0.38, px = 6, col = { 0.04, 0.08, 0.06 }, lift = 0 },
        },
    },
    dusk = {
        sky = { { 0.2, 0.12, 0.3 }, { 0.75, 0.4, 0.3 } },
        strips = {
            { kind = "mesas", f = 0.08, px = 10, col = { 0.33, 0.2, 0.26 }, lift = 120 },
            { kind = "mountains", f = 0.2, px = 8, col = { 0.2, 0.12, 0.18 }, lift = 50 },
            { kind = "rocks", f = 0.38, px = 6, col = { 0.08, 0.05, 0.08 }, lift = 0 },
        },
    },
    cave = { base = { 0.074, 0.039, 0.137 } },
    deep = { base = { 0.04, 0.035, 0.09 }, crystals = true },
    magma = { base = { 0.12, 0.03, 0.025 }, glow = { 1, 0.35, 0.1 }, cracks = true },
}
Backdrop.SCENES = SCENES
Backdrop.ORDER = { "surface", "dusk", "cave", "deep", "magma" }

-- Build again on the next draw (the scene or theme changed)
function Backdrop.invalidate() cache.level = nil end

function Backdrop.sceneFor(level)
    if not level.depth then return "cave" end
    local i = math.floor(level.depth * (#Backdrop.ORDER - 1) + 0.5) + 1
    return Backdrop.ORDER[math.max(1, math.min(#Backdrop.ORDER, i))]
end

-- the theme's tint over a colour (sand warmer, ice bluer, fire redder)
local TINT = { desert = { 1.25, 1.05, 0.75 }, ice = { 0.85, 1.0, 1.25 }, volcanic = { 1.3, 0.8, 0.7 }, glass = { 1.15, 1.0, 0.8 }, bog = { 0.9, 1.1, 0.75 }, salt = { 1.15, 0.95, 1.0 } }
local function tint(c, theme, amount)
    local t = TINT[theme or ""]
    if not t then return c end
    local d = { math.min(1, c[1] * t[1]), math.min(1, c[2] * t[2]), math.min(1, c[3] * t[3]) }
    return mix(c, d, amount or 1)
end

function Backdrop.build(level)
    local name = level.scene or Backdrop.sceneFor(level)
    local scene = SCENES[name] or SCENES.cave
    local seed = ((level.width * 7919 + level.height * 104729) % 1000) / 10
    local back = { name = name, layers = {} }
    if scene.sky then
        back.sky = { tint(scene.sky[1], level.theme, 0.35), tint(scene.sky[2], level.theme, 0.35) }
        back.base = back.sky[2]
        for i, l in ipairs(scene.strips) do
            local col = tint(l.col, level.theme, 0.35)
            back.layers[i] = { strip = true, f = l.f, px = l.px, lift = l.lift, col = col,
                image = buildStrip(l.kind, col, seed + i * 13, { snow = l.snow and tint(l.snow, level.theme, 0.35) }) }
        end
    else
        local th = Backdrop.THEMES[level.theme or ""]
        local base = (th and name == "cave") and th.wall or tint(scene.base, level.theme)
        back.base = base
        back.glow = scene.glow
        for i, l in ipairs(Backdrop.LAYERS) do
            back.layers[i] = { f = l.f, px = l.px, image = buildLayer(l.kind, base, seed + i * 17, scene) }
        end
    end
    return back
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
    local b = back.base
    local sx0, sy0 = love.graphics.transformPoint(x0, y0)
    local sx1, sy1 = love.graphics.transformPoint(x1, y1)
    love.graphics.intersectScissor(math.floor(sx0), math.floor(sy0), math.ceil(sx1 - sx0), math.ceil(sy1 - sy0))
    if back.sky then
        -- the sky: a gradient down the screen
        local bands = 24
        local _, top = love.graphics.inverseTransformPoint(0, 0)
        local _, bottom = love.graphics.inverseTransformPoint(0, sh)
        for k = 0, bands - 1 do
            local c = mix(back.sky[1], back.sky[2], k / (bands - 1))
            love.graphics.setColor(c[1], c[2], c[3], 1)
            local ya = top + (bottom - top) * k / bands
            love.graphics.rectangle("fill", x0, ya, x1 - x0, (bottom - top) / bands + 1)
        end
        -- the strips: their bottom on a horizon line that moves with the camera by f
        local horizon = level.height * CellTypes.SIZE * 0.55
        for _, l in ipairs(back.layers) do
            local ox = cx * (1 - l.f)
            local bottomY = cy * (1 - l.f) + horizon * l.f - l.lift + 300
            local topY = bottomY - SH * l.px
            local u0 = math.floor((x0 - ox) / l.px)
            local w = math.ceil((x1 - x0) / l.px) + 2
            l.quad = l.quad or love.graphics.newQuad(0, 0, 1, 1, SW, SH)
            l.quad:setViewport(u0, 0, w, SH, SW, SH)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(l.image, l.quad, ox + u0 * l.px, topY, 0, l.px, l.px)
            -- below the strip: its ground
            if bottomY < y1 then
                love.graphics.setColor(l.col[1], l.col[2], l.col[3], 1)
                love.graphics.rectangle("fill", x0, bottomY - 1, x1 - x0, y1 - bottomY + 1)
            end
        end
        love.graphics.setScissor()
        return -- (no crystals this close to the surface)
    end
    love.graphics.setScissor()
    -- the darkest: the far wall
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
    if back.glow then
        -- heat from below: a glow up from the bottom of the screen, pulsing slowly
        local g = back.glow
        local _, bottom = love.graphics.inverseTransformPoint(0, sh)
        local _, top = love.graphics.inverseTransformPoint(0, 0)
        bottom = math.min(bottom, y1)
        local pulse = 0.85 + 0.15 * math.sin(love.timer.getTime() * 0.8)
        local bands = 12
        for k = 0, bands - 1 do
            local f = 1 - k / bands
            love.graphics.setColor(g[1], g[2], g[3], 0.22 * f * f * pulse)
            local h = (bottom - top) * 0.5 / bands
            love.graphics.rectangle("fill", x0, bottom - (k + 1) * h, x1 - x0, h + 1)
        end
    end
    local t = love.timer.getTime()
    for _, c in ipairs(cache.crystals) do drawCrystal(c, t) end
end

return Backdrop
