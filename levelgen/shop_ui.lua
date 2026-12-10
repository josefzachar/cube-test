-- levelgen/shop_ui.lua - The shop between levels (design "A1": a card
-- table where the cards say it all). Left: the level's coins and your balls,
-- each with its upgrade slots; right: the cards - what kind (new ball /
-- upgrade / slot), what it does, when it acts, which ball it fits, its price
-- (red when you can't pay). Few words: no instructions - a picked card's
-- balls pulse, numbers go with a coin. Tap a card, then a ball; tap a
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

local function rerollCost(run) return run.rerollCost and run:rerollCost() or require("levelgen.run").REROLL_COST end

local C = {
    bg = Kit.hex("#160c28"), panel = Kit.hex("#221636"), panelSel = Kit.hex("#2a1d44"), line = Kit.hex("#3a2c52"),
    text = Kit.hex("#ece6f6"), muted = Kit.hex("#a99cbf"), gold = Kit.hex("#ffd23f"), dark = Kit.hex("#160c28"),
    green = Kit.hex("#7be08a"), orange = Kit.hex("#ffb454"), purple = Kit.hex("#c9b8ff"), sky = Kit.hex("#7fd8ff"),
    poorBg = Kit.hex("#3a1d2a"), poorText = Kit.hex("#ff9a9a"),
}
ShopUI.COLORS = C

local KIND = {
    body = { "NEW BALL", C.green }, prop = { "UPGRADE", C.orange }, slot = { "SLOT", C.purple },
    ballslot = { "RARE", C.gold },
}
local TRIGGER_COLOR = { flight = C.orange, hit = Kit.hex("#ff8a6a"), rest = C.sky, always = C.purple, tap = Kit.hex("#c0a0ff") }

function ShopUI.layout(run)
    local L = { cards = {}, balls = {} }
    local n = run and run:ballSlots() or Loadout.SLOTS
    local step = math.floor(216 / math.max(2, n))
    L.panel = { x = 18, y = 30, w = 210, h = 320 }
    for i = 1, n do L.balls[i] = { x = 18, y = 70 + (i - 1) * step, w = 210, h = step - 6 } end
    L.fuse = { x = 30, y = 296, w = 186, h = 44 }
    local x0, w = 246, 874 - 18 - 246
    local cw = math.floor((w - 16) / 3)
    for i = 1, 3 do L.cards[i] = { x = x0 + (i - 1) * (cw + 8), y = 62, w = cw, h = 196 } end
    L.reroll = { x = x0, y = 300, w = 120, h = 44 }
    L.next = { x = 874 - 18 - 196, y = 296, w = 196, h = 52 }
    L.nextText = { x = x0 + 130, y = 300, w = L.next.x - x0 - 140, h = 44 }
    return L
end

-- (shown on the card only when it is a warning)
local function warning(run, o)
    if o.kind == "ballslot" then return nil end
    if o.kind == "prop" then
        for i = 1, run:ballSlots() do
            local sp = run.slots[i]
            if sp and Loadout.canAddProp(sp, o.id) then return nil end
        end
        for i = 1, run:ballSlots() do
            local sp = run.slots[i]
            if sp and not Loadout.hasProp(sp, o.id) and #sp.props > 0 then return "swap" end
        end
        return "no room"
    elseif o.kind == "body" then
        for i = 1, run:ballSlots() do if not run.slots[i] then return nil end end
        return "replaces a ball"
    else
        for i = 1, run:ballSlots() do
            local sp = run.slots[i]
            if sp and Loadout.cap(sp) < Loadout.MAX_PROPS then return nil end
        end
        return "no room"
    end
end
ShopUI.warning = warning

local function fits(run, o)
    local names, free = {}, 0
    if o.kind == "ballslot" then return "a third ball" end
    if o.kind == "prop" then
        for i = 1, run:ballSlots() do
            local s = run.slots[i]
            if s and Loadout.canAddProp(s, o.id) then
                names[#names + 1] = Loadout.bodyName(s.body)
                free = free + (Loadout.cap(s) - #s.props)
            end
        end
        if #names == 0 then
            for i = 1, run:ballSlots() do
                local s = run.slots[i]
                if s and not Loadout.hasProp(s, o.id) and #s.props > 0 then return "swap it onto a full ball" end
            end
            return "no ball can take it"
        end
        return "fits " .. table.concat(names, ", ") .. " · " .. free .. " free slot" .. (free == 1 and "" or "s")
    elseif o.kind == "body" then
        for i = 1, run:ballSlots() do if not run.slots[i] then return "a new ball in an empty place" end end
        return "takes the place of a ball"
    else
        local all, n = true, 0
        for i = 1, run:ballSlots() do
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
    if o.kind == "slot" or o.kind == "ballslot" then return { body = "standard", props = {} } end
    return { body = "standard", props = { o.id } }
end

local CARD_BG = { body = Kit.hex("#1f2e26"), prop = Kit.hex("#2e2418"), slot = Kit.hex("#262040"), ballslot = Kit.hex("#3a2c10") }

-- One layout for every card (design units): the kind top right, the ball
-- big in the middle, the name under it, one line of chips (when it acts /
-- the biome it's good in, x2, a warning), the text, the price at the foot.
-- One font size per role.
local CARD = { tag = 11, name = 15, chip = 10, text = 10, price = 16, iconY = 46, nameY = 80, chipY = 101, textY = 118 }
ShopUI.CARD = CARD

-- What kind it is, and its colour: BALL (NEW BALL: one never had in a run),
-- UPGRADE (a rare / legendary one in its tier's colour), SLOT, RARE
local function kindTag(o)
    if o.kind == "body" then
        if not require("src.unlocks").seen(o.id) then return "NEW BALL", C.green end
        return "BALL", C.green
    elseif o.kind == "prop" then
        local tier = Props.tier(o.id)
        if tier and tier.label ~= "COMMON" then return "UPGRADE", tier.color end
        return "UPGRADE", C.orange
    end
    local kd = KIND[o.kind] or KIND.prop
    return kd[1], kd[2]
end
ShopUI.kindTag = kindTag

local function card(run, k, r, o, i, sel, hot, env)
    local price = run:priceOf(o)
    local poor = run.coins < price
    local a = 1 -- (can't pay: only the price says so - red)
    local shake = env.shake and env.shake.i == i and math.sin(env.shake.t * 50) * 6 * (1 - env.shake.t / 0.4) or 0
    local x, y, w, h = r.x + shake, r.y, r.w, r.h
    local cx = x + w / 2
    -- a block of colour; picked: lifted, lit gold
    if sel then y = y - 4 end
    local bg = CARD_BG[o.kind] or C.panel
    if o.kind == "prop" and (Props.byId[o.id].tier == "legendary") then bg = Kit.hex("#3a2c10") end -- (legendary: gold)
    if o.kind == "prop" and (Props.byId[o.id].tier == "rare") then bg = Kit.hex("#1c2a3e") end
    k:box(x, y, w, h, hot and not poor and C.panelSel or bg, a)
    if sel then k:box(x, y, w, h, C.gold, 0.12) end
    -- the kind, top right
    local tag, tagCol = kindTag(o)
    k:text(tag, x + 8, y + 8, CARD.tag, tagCol, "right", w - 16, a)
    -- the ball (an upgrade: on a plain ball), big in the middle
    if o.kind == "slot" then
        k:dashed(cx - 20, y + CARD.iconY - 20, 40, 40, C.purple, a)
    else
        require("src.balls.icon").draw(offerSpec(o), k:x(cx), k:y(y + CARD.iconY), 2.2 * k.s)
    end
    -- the name, centred
    local name = o.kind == "body" and Loadout.bodyName(o.id) or o.kind == "slot" and "+1 SLOT"
        or o.kind == "ballslot" and "3RD BALL" or string.upper(Props.byId[o.id].name)
    k:text(k:fit(name, CARD.name, w - 16), x + 8, y + CARD.nameY, CARD.name, C.text, "center", w - 16, a)
    -- one line of chips: when it acts / the biome it's good in, x2, a warning
    local chips = {}
    if o.kind == "prop" then
        local trig = Props.byId[o.id].trigger or "always"
        chips[#chips + 1] = { Props.TRIGGERS[trig] and string.lower(Props.TRIGGERS[trig].label) or trig, TRIGGER_COLOR[trig] or C.purple }
        local most = 0 -- (a ball has it already: this makes it stronger)
        for j = 1, run:ballSlots() do if run.slots[j] then most = math.max(most, Loadout.count(run.slots[j], o.id)) end end
        if most > 0 and Props.byId[o.id].stacks and most < Props.MAX_STACK then chips[#chips + 1] = { "x" .. (most + 1), C.gold } end
    elseif o.kind == "body" then
        if o.goodFor then
            local Themes = require("levelgen.themes")
            chips[#chips + 1] = { string.lower((Themes.TITLE[o.goodFor] or o.goodFor):gsub("^THE ", "")), C.green }
        end
        local Wand = require("src.balls.wand") -- (the wands variant: its slots)
        if Wand.on() then chips[#chips + 1] = { Loadout.cap(offerSpec(o)) .. " slots", C.purple } end
    end
    local warn = warning(run, o)
    if warn then chips[#chips + 1] = { warn, C.poorText } end
    if #chips > 0 then
        local gap, total = 10, 0
        for _, c in ipairs(chips) do c.w = k:width(c[1], CARD.chip) + 8; total = total + c.w end
        total = total + gap * (#chips - 1)
        local cxs = cx - total / 2
        for _, c in ipairs(chips) do
            k:box(cxs, y + CARD.chipY - 2, c.w, CARD.chip + 6, C.dark, 0.55 * a)
            k:text(c[1], cxs + 4, y + CARD.chipY, CARD.chip, c[2], nil, nil, a)
            cxs = cxs + c.w + gap
        end
    end
    -- what it does, centred, small
    local does
    if o.kind == "body" then
        does = Materials.traitLine(o.id)
    elseif o.kind == "prop" then
        does = Props.byId[o.id].text
        does = does:sub(1, 1):upper() .. does:sub(2) .. "."
    end
    if does then k:text(does, x + 10, y + CARD.textY, CARD.text, C.text, "center", w - 20, a) end
    local wl = o.kind == "body" and require("src.balls.wand").line(o.id) or ""
    if wl ~= "" then k:text(k:fit(wl, CARD.text, w - 16), x + 8, y + h - 46, CARD.text, C.purple, "center", w - 16, a) end
    -- the price: a coin and the number, centred together
    local Coins = require("src.coins")
    local label, col = tostring(price), C.dark
    if poor then
        k:box(x, y + h - 30, w, 30, C.poorBg)
        col = C.poorText
    else
        k:box(x, y + h - 30, w, 30, C.gold)
    end
    local tw = k:width(label, CARD.price)
    local gx = x + (w - (10 + 6 + tw)) / 2
    Coins.drawIcon(math.floor(k:x(gx + 5)), math.floor(k:y(y + h - 15)), math.max(1, math.floor(2 * k.s)), 0)
    k:text(label, gx + 16, y + h - 30 + (30 - CARD.price) / 2 - 1, CARD.price, col)
end

-- Where a ball box's parts go: the ball (cx, cy, scale), its name, its
-- upgrade slots as tiles
local function ballGeom(r, cap)
    local big = r.h >= 80
    local g = { cx = r.x + (big and 38 or 30), cy = r.y + r.h / 2, scale = big and 2.2 or 1.6,
                nameX = r.x + (big and 72 or 58), nameY = r.y + (big and r.h / 2 - 22 or 8), tiles = {} }
    -- (up to 6 slots - the wands variant: smaller tiles when they wouldn't fit)
    local gap = 5
    local room = r.x + r.w - 8 - g.nameX
    local ts = math.min(big and 24 or 18, math.floor((room + gap) / math.max(1, cap)) - gap)
    if ts < 18 then gap = 4; ts = math.floor((room + gap) / cap) - gap end
    for s = 1, cap do
        g.tiles[s] = { x = g.nameX + (s - 1) * (ts + gap), y = g.nameY + (big and 22 or 20), w = ts, h = ts }
    end
    return g
end
ShopUI.ballGeom = ballGeom

local function ballBox(run, k, r, i, target, hot, held)
    local spec = run.slots[i]
    if target then k:box(r.x + 4, r.y, r.w - 8, r.h, { 1, 0.82, 0.25, 0.16 }) end
    if not spec then -- (an empty place: a dashed square)
        k:dashed(r.x + 14, r.y + r.h / 2 - 16, 32, 32, target and C.gold or C.line)
        return
    end
    local g = ballGeom(r, Loadout.cap(spec))
    require("src.balls.icon").draw(spec, k:x(g.cx), k:y(g.cy), g.scale * k.s)
    k:text(Loadout.bodyName(spec.body), g.nameX, g.nameY, 13, target and C.gold or C.text)
    -- its slots: a tile each, the upgrade's colour (a stack: x2 on its first) - empty: dim
    local seen = {}
    for s, t in ipairs(g.tiles) do
        local p = spec.props[s]
        if p and held == s then -- (picked to move: its place dim, a gold foot)
            k:box(t.x, t.y, t.w, t.h, Props.byId[p].color or C.text, 0.35)
            k:foot(t.x, t.y, t.w, t.h, C.gold, 2)
        elseif p then
            local c = Props.byId[p].color or C.text
            k:box(t.x, t.y, t.w, t.h, c)
            local n = Loadout.count(spec, p)
            if n > 1 and not seen[p] then k:text("x" .. n, t.x, t.y + t.h + 1, 9, C.gold, "center", t.w) end
            seen[p] = true
        else
            k:box(t.x, t.y, t.w, t.h, C.line, 0.7)
        end
    end
end

-- What the pointer is on (design units): a card's offer, a ball, an upgrade
-- on a ball - for the numbers table. Returns { key, title, rows } or nil.
local function inspectAt(run, L, mx, my)
    local Stats = require("src.balls.stats")
    for i, r in ipairs(L.cards) do
        local o = run.offers and run.offers[i]
        if o and Kit.inside(r, mx, my) then
            if o.kind == "body" then return { key = "c" .. i, title = Loadout.bodyName(o.id), rows = Stats.body(o.id) } end
            if o.kind == "prop" then
                local most = 0
                for j = 1, run:ballSlots() do if run.slots[j] then most = math.max(most, Loadout.count(run.slots[j], o.id)) end end
                local n = (Props.byId[o.id].stacks and most > 0) and math.min(Props.MAX_STACK, most + 1) or 1
                return { key = "c" .. i, title = string.upper(Props.byId[o.id].name), rows = Stats.prop(o.id, n) }
            end
            return nil
        end
    end
    for i, r in ipairs(L.balls) do
        local spec = run.slots[i]
        if spec and Kit.inside(r, mx, my) then
            local g = ballGeom(r, Loadout.cap(spec))
            for s, t in ipairs(g.tiles) do
                local p = spec.props[s]
                if p and Kit.inside({ x = t.x - 2, y = t.y - 2, w = t.w + 4, h = t.h + 4 }, mx, my) then
                    return { key = "b" .. i .. "s" .. s, title = string.upper(Props.byId[p].name), rows = Stats.prop(p, Loadout.count(spec, p)) }
                end
            end
            return { key = "b" .. i, title = Loadout.bodyName(spec.body), rows = Stats.body(spec.body) }
        end
    end
end
ShopUI.inspectAt = inspectAt

-- The numbers table: a box by the pointer, name / value rows
local function drawTable(k, it, mx, my)
    local rows = it.rows
    if #rows == 0 then return end
    local lw, vw = 0, 0
    for _, row in ipairs(rows) do lw = math.max(lw, k:width(row[1], 10)); vw = math.max(vw, k:width(row[2], 10)) end
    local w = math.max(k:width(it.title, 12), lw + vw + 16) + 20
    local h = 26 + #rows * 15 + 6
    local x = math.max(4, math.min(874 - w - 4, mx + 14))
    local y = my - h - 10
    if y < 4 then y = math.min(402 - h - 4, my + 18) end
    k:box(x, y, w, h, C.dark, 0.96)
    k:text(it.title, x + 10, y + 7, 12, C.gold)
    for j, row in ipairs(rows) do
        local ry = y + 26 + (j - 1) * 15
        k:text(row[1], x + 10, ry, 10, C.muted)
        k:text(row[2], x + 10, ry, 10, C.text, "right", w - 20)
    end
end

local function button(k, r, label, size, fill, textCol, enabled, hot, cost, poor)
    local a = enabled and 1 or 0.4
    if fill then
        k:box(r.x, r.y, r.w, r.h, fill, a)
        if hot and enabled then k:box(r.x, r.y, r.w, r.h, C.text, 0.18) end
    else -- (secondary: a quiet block)
        k:rect(r.x, r.y + 6, r.w, r.h - 12, hot and enabled and C.line or C.panelSel, 4, nil, a)
    end
    if cost then -- (the label, a coin and the number, centred together)
        local num = tostring(cost)
        local tw = k:width(label, size) + 8 + 10 + 4 + k:width(num, size)
        local x = r.x + (r.w - tw) / 2
        local ty = r.y + r.h / 2 - size * 0.55
        k:text(label, x, ty, size, textCol, nil, nil, a)
        x = x + k:width(label, size) + 8
        require("src.coins").drawIcon(math.floor(k:x(x + 5)), math.floor(k:y(r.y + r.h / 2)), math.max(1, math.floor(2 * k.s)), 0)
        k:text(num, x + 14, ty, size, poor and C.poorText or C.gold, nil, nil, poor and 1 or a) -- (can't pay: red)
        return
    end
    k:text(label, r.x, r.y + r.h / 2 - size * 0.55, size, textCol, "center", r.w, a)
end

function ShopUI.draw(run, u, w, h, env)
    env = env or {}
    local k = Kit.new(w, h)
    local L = ShopUI.layout(run)
    local mx, my = k:toDesign(env.hotX, env.hotY)
    love.graphics.setColor(C.bg)
    love.graphics.rectangle("fill", 0, 0, w, h)
    -- left: one panel - the level, the coins, your balls
    local P = L.panel
    k:rect(P.x, P.y, P.w, P.h, C.panel, 6)
    k:text("LEVEL " .. (env.hole or run.hole), P.x + 12, P.y + 10, 14, C.gold)
    -- (the coins: top centre, where they are while playing - levelgen/run_ui.lua)
    local selOffer = u.shopSel and run.offers and run.offers[u.shopSel]
    local targets = targetsOf(run, selOffer)
    -- (a card picked: the balls it can go on pulse - no words needed)
    -- (NEXT pressed with it still in hand: faster - it needs a ball)
    local glow = 0.5 + 0.5 * math.sin((env.t or 0) * (selOffer and u.nextWarned == selOffer and 14 or 6))
    -- (an upgrade picked on a ball: the balls it can move to pulse)
    local mv = u.shopMove
    if mv and not (run.slots[mv.a] and run.slots[mv.a].props[mv.s]) then u.shopMove, mv = nil, nil end
    if mv then for i = 1, run:ballSlots() do targets[i] = run:canMoveProp(mv.a, mv.s, i) or nil end end
    for i, r in ipairs(L.balls) do
        ballBox(run, k, r, i, targets[i], Kit.inside(r, mx, my), mv and mv.a == i and mv.s or nil)
        if targets[i] then k:box(r.x + 4, r.y, r.w - 8, r.h, C.gold, 0.06 + 0.16 * glow) end
    end
    local okF = run:canFuse()
    button(k, L.fuse, "FUSE", 10, nil, C.muted, okF, Kit.inside(L.fuse, mx, my), Loadout.FUSE_COST)
    -- right: the cards
    for i, r in ipairs(L.cards) do
        local o = run.offers and run.offers[i]
        if o then
            card(run, k, r, o, i, u.shopSel == i, Kit.inside(r, mx, my), env)
        elseif i == 1 then
            k:text("sold out", r.x, r.y + r.h / 2, 14, C.muted, "center", 3 * r.w + 16)
        end
    end
    -- under them: reroll (small), where next, NEXT (big)
    local rc = rerollCost(run)
    button(k, L.reroll, "REROLL", 10, nil, C.muted, run.coins >= rc, Kit.inside(L.reroll, mx, my), rc, run.coins < rc)
    local pulse = 0.5 + 0.5 * math.sin((env.t or 0) * 3)
    button(k, L.next, run.biomeChoice and "MAP >" or "NEXT >", 14, C.green, C.dark, true, Kit.inside(L.next, mx, my) or pulse > 0.85)
    -- held (a finger) or hovered (a mouse) a moment on a ball, an upgrade or a
    -- card: its numbers
    local it = env.hotX and inspectAt(run, L, mx, my)
    local now = love.timer.getTime()
    local down = love.mouse.isDown(1) or (love.touch and #love.touch.getTouches() > 0)
    if not it or (u.touch and not down) then u.inspect = nil
    elseif not u.inspect or u.inspect.key ~= it.key then u.inspect = { key = it.key, t = now }
    elseif now - u.inspect.t > (u.touch and 0.35 or 0.45) and not (mv and mv.down) then drawTable(k, it, mx, my) end
    if mv and mv.down and mx and (math.abs(mx - mv.x) > 6 or math.abs(my - mv.y) > 6) then
        local p = run.slots[mv.a].props[mv.s]
        k:box(mx - 12, my - 12, 24, 24, Props.byId[p].color or C.text, 0.9)
    end
end

-- A tap. Returns true if it was the shop's.
function ShopUI.pressed(run, u, x, y, w, h, env)
    local k = Kit.new(w, h)
    local L = ShopUI.layout(run)
    local dx, dy = k:toDesign(x, y)
    for i, r in ipairs(L.cards) do
        local o = run.offers and run.offers[i]
        if o and Kit.inside(r, dx, dy) then
            u.shopMove = nil
            if run.coins < run:priceOf(o) then
                u.shopShake = { i = i, t = 0 }
                if env.float then env.float("-" .. (run:priceOf(o) - run.coins), k:x(r.x + r.w / 2), k:y(r.y - 6)) end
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
            if not o then return ShopUI.pickMove(run, u, L, i, dx, dy) end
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
    u.shopMove = nil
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
        ShopUI.next(run, u, env, w, h)
        return true
    end
    u.shopSel = nil
    return true
end

-- No card in hand, a ball tapped: an upgrade on it picked up (tap another
-- ball with room: it moves there - or drag it there); one picked, another
-- ball tapped: it moves (free); the same upgrade again: put down
function ShopUI.pickMove(run, u, L, i, dx, dy)
    local mv = u.shopMove
    if mv and mv.a ~= i then
        if run:moveProp(mv.a, mv.s, i) then u.shopMove = nil; return true end
    end
    local spec = run.slots[i]
    if spec then
        local g = ballGeom(L.balls[i], Loadout.cap(spec))
        for s, t in ipairs(g.tiles) do
            if spec.props[s] and Kit.inside({ x = t.x - 2, y = t.y - 2, w = t.w + 4, h = t.h + 4 }, dx, dy) then
                if mv and mv.a == i and mv.s == s then u.shopMove = nil
                else u.shopMove = { a = i, s = s, x = dx, y = dy, down = true } end
                return true
            end
        end
    end
    u.shopMove = nil
    return true
end

-- Pointer up in the shop: an upgrade dragged onto another ball moves there
-- (let go where it was: it stays picked - a tap). Returns true if it was the shop's.
function ShopUI.released(run, u, x, y, w, h)
    local mv = u.shopMove
    if not (mv and mv.down) then return false end
    mv.down = false
    local k = Kit.new(w, h)
    local dx, dy = k:toDesign(x, y)
    if math.abs(dx - mv.x) <= 6 and math.abs(dy - mv.y) <= 6 then return true end
    local L = ShopUI.layout(run)
    for i, r in ipairs(L.balls) do
        if i ~= mv.a and Kit.inside(r, dx, dy) and run:moveProp(mv.a, mv.s, i) then break end
    end
    u.shopMove = nil
    return true
end

-- On: the map when the way down forks here, else the next level. A card
-- picked and paid for but not put on a ball isn't forgotten: if it can go
-- one way only (an upgrade only one ball has room for, a new ball into the
-- empty place, a slot only one ball can grow), it's bought and put there
-- first (the landing, then on); if it could go several ways (or only by
-- swapping or throwing something away), the shop stays - its balls pulse - and a
-- second NEXT goes on without it. (env.commit: the landing; w, h: the screen)
function ShopUI.next(run, u, env, w, h)
    local o = u.shopSel and run.offers and run.offers[u.shopSel]
    if o and run.coins >= run:priceOf(o) and u.nextWarned ~= o then
        -- (onto a ball with room, or into an empty place: a swap or a ball
        -- thrown away is the player's call)
        local only, n = nil, 0
        for kk, opt in ipairs(run:placeOptions(o)) do
            if opt.kind == "add" or opt.kind == "new" then n = n + 1; only = kk end
        end
        local opt = only and run:placeOptions(o)[only]
        if n == 1 then
            local sel = u.shopSel
            u.shopSel, u.nextWarned = nil, nil
            if not run:choose(sel) then return end
            if env and env.commit and w then
                local k = Kit.new(w, h)
                local L = ShopUI.layout(run)
                local cr, br = L.cards[sel], L.balls[opt.slot] or L.balls[1]
                env.commit(only, { x = k:x(cr.x + cr.w / 2), y = k:y(cr.y + cr.h / 2), s = 0.6 * k.s,
                                   rect = { x = k:x(br.x), y = k:y(br.y), w = br.w * k.s, h = br.h * k.s },
                                   shop = true, thenNext = true })
                return
            end
            run:place(only)
        else
            u.nextWarned = o -- (where should it go? its balls pulse; NEXT again: without it)
            return
        end
    end
    u.shopSel, u.nextWarned, u.shopMove = nil, nil, nil
    if run.biomeChoice then
        run.state = "map"
    elseif run:continue() then
        run:startHole()
    end
end

return ShopUI
