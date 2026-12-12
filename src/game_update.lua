-- src/game_update.lua - Handles the game update loop logic

local Effects = require("src.effects")
local Collision = require("src.collision")
local Sound = require("src.sound")
local Fire = require("src.fire")
local UI = require("src.ui")
local Menu = require("src.menu")
local Editor = require("src.editor")
local Balls = require("src.balls") -- Added require for Balls
local Chest = require("src.chest")
local CellTypes = require("src.cell_types")
local Events = require("src.events")
local Scoring = require("src.scoring")
local Discoveries = require("src.discoveries")
local Lava = require("src.lava")
local Gold = require("src.gold")
local Coins = require("src.coins")
local Perf = require("src.perf")

local GameUpdate = {}

-- The ball fell into lava: a puff of smoke, back to its last lie (the tee if
-- lava has flowed over that spot since), one penalty shot
GameUpdate.MAX_STEP = 1 / 30

-- The ball dropped in from high over the tee (src/game_init.lua, levelData
-- dropIn): it lands on the tee and stays there - from that height it would
-- bounce and roll off. Game.dropTee = the tee in pixels, until it lands.
function GameUpdate.catchDrop(Game)
    local tee, ball = Game.dropTee, Game.ball
    if not tee then return end
    if not (ball and ball.body and not ball.body:isDestroyed()) then Game.dropTee = nil; return end
    local x, y = ball.body:getPosition()
    local _, vy = ball.body:getLinearVelocity()
    if y >= tee.y - 2 and vy >= 0 then
        ball.body:setPosition(tee.x, math.min(y, tee.y))
        ball.body:setLinearVelocity(0, 0)
        ball.body:setAngularVelocity(0)
        ball.body:setAngle(0)
        Game.dropTee = nil
    end
end

-- Is there lava in or next to the ball's spot (x, y in pixels)? A lie there
-- is no lie: lava moves, the ball put back would burn again
GameUpdate.LIE_LAVA_GAP = 3 -- cells clear of lava round the ball
function GameUpdate.nearLava(level, x, y, size)
    local CS = CellTypes.SIZE
    local r = math.ceil((size or 20) / 2 / CS) + GameUpdate.LIE_LAVA_GAP
    local gx, gy = math.floor(x / CS), math.floor(y / CS)
    local LAVA = CellTypes.TYPES.LAVA
    for cy = gy - r, gy + r do
        for cx = gx - r, gx + r do
            if level:getCellType(cx, cy) == LAVA then return true end
        end
    end
    return false
end

function GameUpdate.burnBall(Game)
    local ball, level = Game.ball, Game.level
    local CS = CellTypes.SIZE
    local bx, by = ball.body:getPosition()
    local gx, gy = math.floor(bx / CS), math.floor(by / CS)
    for _ = 1, 5 do
        local cx, cy = gx + math.random(-2, 2), gy - math.random(1, 3)
        if level:getCellType(cx, cy) == CellTypes.TYPES.EMPTY then Fire.createSmoke(level, cx, cy) end
    end
    require("src.balls.deposit").drop(ball, level)

    -- back to the last lie that is still clear of lava (lava flows: the
    -- last one may be in it now), else the tee
    local spot
    for i = #(Game.lies or {}), 1, -1 do
        local l = Game.lies[i]
        if not GameUpdate.nearLava(level, l.x, l.y, ball.size) then spot = l; break end
    end
    spot = spot or Game.tee
    if spot then
        local Spot = require("src.spot")
        Spot.place(Game, ball, spot.x, spot.y) -- (the level may have changed there)
        if Lava.ballBurns(level, ball) and Game.tee then Spot.place(Game, ball, Game.tee.x, Game.tee.y) end
    end
    ball.wet = 0
    Game.attempts = Game.attempts + 1
    Sound.playCollisionSound(CellTypes.TYPES.FIRE, 600)
    Events.emit("lava_burned")
    Discoveries.toast("BURNED IN LAVA!  back to the last spot, +1 shot")
end

-- Update the game
function GameUpdate.update(Game, dt)
    -- If menu is active, update menu
    if Game.currentMode == Game.MODES.MENU then
        Menu.update(dt)
        return
    end

    -- If editor is active, update editor instead of game
    if Editor.active then
        Editor.update(dt)
        return
    end

    -- Process sand cells that need to be converted to visual sand
    local t = Perf.now()
    Effects.processSandConversion(Collision.sandToConvert, Game.level)
    Collision.sandToConvert = {} -- Clear the queue
    require("src.snow").flush()

    -- Process ICE cells that shattered to WATER (deferred to avoid Box2D world-lock)
    for _, cell in ipairs(Collision.iceToMelt) do
        Game.level:setCellType(cell.x, cell.y, CellTypes.TYPES.WATER)
    end
    Collision.iceToMelt = {}
    Perf.add("update.sandConvert", t)

    -- Cells changed outside the level update (input, fire, ...) must have their
    -- sand/water bodies in place before the physics step
    t = Perf.now()
    if Game.level then
        Game.level:updatePhysicsBodies(Game.ball)
    end
    Perf.add("update.bodies", t)

    -- Update the physics world
    if Game.world then
        local physicsStart = love.timer.getTime()
        -- (one long frame - a level just built, the menu handing over - is
        -- stepped as a short one: in one big step the ball would fall onto
        -- the tee, bounce and settle unseen, the camera never following)
        Game.world:update(math.min(dt, GameUpdate.MAX_STEP))
        GameUpdate.catchDrop(Game)
        Perf.add("update.box2d", physicsStart)
        if Game.level and Game.level.perfStats then
            Game.level.perfStats.physicsStep = love.timer.getTime() - physicsStart
        end
    end

    -- Update sound system and camera shake effect
    Sound.update(dt)
    Sound.updateCameraShake(dt)

    -- Update the ball
    t = Perf.now()
    if Game.ball then
        local ballStopped = Game.ball:update(dt)
        if Game.ball.updateStatus then Game.ball:updateStatus(dt, Game.level) end

        -- Glass the ball hit hard enough shatters; the ball goes through, slower
        if Game.ball.pendingShatter and Game.level then
            local s = Game.ball.pendingShatter
            Game.ball.pendingShatter = nil
            if require("src.glass").shatter(Game.level, s.x, s.y, nil, s.vx, s.vy, s.crack) > 0 and Game.ball.body then
                if require("src.balls.materials").weight(Game.ball) >= 3 then Events.emit("heavy_broke_glass") end
                local vx, vy = Game.ball.body:getLinearVelocity()
                Game.ball.body:setLinearVelocity(vx * 0.75, vy * 0.75)
            end
        end

        -- Crush cells when Growing Ball lands
        if Game.ball.pendingCrush and Game.level then
            Game.ball.pendingCrush = false
            Game.ball:crushCells(Game.level)
        end


        Perf.add("update.ball.move", t)
        local t2 = Perf.now()
        -- Gold nuggets the ball touches: coins
        local gold = Gold.collect(Game.level, Game.ball) + Coins.collect(Game.level, Game.ball)
        if gold > 0 then
            Game.coinsCollected = (Game.coinsCollected or 0) + gold
            Sound.play("coin", 0.5, 0.97 + math.random() * 0.06)
        end

        Perf.add("update.ball.gold", t2)
        t2 = Perf.now()
        -- Lava: the ball burns and goes back to where it last lay, +1 shot.
        -- While it rests, its spot is the lie it goes back to.
        require("src.void_fall").update(Game, dt)
        require("src.spot").update(Game) -- (a ball stuck inside a solid is moved out)
        if not Game.ball.hasWon and not Game.ball.voided then
            if Lava.ballBurns(Game.level, Game.ball) then
                GameUpdate.burnBall(Game)
            elseif not Game.ball.isLaunched then
                local bx, by = Game.ball.body:getPosition()
                -- (a ball stuck inside a solid lies nowhere: the last good lie
                -- stays; nor does one afloat in lava - a heat-proof ball - a
                -- ball lost there would come back into it, again and again)
                -- (nor next to lava: put back there, it burns again - lava moves)
                if not require("src.spot").embedded(Game.level, bx, by) and not Game.ball.inLava then
                    local lie = { x = bx, y = by }
                    Game.tee = Game.tee or lie
                    if not GameUpdate.nearLava(Game.level, bx, by, Game.ball.size) then
                        Game.lie = lie
                        Game.lies = Game.lies or {}
                        local last = Game.lies[#Game.lies]
                        if not last or math.abs(last.x - bx) + math.abs(last.y - by) > CellTypes.SIZE then
                            Game.lies[#Game.lies + 1] = lie
                            if #Game.lies > 8 then table.remove(Game.lies, 1) end
                        else
                            Game.lies[#Game.lies] = lie
                        end
                    end
                end
            end
        end

        Perf.add("update.ball.lavaVoid", t2)
        t2 = Perf.now()
        -- Check for win condition — wait for the spiral animation to finish before showing the win screen
        if Game.ball.hasWon and not Game.gameWon then
            -- Stage 1: animation done → start screen fade
            if Game.ball.winAnimTimer and Game.ball.scale and Game.ball.scale <= 0 then
                if not Game.winFadeTimer then
                    Game.winFadeTimer = 0  -- begin fade
                end
            end
            -- Stage 2: advance fade
            if Game.winFadeTimer then
                local FADE_DURATION = 0.65
                Game.winFadeTimer = Game.winFadeTimer + dt
                Game.winFadeAlpha = math.min(Game.winFadeTimer / FADE_DURATION, 1.0)
                Game.winFadeAlpha = Game.winFadeAlpha * Game.winFadeAlpha  -- ease-in
                if Game.winFadeTimer >= FADE_DURATION then
                    Game.winFadeTimer = nil
                    Game.winFadeAlpha = 1.0  -- stay fully black under modal
                    Game.gameWon = true
                    Game.winMessageTimer = 999999.0
                    Game.score = Scoring.result(Game.attempts)
                    Events.emit("hole_won", Game.score)
                    print("GAME WON! Congratulations!")
                    if Game.currentMode == Game.MODES.PLAY and Menu.currentLevel < Menu.totalLevels then
                        Menu.currentLevel = Menu.currentLevel + 1
                    end
                end
            end
        end

        -- Proximity fallback: if the ball is very close to the win hole but the physics
        -- sensor didn't fire (e.g. high speed tunnelling), set hasWon manually.
        if not Game.ball.hasWon and Game.level then
            local bx, by = Game.ball.body:getPosition()
            local CellTypes = require("src.cell_types")
            local Cell = require("cell")
            local gx = math.floor(bx / Cell.SIZE)
            local gy = math.floor(by / Cell.SIZE)
            -- Check the 3x3 grid area around the ball's grid position
            for dy = -1, 1 do
                for dx = -1, 1 do
                    local cx, cy = gx + dx, gy + dy
                    if Game.level.cells[cy] and Game.level.cells[cy][cx] and
                       Game.level.cells[cy][cx].type == CellTypes.TYPES.WIN_HOLE then
                        -- Ball centre is within one cell of a WIN_HOLE cell — trigger win
                        Game.ball.hasWon = true
                        local vx, vy = Game.ball.body:getLinearVelocity()
                        Game.ball.winEntrySpeed = math.sqrt(vx*vx + vy*vy)
                        local Sound = require("src.sound")
                        Sound.playWin()
                        -- the centre of the portal it is at (src/portals.lua)
                        local portal = require("src.portals").nearest(Game.level, bx, by)
                        if portal then
                            Game.ball.winHoleCenterX, Game.ball.winHoleCenterY = portal[1], portal[2]
                        end
                        print("Win triggered by proximity fallback!")
                        break
                    end
                end
                if Game.ball.hasWon then break end
            end
        end
    end


    -- Win message timer is no longer decremented automatically
    -- It will only be reset when the user clicks the continue button or presses R

    Perf.add("update.ball", t)

    -- Process barrel explosions (including chain reactions between barrels)
    t = Perf.now()
    if Game.level and Game.level.barrels and #Game.level.barrels > 0 then
        local anyPending  = true
        local iterations  = 0
        local SAFE_LIMIT  = 30   -- prevent infinite loops on degenerate levels
        while anyPending and iterations < SAFE_LIMIT do
            anyPending = false
            iterations = iterations + 1
            for _, barrel in ipairs(Game.level.barrels) do
                if barrel.pendingExplosion and not barrel.exploded then
                    barrel:explode(
                        Game.level,
                        Collision.sandToConvert,
                        Game.level.barrels,
                        Game.ball
                    )
                    anyPending = true
                end
            end
        end
    end

    Perf.add("update.explosions", t)

    -- The cells (sand, water, smoke...) step at a fixed rate, whatever the
    -- screen's refresh rate (60 or 120 Hz); at most 4 steps after a long frame
    local Level = require("level")
    Game.simAccum = (Game.simAccum or 0) + dt * Level.SIM_HZ
    local simSteps = math.floor(Game.simAccum)
    Game.simAccum = Game.simAccum - simSteps
    if simSteps > 4 then simSteps = 4 end
    Perf.count("simSteps", simSteps)

    -- Update the level (always update all clusters)
    if Game.level then
        Game.level:update(dt, Game.ball, simSteps)

        -- Update boulders if they exist
        t = Perf.now()
        if Game.level.boulders then
            for _, boulder in ipairs(Game.level.boulders) do
                boulder:update(dt)
            end
        end
        Perf.add("update.boulders", t)
    end


    -- Update fire and smoke
    t = Perf.now()
    for _ = 1, simSteps do Fire.update(1 / Level.SIM_HZ, Game.level) end
    Perf.add("update.fire", t)
    t = Perf.now()
    Gold.update(dt)
    Coins.update(dt)
    require("src.chaos").update(dt, Game)
    Perf.add("update.goldChaos", t)
    t = Perf.now()
    require("src.golfcourse").update(Game.level, dt) -- (sprinklers)
    require("src.gas").updateVents(Game.level, dt)
    require("src.tide").update(Game, dt)
    Perf.add("update.sprinklersVents", t)
    t = Perf.now()
    require("src.creatures").update(Game, dt)
    require("src.ambient").update(dt, Game.level)
    Perf.add("update.creaturesAmbient", t)
    t = Perf.now()
    require("src.wind").update(Game, dt) -- (the desert's gusts)
    require("src.sinkhole").update(Game, dt)
    require("src.icecrack").update(Game, dt) -- (the ice caves' thin ice)
    require("src.icefall").update(Game, dt)
    require("src.eruption").update(Game, dt) -- (the fire caves' lava)
    require("src.bog").update(Game, dt) -- (the bog's breathing mud)
    require("src.drips").update(Game, dt) -- (the salt mine's dripping ceilings)
    require("src.resonance").update(Game, dt) -- (the glassworks' ringing glass)
    require("src.glassbridge").update(Game, dt) -- (its bridges poured again)
    require("src.mushrooms").update(Game, dt) -- (the plain caves' mushrooms)
    require("src.carts").update(Game, dt) -- (the salt mine's carts)
    require("src.avalanche").update(Game, dt) -- (the ice caves' snow slopes)
    require("src.snowfall").update(Game.level, dt)
    Perf.add("update.biome", t) -- (wind, sinkholes, thin ice, snowfall)
    Perf.count("gas", Game.level and Game.level.typeCount and Game.level.typeCount[require("src.cell_types").TYPES.GAS] or 0)
    t = Perf.now()
    require("src.frost").update(Game.level, dt, Game.ball)
    Perf.add("update.frost", t)
    t = Perf.now()

    -- Chest "new ball" banner
    Chest.updatePopup(dt)
    Discoveries.update(dt)

    -- Update input
    if Game.input then
        Game.input:update(Game.ball, Game.level)
    end

    -- Update UI (mobile UI is updated from love.update in main.lua)
    local mouseX, mouseY = love.mouse.getPosition()
    UI.update(mouseX, mouseY)
    Perf.add("update.uiInput", t)
end

return GameUpdate
