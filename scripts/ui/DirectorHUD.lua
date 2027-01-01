-- AutoFarmDirector - Minimal On-Screen Status HUD
-- Compact overlay showing ON/OFF state, active modules, tasks, and vehicle summary.

AFDDirectorHUD = {}

function AFDDirectorHUD.draw()
    if not AFDConfig.get("hudVisible") then
        return
    end
    if g_currentMission == nil or g_gui == nil then
        return
    end
    if g_gui:getIsGuiVisible() then
        return
    end

    local enabled = AFDConfig.get("enabled")
    local fields = AFDFieldScanner.lastScan
    local vehicles = AFDVehicleRegistry.lastScan
    local pendingCount = AFDTaskQueue and AFDTaskQueue.getPendingCount() or 0
    local lockedCount = AFDTaskQueue and AFDTaskQueue.getActiveLockCount() or 0
    local lastAction = AFDAIDispatcher and AFDAIDispatcher.lastActionText or "Waiting"

    local x = 0.015
    local y = 0.58
    local lineH = 0.019
    local textSize = 0.013

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)

    -- Header
    if enabled then
        setTextColor(0.35, 1.0, 0.45, 1.0)
        renderText(x, y, textSize + 0.002, "Auto Farm Director: ON")
    else
        setTextColor(1.0, 0.45, 0.35, 1.0)
        renderText(x, y, textSize + 0.002, "Auto Farm Director: OFF")
    end

    setTextBold(false)
    setTextColor(0.95, 0.95, 0.95, 0.95)

    local y1 = y - lineH
    local recCrop = AFDSeasonManager and AFDSeasonManager.getRecommendedCropName(fields.month or 0) or "N/A"
    renderText(x, y1, textSize, string.format("Month: %s (Crop: %s) | Fields: %d | Q: %d | Active: %d", fields.periodName or "N/A", recCrop, fields.totalOwned or 0, pendingCount, lockedCount))

    local y2 = y1 - lineH
    renderText(x, y2, textSize, string.format("Vehicles: %d total (Idle: %d | Busy: %d)", vehicles.total or 0, vehicles.idle or 0, vehicles.active or 0))

    local y3 = y2 - lineH
    if AFDSupplyManager ~= nil then
        local fullCount = #AFDSupplyManager.lastCheck.fullHarvesters
        if fullCount > 0 then
            setTextColor(1.0, 0.55, 0.25, 1.0)
        else
            setTextColor(0.85, 0.95, 0.85, 0.95)
        end
        renderText(x, y3, textSize - 0.001, AFDSupplyManager.getStatusSummary())
    end

    local y4 = y3 - lineH
    if AFDSafetyGuard ~= nil then
        local sg = AFDSafetyGuard.stats
        if sg.stuck > 0 then
            setTextColor(1.0, 0.35, 0.35, 1.0)
        elseif sg.yielding > 0 then
            setTextColor(1.0, 0.85, 0.35, 1.0)
        else
            setTextColor(0.80, 0.90, 0.95, 0.90)
        end
        renderText(x, y4, textSize - 0.001, "Safety: " .. AFDSafetyGuard.getStatusSummary())
    end

    local y5 = y4 - lineH
    setTextColor(0.95, 0.90, 0.55, 0.95)
    renderText(x, y5, textSize - 0.001, "Last: " .. tostring(lastAction))

    local y6 = y5 - lineH
    local modules = AFDConfig.getActiveModulesSummary()
    if modules == "" then
        modules = "None"
    end
    setTextColor(0.75, 0.90, 1.0, 0.95)
    renderText(x, y6, textSize - 0.001, "Modules: " .. modules)

    local y7 = y6 - lineH
    setTextColor(0.80, 0.80, 0.80, 0.80)
    renderText(x, y7, textSize - 0.002, "[Alt+F] ON/OFF  [Alt+M] Settings  [Alt+H] HUD  [Alt+S] Scan")

    -- Reset text state
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
end
