-- AutoFarmDirector - Premium Branded Settings Panel UI
-- Credit: XE Fahim JR
-- Open/Close: Left Alt + M | Navigate: Up/Down | Toggle/Action: Enter or Mouse Click

AFDSettingsPanel = {}
AFDSettingsPanel.isOpen = false
AFDSettingsPanel.selectedIndex = 1

AFDSettingsPanel.ITEMS = {
    { kind = "bool",   key = "enabled",             label = "Master Director" },
    { kind = "bool",   key = "autoHarvest",         label = "Auto Harvest" },
    { kind = "bool",   key = "autoCultivate",       label = "Auto Cultivate" },
    { kind = "bool",   key = "autoSeed",            label = "Auto Seed / Plant" },
    { kind = "bool",   key = "autoFertilize",       label = "Auto Fertilize" },
    { kind = "bool",   key = "autoWeed",            label = "Auto Weeding" },
    { kind = "bool",   key = "autoBale",            label = "Auto Baling (R/S)" },
    { kind = "bool",   key = "seasonalPlanting",    label = "Seasonal Crop Plan" },
    { kind = "bool",   key = "autoNightLights",     label = "Auto Night Lights" },
    { kind = "mode",   key = "mode_buyLand",        label = "Buy Farmland" },
    { kind = "mode",   key = "mode_buyVehicles",    label = "Buy Vehicles" },
    { kind = "mode",   key = "mode_buyBuildings",   label = "Build Structures" },
    { kind = "mode",   key = "mode_sellCrops",      label = "Sell Crops" },
    { kind = "mode",   key = "mode_repairVehicles", label = "Repair Vehicles" },
    { kind = "mode",   key = "mode_moneySuggest",   label = "Low-Cash Suggest" },
    { kind = "mode",   key = "mode_seasonalOps",    label = "Winter/Soil/Care" },
    { kind = "action", action = "cash100k",         label = "Money: +100,000" },
    { kind = "action", action = "cash1m",           label = "Money: +1,000,000" },
    { kind = "action", action = "cashMax",          label = "Money: UNLIMITED" },
    { kind = "bool",   key = "hudVisible",          label = "Show Status HUD" },
}

function AFDSettingsPanel.toggleOpen()
    AFDSettingsPanel.isOpen = not AFDSettingsPanel.isOpen
    AutoFarmDirector.log("Settings panel: " .. (AFDSettingsPanel.isOpen and "OPEN" or "CLOSED"))
end

function AFDSettingsPanel.moveSelection(delta)
    if not AFDSettingsPanel.isOpen then return end
    local count = #AFDSettingsPanel.ITEMS
    AFDSettingsPanel.selectedIndex = AFDSettingsPanel.selectedIndex + delta
    if AFDSettingsPanel.selectedIndex < 1 then
        AFDSettingsPanel.selectedIndex = count
    elseif AFDSettingsPanel.selectedIndex > count then
        AFDSettingsPanel.selectedIndex = 1
    end
end

function AFDSettingsPanel.toggleSelected()
    if not AFDSettingsPanel.isOpen then return end
    local item = AFDSettingsPanel.ITEMS[AFDSettingsPanel.selectedIndex]
    if item == nil then return end

    if item.kind == "action" then
        if item.action == "cash100k" and AFDFarmMonitor ~= nil then
            AFDFarmMonitor.addCash(100000)
        elseif item.action == "cash1m" and AFDFarmMonitor ~= nil then
            AFDFarmMonitor.addCash(1000000)
        elseif item.action == "cashMax" and AFDFarmMonitor ~= nil then
            AFDFarmMonitor.setUnlimitedCash()
        end
        return
    end

    local newVal = AFDConfig.toggle(item.key)
    AutoFarmDirector.log(string.format("Setting '%s' -> %s", item.key, tostring(newVal)))

    if item.key == "enabled" and newVal == true then
        AutoFarmDirector.runScan("enabled from settings")
        AFDAIDispatcher.tick(AFDFieldScanner.lastScan, true)
    end
end

function AFDSettingsPanel.mouseEvent(posX, posY, isDown, isUp, button)
    if not AFDSettingsPanel.isOpen or not isDown or button ~= Input.MOUSE_BUTTON_LEFT then
        return
    end
    if g_gui ~= nil and g_gui:getIsGuiVisible() then
        return
    end

    local x = 0.315
    local yTop = 0.56
    local lineH = 0.0205
    local panelW = 0.275

    if posX >= (x - 0.008) and posX <= (x + panelW) then
        for i = 1, #AFDSettingsPanel.ITEMS do
            local rowY = yTop - (i * lineH)
            if posY >= (rowY - lineH * 0.35) and posY <= (rowY + lineH * 0.85) then
                AFDSettingsPanel.selectedIndex = i
                AFDSettingsPanel.toggleSelected()
                return
            end
        end
    end
end

function AFDSettingsPanel.draw()
    if not AFDSettingsPanel.isOpen then return end
    if g_currentMission == nil or g_gui == nil or g_gui:getIsGuiVisible() then
        return
    end

    local x = 0.315
    local yTop = 0.56
    local lineH = 0.0205
    local textSize = 0.0125
    local panelW = 0.275
    local totalH = (#AFDSettingsPanel.ITEMS + 3.2) * lineH
    local bottomY = yTop - totalH + lineH * 1.4

    if drawFilledRect ~= nil then
        pcall(function()
            -- Outer emerald border
            drawFilledRect(x - 0.010, bottomY - 0.002, panelW + 0.004, totalH + 0.004, 0.16, 0.78, 0.44, 0.75)
            -- Dark premium backdrop
            drawFilledRect(x - 0.008, bottomY, panelW, totalH, 0.02, 0.04, 0.07, 0.90)
            -- Header accent strip
            drawFilledRect(x - 0.008, bottomY + totalH - 0.005, panelW, 0.005, 0.22, 0.92, 0.52, 1.0)
        end)
    end

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(0.32, 0.96, 0.56, 1.0)
    renderText(x, yTop + 0.005, textSize + 0.002, "AUTO FARM DIRECTOR  •  XE Fahim JR")

    setTextBold(false)
    for i, item in ipairs(AFDSettingsPanel.ITEMS) do
        local y = yTop - (i * lineH)
        local isSelected = (i == AFDSettingsPanel.selectedIndex)
        local prefix = isSelected and "> " or "  "
        local badge = ""

        if item.kind == "action" then
            badge = "[RUN]"
            if isSelected then setTextColor(1.0, 0.95, 0.45, 1.0)
            else setTextColor(0.45, 0.85, 1.0, 0.95) end
        elseif item.kind == "mode" then
            local m = AFDConfig.get(item.key) or "OFF"
            badge = "[" .. m .. "]"
            if isSelected then setTextColor(1.0, 0.95, 0.45, 1.0)
            elseif m == "AUTO" then setTextColor(0.38, 1.0, 0.52, 1.0)
            elseif m == "ASK" then setTextColor(1.0, 0.82, 0.30, 1.0)
            else setTextColor(0.70, 0.70, 0.70, 0.85) end
        else
            local isOn = AFDConfig.get(item.key) == true
            badge = isOn and "[ON]" or "[OFF]"
            if isSelected then setTextColor(1.0, 0.95, 0.45, 1.0)
            elseif isOn then setTextColor(0.42, 1.0, 0.54, 0.95)
            else setTextColor(0.75, 0.75, 0.75, 0.80) end
        end

        setTextBold(isSelected)
        renderText(x, y, textSize, string.format("%s%-21s %s", prefix, item.label, badge))
    end

    local yFooter = yTop - ((#AFDSettingsPanel.ITEMS + 1.05) * lineH)
    setTextBold(false)
    setTextColor(0.75, 0.82, 0.88, 0.90)
    local nodeCount = AFDRoadNavigator and AFDRoadNavigator.getNodeCount() or 0
    local recLabel = (AFDRoadNavigator and AFDRoadNavigator.isRecording) and "REC:ON" or "REC:OFF"
    renderText(x, yFooter, textSize - 0.002, string.format("[Up/Dn+Enter / Click]  [Alt+R] %s (%d)", recLabel, nodeCount))

    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
end
