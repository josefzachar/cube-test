-- levelgen/run_ui.lua - The run's screens over the game, animated:
--
-- * after a hole: the hole's coins fly into the coin counter, three offer
--   cards are dealt in. Drag a card onto one of your balls to put it there
--   (the ball shows what it would become), or click it to choose where
-- * where it goes: the card above your balls as big panels; hover one to
--   see the result, click it or drop the card on it
-- * fusion: the two ways to fuse as panels
-- * a choice lands with a burst, a pop of the new ball and a short pause
-- * while playing: the ball bar and the coin counter (picked-up coins fly
--   into it, src/coins.lua)
--
-- Only looks and input: the run's logic is levelgen/run.lua (Run:choose,
-- Run:place, Run:fuse ...). Installed into Run by run.lua.

local Loadout = require("src.loadout")
local Props = require("src.balls.props")
local BallIcon = require("src.balls.icon")
local Coins = require("src.coins")
local HudTile = require("src.hud_tile")

-- How many ball places the screens show: the run's (a "3RD BALL" card being
-- placed: the new one too)
local function nSlots()
    local run = require("src.game").run
    if not run or not run.ballSlots then return Loadout.SLOTS end
    local n = run:ballSlots()
    if run.pending and run.pending.kind == "ballslot" then n = n + 1 end
    return n
end
local ShopUI = require("levelgen.shop_ui") -- (the shop: design A1)
local MapUI = require("levelgen.map_ui")   -- (the way down: design I1)

return function(Run)

local drawScorecard -- (below)
local fonts = {}
local function font(size)
    if not fonts[size] then fonts[size] = love.graphics.newFont("fonts/pixel_font.ttf", size) end
    return fonts[size]
end

---------------------------------------------------------------------------
-- Easing
---------------------------------------------------------------------------

local function clamp01(x) return x < 0 and 0 or (x > 1 and 1 or x) end
local function outCubic(t) return 1 - (1 - t) ^ 3 end
local function outBack(t)
    local c1 = 1.70158
    return 1 + (c1 + 1) * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end
local function outElastic(t)
    if t <= 0 then return 0 elseif t >= 1 then return 1 end
    return 2 ^ (-10 * t) * math.sin((t * 10 - 0.75) * (2 * math.pi / 3)) + 1
end
-- move a toward b, fast at first (frame-rate independent)
local function approach(a, b, rate, dt) return a + (b - a) * (1 - math.exp(-rate * dt)) end
-- a pop: grows from small to 1 with a wobble, over 0.5 s since `since`
local function pop(since) return 0.55 + 0.45 * outElastic(clamp01(since / 0.55)) end

---------------------------------------------------------------------------
-- Layout (top() = the top of the screens; they are ~600 px high)
---------------------------------------------------------------------------

-- The screens are laid out for at least 1000 x 640; a smaller screen (a
-- phone) draws them scaled down: UI.scale() < 1, vw() / vh() = the size in
-- layout units. Input is divided by the scale.
local function uiScale()
    local w, h = love.graphics.getDimensions()
    return math.min(1, h / 640, w / 1000)
end
local function vw() return love.graphics.getWidth() / uiScale() end
local function vh() return love.graphics.getHeight() / uiScale() end
-- the screen safe area (notch) in layout units
local function safe()
    local s = uiScale()
    local x, y, w, h = 0, 0, love.graphics.getWidth(), love.graphics.getHeight()
    if love.window and love.window.getSafeArea then x, y, w, h = love.window.getSafeArea() end
    return x / s, y / s, w / s, h / s
end

-- How far the screen's safe area is in from each edge (UI units): the
-- rounded corners, the island, the home bar of a phone
local function insets()
    local sx, sy, sw, sh = safe()
    return sx, sy, math.max(0, vw() - (sx + sw)), math.max(0, vh() - (sy + sh))
end

local labKey -- (the lab's keys: below)
local function top() return math.max(10, vh() / 2 - 300) end
local function inside(r, x, y) return r and x and y and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end
local function center(r) return r.x + r.w / 2, r.y + r.h / 2 end

-- The offer cards
local function cardRects()
    local sw = vw()
    local w = math.min(300, (sw - 80) / 3)
    local h = 230
    local x0 = (sw - (3 * w + 40)) / 2
    local rects = {}
    for i = 1, 3 do rects[i] = { x = x0 + (i - 1) * (w + 20), y = top() + 220, w = w, h = h } end
    return rects
end

-- A treasure chest's screen: the 3 cards (scaled to fit a phone) and a
-- button to leave it - the chest may hold nothing you want
local function treasureLayout()
    local sh, y0 = vh(), top()
    local compact = sh < 620 -- (a phone: no big ball icon)
    local cardsTop = y0 + (compact and 84 or 190)
    local base = cardRects()
    local s = math.max(0.5, math.min(1, (sh - 76 - cardsTop) / base[1].h))
    local cards = {}
    for i, r in ipairs(base) do
        local cx = r.x + r.w / 2
        cards[i] = { x = cx - r.w * s / 2, y = cardsTop, w = r.w * s, h = r.h * s, cx = cx, cy = cardsTop + r.h * s / 2, s = s }
    end
    local leave = { x = vw() / 2 - 130, y = math.min(cardsTop + base[1].h * s + 16, sh - 60), w = 260, h = 48 }
    return { cards = cards, leave = leave, compact = compact }
end

-- The trader's screen: its card in the middle, your balls under it (tap
-- one: swapped for it), LEAVE
local function tradeLayout(n)
    local TL = treasureLayout()
    local card = TL.cards[2]
    local bw, gap = 96, 16
    local total = n * bw + (n - 1) * gap
    local balls = {}
    local by = card.y + card.h + 14
    for i = 1, n do balls[i] = { x = vw() / 2 - total / 2 + (i - 1) * (bw + gap), y = by, w = bw, h = 64 } end
    local leave = { x = vw() / 2 - 130, y = math.min(by + 64 + 14, vh() - 56), w = 260, h = 44 }
    return { card = card, balls = balls, leave = leave }
end

-- The way on is the big button; the shop's extras are small, at the sides
-- under the cards (a six-year-old didn't find which button goes on: three
-- buttons of the same size and the biome choice under them)
local function nextRect() return { x = vw() / 2 - 170, y = top() + 466, w = 340, h = 68 } end
local function rerollRect()
    local c = cardRects()
    return { x = c[1].x, y = top() + 478, w = 130, h = 44 }
end
local function fuseRect()
    local c = cardRects()
    return { x = c[3].x + c[3].w - 130, y = top() + 478, w = 130, h = 44 }
end
-- the choice of the next biome (before a new stretch of holes)
local function biomeRects()
    return { { x = vw() / 2 - 340, y = top() + 568, w = 330, h = 44 }, { x = vw() / 2 + 10, y = top() + 568, w = 330, h = 44 } }
end

-- "YOUR BALLS": one box per slot (the cards are dropped on them)
local function slotBoxes()
    local sw = vw()
    local gap = 20
    local w = math.min(300, (sw - 40 - gap) / nSlots())
    local x0 = (sw - (nSlots() * w + (nSlots() - 1) * gap)) / 2
    local rects = {}
    for i = 1, nSlots() do rects[i] = { x = x0 + (i - 1) * (w + gap), y = top() + 96, w = w, h = 64 } end
    return rects
end

-- The big panels of the place / fuse screens
local function panelRects(n)
    local sw = vw()
    local gap = 24
    local w = math.min(300, (sw - 40 - (n - 1) * gap) / n)
    local x0 = (sw - (n * w + (n - 1) * gap)) / 2
    local rects = {}
    for i = 1, n do rects[i] = { x = x0 + (i - 1) * (w + gap), y = top() + 262, w = w, h = 214 } end
    return rects
end
local function altRect(p) return { x = p.x + 12, y = p.y + p.h - 42, w = p.w - 24, h = 32 } end
-- LEAVE IT / BACK under the panels
local function leaveRect() return { x = vw() / 2 - 230, y = top() + 494, w = 220, h = 44 } end
local function backRect() return { x = vw() / 2 + 10, y = top() + 494, w = 220, h = 44 } end

-- The chosen card on the place screen: centre and scale
local CARD_SMALL = 0.62
local function pendingCard()
    local r = cardRects()[1]
    return vw() / 2, top() + 98 + r.h * CARD_SMALL / 2, CARD_SMALL
end

-- The coin counter of the screens (top right)
local function menuRect()
    local sx, sy, sw = safe()
    return { x = sx + sw - 96, y = sy + 8, w = 86, h = 40 }
end

local function coinBadge() local m = menuRect(); return { x = m.x - 192, y = m.y + 2, w = 180, h = 46 } end

-- The ball buttons while playing a hole (bottom left)
-- The ball bar: square tiles, the ball's icon only (hold one: what it is);
-- big enough for a thumb in flight. Many balls (the materials lab): two rows.
local BAR_GAP = 10
local function slotBarRects(n)
    -- (~72 points on the screen whatever the scale: a phone's UI is scaled
    -- down, so in layout units its tiles are bigger)
    local BAR_TILE = math.floor(math.max(76, 72 / uiScale()))
    local L, _, Rr, B = insets()
    local sh = vh() - B
    local per = n
    local size = BAR_TILE
    local room = vw() - L - Rr
    if 16 + n * (size + BAR_GAP) > room - 220 then per = math.ceil(n / 2) end
    size = math.min(BAR_TILE, math.floor((room - 240) / math.max(1, per)) - BAR_GAP)
    size = math.max(48, size)
    local rows = math.ceil(n / per)
    local rects = {}
    for i = 1, n do
        local row, col = math.floor((i - 1) / per), (i - 1) % per
        rects[i] = { x = L + 6 + col * (size + BAR_GAP), y = sh - 16 - (rows - row) * (size + BAR_GAP) + BAR_GAP, w = size, h = size }
    end
    return rects
end

---------------------------------------------------------------------------
-- What goes where
---------------------------------------------------------------------------

local TAGS = {
    add = { "+ ADD", { 0.45, 1, 0.5 } },
    new = { "NEW BALL", { 0.5, 0.8, 1 } },
    replace = { "THROW AWAY", { 1, 0.45, 0.4 } },
    swap = { "SWAP", { 1, 0.75, 0.3 } }, -- (an upgrade instead of one on a full ball)
}

-- Per slot: the option of putting the offer there (main) and, when that is
-- adding a property, throwing the ball away instead (alt); indices into
-- placeOptions. Also the index of "leave it".
local function slotTargets(self, offer)
    local opts = self:placeOptions(offer)
    local t, skip = {}, nil
    for i = 1, nSlots() do t[i] = {} end
    for k, o in ipairs(opts) do
        if o.slot and t[o.slot] then
            if t[o.slot].main then t[o.slot].alt = k else t[o.slot].main = k end
        elseif o.kind == "skip" then
            skip = k
        end
    end
    return t, opts, skip
end

local function offerSpec(o)
    if o.kind == "body" then return { body = o.id, props = {}, cap = o.cap } end
    if o.kind == "slot" or o.kind == "ballslot" then return { body = "standard", props = {} } end
    return { body = "standard", props = { o.id } }
end

-- A ball's upgrade slots: a pip for each, filled for an upgrade on it
local function drawPips(spec, x, y)
    local cap = Loadout.cap(spec)
    local used = #(spec.props or {})
    for k = 1, cap do
        local px = x + (k - 1) * 12
        if k <= used then
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.rectangle("fill", px, y, 8, 8)
        else
            love.graphics.setColor(0.7, 0.7, 0.8, 0.3)
            love.graphics.rectangle("fill", px, y, 8, 8)
        end
    end
end

---------------------------------------------------------------------------
-- Effects: particles, floating texts
---------------------------------------------------------------------------

local GOLD = { 1, 0.85, 0.2 }

local function ui(self)
    if not self.ui then
        self.ui = { t = 0, since = 0, deal = 0, cards = {}, hp = {}, particles = {}, floats = {}, flyers = {},
                    coinShown = self.coins, lastCoins = self.coins, coinPulse = 10 }
    end
    return self.ui
end

local function burst(u, x, y, col, n, speed)
    for k = 1, n do
        local a = math.random() * math.pi * 2
        local s = (0.3 + math.random() * 0.7) * (speed or 260)
        local c = math.random() < 0.3 and GOLD or col
        u.particles[#u.particles + 1] = { x = x, y = y, vx = math.cos(a) * s, vy = math.sin(a) * s - 80,
            t = 0, life = 0.5 + math.random() * 0.5, col = c, size = math.random(2, 4) * 2 }
    end
end

local function float(u, text, x, y, col)
    u.floats[#u.floats + 1] = { text = text, x = x, y = y, t = 0, col = col }
end

-- Coins flying from (x, y) into the counter: `total` coins in up to 12 flyers
local function coinRain(u, total, x, y)
    local n = math.min(12, total)
    for k = 1, n do
        local v = math.floor(total / n) + ((k <= total % n) and 1 or 0)
        u.flyers[#u.flyers + 1] = { x = x + (math.random() - 0.5) * 160, y = y + (math.random() - 0.5) * 20,
                                    t = -0.35 - k * 0.07, v = v }
    end
end

local FLY = 0.55

---------------------------------------------------------------------------
-- Per frame
---------------------------------------------------------------------------

local function enter(self, u, from, to)
    u.since = 0
    if to == "reward" and from == "playing" then
        -- the hole's coins fly into the counter
        local got = self.last and self.last.coins or 0
        u.coinShown = self.coins - got
        u.lastCoins = self.coins
        local sw = vw()
        coinRain(u, got, sw / 2, top() + 48)
        burst(u, sw / 2, top() + 16, GOLD, 26, 300)
    elseif to == "complete" then
        local sw, sh = vw(), vh()
        for k = 1, 5 do
            burst(u, sw * k / 6, sh / 2 - 80, ({ { 1, 0.4, 0.4 }, { 0.4, 1, 0.5 }, { 0.5, 0.7, 1 }, GOLD, { 1, 0.5, 1 } })[k], 24, 380)
        end
    end
end

-- Where the pointer is over: {slot, alt} of the place panels / slot boxes
local function hotTarget(self, u)
    local x, y = u.mx, u.my
    if self.state == "reward" and u.drag then
        for i, r in ipairs(slotBoxes()) do if inside(r, x, y) then return { slot = i } end end
    elseif self.state == "place" then
        for i, r in ipairs(panelRects(nSlots())) do
            if inside(r, x, y) then
                local targets = slotTargets(self)
                if targets[i].alt and inside(altRect(r), x, y) and not u.drag then return { slot = i, alt = true } end
                return { slot = i }
            end
        end
    elseif self.state == "fuse" then
        for i, r in ipairs(panelRects(2)) do if inside(r, x, y) then return { slot = i } end end
    end
end

local function finishOutro(self)
    local u = ui(self)
    local o = u.outro
    u.outro = nil
    if not (o and o.stay) then self:startHole() end -- (bought at the stand: back to it)
    if o and o.thenNext and self.state == "reward" then ShopUI.next(self, u) end -- (bought on the way out: on)
end

function Run:animate(dt)
    local u = ui(self)
    u.t = u.t + dt
    if not u.touch and love.mouse then u.mx, u.my = love.mouse.getPosition(); u.mx, u.my = u.mx / uiScale(), u.my / uiScale() end
    u.mx, u.my = u.mx or 0, u.my or 0
    if u.shopShake then -- (a card you can't pay for shakes)
        u.shopShake.t = u.shopShake.t + dt
        if u.shopShake.t > 0.4 then u.shopShake = nil end
    end
    if self.state ~= "reward" and self.state ~= "place" then u.shopSel = nil end

    if self.state ~= u.screen and not u.outro then
        enter(self, u, u.screen, self.state)
        u.screen = self.state
    end
    u.since = u.since + dt
    if self.offers ~= u.offers then -- new offers (a new screen or a reroll): deal them
        u.offers, u.deal, u.cards = self.offers, 0, {}
    end
    u.deal = u.deal + dt

    -- coins: spent ones go at once (with a "-n"), won ones fly in
    if self.coins < u.lastCoins then
        local b = coinBadge()
        local fx, fy = b.x + b.w / 2, b.y + b.h + 6
        if u.moneyAt then fx, fy = u.moneyAt[1] + 30, u.moneyAt[2] + 34 end
        float(u, "-" .. (u.lastCoins - self.coins), fx, fy, { 1, 0.45, 0.4 })
        u.coinShown = u.coinShown - (u.lastCoins - self.coins)
    end
    u.lastCoins = self.coins
    for i = #u.flyers, 1, -1 do
        local f = u.flyers[i]
        f.t = f.t + dt
        if f.t >= FLY then
            table.remove(u.flyers, i)
            u.coinShown = u.coinShown + f.v
            u.coinPulse = 0
        end
    end
    if #u.flyers == 0 then u.coinShown = self.coins end
    u.coinPulse = u.coinPulse + dt

    -- the dragged card
    local d = u.drag
    if d then
        if (u.mx - d.x0) ^ 2 + (u.my - d.y0) ^ 2 > 64 then d.moved = true end
        d.vx = approach(d.vx, (u.mx - (d.px or u.mx)) / math.max(dt, 1e-3), 12, dt)
        d.px = u.mx
        d.scale = approach(d.scale, d.moved and (u.hot and 0.3 or d.target) or d.scale, 14, dt) -- (small over a ball: it shows the result)
    end
    for i = 1, 3 do
        local c = u.cards[i] or { hover = 0, bx = 0, by = 0 }
        u.cards[i] = c
        local hot = self.state == "reward" and not u.drag and inside(cardRects()[i], u.mx, u.my)
        c.hover = approach(c.hover, hot and 1 or 0, 14, dt)
        c.bx, c.by = approach(c.bx, 0, 10, dt), approach(c.by, 0, 10, dt)
    end

    -- hover on the panels / boxes (and when it changed: for the pop)
    local hot = hotTarget(self, u)
    local key = hot and (hot.slot .. (hot.alt and "a" or "")) or nil
    if key ~= u.hotKey then u.hotKey, u.hotSince = key, 0 end
    u.hot = hot
    u.hotSince = (u.hotSince or 0) + dt
    for i = 1, nSlots() do u.hp[i] = approach(u.hp[i] or 0, (hot and hot.slot == i) and 1 or 0, 12, dt) end

    -- effects
    for i = #u.particles, 1, -1 do
        local p = u.particles[i]
        p.t = p.t + dt
        p.vy = p.vy + 500 * dt
        p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
        if p.t >= p.life then table.remove(u.particles, i) end
    end
    for i = #u.floats, 1, -1 do
        local f = u.floats[i]
        f.t = f.t + dt
        if f.t >= 1.1 then table.remove(u.floats, i) end
    end
    if u.fly then u.fly.t = u.fly.t + dt; if u.fly.t > 0.35 then u.fly = nil end end
    if u.fused then u.fused.t = u.fused.t + dt; if u.fused.t > 0.9 then u.fused = nil end end

    -- a choice landing
    local o = u.outro
    if o then
        o.t = o.t + dt
        if not o.hit and o.t >= o.hitAt then
            o.hit = true
            local x, y = center(o.rect)
            burst(u, x, y, Loadout.color(o.spec), 40, 320)
            local b = TAGS[o.kind]
            float(u, o.text, x, o.rect.y - 4, b and b[2] or GOLD)
        end
        if o.t >= o.dur then finishOutro(self) end
    end
end

---------------------------------------------------------------------------
-- Actions with their animations
---------------------------------------------------------------------------

-- Option k of the place screen: put it there, then the landing
function Run:commitPlace(k, from)
    local u = ui(self)
    local opt = self:placeOptions()[k]
    local offer = self.pending
    local old, hole = opt and opt.slot and self.slots[opt.slot], self.hole
    if not opt or not self:place(k) then return false end
    if not opt.spec then -- left it
        if self.state == "playing" then self:startHole() end
        return true
    end
    local rect
    if from and from.rect then
        rect = from.rect -- (the shop's ball box)
    elseif from and from.small then
        rect = slotBoxes()[opt.slot]
    else
        rect = panelRects(nSlots())[opt.slot]
    end
    local fx, fy, fs = pendingCard()
    from = from or { x = fx, y = fy, s = fs }
    -- (the +1 SLOT card has no upgrade: offer.kind "slot", no id)
    local prop = offer and offer.kind == "prop" and Props.byId[offer.id]
    local text = offer and offer.kind == "slot" and "+1 SLOT!"
        or offer and offer.kind == "ballslot" and "3RD BALL!"
        or opt.kind == "add" and prop and ("+ " .. string.upper(prop.name))
        or opt.kind == "new" and "NEW BALL!" or "SWAPPED!"
    u.outro = { stay = self.state ~= "playing", t = 0, hitAt = 0.26, dur = 1.15, slot = opt.slot, kind = opt.kind, spec = opt.spec, offer = offer,
                small = from.small, shop = from.shop, thenNext = from.thenNext, rect = rect, from = from, text = text, old = old, hole = hole }
    u.drag = nil
    return true
end

-- Offer i: off to the place screen, the card flying there
local function chooseOffer(self, i, from)
    local u = ui(self)
    if self:choose(i) then
        local r = cardRects()[i]
        local x, y = center(r)
        u.fly = { t = 0, x = from and from.x or x, y = from and from.y or y, s = from and from.s or 1 }
        return true
    end
end

local function pickFuse(self, k)
    local opt = self:fuseOptions()[k]
    if not opt then return end
    if opt.spec then
        if self:fuse(k) then
            local u = ui(self)
            u.fused = { t = 0 }
            local x, y = center(slotBoxes()[1])
            burst(u, x, y, Loadout.color(self.slots[1]), 40, 320)
            float(u, "FUSED!", x, y - 40, GOLD)
        end
    elseif opt.short == "BACK" then
        self:fuse(k)
    end
end

-- Option i of the place / fuse screen (keys)
function Run:pickListed(i)
    if self.state == "place" then
        self:commitPlace(i)
    elseif self.state == "fuse" then
        pickFuse(self, i)
    end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

-- y to print one line of the current font at so that its capitals sit in the
-- middle of a box (y, h): the pixel font's capitals are not centred in its
-- line height
local function midY(y, h)
    return math.floor(y + h / 2 - love.graphics.getFont():getAscent() * 0.6 + 0.5)
end

local function drawButton(r, label, col, hot, enabled, textX)
    if enabled == nil then enabled = true end
    -- (a box tinted by its colour; hot: lighter)
    col = col or { 0.5, 0.5, 0.55 }
    local a = enabled and 1 or 0.4
    local lift = hot and enabled and 0.1 or 0
    love.graphics.setColor(0.1 + col[1] * 0.18 + lift, 0.1 + col[2] * 0.18 + lift, 0.14 + col[3] * 0.18 + lift, 0.95)
    HudTile.box(r.x, r.y, r.w, r.h)
    if label then
        love.graphics.setColor(1, 1, 1, a)
        local tx = textX or (r.x + 14)
        love.graphics.printf(label, tx, midY(r.y, r.h), r.x + r.w - tx - 8, "left")
    end
end

-- Text centred in a width, wrapped; returns its height
local function centredText(text, x, y, w)
    local f = love.graphics.getFont()
    local _, lines = f:getWrap(text, w)
    love.graphics.printf(text, x, y, w, "center")
    return #lines * f:getHeight()
end

local function drawTag(kind, x, y, alpha)
    local tag = TAGS[kind]
    if not tag then return end
    local f = love.graphics.getFont()
    local w = f:getWidth(tag[1]) + 14
    love.graphics.setColor(tag[2][1] * 0.3, tag[2][2] * 0.3, tag[2][3] * 0.3, 0.95 * (alpha or 1))
    HudTile.box(x - w, y, w, 22)
    love.graphics.setColor(tag[2][1], tag[2][2], tag[2][3], alpha or 1)
    love.graphics.print(tag[1], x - w + 7, y + 3)
end

-- Your balls, as text (tests, the console)
function Run:slotsText()
    local parts = {}
    for i = 1, nSlots() do
        parts[#parts + 1] = i .. ": " .. (self.slots[i] and Loadout.name(self.slots[i]) or "(empty)")
    end
    return "YOUR BALLS   " .. table.concat(parts, "     ")
end

-- "YOUR BALLS" boxes. While a card is dragged, the balls it can go on glow
-- and the one under it shows what it would become.
local function drawSlotBoxes(self, u, opts)
    opts = opts or {}
    local sw = vw()
    love.graphics.setFont(font(16))
    love.graphics.setColor(0.7, 0.7, 0.75, 1)
    local targets = opts.offer and slotTargets(self, opts.offer)
    local pulse = 0.5 + 0.5 * math.sin(u.t * 7)
    for i, r in ipairs(slotBoxes()) do
        local spec = self.slots[i]
        local opt = targets and targets[i].main and self:placeOptions(opts.offer)[targets[i].main]
        local hot = opt and u.hot and u.hot.slot == i
        love.graphics.setColor(hot and 0.2 or 0.12, hot and 0.2 or 0.12, hot and 0.28 or 0.17, 0.95)
        HudTile.box(r.x, r.y, r.w, r.h)
        if opt then -- (it can go here: a strip along its foot, pulsing)
            local c = TAGS[opt.kind][2]
            love.graphics.setColor(c[1], c[2], c[3], hot and 1 or 0.35 + 0.45 * pulse)
            HudTile.foot(r.x, r.y, r.w, r.h, hot and 6 or 4)
        end

        local show, scale = spec, 2
        if hot then show, scale = opt.spec, 2 * pop(u.hotSince) end
        if opts.popSlot == i then show, scale = opts.popSpec, 2 * opts.popScale end
        local f = love.graphics.getFont()
        if show then
            BallIcon.draw(show, r.x + 40, r.y + 32, scale)
            love.graphics.setColor(1, 1, 1, 1)
            local name = Loadout.name(show)
            local _, lines = f:getWrap(name, r.w - 104)
            local ty = r.y + (r.h - #lines * f:getHeight()) / 2
            love.graphics.print(i .. ".", r.x + 76, ty)
            love.graphics.printf(name, r.x + 96, ty, r.w - 104, "left")
            drawPips(show, r.x + 96, r.y + r.h - 12)
        else
            love.graphics.setColor(0.4, 0.4, 0.45, 0.35)
            HudTile.box(r.x + 20, r.y + 12, 40, 40)
            love.graphics.setColor(0.4, 0.4, 0.45, 1)
            love.graphics.print(i .. ".  (empty)", r.x + 76, r.y + 22)
        end
        if opt then drawTag(opt.kind, r.x + r.w - 6, r.y - 11, hot and 1 or 0.7) end
    end
end

-- A ball icon with a sign before it ("->", "+")
local function sign(s, x, cy, alpha)
    love.graphics.setColor(1, 0.85, 0.2, alpha or 1)
    local f = love.graphics.getFont()
    love.graphics.print(s, x - f:getWidth(s) / 2, cy - f:getHeight() / 2)
end

-- An offer card at (0, 0, w, h)
local function drawCard(w, h, i, o, hot, t)
    local title, text, col = Run.describe(o)
    -- glow behind a hovered card
    if hot > 0.01 then
        love.graphics.setColor(col[1], col[2], col[3], 0.25 * hot)
        HudTile.box(-8, -8, w + 16, h + 16)
    end
    local b = 0.1 + 0.1 * hot -- (tinted by its kind's colour)
    love.graphics.setColor(b + col[1] * 0.06, b + col[2] * 0.06, b + 0.06 + col[3] * 0.06, 1)
    HudTile.box(0, 0, w, h)
    -- the ball on a little backdrop (a property is shown on a plain ball)
    local cx, cy = w / 2, 62 - 4 * hot + math.sin(t * 5 + i) * 2 * hot
    love.graphics.setColor(0.06, 0.06, 0.09, 1)
    HudTile.box(w / 2 - 60, 16, 120, 92)
    if o.kind == "mystery" then -- (the trader's ball: hidden)
        love.graphics.setFont(font(48))
        love.graphics.setColor(0.75, 0.5, 1, 1)
        love.graphics.printf("?", 0, cy - 26, w, "center")
    else
        BallIcon.draw(offerSpec(o), cx, cy, 3 + 0.4 * hot)
    end
    love.graphics.setFont(font(16))
    -- an upgrade: when it acts (in flight / on a hit / when it stops / always)
    local trig = o.kind == "prop" and Props.byId[o.id] and Props.TRIGGERS[Props.byId[o.id].trigger or "always"]
    if trig then
        local f = love.graphics.getFont()
        local tw = f:getWidth(trig.label) + 12
        love.graphics.setColor(0.04, 0.04, 0.06, 0.92)
        HudTile.box(w / 2 - tw / 2, 96, tw, 20)
        love.graphics.setColor(trig.color[1], trig.color[2], trig.color[3], 1)
        love.graphics.printf(trig.label, 0, midY(96, 20), w, "center")
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(title, 12, 120, w - 24, "center")
    love.graphics.setColor(0.8, 0.8, 0.86, 1)
    love.graphics.printf(text, 14, 150, w - 28, "center")
    if o.goodFor then -- helps in the next hole's biome
        local title = require("levelgen.themes").TITLE[o.goodFor] or ""
        love.graphics.setColor(0.45, 1, 0.55, 1)
        love.graphics.printf((title:gsub("^THE ", "")), 10, h - 26, w - 20, "center")
    end
    if o.price then -- a shop card: its price
        local label = tostring(o.price)
        local f = love.graphics.getFont()
        local bw = f:getWidth(label) + 40
        love.graphics.setColor(0.08, 0.08, 0.1, 0.95)
        HudTile.box(w - bw - 6, 14, bw, 28)
        local ok = o.afford ~= false
        Coins.drawIcon(w - bw + 12, 28, 3, i)
        love.graphics.setColor(ok and 1 or 1, ok and 0.9 or 0.45, ok and 0.5 or 0.4, 1)
        love.graphics.print(label, w - bw + 26, midY(14, 28))
    end
end

-- A card centred on (cx, cy), scaled and turned
local function drawCardAt(i, o, hot, t, cx, cy, scale, rot)
    local r = cardRects()[1]
    love.graphics.push()
    love.graphics.translate(cx, cy)
    love.graphics.rotate(rot or 0)
    love.graphics.scale(scale)
    love.graphics.translate(-r.w / 2, -r.h / 2)
    drawCard(r.w, r.h, i, o, hot, t)
    love.graphics.pop()
end

local function drawCards(self, u, list)
    list = list or self.offers
    local rects = cardRects()
    for i, r in ipairs(rects) do
        local o = list and list[i]
        if o then o.price = self:priceOf(o); o.afford = self.coins >= o.price end
        local c = u.cards[i]
        if o and c and not (u.drag and u.drag.i == i and u.drag.kind == "offer") then
            -- dealt in one after another: up from below, turning upright
            local p = clamp01((u.deal - 0.12 * (i - 1) - (u.since < 0.6 and 0.25 or 0)) / 0.5)
            if p > 0 then
                local e = outBack(p)
                local cx, cy = center(r)
                cx, cy = cx + c.bx, cy + c.by + (1 - e) * 320 - 10 * c.hover
                drawCardAt(i, o, c.hover, u.t, cx, cy, (0.85 + 0.15 * e) * (1 + 0.04 * c.hover), (1 - e) * (i - 2) * 0.35)
            end
        end
    end
    -- the dragged card on top, leaning with the motion
    local d = u.drag
    if d and d.kind == "offer" and self.offers[d.i] then
        local cx, cy = u.mx - d.ox * d.scale, u.my - d.oy * d.scale
        local rot = math.max(-0.3, math.min(0.3, d.vx * 0.0012))
        drawCardAt(d.i, self.offers[d.i], 1, u.t, cx, cy, d.scale, rot)
    end
end

-- A big panel of the place screen: your ball i, and on hover what it becomes
local function drawPlacePanel(self, u, i, r, targets, opts)
    local spec = self.slots[i]
    local t = targets[i]
    local hot = u.hot and u.hot.slot == i
    local k = hot and (u.hot.alt and t.alt or t.main) or t.main
    local opt = k and opts[k]
    local hp = u.hp[i] or 0
    local enabled = t.main ~= nil
    local pulse = 0.5 + 0.5 * math.sin(u.t * 5 + i)

    local b = 0.11 + 0.08 * hp
    love.graphics.setColor(b, b, b + 0.06, 0.97)
    HudTile.box(r.x, r.y - 6 * hp, r.w, r.h)
    local ry = r.y - 6 * hp
    if opt and enabled then -- (its kind's colour: a strip along its foot)
        local c = TAGS[opt.kind][2]
        love.graphics.setColor(c[1], c[2], c[3], 0.4 + 0.3 * pulse + 0.3 * hp)
        HudTile.foot(r.x, ry, r.w, r.h, 4 + 2 * hp)
    end

    love.graphics.setFont(font(16))
    love.graphics.setColor(0.75, 0.75, 0.8, 1)
    love.graphics.print(tostring(i), r.x + 12, ry + 10)
    if opt then drawTag(opt.kind, r.x + r.w - 10, ry + 8, enabled and (0.6 + 0.4 * hp) or 0.4) end

    -- the ball: alone, or (hovered) slid aside with what it becomes next to it
    local cx, cy = r.x + r.w / 2, ry + 92
    local cur = spec
    if hot and opt then
        local q = outCubic(hp)
        if cur then
            BallIcon.draw(cur, cx - 62 * q, cy, 3 - 1 * q, { alpha = opt.kind == "replace" and 0.45 or nil, still = true })
        end
        sign("->", cx - 8, cy, q)
        BallIcon.draw(opt.spec, cx + 52 * q, cy, 3.2 * pop(u.hotSince))
    elseif cur then
        BallIcon.draw(cur, cx, cy + math.sin(u.t * 3 + i) * 2 * (enabled and 1 or 0), 3)
    else
        love.graphics.setColor(0.4, 0.4, 0.5, 0.2 + 0.15 * pulse)
        HudTile.box(cx - 30, cy - 30, 60, 60)
        love.graphics.setColor(0.4, 0.4, 0.5, 0.6 + 0.4 * pulse)
        love.graphics.printf("EMPTY", r.x, cy - 9, r.w, "center")
    end

    -- name: what it becomes (hovered) or what it is
    love.graphics.setColor(1, 1, 1, enabled and 1 or 0.5)
    local name = (hot and opt and opt.spec) and Loadout.name(opt.spec) or (cur and Loadout.name(cur) or "")
    centredText(name, r.x + 10, ry + 140, r.w - 20)
    if t.alt then
        local ar = altRect({ x = r.x, y = ry, w = r.w, h = r.h })
        local ah = hot and u.hot.alt
        local ao = opts[t.alt]
        drawButton(ar, "OR " .. (ao and ao.short or "THROW AWAY"), TAGS[ao and ao.kind or "replace"][2], ah, true)
    end
end

-- A panel of the fusion screen: keep the body of ball k
local function drawFusePanel(self, u, k, r, o)
    local hp = u.hp[k] or 0
    local hot = u.hot and u.hot.slot == k
    local ry = r.y - 6 * hp
    local b = 0.11 + 0.08 * hp
    love.graphics.setColor(b, b, b + 0.06, 0.97)
    HudTile.box(r.x, ry, r.w, r.h)
    if o.spec then
        love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 0.4 + 0.6 * hp)
        HudTile.foot(r.x, ry, r.w, r.h, 4 + 2 * hp)
    end
    love.graphics.setFont(font(16))
    love.graphics.setColor(1, 1, 1, o.spec and 1 or 0.5)
    centredText(o.short, r.x + 10, ry + 10, r.w - 20)
    -- the two balls come together into one
    local cx, cy = r.x + r.w / 2, ry + 100
    local q = outCubic(hp)
    local keep, other = self.slots[o.keep], self.slots[3 - o.keep]
    if o.spec and q > 0.05 then
        BallIcon.draw(keep, cx - 70 + 20 * q, cy, 2, { still = true })
        BallIcon.draw(other, cx - 10 - 40 * q, cy, 2 * (1 - 0.6 * q), { still = true })
        sign("->", cx + 26, cy, q)
        BallIcon.draw(o.spec, cx + 74, cy, 2.6 * (hot and pop(u.hotSince) or 1))
    else
        BallIcon.draw(keep, cx - 70, cy, 2)
        sign("+", cx - 35, cy)
        BallIcon.draw(other, cx, cy, 1.6)
        if o.spec then
            sign("->", cx + 34, cy)
            BallIcon.draw(o.spec, cx + 76, cy, 2.2)
        end
    end
    love.graphics.setColor(o.spec and 1 or 0.8, o.spec and 1 or 0.5, o.spec and 1 or 0.5, 1)
    centredText(o.spec and Loadout.name(o.spec) or (o.why or ""), r.x + 10, ry + 150, r.w - 20)
end

local function drawCoinBadge(u, value)
    local r = coinBadge()
    local p = clamp01(u.coinPulse / 0.25)
    local s = 1 + 0.25 * (1 - p)
    local glow = 0.12 * (1 - p) -- (coins coming in: it lights up)
    love.graphics.setColor(0.1 + glow, 0.1 + glow * 0.8, 0.14, 0.95)
    HudTile.box(r.x, r.y, r.w, r.h)
    Coins.drawIcon(r.x + 28, r.y + r.h / 2, 4 * s, 0)
    love.graphics.setFont(font(28))
    love.graphics.setColor(1, 1 - 0.15 * p, 0.6 - 0.4 * p, 1)
    love.graphics.push()
    love.graphics.translate(r.x + 56, r.y + r.h / 2)
    love.graphics.scale(s)
    love.graphics.print(tostring(math.floor(value + 0.5)), 0, -15)
    love.graphics.pop()
end

local function drawEffects(u)
    local b = coinBadge()
    local tx, ty = b.x + 28, b.y + b.h / 2
    if u.moneyAt then tx, ty = u.moneyAt[1], u.moneyAt[2] end -- (the shop: the money, top centre)
    for i, f in ipairs(u.flyers) do
        if f.t >= 0 then
            local p = clamp01(f.t / FLY)
            p = p * p
            local cx, cy = f.x + (tx - f.x) * 0.3, math.max(20, math.min(f.y, ty) - 40)
            local q = 1 - p
            Coins.drawIcon(math.floor(q * q * f.x + 2 * q * p * cx + p * p * tx),
                           math.floor(q * q * f.y + 2 * q * p * cy + p * p * ty), 4 - p, i)
        elseif f.t > -0.35 then -- popping out first
            Coins.drawIcon(math.floor(f.x), math.floor(f.y), 4 * outBack(clamp01((f.t + 0.35) / 0.35)), i)
        end
    end
    for _, p in ipairs(u.particles) do
        love.graphics.setColor(p.col[1], p.col[2], p.col[3], 1 - p.t / p.life)
        love.graphics.rectangle("fill", math.floor(p.x), math.floor(p.y), p.size, p.size)
    end
    love.graphics.setFont(font(28))
    for _, f in ipairs(u.floats) do
        local a = 1 - clamp01((f.t - 0.6) / 0.5)
        local s = 0.6 + 0.4 * outBack(clamp01(f.t / 0.3))
        local w = love.graphics.getFont():getWidth(f.text)
        love.graphics.push()
        love.graphics.translate(f.x, f.y - 40 * outCubic(clamp01(f.t / 1.1)))
        love.graphics.scale(s)
        love.graphics.setColor(0, 0, 0, 0.6 * a)
        love.graphics.print(f.text, -w / 2 + 2, -12)
        love.graphics.setColor(f.col[1], f.col[2], f.col[3], a)
        love.graphics.print(f.text, -w / 2, -14)
        love.graphics.pop()
    end
end

-- The materials lab on a desktop: the name of what the mouse points at
local T = require("src.cell_types").TYPES
local MATERIAL_NAMES = {
    [T.SAND] = "SAND", [T.STONE] = "ROCK", [T.WATER] = "WATER", [T.SPRAY_WATER] = "SPRAYED WATER",
    [T.DIRT] = "EARTH", [T.FIRE] = "FIRE", [T.SMOKE] = "SMOKE / STEAM", [T.WIN_HOLE] = "THE PORTAL",
    [T.ICE] = "ICE", [T.LAVA] = "LAVA", [T.GOLD] = "GOLD ORE", [T.NUGGET] = "GOLD NUGGET",
    [T.GLASS] = "GLASS", [T.TURF] = "FAIRWAY", [T.MUD] = "MUD", [T.PIPE] = "OLD PIPE",
    [T.GAS] = "BOG GAS", [T.SALT] = "ROCK SALT", [T.SNOW] = "SNOW",
    [T.POWDER] = "GUNPOWDER", [T.BEAM] = "TIMBER",
}
local function hoverName(level)
    local x, y = level.hoverX, level.hoverY
    if not x then return nil end
    for _, b in ipairs(level.barrels or {}) do
        if b.body and not b.exploded then
            for _, f in ipairs(b.body:getFixtures()) do
                if f:testPoint(x, y) then return string.upper(b.kind or "explosive") .. " BARREL" end
            end
        end
    end
    for _, b in ipairs(level.boulders or {}) do
        if b.body then
            for _, f in ipairs(b.body:getFixtures()) do
                if f:testPoint(x, y) then
                    return b.material and ("FALLEN " .. (MATERIAL_NAMES[b.material] or "PIECE")) or "BOULDER"
                end
            end
        end
    end
    local CS = require("src.cell_types").SIZE
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local row = level.cells[gy]
    local cell = row and row[gx]
    if not cell then return nil end
    if cell.type == T.DIRT and cell.burnt then return "EARTH (burnt grass)" end
    if cell.type == T.DIRT and cell.hasGrass then return "EARTH (grass)" end
    return MATERIAL_NAMES[cell.type]
end
local function drawHoverName()
    local Game = require("src.game")
    local level = Game.level
    if not (level and level.hoverProbe) then return end
    local name = hoverName(level)
    if not name then return end
    local mx, my = love.mouse.getPosition()
    mx, my = mx / uiScale(), my / uiScale()
    love.graphics.setFont(font(16))
    local f = love.graphics.getFont()
    local w, h = f:getWidth(name) + 16, 26
    local x, y = mx + 16, my - h - 6
    if x + w > vw() then x = mx - w - 16 end
    if y < 0 then y = my + 20 end
    love.graphics.setColor(0, 0, 0, 0.75)
    HudTile.box(x, y, w, h)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print(name, x + 8, midY(y, h))
end

-- The materials lab on a keyboard: any material with any upgrade on the ball
-- in play ([ ] the material, , . the upgrade) - to try every combination
-- in one level (docs/BALL_MATERIALS.md §7c)
labKey = function(self, key)
    local step = (key == "]" or key == ".") and 1 or ((key == "[" or key == ",") and -1 or nil)
    if not step then return false end
    local Game = require("src.game")
    local s = Game.session
    if not (s and s.slots and type(s.slot) == "number") then return false end
    local spec = Loadout.copy(s.slots[s.slot])
    if key == "[" or key == "]" then
        local list = Loadout.BODIES
        local k = 1
        for i, b in ipairs(list) do if b == spec.body then k = i end end
        spec.body = list[(k - 1 + step) % #list + 1]
    else
        local ids = { false }
        for _, p in ipairs(require("src.balls.props").LIST) do ids[#ids + 1] = p.id end
        local k = 1
        for i, id in ipairs(ids) do if id == (spec.props[1] or false) then k = i end end
        local id = ids[(k - 1 + step) % #ids + 1]
        spec.props = id and { id } or {}
    end
    s.slots[s.slot] = spec
    if self.slots[s.slot] then self.slots[s.slot] = Loadout.copy(spec) end
    if s.lost then s.lost[s.slot] = nil end
    Loadout.selectSlot(Game, s.slot, true)
    require("levelgen.lab_build").save(self.slots)
    return true
end

-- The lab's BUILD button (levelgen/lab_build.lua): top left, under the status
local LabBuild = require("levelgen.lab_build")
local function buildRect() local L, T = insets(); return { x = L + 16, y = T + 140, w = 130, h = 48 } end

function Run:openBuild()
    local Game = require("src.game")
    local s = Game.session
    local spec = s and s.slots and type(s.slot) == "number" and s.slots[s.slot]
    self.build = LabBuild.new(spec)
    self.state = "build"
end

-- (a small screen: the panel laid out wider and scaled down to fit - every
-- tile stays on screen; returns the layout and the scale)
local function buildLayout()
    local w, h = vw(), vh()
    local f = 1
    local L = LabBuild.layout(w, h, top())
    for _ = 1, 3 do
        if L.bottom + 10 <= h / f then break end
        f = f * h / f / (L.bottom + 10)
        L = LabBuild.layout(w / f, h / f, 10)
    end
    return L, f
end

local function buildPressed(self, x, y)
    local Game = require("src.game")
    local s = Game.session
    local L, f = buildLayout()
    local act = LabBuild.pressed(self.build, L, x / f, y / f)
    if act == "apply" and s and type(s.slot) == "number" then
        LabBuild.apply(self, LabBuild.spec(self.build), s.slot)
        self.state = "playing"
    elseif act == "add" and s and s.slots and #s.slots < LabBuild.MAX_SLOTS then
        LabBuild.apply(self, LabBuild.spec(self.build), #s.slots + 1)
        self.state = "playing"
    elseif act == "reset" then
        LabBuild.clear()
        self.state = "playing"
        Run.startLab()
    elseif act == "close" then
        self.state = "playing"
    end
    return true
end
Run.buildPressed = buildPressed

local function drawBuild(self, u)
    local Game = require("src.game")
    local s = Game.session
    love.graphics.setColor(0, 0, 0, 0.85)
    love.graphics.rectangle("fill", 0, 0, vw(), vh())
    local L, f = buildLayout()
    love.graphics.push()
    love.graphics.scale(f)
    LabBuild.draw(self.build, L, {
        font = font, drawButton = drawButton, mx = (u.mx or 0) / f, my = (u.my or 0) / f,
        slot = s and s.slot, canAdd = s and s.slots and #s.slots < LabBuild.MAX_SLOTS,
    })
    love.graphics.pop()
end

local function drawBuildButton(self, u)
    if self.mode ~= "lab" then return end
    local r = buildRect()
    love.graphics.setFont(font(18))
    drawButton(r, nil, { 0.6, 1, 0.6 }, inside(r, u.mx, u.my), true)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.print("BUILD", r.x + 34, midY(r.y, r.h))
end

local function drawLabHint(self)
    if self.mode ~= "lab" or require("src.menu").isMobileDevice() then return end
    love.graphics.setFont(font(14))
    local text = "LAB   [ ] material    , . upgrade    BUILD: any ball"
    local f = love.graphics.getFont()
    love.graphics.setColor(0, 0, 0, 0.55)
    local L, T = insets()
    HudTile.box(L, T + 194, f:getWidth(text) + 16, 22)
    love.graphics.setColor(0.8, 0.9, 1, 1)
    love.graphics.print(text, L + 8, T + 197)
end

-- What a lost ball's slot shows: why it was lost (a coal, shards, a drop)
local LOST_ICONS = {
    burnt = { rows = { ".kk.", "kokk", "kkok", ".kk." }, pal = { k = { 0.15, 0.13, 0.12 }, o = { 1, 0.45, 0.1 } } },
    shattered = { rows = { "g..g", ".g.g", "g.g.", ".g.g" }, pal = { g = { 0.6, 0.9, 0.95 } } },
    melted = { rows = { ".b..", ".bb.", "bbbb", ".bb." }, pal = { b = { 0.35, 0.65, 1 } } },
    crumbled = { rows = { "g...", "..g.", ".g..", "g..g" }, pal = { g = { 0.62, 0.6, 0.56 } } },
}
local function drawLostIcon(why, x, y)
    local key = why:find("BURNT") and "burnt" or why:find("SHATTER") and "shattered" or why:find("MELT") and "melted"
        or why:find("CRUMBL") and "crumbled" or "burnt"
    local icon = LOST_ICONS[key]
    require("src.pixelart").draw(icon.rows, x - 10, y - 10, icon.pal, 5)
end

-- The balls the bar shows: none when there's only one ball to play (nothing
-- to switch to)
local function barBalls(Game)
    local list = Loadout.gameBalls(Game)
    if not list then return nil end
    local usable = 0
    for _, item in ipairs(list) do if not item.lost then usable = usable + 1 end end
    if usable <= 1 then return nil end
    return list
end

local function drawSlotBar(u)
    local Game = require("src.game")
    local list = barBalls(Game)
    if not list then return end
    local mx, my = (u and u.mx) or 0, (u and u.my) or 0
    local rects = slotBarRects(#list)
    local tip
    for i, r in ipairs(rects) do
        local item = list[i]
        local sel = Game.session.slot == item.index
        HudTile.draw(r, inside(r, mx, my) and not item.lost, sel and not item.lost)
        BallIcon.draw(item.spec, r.x + r.w / 2, r.y + r.h / 2, r.w / 34)
        if item.lost then -- (lost for this level: greyed, why on it - src/balls/status.lua)
            love.graphics.setColor(0.08, 0.08, 0.1, 0.65)
            HudTile.notched(r.x, r.y, r.w, r.h, 4)
            drawLostIcon(item.lost, r.x + r.w / 2, r.y + r.h / 2)
        end
        if item.index == "chest" then -- (the chest's ball: this level only - a small chest mark)
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.rectangle("fill", r.x + r.w - 14, r.y + 6, 8, 6)
        end
        -- what it is: held down (a finger) or hovered (a mouse) a moment
        local hold = u and u.barHold
        local held = hold and hold.i == i and love.timer.getTime() - hold.t > 0.35
        local hovered = not (u and u.touch) and inside(r, mx, my) and (u.barHover == i) and love.timer.getTime() - (u.barHoverT or 0) > 0.5
        if u and not (u.touch) and inside(r, mx, my) and u.barHover ~= i then u.barHover, u.barHoverT = i, love.timer.getTime() end
        if held or hovered then
            tip = { r = r, text = Loadout.name(item.spec) .. (item.index == "chest" and "  (this level)" or "")
                .. (item.lost and ("  - " .. string.lower(item.lost)) or "") }
        end
    end
    if tip then
        love.graphics.setFont(font(16))
        local f = love.graphics.getFont()
        local w = math.min(vw() - 32, f:getWidth(tip.text) + 24)
        local x = math.max(16, math.min(vw() - 16 - w, tip.r.x + tip.r.w / 2 - w / 2))
        local y = tip.r.y - 46
        love.graphics.setColor(0.08, 0.07, 0.12, 0.95)
        HudTile.box(x, y, w, 36)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(tip.text, x + 12, y + 9, w - 24, "center")
    end
end

-- The status line while playing (top left, under the FPS)
local function drawStatus(self)
    -- (inside the safe area: a phone's corners and island hide the edges)
    -- (under the FPS and the shot counter: 34 screen px down whatever the scale)
    local L, T = insets()
    love.graphics.push()
    love.graphics.translate(L, T + 34 / uiScale() - 34)
    love.graphics.setFont(font(16))
    local f = love.graphics.getFont()
    local text = self.holes == math.huge and string.format("RUN  level %d", self.hole)
        or string.format("RUN  level %d/%d", self.hole, self.holes)
    text = text .. "   S: skip"
    love.graphics.setColor(0, 0, 0, 0.55)
    HudTile.box(0, 34, f:getWidth(text) + 16, 24)
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.print(text, 6, 38)
    love.graphics.pop()
end

-- The money: big, top centre, always there while playing and in the shop /
-- on the way down - the coins picked up (won) fly into it. Returns where
-- its coin is (UI units). value, since: the number shown and how long ago a
-- coin arrived (default: the level's own flyers, src/coins.lua)
local function drawMoney(self, value, since)
    local _, T = insets()
    local coins = tostring(math.floor(math.max(0, value or (self.coins - Coins.inFlight())) + 0.5))
    love.graphics.setFont(font(36))
    local f = love.graphics.getFont()
    since = since or (love.timer.getTime() - Coins.lastArrival)
    local s = since < 0.25 and 1 + 0.5 * (1 - since / 0.25) or 1
    local w = 44 + f:getWidth(coins) + 20
    local h = 50
    local x, y = math.floor(vw() / 2 - w / 2), T + 6
    -- (no box: the coin and the number, with a dark pixel outline to read
    -- over the level)
    local cx, cy = x + 26, y + h / 2
    Coins.drawIcon(cx, cy, 5 * s, 0)
    local tx, ty = x + 48, math.floor(y + h / 2 - f:getHeight() / 2) + 2
    love.graphics.setColor(0.06, 0.04, 0.12, 0.9)
    for _, d in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 }, { -2, -2 }, { 2, 2 }, { -2, 2 }, { 2, -2 } }) do
        love.graphics.print(coins, tx + d[1], ty + d[2])
    end
    if since < 0.25 then love.graphics.setColor(1, 1, 0.8, 1) else love.graphics.setColor(1, 0.85, 0.2, 1) end
    love.graphics.print(coins, tx, ty)
    return cx, cy
end
Run.HUD_MONEY_H = 56 -- (how far down the money reaches below the safe area, UI units)

-- The end of a run: a golf scorecard - every hole, its biome, shots against
-- coins - and the totals
drawScorecard = function(self, u, sw, sh)
    local Themes = require("levelgen.themes")
    local card = self.card or {}
    local y = math.max(20, sh / 2 - 60 - #card * 15)
    love.graphics.setFont(font(28))
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.printf("RUN COMPLETE!", 0, y, sw, "center")
    y = y + 50
    love.graphics.setFont(font(16))
    local w = math.min(620, sw - 40)
    local x0 = (sw - w) / 2
    local cols = { x0, x0 + 60, x0 + w - 150, x0 + w - 70 }
    love.graphics.setColor(0.7, 0.7, 0.75, 1)
    for k, h in ipairs({ "LEVEL", "WHERE", "SHOTS", "COINS" }) do love.graphics.print(h, cols[k], y) end
    y = y + 24
    local shots, coins = 0, 0
    for i, c in ipairs(card) do
        local reveal = clamp01((u.since - i * 0.15) / 0.3) -- (rows come in one by one)
        if reveal > 0 then
            love.graphics.setColor(1, 1, 1, reveal)
            love.graphics.print(tostring(c.hole), cols[1], y)
            love.graphics.print(Themes.TITLE[c.theme or ""] or "", cols[2], y)
            love.graphics.print(tostring(c.shots), cols[3], y)
            love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], reveal)
            love.graphics.print(tostring(c.coins), cols[4], y)
        end
        shots, coins = shots + c.shots, coins + c.coins
        y = y + 22
    end
    if clamp01((u.since - #card * 0.15 - 0.2) / 0.3) > 0 then
        love.graphics.setColor(0.4, 0.4, 0.45, 1)
        love.graphics.rectangle("fill", x0, y + 2, w, 2)
        y = y + 10
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print("TOTAL", cols[1], y)
        love.graphics.print(tostring(shots), cols[3], y)
        love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 1)
        love.graphics.print(tostring(coins), cols[4], y)
        y = y + 30
        -- the next material to unlock between runs (src/unlocks.lua)
        local nextTask = require("src.unlocks").next()
        if nextTask then
            local name = string.upper(require("src.balls.materials").forBody(nextTask.body).name)
            love.graphics.setColor(0.75, 0.9, 1, 1)
            love.graphics.printf(name .. ": " .. nextTask.text, x0, y, w, "center")
            y = y + 30
        end
        y = y + 10
        u.newRunRect = { x = sw / 2 - 110, y = y, w = 220, h = 44 }
        drawButton(u.newRunRect, "NEW RUN", GOLD, inside(u.newRunRect, u.mx, u.my), true, u.newRunRect.x + 46)
    end
end

local function drawHeader(self, u, y0, sw)
    local l = self.last or {}
    local hole = u.outro and u.outro.hole or self.hole
    love.graphics.setFont(font(28))
    local s = 1 + 0.25 * (1 - outBack(clamp01(u.since / 0.4)))
    love.graphics.push()
    love.graphics.translate(sw / 2, y0 + 14)
    love.graphics.scale(s)
    love.graphics.setColor(1, 0.85, 0.2, 1)
    love.graphics.printf(string.format("LEVEL %d CLEARED", hole), -sw / 2, -14, sw, "center")
    love.graphics.pop()
    love.graphics.setFont(font(16))
    love.graphics.setColor(1, 1, 1, 1)
    if l.term then love.graphics.printf(l.term, 20, y0 + 40, sw - 40, "center") end
end

function Run:draw()
    local u = ui(self)
    local sw, sh = vw(), vh()
    local scale = uiScale()
    love.graphics.push()
    love.graphics.origin()
    love.graphics.scale(scale)
    local prev = love.graphics.getFont()

    if require("src.stats_toggle").shown() then drawStatus(self) end
    local tx, ty = vw() / 2, 30
    if self.state == "playing" or self.state == "treasure" or self.state == "trade" then tx, ty = drawMoney(self) end
    love.graphics.push()
    love.graphics.origin()
    Coins.drawFlyers(tx * scale, ty * scale) -- (they fly in screen pixels)
    love.graphics.pop()

    local overlay = self.state ~= "playing" or u.outro
    if self.state == "playing" and not u.outro then drawSlotBar(u); drawHoverName(); drawLabHint(self); drawBuildButton(self, u) end
    if self.state == "build" then
        drawBuild(self, u)
        love.graphics.setFont(prev)
        love.graphics.pop()
        return
    end

    if overlay then
        local y0 = top()
        love.graphics.setColor(0, 0, 0, 0.82)
        love.graphics.rectangle("fill", 0, 0, sw, sh)
        if self.state == "complete" then
            drawScorecard(self, u, sw, sh)
        elseif self.state == "treasure" then
            -- a treasure chest: 1 of 3 upgrades for the ball in play
            local t = self.treasure
            love.graphics.setFont(font(28))
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.printf(t.level and "THIS LEVEL" or "TREASURE!", 0, y0 + 10, sw, "center")
            local TL = treasureLayout()
            if not TL.compact then BallIcon.draw(self.slots[t.slot], sw / 2, y0 + 140, 3) end
            for i, r in ipairs(TL.cards) do
                local o = t.offers[i]
                if o then drawCardAt(i, o, inside(r, u.mx, u.my) and 1 or 0, u.t, r.cx, r.cy, r.s, 0) end
            end
            love.graphics.setFont(font(16))
            drawButton(TL.leave, "LEAVE", { 0.5, 0.5, 0.55 }, inside(TL.leave, u.mx, u.my), true)
        elseif self.state == "trade" then
            -- the trickster trader: your ball for its "?"
            local TR = tradeLayout(#self.slots)
            local c = TR.card
            drawCardAt(1, { kind = "mystery" }, inside(c, u.mx, u.my) and 1 or 0, u.t, c.cx, c.cy, c.s, 0)
            for i, r in ipairs(TR.balls) do
                local hot = inside(r, u.mx, u.my)
                love.graphics.setColor(hot and 0.3 or 0.14, hot and 0.22 or 0.12, hot and 0.4 or 0.2, 0.95)
                HudTile.box(r.x, r.y, r.w, r.h)
                if hot then love.graphics.setColor(0.75, 0.5, 1, 1); HudTile.foot(r.x, r.y, r.w, r.h, 4) end
                BallIcon.draw(self.slots[i], r.x + r.w / 2, r.y + r.h / 2, 2)
            end
            love.graphics.setFont(font(16))
            drawButton(TR.leave, "LEAVE", { 0.5, 0.5, 0.55 }, inside(TR.leave, u.mx, u.my), true)
        elseif self.state == "reward" or self.state == "map" or (u.outro and u.outro.shop) then
            -- (the shop and the map are whole screens: levelgen/shop_ui.lua, map_ui.lua)
        else
            drawHeader(self, u, y0, sw)
            drawCoinBadge(u, u.coinShown)
        end

        local shopEnv = { coinShown = u.coinShown, t = u.t, hotX = u.mx, hotY = u.my, shake = u.shopShake,
                          hole = u.outro and u.outro.hole }
        if u.outro and u.outro.shop then
            -- bought in the shop: the card flies onto the ball's box, it flashes
            local o = u.outro
            ShopUI.draw(self, u, sw, sh, shopEnv)
            if o.hit then
                local a = 1 - clamp01((o.t - o.hitAt) / 0.3)
                love.graphics.setColor(1, 1, 1, 0.6 * a)
                HudTile.box(o.rect.x, o.rect.y, o.rect.w, o.rect.h)
            else
                local p = outCubic(clamp01(o.t / o.hitAt))
                local x, y = center(o.rect)
                drawCardAt(1, o.offer, 1, u.t, o.from.x + (x - o.from.x) * p, o.from.y + (y - o.from.y) * p,
                    o.from.s * (1 - 0.7 * p), p * 0.6)
            end
        elseif self.state == "map" and not u.outro then
            MapUI.draw(self, u, sw, sh, shopEnv)
        elseif u.outro then
            -- a choice landing: the card flies into the ball, then it pops
            local o = u.outro
            local popScale = o.hit and pop(o.t - o.hitAt) or 1
            local popSpec = o.hit and o.spec or o.old
            if o.small then
                drawSlotBoxes(self, u, { popSlot = o.slot, popScale = popScale, popSpec = popSpec })
            else
                love.graphics.setFont(font(16))
                for i, r in ipairs(panelRects(nSlots())) do
                    local show = self.slots[i]
                    if i == o.slot then show = o.hit and o.spec or o.old end
                    love.graphics.setColor(0.11, 0.11, 0.17, 0.97)
                    HudTile.box(r.x, r.y, r.w, r.h)
                    if i == o.slot then
                        local c = TAGS[o.kind][2]
                        love.graphics.setColor(c[1], c[2], c[3], 1)
                        HudTile.foot(r.x, r.y, r.w, r.h, 6)
                    end
                    if show then
                        BallIcon.draw(show, r.x + r.w / 2, r.y + 92, 3.2 * (i == o.slot and popScale or 1))
                        love.graphics.setColor(1, 1, 1, 1)
                        centredText(Loadout.name(show), r.x + 10, r.y + 140, r.w - 20)
                    end
                end
            end
            if o.hit then -- a flash where it landed
                local a = 1 - clamp01((o.t - o.hitAt) / 0.3)
                love.graphics.setColor(1, 1, 1, 0.5 * a)
                HudTile.box(o.rect.x, o.rect.y, o.rect.w, o.rect.h)
            else
                local p = outCubic(clamp01(o.t / o.hitAt))
                local x, y = center(o.rect)
                drawCardAt(1, o.offer, 1, u.t, o.from.x + (x - o.from.x) * p, o.from.y + (y - o.from.y) * p,
                    o.from.s * (1 - 0.85 * p), p * 0.6)
            end
        elseif self.state == "reward" then
            ShopUI.draw(self, u, sw, sh, shopEnv)
        elseif self.state == "reward_old" then -- (the stand before the A1 shop)
            local dragging = u.drag and u.drag.kind == "offer" and u.drag.moved
            drawSlotBoxes(self, u, { offer = dragging and self.offers[u.drag.i] or nil, dragging = dragging })
            love.graphics.setColor(1, 0.85, 0.2, 1)
            love.graphics.setFont(font(14))
            local can = self.coins >= Run.REROLL_COST
            local rr = rerollRect()
            local DIM = { 0.55, 0.5, 0.35 }
            drawButton(rr, nil, DIM, can and inside(rr, u.mx, u.my), can)
            love.graphics.setColor(can and 0.85 or 0.45, can and 0.75 or 0.45, can and 0.45 or 0.45, 1)
            love.graphics.printf("NEW CARDS " .. Run.REROLL_COST, rr.x, midY(rr.y, rr.h), rr.w, "center")
            -- the way on: big, green, breathing, an arrow
            local nr = nextRect()
            local hot = inside(nr, u.mx, u.my)
            local pulse = 0.5 + 0.5 * math.sin(u.t * 3)
            love.graphics.setColor(0.15, 0.55 + 0.1 * pulse, 0.25, 0.95)
            HudTile.box(nr.x, nr.y, nr.w, nr.h)
            if hot then love.graphics.setColor(1, 1, 1, 0.12); HudTile.box(nr.x, nr.y, nr.w, nr.h) end
            love.graphics.setFont(font(24))
            love.graphics.setColor(1, 1, 1, 1)
            local ax = nr.x + nr.w - 46 + pulse * 6 -- (the arrow nudges on)
            love.graphics.printf("NEXT LEVEL", nr.x, midY(nr.y, nr.h), nr.w - 40, "center")
            love.graphics.polygon("fill", ax, nr.y + nr.h / 2 - 14, ax + 20, nr.y + nr.h / 2, ax, nr.y + nr.h / 2 + 14)
            love.graphics.setFont(font(14))
            if #self.offers == 0 then
                love.graphics.setColor(0.7, 0.7, 0.75, 1)
                love.graphics.printf("sold out", 0, y0 + 320, sw, "center")
            end
            local fr = fuseRect()
            local okF, why = self:canFuse()
            drawButton(fr, nil, DIM, okF and inside(fr, u.mx, u.my), okF)
            love.graphics.setColor(okF and 0.85 or 0.45, okF and 0.75 or 0.45, okF and 0.45 or 0.45, 1)
            love.graphics.printf("FUSE " .. Loadout.FUSE_COST, fr.x, midY(fr.y, fr.h), fr.w, "center")
            love.graphics.setFont(font(16))
            if self.biomeChoice then -- which way next: two biomes
                local Themes = require("levelgen.themes")
                local Backdrop = require("src.backdrop")
                love.graphics.setColor(1, 0.85, 0.2, 1)
                love.graphics.printf("WHERE NEXT:", 0, y0 + 546, sw, "center")
                for k, r in ipairs(biomeRects()) do
                    local t = self.biomeChoice.options[k]
                    local chosen = self.biomeChoice.chosen == k
                    local th = Backdrop.THEMES[t]
                    local c = th and th.crystals[1] or { 0.8, 0.8, 0.8 }
                    drawButton(r, nil, c, chosen or inside(r, u.mx, u.my), true)
                    if chosen then
                        love.graphics.setColor(c[1], c[2], c[3], 1)
                        HudTile.foot(r.x, r.y, r.w, r.h, 6)
                    end
                    love.graphics.setColor(1, 1, 1, chosen and 1 or 0.75)
                    love.graphics.printf(Themes.TITLE[t] or t, r.x, midY(r.y, r.h), r.w, "center")
                end
            end
            if u.fused then -- the fused ball pops in its box
                local r = slotBoxes()[1]
                local a = 1 - clamp01(u.fused.t / 0.4)
                love.graphics.setColor(1, 1, 1, 0.5 * a)
                HudTile.box(r.x, r.y, r.w, r.h)
            end
            drawCards(self, u)
        elseif self.state == "place" then
            local targets, opts, skip = slotTargets(self)
            love.graphics.setFont(font(16))
            love.graphics.setColor(1, 0.85, 0.2, 1)
            for i, r in ipairs(panelRects(nSlots())) do drawPlacePanel(self, u, i, r, targets, opts) end
            local lr, br = leaveRect(), backRect()
            drawButton(lr, "LEAVE", { 0.5, 0.5, 0.55 }, inside(lr, u.mx, u.my), true)
            drawButton(br, "BACK", { 0.5, 0.5, 0.55 }, inside(br, u.mx, u.my), true)
            -- the card: flown in from the offers, bobbing, or dragged
            local cx, cy, s = pendingCard()
            local d = u.drag
            local rot = 0
            if d and d.kind == "pending" then
                cx, cy, s = u.mx - d.ox * d.scale, u.my - d.oy * d.scale, d.scale
                rot = math.max(-0.3, math.min(0.3, d.vx * 0.0012))
            else
                cy = cy + math.sin(u.t * 2.5) * 3
                if u.fly then
                    local p = outCubic(clamp01(u.fly.t / 0.35))
                    cx, cy = u.fly.x + (cx - u.fly.x) * p, u.fly.y + (cy - u.fly.y) * p
                    s = u.fly.s + (s - u.fly.s) * p
                end
            end
            local idx = 1
            for i, o in ipairs(self.offers or {}) do if o == self.pending then idx = i end end
            drawCardAt(idx, self.pending, 0, u.t, cx, cy, s, rot)
        elseif self.state == "fuse" then
            love.graphics.setFont(font(16))
            drawSlotBoxes(self, u, {})
            love.graphics.setColor(1, 0.85, 0.2, 1)
            local opts = self:fuseOptions()
            for k, r in ipairs(panelRects(2)) do drawFusePanel(self, u, k, r, opts[k]) end
            local br = backRect()
            br.x = sw / 2 - br.w / 2
            drawButton(br, "BACK", { 0.5, 0.5, 0.55 }, inside(br, u.mx, u.my), true)
        end
    end
    -- the shop and the way down: the money where it is while playing
    u.moneyAt = nil
    if (self.state == "reward" or self.state == "map") and not (u.outro and not u.outro.shop) then
        u.moneyAt = { drawMoney(self, u.coinShown, u.coinPulse) }
    end
    drawEffects(u)
    -- back to the menu (phones have no Esc)
    local mr = menuRect()
    love.graphics.setFont(font(16))
    HudTile.draw(mr, inside(mr, u.mx, u.my))
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf("MENU", mr.x, midY(mr.y, mr.h), mr.w, "center")
    love.graphics.setFont(prev)
    love.graphics.pop()
end

-- Leave the run for the main menu (the menu button, Esc)
function Run:toMenu()
    local Game = require("src.game")
    local Menu = require("src.menu")
    self.inGame = false
    if self.ui then self.ui.outro, self.ui.drag = nil, nil end
    local toasts = require("src.discoveries").toasts -- (the level's name goes with it)
    for i = #toasts, 1, -1 do if toasts[i].kind == "level" then table.remove(toasts, i) end end
    Game.currentMode = Game.MODES.MENU
    Menu.active = true
    if Menu.refreshLevelCount then Menu.refreshLevelCount() end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------

local function grab(u, kind, i, x, y, cx, cy, s, target)
    u.drag = { kind = kind, i = i, x0 = x, y0 = y, ox = (x - cx) / s, oy = (y - cy) / s, scale = s, target = target,
               moved = false, vx = 0 }
end

-- Pointer down while a screen is shown (or on the ball bar). Returns true if
-- it was handled.
function Run:pressed(x, y)
    local u = ui(self)
    x, y = x / uiScale(), y / uiScale()
    u.mx, u.my = x, y
    if inside(menuRect(), x, y) then self:toMenu(); return true end
    if u.outro then finishOutro(self); return true end -- (a click skips the landing)
    if self.state == "build" then return buildPressed(self, x, y) end
    if self.state == "treasure" then
        local TL = treasureLayout()
        for i, r in ipairs(TL.cards) do
            if inside(r, x, y) then self:takeTreasure(i); return true end
        end
        if inside(TL.leave, x, y) then self:leaveTreasure() end
        return true
    end
    if self.state == "trade" then
        local TR = tradeLayout(#self.slots)
        for i, r in ipairs(TR.balls) do
            if inside(r, x, y) then self:takeTrade(i); return true end
        end
        -- (one ball: the card itself takes it)
        if #self.slots == 1 and inside(TR.card, x, y) then self:takeTrade(1); return true end
        if inside(TR.leave, x, y) then self:leaveTrade() end
        return true
    end
    if self.state == "reward" then
        return ShopUI.pressed(self, u, x, y, vw(), vh(), {
            commit = function(k, from) self:commitPlace(k, from) end,
            float = function(text, fx, fy) float(u, text, fx, fy, { 1, 0.45, 0.4 }) end,
        })
    end
    if self.state == "map" then return MapUI.pressed(self, u, x, y, vw(), vh()) end
    if self.state == "reward_old" then
        for i, r in ipairs(cardRects()) do
            local p = u.deal - 0.12 * (i - 1)
            if self.offers[i] and inside(r, x, y) and p > 0.2 then
                local price = self:priceOf(self.offers[i])
                if self.coins < price then -- can't pay: the price shakes
                    u.cards[i].bx = 14
                    float(u, "-" .. (price - self.coins), r.x + r.w / 2, r.y - 10, { 1, 0.45, 0.4 })
                    return true
                end
                local cx, cy = center(r)
                grab(u, "offer", i, x, y, cx, cy, 1, 0.6)
                return true
            end
        end
        if self.biomeChoice then
            for k, r in ipairs(biomeRects()) do
                if inside(r, x, y) then self:chooseBiome(k); return true end
            end
        end
        if inside(rerollRect(), x, y) then self:reroll() end
        if inside(nextRect(), x, y) and self:continue() then self:startHole() end
        if inside(fuseRect(), x, y) then self:startFuse() end
        return true
    elseif self.state == "place" then
        local cx, cy, s = pendingCard()
        local r = cardRects()[1]
        if inside({ x = cx - r.w * s / 2, y = cy - r.h * s / 2, w = r.w * s, h = r.h * s }, x, y) then
            grab(u, "pending", nil, x, y, cx, cy, s, 0.55)
            return true
        end
        local targets, _, skip = slotTargets(self)
        for i, pr in ipairs(panelRects(nSlots())) do
            if inside(pr, x, y) then
                local k = (targets[i].alt and inside(altRect(pr), x, y)) and targets[i].alt or targets[i].main
                if k then self:commitPlace(k) end
                return true
            end
        end
        if inside(leaveRect(), x, y) and skip then self:commitPlace(skip) end
        if inside(backRect(), x, y) then self:back() end
        return true
    elseif self.state == "complete" then
        if u.newRunRect and inside(u.newRunRect, x, y) then Run.start(os.time(), { mode = self.mode }) end
        return true
    elseif self.state == "fuse" then
        for k, pr in ipairs(panelRects(2)) do
            if inside(pr, x, y) then pickFuse(self, k); return true end
        end
        local br = backRect()
        br.x = vw() / 2 - br.w / 2
        if inside(br, x, y) then self:back() end
        return true
    elseif self.state == "playing" then
        if self.mode == "lab" and inside(buildRect(), x, y) then self:openBuild(); return true end
        -- the ball bar
        local Game = require("src.game")
        local list = barBalls(Game)
        if list then
            for i, r in ipairs(slotBarRects(#list)) do
                if inside(r, x, y) then
                    Loadout.selectSlot(Game, list[i].index)
                    u.barHold = { i = i, t = love.timer.getTime() } -- (held: what it is)
                    return true
                end
            end
        end
        return false
    end
    return true
end

function Run:moved(x, y, touch)
    local u = ui(self)
    u.mx, u.my = x / uiScale(), y / uiScale()
    if touch then u.touch = true end
end

-- Pointer up: a card dropped (on a ball?) or clicked
function Run:released(x, y)
    local u = ui(self)
    if u.barHold then u.barHold = nil; return true end -- (the ball bar's tile let go)
    x, y = x / uiScale(), y / uiScale()
    u.mx, u.my = x, y
    if self.state == "reward" and ShopUI.released(self, u, x, y, vw(), vh()) then return true end -- (an upgrade dragged between balls)
    local d = u.drag
    if not d then return false end
    u.drag = nil
    local from = { x = x - d.ox * d.scale, y = y - d.oy * d.scale, s = d.scale }
    if d.kind == "offer" then
        local offer = self.offers and self.offers[d.i]
        if not offer then return true end
        if not d.moved then chooseOffer(self, d.i); return true end
        local targets = slotTargets(self, offer)
        for i, r in ipairs(slotBoxes()) do
            if inside(r, x, y) and targets[i].main and self:choose(d.i) then
                from.small = true
                self:commitPlace(targets[i].main, from)
                return true
            end
        end
        -- dropped elsewhere: back into its place
        local cx, cy = center(cardRects()[d.i])
        u.cards[d.i].bx, u.cards[d.i].by = from.x - cx, from.y - cy
    elseif d.kind == "pending" and d.moved then
        local targets = slotTargets(self)
        for i, r in ipairs(panelRects(nSlots())) do
            if inside(r, x, y) and targets[i].main then
                self:commitPlace(targets[i].main, from)
                return true
            end
        end
        u.fly = { t = 0, x = from.x, y = from.y, s = from.s } -- back up
    end
    return true
end

function Run:key(key)
    local u = ui(self)
    if u.outro then
        finishOutro(self)
        return true
    end
    if self.state == "playing" and key == "s" then
        self:skip()
        return true
    end
    if self.state == "playing" and self.mode == "lab" and labKey(self, key) then return true end
    if self.state == "playing" then
        local i = tonumber(key)
        local Game = require("src.game")
        local list = Loadout.gameBalls(Game)
        if i and list and list[i] then
            Loadout.selectSlot(Game, list[i].index)
            return true
        end
        return false
    end
    if self.state == "trade" then
        local i = tonumber(key)
        if i then self:takeTrade(i) end
        if key == "backspace" then self:leaveTrade() end
        return true
    end
    if self.state == "treasure" then
        local i = tonumber(key)
        if i then self:takeTreasure(i) end
        if key == "backspace" then self:leaveTreasure() end
        return true
    end
    if self.state == "reward" then
        local i = tonumber(key)
        if i then chooseOffer(self, i) end
        if key == "r" then self:reroll() end
        if key == "f" then self:startFuse() end
        if key == "return" or key == "kpenter" or key == "space" then
            ShopUI.next(self, u, { commit = function(k, from) self:commitPlace(k, from) end }, vw(), vh())
        end
        if key == "b" and self.biomeChoice then self:chooseBiome(3 - self.biomeChoice.chosen) end
        return true
    elseif self.state == "map" then
        local i = tonumber(key)
        if i then self:chooseBiome(i) end
        if key == "left" or key == "right" then self:chooseBiome(3 - self.biomeChoice.chosen) end
        if key == "return" or key == "kpenter" or key == "space" then MapUI.descend(self) end
        if key == "backspace" then self.state = "reward" end
        return true
    elseif self.state == "place" or self.state == "fuse" then
        local i = tonumber(key)
        if i then self:pickListed(i) end
        if key == "backspace" then self:back() end
        return true
    elseif self.state == "complete" then
        if key == "n" then Run.start(os.time(), { mode = self.mode }) end
        return true
    end
    return false
end

-- (exposed for the screenshot harness / tests)
Run.uiLayout = { cardRects = cardRects, slotBoxes = slotBoxes, panelRects = panelRects, pendingCard = pendingCard }

end
