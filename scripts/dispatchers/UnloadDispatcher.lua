-- AutoFarmDirector - Harvester Auto-Unload & Auto-Sell Dispatcher
-- Monitors full harvesters (>=90%), finds an idle compatible tractor+trailer
-- (never mixing different FillTypes), dispatches it to unload, and optionally
-- routes full trailers to the highest-paying road-accessible sell point.

AFDUnloadDispatcher = {}
AFDUnloadDispatcher.activeUnloads = {} -- [harvesterId] = trailerTractorId
AFDUnloadDispatcher.lastNote = "Idle"

function AFDUnloadDispatcher.clear()
    AFDUnloadDispatcher.activeUnloads = {}
    AFDUnloadDispatcher.lastNote = "Idle"
end

local function findAttachedTrailer(vehicle)
    if vehicle == nil or vehicle.getAttachedImplements == nil then
        return nil
    end
    for _, attached in ipairs(vehicle:getAttachedImplements() or {}) do
        local obj = attached.object
        if obj ~= nil and (obj.spec_trailer ~= nil or obj.spec_dischargeable ~= nil) then
            return obj
        end
    end
    return nil
end

local function getCombineFillInfo(combine)
    local fillType = nil
    local pct = 0
    pcall(function()
        local idx = combine.spec_combine and combine.spec_combine.fillUnitIndex
        if idx ~= nil then
            if combine.getFillUnitFillType ~= nil then
                fillType = combine:getFillUnitFillType(idx)
            end
            if combine.getFillUnitFillLevelPercentage ~= nil then
                pct = (combine:getFillUnitFillLevelPercentage(idx) or 0) * 100
            end
        end
    end)
    return fillType, pct
end

local function isTrailerCompatible(trailer, requiredFillType)
    if trailer == nil or requiredFillType == nil then
        return false
    end
    local ok, compatible = pcall(function()
        if trailer.getFillUnits == nil then return false end
        for idx, _ in pairs(trailer:getFillUnits() or {}) do
            local allowed = (trailer.getFillUnitSupportsFillType == nil) or trailer:getFillUnitSupportsFillType(idx, requiredFillType)
            local pct = trailer.getFillUnitFillLevelPercentage and (trailer:getFillUnitFillLevelPercentage(idx) or 0) or 0
            local curType = trailer.getFillUnitFillType and trailer:getFillUnitFillType(idx) or FillType.UNKNOWN
            local emptyOrSame = (pct < 0.01) or (curType == requiredFillType)
            if allowed and emptyOrSame and pct < 0.90 then
                return true
            end
        end
        return false
    end)
    return ok and compatible
end

local function findIdleTrailerVehicle(farmId, requiredFillType)
    if g_currentMission == nil or g_currentMission.vehicles == nil then
        return nil, nil
    end
    for _, v in ipairs(g_currentMission.vehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        if owner == farmId and not v.isDeleted and v.spec_drivable ~= nil and v.spec_motorized ~= nil then
            local busy = (v.getIsEntered ~= nil and v:getIsEntered())
                or (v.getIsAIActive ~= nil and v:getIsAIActive())
                or (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id))
                or (AFDSafetyGuard ~= nil and AFDSafetyGuard.isVehicleLockedAnywhere(v.id))
            if not busy then
                local trailer = findAttachedTrailer(v)
                if trailer ~= nil and isTrailerCompatible(trailer, requiredFillType) then
                    return v, trailer
                end
            end
        end
    end
    return nil, nil
end

function AFDUnloadDispatcher.tick()
    if not AFDConfig.get("enabled") then
        return
    end
    if AFDSupplyManager == nil or AFDSupplyManager.lastCheck == nil then
        return
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local fullList = AFDSupplyManager.lastCheck.fullHarvesters or {}

    -- Clean up completed unload assignments
    local fullIds = {}
    for _, h in ipairs(fullList) do
        fullIds[h.id] = true
    end
    for hId, tId in pairs(AFDUnloadDispatcher.activeUnloads) do
        local stillDriving = (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(tId))
        if not fullIds[hId] and not stillDriving then
            AFDUnloadDispatcher.activeUnloads[hId] = nil
        end
    end

    -- Dispatch idle compatible trailers to full harvesters
    for _, hInfo in ipairs(fullList) do
        if AFDUnloadDispatcher.activeUnloads[hInfo.id] == nil then
            local harvester = nil
            for _, v in ipairs(g_currentMission.vehicles or {}) do
                if v.id == hInfo.id and not v.isDeleted then
                    harvester = v
                    break
                end
            end

            if harvester ~= nil and harvester.rootNode ~= nil then
                local fillType = getCombineFillInfo(harvester)
                local tractor, _ = findIdleTrailerVehicle(farmId, fillType)
                if tractor ~= nil and AFDWaypointDriver ~= nil then
                    local hx, hz = 0, 0
                    local ok = pcall(function()
                        hx, _, hz = getWorldTranslation(harvester.rootNode)
                    end)
                    if ok then
                        -- Target 4.5m to the left side of the harvester (standard FS22 pipe side)
                        local lx, lz = hx - 4.5, hz
                        local course = {
                            fieldId = 0,
                            workWidth = 3.0,
                            headlands = 0,
                            lanes = 1,
                            waypoints = {
                                { x = lx, z = lz, isHeadland = false, laneIndex = 1 },
                            },
                        }
                        local started = AFDWaypointDriver.startCourse(tractor, course, { fieldId = nil, taskType = "UNLOAD" })
                        if started then
                            AFDUnloadDispatcher.activeUnloads[hInfo.id] = tractor.id
                            local tName = tractor.getName ~= nil and tractor:getName() or "Trailer"
                            AFDUnloadDispatcher.lastNote = string.format("Unload %s -> %s", hInfo.name, tName)
                            AutoFarmDirector.log("Auto-Unload dispatched: " .. AFDUnloadDispatcher.lastNote)
                        end
                    end
                end
            end
        end
    end

    -- Auto-Sell trip: route full trailers (>=90%) to highest-paying road sell point & trigger discharge
    if AFDConfig.get("autoSell") and AFDRoadNavigator ~= nil then
        for _, v in ipairs(g_currentMission.vehicles or {}) do
            local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
            local busy = (v.getIsEntered ~= nil and v:getIsEntered())
                or (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id))
            if owner == farmId and not v.isDeleted and not busy then
                local trailer = findAttachedTrailer(v)
                if trailer ~= nil and trailer.getFillUnits ~= nil then
                    pcall(function()
                        for idx, _ in pairs(trailer:getFillUnits() or {}) do
                            local pct = trailer:getFillUnitFillLevelPercentage(idx) or 0
                            if pct >= 0.90 then
                                local ft = trailer:getFillUnitFillType(idx)
                                local station, price = AFDRoadNavigator.getBestRoadSellPoint(ft)
                                if station ~= nil and station.rootNode ~= nil then
                                    local sx, _, sz = getWorldTranslation(station.rootNode)
                                    local sName = tostring(station.stationName or station.name or "SellPoint")
                                    AFDUnloadDispatcher.lastNote = string.format("Selling at %s (€%.0f)", sName, price * 1000)
                                    AFDRoadNavigator.driveAlongRoadPath(v, sx, sz, { fieldId = nil, taskType = "SELL" })
                                    AutoFarmDirector.log("Auto-Sell routed: " .. AFDUnloadDispatcher.lastNote)
                                    break
                                end
                            elseif pct > 0.01 and trailer.spec_dischargeable ~= nil and trailer.setDischargeState ~= nil then
                                -- Trigger discharge if trailer is parked inside an unloading station trigger
                                if trailer.getCanDischargeToObject ~= nil and trailer:getCanDischargeToObject(trailer:getCurrentDischargeNode()) then
                                    trailer:setDischargeState(Dischargeable.DISCHARGE_STATE_OBJECT)
                                end
                            end
                        end
                    end)
                end
            end
        end
    end
end
