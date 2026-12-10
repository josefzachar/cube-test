-- src/resonance.lua - The glassworks' rule: glass rings. A hard hit (the
-- ball striking anything at speed) sends a ring out through the air, and
-- thin glass round it - panes, crusts, glass icicles, at most two cells
-- thick - shatters a moment later. Thick glass only hums. A loud shot opens
-- a pane you couldn't reach, or drops a glass crust into the lava under it.
-- Only in the glassworks (level.theme "glass").
--
--   Resonance.impact(ball, speed, x, y)  from Props.onImpact (world locked: queued)
--   Resonance.update(Game, dt)           every frame (src/game_update.lua)
--   Resonance.draw(level)                the rings (level.lua)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Resonance = {}

Resonance.SPEED = 600      -- px/s: a hit this hard rings
Resonance.RADIUS = 8       -- cells the ring reaches
Resonance.DELAY = 0.12     -- s from the hit to the glass going
Resonance.MAX = 60         -- cells at most a ring breaks
Resonance.THIN = 2

local pending, rings = {}, {}
local current -- (the level the queue belongs to)

function Resonance.impact(ball, speed, x, y)
    if speed < Resonance.SPEED then return end
    local Game = package.loaded["src.game"]
    local level = Game and Game.level
    if not (level and level.theme == "glass") then return end
    if (ball and (ball.ringCooldown or 0) > 0) then return end
    if ball then ball.ringCooldown = 0.4 end
    current = level
    pending[#pending + 1] = { x = x, y = y, t = 0 }
end

-- A glass cell at most THIN thick across or up and down
local function thin(level, gx, gy)
    if level:getCellType(gx, gy) ~= T.GLASS then return false end
    local function run(dx, dy)
        local n = 0
        while n < 4 and level:getCellType(gx + dx * (n + 1), gy + dy * (n + 1)) == T.GLASS do n = n + 1 end
        return n
    end
    return math.min(1 + run(0, 1) + run(0, -1), 1 + run(1, 0) + run(-1, 0)) <= Resonance.THIN
end

function Resonance.update(Game, dt)
    local level = Game.level
    if level ~= current then pending, rings = {}, {}; current = level end
    if not level then return end
    local ball = Game.ball
    if ball and ball.ringCooldown then ball.ringCooldown = math.max(0, ball.ringCooldown - dt) end
    local kept = {}
    for _, p in ipairs(pending) do
        p.t = p.t + dt
        if p.t >= Resonance.DELAY then
            rings[#rings + 1] = { x = p.x, y = p.y, t = 0 }
            local gx, gy = math.floor(p.x / CS), math.floor(p.y / CS)
            local R = Resonance.RADIUS
            local list = {}
            for dy = -R, R do
                for dx = -R, R do
                    if dx * dx + dy * dy <= R * R and thin(level, gx + dx, gy + dy) then list[#list + 1] = { gx + dx, gy + dy } end
                end
            end
            local n = 0
            for _, c in ipairs(list) do
                if n >= Resonance.MAX then break end
                n = n + require("src.glass").shatter(level, c[1], c[2], 0, 0, -60, 0)
            end
        else
            kept[#kept + 1] = p
        end
    end
    pending = kept
    local rk = {}
    for _, r in ipairs(rings) do
        r.t = r.t + dt
        if r.t < 0.4 then rk[#rk + 1] = r end
    end
    rings = rk
end

function Resonance.draw(level)
    if level ~= current then return end
    for _, r in ipairs(rings) do
        local k = r.t / 0.4
        love.graphics.setColor(0.75, 1, 0.9, (1 - k) * 0.5)
        love.graphics.setLineWidth(2)
        love.graphics.circle("line", r.x, r.y, Resonance.RADIUS * CS * k)
    end
    love.graphics.setLineWidth(1)
end

return Resonance
