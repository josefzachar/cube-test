-- src/glass.lua - Glass: what lava makes of sand (src/lava.lua). Hard and
-- smooth like stone, but brittle: a heavy ball or a fast shot shatters it
-- (the bullet ball goes right through, a blast breaks it), and the shards
-- fall as sand - which the lava can melt into glass again.

local CellTypes = require("src.cell_types")

local Glass = {}

local T = CellTypes.TYPES

Glass.BREAK_SPEED = 520        -- px/s: a ball hitting glass this fast breaks it
Glass.RADIUS = 2               -- cells around the impact that break

-- Speed a ball needs to break glass
function Glass.breakSpeed(ball)
    -- (a heavier ball breaks it slower: its weight - metal ~180 px/s)
    if not ball then return Glass.BREAK_SPEED end
    if require("src.balls.materials").soft(ball) then return math.huge end -- (the dry sponge)
    return Glass.BREAK_SPEED * require("src.balls.materials").weight(ball) ^ -0.55
end

-- How far a crack runs through the glass behind the hole a hit breaks: the
-- harder the hit (and the heavier the ball), the more of a glass wall falls
-- in. Cracked glass falls out in shards.
Glass.CRACK_PER_SPEED = 1 / 10 -- cells per px/s over the break speed
Glass.CRACK_MAX = 160
function Glass.crackBudget(ball, speed)
    local over = speed - Glass.breakSpeed(ball)
    if over <= 0 then return 0 end
    local n = 8 + over * Glass.CRACK_PER_SPEED
    if ball then n = n * require("src.balls.materials").weight(ball) ^ 0.36 end -- (metal ~2x)
    return math.min(Glass.CRACK_MAX, math.floor(n))
end

-- A crack from the cells in `from` through the glass they touch: up to
-- `budget` cells fall out as shards (the crack wanders: a cell it reaches
-- breaks 3 times in 4, so it leaves jagged edges). Returns how many.
function Glass.crack(level, from, budget)
    local queue, head, seen, n = {}, 1, {}, 0
    for _, c in ipairs(from) do queue[#queue + 1] = c end
    while head <= #queue and n < budget do
        local c = queue[head]; head = head + 1
        local order = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        for i = 4, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
        for _, d in ipairs(order) do
            local x, y = c[1] + d[1], c[2] + d[2]
            local k = y * 65536 + x
            if not seen[k] and n < budget then
                seen[k] = true
                if level:getCellType(x, y) == T.GLASS and math.random() < 0.75 then
                    level:setCellType(x, y, T.EMPTY)
                    table.insert(require("src.collision").sandToConvert, {
                        x = x, y = y, originalType = T.GLASS, shouldConvert = true,
                        vx = math.random(-50, 50), vy = math.random(-40, 30),
                    })
                    n = n + 1
                    queue[#queue + 1] = { x, y }
                end
            end
        end
    end
    return n
end

-- Break the glass around cell (gx, gy): the cells go empty and fly off as
-- sand grains (vx, vy: the push, px/s); then a crack of `crack` cells runs
-- on through the glass (Glass.crack). Returns how many broke.
function Glass.shatter(level, gx, gy, radius, vx, vy, crack)
    radius = radius or Glass.RADIUS
    local broken = {}
    local Collision = require("src.collision")
    local n = 0
    for dy = -radius, radius do
        for dx = -radius, radius do
            if dx * dx + dy * dy <= radius * radius + 1 then
                local x, y = gx + dx, gy + dy
                if level:getCellType(x, y) == T.GLASS then
                    level:setCellType(x, y, T.EMPTY)
                    broken[#broken + 1] = { x, y }
                    table.insert(Collision.sandToConvert, {
                        x = x, y = y,
                        vx = (vx or 0) * 0.15 + dx * 50 + math.random(-60, 60),
                        vy = (vy or 0) * 0.15 + dy * 40 - 100 + math.random(-50, 50),
                        originalType = T.GLASS, shouldConvert = true,
                    })
                    n = n + 1
                end
            end
        end
    end
    if n > 0 and (crack or 0) > 0 then n = n + Glass.crack(level, broken, crack) end
    if n > 0 then
        local Sound = require("src.sound")
        if Sound.play then pcall(Sound.play, "stone", 0.7, 2.2) end
        require("src.events").emit("glass_shattered", n)
    end
    return n
end

return Glass
