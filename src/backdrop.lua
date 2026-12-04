-- src/backdrop.lua - The cave wall behind the level: dark rock with soft
-- blotches and layers instead of a flat colour, so open chambers don't look
-- empty. One pixel per cell, drawn 10x with nearest filtering (tiny texture,
-- built once per level).

local CellTypes = require("src.cell_types")

local Backdrop = {}

local cache = { level = nil, image = nil }

local BASE = { 0.074, 0.039, 0.137 } -- Game.LEVEL_BACKGROUND_COLOR
-- the wall and its crystals by the level's theme (levelgen/themes.lua)
Backdrop.THEMES = {
    desert = { wall = { 0.13, 0.075, 0.04 }, crystals = { { 1, 0.75, 0.3 }, { 1, 0.55, 0.25 }, { 0.95, 0.9, 0.5 } } },
    ice = { wall = { 0.035, 0.075, 0.15 }, crystals = { { 0.6, 0.9, 1 }, { 0.85, 0.97, 1 }, { 0.5, 0.7, 1 } } },
    volcanic = { wall = { 0.13, 0.03, 0.03 }, crystals = { { 1, 0.4, 0.1 }, { 1, 0.7, 0.2 }, { 1, 0.25, 0.2 } } },
}

function Backdrop.build(level)
    local th = Backdrop.THEMES[level.theme or ""]
    local BASE = th and th.wall or BASE
    local w, h = level.width, level.height
    local data = love.image.newImageData(w, h)
    local seed = (w * 7919 + h * 104729) % 1000
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local n1 = love.math.noise(x * 0.045 + seed, y * 0.06)
            local n2 = love.math.noise(x * 0.18, y * 0.18 + seed)
            -- faint rock layers, a bit wavy
            local layer = math.sin((y + 6 * love.math.noise(x * 0.02, seed)) * 0.35) * 0.5 + 0.5
            local v = 0.6 + n1 * 0.95 + n2 * 0.2 + layer * 0.2
            -- deeper "holes" in the wall here and there
            if n1 < 0.25 then v = v * 0.65 end
            data:setPixel(x, y, BASE[1] * v, BASE[2] * v * 1.05, BASE[3] * v, 1)
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    return image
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

-- Draw the wall for this level (world space)
function Backdrop.draw(level)
    if cache.level ~= level or not cache.image then
        cache.level, cache.image = level, Backdrop.build(level)
        cache.crystals = Backdrop.crystals(level)
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(cache.image, 0, 0, 0, CellTypes.SIZE, CellTypes.SIZE)
    local t = love.timer.getTime()
    for _, c in ipairs(cache.crystals) do drawCrystal(c, t) end
end

return Backdrop
