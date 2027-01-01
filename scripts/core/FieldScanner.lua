-- AutoFarmDirector - Field Scanner
-- Scans all fields owned by the player's farm and classifies their current state.

AFDFieldScanner = {}
AFDFieldScanner.lastScan = {
    month = 0,
    periodName = "N/A",
    totalOwned = 0,
    fields = {},
}

local PERIOD_NAMES = {
    [1] = "Mar", [2] = "Apr", [3] = "May", [4] = "Jun",
    [5] = "Jul", [6] = "Aug", [7] = "Sep", [8] = "Oct",
    [9] = "Nov", [10] = "Dec", [11] = "Jan", [12] = "Feb",
}

function AFDFieldScanner.getCurrentPeriodInfo()
    local env = g_currentMission and g_currentMission.environment
    if env == nil then
        return 0, "N/A"
    end
    local period = env.currentPeriod or 0
    return period, PERIOD_NAMES[period] or tostring(period)
end

function AFDFieldScanner.getPlayerFarmId()
    if g_currentMission ~= nil and g_currentMission.getFarmId ~= nil then
        return g_currentMission:getFarmId() or 1
    end
    return 1
end

function AFDFieldScanner.scan()
    local period, periodName = AFDFieldScanner.getCurrentPeriodInfo()
    local result = {
        month = period,
        periodName = periodName,
        totalOwned = 0,
        fields = {},
    }

    if g_fieldManager == nil or g_farmlandManager == nil then
        AFDFieldScanner.lastScan = result
        return result
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local allFields = g_fieldManager:getFields() or {}

    for _, field in ipairs(allFields) do
        local farmlandId = field.farmland and field.farmland.id or nil
        if farmlandId ~= nil then
            local ownerFarmId = g_farmlandManager:getFarmlandOwner(farmlandId)
            if ownerFarmId == farmId then
                local posX = field.posX or 0
                local posZ = field.posZ or 0
                local info = {
                    fieldId = field.fieldId or 0,
                    farmlandId = farmlandId,
                    areaHa = field.fieldArea or 0,
                    posX = posX,
                    posZ = posZ,
                    fruitName = "NONE",
                    growthState = 0,
                    readyToHarvest = false,
                    needsCultivation = false,
                    sprayLevel = 0,
                    weedState = 0,
                    status = "IDLE",
                }

                -- Sample center point safely via FS22 density helpers if available
                local ok = pcall(function()
                    local data = FSDensityMapUtil.getFieldDataAtWorldPosition(posX, 0, posZ)
                    if data ~= nil then
                        info.growthState = data.fruitGrowthState or 0
                        info.sprayLevel = data.sprayLevel or 0
                        info.weedState = data.weedState or 0
                        if data.fruitType ~= nil and g_fruitTypeManager ~= nil then
                            local ft = g_fruitTypeManager:getFruitTypeByIndex(data.fruitType)
                            if ft ~= nil then
                                info.fruitName = ft.name or "UNKNOWN"
                                if ft.minHarvestingGrowthState ~= nil and info.growthState >= ft.minHarvestingGrowthState and info.growthState <= (ft.maxHarvestingGrowthState or ft.minHarvestingGrowthState) then
                                    info.readyToHarvest = true
                                end
                            end
                        end
                    end
                end)

                if not ok then
                    info.status = "SCAN_FALLBACK"
                elseif info.readyToHarvest then
                    info.status = "HARVEST"
                elseif info.fruitName ~= "NONE" and info.growthState > 0 then
                    info.status = "GROWING"
                else
                    info.status = "EMPTY"
                end

                table.insert(result.fields, info)
                result.totalOwned = result.totalOwned + 1
            end
        end
    end

    AFDFieldScanner.lastScan = result
    return result
end
