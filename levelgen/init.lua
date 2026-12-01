-- levelgen - Level generator tool (separate from the game)
--
--   love . --levelgen                       interactive tool
--   love . --levelgen --sheet <dir> [...]   contact sheet PNG (see levelgen/sheet.lua)
--   love . --lab                            test lab: gallery of test levels (levelgen/lab.lua)
--
-- The game itself only knows two entry points in main.lua: `--levelgen` and
-- `--play-level <file>` (levelgen/play.lua). Deleting this folder and those
-- lines removes the tool completely.

local LevelGen = {}

function LevelGen.run(args)
    args = args or {}
    -- The game's input handlers must not run in the tool
    love.keypressed, love.keyreleased, love.textinput, love.resize = nil, nil, nil, nil
    love.mousepressed, love.mousereleased, love.wheelmoved = nil, nil, nil
    love.touchpressed, love.touchmoved, love.touchreleased = nil, nil, nil
    for _, a in ipairs(args) do
        if a == "--lab" then
            require("levelgen.lab").run(args)
            return
        end
        if a == "--sheet" then
            require("levelgen.sheet").run(args)
            love.event.quit()
            return
        end
    end
    require("levelgen.app").run(args)
end

return LevelGen
