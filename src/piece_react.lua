-- src/piece_react.lua - A fallen piece (a boulder made of level cells by
-- src/collapse.lua) reacts to what it lies in, pixel by pixel, as its cells
-- would:
--   lava    melts glass (~2.5 s: the pixel glows, then is gone into it),
--           ice and snow fast (steam), rock salt; it lifts what is lighter
--           than lava (Materials.LAVA_DENSITY), half sunk
--   water   dissolves rock salt slowly; melts nothing
--   ore     a hard landing (Boulder:update: not on sand, not in water)
--           cracks it: most of its gold pixels pour out as nuggets
-- Gold ore and stone stay. Timber burns: src/beam.lua.
--
--   PieceReact.update(level, dt)   (Level:updateBoulders, after the bodies)

local CellTypes = require("src.cell_types")
local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local PieceReact = {}

-- seconds a pixel of the material lasts in the liquid
PieceReact.MELT = {
    [T.GLASS] = { lava = 2.5 },
    [T.ICE]   = { lava = 0.35 },
    [T.SNOW]  = { lava = 0.2 },
    [T.SALT]  = { lava = 1.5, water = 9 },
}
-- the material's density, in the liquids' units (lava 3 lifts the lighter)
PieceReact.DENSITY = {
    [T.STONE] = 2.6, [T.GLASS] = 2.5, [T.ICE] = 0.9, [T.SNOW] = 0.3, [T.SALT] = 2.2,
    [T.GOLD] = 5, [T.BEAM] = 0.6, [T.DIRT] = 1.8, [T.TURF] = 1.8, [T.MUD] = 1.8,
}
PieceReact.EVERY = 6        -- frames between looks at a piece's pixels
PieceReact.NUGGET_PART = 0.9 -- of an ore piece's gold that cracks out as nuggets

local function liquidAt(level, x, y)
    local t = level:getCellType(math.floor(x / CS), math.floor(y / CS))
    if t == T.LAVA then return "lava" end
    if t == T.WATER or t == T.SPRAY_WATER then return "water" end
end

-- Crack an ore piece: its gold pixels pour out as nuggets
local function crack(level, b)
    local cells, gone = b.mask.cells, 0
    for i, colour in pairs(cells) do
        if b.colourType[colour] == T.GOLD and math.random() < PieceReact.NUGGET_PART then
            local wx, wy = b:pixelWorldCenter(i)
            local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
            for k = 0, 3 do
                local t = level:getCellType(gx, gy - k)
                if t == T.EMPTY or t == T.WATER or t == T.SPRAY_WATER then
                    level:setCellType(gx, gy - k, T.NUGGET)
                    break
                end
            end
            cells[i] = nil
            b.mask.count = b.mask.count - 1
            gone = gone + 1
        end
    end
    b.ore = false -- (what is left of it: a few bits of ore)
    if gone > 0 then require("src.events").emit("ore_cracked", gone) end
    return gone > 0
end

function PieceReact.update(level, dt)
    local boulders = level.boulders
    if not boulders or #boulders == 0 then return end
    local frame = level.frameCount or 0
    local split
    for n, b in ipairs(boulders) do
        if b.body and not b.body:isDestroyed() and b.colourType then
            if b.pendingCrack then
                b.pendingCrack = nil
                if crack(level, b) then split = split or {}; split[b] = true end
            end
            if (frame + n) % PieceReact.EVERY == 0 then
                local step = dt * PieceReact.EVERY
                local cells = b.mask.cells
                local inLava, total, mass = 0, 0, 0
                local removed = false
                for i, colour in pairs(cells) do
                    local t = b.colourType[colour]
                    local wx, wy = b:pixelWorldCenter(i)
                    local liq = liquidAt(level, wx, wy)
                    total = total + 1
                    mass = mass + (PieceReact.DENSITY[t] or 2.5)
                    if liq == "lava" then inLava = inLava + 1 end
                    local rule = PieceReact.MELT[t]
                    local life = rule and liq and rule[liq]
                    if life then
                        b.melt = b.melt or {}
                        b.melt[i] = (b.melt[i] or 0) + step / (life * (0.7 + 0.6 * math.random()))
                        if b.melt[i] >= 1 then
                            cells[i] = nil
                            b.mask.count = b.mask.count - 1
                            b.melt[i] = nil
                            removed = true
                            if (t == T.ICE or t == T.SNOW) and liq == "lava" then
                                local gx, gy = math.floor(wx / CS), math.floor(wy / CS)
                                if level:getCellType(gx, gy - 1) == T.EMPTY then require("src.fire").createSteam(level, gx, gy - 1) end
                            end
                        end
                    end
                end
                if removed then split = split or {}; split[b] = true end
                -- lava lifts it by its pixels in it (lighter than lava: it floats half sunk)
                b.lavaLift = nil
                if inLava > 0 and total > 0 then
                    local density = mass / total
                    b.lavaLift = (inLava / total) * 3 / density
                end
            end
            if b.lavaLift then
                local body = b.body
                local _, g = body:getWorld():getGravity()
                local w = body:getMass() * g * body:getGravityScale()
                local _, vy = body:getLinearVelocity()
                body:applyForce(0, -w * b.lavaLift - vy * body:getMass() * 3)
                body:setAngularVelocity(body:getAngularVelocity() * 0.95)
            end
        end
    end
    if split then
        local kept = {}
        for _, b in ipairs(boulders) do
            if split[b] and b.body then
                local x, y = b.body:getPosition()
                if b.mask.count <= 0 then
                    b.body:destroy(); b.body = nil; b.destroyed = true
                else
                    local pieces, gone = b:split(level, x, y, b.size or CS)
                    if not gone then kept[#kept + 1] = b end
                    for _, p in ipairs(pieces) do kept[#kept + 1] = p end
                end
            else
                kept[#kept + 1] = b
            end
        end
        level.boulders = kept
    end
end

return PieceReact
