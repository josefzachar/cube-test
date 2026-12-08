-- src/menu_button.lua - A MENU button in the top right corner of every
-- screen that isn't the menu (phones have no Esc): the classic levels, the
-- sandbox, a level tried from the editor. A run draws its own (levelgen/
-- run_ui.lua) in the same place; the sound button sits under it
-- (src/sound.lua).

local MenuButton = {}

local function inRun(Game)
    return Game.run and Game.run.inGame
end

-- Is it shown now?
function MenuButton.shown()
    local Game = require("src.game")
    local Editor = require("src.editor")
    if Editor.active or inRun(Game) then return false end
    return Game.currentMode ~= nil and Game.currentMode ~= Game.MODES.MENU and not require("src.menu").active
end

-- Its rectangle on the screen (pixels), where the run's MENU button is
function MenuButton.rect()
    local w, h = love.graphics.getDimensions()
    local s = math.min(1, h / 640, w / 1000)
    local x, y, sw = 0, 0, w
    if love.window and love.window.getSafeArea then x, y, sw = love.window.getSafeArea() end
    return { x = x + sw - 96 * s, y = y + 8 * s, w = 86 * s, h = 40 * s }
end

-- Back to the menu (or, a level tried from the editor, back to the editor)
function MenuButton.back()
    local Game = require("src.game")
    local Menu = require("src.menu")
    if Game.testPlayMode then
        require("src.editor").returnFromTestPlay()
        Game.testPlayMode = false
        return
    end
    Game.currentMode = Game.MODES.MENU
    Menu.active = true
    if Menu.refreshLevelCount then Menu.refreshLevelCount() end
end

-- A press at (x, y): on the button it goes back. Returns true if so.
function MenuButton.pressed(x, y)
    if not MenuButton.shown() then return false end
    local r = MenuButton.rect()
    if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
        MenuButton.back()
        return true
    end
    return false
end

-- label: "MENU" (default); force: draw it though it isn't shown in a game
-- (the BALLS page: "BACK")
function MenuButton.draw(label, force)
    if not force and not MenuButton.shown() then return end
    local r = MenuButton.rect()
    local s = r.h / 40
    local g = love.graphics
    g.push("all")
    g.origin()
    g.setColor(0.08, 0.08, 0.11, 0.85)
    g.rectangle("fill", r.x, r.y, r.w, r.h, 6 * s, 6 * s)
    g.setColor(0.6, 0.6, 0.65, 1)
    g.setLineWidth(2 * s)
    g.rectangle("line", r.x, r.y, r.w, r.h, 6 * s, 6 * s)
    MenuButton.font = MenuButton.font or {}
    local size = math.max(8, math.floor(16 * s))
    if not MenuButton.font[size] then
        local ok, f = pcall(love.graphics.newFont, "fonts/pixel_font.ttf", size)
        MenuButton.font[size] = ok and f or love.graphics.newFont(size)
    end
    g.setFont(MenuButton.font[size])
    g.setColor(1, 1, 1, 1)
    g.printf(label or "MENU", r.x, r.y + (r.h - MenuButton.font[size]:getHeight()) / 2, r.w, "center")
    g.pop()
end

return MenuButton
