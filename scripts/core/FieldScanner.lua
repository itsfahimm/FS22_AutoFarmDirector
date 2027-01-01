-- AutoFarmDirector - Field Scanner (5-point sampling + groundType detection)
-- Scans all fields owned by the player's farm and classifies their true state.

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

local function isGroundCultivated(groundType)
    if groundType == nil then return false end
    if FieldGroundType ~= nil then
        return groundType == FieldGroundType.CULTIVATED
            or groundType == FieldGroundType.PLOWED
            or groundType == FieldGroundType.SEEDBED
            or groundType == FieldGroundType.ROLLED_SEEDBED
    end
    return false
end

local function isGroundHarvestedOrBare(groundType)
    if groundType == nil then return true end
    if FieldGroundType ~= nil then
        return groundType == FieldGroundType.HARVEST_READY
            or groundType == FieldGroundType.HARVEST_READY_OTHER
            or groundType == FieldGroundType.STUBBLE_TILLAGE
            or groundType == FieldGroundType.NONE
    end
    return false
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
                local areaHa = field.fieldArea or 0
                local offset = math.min(math.max(math.sqrt(math.max(areaHa, 0.2) * 10000) * 0.2, 5), 25)

                local info = {
                    fieldId = field.fieldId or 0,
                    farmlandId = farmlandId,
                    areaHa = areaHa,
                    posX = posX,
                    posZ = posZ,
                    fruitName = "NONE",
                    growthState = 0,
                    groundType = nil,
                    readyToHarvest = false,
                    needsCultivation = false,
                    sprayLevel = 0,
                    weedState = 0,
                    status = "NEEDS_CULTIVATE",
                }

                -- 5-point sampling (center + 4 offsets) to avoid missing crop state on irregular fields
                local samplePoints = {
                    { x = posX,          z = posZ },
                    { x = posX + offset, z = posZ },
                    { x = posX - offset, z = posZ },
                    { x = posX,          z = posZ + offset },
                    { x = posX,          z = posZ - offset },
                }

                local foundCrop = false
                local foundCultivated = false
                local ok = pcall(function()
                    for _, pt in ipairs(samplePoints) do
                        local data = FSDensityMapUtil.getFieldDataAtWorldPosition(pt.x, 0, pt.z)
                        if data ~= nil then
                            local gState = data.fruitGrowthState or data.growthState or 0
                            local gType = data.groundType
                            if (data.sprayLevel or 0) > info.sprayLevel then
                                info.sprayLevel = data.sprayLevel or 0
                            end
                            if (data.weedState or 0) > info.weedState then
                                info.weedState = data.weedState or 0
                            end
                            if isGroundCultivated(gType) then
                                foundCultivated = true
                                info.groundType = gType
                            elseif info.groundType == nil then
                                info.groundType = gType
                            end

                            if data.fruitType ~= nil and g_fruitTypeManager ~= nil then
                                local ft = g_fruitTypeManager:getFruitTypeByIndex(data.fruitType)
                                if ft ~= nil and ft.name ~= nil and ft.name ~= "UNKNOWN" and gState > 0 then
                                    foundCrop = true
                                    info.fruitName = ft.name
                                    if gState > info.growthState then
                                        info.growthState = gState
                                    end
                                    if ft.minHarvestingGrowthState ~= nil
                                        and gState >= ft.minHarvestingGrowthState
                                        and gState <= (ft.maxHarvestingGrowthState or ft.minHarvestingGrowthState) then
                                        info.readyToHarvest = true
                                    end
                                end
                            end
                        end
                    end
                end)

                if not ok then
                    info.status = "SCAN_FALLBACK"
                elseif info.readyToHarvest then
                    info.status = "HARVEST"
                elseif foundCrop and info.growthState > 0 then
                    info.status = "GROWING"
                elseif foundCultivated then
                    info.status = "CULTIVATED"
                    info.needsCultivation = false
                elseif isGroundHarvestedOrBare(info.groundType) then
                    info.status = "NEEDS_CULTIVATE"
                    info.needsCultivation = true
                else
                    info.status = "NEEDS_CULTIVATE"
                    info.needsCultivation = true
                end

                table.insert(result.fields, info)
                result.totalOwned = result.totalOwned + 1
            end
        end
    end

    AFDFieldScanner.lastScan = result
    return result
end
