-- tests/run.lua - Minimal test runner, started with:  love . --test

local Runner = {}

local SUITES = {
    "tests.cell_behavior_test",
    "tests.chest_test",
    "tests.terrain_physics_test",
    "tests.boulder_test",
    "tests.gameplay_test",
    "tests.run_mutations_test",
    "tests.lava_test",
    "tests.gold_test",
    "tests.perf_test",
    "tests.materials_test",
    "tests.wand_test",
    "tests.wind_test",
    "tests.ice_test",
    "tests.biomes_menu_test",
}

-- The level generator (levelgen/) is optional and may be deleted
if love.filesystem.getInfo("levelgen/tests.lua") then
    table.insert(SUITES, "levelgen.tests")
end

function Runner.run()
    io.stdout:setvbuf("no")

    -- Random seed per run (the simulation is stochastic); reproduce with --seed N
    local seed = os.time()
    for i, a in ipairs(arg or {}) do
        if a == "--seed" and arg[i + 1] then seed = tonumber(arg[i + 1]) end
    end
    math.randomseed(seed)
    print("seed " .. seed)

    -- Run only suites whose name contains this text:  love . --test --only terrain
    local only
    for i, a in ipairs(arg or {}) do
        if a == "--only" and arg[i + 1] then only = arg[i + 1] end
    end

    -- Tests must never touch the player's real save (unlocked balls, discoveries)
    local Progress = require("src.progress")
    local realProgressFile = Progress.FILE
    Progress.FILE = "progress_test_run.json"
    Progress.reset()
    require("src.balls.wand").force(false) -- (the wand variant off: the tests are for the game as it is)

    local passed, failed = 0, 0
    for _, suiteName in ipairs(SUITES) do
        if not only or suiteName:find(only, 1, true) then
            print("== " .. suiteName)
            local tests = require(suiteName)
            for _, t in ipairs(tests) do
                local start = love.timer.getTime()
                local ok, err = xpcall(t.fn, debug.traceback)
                local ms = (love.timer.getTime() - start) * 1000
                if ok then
                    passed = passed + 1
                    print(string.format("  PASS  %s (%.0f ms)", t.name, ms))
                else
                    failed = failed + 1
                    print(string.format("  FAIL  %s\n        %s", t.name, tostring(err):gsub("\n", "\n        ")))
                end
            end
        end
    end
    love.filesystem.remove(Progress.FILE)
    Progress.FILE = realProgressFile
    print(string.format("\n%d passed, %d failed", passed, failed))
    -- (no game frame between here and the quit: the game's state is whatever
    -- the last test left)
    love.update, love.draw = function() end, function() end
    love.event.quit(failed > 0 and 1 or 0)
end

return Runner
