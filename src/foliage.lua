-- src/foliage.lua - Grass tufts on grassy ground and roots / moss hanging from
-- earthy ceilings. Decoration only: the ball goes through it (it only leans
-- away when the ball passes). Drawn in "pixels" of half a cell, like the
-- rest of the world.

local CellTypes = require("src.cell_types")

local Foliage = {}

local CS = CellTypes.SIZE
local P = CS / 2 -- one decoration pixel
local T = CellTypes.TYPES

local GREENS = { { 0.18, 0.62, 0.2 }, { 0.25, 0.72, 0.22 }, { 0.32, 0.8, 0.28 }, { 0.15, 0.5, 0.18 } }
local FLOWERS = { { 1, 0.85, 0.3 }, { 0.95, 0.45, 0.6 }, { 0.6, 0.7, 1 } }
local ROOTS = { { 0.42, 0.28, 0.14 }, { 0.35, 0.5, 0.22 }, { 0.3, 0.42, 0.2 } }

local BUSH = { { 0.12, 0.42, 0.16 }, { 0.17, 0.52, 0.2 }, { 0.24, 0.62, 0.24 } }
local BERRIES = { { 0.85, 0.2, 0.25 }, { 0.95, 0.75, 0.25 }, { 0.6, 0.35, 0.85 } }
local STALK = { 0.55, 0.62, 0.3 }

local cache = { level = nil, grass = nil, roots = nil, bushes = nil }

local function hash(x, y, k)
    local h = math.sin(x * 12.9898 + y * 78.233 + k * 37.719) * 43758.5453
    return h - math.floor(h)
end

-- Where foliage grows: dirt with air above (grass), dirt with air below
-- (roots). A lush level (level.lush: the first level of a run, behind the
-- menu) grows it thicker and taller, on the fairway too, with more flowers,
-- tall stalks with seed heads and small bushes with berries.
local function grows(t, lush) return t == T.DIRT or (lush and t == T.TURF) end
local function build(level)
    local grass, roots, bushes = {}, {}, {}
    local lush = level.lush
    local tuft, blade, tall, bloom = 0.7, 0.75, 3, 0.06
    if lush then tuft, blade, tall, bloom = 1, 0.95, 5, 0.14 end
    for y = 1, level.height - 2 do
        for x = 0, level.width - 1 do
            local t = level.cells[y][x].type
            if grows(t, lush) then
                if level.cells[y - 1][x].type == T.EMPTY and hash(x, y, 1) < tuft then
                    -- 1-3 blades in the two pixel columns of the cell
                    local blades = {}
                    for col = 0, 1 do
                        if hash(x, y, 2 + col) < blade then
                            local h = 1 + math.floor(hash(x, y, 4 + col) * tall) -- 1-3 pixels (lush: 1-5)
                            local stalk = lush and hash(x, y, 30 + col) < 0.04
                            blades[#blades + 1] = {
                                px = x * CS + col * P,
                                h = stalk and (6 + math.floor(hash(x, y, 32) * 3)) or h,
                                color = stalk and STALK or GREENS[1 + math.floor(hash(x, y, 6 + col) * #GREENS)],
                                flower = (stalk and { 0.85, 0.75, 0.4 })
                                    or (hash(x, y, 8 + col) < bloom and FLOWERS[1 + math.floor(hash(x, y, 9) * #FLOWERS)]) or nil,
                            }
                        end
                    end
                    if #blades > 0 then grass[#grass + 1] = { x = x, y = y, blades = blades } end
                    -- a bush now and then where the ground runs flat
                    if lush and hash(x, y, 40) < 0.05 and level.cells[y][x + 1] and grows(level.cells[y][x + 1].type, lush)
                       and level.cells[y - 1][x + 1].type == T.EMPTY then
                        local w = 3 + math.floor(hash(x, y, 41) * 3) -- 3-5 pixels
                        local px = {}
                        local hh = 2 + math.floor(hash(x, y, 42) * 2)
                        for i = 0, w - 1 do
                            local edge = (i == 0 or i == w - 1)
                            for j = 1, edge and hh - 1 or hh do
                                local c = BUSH[1 + math.floor(hash(x + i, y + j, 43) * #BUSH)]
                                if j == hh and not edge then c = BUSH[3] end -- (lit from above)
                                px[#px + 1] = { i, j, c }
                            end
                            if not edge and hash(x + i, y, 44) < 0.3 then
                                px[#px + 1] = { i, hh - 1, BERRIES[1 + math.floor(hash(x, y, 45) * #BERRIES)] }
                            end
                        end
                        bushes[#bushes + 1] = { x = x, y = y, px = px }
                    end
                elseif level.cells[y + 1][x].type == T.EMPTY and hash(x, y, 11) < 0.25 then
                    roots[#roots + 1] = {
                        x = x, y = y, px = x * CS + math.floor(hash(x, y, 12) * 2) * P,
                        len = 1 + math.floor(hash(x, y, 13) * 4),
                        color = ROOTS[1 + math.floor(hash(x, y, 14) * #ROOTS)],
                    }
                end
            end
        end
    end
    return grass, roots, bushes
end

-- World space, after the terrain, before the ball
function Foliage.draw(level, ball)
    local frost = (level.temperature or 15) < 0
    if not level then return end
    if cache.level ~= level then
        cache.level = level
        cache.grass, cache.roots, cache.bushes = build(level)
    end
    -- what is on screen
    local x0, y0 = love.graphics.inverseTransformPoint(0, 0)
    local x1, y1 = love.graphics.inverseTransformPoint(love.graphics.getWidth(), love.graphics.getHeight())
    local bx, by
    if ball and ball.body and not ball.body:isDestroyed() then bx, by = ball.body:getPosition() end
    local t = love.timer.getTime()
    local cells = level.cells

    for _, g in ipairs(cache.grass) do
        local gx, gy = g.x * CS, g.y * CS
        if gx > x0 - CS and gx < x1 and gy > y0 and gy < y1 + CS
           and grows(cells[g.y][g.x].type, level.lush) and cells[g.y - 1][g.x].type == T.EMPTY
           and not cells[g.y][g.x].burnt then
            for _, b in ipairs(g.blades) do
                -- the top pixel leans away from a ball close by, and sways now and then
                local lean = 0
                if bx and math.abs(bx - b.px) < 18 and by < gy and gy - by < 30 then
                    lean = bx < b.px + P / 2 and P or -P
                elseif hash(g.x, g.y, 20) < 0.3 and math.sin(t * 1.3 + g.x * 0.4) > 0.85 then
                    lean = P
                end
                local c = b.color
                if frost then -- (below zero: rimed, pale)
                    love.graphics.setColor(c[1] * 0.35 + 0.55, c[2] * 0.35 + 0.6, c[3] * 0.35 + 0.65, 1)
                else
                    love.graphics.setColor(c[1], c[2], c[3], 1)
                end
                for k = 1, b.h do
                    local off = (k == b.h and b.h > 1) and lean or 0
                    love.graphics.rectangle("fill", b.px + off, gy - k * P, P, P)
                end
                if b.flower then
                    local f = b.flower
                    love.graphics.setColor(f[1], f[2], f[3], 1)
                    love.graphics.rectangle("fill", b.px + (b.h > 1 and lean or 0), gy - (b.h + 1) * P, P, P)
                end
            end
        end
    end

    for _, b in ipairs(cache.bushes) do
        local gx, gy = b.x * CS, b.y * CS
        if gx > x0 - CS * 3 and gx < x1 and gy > y0 and gy < y1 + CS
           and grows(cells[b.y][b.x].type, true) and cells[b.y - 1][b.x].type == T.EMPTY then
            for _, q in ipairs(b.px) do
                love.graphics.setColor(q[3][1], q[3][2], q[3][3], 1)
                love.graphics.rectangle("fill", gx + q[1] * P, gy - q[2] * P, P, P)
            end
        end
    end

    for _, r in ipairs(cache.roots) do
        local ry = (r.y + 1) * CS
        if r.px > x0 - CS and r.px < x1 and ry > y0 - CS * 3 and ry < y1
           and cells[r.y][r.x].type == T.DIRT and cells[r.y + 1][r.x].type == T.EMPTY then
            local c = r.color
            for k = 0, r.len - 1 do
                -- a root wiggles one pixel sideways halfway down
                local off = (k >= 2 and hash(r.x, r.y, 15) < 0.5) and P or 0
                love.graphics.setColor(c[1] * (1 - k * 0.08), c[2] * (1 - k * 0.08), c[3] * (1 - k * 0.08), 1)
                love.graphics.rectangle("fill", r.px + off, ry + k * P, P, P)
            end
        end
    end
end

return Foliage
