-- src/hud_tile.lua - The HUD's buttons while playing (the ball tiles, MENU):
-- a plain dark tile with notched pixel corners, no outline. Hot: lighter;
-- selected: warm, a gold strip along its foot.

local HudTile = {}

local GOLD = { 1, 0.85, 0.2 }

-- A filled rectangle with its corners cut by p pixels (the pixel look)
function HudTile.notched(x, y, w, h, p)
    local g = love.graphics
    g.rectangle("fill", x + p, y, w - 2 * p, h)
    g.rectangle("fill", x, y + p, p, h - 2 * p)
    g.rectangle("fill", x + w - p, y + p, p, h - 2 * p)
end

-- r = {x, y, w, h}; p = the corner notch (default 4)
function HudTile.draw(r, hot, selected, p)
    p = p or 4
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
        g.rectangle("fill", r.x + p, r.y + r.h - p, r.w - 2 * p, p)
    end
end

return HudTile
