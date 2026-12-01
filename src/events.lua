-- src/events.lua - Tiny event bus: game systems announce what happened
-- (Events.emit), other systems react (Events.on) without knowing each other.
-- Used by the discoveries journal (src/discoveries.lua).

local Events = { listeners = {} }

function Events.on(name, fn)
    local list = Events.listeners[name]
    if not list then list = {}; Events.listeners[name] = list end
    list[#list + 1] = fn
end

function Events.emit(name, data)
    local list = Events.listeners[name]
    if not list then return end
    for i = 1, #list do list[i](data) end
end

return Events
