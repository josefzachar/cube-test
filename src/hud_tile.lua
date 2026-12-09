-- src/hud_tile.lua - The game's one box shape: a plain fill with notched
-- pixel corners - no outline, no rounded corners, no coloured strip on a
-- side. The notch is the same everywhere (NOTCH units of the UI, scaled with
-- it, never per box). A box picked / in play: a strip along its foot.

local HudTile = {}

HudTile.NOTCH = 4 -- (UI units: run screens, the shop's design units)

local GOLD = { 1, 0.85, 0.2 }

-- The UI scale of screen-space drawing (as levelgen/run_ui.lua's uiScale)
function HudTile.scale()
    local w, h = love.graphics.getDimensions()
    return math.min(1, h / 640, w / 1000)
end

-- The notch in screen pixels (for boxes drawn without the UI's scale)
function HudTile.px()
    return math.max(2, math.floor(HudTile.NOTCH * HudTile.scale() + 0.5))
end

-- A filled rectangle with its corners cut by p (the pixel look)
function HudTile.notched(x, y, w, h, p)
    local g = love.graphics
    p = math.min(p, w / 2, h / 2)
    g.rectangle("fill", x + p, y, w - 2 * p, h)
    g.rectangle("fill", x, y + p, p, h - 2 * p)
    g.rectangle("fill", x + w - p, y + p, p, h - 2 * p)
end

-- A box in the current colour; p: the notch (default NOTCH: UI units)
function HudTile.box(x, y, w, h, p)
    HudTile.notched(x, y, w, h, p or HudTile.NOTCH)
end

-- The mark of a picked box: a strip along its foot, in the current colour
function HudTile.foot(x, y, w, h, t, p)
    p = p or HudTile.NOTCH
    t = t or p
    love.graphics.rectangle("fill", x + p, y + h - t, w - 2 * p, t)
end

-- r = {x, y, w, h}; p = the notch (default NOTCH)
function HudTile.draw(r, hot, selected, p)
    p = p or HudTile.NOTCH
    local g = love.graphics
    if selected then
        g.setColor(0.24, 0.2, 0.1, 0.85)
    elseif hot then
        g.setColor(0.2, 0.2, 0.26, 0.8)
    else
        g.setColor(0.06, 0.06, 0.09, 0.6)
    end
    HudTile.notched(r.x, r.y, r.w, r.h, p)
    if selected then
        g.setColor(GOLD[1], GOLD[2], GOLD[3], 1)
        HudTile.foot(r.x, r.y, r.w, r.h, p, p)
    end
end

return HudTile
