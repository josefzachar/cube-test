-- src/pixelart.lua - Draw small sprites given as rows of characters, so
-- objects are built of square "pixels" like the material cells.
--
--   PixelArt.draw({ ".x.", "xxx" }, x, y, { x = {1, 0, 0} }, 4)
--
-- rows: strings, one char per pixel; "." (or a char not in the palette) is
-- transparent. palette: char -> {r, g, b[, a]}. (x, y): top-left corner.
-- tint: optional {r, g, b} multiplier; alpha: optional multiplier.

local PixelArt = {}

function PixelArt.draw(rows, x, y, palette, p, tint, alpha)
    p = p or 5
    alpha = alpha or 1
    for r, line in ipairs(rows) do
        local c = 1
        local n = #line
        while c <= n do
            local ch = line:sub(c, c)
            local col = palette[ch]
            if col then
                -- draw runs of the same colour as one rectangle
                local run = 1
                while c + run <= n and line:sub(c + run, c + run) == ch do run = run + 1 end
                if tint then
                    love.graphics.setColor(col[1] * tint[1], col[2] * tint[2], col[3] * tint[3], (col[4] or 1) * alpha)
                else
                    love.graphics.setColor(col[1], col[2], col[3], (col[4] or 1) * alpha)
                end
                love.graphics.rectangle("fill", x + (c - 1) * p, y + (r - 1) * p, run * p, p)
                c = c + run
            else
                c = c + 1
            end
        end
    end
end

-- Width / height of a sprite in pixels (not screen units)
function PixelArt.size(rows) return #rows[1], #rows end

-- Snap a coordinate to the pixel grid
function PixelArt.snap(v, p) p = p or 5; return math.floor(v / p + 0.5) * p end

return PixelArt
