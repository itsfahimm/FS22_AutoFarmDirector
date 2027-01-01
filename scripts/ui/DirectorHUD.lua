-- AutoFarmDirector - Premium Compact Status HUD
-- Credit: XE Fahim JR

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
    local y = 0.435
    local lineH = 0.0185
    local textSize = 0.012
    local boxW = 0.275
    local boxH = 8.4 * lineH
    local bottomY = y - boxH + lineH * 1.35

    if drawFilledRect ~= nil then
        pcall(function()
            local accentR = enabled and 0.22 or 0.95
            local accentG = enabled and 0.92 or 0.35
            local accentB = enabled and 0.52 or 0.30
            drawFilledRect(x - 0.010, bottomY - 0.002, boxW + 0.004, boxH + 0.004, accentR, accentG, accentB, 0.72)
            drawFilledRect(x - 0.008, bottomY, boxW, boxH, 0.02, 0.04, 0.07, 0.86)
            drawFilledRect(x - 0.008, bottomY + boxH - 0.004, boxW, 0.004, accentR, accentG, accentB, 1.0)
        end)
    end

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)

    if enabled then
        setTextColor(0.32, 0.96, 0.56, 1.0)
        renderText(x, y, textSize + 0.002, "Auto Farm Director: ON  •  XE Fahim JR")
    else
        setTextColor(1.0, 0.45, 0.35, 1.0)
        renderText(x, y, textSize + 0.002, "Auto Farm Director: OFF  •  XE Fahim JR")
    end

    setTextBold(false)
    setTextColor(0.95, 0.95, 0.95, 0.95)

    local y1 = y - lineH
    local recCrop = AFDSeasonManager and AFDSeasonManager.getRecommendedCropName(fields.month or 0) or "N/A"
    renderText(x, y1, textSize, string.format("Month: %s (%s) | Fields: %d | Q:%d Act:%d", fields.periodName or "N/A", recCrop, fields.totalOwned or 0, pendingCount, lockedCount))

    local y2 = y1 - lineH
    renderText(x, y2, textSize, string.format("Vehicles: %d (Idle: %d | Busy: %d)", vehicles.total or 0, vehicles.idle or 0, vehicles.active or 0))

    local y3 = y2 - lineH
    if AFDSupplyManager ~= nil then
        local fullCount = #AFDSupplyManager.lastCheck.fullHarvesters
        if fullCount > 0 then
            setTextColor(1.0, 0.55, 0.25, 1.0)
        else
            setTextColor(0.85, 0.95, 0.85, 0.95)
        end
        renderText(x, y3, textSize - 0.0005, AFDSupplyManager.getStatusSummary())
    end

    local y4 = y3 - lineH
    if AFDFarmMonitor ~= nil then
        setTextColor(0.75, 0.92, 1.0, 0.95)
        renderText(x, y4, textSize - 0.0005, AFDFarmMonitor.summary)
    end

    local y5 = y4 - lineH
    if AFDSafetyGuard ~= nil then
        local sg = AFDSafetyGuard.stats
        if sg.stuck > 0 then setTextColor(1.0, 0.35, 0.35, 1.0)
        elseif sg.yielding > 0 then setTextColor(1.0, 0.85, 0.35, 1.0)
        else setTextColor(0.80, 0.90, 0.95, 0.90) end
        renderText(x, y5, textSize - 0.0005, "Safety: " .. AFDSafetyGuard.getStatusSummary())
    end

    local y6 = y5 - lineH
    setTextColor(0.95, 0.90, 0.55, 0.95)
    renderText(x, y6, textSize - 0.001, "Last: " .. tostring(lastAction))

    local y7 = y6 - lineH
    setTextColor(0.78, 0.84, 0.90, 0.90)
    renderText(x, y7, textSize - 0.0015, "[Alt+F] ON/OFF [Alt+M] Panel [Alt+R] Road [Alt+H] HUD")

    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
end
