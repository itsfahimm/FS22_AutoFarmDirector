-- AutoFarmDirector - In-Game Modular Settings Panel
-- Lets players toggle every automation module ON/OFF directly inside the game.
-- Open/Close: Left Alt + M | Navigate: Up/Down | Toggle: Enter

AFDSettingsPanel = {}
AFDSettingsPanel.isOpen = false
AFDSettingsPanel.selectedIndex = 1

AFDSettingsPanel.ITEMS = {
    { key = "enabled",          label = "Master Director (ON/OFF)" },
    { key = "autoHarvest",      label = "Auto Harvest" },
    { key = "autoCultivate",    label = "Auto Cultivate" },
    { key = "autoSeed",         label = "Auto Seed / Plant" },
    { key = "autoFertilize",    label = "Auto Fertilize" },
    { key = "autoWeed",         label = "Auto Weeding" },
    { key = "autoBale",         label = "Auto Baling (R/S Match)" },
    { key = "seasonalPlanting", label = "Seasonal Crop Selection" },
    { key = "autoRefill",       label = "Auto Supply Refill" },
    { key = "autoSell",         label = "Auto Sell Crops" },
    { key = "autoBuyVehicles",  label = "Auto Buy Vehicles" },
    { key = "autoBuyLand",      label = "Auto Buy Farmlands" },
    { key = "hudVisible",       label = "Show Status HUD" },
}

function AFDSettingsPanel.toggleOpen()
    AFDSettingsPanel.isOpen = not AFDSettingsPanel.isOpen
    AutoFarmDirector.log("Settings panel: " .. (AFDSettingsPanel.isOpen and "OPEN" or "CLOSED"))
end

function AFDSettingsPanel.moveSelection(delta)
    if not AFDSettingsPanel.isOpen then
        return
    end
    local count = #AFDSettingsPanel.ITEMS
    AFDSettingsPanel.selectedIndex = AFDSettingsPanel.selectedIndex + delta
    if AFDSettingsPanel.selectedIndex < 1 then
        AFDSettingsPanel.selectedIndex = count
    elseif AFDSettingsPanel.selectedIndex > count then
        AFDSettingsPanel.selectedIndex = 1
    end
end

function AFDSettingsPanel.toggleSelected()
    if not AFDSettingsPanel.isOpen then
        return
    end
    local item = AFDSettingsPanel.ITEMS[AFDSettingsPanel.selectedIndex]
    if item == nil then
        return
    end
    local newVal = AFDConfig.toggle(item.key)
    AutoFarmDirector.log(string.format("Module '%s' -> %s", item.key, tostring(newVal)))

    if item.key == "enabled" and newVal == true then
        AutoFarmDirector.runScan("enabled from settings")
        AFDAIDispatcher.tick(AFDFieldScanner.lastScan)
    end
end

function AFDSettingsPanel.mouseEvent(posX, posY, isDown, isUp, button)
    if not AFDSettingsPanel.isOpen or not isDown or button ~= Input.MOUSE_BUTTON_LEFT then
        return
    end
    if g_gui ~= nil and g_gui:getIsGuiVisible() then
        return
    end

    local x = 0.015
    local yTop = 0.44
    local lineH = 0.021
    local panelW = 0.255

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
    if not AFDSettingsPanel.isOpen then
        return
    end
    if g_currentMission == nil or g_gui == nil or g_gui:getIsGuiVisible() then
        return
    end

    local x = 0.015
    local yTop = 0.44
    local lineH = 0.021
    local textSize = 0.013

    -- Subtle dark translucent backdrop for crisp readability in bright daylight
    if drawFilledRect ~= nil then
        pcall(function()
            local totalH = (#AFDSettingsPanel.ITEMS + 2.4) * lineH
            drawFilledRect(x - 0.008, yTop - totalH + lineH, 0.255, totalH, 0.02, 0.04, 0.06, 0.78)
        end)
    end

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(0.35, 0.90, 1.0, 1.0)
    renderText(x, yTop, textSize + 0.002, "=== Auto Farm Director Settings ===")

    setTextBold(false)
    for i, item in ipairs(AFDSettingsPanel.ITEMS) do
        local y = yTop - (i * lineH)
        local isSelected = (i == AFDSettingsPanel.selectedIndex)
        local isOn = AFDConfig.get(item.key) == true

        local prefix = isSelected and "> " or "  "
        local statusText = isOn and "[ON]" or "[OFF]"

        if isSelected then
            setTextBold(true)
            setTextColor(1.0, 0.95, 0.45, 1.0)
        elseif isOn then
            setTextBold(false)
            setTextColor(0.45, 1.0, 0.55, 0.95)
        else
            setTextBold(false)
            setTextColor(0.85, 0.85, 0.85, 0.85)
        end

        renderText(x, y, textSize, string.format("%s%-24s %s", prefix, item.label, statusText))
    end

    local yFooter = yTop - ((#AFDSettingsPanel.ITEMS + 1) * lineH)
    setTextBold(false)
    setTextColor(0.75, 0.75, 0.75, 0.85)
    local nodeCount = AFDRoadNavigator and AFDRoadNavigator.getNodeCount() or 0
    local recLabel = (AFDRoadNavigator and AFDRoadNavigator.isRecording) and "REC:ON" or "REC:OFF"
    renderText(x, yFooter, textSize - 0.002, string.format("[Up/Down] Select [Enter] Toggle [Alt+R] %s (%d pts)", recLabel, nodeCount))

    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
end
