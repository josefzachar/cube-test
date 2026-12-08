-- levelgen/shop_ui.lua - The shop between levels (design "A1": a card
-- table where the cards say it all). Left: the level's coins and your balls,
-- each with its upgrade slots; right: the cards - what kind (new ball /
-- upgrade / slot), what it does, when it acts, which ball it fits, its price
-- (dimmed with "need N" when you can't pay). Tap a card, then a ball; tap a
-- picked card again for every way it can go (levelgen/run_ui.lua's place
-- screen). Reroll, fuse, next level. The economy is levelgen/run.lua's.
--
--   ShopUI.layout()                         rects in design units (874 x 402)
--   ShopUI.draw(run, u, w, h, env)          env: coinShown, t, hotX, hotY
--   ShopUI.pressed(run, u, x, y, w, h, env) env: commit(k, from), float(text, x, y)

local Kit = require("levelgen.screen_kit")
local Loadout = require("src.loadout")
local Props = require("src.balls.props")
local Materials = require("src.balls.materials")

local ShopUI = {}

local function rerollCost() return require("levelgen.run").REROLL_COST end

local C = {
    bg = Kit.hex("#160c28"), panel = Kit.hex("#221636"), panelSel = Kit.hex("#2a1d44"), line = Kit.hex("#3a2c52"),
    text = Kit.hex("#ece6f6"), muted = Kit.hex("#a99cbf"), gold = Kit.hex("#ffd23f"), dark = Kit.hex("#160c28"),
    green = Kit.hex("#7be08a"), orange = Kit.hex("#ffb454"), purple = Kit.hex("#c9b8ff"), sky = Kit.hex("#7fd8ff"),
    poorBg = Kit.hex("#3a1d2a"), poorText = Kit.hex("#ff9a9a"),
}
ShopUI.COLORS = C

local KIND = {
    body = { "NEW BALL", C.green }, prop = { "UPGRADE", C.orange }, slot = { "SLOT", C.purple },
}
local TRIGGER_COLOR = { flight = C.orange, hit = Kit.hex("#ff8a6a"), rest = C.sky, always = C.purple }

function ShopUI.layout()
    local L = { cards = {}, balls = {} }
    L.coins = { x = 18, y = 52, w = 210, h = 40 }
    for i = 1, Loadout.SLOTS do L.balls[i] = { x = 18, y = 122 + (i - 1) * 70, w = 210, h = 62 } end
    L.fuse = { x = 18, y = 346, w = 210, h = 44 }
    local x0, w = 244, 874 - 18 - 244
    local cw = math.floor((w - 20) / 3)
    for i = 1, 3 do L.cards[i] = { x = x0 + (i - 1) * (cw + 10), y = 40, w = cw, h = 294 } end
    L.reroll = { x = x0, y = 346, w = 140, h = 44 }
    L.next = { x = 874 - 18 - 176, y = 346, w = 176, h = 44 }
    L.nextText = { x = x0 + 150, y = 346, w = L.next.x - x0 - 160, h = 44 }
    return L
end

-- Which balls (slot numbers) offer o fits, and how it reads
local function fits(run, o)
    local names, free = {}, 0
    if o.kind == "prop" then
        for i = 1, Loadout.SLOTS do
            local s = run.slots[i]
            if s and Loadout.canAddProp(s, o.id) then
                names[#names + 1] = Loadout.bodyName(s.body)
                free = free + (Loadout.cap(s) - #s.props)
            end
        end
        if #names == 0 then
            for i = 1, Loadout.SLOTS do
                local s = run.slots[i]
                if s and not Loadout.hasProp(s, o.id) and #s.props > 0 then return "swap it onto a full ball" end
            end
            return "no ball can take it"
        end
        return "fits " .. table.concat(names, ", ") .. " · " .. free .. " free slot" .. (free == 1 and "" or "s")
    elseif o.kind == "body" then
        for i = 1, Loadout.SLOTS do if not run.slots[i] then return "a new ball in an empty place" end end
        return "takes the place of a ball"
    else
        local all, n = true, 0
        for i = 1, Loadout.SLOTS do
            local s = run.slots[i]
            if s and Loadout.cap(s) < Loadout.MAX_PROPS then names[#names + 1] = Loadout.bodyName(s.body); n = n + 1
            elseif s then all = false end
        end
        if all and n > 1 then return "fits any ball" end
        return "fits " .. (n > 0 and table.concat(names, ", ") or "no ball")
    end
end
ShopUI.fits = fits

-- The balls the picked card can go on (slot -> true)
local function targetsOf(run, o)
    local t = {}
    if not o then return t end
    for _, opt in ipairs(run:placeOptions(o)) do if opt.slot then t[opt.slot] = true end end
    return t
end

local function offerSpec(o)
    if o.kind == "body" then return { body = o.id, props = {}, cap = o.cap } end
    if o.kind == "slot" then return { body = "standard", props = {} } end
    return { body = "standard", props = { o.id } }
end

local function card(run, k, r, o, i, sel, hot, env)
    local price = run:priceOf(o)
    local poor = run.coins < price
    local a = poor and 0.5 or 1
    local shake = env.shake and env.shake.i == i and math.sin(env.shake.t * 50) * 6 * (1 - env.shake.t / 0.4) or 0
    local x, y, w, h = r.x + shake, r.y, r.w, r.h
    k:rect(x, y, w, h, sel and C.panelSel or C.panel, 10, nil, a)
    if sel then
        k:rect(x - 3, y - 3, w + 6, h + 6, { 1, 0.82, 0.25, 0.14 }, 12, 4)
        k:rect(x, y, w, h, C.gold, 10, 2)
    else
        k:rect(x, y, w, h, hot and C.muted or C.line, 10, 1, a)
    end
    local kind = KIND[o.kind] or KIND.prop
    k:rect(x, y, w, 20, kind[2], 0, nil, a)
    k:text(kind[1], x + 8, y + 4, 10, C.dark, nil, nil, a)
    -- the icon and the name
    local BallIcon = require("src.balls.icon")
    if o.kind == "slot" then
        k:dashed(x + 10, y + 30, 30, 30, C.purple, a)
    else
        BallIcon.draw(offerSpec(o), k:x(x + 25), k:y(y + 45), 1.5 * k.s)
    end
    local name = o.kind == "body" and Loadout.bodyName(o.id) or o.kind == "slot" and "+1 SLOT" or string.upper(Props.byId[o.id].name)
    local nameSize = k:width(name, 15) > w - 60 and 12 or 15
    k:text(k:fit(name, nameSize, w - 58), x + 48, y + 38, nameSize, C.text, nil, nil, a)
    -- what it does
    local does
    if o.kind == "body" then
        does = Materials.traitLine(o.id) .. ". " .. (o.cap or Loadout.START_CAP) .. " upgrade slots."
    elseif o.kind == "slot" then
        does = "One ball holds one more upgrade (up to " .. Loadout.MAX_PROPS .. ")."
    else
        does = Props.byId[o.id].text
        does = does:sub(1, 1):upper() .. does:sub(2) .. "."
    end
    k:text(does, x + 10, y + 72, 11, C.text, "left", w - 20, a)
    local cy = y + 72 + math.min(5, k:lines(does, 11, w - 20)) * 14 + 8
    -- the chip: when it acts / the biome it's good in / how rare
    local chip, chipCol
    if o.kind == "prop" then
        local trig = Props.byId[o.id].trigger or "always"
        chip = Props.TRIGGERS[trig] and string.lower(Props.TRIGGERS[trig].label) or trig
        chipCol = TRIGGER_COLOR[trig] or C.purple
    elseif o.kind == "body" and o.goodFor then
        local Themes = require("levelgen.themes")
        chip = "good in " .. string.lower(Themes.TITLE[o.goodFor] or o.goodFor)
        chipCol = C.green
    elseif o.kind == "slot" then
        chip, chipCol = "rare", C.purple
    end
    if chip then
        local cw = math.min(w - 20, k:width(chip, 10) + 12)
        k:rect(x + 10, cy, cw, 18, chipCol, 3, 1, a)
        k:text(k:fit(chip, 10, w - 32), x + 16, cy + 4, 10, chipCol, nil, nil, a)
    end
    -- which ball it fits
    k:text(fits(run, o), x + 10, y + h - 30 - 34, 10, C.muted, "left", w - 20, a)
    -- the price: a coin and the number, centred together
    local Coins = require("src.coins")
    local label, size, col = tostring(price), 16, C.dark
    if poor then
        k:rect(x, y + h - 30, w, 30, C.poorBg, 0)
        label, size, col = price .. "  need " .. (price - run.coins), 13, C.poorText
    else
        k:rect(x, y + h - 30, w, 30, C.gold, 0)
    end
    local tw = k:width(label, size)
    local gx = x + (w - (10 + 6 + tw)) / 2
    Coins.drawIcon(math.floor(k:x(gx + 5)), math.floor(k:y(y + h - 15)), math.max(1, math.floor(2 * k.s)), 0)
    k:text(label, gx + 16, y + h - 30 + (30 - size) / 2 - 1, size, col)
end

local function ballBox(run, k, r, i, target, hot)
    local spec = run.slots[i]
    if not spec then
        k:dashed(r.x, r.y, r.w, r.h, target and C.gold or C.line)
        k:text("empty: a new ball goes here", r.x + 10, r.y + 24, 10, target and C.gold or C.muted, nil, nil)
        return
    end
    k:rect(r.x, r.y, r.w, r.h, C.panel, 8)
    k:rect(r.x, r.y, r.w, r.h, target and C.gold or (hot and C.muted or C.line), 8, target and 2 or 1)
    require("src.balls.icon").draw(spec, k:x(r.x + 20), k:y(r.y + 18), 1.1 * k.s)
    k:text(Loadout.bodyName(spec.body), r.x + 40, r.y + 11, 13, C.text)
    if target then k:text("tap: put it here", r.x + r.w - 92, r.y + 13, 9, C.gold) end
    local x = r.x + 10
    local cap = Loadout.cap(spec)
    local chipW = math.floor((r.w - 20 - (cap - 1) * 4) / cap)
    for s = 1, cap do
        local p = spec.props[s]
        if p then
            k:rect(x, r.y + 36, chipW, 18, C.line, 3)
            k:text(k:fit(string.lower(Props.byId[p].name), 9, chipW - 6), x + 4, r.y + 40, 9, C.text)
        else
            k:dashed(x, r.y + 36, chipW, 18, C.gold)
            k:text(k:fit("+ free", 9, chipW - 6), x + 4, r.y + 40, 9, C.gold)
        end
        x = x + chipW + 4
    end
end

local function button(k, r, label, size, fill, textCol, enabled, hot)
    local a = enabled and 1 or 0.45
    if fill then
        k:rect(r.x, r.y, r.w, r.h, fill, 6, nil, a)
        if hot and enabled then k:rect(r.x, r.y, r.w, r.h, C.text, 6, 2) end
    else
        k:rect(r.x, r.y, r.w, r.h, hot and enabled and C.panelSel or C.bg, 6)
        k:rect(r.x, r.y, r.w, r.h, C.line, 6, 1)
    end
    k:text(label, r.x, r.y + r.h / 2 - size * 0.55, size, textCol, "center", r.w, a)
end

function ShopUI.draw(run, u, w, h, env)
    env = env or {}
    local k = Kit.new(w, h)
    local L = ShopUI.layout()
    local mx, my = k:toDesign(env.hotX, env.hotY)
    -- the screen
    love.graphics.setColor(C.bg)
    love.graphics.rectangle("fill", 0, 0, w, h)
    -- left: you
    local last = run.last or {}
    k:text("LEVEL " .. ((env.hole or run.hole)) .. " CLEARED", 18, 14, 18, C.gold)
    local sub = "+" .. (last.coins or 0) .. " portal"
    if (last.found or 0) > 0 then sub = sub .. " · +" .. last.found .. " found" end
    k:text(sub, 18, 36, 11, C.muted)
    local cr = L.coins
    k:rect(cr.x, cr.y, cr.w, cr.h, C.panel, 8)
    k:rect(cr.x, cr.y, cr.w, cr.h, C.line, 8, 1)
    require("src.coins").drawIcon(math.floor(k:x(cr.x + 20)), math.floor(k:y(cr.y + cr.h / 2)), math.max(1, math.floor(3 * k.s)), 0)
    local shown = math.floor((env.coinShown or run.coins) + 0.5)
    k:text(tostring(shown), cr.x + 36, cr.y + 9, 24, C.gold)
    k:text("coins", cr.x + 44 + k:width(tostring(shown), 24), cr.y + 16, 11, C.muted)
    k:text("YOUR BALLS", 18, 104, 11, C.muted)
    local selOffer = u.shopSel and run.offers and run.offers[u.shopSel]
    local targets = targetsOf(run, selOffer)
    for i, r in ipairs(L.balls) do ballBox(run, k, r, i, targets[i], Kit.inside(r, mx, my)) end
    local okF = run:canFuse()
    button(k, L.fuse, "FUSE TWO BALLS  " .. Loadout.FUSE_COST, 11, nil, C.text, okF, Kit.inside(L.fuse, mx, my))
    -- right: the table
    k:text("SHOP", 244, 16, 13, C.text)
    local hint = selOffer and "now tap a ball - or the card again for every way" or "tap a card, then a ball"
    k:text(hint, 244, 18, 10, C.muted, "right", 770 - 244) -- (clear of MENU, top right)
    for i, r in ipairs(L.cards) do
        local o = run.offers and run.offers[i]
        if o then
            card(run, k, r, o, i, u.shopSel == i, Kit.inside(r, mx, my), env)
        elseif i == 1 then
            k:text("sold out", r.x, r.y + r.h / 2, 14, C.muted, "center", 3 * r.w + 20)
        end
    end
    -- the bottom row
    button(k, L.reroll, "REROLL  " .. rerollCost(), 12, nil, C.text, run.coins >= rerollCost(), Kit.inside(L.reroll, mx, my))
    local Themes = require("levelgen.themes")
    local nextText
    if run.biomeChoice then
        nextText = "Next: choose the way down"
    else
        local t = run:nextTheme()
        nextText = t and ("Next: " .. (Themes.TITLE[t] or t)) or "Next: the last level"
    end
    k:text(k:fit(nextText, 11, L.nextText.w), L.nextText.x, L.nextText.y + 16, 11, C.muted)
    local pulse = 0.5 + 0.5 * math.sin((env.t or 0) * 3)
    button(k, L.next, run.biomeChoice and "THE WAY DOWN >" or "NEXT LEVEL >", 14, C.green, C.dark, true, Kit.inside(L.next, mx, my) or pulse > 0.85)
end

-- A tap. Returns true if it was the shop's.
function ShopUI.pressed(run, u, x, y, w, h, env)
    local k = Kit.new(w, h)
    local L = ShopUI.layout()
    local dx, dy = k:toDesign(x, y)
    for i, r in ipairs(L.cards) do
        local o = run.offers and run.offers[i]
        if o and Kit.inside(r, dx, dy) then
            if run.coins < run:priceOf(o) then
                u.shopShake = { i = i, t = 0 }
                if env.float then env.float("NEEDS " .. run:priceOf(o) .. " COINS", k:x(r.x + r.w / 2), k:y(r.y - 6)) end
            elseif u.shopSel == i then
                u.shopSel = nil
                run:choose(i) -- (every way it can go: the place screen)
            else
                u.shopSel = i
            end
            return true
        end
    end
    for i, r in ipairs(L.balls) do
        if Kit.inside(r, dx, dy) then
            local o = u.shopSel and run.offers and run.offers[u.shopSel]
            if not o then return true end
            local sel = u.shopSel
            if not run:choose(sel) then return true end
            local pick, swap
            for kk, opt in ipairs(run:placeOptions()) do
                if opt.slot == i then
                    if opt.kind ~= "swap" then pick = pick or kk else swap = true end
                end
            end
            if pick then
                u.shopSel = nil
                local cr = L.cards[sel]
                env.commit(pick, { x = k:x(cr.x + cr.w / 2), y = k:y(cr.y + cr.h / 2), s = 0.6 * k.s,
                                   rect = { x = k:x(r.x), y = k:y(r.y), w = r.w * k.s, h = r.h * k.s }, shop = true })
            elseif swap then
                u.shopSel = nil -- (a full ball: which upgrade goes - the place screen)
            else
                run:back()
                if env.float then env.float("IT DOESN'T FIT THERE", k:x(r.x + r.w / 2), k:y(r.y - 4)) end
            end
            return true
        end
    end
    if Kit.inside(L.reroll, dx, dy) then
        if run:reroll() then u.shopSel = nil end
        return true
    end
    if Kit.inside(L.fuse, dx, dy) then
        u.shopSel = nil
        run:startFuse()
        return true
    end
    if Kit.inside(L.next, dx, dy) then
        ShopUI.next(run, u)
        return true
    end
    u.shopSel = nil
    return true
end

-- On: the map when the way down forks here, else the next level
function ShopUI.next(run, u)
    u.shopSel = nil
    if run.biomeChoice then
        run.state = "map"
    elseif run:continue() then
        run:startHole()
    end
end

return ShopUI
