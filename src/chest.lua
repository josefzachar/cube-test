-- src/chest.lua - Treasure chests that unlock a ball when the ball touches them
--
-- A chest is a static decoration (no physics body) standing on the ground.
-- When the ball comes close enough it opens and the level's onChestOpened(chest)
-- hook decides what happens (the game grants a ball, the level generator's bot
-- only records it). Chest.grant() is the game's handler.
--
-- Level data: chests = {{x = px, y = px, ball = "heavy"}}; ball is optional,
-- without it the content is picked at random from the balls the player doesn't
-- have yet.

local Chest = {}
Chest.__index = Chest

Chest.WIDTH = 24
Chest.HEIGHT = 18
Chest.TOUCH_RADIUS = 20   -- ball centre to chest centre, pixels

-- Ball colours, same as the ball buttons (src/mobile_ui.lua)
Chest.BALL_COLORS = {
    standard = { 1, 1, 1 },
    heavy = { 0.6, 0.6, 0.8 },
    exploding = { 1, 0.4, 0.2 },
    sticky = { 0.3, 0.8, 0.3 },
    spraying = { 0.9, 0.8, 0.3 },
    bullet = { 0.25, 0.25, 0.28 },
    ice = { 0.5, 0.85, 1.0 },
    water = { 0.1, 0.55, 1.0 },
    growing = { 0.5, 1.0, 0.1 },
}

local WOOD = { 0.50, 0.30, 0.14 }
local WOOD_DARK = { 0.36, 0.20, 0.09 }
local GOLD = { 0.95, 0.78, 0.25 }

-- content = "upgrade": a treasure - in a run you pick 1 of 3 upgrades for
-- the ball in play, kept for the rest of the run (levelgen/run.lua:
-- Run:openTreasure); elsewhere a random upgrade for this level
function Chest.new(x, y, ball, content)
    local self = setmetatable({}, Chest)
    self.x, self.y = x, y
    self.kind = content       -- "upgrade" or nil (a ball)
    self.ball = ball          -- fixed content (ball name) or nil for random
    self.opened = false
    self.content = nil        -- ball name given when opened
    self.openTime = 0
    return self
end

-- Called every frame by the level. Returns true the frame the chest opens.
function Chest:update(dt, ball, level)
    if self.opened then
        self.openTime = self.openTime + dt
        return false
    end
    if not ball or not ball.body then return false end
    local bx, by = ball.body:getPosition()
    local dx, dy = bx - self.x, by - self.y
    if dx * dx + dy * dy <= Chest.TOUCH_RADIUS * Chest.TOUCH_RADIUS then
        self.opened = true
        self.openTime = 0
        if level and level.onChestOpened then level.onChestOpened(self) end
        return true
    end
    return false
end

-- Pixel sprites (4 px pixels, 6 x 5 = 24 x 20): d dark wood, w wood,
-- g gold, L lock (or the gem of a fixed ball), k the dark inside
local SPRITE_CLOSED = { "dddddd", "ggLLgg", "gwwwwg", "gwwwwg", "gddddg" }
local SPRITE_OPEN   = { "gddddg", "gkkkkg", "gwwwwg", "gwwwwg", "gddddg" }
local LID_OPEN      = { "gddddg" }
local P = 4

function Chest:draw()
    local PixelArt = require("src.pixelart")
    -- bottom of the sprite on the chest's bottom edge, snapped to the pixel grid
    local x = math.floor((self.x - Chest.WIDTH / 2) / P + 0.5) * P
    local y = math.floor((self.y + Chest.HEIGHT / 2) / P + 0.5) * P - 5 * P
    local t = love.timer.getTime()
    local palette = { d = WOOD_DARK, w = WOOD, g = GOLD, k = { 0.12, 0.07, 0.03 },
                      L = self.ball and (Chest.BALL_COLORS[self.ball] or GOLD) or { 1, 0.92, 0.55 } }

    if not self.opened then
        -- glow: a pulsing frame of faint gold pixels
        local pulse = 0.2 + 0.15 * math.sin(t * 3 + self.x)
        love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], pulse)
        for i = -1, 6 do
            love.graphics.rectangle("fill", x + i * P, y - P, P, P)
            love.graphics.rectangle("fill", x + i * P, y + 5 * P, P, P)
        end
        for j = 0, 4 do
            love.graphics.rectangle("fill", x - P, y + j * P, P, P)
            love.graphics.rectangle("fill", x + 6 * P, y + j * P, P, P)
        end
        PixelArt.draw(SPRITE_CLOSED, x, y, palette, P)
    else
        PixelArt.draw(LID_OPEN, x, y - 2 * P, palette, P)
        PixelArt.draw(SPRITE_OPEN, x, y, palette, P)
        -- the ball it contained floats up and fades, with sparkles around
        if self.content and self.openTime < 2.5 then
            local c = Chest.BALL_COLORS[self.content] or { 1, 1, 1 }
            local rise = math.floor(math.min(self.openTime, 1) * 22 / P) * P
            local alpha = 1 - math.max(0, self.openTime - 1.5)
            love.graphics.setColor(c[1], c[2], c[3], alpha)
            love.graphics.rectangle("fill", x + 1.5 * P, y - 3 * P - rise, 3 * P, 3 * P)
            love.graphics.setColor(1, 1, 1, alpha * 0.8)
            local cx, cy = x + 3 * P, y - 1.5 * P - rise
            for k = 0, 5 do
                local a = t * 2 + k * math.pi / 3
                local r = 14 + 4 * math.sin(t * 5 + k)
                love.graphics.rectangle("fill", math.floor((cx + math.cos(a) * r) / P) * P,
                                        math.floor((cy + math.sin(a) * r) / P) * P, P, P)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Game side: give the ball to the player
---------------------------------------------------------------------------

Chest.popup = nil   -- {text, color, time} shown by Chest.drawPopup

-- Pick the content of a chest: its fixed ball, otherwise a random ball the
-- player doesn't own yet (any special ball once everything is unlocked)
function Chest.pickContent(chest, progress, random)
    if chest.ball then return chest.ball end
    random = random or love.math.random
    local locked = progress.lockedNames()
    if #locked > 0 then return locked[random(1, #locked)] end
    local names = progress.BALL_NAMES
    return names[random(2, #names)]
end

-- A treasure chest: in a run the run's screen picks (1 of 3, for the rest of
-- the run); elsewhere a random upgrade on the ball for this level
function Chest.grantUpgrade(chest)
    local Game = require("src.game")
    chest.content = "upgrade"
    require("src.sound").playNice()
    if Game.run and Game.run.openTreasure and Game.run:openTreasure() then return end
    local Props = require("src.balls.props")
    local list = {}
    for _, p in ipairs(Props.LIST) do
        if not (Game.ball and Game.ball.props and Game.ball.props[p.id]) then list[#list + 1] = p end
    end
    local p = list[math.random(1, #list)]
    if not p then return end
    -- (a run: shown first, TAKE or LEAVE)
    if Game.run and Game.run.offerLevelUpgrade and Game.run:offerLevelUpgrade({ p.id }) then return end
    Chest.levelUpgrade(p.id)
end

-- An upgrade on the ball for this level: on the ball in play now and on
-- whichever ball comes into play after it (Game.session.levelProps:
-- src/loadout.lua)
function Chest.levelUpgrade(id)
    local Game = require("src.game")
    local Props = require("src.balls.props")
    local def = Props.byId[Props.resolve(id) or ""]
    if not def then return end
    if Game.session then
        Game.session.levelProps = Game.session.levelProps or {}
        table.insert(Game.session.levelProps, def.id)
    end
    if Game.ball then Props.apply(Game.ball, def.id) end
    Chest.popup = { text = "UPGRADE FOR THIS LEVEL: " .. string.upper(def.name), color = def.color, time = 0 }
end

-- Default onChestOpened handler used by the game
function Chest.grant(chest)
    if chest.kind == "upgrade" then return Chest.grantUpgrade(chest) end
    local Progress = require("src.progress")
    local UI = require("src.ui")
    local Balls = require("src.balls")
    local Game = require("src.game")
    local name, isNew
    if Game.session and Game.session.slots then
        -- a run's level: a ball is a material with upgrades (the slots), so a
        -- chest holds an upgrade - a random one: the treasure choice; the
        -- one a gate needs (chest.ball "exploding"...): its upgrade on the
        -- ball for this level. Only a gate's material (metal...) comes as
        -- a ball for this level (an extra slot).
        local Loadout = require("src.loadout")
        if not chest.ball then return Chest.grantUpgrade(chest) end
        local spec = Loadout.fromName(chest.ball)
        if spec and spec.body == "standard" and #spec.props > 0 then
            chest.content = chest.ball
            require("src.sound").playNice()
            -- (a run: shown first, TAKE or LEAVE)
            if Game.run and Game.run.offerLevelUpgrade and Game.run:offerLevelUpgrade(spec.props) then return end
            for _, id in ipairs(spec.props) do Chest.levelUpgrade(id) end
            return
        end
        name = chest.ball
        if not name then
            local missing = {}
            for _, b in ipairs(Progress.BALL_NAMES) do
                if b ~= "standard" and not Loadout.names(Game.session.slots)[b] then missing[#missing + 1] = b end
            end
            name = #missing > 0 and missing[math.random(1, #missing)] or "heavy"
        end
        chest.content = name
        Game.session.chestBall = Loadout.fromName(name)
        Game.session.owned[name] = true
        Chest.popup = { text = "BALL FOR THIS LEVEL: " .. Loadout.name(Game.session.chestBall) .. "  (key 3)",
                        color = Chest.BALL_COLORS[name] or { 1, 1, 1 }, time = 0 }
        require("src.sound").playNice()
        return
    elseif Game.session then
        -- lab / run: the ball is yours for this level / run, nothing is saved
        name = chest.ball
        if not name then
            local missing = {}
            for _, b in ipairs(Progress.BALL_NAMES) do
                if not Game.session.owned[b] then missing[#missing + 1] = b end
            end
            name = #missing > 0 and missing[math.random(1, #missing)] or "standard"
        end
        isNew = not Game.session.owned[name]
        Game.session.owned[name] = true
    else
        name = Chest.pickContent(chest, Progress)
        isNew = Progress.unlock(name)
    end
    chest.content = name

    local types = {
        standard = Balls.TYPES.STANDARD, heavy = Balls.TYPES.HEAVY, exploding = Balls.TYPES.EXPLODING,
        sticky = Balls.TYPES.STICKY, spraying = Balls.TYPES.SPRAYING, bullet = Balls.TYPES.BULLET,
        ice = Balls.TYPES.ICE_BALL, water = Balls.TYPES.WATER_BALL, growing = Balls.TYPES.GROWING_BALL,
    }
    UI.availableBalls = UI.availableBalls or {}
    UI.availableBalls[types[name]] = true

    Chest.popup = {
        text = (isNew and "NEW BALL: " or "BALL: ") .. string.upper(name),
        color = Chest.BALL_COLORS[name] or { 1, 1, 1 },
        time = 0,
    }
    local Sound = require("src.sound")
    Sound.playNice()
end

function Chest.updatePopup(dt)
    if Chest.popup then
        Chest.popup.time = Chest.popup.time + dt
        if Chest.popup.time > 2.5 then Chest.popup = nil end
    end
end

-- Screen-space banner
function Chest.drawPopup(font)
    local p = Chest.popup
    if not p then return end
    local alpha = math.min(1, p.time * 4) * math.min(1, (2.5 - p.time) * 2)
    local sw = love.graphics.getWidth()
    local prevFont = love.graphics.getFont()
    if font then love.graphics.setFont(font) end
    local f = love.graphics.getFont()
    local w = f:getWidth(p.text) + 40
    local x, y = (sw - w) / 2, 70
    love.graphics.setColor(0, 0, 0, 0.7 * alpha)
    require("src.hud_tile").box(x, y, w, f:getHeight() + 20, require("src.hud_tile").px())
    love.graphics.setColor(p.color[1], p.color[2], p.color[3], alpha)
    love.graphics.print(p.text, x + 20, y + 10)
    love.graphics.setFont(prevFont)
end

return Chest
