-- src/stats_toggle.lua - A button under the sound button (top right, the
-- same size and box): shows / hides the numbers in the top left corner (FPS,
-- shots, the run's status line, the zoom). Kept with the settings
-- (progress.json "stats"); shown by default.

local StatsToggle = {}

local shown -- (nil: not read yet)

function StatsToggle.shown()
    if shown == nil then
        local ok, v = pcall(function() return require("src.progress").setting("stats", true) end)
        shown = not ok or v ~= false
    end
    return shown
end

function StatsToggle.set(v)
    shown = v and true or false
    pcall(function() require("src.progress").setSetting("stats", shown) end)
end

-- The button (screen pixels): right under the sound button
function StatsToggle.buttonRect()
    local r = require("src.sound").buttonRect()
    local s = r.w / 40
    return { x = r.x, y = r.y + r.h + 6 * s, w = r.w, h = r.h }
end

-- A press at (x, y): on the button it toggles. Returns true if so.
function StatsToggle.pressed(x, y)
    local r = StatsToggle.buttonRect()
    if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
        StatsToggle.set(not StatsToggle.shown())
        return true
    end
    return false
end

-- an "i", pixel by pixel
local GLYPH = { "..#..", ".....", ".##..", "..#..", "..#..", "..#..", ".###." }

function StatsToggle.drawButton()
    local r = StatsToggle.buttonRect()
    local s = r.w / 40
    local g = love.graphics
    g.push("all")
    g.origin()
    local HudTile = require("src.hud_tile")
    g.setColor(0.06, 0.06, 0.09, 0.7)
    HudTile.box(r.x, r.y, r.w, r.h, math.max(2, math.floor(HudTile.NOTCH * s)))
    local on = StatsToggle.shown()
    g.setColor(1, 1, 1, on and 0.9 or 0.45)
    local p = math.max(1, math.floor(3 * s + 0.5))
    local x0 = math.floor(r.x + r.w / 2 - 2.5 * p + 0.5)
    local y0 = math.floor(r.y + r.h / 2 - 3.5 * p + 0.5)
    for row, line in ipairs(GLYPH) do
        for col = 1, #line do
            if line:sub(col, col) == "#" then g.rectangle("fill", x0 + (col - 1) * p, y0 + (row - 1) * p, p, p) end
        end
    end
    g.pop()
end

return StatsToggle
