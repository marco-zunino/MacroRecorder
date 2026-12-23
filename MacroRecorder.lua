local MR = {}

local keycodes = require "hs.keycodes"
local hotkey   = require "hs.hotkey"
local eventtap = require "hs.eventtap"
local timer    = require "hs.timer"
local menubar  = require "hs.menubar"
local fs       = require "hs.fs"
local json     = require "hs.json"
local alert    = require "hs.alert"

local eventTypes = eventtap.event.types

MR.dir = fs.pathToAbsolute(os.getenv("HOME"))
    .. "/.hammerspoon/Macros"

MR.maxEvents = 100000
MR.maxFileSize = 32 * 1024 * 1024

MR.menuBarItem = nil
MR.menuBarTimer = nil
MR.selectionTap = nil
MR.selectionTimer = nil
MR.playing = false

MR.events = {}
MR.previousEvents = {}
MR.register = {}
MR.hotkeys = {}

for i = 0, 9 do
    MR.register[i] = {}
end

MR.keyBindings = {
    Record           = {modifiers = {'cmd'},          key = 'f20'},
    Play             = {modifiers = {},               key = 'f20'},
    SelectToRegister = {modifiers = {'shift', 'alt'}, key = 'f20'},
    SelectToMacro    = {modifiers = {'shift', 'cmd'}, key = 'f20'},
    SelectAndPlay    = {modifiers = {'shift'},        key = 'f20'},
    Clear            = {modifiers = {'ctrl'},         key = 'f20'},
    Save             = {modifiers = {'alt'},          key = 'f20'},
    Load             = {modifiers = {'alt', 'cmd'},   key = 'f20'}
}


----------------------
-- Event validation --
----------------------

local validModifiers = {
    cmd      = true,
    alt      = true,
    ctrl     = true,
    shift    = true,
    fn       = true,
    capslock = true
}

function MR:validateEvent(e)
    if type(e) ~= "table" then
        return false, "Invalid event"
    end

    if e.type ~= eventTypes.keyDown
        and e.type ~= eventTypes.keyUp then
        return false, "Invalid event type"
    end

    if type(e.keyCode) ~= "number"
        or e.keyCode % 1 ~= 0
        or e.keyCode < 0
        or e.keyCode > 255 then
        return false, "Invalid keycode"
    end

    if type(e.modifiers) ~= "table" then
        return false, "Invalid modifiers"
    end

    for k, v in pairs(e.modifiers) do
        if not validModifiers[k]
            or type(v) ~= "boolean" then
            return false, "Invalid modifier: " .. tostring(k)
        end
    end

    return true
end

function MR:validateMacro(events)
    if type(events) ~= "table" then
        return false, "Invalid macro"
    end

    local count = 0

    for k, e in pairs(events) do
        if type(k) ~= "number"
            or k % 1 ~= 0
            or k < 1
            or k > self.maxEvents then
            return false, "Invalid event index"
        end

        local ok, err = self:validateEvent(e)

        if not ok then
            return false, "Event " .. k .. ": " .. err
        end

        count = count + 1

        if count > self.maxEvents then
            return false, "Macro too large"
        end
    end

    for i = 1, count do
        if events[i] == nil then
            return false, "Non-contiguous event list"
        end
    end

    return true
end


--------------------
-- Copying events --
--------------------

function MR:copyEvent(e)
    local modifiers = {}

    for k, v in pairs(e.modifiers) do
        modifiers[k] = v
    end

    return {
        type = e.type,
        keyCode = e.keyCode,
        modifiers = modifiers
    }
end

function MR:copyMacro(events)
    local result = {}

    for i, e in ipairs(events) do
        result[i] = self:copyEvent(e)
    end

    return result
end


--------------
-- Menu bar --
--------------

function MR:ensureMenuBar()
    if not self.menuBarItem then
        self.menuBarItem = menubar.new()
    end
end

function MR:cancelMenuBarTimer()
    if self.menuBarTimer then
        self.menuBarTimer:stop()
        self.menuBarTimer = nil
    end
end

function MR:clearMenuBar()
    self:cancelMenuBarTimer()

    if self.recordTap:isEnabled() then
        self:ensureMenuBar()
        self.menuBarItem:setTitle("⏺")
    elseif self.menuBarItem then
        self.menuBarItem:delete()
        self.menuBarItem = nil
    end
end

function MR:restoreMenuBarAfter(delay)
    self:cancelMenuBarTimer()

    self.menuBarTimer = timer.doAfter(delay, function()
        self.menuBarTimer = nil
        self:clearMenuBar()
    end)
end

function MR:showMenuBar(title)
    self:cancelMenuBarTimer()
    self:ensureMenuBar()
    self.menuBarItem:setTitle(title)
end

function MR:playMenuBar(n)
    n = tostring(n or "")

    if self.recordTap:isEnabled() then
        self:showMenuBar("⏺/" .. n .. "⏵")
    else
        self:showMenuBar(n .. "⏵")
    end
end


---------------
-- Recording --
---------------

function MR:isRecorderKey(keyCode)
    for _, binding in pairs(self.keyBindings) do
        if keyCode == keycodes.map[binding.key] then
            return true
        end
    end

    return false
end

MR.recordTap = eventtap.new({
    eventTypes.keyDown,
    eventTypes.keyUp
}, function(event)

    if MR.playing or MR.selectionTap then
        return false
    end

    local keyCode = event:getKeyCode()

    if MR:isRecorderKey(keyCode) then
        return false
    end

    local e = {
        type = event:getType(),
        keyCode = keyCode,
        modifiers = event:getFlags()
    }

    local ok, err = MR:validateEvent(e)

    if not ok then
        print("Macro recorder: " .. tostring(err))
        return false
    end

    if #MR.events >= MR.maxEvents then
        MR.recordTap:stop()
        MR:clearMenuBar()
        alert.show("Macro size limit reached")
        return false
    end

    table.insert(MR.events, e)

    return false
end)

function MR:startStopRecording()
    if self.playing then
        return
    end

    if self.recordTap:isEnabled() then
        self.recordTap:stop()
    else
        self.previousEvents = self.events
        self.events = {}
        self.recordTap:start()
    end

    self:clearMenuBar()
end


--------------
-- Playback --
--------------

function MR:playback(events, add)
    if self.playing then
        return false
    end

    local valid, err = self:validateMacro(events)

    if not valid then
        print("Invalid macro: " .. tostring(err))
        alert.show("Invalid macro")
        return false
    end

    if add and #self.events + #events > self.maxEvents then
        alert.show("Macro size limit reached")
        return false
    end

    local wasRecording = self.recordTap:isEnabled()
    local playedEvents = {}

    self.playing = true

    if wasRecording then
        self.recordTap:stop()
    end

    local ok, err = pcall(function()
        for _, e in ipairs(events) do
            local modifiers = {}

            for k, v in pairs(e.modifiers) do
                if v then
                    modifiers[k] = true
                end
            end

            local event = eventtap.event.newKeyEvent(
                {},
                e.keyCode,
                e.type == eventTypes.keyDown
            )

            if not event then
                error("Cannot create keyboard event")
            end

            event:setFlags(modifiers)
            event:post()

            if add then
                playedEvents[#playedEvents + 1] =
                    self:copyEvent(e)
            end
        end
    end)

    if add then
        for _, e in ipairs(playedEvents) do
            self.events[#self.events + 1] = e
        end
    end

    self.playing = false

    if wasRecording then
        self.recordTap:start()
    end

    if not ok then
        print("Macro playback failed: " .. tostring(err))
        alert.show("Macro playback failed")
    end

    return ok
end

function MR:play()
    if self.playing then
        return
    end

    self:playMenuBar("")

    if self.recordTap:isEnabled() then
        self:playback(self.previousEvents, true)
    else
        self:playback(self.events, false)
    end

    self:restoreMenuBarAfter(1)
end


---------------
-- Registers --
---------------

function MR:validRegister(n)
    n = tonumber(n)

    if n and n % 1 == 0 and n >= 0 and n <= 9 then
        return n
    end

    return nil
end

function MR:macroToRegister(n)
    n = self:validRegister(n)

    if not n then
        return
    end

    if self.recordTap:isEnabled() then
        self.recordTap:stop()
    end

    local valid, err = self:validateMacro(self.events)

    if not valid then
        print("Invalid macro: " .. tostring(err))
        alert.show("Invalid macro")
        self:clearMenuBar()
        return
    end

    self.register[n] = self:copyMacro(self.events)

    self:showMenuBar("M>" .. n)
    self:restoreMenuBarAfter(1)
end

function MR:registerToMacro(n)
    n = self:validRegister(n)

    if not n then
        return
    end

    if self.recordTap:isEnabled() then
        self.recordTap:stop()
    end

    local valid, err = self:validateMacro(self.register[n])

    if not valid then
        print("Invalid register: " .. tostring(err))
        alert.show("Invalid register " .. n)
        self:clearMenuBar()
        return
    end

    self.events = self:copyMacro(self.register[n])

    self:showMenuBar(n .. ">M")
    self:restoreMenuBarAfter(1)
end

function MR:playRegister(n)
    n = self:validRegister(n)

    if not n or self.playing then
        return
    end

    self:playMenuBar(n)

    self:playback(
        self.register[n],
        self.recordTap:isEnabled()
    )

    self:restoreMenuBarAfter(1)
end


------------------------
-- Register selection --
------------------------

function MR:cancelSelection()
    if self.selectionTap then
        self.selectionTap:stop()
        self.selectionTap = nil
    end

    if self.selectionTimer then
        self.selectionTimer:stop()
        self.selectionTimer = nil
    end
end

function MR:selectRegister(callback)
    self:cancelSelection()

    local selectedKeyCode = nil
    local selectedRegister = nil

    self.selectionTap = eventtap.new({
        eventTypes.keyDown,
        eventTypes.keyUp
    }, function(e)

        local keyCode = e:getKeyCode()
        local eventType = e:getType()

        if eventType == eventTypes.keyDown then

            if selectedKeyCode == nil then
                selectedKeyCode = keyCode

                local k = keycodes.map[keyCode]

                if type(k) == "string" then
                    selectedRegister =
                        k:match("^(%d)$")
                        or k:match("^pad(%d)$")
                end
            end

            return true
        end

        if eventType == eventTypes.keyUp
            and keyCode == selectedKeyCode then

            local n = tonumber(selectedRegister)

            self:cancelSelection()

            if n then
                callback(self, n)
            end

            return true
        end

        return true
    end)

    self.selectionTap:start()

    -- Cancel register selection if no key is pressed.
    self.selectionTimer = timer.doAfter(5, function()
        self:cancelSelection()
    end)
end

function MR:selectToRegister()
    self:selectRegister(self.macroToRegister)
end

function MR:selectToMacro()
    self:selectRegister(self.registerToMacro)
end

function MR:selectAndPlay()
    self:selectRegister(self.playRegister)
end


-------------
-- Cleanup --
-------------

function MR:cleanup()
    self:cancelSelection()
    self:cancelMenuBarTimer()

    if self.recordTap:isEnabled() then
        self.recordTap:stop()
    end

    self.playing = false
    self.events = {}
    self.previousEvents = {}
    self.register = {}

    for i = 0, 9 do
        self.register[i] = {}
    end

    self:clearMenuBar()
end

function MR:stopAndClear()
    self:cleanup()
    self:showMenuBar("🗙")
    self:restoreMenuBarAfter(1)
end


---------------------------
-- Corrupt file handling --
---------------------------

function MR:quarantine(filename, reason)
    local destination = filename
        .. ".corrupt-"
        .. os.date("%Y%m%d-%H%M%S")

    local candidate = destination
    local n = 0

    while fs.attributes(candidate) do
        n = n + 1
        candidate = destination .. "-" .. n
    end

    local ok, err = os.rename(filename, candidate)

    print("Corrupt macro: " .. filename)
    print("Reason: " .. tostring(reason))

    if ok then
        print("Moved to: " .. candidate)
    else
        print("Cannot quarantine: " .. tostring(err))
    end

    alert.show(
        "Corrupt macro: "
        .. (filename:match("[^/]+$") or filename)
    )

    return nil
end


------------
-- Saving --
------------

function MR:save(eventList, filename)
    local valid, err = self:validateMacro(eventList)

    if not valid then
        print("Cannot save macro: " .. tostring(err))
        return false
    end

    local ok, encoded = pcall(json.encode, eventList)

    if not ok or type(encoded) ~= "string" then
        print("Cannot encode macro: " .. filename)
        return false
    end

    if #encoded > self.maxFileSize then
        print("Macro file too large: " .. filename)
        return false
    end

    -- Write to a temporary file before replacing
    -- the original macro file.
    local temporary = filename .. ".tmp"

    local file, err = io.open(temporary, "w")

    if not file then
        print("Cannot open temporary file: "
              .. tostring(err))
        return false
    end

    local written, writeError = file:write(encoded)
    local closed, closeError = file:close()

    if not written or not closed then
        os.remove(temporary)

        print("Cannot write macro: "
              .. tostring(writeError or closeError))

        return false
    end

    local renamed, renameError =
        os.rename(temporary, filename)

    if not renamed then
        os.remove(temporary)

        print("Cannot replace macro: "
              .. tostring(renameError))

        return false
    end

    return true
end


-------------
-- Loading --
-------------

function MR:load(eventList, filename)
    local attributes = fs.attributes(filename)

    if not attributes then
        return nil
    end

    if attributes.mode ~= "file" then
        print("Not a regular file: " .. filename)
        return nil
    end

    if attributes.size > self.maxFileSize then
        return self:quarantine(filename, "File too large")
    end

    local file, err = io.open(filename, "r")

    if not file then
        print("Cannot open macro: " .. tostring(err))
        return nil
    end

    local contents, readError =
        file:read(self.maxFileSize + 1)

    file:close()

    if readError then
        print("Cannot read macro: " .. tostring(readError))
        return nil
    end

    if not contents or contents == "" then
        return self:quarantine(filename, "Empty file")
    end

    if #contents > self.maxFileSize then
        return self:quarantine(filename, "File too large")
    end

    local ok, events = pcall(json.decode, contents)

    if not ok then
        return self:quarantine(filename, events)
    end

    local valid, reason = self:validateMacro(events)

    if not valid then
        return self:quarantine(filename, reason)
    end

    return events
end


------------------
-- Saving state --
------------------

function MR:SaveState()
    local dir = self.dir
    local attributes = fs.attributes(dir)

    if not attributes then
        local ok, err = fs.mkdir(dir)

        if not ok then
            print("Cannot create macro directory: "
                  .. tostring(err))

            alert.show("Cannot create macro directory")
            return false
        end
    elseif attributes.mode ~= "directory" then
        alert.show("Invalid macro directory")
        return false
    end

    local success = true

    local function saveMacro(events, filename)
        if not self:save(events, dir .. "/" .. filename) then
            success = false
        end
    end

    saveMacro(self.events, "events.json")
    saveMacro(self.previousEvents, "previous.json")

    for i = 0, 9 do
        saveMacro(
            self.register[i],
            "register" .. i .. ".json"
        )
    end

    if success then
        self:showMenuBar("↓M")
    else
        self:showMenuBar("⚠")
        alert.show("Some macros could not be saved")
    end

    self:restoreMenuBarAfter(1)

    return success
end


-------------------
-- Loading state --
-------------------

function MR:LoadState()
    local dir = self.dir
    local attributes = fs.attributes(dir)

    if not attributes
        or attributes.mode ~= "directory" then
        print("Macro directory does not exist")
        return false
    end

    self:cancelSelection()

    if self.recordTap:isEnabled() then
        self.recordTap:stop()
    end

    local success = true

    local function loadMacro(current, filename)
        local path = dir .. "/" .. filename

        if not fs.attributes(path) then
            return current
        end

        local events = self:load({}, path)

        if events == nil then
            success = false
            return current
        end

        return events
    end

    self.events =
        loadMacro(self.events, "events.json")

    self.previousEvents =
        loadMacro(self.previousEvents, "previous.json")

    for i = 0, 9 do
        self.register[i] = loadMacro(
            self.register[i],
            "register" .. i .. ".json"
        )
    end

    if success then
        self:showMenuBar("↑M")
    else
        self:showMenuBar("⚠")
    end

    self:restoreMenuBarAfter(1)

    return success
end


-----------
-- Setup --
-----------

function MR:setup()
    self:cleanup()

    -- Prevent duplicate hotkeys if setup is called again.
    for _, binding in ipairs(self.hotkeys) do
        binding:delete()
    end

    self.hotkeys = {}

    local function bind(action, callback)
        local binding = self.keyBindings[action]

        local h = hotkey.bind(
            binding.modifiers,
            binding.key,
            function()
                callback(self)
            end
        )

        self.hotkeys[#self.hotkeys + 1] = h
    end

    bind("Record",           self.startStopRecording)
    bind("Play",             self.play)
    bind("Clear",            self.stopAndClear)
    bind("SelectToRegister", self.selectToRegister)
    bind("SelectToMacro",    self.selectToMacro)
    bind("SelectAndPlay",    self.selectAndPlay)
    bind("Save",             self.SaveState)
    bind("Load",             self.LoadState)
end

return MR