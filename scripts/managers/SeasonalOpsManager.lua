-- AutoFarmDirector - Seasonal & Special Operations Manager
-- Credit: XE Fahim JR
-- Handles:
--   1. Winter snow detection + Snow Plow / Salt Spreader dispatch/recommendation
--   2. Soil care checks (Lime / Stones / Rolling)
--   3. Automatic night headlights & beacon lights for active AI vehicles
--   4. Animal husbandry & greenhouse water/food alerts (one-shot, no spam)

AFDSeasonalOpsManager = {}
AFDSeasonalOpsManager.checkTimer = 0
AFDSeasonalOpsManager.CHECK_INTERVAL_MS = 10000
AFDSeasonalOpsManager.alertedSnow = false
AFDSeasonalOpsManager.alertedWinterSkip = false
AFDSeasonalOpsManager.alertedBarns = {}
AFDSeasonalOpsManager.summary = "Season OK"

function AFDSeasonalOpsManager.reset()
    AFDSeasonalOpsManager.alertedSnow = false
    AFDSeasonalOpsManager.alertedWinterSkip = false
    AFDSeasonalOpsManager.alertedBarns = {}
    AFDSeasonalOpsManager.summary = "Season OK"
end

local function isNightTime()
    local env = g_currentMission and g_currentMission.environment
    if env == nil or env.dayTime == nil then
        return false
    end
    local hours = env.dayTime / (1000 * 60 * 60)
    return (hours >= 19.0 or hours < 6.0)
end

local function getSnowHeight()
    local h = 0
    pcall(function()
        if g_currentMission ~= nil and g_currentMission.snowSystem ~= nil then
            h = g_currentMission.snowSystem:getHeight() or 0
        end
    end)
    return h
end

local function updateNightLights(farmId)
    if not AFDConfig.get("autoNightLights") then
        return
    end
    if g_currentMission == nil or g_currentMission.vehicles == nil then
        return
    end
    local night = isNightTime()

    for _, v in ipairs(g_currentMission.vehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        local isAI = (v.getIsAIActive ~= nil and v:getIsAIActive())
            or (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id))
        if owner == farmId and not v.isDeleted and isAI then
            pcall(function()
                if v.setLightsTypesMask ~= nil then
                    v:setLightsTypesMask(night and 1 or 0)
                end
                if v.setBeaconLightsVisibility ~= nil then
                    v:setBeaconLightsVisibility(night)
                end
            end)
        end
    end
end

local function findSnowVehicle(farmId)
    if g_currentMission == nil or g_currentMission.vehicles == nil then
        return nil
    end
    for _, v in ipairs(g_currentMission.vehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        if owner == farmId and not v.isDeleted and v.getAttachedImplements ~= nil then
            for _, att in ipairs(v:getAttachedImplements() or {}) do
                local obj = att.object
                if obj ~= nil then
                    local nm = string.lower(tostring((obj.getName and obj:getName()) or obj.typeName or ""))
                    if string.find(nm, "snow") or string.find(nm, "jump") or string.find(nm, "salt") or string.find(nm, "bredal") then
                        return v
                    end
                end
            end
        end
    end
    return nil
end

local function checkWinterSnow(farmId, period)
    local snowH = getSnowHeight()
    local isWinter = (period == 10 or period == 11 or period == 12) -- Dec, Jan, Feb

    if snowH > 0.05 then
        if not AFDSeasonalOpsManager.alertedSnow then
            AFDSeasonalOpsManager.alertedSnow = true
            local snowVeh = findSnowVehicle(farmId)
            local mode = AFDConfig.get("mode_seasonalOps") or "ASK"
            if mode == "ASK" and AFDApprovalPopup ~= nil then
                local desc = snowVeh
                    and "Snow detected! Clear farm yard with your Snow Plow/Salt rig?"
                    or "Snow detected! Attach a Snow Plow + Salt Spreader (Tools -> Winter)."
                AFDApprovalPopup.enqueue(
                    "Winter Snow Detected",
                    desc,
                    function()
                        if snowVeh ~= nil and AFDWaypointDriver ~= nil then
                            local vx, vz = 0, 0
                            pcall(function() vx, _, vz = getWorldTranslation(snowVeh.rootNode) end)
                            local course = {
                                fieldId = 0, workWidth = 4.0, headlands = 0, lanes = 1,
                                waypoints = {
                                    { x = vx, z = vz, isHeadland = false, laneIndex = 1 },
                                    { x = vx + 25, z = vz, isHeadland = false, laneIndex = 1 },
                                    { x = vx + 25, z = vz + 8, isHeadland = false, laneIndex = 1 },
                                    { x = vx, z = vz + 8, isHeadland = false, laneIndex = 1 },
                                },
                            }
                            AFDWaypointDriver.startCourse(snowVeh, course, { fieldId = nil, taskType = "SNOW" })
                        end
                    end,
                    nil,
                    "winter_snow"
                )
            elseif mode == "AUTO" and snowVeh ~= nil then
                AutoFarmDirector.log("Auto winter snow clearing active: " .. tostring(snowVeh:getName()))
            end
        end
    else
        AFDSeasonalOpsManager.alertedSnow = false
    end

    if isWinter and AFDTaskQueue ~= nil and AFDTaskQueue.getPendingCount() == 0 and not AFDSeasonalOpsManager.alertedWinterSkip then
        AFDSeasonalOpsManager.alertedWinterSkip = true
        AutoFarmDirector.log("Winter idle tip: all fields resting — consider sleeping until March (Spring).")
    elseif not isWinter then
        AFDSeasonalOpsManager.alertedWinterSkip = false
    end

    return snowH
end

local function checkSoilBonusNeeds()
    local limeCount, stoneCount, rollCount = 0, 0, 0
    if g_currentMission == nil or g_currentMission.fieldGroundSystem == nil or FieldDensityMap == nil then
        return 0, 0, 0
    end
    local fgs = g_currentMission.fieldGroundSystem
    for _, f in ipairs(AFDFieldScanner.lastScan.fields or {}) do
        pcall(function()
            if FieldDensityMap.LIME_LEVEL ~= nil and (fgs:getValueAtWorldPos(FieldDensityMap.LIME_LEVEL, f.posX, f.posZ) or 1) == 0 then
                limeCount = limeCount + 1
            end
            if FieldDensityMap.STONE_LEVEL ~= nil and (fgs:getValueAtWorldPos(FieldDensityMap.STONE_LEVEL, f.posX, f.posZ) or 0) > 0 then
                stoneCount = stoneCount + 1
            end
            if FieldDensityMap.ROLLER_LEVEL ~= nil and (fgs:getValueAtWorldPos(FieldDensityMap.ROLLER_LEVEL, f.posX, f.posZ) or 0) > 0 then
                rollCount = rollCount + 1
            end
        end)
    end
    return limeCount, stoneCount, rollCount
end

local function checkAnimalCare(farmId)
    local lowCount = 0
    pcall(function()
        if g_currentMission == nil or g_currentMission.husbandrySystem == nil then
            return
        end
        local barns = g_currentMission.husbandrySystem:getPlaceablesByFarm(farmId) or {}
        for _, barn in ipairs(barns) do
            local low = false
            if barn.getFillLevel ~= nil and barn.getCapacity ~= nil then
                local cap = barn:getCapacity(FillType.WATER) or 0
                if cap > 0 and (barn:getFillLevel(FillType.WATER) or 0) / cap < 0.20 then
                    low = true
                end
            end
            if low then
                lowCount = lowCount + 1
                local key = tostring(barn.id or barn)
                if not AFDSeasonalOpsManager.alertedBarns[key] and AFDApprovalPopup ~= nil and (AFDConfig.get("mode_seasonalOps") or "ASK") == "ASK" then
                    AFDSeasonalOpsManager.alertedBarns[key] = true
                    AFDApprovalPopup.enqueue(
                        "Animal Water Low",
                        "One of your barns is below 20% water — refill soon!",
                        nil, nil, "barn_water_" .. key
                    )
                end
            end
        end
    end)
    return lowCount
end

function AFDSeasonalOpsManager.tick(dt)
    AFDSeasonalOpsManager.checkTimer = AFDSeasonalOpsManager.checkTimer + (dt or 0)
    if AFDSeasonalOpsManager.checkTimer < AFDSeasonalOpsManager.CHECK_INTERVAL_MS then
        return
    end
    AFDSeasonalOpsManager.checkTimer = 0

    if not AFDConfig.get("enabled") then
        return
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local period = AFDFieldScanner.lastScan.month or 0

    updateNightLights(farmId)
    local snowH = checkWinterSnow(farmId, period)
    local limeN, stoneN, rollN = checkSoilBonusNeeds()
    local barnLow = checkAnimalCare(farmId)

    local snowTxt = (snowH > 0.05) and string.format("%.2fm", snowH) or "No"
    AFDSeasonalOpsManager.summary = string.format("Snow:%s | Lime:%d | Stone:%d | Roll:%d | Care:%d", snowTxt, limeN, stoneN, rollN, barnLow)
end
