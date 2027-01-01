-- AutoFarmDirector - Farm Health, Weather, Productions, Maintenance & Money Tool
-- Credit: XE Fahim JR

AFDFarmMonitor = {}
AFDFarmMonitor.checkTimer = 0
AFDFarmMonitor.CHECK_INTERVAL_MS = 15000
AFDFarmMonitor.alertedDamage = {}
AFDFarmMonitor.alertedWeather = false
AFDFarmMonitor.summary = "OK"

function AFDFarmMonitor.reset()
    AFDFarmMonitor.alertedDamage = {}
    AFDFarmMonitor.alertedWeather = false
    AFDFarmMonitor.summary = "OK"
end

-- Money Tool (add cash or set unlimited)
function AFDFarmMonitor.addCash(amount)
    if g_currentMission == nil or g_currentMission.addMoney == nil then
        return false
    end
    local farmId = AFDFieldScanner.getPlayerFarmId()
    local ok = pcall(function()
        g_currentMission:addMoney(amount, farmId, MoneyType and MoneyType.OTHER or nil, true)
    end)
    if ok then
        local msg = string.format("Added €%d to farm balance", math.floor(amount))
        AutoFarmDirector.log(msg)
        if g_currentMission.showBlinkingWarning ~= nil then
            g_currentMission:showBlinkingWarning("AFD: " .. msg, 2500)
        end
    end
    return ok
end

function AFDFarmMonitor.setUnlimitedCash()
    if g_farmManager == nil then return false end
    local farmId = AFDFieldScanner.getPlayerFarmId()
    local farm = g_farmManager:getFarmById(farmId)
    if farm == nil then return false end
    local target = 999999999
    local diff = target - (farm.money or 0)
    if diff > 0 then
        return AFDFarmMonitor.addCash(diff)
    end
    return true
end

function AFDFarmMonitor.suggestUnlimitedCash(reasonText)
    if AFDConfig.get("mode_moneySuggest") == "OFF" or AFDApprovalPopup == nil then
        return
    end
    if AFDConfig.get("mode_moneySuggest") == "AUTO" then
        AFDFarmMonitor.setUnlimitedCash()
        return
    end
    AFDApprovalPopup.enqueue(
        "Low Cash — Top Up Balance?",
        reasonText or "Set farm balance to Unlimited (€999,999,999)?",
        function() AFDFarmMonitor.setUnlimitedCash() end,
        nil,
        "low_cash_unlimited"
    )
end

-- Check vehicle maintenance / wear
local function checkMaintenance(farmId)
    local mode = AFDConfig.get("mode_repairVehicles") or "ASK"
    if mode == "OFF" or g_currentMission == nil or g_currentMission.vehicles == nil then
        return 0
    end

    local damagedCount = 0
    for _, v in ipairs(g_currentMission.vehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        if owner == farmId and not v.isDeleted and v.getDamageAmount ~= nil then
            local dmg = 0
            pcall(function() dmg = v:getDamageAmount() or 0 end)
            if dmg >= 0.40 then
                damagedCount = damagedCount + 1
                local vName = v.getName ~= nil and v:getName() or "Vehicle"
                if mode == "AUTO" then
                    pcall(function()
                        if v.repairVehicle ~= nil then v:repairVehicle() end
                    end)
                    AutoFarmDirector.log("Auto-repaired: " .. vName)
                elseif mode == "ASK" and not AFDFarmMonitor.alertedDamage[v.id] and AFDApprovalPopup ~= nil then
                    AFDFarmMonitor.alertedDamage[v.id] = true
                    AFDApprovalPopup.enqueue(
                        "Repair Vehicle?",
                        string.format("%s damage is %d%% — repair now?", vName, math.floor(dmg * 100)),
                        function()
                            pcall(function()
                                if v.repairVehicle ~= nil then v:repairVehicle() end
                            end)
                            AFDFarmMonitor.alertedDamage[v.id] = nil
                        end,
                        nil,
                        "repair_" .. tostring(v.id)
                    )
                end
            else
                AFDFarmMonitor.alertedDamage[v.id] = nil
            end
        end
    end
    return damagedCount
end

-- Check upcoming rain/snow while crops are ready to harvest
local function checkWeatherPanic()
    if g_currentMission == nil or g_currentMission.environment == nil then
        return false
    end
    local isRaining = false
    pcall(function()
        local w = g_currentMission.environment.weather
        if w ~= nil and w.getIsRaining ~= nil then
            isRaining = w:getIsRaining() and true or false
        end
    end)

    local harvestCount = 0
    for _, f in ipairs(AFDFieldScanner.lastScan.fields or {}) do
        if f.readyToHarvest then
            harvestCount = harvestCount + 1
        end
    end

    if isRaining and harvestCount > 0 and not AFDFarmMonitor.alertedWeather then
        AFDFarmMonitor.alertedWeather = true
        AutoFarmDirector.log(string.format("Weather alert: rain with %d fields ready to harvest!", harvestCount))
        if g_currentMission.showBlinkingWarning ~= nil then
            g_currentMission:showBlinkingWarning(
                string.format("AFD: Rain active — %d field(s) ready to harvest!", harvestCount),
                3000
            )
        end
    elseif not isRaining then
        AFDFarmMonitor.alertedWeather = false
    end
    return isRaining
end

-- Count owned animal barns & production points
local function countPlaceables(farmId)
    local barns = 0
    local prods = 0
    pcall(function()
        if g_currentMission ~= nil and g_currentMission.husbandrySystem ~= nil then
            local list = g_currentMission.husbandrySystem:getPlaceablesByFarm(farmId) or {}
            barns = #list
        end
        if g_currentMission ~= nil and g_currentMission.productionChainManager ~= nil then
            local list = g_currentMission.productionChainManager:getProductionPointsForFarmId(farmId) or {}
            prods = #list
        end
    end)
    return barns, prods
end

function AFDFarmMonitor.tick(dt)
    AFDFarmMonitor.checkTimer = AFDFarmMonitor.checkTimer + (dt or 0)
    if AFDFarmMonitor.checkTimer < AFDFarmMonitor.CHECK_INTERVAL_MS then
        return
    end
    AFDFarmMonitor.checkTimer = 0

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local damaged = checkMaintenance(farmId)
    local raining = checkWeatherPanic()
    local barns, prods = countPlaceables(farmId)

    local wx = raining and "RAIN" or "CLEAR"
    AFDFarmMonitor.summary = string.format("Wx:%s | Dmg:%d | Barn:%d | Fac:%d", wx, damaged, barns, prods)
end
