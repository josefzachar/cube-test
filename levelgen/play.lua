-- levelgen/play.lua - Start the game directly in a level file (`love . --play-level <path>`)
--
-- Used by the level generator's "Play" button. The game's PLAY mode loads
-- levels through Menu.loadLevel, so that is redirected to the given file.

local Play = {}

function Play.start(path)
    local json = require("src.json")
    local Game = require("src.game")
    local Menu = require("src.menu")

    local f = io.open(path, "r")
    if not f then
        print("levelgen: cannot open " .. tostring(path))
        return
    end
    local data = json.decode(f:read("*a"))
    f:close()

    Menu.loadLevel = function() return data end
    Menu.active = false
    Game.currentMode = Game.MODES.PLAY
    Game.init(Game.MODES.PLAY, 1)
    love.window.setTitle("Square Golf - " .. (data.name or "generated level"))
end

return Play
