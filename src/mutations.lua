-- src/mutations.lua - Mutations: modifiers that change every ball you shoot
--
-- Few parts, many combinations: each mutation is small on its own; together
-- (and with the ball types) they make new tools. Frost + water trail lays an
-- ice bridge behind the ball; blast on impact + sand trail buries what it
-- blows open; bouncy + blast on impact is a bouncing bomb.
--
-- Mutations.active is the set of active mutation ids for the current level
-- (set from the level data: lab toggles, or a run's rewards). Hooks:
--   Mutations.applyToBall(ball)          when a ball is created (src/balls)
--   Mutations.update(ball, dt, level)    every frame (Ball:updateStatus)
--   Mutations.onImpact(ball, speed, x, y) ball hits a terrain cell (collision)
--   Mutations.craterFactor()             multiplies crater speed thresholds

local CellTypes = require("src.cell_types")
local Events = require("src.events")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Mutations = {}

Mutations.LIST = {
    { id = "bouncy",       name = "Bouncy",          text = "balls bounce much more",                     color = { 0.95, 0.5, 0.9 } },
    { id = "frost",        name = "Frost touch",     text = "balls freeze water they touch",              color = { 0.6, 0.9, 1.0 } },
    { id = "sand_trail",   name = "Sand trail",      text = "balls drop sand behind them in flight",      color = { 0.95, 0.85, 0.5 } },
    { id = "water_trail",  name = "Water trail",     text = "balls drop water behind them in flight",     color = { 0.3, 0.55, 1.0 } },
    { id = "blast_impact", name = "Blast on impact", text = "a hard hit makes a small explosion",         color = { 1.0, 0.45, 0.15 } },
    { id = "digger",       name = "Digger",          text = "balls knock out sand and dirt more easily",  color = { 0.7, 0.5, 0.3 } },
}
local byId = {}
for _, m in ipairs(Mutations.LIST) do byId[m.id] = m end
Mutations.byId = byId

Mutations.active = {}

-- list: array of ids (unknown ids are ignored)
function Mutations.set(list)
    Mutations.active = {}
    for _, id in ipairs(list or {}) do
        if byId[id] then Mutations.active[id] = true end
    end
end

function Mutations.has(id) return Mutations.active[id] == true end

function Mutations.activeList()
    local list = {}
    for _, m in ipairs(Mutations.LIST) do
        if Mutations.active[m.id] then list[#list + 1] = m end
    end
    return list
end

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

function Mutations.applyToBall(ball)
    if not ball or not ball.body then return end
    if Mutations.has("bouncy") then
        for _, f in ipairs(ball.body:getFixtures()) do f:setRestitution(0.85) end
    end
end

-- Thresholds for knocking terrain loose are multiplied by this
function Mutations.craterFactor()
    return Mutations.has("digger") and 0.45 or 1
end

-- Called from the collision callback (world locked): only remember the hit
function Mutations.onImpact(ball, speed, x, y, vx, vy)
    if not ball or not Mutations.has("blast_impact") then return end
    if speed > 320 and (ball.blastCooldown or 0) <= 0 then
        -- centre the blast where the ball hit (a ball half-size ahead)
        if vx and speed > 0 then x, y = x + vx / speed * 10, y + vy / speed * 10 end
        ball.pendingBlast = { x = x, y = y }
        ball.blastCooldown = 0.6
    end
end

-- A small explosion: knocks out sand, dirt and ice (not stone), pushes and
-- cuts rigid bodies a little, sets off barrels
function Mutations.smallBlast(level, wx, wy)
    local R = 4
    local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
    local Collision = require("src.collision")
    local Fire = require("src.fire")
    for dy = -R, R do
        for dx = -R, R do
            local d = math.sqrt(dx * dx + dy * dy)
            local cx, cy = gx + dx, gy + dy
            local t = level:getCellType(cx, cy)
            if d <= R and (t == T.SAND or t == T.DIRT or t == T.ICE) then
                level:setCellType(cx, cy, T.EMPTY)
                if t ~= T.ICE then
                    local len = math.max(d, 0.5)
                    table.insert(Collision.sandToConvert, {
                        x = cx, y = cy, originalType = t, shouldConvert = true,
                        vx = dx / len * 300 + math.random(-60, 60), vy = dy / len * 300 - 200 + math.random(-60, 60),
                    })
                end
            end
        end
    end
    Fire.createExplosion(level, gx, gy, 2)
    if level.queueBlast then level:queueBlast(wx, wy, R * CS) end
    for _, barrel in ipairs(level.barrels or {}) do
        if barrel.body and not barrel.exploded and barrel.armed then
            local bx, by = barrel.body:getPosition()
            if (bx - wx) ^ 2 + (by - wy) ^ 2 < (R * CS * 2) ^ 2 then barrel.pendingExplosion = true end
        end
    end
    local Sound = require("src.sound")
    if Sound.playExplosion then Sound.playExplosion(R) end
    Events.emit("mutation_blast")
end

-- Cell right behind the ball (opposite to its velocity), or nil
local function cellBehind(ball)
    local x, y = ball.body:getPosition()
    local vx, vy = ball.body:getLinearVelocity()
    local sp = math.sqrt(vx * vx + vy * vy)
    if sp < 150 then return nil end
    return math.floor((x - vx / sp * 18) / CS), math.floor((y - vy / sp * 18) / CS)
end

function Mutations.update(ball, dt, level)
    if not level or not ball.body or next(Mutations.active) == nil then return end
    ball.blastCooldown = math.max(0, (ball.blastCooldown or 0) - dt)

    if ball.pendingBlast then
        local b = ball.pendingBlast
        ball.pendingBlast = nil
        Mutations.smallBlast(level, b.x, b.y)
    end

    if not ball.isLaunched then return end
    local x, y = ball.body:getPosition()
    local gx, gy = math.floor(x / CS), math.floor(y / CS)

    if Mutations.has("frost") then
        local froze = false
        for cy = gy - 2, gy + 2 do
            for cx = gx - 2, gx + 2 do
                local t = level:getCellType(cx, cy)
                if t == T.WATER then
                    level:setCellType(cx, cy, T.ICE)
                    froze = true
                elseif t == T.LAVA then
                    level:setCellType(cx, cy, T.STONE)
                    Events.emit("lava_cooled")
                end
            end
        end
        if froze then Events.emit("water_frozen") end
    end

    local trail = (Mutations.has("sand_trail") and T.SAND) or (Mutations.has("water_trail") and T.WATER)
    if trail then
        ball.trailTimer = (ball.trailTimer or 0) - dt
        if ball.trailTimer <= 0 then
            local cx, cy = cellBehind(ball)
            if cx and level:getCellType(cx, cy) == T.EMPTY then
                level:setCellType(cx, cy, trail)
                ball.trailTimer = 0.04
                -- both trails: alternate sand and water
                if Mutations.has("sand_trail") and Mutations.has("water_trail") then
                    ball.trailFlip = not ball.trailFlip
                    if ball.trailFlip then level:setCellType(cx, cy, T.WATER) end
                end
            end
        end
    end
end

-- Active mutations as chips in the top-right corner (screen space)
function Mutations.drawHUD(font)
    local list = Mutations.activeList()
    if #list == 0 then return end
    local prev = love.graphics.getFont()
    if font then love.graphics.setFont(font) end
    local f = love.graphics.getFont()
    local sw = love.graphics.getWidth()
    local y = 40
    for _, m in ipairs(list) do
        local w = f:getWidth(m.name) + 20
        local x = sw - w - 10
        love.graphics.setColor(0, 0, 0, 0.55)
        love.graphics.rectangle("fill", x, y, w, f:getHeight() + 8, 4, 4)
        love.graphics.setColor(m.color[1], m.color[2], m.color[3], 1)
        love.graphics.rectangle("fill", x + 4, y + 4, 4, f:getHeight())
        love.graphics.print(m.name, x + 12, y + 4)
        y = y + f:getHeight() + 12
    end
    love.graphics.setFont(prev)
end

return Mutations
