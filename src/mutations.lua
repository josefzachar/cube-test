-- src/mutations.lua - Mutations: ball properties (src/balls/props.lua) that
-- every ball you shoot gets, for the current level (lab toggles, a run's
-- rewards). Few parts, many combinations: ice + sand trail, blast on impact +
-- bouncy (a bouncing bomb), ...
--
-- Mutations.active is the set of property ids for the current level, set from
-- the level data; Balls.createBall gives them to every new ball.

local Props = require("src.balls.props")

local Mutations = {}

-- The properties a run or the lab can give to every ball
Mutations.LIST = {}
for _, p in ipairs(Props.LIST) do
    if p.mutation then Mutations.LIST[#Mutations.LIST + 1] = p end
end
local byId = {}
for _, m in ipairs(Mutations.LIST) do byId[m.id] = m end
Mutations.byId = byId

Mutations.active = {}

-- list: array of ids (old ids like "frost" are mapped, unknown ones ignored)
function Mutations.set(list)
    Mutations.active = {}
    for _, id in ipairs(list or {}) do
        id = Props.resolve(id)
        if byId[id] then Mutations.active[id] = true end
    end
end

function Mutations.has(id) return Mutations.active[Props.resolve(id) or id] == true end

function Mutations.activeList()
    local list = {}
    for _, m in ipairs(Mutations.LIST) do
        if Mutations.active[m.id] then list[#list + 1] = m end
    end
    return list
end

-- Give a new ball the active mutations
function Mutations.applyToBall(ball)
    if not ball or not ball.body then return end
    for _, m in ipairs(Mutations.LIST) do
        if Mutations.active[m.id] then Props.apply(ball, m.id) end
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
