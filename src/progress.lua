-- src/progress.lua - Player progress saved between sessions (unlocked balls)

local json = require("src.json")

local Progress = {}

Progress.FILE = "progress.json"

-- Ball names used in level files and in the save, in UI order
Progress.BALL_NAMES = { "standard", "heavy", "exploding", "sticky", "spraying", "bullet", "ice", "water", "growing" }

local data = nil

local function defaultData()
    return { unlocked = { standard = true } }
end

function Progress.load()
    data = defaultData()
    local contents = love.filesystem.getInfo(Progress.FILE) and love.filesystem.read(Progress.FILE)
    if contents then
        local ok, decoded = pcall(json.decode, contents)
        if ok and type(decoded) == "table" and type(decoded.unlocked) == "table" then
            data = decoded
            data.unlocked.standard = true
        end
    end
    return data
end

local function ensure()
    if not data then Progress.load() end
end

function Progress.save()
    ensure()
    love.filesystem.write(Progress.FILE, json.encode(data))
end

-- A setting kept with the progress (the sound on / off...)
function Progress.setting(key, default)
    ensure()
    data.settings = data.settings or {}
    local v = data.settings[key]
    if v == nil then return default end
    return v
end
function Progress.setSetting(key, value)
    ensure()
    data.settings = data.settings or {}
    data.settings[key] = value
    Progress.save()
end

function Progress.isUnlocked(name)
    ensure()
    return data.unlocked[name] == true
end

function Progress.unlock(name)
    ensure()
    if data.unlocked[name] then return false end
    data.unlocked[name] = true
    Progress.save()
    return true
end

-- Materials unlocked between runs (src/unlocks.lua): set of body names
function Progress.materials()
    ensure()
    data.materials = data.materials or {}
    return data.materials
end

function Progress.unlockMaterial(body)
    Progress.materials()[body] = true
    Progress.save()
end

-- Names of balls the player has not unlocked yet
function Progress.lockedNames()
    ensure()
    local list = {}
    for _, name in ipairs(Progress.BALL_NAMES) do
        if not data.unlocked[name] then list[#list + 1] = name end
    end
    return list
end

function Progress.unlockedNames()
    ensure()
    local list = {}
    for _, name in ipairs(Progress.BALL_NAMES) do
        if data.unlocked[name] then list[#list + 1] = name end
    end
    return list
end

-- Discoveries (src/discoveries.lua)
function Progress.isDiscovered(id)
    ensure()
    return data.discoveries ~= nil and data.discoveries[id] == true
end

-- Returns true if the discovery is new
function Progress.discover(id)
    ensure()
    data.discoveries = data.discoveries or {}
    if data.discoveries[id] then return false end
    data.discoveries[id] = true
    Progress.save()
    return true
end

function Progress.reset()
    data = defaultData()
    Progress.save()
end

return Progress
