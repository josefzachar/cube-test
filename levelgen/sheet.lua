-- levelgen/sheet.lua - Contact sheet: many generated levels in one PNG
--
--   love . --levelgen --sheet <outdir> [--arch islands] [--count 12] [--seed 1] [--bot]
--                                      [--set name=value ...]   e.g. --set "gate=ice wall"
--
-- Levels are settled in the engine before rendering. With --bot every level is
-- also played by the bot (slow) and its par / winning line is drawn.

local Params = require("levelgen.params")
local Generator = require("levelgen.generator")
local Sim = require("levelgen.sim")
local Bot = require("levelgen.bot")
local Preview = require("levelgen.preview")

local Sheet = {}

local function option(args, name, default)
    for i, a in ipairs(args) do
        if a == name then return args[i + 1] end
    end
    return default
end

local function flag(args, name)
    for _, a in ipairs(args) do if a == name then return true end end
    return false
end

function Sheet.run(args)
    io.stdout:setvbuf("no")
    local outDir = option(args, "--sheet", ".")
    local arch = option(args, "--arch", "mixed")
    local count = tonumber(option(args, "--count", "12"))
    local seed0 = tonumber(option(args, "--seed", "1"))
    local withBot = flag(args, "--bot")

    local tileW, tileH, cols = 560, 380, 3
    local rows = math.ceil(count / cols)
    local canvas = love.graphics.newCanvas(tileW * cols, tileH * rows, { dpiscale = 1 })
    local font = love.graphics.newFont(14)
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.12, 0.12, 0.14, 1)
    love.graphics.setCanvas()

    for k = 1, count do
        local p = Params.applyArgs(Params.defaults(), args)
        p.archetype = arch
        p.seed = seed0 + k - 1
        local result = Generator.generate(p)
        local label = string.format("#%d %s", p.seed, result.meta.archetype)
        if result.gate then
            label = label .. "  [" .. result.gate.kind .. (result.gateBall and (": " .. result.gateBall) or "") .. "]"
        end
        local grid = result.grid
        local bot
        if result.start then
            local sim = Sim.newWorld(result.grid, result)
            sim:settle(900)
            grid = sim:toGrid()
            if withBot and result.hole then
                bot = Bot.new(result, grid, p)
                while bot:update(1.0) do end
                label = label .. "  " .. (bot.par and ("par " .. bot.par) or bot.status)
                    .. string.format(" (%d shots, %.0fs)", bot.shots, bot.elapsed or 0)
            end
        end
        if #result.meta.warnings > 0 then label = label .. "  ! " .. table.concat(result.meta.warnings, "; ") end
        print(label)

        local col, row = (k - 1) % cols, math.floor((k - 1) / cols)
        local s = math.min((tileW - 20) / grid.w, (tileH - 40) / grid.h)
        local image = Preview.image(grid)
        love.graphics.setCanvas(canvas)
        love.graphics.push()
        love.graphics.origin()
        Preview.draw(image, result, col * tileW + 10, row * tileH + 30, s, bot)
        love.graphics.setFont(font)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print(label, col * tileW + 10, row * tileH + 8)
        love.graphics.pop()
        love.graphics.setCanvas()
    end

    os.execute(string.format("mkdir -p %q", outDir)) -- (a folder that isn't there yet)
    local path = string.format("%s/levelgen_%s_%d-%d.png", outDir, arch, seed0, seed0 + count - 1)
    local f = assert(io.open(path, "wb"))
    f:write(canvas:newImageData():encode("png"):getString())
    f:close()
    print("saved " .. path)
end

return Sheet
