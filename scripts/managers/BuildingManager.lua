-- AutoFarmDirector - Smart Building & Expansion Advisor
-- Credit: XE Fahim JR
-- Supports 3 modes: OFF / ASK (Popup Recommendation) / AUTO

AFDBuildingManager = {}
AFDBuildingManager.checked = false
AFDBuildingManager.lastNote = "Idle"

local function countOwnedPlaceables(farmId)
    local hasSilo = false
    local hasShed = false
    pcall(function()
        if g_currentMission ~= nil and g_currentMission.placeableSystem ~= nil then
            local placeables = g_currentMission.placeableSystem.placeables or {}
            for _, p in ipairs(placeables) do
                local owner = p.getOwnerFarmId ~= nil and p:getOwnerFarmId() or 0
                if owner == farmId then
                    local name = string.lower(tostring(p.configFileName or p.typeName or ""))
                    if string.find(name, "silo") then hasSilo = true end
                    if string.find(name, "shed") or string.find(name, "garage") or string.find(name, "barn") then
                        hasShed = true
                    end
                end
            end
        end
    end)
    return hasSilo, hasShed
end

function AFDBuildingManager.reset()
    AFDBuildingManager.checked = false
    AFDBuildingManager.lastNote = "Idle"
end

function AFDBuildingManager.tick()
    local mode = AFDConfig.get("mode_buyBuildings") or "OFF"
    if mode == "OFF" or not AFDConfig.get("enabled") then
        return
    end
    if AFDBuildingManager.checked then
        return
    end
    AFDBuildingManager.checked = true

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local hasSilo, hasShed = countOwnedPlaceables(farmId)

    if not hasSilo then
        AFDBuildingManager.lastNote = "Recommend: Grain Silo"
        if mode == "ASK" and AFDApprovalPopup ~= nil then
            AFDApprovalPopup.enqueue(
                "Build Recommended: Grain Silo",
                "No silo detected — open Construction (Shift+P) to place one?",
                function()
                    if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
                        g_currentMission:showBlinkingWarning("AFD: Press Shift+P -> Buildings -> Silos to place your Silo!", 3500)
                    end
                end,
                nil,
                "recommend_silo"
            )
        end
    elseif not hasShed then
        AFDBuildingManager.lastNote = "Recommend: Garage / Shed"
        if mode == "ASK" and AFDApprovalPopup ~= nil then
            AFDApprovalPopup.enqueue(
                "Build Recommended: Shed / Garage",
                "Add a shed to park your growing fleet (Shift+P)?",
                function()
                    if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
                        g_currentMission:showBlinkingWarning("AFD: Press Shift+P -> Buildings -> Sheds to place one!", 3500)
                    end
                end,
                nil,
                "recommend_shed"
            )
        end
    else
        AFDBuildingManager.lastNote = "Farm structures OK"
    end
end
