-- levelgen/course.lua - Chains rooms (levelgen/rooms.lua) into a level
--
-- start room -> N middle rooms (some of them gates) -> green
--
-- The rooms run in rows like a snake: the first row goes left to right; when
-- a row is about as wide as `Width`, a shaft takes the course down and the
-- next row comes back right to left (its rooms mirrored), and so on. Within a
-- row each room is shifted up or down so its entry floor meets the previous
-- room's exit floor. `Height` sets the room height (taller rooms: more room
-- for lobs, deeper drops). Rock near the chambers becomes dirt (gates and
-- designed stone stay as they are). A gate that needs a special ball gets that
-- ball from a treasure room placed right before it, or from the start.
--
-- Course.generate(params) returns the same result as Generator.generate, so the
-- tool, the bot, export and the game all work with it.

local Grid = require("levelgen.grid")
local Rooms = require("levelgen.rooms")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Course = {}

local ALL_BALLS = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }
local PAD = 3 -- rock around the course

-- Gold veins: blobs of 6-12 ore cells in the rock right by the chambers
-- (1-3 cells deep, never designed cells). Every other vein goes within reach
-- of a barrel's blast, so there is a way to break it.
function Course.placeGold(grid, keep, depth, rng, count, barrels)
    if count <= 0 then return 0 end
    local w = grid.w
    local function ok(i)
        local t = grid.cells[i]
        return (t == T.STONE or t == T.DIRT) and not keep[i] and depth[i] and depth[i] >= 1 and depth[i] <= 3
    end
    local all = {}
    for i = 1, #grid.cells do if ok(i) then all[#all + 1] = i end end
    if #all == 0 then return 0 end
    local placed = 0
    for v = 1, count do
        local pool = all
        if v % 2 == 1 and barrels and #barrels > 0 then
            local b = barrels[rng:random(1, #barrels)]
            local bx, by = math.floor(b.x / 10), math.floor(b.y / 10)
            pool = {}
            for _, i in ipairs(all) do
                local x, y = (i - 1) % w, math.floor((i - 1) / w)
                if (x - bx) ^ 2 + (y - by) ^ 2 <= 81 then pool[#pool + 1] = i end
            end
            if #pool == 0 then pool = all end
        end
        local seed = pool[rng:random(1, #pool)]
        local size = rng:random(6, 12)
        local blob, frontier, n = { [seed] = true }, { seed }, 0
        while #frontier > 0 and n < size do
            local i = table.remove(frontier, rng:random(1, #frontier))
            if grid.cells[i] ~= T.GOLD and ok(i) then
                grid.cells[i] = T.GOLD
                n = n + 1
                local x = (i - 1) % w
                for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                    local jx = (j - 1) % w
                    if j >= 1 and j <= #grid.cells and math.abs(jx - x) <= 1 and not blob[j] then
                        blob[j] = true
                        frontier[#frontier + 1] = j
                    end
                end
            end
        end
        placed = placed + n
    end
    return placed
end

-- Creatures (src/creatures.lua): a few colonies of bats under the ceilings
-- of tall chambers; a spark beetle now and then on the ground some way from
-- an explosive barrel (p.beetles = chance per barrel, at most 2)
function Course.placeCreatures(grid, keep, rng, p, result)
    local w, h = grid.w, grid.h
    result.bats, result.beetles, result.traders, result.lizards = {}, {}, {}, {}
    local function free(x, y) return grid:get(x, y) == T.EMPTY end
    local function rock(x, y) local t = grid:get(x, y); return t ~= nil and not Grid.PASSABLE[t] end
    local function nearTee(x, y) return result.start and math.abs(result.start.x - x) < 12 and math.abs(result.start.y - y) < 10 end
    -- bats: ceiling cells with a lot of air below
    local colonies = p.bats or 3
    for _ = 1, colonies * 150 do
        if #result.bats >= colonies * 3 then break end
        local x, y = rng:random(3, w - 4), rng:random(3, h - 12)
        if free(x, y) and rock(x, y - 1) and not nearTee(x, y) then
            local open = true
            for k = 1, 8 do if not free(x, y + k) then open = false end end
            if open then
                for dx = 0, rng:random(1, 3) - 1 do
                    if free(x + dx * 2, y) and rock(x + dx * 2, y - 1) then result.bats[#result.bats + 1] = { x = x + dx * 2, y = y } end
                end
            end
        end
    end
    -- the trader (a mole, src/creatures.lua): now and then one, sitting on
    -- flat dry ground well away from the tee, room over it
    if rng:random() < (p.trader or 0) and result.start then
        local spots = {}
        for y = 4, h - 4 do
            for x = 4, w - 5 do
                if free(x, y) and rock(x, y + 1) and (math.abs(x - result.start.x) + math.abs(y - result.start.y)) > 45 then
                    local ok = true
                    for dx = -2, 2 do
                        if not rock(x + dx, y + 1) then ok = false; break end
                        for dy = 0, 3 do if not free(x + dx, y - dy) then ok = false end end
                    end
                    if ok then spots[#spots + 1] = { x = x, y = y } end
                end
            end
        end
        if #spots > 0 then result.traders[1] = spots[rng:random(1, #spots)] end
    end
    -- lizards (the desert) / snow hares (the ice caves) / salamanders (the
    -- fire caves): on the open floors,
    -- 3-5 of them (their own random numbers: the rest stays as it was)
    if p.theme == "desert" or p.theme == "ice" or p.theme == "volcanic" or p.theme == "bog" or p.theme == "salt" or p.theme == "glass" then
        local lr = love.math.newRandomGenerator((p.seed or 1) * 911 + 3)
        local want = lr:random(3, 5)
        for _ = 1, 1500 do
            if #result.lizards >= want then break end
            local x, y = lr:random(4, w - 5), lr:random(4, h - 4)
            if free(x, y) and rock(x, y + 1) and not nearTee(x, y) then
                local ok = true
                for dx = -1, 1 do
                    if not rock(x + dx, y + 1) or not free(x + dx, y) or not free(x + dx, y - 2) then ok = false; break end
                end
                for _, l in ipairs(result.lizards) do if math.abs(l.x - x) < 25 and math.abs(l.y - y) < 15 then ok = false end end
                if ok then result.lizards[#result.lizards + 1] = { x = x, y = y, kind = (p.theme == "ice" and "hare") or (p.theme == "volcanic" and "salamander") or (p.theme == "bog" and "frog") or (p.theme == "salt" and "rat") or (p.theme == "glass" and "snail") or nil } end
            end
        end
    end
    -- geysers (the fire caves): 4-6 hot cracks in open floors, steam and
    -- fire by turns - a jet of steam or a tongue of flame every few seconds
    -- that throws a ball up (src/gas.lua: vents)
    if p.theme == "volcanic" then
        local gr = love.math.newRandomGenerator((p.seed or 1) * 677 + 5)
        local want, placed = gr:random(4, 6), 0 -- (about half of them fire: they spit flame)
        result.vents = result.vents or {}
        for _ = 1, 3000 do
            if placed >= want then break end
            local x, y = gr:random(6, w - 7), gr:random(20, h - 4)
            local ok = rock(x, y) and not nearTee(x, y - 1) and not (result.start and math.abs(result.start.x - x) < 16)
            if ok then
                for dx = -1, 2 do
                    if not rock(x + dx, y) or not free(x + dx, y - 1) then ok = false; break end
                end
                for dy = 1, 12 do if ok and not free(x, y - dy) then ok = false end end
                for _, v in ipairs(result.vents) do if math.abs(v.x - x) < 30 and math.abs(v.y - y) < 20 then ok = false end end
            end
            if ok then
                -- (a geyser: its jet drawn, not steam cells - src/gas.lua)
                local steam = placed % 2 == 0
                result.vents[#result.vents + 1] = { x = x, y = y, kind = steam and "steam" or "fire", geyser = steam or nil }
                placed = placed + 1
            end
        end
    end
    -- mushrooms (the plain caves): 3-5 on open floors, a stalk 4-8 tall,
    -- a cap 5-7 wide - room over the cap to bounce
    if (p.theme or "classic") == "classic" then
        result.mushrooms = {}
        local mr = love.math.newRandomGenerator((p.seed or 1) * 1213 + 9)
        local want = mr:random(3, 5)
        for _ = 1, 2000 do
            if #result.mushrooms >= want then break end
            local x, y = mr:random(6, w - 7), mr:random(14, h - 3)
            local mh, mw = mr:random(4, 8), mr:random(5, 7)
            local ok = rock(x, y) and free(x, y - 1) and not nearTee(x, y - 1)
            if ok then
                for dy = 1, mh + 8 do if not free(x, y - dy) then ok = false; break end end
            end
            if ok then
                local half = math.floor(mw / 2)
                for dx = -half - 1, half + 1 do
                    for dy = mh - 1, mh + 6 do if not free(x + dx, y - dy) then ok = false end end
                end
            end
            if ok then for _, m in ipairs(result.mushrooms) do if math.abs(m.x - x) < 20 and math.abs(m.y - y) < 20 then ok = false end end end
            if ok then result.mushrooms[#result.mushrooms + 1] = { x = x, y = y, w = mw, h = mh } end
        end
    end
    -- logs (the bog) / ice floes (the ice caves): on open water 10+ cells
    -- wide, 1-3 a level. (The ice caves froze their water over: a wide
    -- frozen pond is broken open again for its floes.)
    if p.theme == "ice" then
        for y = 3, h - 3 do
            local run = 0
            for x = 1, w - 1 do
                if grid:get(x, y) == T.ICE and grid:get(x, y + 1) == T.WATER and free(x, y - 1) and x < w - 1 then run = run + 1
                else
                    if run >= 14 then
                        for xx = x - run, x - 1 do grid:set(xx, y, T.WATER) end
                    end
                    run = 0
                end
            end
        end
    end
    if p.theme == "bog" or p.theme == "ice" then
        result.logs = {}
        local lgr = love.math.newRandomGenerator((p.seed or 1) * 389 + 7)
        local spans = {}
        for y = 3, h - 3 do
            local run = 0
            for x = 1, w - 2 do
                if grid:get(x, y) == T.WATER and free(x, y - 1) and free(x, y - 2) then run = run + 1
                else
                    if run >= 10 then spans[#spans + 1] = { x0 = x - run, x1 = x - 1, y = y } end
                    run = 0
                end
            end
        end
        local want = math.min(#spans, lgr:random(1, 3))
        for k = 1, want do
            local sp = table.remove(spans, lgr:random(1, #spans))
            local lw = math.min(lgr:random(6, 9), sp.x1 - sp.x0 - 1)
            local lx = lgr:random(sp.x0, sp.x1 - lw + 1)
            result.logs[#result.logs + 1] = { x = lx, y = sp.y - 1, w = lw, kind = p.theme == "ice" and "ice" or nil }
        end
    end
    -- beetles: 12-30 cells from an explosive barrel, on the same ground
    for _, b in ipairs(result.barrels or {}) do
        if #result.beetles >= 2 then break end
        if (b.kind or "explosive") == "explosive" and rng:random() < (p.beetles or 0.35) then
            local bx, by = math.floor(b.x / 10), math.floor((b.y + 14) / 10) - 1
            for _ = 1, 12 do
                local x = bx + (rng:random() < 0.5 and -1 or 1) * rng:random(12, 30)
                for y = by - 6, by + 6 do
                    if free(x, y) and free(x, y - 1) and rock(x, y + 1) and not nearTee(x, y) then
                        result.beetles[#result.beetles + 1] = { x = x, y = y }
                        goto placed
                    end
                end
            end
            ::placed::
        end
    end
end

-- The theme's snow drifts and sand piles come after the objects were placed:
-- a barrel stood buried in a drift, Box2D shot it out of the snow and it
-- went off before the ball came (the rock wall's barrel: the wall stayed
-- shut). The drift keeps a hole where an object stands.
function Course.clearObjects(grid, result)
    local function clear(x0, y0, x1, y1)
        for y = y0, y1 do
            for x = x0, x1 do
                local t = grid:get(x, y)
                if t == T.SNOW or t == T.SAND then grid:set(x, y, T.EMPTY) end
            end
        end
    end
    for _, b in ipairs(result.barrels or {}) do -- (20 x 27 px, its bottom at y + 14)
        local gx, foot = math.floor(b.x / 10), math.floor((b.y + 14) / 10)
        clear(gx - 1, foot - 3, gx + 1, foot - 1)
    end
    for _, c in ipairs(result.chests or {}) do
        local gx, foot = math.floor(c.x / 10), math.floor((c.y + 9) / 10)
        clear(gx - 1, foot - 2, gx + 1, foot - 1)
    end
    for _, b in ipairs(result.boulders or {}) do -- (a 60 px circle round its centre)
        local gx, gy = math.floor(b.x / 10), math.floor(b.y / 10)
        clear(gx - 3, gy - 3, gx + 3, gy + 2)
    end
end

-- Coins: `groups` groups hanging in the air, each one of
-- * an arc of up to 5 coins in open air (fly through it)
-- * 3 coins a few cells above a lava pool
-- * 1-2 coins right under the ceiling
-- Never inside terrain, water or lava, nor next to the tee.
function Course.placeCoins(grid, rng, groups, tee)
    local coins = {}
    if groups <= 0 then return coins end
    local w, h = grid.w, grid.h
    local taken = {}
    local function clear(x, y)
        for dy = -1, 1 do
            for dx = -1, 1 do
                if grid:get(x + dx, y + dy) ~= T.EMPTY then return false end
            end
        end
        if tee and (x - tee.x) ^ 2 + (y - tee.y) ^ 2 < 36 then return false end
        return not taken[y * w + x]
    end
    local function put(x, y)
        taken[y * w + x] = true
        coins[#coins + 1] = { x = (x + 0.5) * 10, y = (y + 0.5) * 10 }
    end
    -- open cells, lava surface, cells under a ceiling
    local open, lava, ceiling = {}, {}, {}
    for y = 2, h - 3 do
        for x = 2, w - 3 do
            local t = grid:get(x, y)
            if t == T.EMPTY and clear(x, y) then
                open[#open + 1] = { x, y }
                if grid:isSolid(x, y - 2) then ceiling[#ceiling + 1] = { x, y } end
            elseif t == T.LAVA and grid:get(x, y - 1) == T.EMPTY then
                lava[#lava + 1] = { x, y }
            end
        end
    end
    if #open == 0 then return coins end
    for _ = 1, groups do
        local roll = rng:random()
        if roll < 0.3 and #lava > 0 then
            local c = lava[rng:random(1, #lava)]
            local y = c[2] - rng:random(3, 5)
            for k = -1, 1 do
                if clear(c[1] + k * 3, y) then put(c[1] + k * 3, y) end
            end
        elseif roll < 0.5 and #ceiling > 0 then
            local c = ceiling[rng:random(1, #ceiling)]
            put(c[1], c[2])
            if clear(c[1] + 3, c[2]) then put(c[1] + 3, c[2]) end
        else
            local c = open[rng:random(1, #open)]
            local dir = rng:random() < 0.5 and -1 or 1
            for k = -2, 2 do
                local x, y = c[1] + k * 3 * dir, c[2] + math.floor(0.5 * k * k + 0.5)
                if clear(x, y) then put(x, y) end
            end
        end
    end
    return coins
end

Course.PORTAL_FAR = 60 -- cells along the way from the tee, at least, to an extra portal
Course.PORTALS_MIN_ROOMS = 4 -- plain rooms on the way, at least, for a second portal

-- Which rooms, in order. Returns a list of {name, build}
function Course.plan(rng, p)
    local count = p.roomCount or 5
    local gates = math.min(p.roomGates or 1, count)
    -- spread the gates over the middle rooms, never the first one
    local isGate = {}
    local slots = {}
    for i = 2, count do slots[#slots + 1] = i end
    if count == 1 then slots = { 1 } end
    for _ = 1, gates do
        if #slots == 0 then break end
        local k = rng:random(1, #slots)
        isGate[slots[k]] = true
        table.remove(slots, k)
    end
    local plan = { { name = "start", build = function(r) return Rooms.start(r, p.startVariant) end } }
    if p.roomPlan then -- the middle rooms given by name (the run's first holes;
        -- the tools: --set "roomPlan=lava river,gas dome")
        local names = p.roomPlan
        if type(names) == "string" then
            names = {}
            for name in p.roomPlan:gmatch("[^,]+") do names[#names + 1] = name end
        end
        for _, name in ipairs(names) do plan[#plan + 1] = { name = name, build = assert(Rooms.ALL[name], "no room " .. name) } end
        plan[#plan + 1] = { name = "green", build = function(r) return Rooms.green(r, p.greenVariant) end }
        return plan
    end
    -- weights: the theme's, rooms already in this hole much rarer, rooms of
    -- the last hole (p.avoidRooms) rarer
    local themeBias = p.theme and require("levelgen.themes").ROOMS[p.theme] or {}
    local used = {}
    for i = 1, count do
        local list = isGate[i] and Rooms.GATES or Rooms.PLAIN
        if i == 1 and p.featureFirst and not isGate[i] then list = Rooms.FEATURES end
        local bias = {}
        for _, r in ipairs(list) do
            -- (a biome's own room - only = its biome - comes often, and may come twice)
            local own = r.only and p.theme and r.only[p.theme]
            bias[r.name] = (themeBias[r.name] or 1) * (own and Rooms.OWN_WEIGHT or 1)
                * (used[r.name] and (own and 0.35 or 0.04) or 1)
                -- (the level's flavour: levelgen/run.lua Run.FLAVOURS)
                * ((p.flavourRooms and p.flavourRooms[r.name]) or 1)
                * ((p.avoidRooms and p.avoidRooms[r.name]) and 0.4 or 1)
                -- (a room that belongs to some biomes only: not in the others)
                * ((r.only and p.theme and not r.only[p.theme]) and 0 or 1)
                -- (a hard room only from this level of a run on; the tools take it any time)
                * ((r.minStage and p.stage and p.stage < r.minStage) and 0 or 1)
                -- (and in a hot biome only from minStageHot on: lava instead of water)
                * ((r.minStageHot and p.stage and p.stage < r.minStageHot and (p.theme == "volcanic" or p.theme == "glass")) and 0 or 1)
        end
        local def = Rooms.pick(rng, list, bias)
        used[def.name] = true
        plan[#plan + 1] = { name = def.name, build = def.build }
    end
    -- (p.forceFork: one portal and two ways to it - a fork on the way)
    if p.forceFork and #plan >= 2 then
        local has = false
        for _, s in ipairs(plan) do if s.name == "fork" then has = true end end
        if not has then
            local slots = {}
            for k = 2, #plan do if not isGate[k - 1] then slots[#slots + 1] = k end end
            if #slots > 0 then plan[slots[rng:random(1, #slots)]] = { name = "fork", build = Rooms.fork } end
        end
    end
    -- a great hall somewhere in the middle (p.bigRoom: chance a level; room to fly)
    if p.bigRoom and rng:random() < p.bigRoom and #plan >= 2 then
        table.insert(plan, rng:random(2, #plan), { name = "great hall", build = Rooms.greatHall })
    end
    plan[#plan + 1] = { name = "green", build = function(r) return Rooms.green(r, p.greenVariant) end }
    return plan
end

-- Build the rooms, grouped into units that must stay in one row (a treasure
-- room and the gate it is for)
local function buildUnits(rng, p, gateBalls, givenBalls)
    local units = {}
    -- (stretching has its own random numbers: the rooms stay as they were)
    local morph = love.math.newRandomGenerator((p.seed or 1) * 4513 + 29)
    for _, step in ipairs(Course.plan(rng, p)) do
        local room = step.build(rng)
        -- a template stretched taller now and then (p.stretch: how often,
        -- p.stretchRows: by how many rows {min, max}): a corridor becomes a hall
        if (p.stretch or 0) > 0 and not room.tee and morph:random() < p.stretch then
            local lo, hi = (p.stretchRows or { 8, 16 })[1], (p.stretchRows or { 8, 16 })[2]
            Rooms.stretch(room, morph, morph:random(lo, hi))
        end
        -- a twist on some plain rooms (flooded, sand in the ceiling, ...)
        if not room.gate and not room.tee and not room.hole and room.name ~= "treasure"
           and rng:random() < (p.modifiers or 0) then
            -- (a level's flavour has its own twist, most of the time)
            local name = p.flavourMod and rng:random() < 0.6 and p.flavourMod or nil
            if not (name and Rooms.modify(room, rng, p.theme, name)) then Rooms.modify(room, rng, p.theme) end
        end
        -- its stonework in what the biome has (timber, ice, salt, glass, earth)
        if not room.tee and not room.hole and room.name ~= "treasure" and (p.structures or 1) > 0 then
            room.structMaterial = Rooms.structMaterial(rng)
            Rooms.dressStructure(room, rng, room.structMaterial)
        end
        local unit = {}
        if room.gate and room.gate.required then
            local special = {}
            for _, b in ipairs(room.gate.solvers) do if b ~= "standard" then special[#special + 1] = b end end
            local ball = special[rng:random(1, #special)]
            gateBalls[#gateBalls + 1] = ball
            if p.chestContent == "gate ball" then
                unit[#unit + 1] = Rooms.treasure(rng, ball)
            else
                givenBalls[ball] = true
            end
        end
        unit[#unit + 1] = room
        units[#units + 1] = unit
    end
    return units
end

-- Split units into rows of about `width` cells
local function splitRows(units, width)
    local rows, row, rowW = {}, {}, 0
    for _, unit in ipairs(units) do
        local uw = 0
        for _, room in ipairs(unit) do uw = uw + room.w end
        if #row > 0 and rowW + uw > width then
            rows[#rows + 1] = row
            row, rowW = {}, 0
        end
        for _, room in ipairs(unit) do row[#row + 1] = room end
        rowW = rowW + uw
    end
    if #row > 0 then rows[#rows + 1] = row end
    return rows
end

local function generateOnce(p)
    local t0 = love.timer.getTime()
    local rng = love.math.newRandomGenerator(p.seed)
    local warnings = {}
    Rooms.setHeight((p.height or 120) / 2.5)
    Rooms.setOpenness(p.openness)
    Rooms.setWidthScale(p.roomWidth)
    Rooms.setTheme(p.theme)

    local gateBalls, givenBalls = {}, {}
    local units = buildUnits(rng, p, gateBalls, givenBalls)
    -- bonus chests: a treasure room with an upgrade for the run (src/chest.lua,
    -- content "upgrade"), somewhere on the way; p.bonusContent = "ball" for
    -- the old kind (a ball for this level)
    for _ = 1, (p.bonusChests or 0) do
        local ball = ALL_BALLS[rng:random(2, #ALL_BALLS)] -- (not the standard ball)
        local upgrade = p.bonusContent ~= "ball"
        -- (where upgrades hide off the way, the treasure on the way is gold)
        local content = upgrade and ((p.hiddenChests or 0) > 0 and "gold" or "upgrade") or nil
        table.insert(units, rng:random(2, math.max(2, #units)),
            { Rooms.treasure(rng, (not upgrade) and ball or nil, content) })
    end

    -- Hazard barrels on the floor of ordinary rooms (not tee, green, gates,
    -- treasure): explosive, sand or water
    local Generator = require("levelgen.generator")
    local plain = {}
    for _, unit in ipairs(units) do
        for _, room in ipairs(unit) do
            if not room.gate and not room.tee and not room.hole and room.name ~= "treasure" then
                plain[#plain + 1] = room
            end
        end
    end
    for _ = 1, (p.barrels or 0) do
        if #plain == 0 then break end
        -- (a room with no dry floor there - a lake, a chasm - gives way to another)
        for _ = 1, 6 do
            local room = plain[rng:random(1, #plain)]
            local spot = Rooms.floorSpot(room, rng:random(math.floor(room.w * 0.3), math.floor(room.w * 0.7)))
            if spot then
                room.barrels[#room.barrels + 1] = { x = spot.x, y = spot.y, kind = Generator.barrelKind(rng, p.barrelKinds) }
                break
            end
        end
    end
    -- More than one portal (p.portals, the green's counted): the others up in
    -- the air of rooms on the way, the bigger rooms first (levelgen/rooms.lua
    -- Rooms.addPortal); the first level's way left has its own green
    local extra = (p.portals or 1) - 1 - (p.twinPortals and 1 or 0)
    -- (a short level has the one: rooms on the way, at least Course.PORTALS_MIN_ROOMS)
    if #plain < Course.PORTALS_MIN_ROOMS then extra = 0 end
    if extra > 0 then
        local order = {}
        -- (only in the second half of the way: never near the tee)
        local index, n = {}, 0
        for _, unit in ipairs(units) do for _, room in ipairs(unit) do n = n + 1; index[room] = n end end
        for _, room in ipairs(plain) do
            if index[room] and index[room] > n / 2 then
                order[#order + 1] = { room = room, k = rng:random() * room.w * room.h }
            end
        end
        table.sort(order, function(a, b) return a.k > b.k end)
        for _, o in ipairs(order) do
            if extra <= 0 then break end
            if Rooms.addPortal(o.room, rng) then extra = extra - 1 end
        end
    end
    local rows = splitRows(units, math.max(60, p.width or 200))

    -- p.twinPortals (the first level of a run): the tee in the middle and a
    -- way to a portal each way - the same middle rooms built again (other
    -- shapes) and a green, to the left of the tee
    local wing
    if p.twinPortals and p.roomPlan then
        wing = {}
        local q = p
        if p.wingPlan then -- (its own rooms, else the same names again)
            q = setmetatable({ roomPlan = p.wingPlan }, { __index = p })
        end
        for _, step in ipairs(Course.plan(rng, q)) do
            if step.name ~= "start" then
                local room = step.build(rng)
                Rooms.mirror(room)
                wing[#wing + 1] = room
            end
        end
    end

    -- Place every room: list of {room, x, y} in travel order (absolute cells,
    -- may be negative until shifted at the end)
    local placed = {}
    local bottom = -math.huge -- lowest cell row used so far
    local top = math.huge     -- highest
    local prev            -- last placed {room, x, y}
    -- which way the level runs: the first row left to right or right to
    -- left, the rows after it down or (now and then) up. A level that
    -- climbs climbs all the way: each row goes over everything placed, so
    -- the shaft up from the top row never runs into a room. (Its own
    -- generator: the rooms' random numbers stay as they were.)
    local way = love.math.newRandomGenerator((p.seed or 1) * 7919 + 17)
    -- (the first levels of a run, p.stage <= 3, are kept plain: left to right, down)
    local early = p.stage and p.stage <= 3
    local dir = p.startDir or (early and 1) or (way:random() < 0.5 and 1 or -1) -- +1 = this row runs left to right
    local up = p.climb
    if up == nil then up = not early and p.layout ~= "descent" and #rows > 1 and way:random() < (p.climbChance or 0.25) end
    local usedTransitions = {}
    for k, row in ipairs(rows) do
        if dir < 0 then for _, room in ipairs(row) do Rooms.mirror(room) end end
        -- vertical offsets within the row (relative to the first room)
        local rel, relTop = { 0 }, 0
        for i = 2, #row do
            rel[i] = rel[i - 1] + row[i - 1].exit.y - row[i].entry.y
            relTop = math.min(relTop, rel[i])
        end
        relTop = math.min(relTop, 0)

        local baseY, x
        if k == 1 then
            baseY, x = 0, 0
        elseif up then
            -- the row goes over everything placed so far, reached by a climb
            -- shaft from the previous row's exit
            local exitY = prev.y + prev.room.exit.y
            local relBottom = 0
            for i, room in ipairs(row) do relBottom = math.max(relBottom, rel[i] + room.h) end
            baseY = top - relBottom
            local rise = exitY - (baseY + row[1].entry.y)
            local shaft = Rooms.climbShaft(rng, rise)
            if rise < shaft.entry.y - shaft.exit.y then
                baseY = baseY - ((shaft.entry.y - shaft.exit.y) - rise)
            end
            for cy = 1, shaft.w * shaft.h do
                if shaft.grid.cells[cy] == T.EMPTY then shaft.keep[cy] = true end -- (decor keeps out)
            end
            local sx
            if dir < 0 then
                sx = prev.x + prev.room.w
            else
                Rooms.mirror(shaft)
                sx = prev.x - shaft.w
            end
            local s = { room = shaft, x = sx, y = exitY - shaft.entry.y }
            placed[#placed + 1] = s
            top = math.min(top, s.y)
            x = dir < 0 and (sx - row[1].w) or (sx + shaft.w)
        else
            -- the row goes below everything placed so far, reached by a shaft
            -- from the previous row's exit
            local exitY = prev.y + prev.room.exit.y
            baseY = bottom - relTop
            local depth = baseY + row[1].entry.y - exitY
            local shaft = Rooms.transition(rng, depth, usedTransitions)
            if depth < shaft.exit.y - shaft.entry.y then
                baseY = baseY + (shaft.exit.y - shaft.entry.y) - depth
            end
            local sx
            if dir < 0 then -- previous row ran left to right: shaft on its right end
                sx = prev.x + prev.room.w
            else
                Rooms.mirror(shaft)
                sx = prev.x - shaft.w
            end
            local s = { room = shaft, x = sx, y = exitY - shaft.entry.y }
            placed[#placed + 1] = s
            bottom = math.max(bottom, s.y + shaft.h)
            x = dir < 0 and (sx - row[1].w) or (sx + shaft.w)
        end

        for i, room in ipairs(row) do
            if i > 1 then
                x = dir > 0 and (prev.x + prev.room.w) or (x - room.w)
            end
            prev = { room = room, x = x, y = baseY + rel[i] }
            placed[#placed + 1] = prev
            bottom = math.max(bottom, prev.y + room.h)
            top = math.min(top, prev.y)
        end
        if k == 1 and wing then
            -- (left of the tee room, each one's way in on its right: mirrored)
            local at = placed[1]
            local openY = at.y + at.room.entry.y
            for _, room in ipairs(wing) do
                local pl = { room = room, x = at.x - room.w, y = openY - room.entry.y }
                placed[#placed + 1] = pl
                bottom = math.max(bottom, pl.y + room.h)
                top = math.min(top, pl.y)
                at = pl
                openY = room.exit and (pl.y + room.exit.y) or openY
            end
        end
        dir = -dir
    end

    -- Bounding box
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, pl in ipairs(placed) do
        minX, minY = math.min(minX, pl.x), math.min(minY, pl.y)
        maxX, maxY = math.max(maxX, pl.x + pl.room.w), math.max(maxY, pl.y + pl.room.h)
    end
    local w, h = maxX - minX + 2 * PAD, maxY - minY + 2 * PAD
    -- (p.viewRows: at least this many rows of level above and below the tee,
    -- rock where there are no rooms - the first level fills the screen
    -- behind the menu, which looks at the tee, with no bars)
    local padY = PAD
    if p.viewRows then
        local tee
        for _, pl in ipairs(placed) do if pl.room.tee then tee = pl.y + pl.room.tee.y end end
        if tee then
            padY = math.max(PAD, p.viewRows - (tee - minY))
            local below = math.max(PAD, p.viewRows - (maxY - tee))
            h = maxY - minY + padY + below
        end
    end

    -- Paste the rooms into one grid of stone. Air never gets covered by a
    -- neighbour's rock.
    local grid = Grid.new(w, h, T.STONE)
    local keep, gateCells = {}, {}
    local result = { boulders = {}, barrels = {}, chests = {}, rooms = {} }
    local roomCoins = {} -- coins the rooms placed (a vault's)
    for n, pl in ipairs(placed) do
        local room = pl.room
        local ox, oy = pl.x - minX + PAD, pl.y - minY + padY
        for y = 0, room.h - 1 do
            for x = 0, room.w - 1 do
                local li = y * room.w + x + 1
                local gi = (y + oy) * w + x + ox + 1
                local t = room.grid.cells[li]
                if t ~= T.STONE or not Grid.PASSABLE[grid.cells[gi]] then grid.cells[gi] = t end
                if room.keep[li] then keep[gi] = true end
            end
        end
        if room.gate then
            for _, li in ipairs(room.gate.cells) do
                local x, y = (li - 1) % room.w, math.floor((li - 1) / room.w)
                gateCells[#gateCells + 1] = (y + oy) * w + x + ox + 1
            end
        end
        -- objects: (x, y) = air cell the object sits in, on ground at y + 1
        for _, b in ipairs(room.boulders) do
            result.boulders[#result.boulders + 1] = { x = (b.x + ox + 0.5) * 10, y = (b.y + oy - 2) * 10, size = 60 }
        end
        -- (a rockfall's small rocks: centres in cells, light)
        for _, b in ipairs(room.rubble or {}) do
            result.boulders[#result.boulders + 1] = { x = (b.x + ox) * 10, y = (b.y + oy) * 10, size = b.size, density = Rooms.RUBBLE_DENSITY }
        end
        for _, b in ipairs(room.barrels) do
            result.barrels[#result.barrels + 1] = { x = (b.x + ox + 0.5) * 10, y = (b.y + oy + 1) * 10 - 14, kind = b.kind }
        end
        for _, c in ipairs(room.chests) do
            result.chests[#result.chests + 1] = { x = (c.x + ox + 0.5) * 10, y = (c.y + oy + 1) * 10 - 9, ball = c.ball, content = c.content }
        end
        for _, t in ipairs(room.tides or {}) do -- (a tide, src/tide.lua: no room has one now)
            result.tides = result.tides or {}
            result.tides[#result.tides + 1] = { x0 = t.x0 + ox, x1 = t.x1 + ox, top = t.top + oy, max = t.max + oy, rate = t.rate, kind = t.kind }
        end
        if room.avalanche then -- (the snow slope's cornice, src/avalanche.lua)
            local av = room.avalanche
            result.avalanches = result.avalanches or {}
            result.avalanches[#result.avalanches + 1] = { x0 = av.x0 + ox, x1 = av.x1 + ox, y0 = oy, y1 = oy + room.h - 1,
                sx0 = av.snow.x0 + ox, sx1 = av.snow.x1 + ox, dir = av.dir }
        end
        for _, c in ipairs(room.carts or {}) do -- (a mine cart, src/carts.lua: px, its wheels on the floor)
            result.mineCarts = result.mineCarts or {}
            result.mineCarts[#result.mineCarts + 1] = { x = (c.x + ox + 0.5) * 10, y = (c.y + oy + 1) * 10 }
        end
        for _, d in ipairs(room.drippers or {}) do -- (a crack that drips on one spot, src/drips.lua)
            result.drippers = result.drippers or {}
            result.drippers[#result.drippers + 1] = { x = d.x + ox, y = d.y + oy }
        end
        if room.glassBridge then -- (a glass bridge the furnace pours again: src/glassbridge.lua)
            result.glassBridges = result.glassBridges or {}
            local b = room.glassBridge
            result.glassBridges[#result.glassBridges + 1] = { x0 = b.x0 + ox, x1 = b.x1 + ox, y = b.y + oy }
        end
        if room.crust then -- (a lava crust: its seams are drawn, src/icecrack.lua)
            result.crusts = result.crusts or {}
            result.crusts[#result.crusts + 1] = { x0 = room.crust.x0 + ox, x1 = room.crust.x1 + ox, y = room.crust.y + oy }
        end
        if room.sink then -- (a sinkhole's basin and plug, src/sinkhole.lua)
            result.sinks = result.sinks or {}
            local plug = {}
            for _, li in ipairs(room.sink.plug) do
                plug[#plug + 1] = { x = (li - 1) % room.w + ox, y = math.floor((li - 1) / room.w) + oy }
            end
            result.sinks[#result.sinks + 1] = { x0 = room.sink.x0 + ox, x1 = room.sink.x1 + ox, y = room.sink.y + oy, plug = plug,
                                                under = room.sink.under and room.sink.under + oy or nil }
        end
        for _, v in ipairs(room.vents or {}) do -- (a steam chimney's vent, src/gas.lua)
            result.vents = result.vents or {}
            result.vents[#result.vents + 1] = { x = v.x + ox, y = v.y + oy, kind = v.kind }
        end
        for _, c in ipairs(room.coins or {}) do
            roomCoins[#roomCoins + 1] = { x = (c.x + ox + 0.5) * 10, y = (c.y + oy + 0.5) * 10, secret = true }
        end
        if room.tee then result.start = { x = room.tee.x + ox, y = room.tee.y + oy } end
        if room.hole then
            -- (more than one in a level: the first is the main one, all in portals)
            local hole = { x = room.hole.x + ox, y = room.hole.y + oy }
            result.hole = result.hole or hole
            result.portals = result.portals or {}
            result.portals[#result.portals + 1] = hole
        end
        for _, hh in ipairs(room.holes or {}) do
            result.portals = result.portals or {}
            result.portals[#result.portals + 1] = { x = hh.x + ox, y = hh.y + oy }
        end
        result.rooms[n] = { name = room.name, variant = room.variant, modifier = room.modifier, structure = room.structure, material = room.structMaterial, x = ox, y = oy, w = room.w, h = room.h, mirrored = room.mirrored,
                            gate = room.gate and { solvers = room.gate.solvers, required = room.gate.required } or nil }
    end

    -- An extra portal must be far from the tee along the way (at least half
    -- as far as the green's, and 60 cells): one too near is taken away
    if result.portals and #result.portals > 1 and result.start and result.hole then
        local saved = {}
        for _, i in ipairs(gateCells) do saved[i] = grid.cells[i]; grid.cells[i] = T.EMPTY end
        local dist = grid:distanceField({ { x = result.start.x, y = result.start.y } },
            function(t) return Grid.PASSABLE[t] or t == T.SAND or t == T.WIN_HOLE end)
        for i, t in pairs(saved) do grid.cells[i] = t end
        local function far(h) return dist[h.y * w + h.x + 1] end
        local main = far(result.hole) or math.huge
        local kept = {}
        for _, h in ipairs(result.portals) do
            local d = far(h)
            -- (and not by another portal: 50 cells from the green's and each kept)
            local apart = true
            for _, k in ipairs({ result.hole, unpack(kept) }) do
                if k ~= h and (k.x - h.x) ^ 2 + (k.y - h.y) ^ 2 < 50 * 50 then apart = false end
            end
            if (h.x == result.hole.x and h.y == result.hole.y) or (apart and d and d >= math.max(Course.PORTAL_FAR, main * 0.5)) then
                kept[#kept + 1] = h
            else
                -- (the portal and its glass bowl back to air)
                for y = h.y - 3, h.y + 3 do
                    for x = h.x - 3, h.x + 3 do
                        local t = grid:get(x, y)
                        if t == T.WIN_HOLE or t == T.GLASS then grid:set(x, y, T.EMPTY) end
                    end
                end
                warnings[#warnings + 1] = "portal too near the tee taken away"
            end
        end
        result.portals = #kept > 1 and kept or nil
    end

    -- (the glassworks is cut, not grown: square and 45-degree outlines)
    -- (if that shut a way to a portal, the outlines stay as they grew)
    if p.theme == "glass" then
        local before = {}
        for i = 1, #grid.cells do before[i] = grid.cells[i] end
        result.geometric = require("levelgen.themes").geometric(grid, keep)
        local function reach() return Course.inReach({ grid = grid, start = result.start, gateCells = gateCells, portals = result.portals, hole = result.hole }) end
        if not reach() and result.start then
            -- (where it shut a narrow way, the way as it grew comes back:
            -- the cells round the old path from the tee to each portal)
            local cut = grid.cells
            grid.cells = before
            local saved = {}
            for _, i in ipairs(gateCells) do saved[i] = before[i]; before[i] = T.EMPTY end
            local _, parent = grid:distanceField({ { x = result.start.x, y = result.start.y } },
                function(t) return Grid.PASSABLE[t] or t == T.SAND or t == T.WIN_HOLE end)
            for i, t in pairs(saved) do before[i] = t end
            grid.cells = cut
            for _, h in ipairs(result.portals or { result.hole }) do
                local i = (h.y - 3) * w + h.x + 1
                while i do
                    -- (only where the cut filled the old way)
                    if cut[i] ~= before[i] then
                        local x, y = (i - 1) % w, math.floor((i - 1) / w)
                        for dy = -3, 3 do
                            for dx = -3, 3 do
                                local j = (y + dy) * w + x + dx + 1
                                if before[j] and cut[j] ~= before[j] then cut[j] = before[j] end
                            end
                        end
                    end
                    i = parent[i]
                end
            end
            result.geometric.mended = true
        end
        if not reach() then
            for i = 1, #before do grid.cells[i] = before[i] end
            result.geometric = nil
            warnings[#warnings + 1] = "the square cut shut a way: left as it grew"
        end
    end

    -- Stalactites, rocks, sand piles, ledges (levelgen/decor.lua)
    result.decor = require("levelgen.decor").apply(grid, keep, rng, p, result)
    -- (icicles hang where a way stays open: if one closed the way to a
    -- portal, they all go - rare)
    local Decor = require("levelgen.decor")
    if #(Decor.lastIcicles or {}) > 0 and result.start then
        local saved = {}
        for _, i in ipairs(gateCells) do saved[i] = grid.cells[i]; grid.cells[i] = T.EMPTY end
        local dist = grid:distanceField({ { x = result.start.x, y = result.start.y } },
            function(t) return Grid.PASSABLE[t] or t == T.SAND or t == T.WIN_HOLE end)
        for i, t in pairs(saved) do grid.cells[i] = t end
        local open = true
        for _, h in ipairs(result.portals or { result.hole }) do
            if h and not dist[(h.y - 3) * w + h.x + 1] then open = false end
        end
        if not open then
            for _, c in ipairs(Decor.lastIcicles) do grid:set(c[1], c[2], T.EMPTY) end
            Decor.lastIcicleList = {}
            result.decor.icicles = 0
            warnings[#warnings + 1] = "icicles closed a way: taken away"
        end
    end

    -- (the ice caves' icicles drop when the ball passes under: src/icefall.lua)
    if p.theme == "ice" then
        result.icicles = {}
        for _, ic in ipairs(Decor.lastIcicleList or {}) do
            if ic.mat == T.ICE then result.icicles[#result.icicles + 1] = { x0 = ic.x0, x1 = ic.x1, y = ic.y, tip = ic.tip } end
        end
    end

    -- Rock near the chambers becomes dirt (2-5 cells deep),
    -- sealed crevices (some with a coin); designed cells stay
    local secret = {}
    local under, depth = require("levelgen.decor").underground(grid, keep, rng, p, { rooms = result.rooms, coins = secret })
    result.underground = under

    -- Upgrade chests hidden off the way: a cavity behind earth, a nook high
    -- in a wall (levelgen/hidden.lua)
    result.hidden = require("levelgen.hidden").place(grid, keep, rng, p, result)

    -- the hole's theme: sandy, icy or burnt floors (levelgen/themes.lua)
    result.theme = p.theme or "classic"
    result.themeStats = require("levelgen.themes").apply(result.theme, grid, keep, rng, result)
    Course.clearObjects(grid, result)

    Course.placeGold(grid, keep, depth, rng, p.goldVeins or 0, result.barrels)
    Course.placeCreatures(grid, keep, rng, p, result)
    result.coins = Course.placeCoins(grid, rng, p.coins or 0, result.start)
    -- (coins placed before the theme: its snow / sand may have covered one -
    -- the coin keeps its cell free; one in anything else is left out)
    for _, list in ipairs({ secret, roomCoins }) do
        for _, c in ipairs(list) do
            local gx, gy = math.floor(c.x / 10), math.floor(c.y / 10)
            local t = grid:get(gx, gy)
            if t == T.SNOW or t == T.SAND then grid:set(gx, gy, T.EMPTY); t = T.EMPTY end
            if t == T.EMPTY then result.coins[#result.coins + 1] = c end
        end
    end

    -- Balls: standard, plus gate balls not hidden in chests
    local balls = {}
    for _, b in ipairs(ALL_BALLS) do balls[b] = (p.ballSet == "all") or b == "standard" or givenBalls[b] == true end

    -- The bot and the tool understand one gate: report the first required one
    local gate
    for _, r in ipairs(result.rooms) do
        if r.gate and r.gate.required then
            gate = { x = r.x + math.floor(r.w / 2), y = r.y + math.floor(r.h / 2), r = math.floor(r.w / 2),
                     kind = r.name, solvers = r.gate.solvers, required = true }
            break
        end
    end

    local names = {}
    for _, r in ipairs(result.rooms) do names[#names + 1] = r.name end
    result.grid = grid
    result.gate = gate
    result.gateBall = gateBalls[1]
    result.gateSolvers = gate and gate.solvers or nil
    result.gateCells = gateCells
    result.balls = balls
    result.meta = {
        archetype = "rooms",
        rooms = table.concat(names, " > "),
        rows = #rows,
        warnings = warnings,
        totalMs = (love.timer.getTime() - t0) * 1000,
    }
    return result
end

-- Is every portal in reach from the tee (the gates open, sand and thin ice
-- over water passable - a ball gets through them)?
function Course.inReach(r)
    if not (r and r.grid and r.start) then return true end
    local g = r.grid
    local saved = {}
    local function open(i) if saved[i] == nil then saved[i] = g.cells[i]; g.cells[i] = T.EMPTY end end
    for _, i in ipairs(r.gateCells or {}) do open(i) end
    for i = 1, #g.cells - g.w do
        if g.cells[i] == T.ICE and g.cells[i + g.w] == T.WATER then open(i) end
    end
    local dist = g:distanceField({ { x = r.start.x, y = r.start.y } },
        function(t) return Grid.PASSABLE[t] or t == T.SAND or t == T.WIN_HOLE end)
    for i, t in pairs(saved) do g.cells[i] = t end
    for _, h in ipairs(r.portals or { r.hole }) do
        if h and not dist[(h.y - 3) * g.w + h.x + 1] then return false end
    end
    return true
end

-- Generate a course. Now and then a room's dressing (a structure, a
-- stretch, a biome's ice) shuts a way after all: then the course is made
-- again from another seed (at most 3 times) - a level never ships shut.
function Course.generate(p)
    local r = generateOnce(p)
    for k = 1, 3 do
        if Course.inReach(r) then return r end
        local q = setmetatable({ seed = (p.seed or 1) + 7919 * k }, { __index = p })
        r = generateOnce(q)
        r.warnings = r.warnings or {}
        r.retried = k
    end
    return r
end

return Course
