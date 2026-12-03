-- src/backdrop.lua - The cave wall behind the level: dark rock with soft
-- blotches and layers instead of a flat colour, so open chambers don't look
-- empty. One pixel per cell, drawn 10x with nearest filtering (tiny texture,
-- built once per level).

local CellTypes = require("src.cell_types")

local Backdrop = {}

local cache = { level = nil, image = nil }

local BASE = { 0.074, 0.039, 0.137 } -- Game.LEVEL_BACKGROUND_COLOR

function Backdrop.build(level)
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
-- about one per 140 open wall cells, a few colours
local CRYSTAL_COLORS = { { 0.45, 0.85, 1.0 }, { 0.75, 0.5, 1.0 }, { 0.4, 1.0, 0.7 } }
function Backdrop.crystals(level)
    local T = CellTypes.TYPES
    local list = {}
    local rng = love.math.newRandomGenerator(level.width * 31 + level.height)
    for y = 1, level.height - 2 do
        for x = 1, level.width - 2 do
            if level.cells[y][x].type == T.EMPTY then
                local dirs = {}
                if level.cells[y][x - 1].type == T.STONE or level.cells[y][x - 1].type == T.DIRT then dirs[#dirs + 1] = { 1, 0 } end
                if level.cells[y][x + 1].type == T.STONE or level.cells[y][x + 1].type == T.DIRT then dirs[#dirs + 1] = { -1, 0 } end
                if level.cells[y - 1][x].type == T.STONE or level.cells[y - 1][x].type == T.DIRT then dirs[#dirs + 1] = { 0, 1 } end
                if #dirs > 0 and rng:random() < 1 / 140 then
                    local d = dirs[rng:random(1, #dirs)]
                    list[#list + 1] = {
                        x = (x + 0.5 - d[1] * 0.5) * CellTypes.SIZE, y = (y + 0.5 - d[2] * 0.5) * CellTypes.SIZE,
                        dx = d[1], dy = d[2], size = rng:random(14, 24), color = CRYSTAL_COLORS[rng:random(1, #CRYSTAL_COLORS)],
                        phase = rng:random() * 6.28,
                    }
                end
            end
        end
    end
    return list
end

local function drawCrystal(c, t)
    local glow = 0.55 + 0.45 * math.sin(t * 1.5 + c.phase)
    local px, py = -c.dy, c.dx -- across the growth direction
    local col = c.color
    love.graphics.setBlendMode("add")
    love.graphics.setColor(col[1], col[2], col[3], 0.18 * glow)
    love.graphics.circle("fill", c.x + c.dx * c.size * 0.5, c.y + c.dy * c.size * 0.5, c.size * 1.6)
    love.graphics.setBlendMode("alpha")
    for k = -1, 1 do
        local len = c.size * (k == 0 and 1 or 0.6)
        local bx, by = c.x + px * k * 5, c.y + py * k * 5
        local tx, ty = bx + (c.dx + px * k * 0.35) * len, by + (c.dy + py * k * 0.35) * len
        love.graphics.setColor(col[1] * 0.6, col[2] * 0.6, col[3] * 0.6, 1)
        love.graphics.polygon("fill", bx - px * 4, by - py * 4, bx + px * 4, by + py * 4, tx, ty)
        love.graphics.setColor(col[1], col[2], col[3], 0.5 + 0.5 * glow)
        love.graphics.polygon("fill", bx, by, bx + px * 4, by + py * 4, tx, ty)
    end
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
