-- src/glassbridge.lua - The glassworks' glass bridges (levelgen/rooms.lua,
-- "glass bridge"): the way crosses a pit of lava on a pane of glass one cell
-- thin. Rolled over gently it holds; a hard landing on it, or a hard hit
-- near it (its ring, src/resonance.lua), and it shatters. A few seconds
-- after, with the ball off it, the furnace pours it again: molten glass
-- runs out from both ends and sets (glowing as it cools).
--
-- level.glassBridges = { {x0, x1, y} } in cells: the pane's row

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local GlassBridge = {}

GlassBridge.REPOUR = 4      -- s after it broke (the ball off it) the pouring starts
GlassBridge.STEP = 0.05     -- s per cell poured
GlassBridge.GLOW = 1.2      -- s a poured cell glows

function GlassBridge.load(list)
    local out = {}
    for _, b in ipairs(list or {}) do
        if b.x0 and b.x1 and b.y then out[#out + 1] = { x0 = b.x0, x1 = b.x1, y = b.y, t = 0, pour = 0, glow = {} } end
    end
    return out
end

-- The next gap to pour: the missing cell nearest an end of what still stands
local function nextGap(level, b)
    local l, r = b.x0, b.x1
    while l <= b.x1 and level:getCellType(l, b.y) == T.GLASS do l = l + 1 end
    while r >= b.x0 and level:getCellType(r, b.y) == T.GLASS do r = r - 1 end
    if l > r then return nil end
    b.side = not b.side
    return b.side and l or r
end

function GlassBridge.update(Game, dt)
    local level, ball = Game.level, Game.ball
    if not (level and level.glassBridges and #level.glassBridges > 0) then return end
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    for _, b in ipairs(level.glassBridges) do
        for x, g in pairs(b.glow) do
            g = g - dt
            b.glow[x] = g > 0 and g or nil
        end
        local over = bx and bx >= (b.x0 - 2) * CS and bx <= (b.x1 + 3) * CS and by >= (b.y - 4) * CS and by <= (b.y + 30) * CS
        local gap = nextGap(level, b)
        if not gap then
            b.t = 0
        elseif over and b.t < GlassBridge.REPOUR then
            b.t = 0 -- (it waits for the ball to be off it)
        else
            b.t = b.t + dt
            if b.t >= GlassBridge.REPOUR then
                b.pour = b.pour + dt
                while b.pour >= GlassBridge.STEP and gap do
                    b.pour = b.pour - GlassBridge.STEP
                    local t = level:getCellType(gap, b.y)
                    -- (not into the ball, not over what lies there)
                    local inBall = bx and math.abs((gap + 0.5) * CS - bx) < 14 and math.abs((b.y + 0.5) * CS - by) < 14
                    if inBall then break end
                    if t == T.EMPTY or t == T.SAND or t == T.SMOKE or t == T.FIRE then
                        level:setCellType(gap, b.y, T.GLASS)
                        b.glow[gap] = GlassBridge.GLOW
                    end
                    gap = nextGap(level, b)
                end
                if not gap then
                    b.t, b.pour = 0, 0
                    local Sound = require("src.sound")
                    if Sound.play then pcall(Sound.play, "glass", 0.3, 0.8) end
                end
            end
        end
    end
end

-- Pour a bridge whole at once (bar the cells in the ball)
function GlassBridge.pourAll(level, ball)
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    for _, b in ipairs(level and level.glassBridges or {}) do
        for x = b.x0, b.x1 do
            local t = level:getCellType(x, b.y)
            local inBall = bx and math.abs((x + 0.5) * CS - bx) < 14 and math.abs((b.y + 0.5) * CS - by) < 14
            if not inBall and (t == T.EMPTY or t == T.SAND or t == T.SMOKE or t == T.FIRE) then
                level:setCellType(x, b.y, T.GLASS)
                b.glow[x] = GlassBridge.GLOW
            end
        end
        b.t, b.pour = 0, 0
    end
end

-- (a ball burnt in the lava goes back to its last lie - on the bridge it
-- broke, maybe: the furnace has poured it again by then)
require("src.events").on("lava_burned", function()
    local Game = package.loaded["src.game"]
    if Game and Game.level and Game.level.glassBridges then GlassBridge.pourAll(Game.level, Game.ball) end
end)

function GlassBridge.draw(level)
    for _, b in ipairs(level and level.glassBridges or {}) do
        for x, g in pairs(b.glow) do
            local k = g / GlassBridge.GLOW
            love.graphics.setColor(1, 0.45 + 0.4 * (1 - k), 0.1, 0.85 * k)
            love.graphics.rectangle("fill", x * CS, b.y * CS, CS, CS)
        end
    end
end

return GlassBridge
