-- AutoFarmDirector - Main Entry Point (Phase 5 & 6 dev build)
-- Autonomous, modular AI Farm Director for Farming Simulator 22.

AutoFarmDirector = {}
AutoFarmDirector.name = "FS22_AutoFarmDirector"
AutoFarmDirector.version = "0.4.0.0"
AutoFarmDirector.scanTimer = 0
AutoFarmDirector.actionEvents = {}

function AutoFarmDirector.log(msg)
    print(string.format("[AutoFarmDirector] %s", tostring(msg)))
end

function AutoFarmDirector:loadMap(name)
    AutoFarmDirector.log(string.format("Loaded v%s on map '%s'", AutoFarmDirector.version, tostring(name)))
    AFDConfig.reset()
    AFDTaskQueue.clear()
    if AFDCourseGen ~= nil then
        AFDCourseGen.clearCache()
    end
    if AFDWaypointDriver ~= nil then
        AFDWaypointDriver.clear()
    end
    if AFDUnloadDispatcher ~= nil then
        AFDUnloadDispatcher.clear()
    end
    if AFDApprovalPopup ~= nil then
        AFDApprovalPopup.clear()
    end
    if AFDFarmMonitor ~= nil then
        AFDFarmMonitor.reset()
    end
    if AFDSeasonalOpsManager ~= nil then
        AFDSeasonalOpsManager.reset()
    end
    if AFDBuildingManager ~= nil then
        AFDBuildingManager.reset()
    end
    if AFDRoadNavigator ~= nil then
        AFDRoadNavigator.clearGraph()
    end
    if AFDSafetyGuard ~= nil then
        AFDSafetyGuard.reset()
    end

    if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil then
        local dir = g_currentMission.missionInfo.savegameDirectory
        AFDConfig.loadFromSavegame(dir)
        if AFDStatePersistence ~= nil then
            AFDStatePersistence.load(dir)
        end
    end

    -- Hook action event registration once (prevents duplicate toggle firing on savegame reload)
    if not AutoFarmDirector.inputHooked then
        if Player ~= nil and Player.registerActionEvents ~= nil then
            Player.registerActionEvents = Utils.appendedFunction(Player.registerActionEvents, AutoFarmDirector.registerActionEvents)
        end
        if Enterable ~= nil and Enterable.onRegisterActionEvents ~= nil then
            Enterable.onRegisterActionEvents = Utils.appendedFunction(Enterable.onRegisterActionEvents, AutoFarmDirector.registerActionEvents)
        end
        AutoFarmDirector.inputHooked = true
    end

    -- Hook savegame persistence (Phase 6)
    if FSBaseMission ~= nil and FSBaseMission.saveSavegame ~= nil and not AutoFarmDirector.saveHooked then
        FSBaseMission.saveSavegame = Utils.appendedFunction(FSBaseMission.saveSavegame, AutoFarmDirector.onSaveSavegame)
        AutoFarmDirector.saveHooked = true
    end

    -- Perform an initial scan
    AutoFarmDirector.runScan("initial load")
end

function AutoFarmDirector.onSaveSavegame()
    if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil then
        local dir = g_currentMission.missionInfo.savegameDirectory
        if dir ~= nil then
            AFDConfig.saveToSavegame(dir)
            if AFDStatePersistence ~= nil then
                AFDStatePersistence.save(dir)
            end
            AutoFarmDirector.log("Saved settings and state to " .. tostring(dir))
        end
    end
end

function AutoFarmDirector:deleteMap()
    AutoFarmDirector.log("Unloading map")
    AFDTaskQueue.clear()
    if AFDCourseGen ~= nil then
        AFDCourseGen.clearCache()
    end
    if AFDWaypointDriver ~= nil then
        AFDWaypointDriver.clear()
    end
    if AFDUnloadDispatcher ~= nil then
        AFDUnloadDispatcher.clear()
    end
    if AFDApprovalPopup ~= nil then
        AFDApprovalPopup.clear()
    end
    if AFDFarmMonitor ~= nil then
        AFDFarmMonitor.reset()
    end
    if AFDSeasonalOpsManager ~= nil then
        AFDSeasonalOpsManager.reset()
    end
    if AFDBuildingManager ~= nil then
        AFDBuildingManager.reset()
    end
    if AFDRoadNavigator ~= nil then
        AFDRoadNavigator.clearGraph()
    end
    if AFDSafetyGuard ~= nil then
        AFDSafetyGuard.reset()
    end
    AFDSettingsPanel.isOpen = false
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
        { name = InputAction.AFD_TOGGLE_ENABLED,  cb = AutoFarmDirector.onToggleEnabled },
        { name = InputAction.AFD_TOGGLE_HUD,      cb = AutoFarmDirector.onToggleHud },
        { name = InputAction.AFD_FORCE_SCAN,      cb = AutoFarmDirector.onForceScan },
        { name = InputAction.AFD_TOGGLE_SETTINGS, cb = AutoFarmDirector.onToggleSettings },
        { name = InputAction.AFD_TOGGLE_ROAD_REC, cb = AutoFarmDirector.onToggleRoadRec },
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

function AutoFarmDirector:keyEvent(unicode, sym, modifier, isDown)
    if not isDown then
        return
    end
    if g_gui ~= nil and g_gui:getIsGuiVisible() then
        return
    end

    -- Priority 1: Approval Popup [Y] / [N]
    if AFDApprovalPopup ~= nil and AFDApprovalPopup.keyEvent(sym, isDown) then
        return
    end

    if not AFDSettingsPanel.isOpen then
        return
    end

    if sym == Input.KEY_up then
        AFDSettingsPanel.moveSelection(-1)
    elseif sym == Input.KEY_down then
        AFDSettingsPanel.moveSelection(1)
    elseif sym == Input.KEY_return then
        AFDSettingsPanel.toggleSelected()
    end
end

function AutoFarmDirector:mouseEvent(posX, posY, isDown, isUp, button)
    if AFDApprovalPopup ~= nil and AFDApprovalPopup.mouseEvent(posX, posY, isDown, button) then
        return
    end
    if AFDSettingsPanel ~= nil then
        AFDSettingsPanel.mouseEvent(posX, posY, isDown, isUp, button)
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
        AFDAIDispatcher.tick(AFDFieldScanner.lastScan)
    end
end

function AutoFarmDirector:onToggleHud()
    local newState = AFDConfig.toggle("hudVisible")
    AutoFarmDirector.log("HUD visible: " .. tostring(newState))
end

function AutoFarmDirector:onToggleSettings()
    AFDSettingsPanel.toggleOpen()
end

function AutoFarmDirector:onToggleRoadRec()
    if AFDRoadNavigator ~= nil then
        AFDRoadNavigator.toggleRecording()
    end
end

function AutoFarmDirector:onForceScan()
    AutoFarmDirector.runScan("manual scan")
    if AFDConfig.get("enabled") then
        AFDAIDispatcher.tick(AFDFieldScanner.lastScan, true)
    end
    if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
        local f = AFDFieldScanner.lastScan
        local v = AFDVehicleRegistry.lastScan
        local q = AFDTaskQueue.getPendingCount()
        g_currentMission:showBlinkingWarning(
            string.format("AFD Scan: %d fields | %d tasks | %d idle vehicles", f.totalOwned, q, v.idle),
            2500
        )
    end
end

function AutoFarmDirector.runScan(reason)
    local fScan = AFDFieldScanner.scan()
    local vScan = AFDVehicleRegistry.scan()
    local pending = AFDTaskQueue.rebuild(fScan)
    if AFDSupplyManager ~= nil then
        AFDSupplyManager.tick()
    end
    if AFDUnloadDispatcher ~= nil then
        AFDUnloadDispatcher.tick()
    end
    if AFDBaleManager ~= nil then
        AFDBaleManager.tick()
    end
    if AFDBuildingManager ~= nil then
        AFDBuildingManager.tick()
    end

    if AFDConfig.get("debugLogging") then
        AutoFarmDirector.log(string.format(
            "Scan (%s) | Month: %s | Owned Fields: %d | Pending Tasks: %d | Active Locks: %d | Vehicles: %d (Idle:%d Busy:%d)",
            tostring(reason),
            tostring(fScan.periodName),
            fScan.totalOwned,
            #pending,
            AFDTaskQueue.getActiveLockCount(),
            vScan.total,
            vScan.idle,
            vScan.active
        ))
        if tostring(reason) == "manual scan" or tostring(reason) == "initial load" then
            for _, fi in ipairs(fScan.fields or {}) do
                AutoFarmDirector.log(string.format(
                    "  Field #%d | status=%s | fruit=%s (g=%d) | ground=%d | spray=%d | weed=%d",
                    fi.fieldId, tostring(fi.status), tostring(fi.fruitName),
                    fi.growthState, fi.groundType or 0, fi.sprayLevel or 0, fi.weedState or 0
                ))
            end
        end
    end
end

function AutoFarmDirector:update(dt)
    if g_currentMission == nil or g_currentMission.paused then
        return
    end

    if AFDRoadNavigator ~= nil and AFDRoadNavigator.isRecording then
        AFDRoadNavigator.updateRecording()
    end

    if AFDWaypointDriver ~= nil and AFDConfig.get("enabled") then
        AFDWaypointDriver.update(dt)
    end

    if AFDSafetyGuard ~= nil and AFDConfig.get("enabled") then
        AFDSafetyGuard.tick(dt)
    end

    if AFDEconomyManager ~= nil then
        AFDEconomyManager.tick(dt)
    end
    if AFDFarmMonitor ~= nil then
        AFDFarmMonitor.tick(dt)
    end
    if AFDSeasonalOpsManager ~= nil then
        AFDSeasonalOpsManager.tick(dt)
    end

    local interval = AFDConfig.get("scanIntervalMs") or 5000
    AutoFarmDirector.scanTimer = AutoFarmDirector.scanTimer + dt
    if AutoFarmDirector.scanTimer >= interval then
        AutoFarmDirector.scanTimer = 0
        AutoFarmDirector.runScan("periodic")
        if AFDConfig.get("enabled") then
            AFDAIDispatcher.tick(AFDFieldScanner.lastScan, true)
        end
    end
end

function AutoFarmDirector:draw()
    AFDDirectorHUD.draw()
    AFDSettingsPanel.draw()
    if AFDApprovalPopup ~= nil then
        AFDApprovalPopup.draw()
    end
end

addModEventListener(AutoFarmDirector)
