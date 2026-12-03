-- levelgen/preview.lua - Draw generated levels (preview image + overlays)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Preview = {}

local SKY = { 0.55, 0.70, 0.95 }
local GRASS = { 0.20, 0.70, 0.20 }

-- 1 pixel per cell. view: "cells" | "effort" (heat map of the bot heuristic) | "depth"
function Preview.imageData(grid, view, field)
    local w, h = grid.w, grid.h
    local img = love.image.newImageData(w, h)
    local maxV = 0
    if field then for _, v in pairs(field) do if v < math.huge and v > maxV then maxV = v end end end
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local i = y * w + x + 1
            local t = grid.cells[i]
            local c
            if t == T.EMPTY then
                c = SKY
            elseif t == T.DIRT and y > 0 and grid.cells[i - w] == T.EMPTY then
                c = GRASS
            else
                c = CellTypes.COLORS[t] or { 1, 0, 1 }
            end
            local r, g, b = c[1], c[2], c[3]
            if view ~= "cells" and field then
                local v = field[i]
                if v and v < math.huge and maxV > 0 then
                    local k = v / maxV
                    -- blend a blue (near) -> red (far) ramp over the cell colour
                    r, g, b = r * 0.35 + (0.2 + 0.8 * k) * 0.65, g * 0.35 + (1 - k) * 0.5 * 0.65, b * 0.35 + (1 - k) * 0.65
                else
                    r, g, b = r * 0.4, g * 0.4, b * 0.4
                end
            end
            img:setPixel(x, y, r, g, b, 1)
        end
    end
    return img
end

function Preview.image(grid, view, field)
    local img = love.graphics.newImage(Preview.imageData(grid, view, field))
    img:setFilter("nearest", "nearest")
    return img
end

-- Draw image + markers. ox, oy: screen position, s: screen pixels per cell
function Preview.draw(image, result, ox, oy, s, bot)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, ox, oy, 0, s, s)
    if not result then return end

    local function cell(x, y) return ox + (x + 0.5) * s, oy + (y + 0.5) * s end
    local function px(x, y) return ox + x / CS * s, oy + y / CS * s end
    local lw = math.max(1, s * 0.4)
    love.graphics.setLineWidth(lw)

    if result.gate then
        local gx, gy = cell(result.gate.x, result.gate.y)
        love.graphics.setColor(1, 0.9, 0.2, 0.9)
        love.graphics.circle("line", gx, gy, (result.gate.r + 1.5) * s)
    end

    for _, b in ipairs(result.boulders or {}) do
        local x, y = px(b.x, b.y)
        love.graphics.setColor(0.25, 0.25, 0.28, 1)
        love.graphics.circle("fill", x, y, (b.size or 60) * 0.45 / CS * s)
    end
    for _, b in ipairs(result.barrels or {}) do
        local x, y = px(b.x, b.y)
        if b.kind == "sand" then love.graphics.setColor(0.85, 0.7, 0.35, 1)
        elseif b.kind == "water" then love.graphics.setColor(0.2, 0.45, 0.95, 1)
        else love.graphics.setColor(0.85, 0.15, 0.1, 1) end
        love.graphics.rectangle("fill", x - 1 * s, y - 1.35 * s, 2 * s, 2.7 * s)
    end

    love.graphics.setColor(1, 0.82, 0.2, 1)
    for _, c in ipairs(result.coins or {}) do
        local x, y = px(c.x, c.y)
        love.graphics.circle("fill", x, y, math.max(1.5, 0.7 * s))
    end

    local Chest = require("src.chest")
    for _, c in ipairs(result.chests or {}) do
        local x, y = px(c.x, c.y)
        local hw, hh = Chest.WIDTH / 2 / CS * s, Chest.HEIGHT / 2 / CS * s
        love.graphics.setColor(0.95, 0.78, 0.25, 1)
        love.graphics.rectangle("fill", x - hw - 1, y - hh - 1, hw * 2 + 2, hh * 2 + 2)
        love.graphics.setColor(0.50, 0.30, 0.14, 1)
        love.graphics.rectangle("fill", x - hw, y - hh, hw * 2, hh * 2)
        local gem = c.ball and Chest.BALL_COLORS[c.ball] or { 0.95, 0.78, 0.25 }
        love.graphics.setColor(gem[1], gem[2], gem[3], 1)
        love.graphics.rectangle("fill", x - hw * 0.4, y - hh * 0.4, hw * 0.8, hh * 0.8)
    end

    -- Bot: explored rest points and the winning line
    if bot then
        love.graphics.setColor(1, 1, 1, 0.35)
        for _, pt in ipairs(bot.explored) do
            local x, y = px(pt.x, pt.y)
            love.graphics.circle("fill", x, y, math.max(1.5, s * 0.5))
        end
        if bot.winningLine then
            for k, shot in ipairs(bot.winningLine) do
                local pts = {}
                for i = 1, #(shot.path or {}), 2 do
                    local x, y = px(shot.path[i], shot.path[i + 1])
                    pts[#pts + 1] = x; pts[#pts + 1] = y
                end
                if #pts >= 4 then
                    local hue = (k - 1) / math.max(1, #bot.winningLine)
                    love.graphics.setColor(1, 0.9 - hue * 0.5, 0.1 + hue * 0.3, 1)
                    love.graphics.line(pts)
                end
            end
        end
    end

    if result.start then
        local x, y = cell(result.start.x, result.start.y)
        love.graphics.setColor(0, 0, 0, 1)
        love.graphics.rectangle("fill", x - 1.4 * s - 1, y - 1.4 * s - 1, 2.8 * s + 2, 2.8 * s + 2)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.rectangle("fill", x - 1.4 * s, y - 1.4 * s, 2.8 * s, 2.8 * s)
    end
    if result.hole then
        local x, y = cell(result.hole.x, result.hole.y)
        love.graphics.setColor(0.9, 0.2, 1, 1)
        love.graphics.circle("line", x, y, 4 * s)
    end
    love.graphics.setLineWidth(1)
end

return Preview
