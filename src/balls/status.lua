-- src/balls/status.lua - The ball's state and the rules that change it
-- (docs/BALL_MATERIALS.md §3, §5). Only properties are read - the ball's
-- material (src/balls/materials.lua) and its coatings - never names.
--
-- State on the ball:
--   heat      0 cold .. 1 burning / melting .. 2 red hot
--   wet       seconds it stays wet (src/balls/ball_base.lua: in water, and a while after)
--   fuel      seconds of burning left (flammable materials); 0: burnt up
--   fuse      seconds until an explosive charge goes off (lit by heat)
--   inLava    in lava (a heat-proof ball sinks or floats there; it can be shot out, weakly)
--
-- What lasts how long (§3): heat cools off by itself, wet dries; fuel,
-- and later size, soaked water, picked-up snow, are the ball's for the
-- level: they come back when it starts a level and when it is lost (burnt up).

local CellTypes = require("src.cell_types")
local Materials = require("src.balls.materials")

local T = CellTypes.TYPES
local CS = CellTypes.SIZE

local Status = {}

Status.COOL_RATE = 0.5        -- heat lost per second, nothing heating it
Status.FIRE_HEAT = 1          -- touching fire / burning gas
Status.LAVA_HEAT = 2
Status.FUSE_TIME = 1.5        -- s from lit to bang
Status.BOB_DAMPING = 4       -- per s: how fast the liquid calms a floating ball's bobbing
Status.LAVA_DRAG = 0.05       -- (water: the body's getWaterDragCoefficient)
Status.LAVA_SHOT = 0.55       -- a shot out of lava has this much of its power

-- How much of the ball is in water and in lava (0..1): 9 points over its square
local OFFS = { -0.35, 0, 0.35 }
function Status.liquids(ball, level)
    if not (level and ball.body) then return 0, 0 end
    local x, y = ball.body:getPosition()
    local s = ball.size or 20
    local w, l = 0, 0
    for _, oy in ipairs(OFFS) do
        local gy = math.floor((y + oy * s) / CS)
        local row = level.cells[gy]
        if row then
            for _, ox in ipairs(OFFS) do
                local c = row[math.floor((x + ox * s) / CS)]
                local t = c and c.type
                if t == T.WATER or t == T.SPRAY_WATER then w = w + 1 elseif t == T.LAVA then l = l + 1 end
            end
        end
    end
    return w / 9, l / 9
end

-- Ball:update: buoyancy from the material's density (a ball lighter than
-- the liquid floats, heavier sinks - slower the closer it is), lava's drag
function Status.liquidForces(ball, level)
    local fw, fl = Status.liquids(ball, level)
    ball.waterFraction, ball.inLava = fw, fl > 0
    if fw == 0 and fl == 0 then return end
    local body = ball.body
    if not Materials.coating(ball, "swims") then -- (the water coating swims up by itself)
        local _, gy = body:getWorld():getGravity()
        local weight = body:getMass() * gy * body:getGravityScale()
        local d = Materials.of(ball).density
        local lift = weight * (fw * Materials.WATER_DENSITY + fl * Materials.LAVA_DENSITY) / d
        -- (and the water damps its bobbing: a floating ball settles)
        local _, vy = body:getLinearVelocity()
        body:applyForce(0, -lift - vy * body:getMass() * Status.BOB_DAMPING * (fw + fl))
    end
    if fl > 0 then
        local vx, vy = body:getLinearVelocity()
        local sp = math.sqrt(vx * vx + vy * vy)
        if sp > 1 then body:applyForce(-vx * sp * Status.LAVA_DRAG * fl, -vy * sp * Status.LAVA_DRAG * fl) end
    end
end

local function touching(level, ball, types)
    local x, y = ball.body:getPosition()
    local r = (ball.size or 20) / 2 + 2
    for gy = math.floor((y - r) / CS), math.floor((y + r) / CS) do
        local row = level.cells[gy]
        if row then
            for gx = math.floor((x - r) / CS), math.floor((x + r) / CS) do
                local c = row[gx]
                if c and types[c.type] then return true end
            end
        end
    end
    return false
end
local FIRE = { [T.FIRE] = true }
local COLD = { [T.ICE] = true, [T.SNOW] = true }

-- A lost ball (burnt up; later shattered, melted): lost for the rest of
-- the level - its slot greys out and the next ball comes into play at the
-- last spot. The shot it was lost on counts, nothing more. Outside a run
-- (no slots) it just comes back whole at the last spot.
function Status.lose(ball, why)
    local Game = require("src.game")
    Status.restore(ball)
    require("src.events").emit("ball_lost", why)
    if Game.ball ~= ball then return end
    local spot = Game.lie or Game.tee
    local Loadout = require("src.loadout")
    local inRun = Game.session and Game.session.slots
    if inRun then Loadout.loseSlot(Game, why) end
    if spot and Game.ball then require("src.spot").place(Game, Game.ball, spot.x, spot.y) end
    require("src.discoveries").toast(why .. (inRun and "  lost for this level" or "  back to the last spot"))
end

-- An explosion at (x, y), radius r px (Level:processBlasts): its heat reaches
-- the ball within 2 r - red hot close, warm at the edge (+2 .. +1). A wet
-- ball doesn't take it.
Status.BLAST_REACH = 2
function Status.blastHeat(ball, x, y, r)
    if not (ball and ball.body) or (ball.wet or 0) > 0 then return end
    if (ball.waterFraction or 0) > 0 then return end
    local bx, by = ball.body:getPosition()
    local d = math.sqrt((bx - x) ^ 2 + (by - y) ^ 2)
    local reach = r * Status.BLAST_REACH
    if d >= reach then return end
    local h = 1 + (1 - d / reach)
    if Materials.coating(ball, "coldSource") then return end
    ball.heat = math.max(ball.heat or 0, h)
    ball.blastWarm = 0.3 -- (s: the heat isn't cooled off before the next update reads it)
end

-- Whole again (a new level, a lost ball)
function Status.restore(ball)
    ball.heat, ball.fuse, ball.burning, ball.coatingLit = 0, nil, false, false
    ball.fuel = Materials.of(ball).flammable
end

-- Every frame (Ball:updateStatus)
function Status.update(ball, dt, level)
    if not (ball.body and level) or ball.hasWon or ball.voided then return end
    local mat = Materials.of(ball)
    if ball.fuel == nil and mat.flammable then ball.fuel = mat.flammable end
    local heat = ball.heat or 0

    -- what heats it, what cools it
    local cold = Materials.coating(ball, "coldSource")
    -- (a coating's heat is lit by the shot and glows until the ball is reset
    -- - a new level, lost: a fiery ball of resin burns up after its shot,
    -- not over and over again at the tee before anyone shot it)
    local source = ball.coatingLit and Materials.coating(ball, "heatSource") or 0
    if ball.blastWarm then -- (a blast's heat: held a moment)
        source = math.max(source, heat)
        ball.blastWarm = ball.blastWarm - dt
        if ball.blastWarm <= 0 then ball.blastWarm = nil end
    end
    if ball.inLava then source = math.max(source, Status.LAVA_HEAT) end
    if (ball.wet or 0) <= 0 and touching(level, ball, FIRE) then source = math.max(source, Status.FIRE_HEAT) end
    if ball.burning then source = math.max(source, 1) end
    if (ball.waterFraction or 0) > 0 and not ball.inLava then
        if heat >= 1 then require("src.fire").createSteam(level, math.floor(ball.body:getX() / CS), math.floor(ball.body:getY() / CS) - 1) end
        heat, source, ball.burning = 0, 0, false -- (quenched)
    end
    if cold then source = 0; heat = 0 end
    if touching(level, ball, COLD) then heat = math.max(0, heat - dt * 3) end
    if source > heat then heat = source else heat = math.max(source, heat - Status.COOL_RATE * dt) end
    ball.heat = heat

    -- a flammable ball that is hot burns until its fuel is gone
    if mat.flammable and heat >= 1 and (ball.wet or 0) <= 0 then ball.burning = true end
    if ball.burning then
        ball.fuel = (ball.fuel or mat.flammable) - dt
        if ball.fuel <= 0 then
            ball.burning = false
            Status.lose(ball, "BURNT UP!")
            return
        end
    end

    -- hot: it melts snow and ice, fuses sand, lights gas and barrels
    -- (the fiery coating in flight, metal out of lava, a burning ball)
    if heat >= 1.5 or ball.burning then
        ball.heatAcc = (ball.heatAcc or 0) + dt * 60
        local ticks = math.min(2, math.floor(ball.heatAcc))
        ball.heatAcc = ball.heatAcc - ticks
        for _ = 1, ticks do require("src.balls.props").heat(ball, level) end
    end

    -- an explosive charge, live until it goes off (again from the next shot):
    -- heat lights its fuse - fire, lava, a blast next to it, the fiery
    -- coating at every shot (a time bomb)
    if Materials.coating(ball, "charge") and ball.explode then
        if not ball.fuse and heat >= 1 and not ball.exploded then
            ball.fuse = Status.FUSE_TIME
            require("src.events").emit("fuse_lit")
        end
        if ball.fuse then
            ball.fuse = ball.fuse - dt
            if ball.exploded then
                ball.fuse = nil
            elseif ball.fuse <= 0 then
                ball.fuse = nil
                ball:explode(level, require("src.collision").sandToConvert)
            end
        end
    end
end

-- Drawn over the ball (Ball:drawStatus): glow when hot, flames when it
-- burns, a spark on a lit fuse
function Status.draw(ball)
    if not ball.body then return end
    local x, y = ball.body:getPosition()
    local heat = ball.heat or 0
    local s = (ball.size or 20) / 2
    local t = love.timer.getTime()
    if heat > 0.05 and not (ball.props and ball.props.fiery) then
        love.graphics.setColor(1, 0.35, 0.1, math.min(0.55, heat * 0.3))
        love.graphics.rectangle("fill", x - s, y - s, s * 2, s * 2)
    end
    local P = 4
    if ball.burning then
        for k = 0, 2 do
            local ph = (t * 2.2 + k * 0.33) % 1
            love.graphics.setColor(1, 0.55 + 0.3 * (1 - ph), 0.1, 0.9 * (1 - ph))
            love.graphics.rectangle("fill", math.floor((x - s + 2 + k * 6) / P) * P, math.floor((y - s - ph * 18) / P) * P, P, P)
        end
    end
    if ball.fuse then
        local blink = math.floor(t * 12) % 2 == 0
        love.graphics.setColor(1, blink and 1 or 0.6, 0.3, 1)
        love.graphics.rectangle("fill", math.floor(x / P) * P, math.floor((y - s - 6) / P) * P, P, P)
    end
end

return Status
