-- src/chaos.lua - A bonus for making a mess: coins for a chain of barrels,
-- for blowing up a lot of rock, for drowning lava in water, for smashing
-- glass and ice, setting gas and grass alight, bringing a roof down,
-- bursting a pipe, burning timber away, cracking gold ore, dissolving rock
-- salt, a powder fuse.
--
-- Only what the player brought about: what happens within SHOT_WINDOW s of a
-- shot, or in a combo already going (a chain reaction of it). A roof only
-- pays when a big piece comes down (CAVE_MIN cells), and the popup shows
-- where it fell.
--
-- What happens close together in time is one "combo": it stays open while
-- things keep happening and is paid out WINDOW seconds after the last one.
-- At most CAP coins per level (a level itself pays a fixed sum: src/scoring.lua).
-- The coins go to Game.coinsCollected (a run adds them to its coins) and fly
-- into the counter (src/coins.lua).

local Events = require("src.events")
local Coins = require("src.coins")
local CS = require("src.cell_types").SIZE

local Chaos = {}

Chaos.WINDOW = 1.2
Chaos.CAP = 30
Chaos.SHOT_WINDOW = 6 -- s after a shot: what happens is the player's doing
Chaos.CAVE_MIN = 40   -- cells: a piece this big coming down is a cave-in
Chaos.popups = {}

local combo   -- {barrels, cells, cooled, x, y, quiet}
local paid = 0  -- coins paid in this level
local level     -- the level they were paid in
local sinceShot = math.huge -- s since the player's last shot
local lastAttempts

-- the player's doing: just after a shot, or part of a combo already going
local function caused() return sinceShot < Chaos.SHOT_WINDOW or combo ~= nil end
Chaos.caused = caused

local function open()
    combo = combo or { barrels = 0, cells = 0, cooled = 0, glass = 0, ice = 0, gas = 0, grass = 0, caveIns = 0, pipes = 0,
                       timber = 0, ore = 0, salt = 0, powder = 0, quiet = 0 }
    combo.quiet = 0
    return combo
end

Events.on("barrel_blast", function(e)
    local c = open()
    c.barrels = c.barrels + 1
    c.cells = c.cells + (e.cells or 0)
    c.x, c.y = e.x, e.y
end)

Events.on("lava_cooled", function(e)
    if not (e and e.water) then return end -- (water poured on lava, not the ice ball)
    local c = open()
    c.cooled = c.cooled + 1
    if not c.x then c.x, c.y = (e.x + 0.5) * CS, (e.y + 0.5) * CS end
end)

-- the rest: counted (they say no place: the popup goes over the ball)
local function count(field, n)
    if not caused() then return end
    local c = open(); c[field] = c[field] + (n or 1)
end
Events.on("glass_shattered", function(n) count("glass", type(n) == "number" and n or 1) end)
Events.on("ice_shattered", function() count("ice") end)
Events.on("gas_burned", function() count("gas") end)
Events.on("grass_burned", function() count("grass") end)
Events.on("cave_in", function(e)
    -- (a big piece only, the player's doing; the popup goes where it fell)
    if not (e and (e.cells or 0) >= Chaos.CAVE_MIN and caused()) then return end
    local c = open()
    c.caveIns = c.caveIns + 1
    c.x, c.y = e.x, e.y
end)
Events.on("pipe_burst", function() count("pipes") end)
Events.on("beam_burned", function() count("timber") end)
Events.on("ore_cracked", function(n) count("ore", type(n) == "number" and n or 1) end)
Events.on("salt_dissolved", function() count("salt") end)
Events.on("powder_burned", function() count("powder") end)

-- What a finished combo is worth: list of {text, coins}
function Chaos.score(c)
    local list = {}
    if c.barrels >= 2 then list[#list + 1] = { "CHAIN x" .. c.barrels, 2 * (c.barrels - 1) } end
    if c.cells >= 500 then list[#list + 1] = { "DEMOLITION!", 4 }
    elseif c.cells >= 250 then list[#list + 1] = { "DEMOLITION", 2 } end
    if c.cooled >= 25 then list[#list + 1] = { "STEAM BATH!", 4 }
    elseif c.cooled >= 10 then list[#list + 1] = { "STEAM BATH", 2 } end
    if c.glass >= 60 then list[#list + 1] = { "SHATTERED!", 4 }
    elseif c.glass >= 15 then list[#list + 1] = { "SMASH", 2 } end
    if c.ice >= 10 then list[#list + 1] = { "ICEBREAKER", 2 } end
    if c.gas >= 100 then list[#list + 1] = { "INFERNO!", 4 }
    elseif c.gas >= 30 then list[#list + 1] = { "FIREBALL", 2 } end
    if c.grass >= 60 then list[#list + 1] = { "WILDFIRE!", 4 }
    elseif c.grass >= 20 then list[#list + 1] = { "WILDFIRE", 2 } end
    if c.caveIns > 0 then list[#list + 1] = { c.caveIns > 1 and ("CAVE-IN x" .. c.caveIns) or "CAVE-IN", 3 * math.min(2, c.caveIns) } end
    if c.pipes > 0 then list[#list + 1] = { "BURST PIPE", 2 } end
    if c.timber >= 15 then list[#list + 1] = { "TIMBER!", 2 } end
    if c.ore >= 8 then list[#list + 1] = { "GOLD RUSH", 2 } end
    if c.salt >= 25 then list[#list + 1] = { "MELTDOWN", 2 } end
    if c.powder >= 25 then list[#list + 1] = { "FUSE", 2 } end
    return list
end

function Chaos.update(dt, Game)
    if Game.level ~= level then
        level, paid, combo, Chaos.popups = Game.level, 0, nil, {}
        sinceShot, lastAttempts = math.huge, nil
    end
    -- (a shot: Game.attempts goes up)
    sinceShot = sinceShot + dt
    if lastAttempts and (Game.attempts or 0) > lastAttempts then sinceShot = 0 end
    lastAttempts = Game.attempts or 0
    for i = #Chaos.popups, 1, -1 do
        local p = Chaos.popups[i]
        p.t = p.t + dt
        if p.t > 1.8 then table.remove(Chaos.popups, i) end
    end
    if not combo then return end
    combo.quiet = combo.quiet + dt
    if combo.quiet < Chaos.WINDOW then return end
    local c = combo
    combo = nil
    local list = Chaos.score(c)
    if not c.x and Game.ball and Game.ball.body then c.x, c.y = Game.ball.body:getPosition() end
    if #list == 0 or not c.x then return end
    local coins, words = 0, {}
    for _, s in ipairs(list) do coins, words[#words + 1] = coins + s[2], s[1] end
    if #list > 1 then coins = coins + 2; words[#words + 1] = "COMBO" end
    coins = math.min(coins, Chaos.CAP - paid)
    if coins <= 0 then return end
    paid = paid + coins
    Game.coinsCollected = (Game.coinsCollected or 0) + coins
    Chaos.popups[#Chaos.popups + 1] = { text = table.concat(words, " + "), coins = coins, x = c.x, y = c.y - 30, t = 0 }
    Coins.fly(c.x, c.y - 20, coins)
    local Sound = require("src.sound")
    if Sound.play then pcall(Sound.play, "coin", 0.5, 1.05) end
end

local font
-- World space (after the coins): "CHAIN x3  +4", at a fixed size on screen
function Chaos.draw()
    if #Chaos.popups == 0 then return end
    font = font or love.graphics.newFont("fonts/pixel_font.ttf", 28)
    local prev = love.graphics.getFont()
    love.graphics.setFont(font)
    local x0 = love.graphics.transformPoint(0, 0)
    local x1 = love.graphics.transformPoint(1, 0)
    local z = 1 / math.max(0.05, math.abs(x1 - x0))
    for _, p in ipairs(Chaos.popups) do
        local grow = math.min(1, p.t / 0.25)
        local s = z * (0.5 + 0.5 * (1 + 2.7 * (grow - 1) ^ 3 + 1.7 * (grow - 1) ^ 2)) -- (pops in)
        local a = 1 - math.max(0, (p.t - 1.3) / 0.5)
        local line1, line2 = p.text, "+" .. p.coins .. " coins"
        -- (held on the screen: src/popup_clamp.lua - size in screen px)
        local Clamp = require("src.popup_clamp")
        local tw = math.max(font:getWidth(line1), font:getWidth(line2))
        local px, py, arrow = Clamp.place(p.x, p.y - 30 * z * math.min(1, p.t / 1.8), tw, 64)
        Clamp.drawArrow(px, py, arrow, 64, a)
        love.graphics.push()
        love.graphics.translate(px, py)
        love.graphics.scale(s)
        love.graphics.rotate(math.sin(p.t * 9) * 0.04 * (1 - grow * 0.5))
        for k, line in ipairs({ line1, line2 }) do
            local w = font:getWidth(line)
            local y = (k - 1) * 30 - 30
            love.graphics.setColor(0, 0, 0, 0.7 * a)
            love.graphics.print(line, -w / 2 + 2, y + 2)
            if k == 1 then love.graphics.setColor(1, 0.55 + 0.3 * math.sin(p.t * 20) ^ 2, 0.2, a)
            else love.graphics.setColor(1, 0.85, 0.2, a) end
            love.graphics.print(line, -w / 2, y)
        end
        love.graphics.pop()
    end
    love.graphics.setFont(prev)
end

return Chaos
