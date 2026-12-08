-- src/popup_clamp.lua - Texts that pop up over the world (coins, gold, a
-- chaos bonus) stay where it happened - but on the screen: when that spot
-- is off it, the text stops at the edge (clear of the HUD) and keeps
-- floating and fading there, with a small arrow pointing to the spot. Texts
-- held at an edge stack along it instead of overlapping.
--
--   PopupClamp.begin()                       once a frame, before the world popups
--   x, y, arrow = PopupClamp.place(wx, wy, w, h)
--       world point in, world point out (drawn in the camera's transform);
--       w, h: the text's size in screen px; arrow = { dx, dy } when held
--   PopupClamp.drawArrow(x, y, arrow, h, alpha)   (world space)

local PopupClamp = {}

PopupClamp.MARGIN = 16
-- what the HUD covers (screen px): the coin counter and MENU on top, the
-- ball bar at the bottom
PopupClamp.INSET = { top = 64, bottom = 104, left = 0, right = 0 }

local used = {}

function PopupClamp.begin() used = {} end

local function overlaps(a, b)
    return a.x1 < b.x2 and b.x1 < a.x2 and a.y1 < b.y2 and b.y1 < a.y2
end

local function zoom()
    local x0 = love.graphics.transformPoint(0, 0)
    local x1 = love.graphics.transformPoint(1, 0)
    return math.max(0.05, math.abs(x1 - x0))
end
PopupClamp.zoom = zoom

function PopupClamp.place(wx, wy, w, h)
    local sw, sh = love.graphics.getDimensions()
    local sx, sy = love.graphics.transformPoint(wx, wy)
    local I, m = PopupClamp.INSET, PopupClamp.MARGIN
    -- (and inside the safe area: a phone's corners, island, home bar)
    local l, t, r, b = 0, 0, 0, 0
    if love.window and love.window.getSafeArea then
        local sx, sy, sw2, sh2 = love.window.getSafeArea()
        l, t, r, b = sx, sy, math.max(0, sw - sx - sw2), math.max(0, sh - sy - sh2)
    end
    local x0, x1 = I.left + l + m + w / 2, sw - I.right - r - m - w / 2
    local y0, y1 = I.top + t + m + h / 2, sh - I.bottom - b - m - h / 2
    if sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then return wx, wy, nil end
    local cx = math.max(x0, math.min(x1, sx))
    local cy = math.max(y0, math.min(y1, sy))
    -- the direction to the real spot (screen)
    local dx, dy = sx - cx, sy - cy
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 0.001 then dx, dy, d = 0, -1, 1 end
    dx, dy = dx / d, dy / d
    -- stack along the edge: at a side edge downwards / upwards, at the top
    -- or bottom sideways
    local side = math.abs(dx) > math.abs(dy)
    local step = side and (h + 4) or (w + 8)
    local rect
    for k = 0, 12 do
        local off = math.floor((k + 1) / 2) * step * (k % 2 == 0 and 1 or -1)
        local px, py = cx, cy
        if side then py = math.max(y0, math.min(y1, cy + off)) else px = math.max(x0, math.min(x1, cx + off)) end
        rect = { x1 = px - w / 2, x2 = px + w / 2, y1 = py - h / 2, y2 = py + h / 2, cx = px, cy = py }
        local free = true
        for _, u in ipairs(used) do if overlaps(rect, u) then free = false; break end end
        if free then break end
    end
    used[#used + 1] = rect
    local ox, oy = love.graphics.inverseTransformPoint(rect.cx, rect.cy)
    return ox, oy, { dx, dy }
end

-- A chevron beside the held text, pointing to where it happened
function PopupClamp.drawArrow(x, y, arrow, hScreen, alpha)
    if not arrow then return end
    local z = zoom()
    local dx, dy = arrow[1], arrow[2]
    local r = (hScreen / 2 + 10) / z
    local ax, ay = x + dx * r, y + dy * r
    local s = 7 / z
    local px, py = -dy, dx
    love.graphics.setColor(0, 0, 0, 0.6 * alpha)
    love.graphics.polygon("fill", ax + dx * s + 1 / z, ay + dy * s + 1 / z, ax + px * s + 1 / z, ay + py * s + 1 / z, ax - px * s + 1 / z, ay - py * s + 1 / z)
    love.graphics.setColor(1, 0.85, 0.3, alpha)
    love.graphics.polygon("fill", ax + dx * s, ay + dy * s, ax + px * s, ay + py * s, ax - px * s, ay - py * s)
end

return PopupClamp
