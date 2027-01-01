-- AutoFarmDirector - Supply & Harvest Logistics Manager (Phase 4)
-- Manages automatic helper supply refill settings and monitors harvester tank levels.

AFDSupplyManager = {}
AFDSupplyManager.alertedHarvesters = {} -- prevent alert spam per vehicle
AFDSupplyManager.lastCheck = {
    refillActive = false,
    fullHarvesters = {},
    lowFuelVehicles = 0,
}

local function applyHelperAutoBuy(enable)
    if g_currentMission == nil or g_currentMission.missionInfo == nil then
        return false
    end
    local info = g_currentMission.missionInfo
    local ok = pcall(function()
        if info.helperBuySeeds ~= nil then
            info.helperBuySeeds = enable
        end
        if info.helperBuyFertilizer ~= nil then
            info.helperBuyFertilizer = enable
        end
        if info.helperBuyFuel ~= nil then
            info.helperBuyFuel = enable
        end
    end)
    return ok
end

local function getCombineFillPercent(vehicle)
    if vehicle == nil or vehicle.spec_combine == nil then
        return 0
    end
    local maxPct = 0
    pcall(function()
        local spec = vehicle.spec_combine
        local fillUnitIndex = spec.fillUnitIndex
        if fillUnitIndex ~= nil and vehicle.getFillUnitFillLevelPercentage ~= nil then
            local pct = vehicle:getFillUnitFillLevelPercentage(fillUnitIndex) or 0
            maxPct = math.floor(pct * 100 + 0.5)
        end
    end)
    return maxPct
end

local function isVehicleLowFuel(vehicle)
    if vehicle == nil or vehicle.spec_motorized == nil then
        return false
    end
    local low = false
    pcall(function()
        if vehicle.getConsumerFillUnitIndex ~= nil and vehicle.getFillUnitFillLevelPercentage ~= nil then
            local idx = vehicle:getConsumerFillUnitIndex(FillType.DIESEL)
            if idx ~= nil then
                local pct = vehicle:getFillUnitFillLevelPercentage(idx) or 1
                if pct < 0.15 then
                    low = true
                end
            end
        end
    end)
    return low
end

function AFDSupplyManager.tick()
    local refillOn = AFDConfig.get("enabled") and AFDConfig.get("autoRefill")
    local result = {
        refillActive = refillOn,
        fullHarvesters = {},
        lowFuelVehicles = 0,
    }

    if refillOn then
        applyHelperAutoBuy(true)
    end

    if g_currentMission ~= nil and g_currentMission.vehicles ~= nil then
        local farmId = AFDFieldScanner.getPlayerFarmId()
        for _, v in ipairs(g_currentMission.vehicles) do
            local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
            if owner == farmId and not v.isDeleted then
                if v.spec_combine ~= nil then
                    local pct = getCombineFillPercent(v)
                    if pct >= 90 then
                        local name = v.getName ~= nil and v:getName() or "Harvester"
                        table.insert(result.fullHarvesters, { id = v.id, name = name, percent = pct })
                    end
                end
                if isVehicleLowFuel(v) then
                    result.lowFuelVehicles = result.lowFuelVehicles + 1
                end
            end
        end
    end

    -- One-shot alert per full harvester (clears once unloaded below 80%)
    local currentlyFullIds = {}
    for _, h in ipairs(result.fullHarvesters) do
        currentlyFullIds[h.id] = true
        if AFDConfig.get("enabled") and not AFDSupplyManager.alertedHarvesters[h.id] then
            AFDSupplyManager.alertedHarvesters[h.id] = true
            AutoFarmDirector.log(string.format("Harvester nearly/fully loaded: %s (%d%%)", h.name, h.percent))
            if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
                g_currentMission:showBlinkingWarning(
                    string.format("AFD: %s is %d%% full — unload needed!", h.name, h.percent),
                    3000
                )
            end
        end
    end
    for id in pairs(AFDSupplyManager.alertedHarvesters) do
        if not currentlyFullIds[id] then
            AFDSupplyManager.alertedHarvesters[id] = nil
        end
    end

    AFDSupplyManager.lastCheck = result
    return result
end

function AFDSupplyManager.getStatusSummary()
    local s = AFDSupplyManager.lastCheck
    local refillTxt = s.refillActive and "ON" or "OFF"
    return string.format("Refill: %s | Full Harv: %d | Low Fuel: %d", refillTxt, #s.fullHarvesters, s.lowFuelVehicles)
end
