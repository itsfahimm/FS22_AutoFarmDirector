-- AutoFarmDirector - Main Entry Point (Phase 1)
-- Modular AI Farm Director for Farming Simulator 22.

AutoFarmDirector = {}
AutoFarmDirector.name = "FS22_AutoFarmDirector"
AutoFarmDirector.version = "0.1.0.0"
AutoFarmDirector.scanTimer = 0
AutoFarmDirector.actionEvents = {}

function AutoFarmDirector.log(msg)
    print(string.format("[AutoFarmDirector] %s", tostring(msg)))
end

function AutoFarmDirector:loadMap(name)
    AutoFarmDirector.log(string.format("Loaded v%s on map '%s'", AutoFarmDirector.version, tostring(name)))
    AFDConfig.reset()

    if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil then
        AFDConfig.loadFromSavegame(g_currentMission.missionInfo.savegameDirectory)
    end

    -- Detect optional Courseplay installation
    local cpDetected = (g_Courseplay ~= nil or CpManager ~= nil)
    AutoFarmDirector.log("Courseplay detected: " .. tostring(cpDetected))

    -- Hook action event registration
    if Player ~= nil and Player.registerActionEvents ~= nil then
        Player.registerActionEvents = Utils.appendedFunction(Player.registerActionEvents, AutoFarmDirector.registerActionEvents)
    end
    if Enterable ~= nil and Enterable.onRegisterActionEvents ~= nil then
        Enterable.onRegisterActionEvents = Utils.appendedFunction(Enterable.onRegisterActionEvents, AutoFarmDirector.registerActionEvents)
    end

    -- Perform an initial scan
    AutoFarmDirector.runScan("initial load")
end

function AutoFarmDirector:deleteMap()
    AutoFarmDirector.log("Unloading map")
    AutoFarmDirector.actionEvents = {}
end

function AutoFarmDirector.registerActionEvents(target, isActiveForInput, isActiveForInputIgnoreSelection)
    if g_inputBinding == nil then
        return
    end
    if isActiveForInputIgnoreSelection == false then
        return
    end

    local actions = {
        { name = InputAction.AFD_TOGGLE_ENABLED, cb = AutoFarmDirector.onToggleEnabled },
        { name = InputAction.AFD_TOGGLE_HUD,     cb = AutoFarmDirector.onToggleHud },
        { name = InputAction.AFD_FORCE_SCAN,     cb = AutoFarmDirector.onForceScan },
    }

    for _, a in ipairs(actions) do
        if a.name ~= nil then
            local _, eventId = g_inputBinding:registerActionEvent(a.name, AutoFarmDirector, a.cb, false, true, false, true)
            if eventId ~= nil then
                g_inputBinding:setActionEventTextVisibility(eventId, false)
            end
        end
    end
end

function AutoFarmDirector:onToggleEnabled()
    local newState = AFDConfig.toggle("enabled")
    local label = newState and "ON" or "OFF"
    AutoFarmDirector.log("Director toggled: " .. label)
    if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
        g_currentMission:showBlinkingWarning("Auto Farm Director: " .. label, 2000)
    end
    if newState then
        AutoFarmDirector.runScan("director enabled")
    end
end

function AutoFarmDirector:onToggleHud()
    local newState = AFDConfig.toggle("hudVisible")
    AutoFarmDirector.log("HUD visible: " .. tostring(newState))
end

function AutoFarmDirector:onForceScan()
    AutoFarmDirector.runScan("manual scan")
    if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
        local f = AFDFieldScanner.lastScan
        local v = AFDVehicleRegistry.lastScan
        g_currentMission:showBlinkingWarning(
            string.format("AFD Scan: %d fields, %d vehicles (%d idle)", f.totalOwned, v.total, v.idle),
            2500
        )
    end
end

function AutoFarmDirector.runScan(reason)
    local fScan = AFDFieldScanner.scan()
    local vScan = AFDVehicleRegistry.scan()

    if AFDConfig.get("debugLogging") then
        AutoFarmDirector.log(string.format(
            "Scan (%s) | Month: %s | Owned Fields: %d | Vehicles: %d (Tractors:%d Harv:%d Impl:%d Idle:%d Busy:%d)",
            tostring(reason),
            tostring(fScan.periodName),
            fScan.totalOwned,
            vScan.total,
            vScan.tractors,
            vScan.harvesters,
            vScan.implements,
            vScan.idle,
            vScan.active
        ))
    end
end

function AutoFarmDirector:update(dt)
    if g_currentMission == nil or g_currentMission.paused then
        return
    end

    local interval = AFDConfig.get("scanIntervalMs") or 5000
    AutoFarmDirector.scanTimer = AutoFarmDirector.scanTimer + dt
    if AutoFarmDirector.scanTimer >= interval then
        AutoFarmDirector.scanTimer = 0
        -- Always keep lightweight HUD counts fresh; Phase 2 will dispatch jobs here when enabled == true
        AutoFarmDirector.runScan("periodic")
    end
end

function AutoFarmDirector:draw()
    AFDDirectorHUD.draw()
end

addModEventListener(AutoFarmDirector)
