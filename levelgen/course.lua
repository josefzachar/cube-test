-- levelgen/course.lua - Chains rooms (levelgen/rooms.lua) into a level
--
-- start room -> N middle rooms (some of them gates) -> green
--
-- Rooms are placed left to right; each room is shifted up or down so its entry
-- floor meets the previous room's exit floor. Rock near the chambers becomes
-- dirt (gates and designed stone stay as they are). A gate that needs a special
-- ball gets that ball from a treasure room placed before it, or from the start.
--
-- Course.generate(params) returns the same result as Generator.generate, so the
-- tool, the bot, export and the game all work with it.

local Grid = require("levelgen.grid")
local Rooms = require("levelgen.rooms")
local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES

local Course = {}

local ALL_BALLS = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }
local PAD = 3 -- rock rows above and below the course

-- Which rooms, in order. Returns a list of {build, args}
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
    local plan = { { name = "start", build = Rooms.start } }
    for i = 1, count do
        local def = Rooms.pick(rng, isGate[i] and Rooms.GATES or Rooms.PLAIN)
        plan[#plan + 1] = { name = def.name, build = def.build }
    end
    plan[#plan + 1] = { name = "green", build = Rooms.green }
    return plan
end

function Course.generate(p)
    local t0 = love.timer.getTime()
    local rng = love.math.newRandomGenerator(p.seed)
    local warnings = {}

    -- Build the rooms. A required gate gets its ball from a treasure room
    -- inserted before it (or from the start).
    local rooms, gateBalls, givenBalls = {}, {}, {}
    for _, step in ipairs(Course.plan(rng, p)) do
        local room = step.build(rng)
        if room.gate and room.gate.required then
            local special = {}
            for _, b in ipairs(room.gate.solvers) do if b ~= "standard" then special[#special + 1] = b end end
            local ball = special[rng:random(1, #special)]
            gateBalls[#gateBalls + 1] = ball
            if p.chestContent == "gate ball" then
                rooms[#rooms + 1] = Rooms.treasure(rng, ball)
            else
                givenBalls[ball] = true
            end
        end
        rooms[#rooms + 1] = room
    end

    -- Vertical offsets: entry floor of room i = exit floor of room i-1
    local offsets = { 0 }
    for i = 2, #rooms do
        offsets[i] = offsets[i - 1] + rooms[i - 1].exit.y - rooms[i].entry.y
    end
    local minOff, maxBottom = math.huge, -math.huge
    for i, room in ipairs(rooms) do
        minOff = math.min(minOff, offsets[i])
        maxBottom = math.max(maxBottom, offsets[i] + room.h)
    end
    local w = 0
    for _, room in ipairs(rooms) do w = w + room.w end
    local h = maxBottom - minOff + 2 * PAD

    -- Paste the rooms into one grid of stone
    local grid = Grid.new(w, h, T.STONE)
    local keep = {}
    local gateCells = {}
    local result = { boulders = {}, barrels = {}, chests = {}, rooms = {} }
    local ox = 0
    for i, room in ipairs(rooms) do
        local oy = offsets[i] - minOff + PAD
        for y = 0, room.h - 1 do
            for x = 0, room.w - 1 do
                local li = y * room.w + x + 1
                local gi = (y + oy) * w + x + ox + 1
                grid.cells[gi] = room.grid.cells[li]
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
        for _, b in ipairs(room.barrels) do
            result.barrels[#result.barrels + 1] = { x = (b.x + ox + 0.5) * 10, y = (b.y + oy + 1) * 10 - 14 }
        end
        for _, c in ipairs(room.chests) do
            result.chests[#result.chests + 1] = { x = (c.x + ox + 0.5) * 10, y = (c.y + oy + 1) * 10 - 9, ball = c.ball }
        end
        if room.tee then result.start = { x = room.tee.x + ox, y = room.tee.y + oy } end
        if room.hole then result.hole = { x = room.hole.x + ox, y = room.hole.y + oy } end
        result.rooms[i] = { name = room.name, x = ox, y = oy, w = room.w, h = room.h,
                            gate = room.gate and { solvers = room.gate.solvers, required = room.gate.required } or nil }
        ox = ox + room.w
    end

    -- Rock near the chambers becomes dirt (2 cells deep); designed cells stay
    local depth = grid:depthField()
    for i = 1, w * h do
        if grid.cells[i] == T.STONE and not keep[i] and depth[i] and depth[i] <= 2 then
            grid.cells[i] = T.DIRT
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
        warnings = warnings,
        totalMs = (love.timer.getTime() - t0) * 1000,
    }
    return result
end

return Course
