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

-- Draw the wall for this level (world space)
function Backdrop.draw(level)
    if cache.level ~= level or not cache.image then
        cache.level, cache.image = level, Backdrop.build(level)
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(cache.image, 0, 0, 0, CellTypes.SIZE, CellTypes.SIZE)
end

return Backdrop
