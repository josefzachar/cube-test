-- levelgen/screen_kit.lua - Drawing a screen laid out in design units (the
-- run screens were designed 874 x 402: levelgen/shop_ui.lua,
-- levelgen/map_ui.lua) at any size: the layout is scaled to fit and centred;
-- texts are set in the game's pixel font at the scaled size (sharp, not a
-- stretched bitmap).
--
--   local k = Kit.new(w, h)            w, h: the screen in the run UI's units
--   k:rect(x, y, w, h, col, radius, line)   design units
--   k:text(str, x, y, size, col, align, width)
--   k:width(str, size)                 in design units
--   k:toDesign(x, y)                   a pointer (run UI units) -> design units

local Kit = {}
Kit.__index = Kit

Kit.W, Kit.H = 874, 402

local fonts = {}
local function font(px)
    px = math.max(6, math.floor(px + 0.5))
    if not fonts[px] then fonts[px] = love.graphics.newFont("fonts/pixel_font.ttf", px) end
    return fonts[px]
end
Kit.font = font

-- "#ffd23f" -> { r, g, b, a }
function Kit.hex(h, a)
    h = h:gsub("#", "")
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a or 1 }
end

function Kit.new(w, h)
    -- (inside the screen's safe area: a phone's rounded corners, island)
    local l, t, r, b = 0, 0, 0, 0
    local gw, gh = love.graphics.getDimensions()
    if love.window and love.window.getSafeArea and gw > 0 then
        local sx, sy, sw, sh = love.window.getSafeArea()
        local f = w / gw
        l, t, r, b = sx * f, sy * f, math.max(0, (gw - sx - sw) * f), math.max(0, (gh - sy - sh) * f)
    end
    local aw, ah = w - l - r, h - t - b
    local s = math.min(aw / Kit.W, ah / Kit.H)
    return setmetatable({ s = s, ox = math.floor(l + (aw - Kit.W * s) / 2), oy = math.floor(t + (ah - Kit.H * s) / 2), w = w, h = h }, Kit)
end

function Kit:x(x) return self.ox + x * self.s end
function Kit:y(y) return self.oy + y * self.s end

function Kit:toDesign(x, y)
    if not (x and y) then return -1e9, -1e9 end
    return (x - self.ox) / self.s, (y - self.oy) / self.s
end

local function setColor(col, alpha)
    love.graphics.setColor(col[1], col[2], col[3], (col[4] or 1) * (alpha or 1))
end
Kit.setColor = setColor

function Kit:rect(x, y, w, h, col, radius, line, alpha)
    setColor(col, alpha)
    local r = (radius or 0) * self.s
    if line then
        love.graphics.setLineWidth(math.max(1, line * self.s))
        love.graphics.rectangle("line", self:x(x), self:y(y), w * self.s, h * self.s, r, r)
        love.graphics.setLineWidth(1)
    else
        love.graphics.rectangle("fill", self:x(x), self:y(y), w * self.s, h * self.s, r, r)
    end
end

-- A dashed outline (a free slot)
function Kit:dashed(x, y, w, h, col, alpha)
    setColor(col, alpha)
    local d = 4
    for px = x, x + w - d, d * 2 do
        love.graphics.rectangle("fill", self:x(px), self:y(y), d * self.s, self.s)
        love.graphics.rectangle("fill", self:x(px), self:y(y + h - 1), d * self.s, self.s)
    end
    for py = y, y + h - d, d * 2 do
        love.graphics.rectangle("fill", self:x(x), self:y(py), self.s, d * self.s)
        love.graphics.rectangle("fill", self:x(x + w - 1), self:y(py), self.s, d * self.s)
    end
end

function Kit:font(size) return font(size * self.s) end

function Kit:width(str, size) return self:font(size):getWidth(str) / self.s end

-- Text with its top at y (design units); align "left" / "center" / "right"
-- within width
function Kit:text(str, x, y, size, col, align, width, alpha)
    local f = self:font(size)
    love.graphics.setFont(f)
    setColor(col, alpha)
    if width then
        love.graphics.printf(str, math.floor(self:x(x)), math.floor(self:y(y)), width * self.s, align or "left")
    else
        love.graphics.print(str, math.floor(self:x(x)), math.floor(self:y(y)))
    end
end

-- How many lines str wraps to in width (design units)
function Kit:lines(str, size, width)
    local _, list = self:font(size):getWrap(str, width * self.s)
    return #list
end

-- Shorten to fit width (design units), with "."
function Kit:fit(str, size, width)
    if self:width(str, size) <= width then return str end
    while #str > 1 and self:width(str .. ".", size) > width do str = str:sub(1, -2) end
    return str .. "."
end

function Kit.inside(r, x, y) return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end

-- Do two rects overlap?
function Kit.overlap(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

return Kit
