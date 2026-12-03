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

function Chest.new(x, y, ball)
    local self = setmetatable({}, Chest)
    self.x, self.y = x, y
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

function Chest:draw()
    local x, y = math.floor(self.x), math.floor(self.y)
    local hw, hh = Chest.WIDTH / 2, Chest.HEIGHT / 2
    local t = love.timer.getTime()

    -- Glow hint while closed
    if not self.opened then
        local pulse = 0.25 + 0.15 * math.sin(t * 3 + self.x)
        love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], pulse)
        love.graphics.rectangle("fill", x - hw - 3, y - hh - 3, Chest.WIDTH + 6, Chest.HEIGHT + 6)
    end

    -- Box
    love.graphics.setColor(WOOD)
    love.graphics.rectangle("fill", x - hw, y - hh + 6, Chest.WIDTH, Chest.HEIGHT - 6)
    love.graphics.setColor(WOOD_DARK)
    love.graphics.rectangle("fill", x - hw, y + hh - 3, Chest.WIDTH, 3)
    love.graphics.setColor(GOLD)
    love.graphics.rectangle("fill", x - hw, y - hh + 6, 3, Chest.HEIGHT - 6)
    love.graphics.rectangle("fill", x + hw - 3, y - hh + 6, 3, Chest.HEIGHT - 6)

    if self.opened then
        -- Lid flipped open behind the box
        love.graphics.setColor(WOOD_DARK)
        love.graphics.rectangle("fill", x - hw, y - hh - 4, Chest.WIDTH, 6)
        love.graphics.setColor(GOLD)
        love.graphics.rectangle("fill", x - hw, y - hh - 4, Chest.WIDTH, 2)
        -- The ball it contained floats up and fades
        if self.content and self.openTime < 2.5 then
            local c = Chest.BALL_COLORS[self.content] or { 1, 1, 1 }
            local rise = math.min(self.openTime, 1) * 22
            local alpha = 1 - math.max(0, self.openTime - 1.5)
            love.graphics.setColor(c[1], c[2], c[3], alpha)
            love.graphics.rectangle("fill", x - 6, y - hh - 10 - rise, 12, 12)
            love.graphics.setColor(1, 1, 1, alpha * 0.8)
            for k = 0, 5 do
                local a = t * 2 + k * math.pi / 3
                local r = 12 + 4 * math.sin(t * 5 + k)
                love.graphics.rectangle("fill", x + math.cos(a) * r - 1, y - hh - 4 - rise + math.sin(a) * r - 1, 3, 3)
            end
        end
    else
        -- Closed lid and lock
        love.graphics.setColor(WOOD_DARK)
        love.graphics.rectangle("fill", x - hw, y - hh, Chest.WIDTH, 7)
        love.graphics.setColor(GOLD)
        love.graphics.rectangle("fill", x - hw, y - hh + 5, Chest.WIDTH, 2)
        love.graphics.rectangle("fill", x - 3, y - hh + 4, 6, 6)
        -- Fixed content is shown as a coloured gem on the lock
        if self.ball then
            local c = Chest.BALL_COLORS[self.ball] or { 1, 1, 1 }
            love.graphics.setColor(c[1], c[2], c[3], 1)
            love.graphics.rectangle("fill", x - 2, y - hh + 5, 4, 4)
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

-- Default onChestOpened handler used by the game
function Chest.grant(chest)
    local Progress = require("src.progress")
    local UI = require("src.ui")
    local Balls = require("src.balls")
    local Game = require("src.game")
    local name, isNew
    if Game.session and Game.session.slots then
        -- a run's hole: the chest's ball is yours for this hole (an extra slot)
        local Loadout = require("src.loadout")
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
        Chest.popup = { text = "BALL FOR THIS HOLE: " .. Loadout.name(Game.session.chestBall) .. "  (key 3)",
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
    love.graphics.rectangle("fill", x, y, w, f:getHeight() + 20)
    love.graphics.setColor(p.color[1], p.color[2], p.color[3], alpha)
    love.graphics.print(p.text, x + 20, y + 10)
    love.graphics.setFont(prevFont)
end

return Chest
