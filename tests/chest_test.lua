-- tests/chest_test.lua - Chests and saved progress (unlocked balls)

local Chest = require("src.chest")
local Progress = require("src.progress")

local tests = {}
local function test(name, fn) table.insert(tests, { name = name, fn = fn }) end

local function assertTrue(cond, msg)
    if not cond then error(msg or "assertion failed", 2) end
end

-- Run fn with progress stored in a throwaway file
local function withTestProgress(fn)
    local realFile = Progress.FILE
    Progress.FILE = "progress_test.json"
    Progress.reset()
    local ok, err = pcall(fn)
    love.filesystem.remove(Progress.FILE)
    Progress.FILE = realFile
    Progress.load()
    if not ok then error(err, 0) end
end

local function fakeBall(x, y)
    local world = love.physics.newWorld(0, 0, true)
    return { body = love.physics.newBody(world, x, y, "dynamic") }
end

test("progress is saved and loaded back", function()
    withTestProgress(function()
        assertTrue(Progress.isUnlocked("standard"), "standard ball must always be unlocked")
        assertTrue(not Progress.isUnlocked("heavy"), "heavy should start locked")
        assertTrue(Progress.unlock("heavy") == true, "first unlock reports new")
        assertTrue(Progress.unlock("heavy") == false, "second unlock reports not new")
        Progress.load()
        assertTrue(Progress.isUnlocked("heavy"), "unlock not persisted")
        assertTrue(#Progress.lockedNames() == #Progress.BALL_NAMES - 2, "locked list")
    end)
end)

test("chest content: fixed ball, else a ball the player doesn't have", function()
    withTestProgress(function()
        assertTrue(Chest.pickContent(Chest.new(0, 0, "ice"), Progress) == "ice", "fixed content")
        for _, name in ipairs(Progress.BALL_NAMES) do
            if name ~= "sticky" then Progress.unlock(name) end
        end
        for _ = 1, 20 do
            assertTrue(Chest.pickContent(Chest.new(0, 0), Progress) == "sticky", "should give the only locked ball")
        end
        Progress.unlock("sticky")
        for _ = 1, 20 do
            local c = Chest.pickContent(Chest.new(0, 0), Progress)
            assertTrue(c ~= "standard", "all unlocked: should still give a special ball")
        end
    end)
end)

test("chest opens once when the ball touches it", function()
    local opened = 0
    local level = { onChestOpened = function() opened = opened + 1 end }
    local chest = Chest.new(100, 100)
    chest:update(1 / 60, fakeBall(160, 100), level)
    assertTrue(not chest.opened and opened == 0, "opened from too far away")
    local ball = fakeBall(110, 95)
    chest:update(1 / 60, ball, level)
    chest:update(1 / 60, ball, level)
    assertTrue(chest.opened and opened == 1, "should open exactly once, opened " .. opened)
end)

test("opening a chest in the game makes its ball available", function()
    withTestProgress(function()
        local Game = require("src.game")
        local UI = require("src.ui")
        local Balls = require("src.balls")
        local Menu = require("src.menu")
        -- A small level: stone floor with a dirt top, walls, a hole and one chest
        local cells = {}
        local function set(x, y, t)
            cells[tostring(y)] = cells[tostring(y)] or {}
            cells[tostring(y)][tostring(x)] = t
        end
        for x = 0, 39 do set(x, 29, 2); set(x, 28, 2); set(x, 27, 5) end
        for y = 0, 29 do set(0, y, 2); set(39, y, 2) end
        for _, o in ipairs({ { 0, -1 }, { -1, 0 }, { 0, 0 }, { 1, 0 }, { 0, 1 } }) do set(30 + o[1], 27 + o[2], 9) end
        local data = {
            name = "chest test", width = 40, height = 30, cells = cells,
            startX = 5, startY = 25, winHoleX = 30, winHoleY = 27,
            availableBalls = { standard = true },
            chests = { { x = 150, y = 260, ball = "heavy" } },
        }
        local realLoad = Menu.loadLevel
        Menu.loadLevel = function() return data end
        Game.currentMode = Game.MODES.PLAY
        Game.init(Game.MODES.PLAY, 1)
        Menu.loadLevel = realLoad

        assertTrue(#Game.level.chests == 1, "chest not loaded")
        assertTrue(not UI.availableBalls[Balls.TYPES.HEAVY], "heavy ball available before opening")
        Game.ball.body:setPosition(150, 255)
        Game.level:update(1 / 60, Game.ball)
        assertTrue(Game.level.chests[1].opened, "chest did not open")
        assertTrue(UI.availableBalls[Balls.TYPES.HEAVY], "heavy ball not available after opening")
        assertTrue(Progress.isUnlocked("heavy"), "heavy ball not saved")
        assertTrue(Chest.popup and Chest.popup.text:find("HEAVY"), "no banner")
    end)
end)

return tests
