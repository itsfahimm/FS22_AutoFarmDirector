-- AutoFarmDirector - Field Scanner (Real FS22 GIANTS Engine 9 APIs)
-- Credit: XE Fahim JR
-- Uses FSDensityMapUtil + fieldGroundSystem with 5-point sampling and diagnostic logging.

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
    if groundType == nil or groundType == 0 then return false end
    if FieldGroundType ~= nil then
        return groundType == FieldGroundType.CULTIVATED
            or groundType == FieldGroundType.PLOWED
            or groundType == FieldGroundType.SEEDBED
            or groundType == FieldGroundType.ROLLED_SEEDBED
    end
    return false
end

local function readGroundValue(mapEnum, x, z)
    local val = 0
    if g_currentMission == nil or g_currentMission.fieldGroundSystem == nil or mapEnum == nil then
        return 0
    end
    pcall(function()
        local fgs = g_currentMission.fieldGroundSystem
        if fgs.getValueAtWorldPos ~= nil then
            val = fgs:getValueAtWorldPos(mapEnum, x, z) or 0
        end
    end)
    return val
end

local function readFruitAtPoint(x, z)
    local fruitTypeIndex = 0
    local growthState = 0
    pcall(function()
        if FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
            fruitTypeIndex, growthState = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(x, z)
            fruitTypeIndex = fruitTypeIndex or 0
            growthState = growthState or 0
        end
    end)
    if fruitTypeIndex == 0 and g_fruitTypeManager ~= nil and FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitArea ~= nil then
        pcall(function()
            local half = 2.0
            for _, ft in ipairs(g_fruitTypeManager:getFruitTypes() or {}) do
                if ft.index ~= nil and ft.minHarvestingGrowthState ~= nil then
                    local area = FSDensityMapUtil.getFruitArea(
                        ft.index,
                        x - half, z - half,
                        x + half, z - half,
                        x - half, z + half,
                        nil, false
                    )
                    if area ~= nil and area > 0.1 then
                        fruitTypeIndex = ft.index
                        -- Check if harvest ready
                        local hArea = FSDensityMapUtil.getFruitArea(
                            ft.index,
                            x - half, z - half,
                            x + half, z - half,
                            x - half, z + half,
                            ft.minHarvestingGrowthState, false
                        )
                        if hArea ~= nil and hArea > 0.1 then
                            growthState = ft.minHarvestingGrowthState
                        else
                            growthState = 1
                        end
                        return
                    end
                end
            end
        end)
    end
    return fruitTypeIndex, growthState
end

local function readWeedAtPoint(x, z)
    local weed = 0
    pcall(function()
        if g_currentMission ~= nil and g_currentMission.weedSystem ~= nil and g_currentMission.weedSystem.getMapHasWeed ~= nil then
            if FSDensityMapUtil ~= nil and FSDensityMapUtil.getWeedSystem ~= nil then
                weed = 0
            end
        end
        if FieldDensityMap ~= nil and FieldDensityMap.WEED_STATE ~= nil then
            weed = readGroundValue(FieldDensityMap.WEED_STATE, x, z)
        end
    end)
    return weed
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
                    groundType = 0,
                    readyToHarvest = false,
                    needsCultivation = false,
                    sprayLevel = 0,
                    weedState = 0,
                    status = "NEEDS_CULTIVATE",
                }

                -- 9-point (3x3) grid sampling so half-plowed / partially harvested fields are caught accurately
                local samplePoints = {
                    { x = posX,          z = posZ },
                    { x = posX + offset, z = posZ },
                    { x = posX - offset, z = posZ },
                    { x = posX,          z = posZ + offset },
                    { x = posX,          z = posZ - offset },
                    { x = posX + offset, z = posZ + offset },
                    { x = posX - offset, z = posZ + offset },
                    { x = posX + offset, z = posZ - offset },
                    { x = posX - offset, z = posZ - offset },
                }

                local foundCrop = false
                local foundCultivated = false
                local foundAnyGround = false

                for _, pt in ipairs(samplePoints) do
                    local gType = FieldDensityMap and readGroundValue(FieldDensityMap.GROUND_TYPE, pt.x, pt.z) or 0
                    local spray = FieldDensityMap and readGroundValue(FieldDensityMap.SPRAY_LEVEL, pt.x, pt.z) or 0
                    local weed = readWeedAtPoint(pt.x, pt.z)

                    if spray > info.sprayLevel then info.sprayLevel = spray end
                    if weed > info.weedState then info.weedState = weed end
                    if gType > 0 then foundAnyGround = true end
                    if isGroundCultivated(gType) then
                        foundCultivated = true
                        info.groundType = gType
                    elseif info.groundType == 0 and gType > 0 then
                        info.groundType = gType
                    end

                    local fIdx, gState = readFruitAtPoint(pt.x, pt.z)
                    if fIdx > 0 and g_fruitTypeManager ~= nil then
                        local ft = g_fruitTypeManager:getFruitTypeByIndex(fIdx)
                        if ft ~= nil and ft.name ~= nil and gState > 0 then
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

                if info.readyToHarvest then
                    info.status = "HARVEST"
                elseif foundCrop and info.growthState > 0 then
                    info.status = "GROWING"
                elseif foundCultivated then
                    info.status = "CULTIVATED"
                    info.needsCultivation = false
                elseif foundAnyGround then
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
