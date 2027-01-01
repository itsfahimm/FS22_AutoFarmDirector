-- AutoFarmDirector - Autonomous Fieldwork Dispatcher
-- Matches prioritized tasks to idle farm vehicles and starts native FS22 AIJobFieldWork jobs.

AFDAIDispatcher = {}
AFDAIDispatcher.dispatchedCount = 0
AFDAIDispatcher.lastActionText = "Waiting"

-- Check whether a vehicle (or any attached implement on it) can handle the given taskType
local function vehicleSupportsTask(vehicle, taskType)
    if vehicle == nil or vehicle.isDeleted then
        return false
    end

    if taskType == "HARVEST" then
        return vehicle.spec_combine ~= nil
    end

    -- For tractor fieldwork, check attached implements recursively
    if vehicle.getAttachedImplements == nil then
        return false
    end

    local function checkImpl(implObj)
        if implObj == nil then
            return false
        end
        if taskType == "CULTIVATE" and (implObj.spec_cultivator ~= nil or implObj.spec_plow ~= nil) then
            return true
        end
        if taskType == "SEED" and implObj.spec_sowingMachine ~= nil then
            return true
        end
        if taskType == "FERTILIZE" and implObj.spec_sprayer ~= nil then
            return true
        end
        if taskType == "WEED" and implObj.spec_weeder ~= nil then
            return true
        end
        if implObj.getAttachedImplements ~= nil then
            for _, child in ipairs(implObj:getAttachedImplements() or {}) do
                if checkImpl(child.object) then
                    return true
                end
            end
        end
        return false
    end

    for _, attached in ipairs(vehicle:getAttachedImplements() or {}) do
        if checkImpl(attached.object) then
            return true
        end
    end

    return false
end

local function isVehicleIdleForDispatch(vehicle, farmId)
    if vehicle == nil or vehicle.isDeleted then
        return false
    end
    local owner = vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() or 0
    if owner ~= farmId then
        return false
    end
    if vehicle.spec_drivable == nil or vehicle.spec_motorized == nil then
        return false
    end
    if vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive() then
        return false
    end
    if vehicle.getIsEntered ~= nil and vehicle:getIsEntered() then
        return false
    end
    if AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(vehicle.id) then
        return false
    end
    return true
end

function AFDAIDispatcher.startFieldworkJob(vehicle, task)
    if g_currentMission == nil or g_currentMission.aiSystem == nil then
        return false, "aiSystem unavailable"
    end
    if AIJobType == nil or AIJobType.FIELDWORK == nil then
        return false, "AIJobType.FIELDWORK unavailable"
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local ok, started, errMsg = pcall(function()
        if not g_currentMission.aiSystem.isServer then
            return false, "must run on server/host"
        end
        if g_currentMission.aiSystem.getAILimitedReached ~= nil and g_currentMission.aiSystem:getAILimitedReached() then
            return false, "AI helper limit reached"
        end

        local job = nil
        if g_currentMission.aiJobTypeManager ~= nil and g_currentMission.aiJobTypeManager.createJob ~= nil then
            job = g_currentMission.aiJobTypeManager:createJob(AIJobType.FIELDWORK)
        elseif AIJobFieldWork ~= nil and AIJobFieldWork.new ~= nil then
            job = AIJobFieldWork.new(g_currentMission.aiSystem.isServer)
            job.jobTypeIndex = AIJobType.FIELDWORK
        end
        if job == nil then
            return false, "could not instantiate AIJobFieldWork"
        end

        if job.getIsAvailableForVehicle ~= nil and not job:getIsAvailableForVehicle(vehicle) then
            return false, "vehicle cannot start fieldwork"
        end

        if job.vehicleParameter ~= nil then
            job.vehicleParameter:setVehicle(vehicle)
        end
        if job.positionAngleParameter ~= nil then
            job.positionAngleParameter:setPosition(task.posX, task.posZ)
            job.positionAngleParameter:setAngle(0)
        end

        -- Official FS22 contract: validate() then setValues() to populate driveToTask & fieldWorkTask!
        local isValid, invalidReason = job:validate(farmId)
        if not isValid then
            return false, tostring(invalidReason or "validation failed")
        end

        if job.getIsStartable ~= nil then
            local canStart, startErr = job:getIsStartable(nil)
            if not canStart then
                return false, tostring(startErr or "not startable")
            end
        end

        if job.setValues ~= nil then
            job:setValues()
        end

        g_currentMission.aiSystem:startJob(job, farmId)
        return true, nil
    end)

    if not ok then
        return false, tostring(started)
    end
    return started, errMsg
end

function AFDAIDispatcher.tick(fieldScanResult, skipRebuild)
    if not AFDConfig.get("enabled") then
        AFDAIDispatcher.lastActionText = "Paused (OFF)"
        return 0
    end
    if g_currentMission == nil or g_currentMission.vehicles == nil then
        return 0
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()

    -- Build active vehicle set (native AI OR custom WaypointDriver) and release finished locks
    local activeIds = {}
    for _, v in ipairs(g_currentMission.vehicles) do
        if not v.isDeleted then
            local isNativeAI = (v.getIsAIActive ~= nil and v:getIsAIActive())
            local isCustomWP = (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id))
            if isNativeAI or isCustomWP then
                activeIds[v.id] = true
            end
        end
    end
    AFDTaskQueue.releaseLocksForInactiveVehicles(activeIds)

    -- Avoid redundant rebuild when runScan already rebuilt the queue this tick
    local pending = skipRebuild and AFDTaskQueue.tasks or AFDTaskQueue.rebuild(fieldScanResult)
    if #pending == 0 then
        AFDAIDispatcher.lastActionText = "No pending tasks"
        return 0
    end

    local assignedThisTick = 0
    local usedVehicles = {}

    for _, task in ipairs(pending) do
        if not AFDTaskQueue.isFieldLocked(task.fieldId) then
            for _, vehicle in ipairs(g_currentMission.vehicles) do
                if not usedVehicles[vehicle.id] and isVehicleIdleForDispatch(vehicle, farmId) and vehicleSupportsTask(vehicle, task.taskType) then
                    local seedNote = ""
                    local canDispatch = true

                    -- Layer 1 SafetyGuard validation (header, HP, tank fullness, duplicate lock)
                    if AFDSafetyGuard ~= nil then
                        local safeOk, safeErr = AFDSafetyGuard.validateVehicleForTask(vehicle, task)
                        if not safeOk then
                            canDispatch = false
                        end
                    end

                    if canDispatch and task.taskType == "SEED" and AFDSeasonManager ~= nil then
                        local seedOk, seedInfo = AFDSeasonManager.selectBestSeedForVehicle(vehicle, fieldScanResult.month or 0)
                        if not seedOk then
                            canDispatch = false
                            if AFDConfig.get("debugLogging") then
                                AutoFarmDirector.log(string.format("Defer SEED Field %d: %s", task.fieldId, tostring(seedInfo)))
                            end
                        else
                            seedNote = " [" .. tostring(seedInfo) .. "]"
                        end
                    end

                    if canDispatch then
                        local course = nil
                        local courseSummary = ""
                        if AFDCourseGen ~= nil then
                            course = AFDCourseGen.getOrCreateCourse(task, vehicle)
                            courseSummary = " | " .. AFDCourseGen.getCourseSummary(course)
                        end

                        -- Use FS22's native AIJobFieldWork as primary executor so the engine physically drives,
                        -- navigates from yard to field, unfolds/lowers implements, and marks AI active properly.
                        local ok, err = AFDAIDispatcher.startFieldworkJob(vehicle, task)

                        if ok then
                            AFDTaskQueue.lockField(task.fieldId, vehicle.id, task.taskType)
                            usedVehicles[vehicle.id] = true
                            assignedThisTick = assignedThisTick + 1
                            AFDAIDispatcher.dispatchedCount = AFDAIDispatcher.dispatchedCount + 1

                            local vName = vehicle.getName ~= nil and vehicle:getName() or "Vehicle"
                            AFDAIDispatcher.lastActionText = string.format("Field %d: %s%s (%s)", task.fieldId, task.taskType, seedNote, vName)
                            AutoFarmDirector.log(string.format("Dispatched %s%s -> Field %d (%s)%s", task.taskType, seedNote, task.fieldId, vName, courseSummary))
                            break
                        elseif AFDConfig.get("debugLogging") then
                            AutoFarmDirector.log(string.format("Skip Field %d (%s): %s", task.fieldId, task.taskType, tostring(err)))
                        end
                    end
                end
            end
        end
    end

    return assignedThisTick
end
