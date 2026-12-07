-- src/lava.lua - Lava: a slow liquid that eats through sand and dirt
--
-- * flows like water, but more slowly
-- * melts the sand it touches into glass (src/glass.lua)
-- * eats the dirt it touches (it burns away); every bite costs it a
--   little heat, so a lava cell turns to stone after about 1 / SPEND_CHANCE
--   bites: lava can't eat a whole level, a pool burns a pit and crusts over
-- * stone stops it
-- * water boils off on it as steam; some of the water cools it to stone
--   (about 1 cell in 3), so a little water only steams; ice melts first
-- * a ball that falls in burns: the game puts it back where it last lay, one
--   penalty shot (src/game_update.lua). The ice ball and the frost mutation
--   cool the lava they touch to stone instead.

local CellTypes = require("src.cell_types")
local Events = require("src.events")

local T = CellTypes.TYPES
local EMPTY, LAVA, STONE = T.EMPTY, T.LAVA, T.STONE

local Lava = {}

Lava.FLOW_CHANCE = 0.45   -- chance per update that a lava cell that can move does
Lava.EAT_CHANCE = 0.015   -- chance per update to eat a sand / dirt neighbour
Lava.SPEND_CHANCE = 0.3   -- chance that a bite turns the lava cell to stone
Lava.GLASS_CHANCE = 0.04   -- chance per update to melt a sand neighbour into glass
Lava.COOL_CHANCE = 0.3    -- chance that a water cell boiling off on it turns it to stone

local EDIBLE = { [T.SAND] = true, [T.DIRT] = true, [T.TURF] = true, [T.SALT] = true } -- (rock salt melts)
local WATERY = { [T.WATER] = true, [T.SPRAY_WATER] = true }

-- Neighbours checked for reactions: below first (lava eats downwards most)
local NEIGHBOURS = { { 0, 1 }, { -1, 0 }, { 1, 0 }, { 0, -1 } }

local function move(level, x, y, nx, ny)
    level:setCellType(x, y, EMPTY)
    level:setCellType(nx, ny, LAVA)
    return true
end

-- Turn the lava at (x, y) to stone
function Lava.cool(level, x, y)
    if level:getCellType(x, y) ~= LAVA then return false end
    level:setCellType(x, y, STONE)
    return true
end

function Lava.update(cell, dt, level)
    local x, y = cell.x, cell.y
    local w, h = level.width, level.height

    -- Reactions with the neighbours
    local food
    for _, d in ipairs(NEIGHBOURS) do
        local nx, ny = x + d[1], y + d[2]
        if nx >= 0 and ny >= 0 and nx < w and ny < h then
            local t = level:getCellType(nx, ny)
            if WATERY[t] then
                -- the water boils off into steam; the lava cools to stone
                -- only now and then: it takes a lot of water to crust it
                require("src.fire").createSteam(level, nx, ny)
                if math.random() < Lava.COOL_CHANCE then
                    level:setCellType(x, y, STONE)
                    Events.emit("lava_cooled", { x = x, y = y, water = true })
                end
                return true
            elseif t == T.MUD and math.random() < 0.05 then
                -- lava bakes mud dry: earth
                level:setCellType(nx, ny, T.DIRT)
                return true
            elseif t == T.ICE or t == T.SNOW then
                level:setCellType(nx, ny, T.WATER)
                return true
            elseif t == T.POWDER then
                if require("src.powder").ignite(level, nx, ny) then return true end
            elseif t == T.BEAM then
                require("src.beam").ignite(level, nx, ny)
            elseif EDIBLE[t] and (d[2] >= 0 or t == T.SAND) then
                -- (sand that falls on lava burns too; dirt above stays a roof)
                food = food or { nx, ny }
            end
        end
    end

    -- sand melts into glass (src/glass.lua); dirt burns
    if food and level:getCellType(food[1], food[2]) == T.SAND then
        if math.random() < Lava.GLASS_CHANCE then
            level:setCellType(food[1], food[2], T.GLASS)
            Events.emit("glass_made")
            if math.random() < Lava.SPEND_CHANCE then level:setCellType(x, y, STONE) end
            return true
        end
    elseif food and math.random() < Lava.EAT_CHANCE then
        require("src.fire").createFire(level, food[1], food[2])
        if math.random() < Lava.SPEND_CHANCE then level:setCellType(x, y, STONE) end
        return true
    end

    -- Flow like water, but only some of the time
    local canMove = false
    if y < h - 1 then
        local below = level:getCellType(x, y + 1)
        local left = x > 0 and level:getCellType(x - 1, y + 1) == EMPTY
        local right = x < w - 1 and level:getCellType(x + 1, y + 1) == EMPTY
        local sideL = x > 0 and level:getCellType(x - 1, y) == EMPTY
        local sideR = x < w - 1 and level:getCellType(x + 1, y) == EMPTY
        canMove = below == EMPTY or left or right or sideL or sideR
        if canMove and math.random() < Lava.FLOW_CHANCE then
            if below == EMPTY then return move(level, x, y, x, y + 1) end
            if left and right then
                if math.random() < 0.5 then return move(level, x, y, x - 1, y + 1) end
                return move(level, x, y, x + 1, y + 1)
            end
            if left then return move(level, x, y, x - 1, y + 1) end
            if right then return move(level, x, y, x + 1, y + 1) end
            if sideL and sideR then
                if math.random() < 0.5 then return move(level, x, y, x - 1, y) end
                return move(level, x, y, x + 1, y)
            end
            if sideL then return move(level, x, y, x - 1, y) end
            return move(level, x, y, x + 1, y)
        end
    end

    -- Didn't change this frame but will: stay awake (chunks sleep otherwise)
    if canMove or food then level:wakeRect(x, y, x, y) end
    return false
end

-- Lava cells under the ball (centre and the cells its square covers)
local function lavaUnder(level, ball)
    local bx, by = ball.body:getPosition()
    local CS = CellTypes.SIZE
    local r = (ball.size or 20) * 0.35
    for _, o in ipairs({ { 0, 0 }, { -r, -r }, { r, -r }, { -r, r }, { r, r } }) do
        local gx, gy = math.floor((bx + o[1]) / CS), math.floor((by + o[2]) / CS)
        if level:getCellType(gx, gy) == LAVA then return true end
    end
    return false
end

-- Cool all lava within `radius` cells of the ball to stone; returns how many
function Lava.coolAround(level, ball, radius)
    local bx, by = ball.body:getPosition()
    local CS = CellTypes.SIZE
    local gx, gy = math.floor(bx / CS), math.floor(by / CS)
    local n = 0
    for cy = gy - radius, gy + radius do
        for cx = gx - radius, gx + radius do
            if Lava.cool(level, cx, cy) then n = n + 1 end
        end
    end
    return n
end

-- Is the ball in lava (after the ice ball / frost had their chance to cool
-- it)? Returns true if it burns.
function Lava.ballBurns(level, ball)
    if not (level and ball and ball.body) or not level.cellsByType then return false end
    local bucket = level.cellsByType[LAVA]
    if not bucket or next(bucket) == nil then return false end -- (no lava: nothing to check)
    if not lavaUnder(level, ball) then return false end
    -- (heat-proof: its material - metal - or its coating - red hot, its own
    -- lava trail; src/balls/materials.lua)
    if require("src.balls.materials").heatProof(ball) then return false end
    -- (a ball that melts - ice - melts in it instead: src/balls/status.lua)
    if require("src.balls.materials").of(ball).melts then return false end
    if require("src.balls.props").has(ball, "ice") then
        if Lava.coolAround(level, ball, 2) > 0 then
            Events.emit("lava_cooled")
            return false
        end
    end
    return true
end

return Lava
