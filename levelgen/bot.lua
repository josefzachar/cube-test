-- levelgen/bot.lua - Plays a generated level to check it can be finished and to find par
--
-- Beam search over shots: from every position in the beam it tries a fan of
-- angles x powers (per ball type), simulated in the real engine (levelgen/sim).
-- Rest positions are ranked by an "effort distance" to the hole that treats
-- diggable/breakable cells as expensive but passable, so the search is drawn
-- towards gates it has to break. Terrain changes (craters, broken gates) are
-- carried along each line of play.
--
-- Runs as a coroutine: call bot:update(budgetSeconds) every frame.

local Sim = require("levelgen.sim")
local Balls = require("src.balls")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Bot = {}
Bot.__index = Bot

-- Digging costs a lot more than going around, so the heuristic follows the
-- real route (through gaps) and only goes through terrain when it has to (gates)
local STEP_COST = {
    [T.EMPTY] = 1, [T.WATER] = 2, [T.SPRAY_WATER] = 2, [T.WIN_HOLE] = 1,
    [T.LAVA] = 40, [T.GOLD] = 300, [T.NUGGET] = 1, [T.SAND] = 20, [T.DIRT] = 60, [T.ICE] = 60, [T.STONE] = 300, [T.GLASS] = 150, [T.TURF] = 60, [T.MUD] = 40, [T.PIPE] = 300, [T.SALT] = 100, [T.SNOW] = 10,
}

-- Dijkstra from the hole over all cells with STEP_COST (binary heap)
local function effortField(grid, hole)
    local w, h, cells = grid.w, grid.h, grid.cells
    local dist = {}
    local heap, n = {}, 0
    local function push(d, i)
        n = n + 1
        local k = n
        heap[k] = { d, i }
        while k > 1 do
            local p = math.floor(k / 2)
            if heap[p][1] <= heap[k][1] then break end
            heap[p], heap[k] = heap[k], heap[p]
            k = p
        end
    end
    local function pop()
        local top = heap[1]
        heap[1] = heap[n]; heap[n] = nil; n = n - 1
        local k = 1
        while true do
            local l, r, m = 2 * k, 2 * k + 1, k
            if l <= n and heap[l][1] < heap[m][1] then m = l end
            if r <= n and heap[r][1] < heap[m][1] then m = r end
            if m == k then break end
            heap[m], heap[k] = heap[k], heap[m]
            k = m
        end
        return top
    end
    local src = hole.y * w + hole.x + 1
    dist[src] = 0
    push(0, src)
    while n > 0 do
        local top = pop()
        local d, i = top[1], top[2]
        if d == dist[i] then
            local x, y = (i - 1) % w, math.floor((i - 1) / w)
            for k = 1, 4 do
                local nx, ny = x, y
                if k == 1 then nx = x - 1 elseif k == 2 then nx = x + 1 elseif k == 3 then ny = y - 1 else ny = y + 1 end
                if nx > 0 and ny > 0 and nx < w - 1 and ny < h - 2 then
                    local ni = ny * w + nx + 1
                    local c = STEP_COST[cells[ni]] or 20
                    local nd = d + c
                    if dist[ni] == nil or nd < dist[ni] then
                        dist[ni] = nd
                        push(nd, ni)
                    end
                end
            end
        end
    end
    return dist
end

Bot.effortField = effortField

local BALL_TYPES = {
    standard = Balls.TYPES.STANDARD, heavy = Balls.TYPES.HEAVY, exploding = Balls.TYPES.EXPLODING,
    sticky = Balls.TYPES.STICKY, spraying = Balls.TYPES.SPRAYING, bullet = Balls.TYPES.BULLET,
    ice = Balls.TYPES.ICE_BALL, water = Balls.TYPES.WATER_BALL, growing = Balls.TYPES.GROWING_BALL,
}
local BALL_ORDER = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }

-- Balls the bot tries from a position: the ones owned there (level balls plus
-- balls found in chests), unless a single ball is forced in the parameters
local function ballTypesFor(params, owned)
    if params.botBall ~= "auto" then return { { name = params.botBall, type = BALL_TYPES[params.botBall] } } end
    local list = {}
    for _, name in ipairs(BALL_ORDER) do
        if owned[name] then list[#list + 1] = { name = name, type = BALL_TYPES[name] } end
    end
    return list
end

local function ownedKey(owned)
    local k = ""
    for _, name in ipairs(BALL_ORDER) do if owned[name] then k = k .. name:sub(1, 1) end end
    return k
end

function Bot.new(result, settledGrid, params)
    local self = setmetatable({}, Bot)
    self.result = result
    self.grid = settledGrid
    self.params = params
    self.status = "starting"
    self.shots = 0
    self.depth = 0
    self.par = nil
    self.winningLine = nil
    self.explored = {}      -- rest points {x, y, depth}
    self.bestEffort = nil
    self.startTime = love.timer.getTime()
    self.co = coroutine.create(function() self:search() end)
    return self
end

function Bot:search()
    if not self.result.hole then
        self.status = "no hole"
        return
    end
    self.status = "building world"
    local sim = Sim.newWorld(self.grid, self.result)
    local w = self.grid.w
    local effort = effortField(self.grid, self.result.hole)
    local function fieldAt(field, px, py)
        local gx, gy = math.floor(px / CS), math.floor(py / CS)
        return field[gy * w + gx + 1] or math.huge
    end

    -- If the gate needs a ball the player only finds in a chest, the bot has to
    -- fetch it first: until it owns a solver, positions are ranked by the way
    -- to that chest and on
    local solvers = self.result.gateSolvers
    local chests = self.result.chests or {}
    local function ownsSolver(owned)
        if not solvers then return true end
        for _, b in ipairs(solvers) do if owned[b] then return true end end
        return false
    end
    local neededChest
    if solvers then
        for _, c in ipairs(chests) do
            for _, b in ipairs(solvers) do if c.ball == b then neededChest = c end end
        end
    end
    local chestEffort, chestToHole
    if neededChest then
        chestEffort = effortField(self.grid, { x = math.floor(neededChest.x / CS), y = math.floor(neededChest.y / CS) })
        chestToHole = fieldAt(effort, neededChest.x, neededChest.y)
    end
    local function score(x, y, owned)
        if neededChest and not ownsSolver(owned) then return fieldAt(chestEffort, x, y) + chestToHole end
        return fieldAt(effort, x, y)
    end

    local p = self.params
    local angles = {}
    for k = 0, p.botAngles - 1 do angles[#angles + 1] = (k + 0.5) / p.botAngles * math.pi * 2 end
    local powers = {}
    for k = 0, p.botPowers - 1 do
        local t = p.botPowers == 1 and 1 or k / (p.botPowers - 1)
        powers[#powers + 1] = 250 * (2000 / 250) ^ t
    end

    -- Close to the hole the coarse fan is too rough to drop the ball in, so add
    -- a dense "putting" sweep aimed at the hole: rolls and lobs, fine powers
    local hole = self.result.hole
    local holeX, holeY = (hole.x + 0.5) * CS, (hole.y - 1.5) * CS
    local PUTT_RANGE = 45 * CS
    local puttPowers = {}
    for k = 0, 11 do puttPowers[#puttPowers + 1] = 120 * (1400 / 120) ^ (k / 11) end
    local function shotsFor(node)
        local list = {}
        for _, a in ipairs(angles) do
            for _, pw in ipairs(powers) do list[#list + 1] = { a, pw } end
        end
        local dx, dy = holeX - node.x, holeY - node.y
        if dx * dx + dy * dy < PUTT_RANGE * PUTT_RANGE then
            local toward = math.atan2(dy, dx)
            for k = -6, 6 do
                for _, pw in ipairs(puttPowers) do list[#list + 1] = { toward + k * 0.06, pw } end
            end
            -- lobs: 20..70 degrees above the horizontal, towards the hole
            for k = 0, 5 do
                local elev = math.rad(20 + k * 10)
                local a = dx >= 0 and -elev or (math.pi + elev)
                for _, pw in ipairs(puttPowers) do list[#list + 1] = { a, pw } end
            end
        end
        return list
    end

    local start = self.result.start
    local owned = {}
    for _, name in ipairs(BALL_ORDER) do owned[name] = self.result.balls[name] or false end
    local beam = { { x = (start.x + 0.5) * CS, y = (start.y + 0.5) * CS, delta = {}, line = {},
                     owned = owned, opened = {} } }
    self.bestEffort = score(beam[1].x, beam[1].y, owned)
    local visited = {}

    for depth = 1, p.botMaxShots do
        self.depth = depth
        self.status = "searching"
        local candidates = {}
        for _, node in ipairs(beam) do
            for _, ball in ipairs(ballTypesFor(p, node.owned)) do
                for _, sp in ipairs(shotsFor(node)) do
                    local angle, power = sp[1], sp[2]
                    local res = sim:shot(node.delta, {
                        ballType = ball.type, x = node.x, y = node.y,
                        angle = angle, power = power, record = true,
                        openedChests = node.opened,
                        growth = node.growth,
                    })
                    self.shots = self.shots + 1
                    local shot = { ball = ball.name, angle = angle, power = power, path = res.path }
                    local line = {}
                    for i, s in ipairs(node.line) do line[i] = s end
                    line[#line + 1] = shot
                    if res.won then
                        self.par = depth
                        self.winningLine = line
                        self.status = "solved"
                        self.elapsed = love.timer.getTime() - self.startTime
                        return
                    end
                    if not res.lost then
                        -- The growing ball keeps its size between shots
                        local growth = node.growth
                        if ball.name == "growing" then growth = res.growth end
                        -- Chests opened by this shot: remember them and the balls they give
                        local newOwned, newOpened = node.owned, node.opened
                        if #res.openedChests > 0 then
                            newOwned, newOpened = {}, {}
                            for k, v in pairs(node.owned) do newOwned[k] = v end
                            for k, v in pairs(node.opened) do newOpened[k] = v end
                            for _, i in ipairs(res.openedChests) do
                                newOpened[i] = true
                                local b = chests[i] and chests[i].ball
                                if b and BALL_TYPES[b] then newOwned[b] = true end
                            end
                            shot.chest = true
                        end
                        local e = score(res.x, res.y, newOwned)
                        self.explored[#self.explored + 1] = { x = res.x, y = res.y, depth = depth }
                        if e < self.bestEffort then self.bestEffort = e end
                        local key = math.floor(res.x / 30) .. ":" .. math.floor(res.y / 30) .. ":"
                            .. (next(res.delta) and "d" or "") .. ownedKey(newOwned)
                        if not visited[key] then
                            visited[key] = true
                            candidates[#candidates + 1] = { x = res.x, y = res.y, delta = res.delta, line = line,
                                                            owned = newOwned, opened = newOpened, effort = e,
                                                            growth = growth }
                        end
                    end
                end
            end
        end
        if #candidates == 0 then break end
        table.sort(candidates, function(a, b) return a.effort < b.effort end)
        beam = {}
        for i = 1, math.min(p.botBeam, #candidates) do beam[i] = candidates[i] end
    end
    self.status = "not solved"
    self.elapsed = love.timer.getTime() - self.startTime
end

-- Advance the search for up to `budget` seconds
function Bot:update(budget)
    if coroutine.status(self.co) == "dead" then return false end
    local deadline = love.timer.getTime() + budget
    while love.timer.getTime() < deadline and coroutine.status(self.co) ~= "dead" do
        local ok, err = coroutine.resume(self.co)
        if not ok then
            self.status = "error"
            self.error = debug.traceback(self.co, err)
            print(self.error)
            return false
        end
    end
    return coroutine.status(self.co) ~= "dead"
end

function Bot:isDone()
    return coroutine.status(self.co) == "dead"
end

return Bot
