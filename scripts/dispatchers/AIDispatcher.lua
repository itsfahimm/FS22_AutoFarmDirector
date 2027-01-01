-- AutoFarmDirector - Autonomous Fieldwork Dispatcher
-- Matches prioritized tasks to idle farm vehicles and starts native FS22 AIJobFieldWork jobs.

AFDAIDispatcher = {}
AFDAIDispatcher.dispatchedCount = 0
AFDAIDispatcher.lastActionText = "Waiting"
-- Track fast-failing (fieldId -> cooldownUntil) so "target unreachable" never loops endlessly
AFDAIDispatcher.dispatchTimes = {}   -- [fieldId] = g_time when dispatched
AFDAIDispatcher.fieldCooldowns = {}  -- [fieldId] = g_time until eligible again
AFDAIDispatcher.FAST_FAIL_MS = 15000
AFDAIDispatcher.FAIL_COOLDOWN_MS = 90000

-- Max simultaneous dispatched jobs to avoid jamming narrow farm roads
AFDAIDispatcher.MAX_ACTIVE_JOBS = 4

-- Check whether a vehicle (or any attached implement on it) can handle the given taskType
local function vehicleSupportsTask(vehicle, taskType)
    if vehicle == nil or vehicle.isDeleted then
        return false
    end

    if taskType == "HARVEST" then
        if vehicle.spec_combine == nil then
            return false
        end
        -- Exclude specialty / forage harvesters from regular grain harvest tasks
        local tName = string.lower(tostring(vehicle.typeName or ""))
        if string.find(tName, "forage") or string.find(tName, "beet") or string.find(tName, "potato")
            or string.find(tName, "grape") or string.find(tName, "olive") or string.find(tName, "cotton") then
            return false
        end
        return true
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

        -- Target a safe inset corner along the longest edge (NOT the dead center!)
        -- so FS22's native AI works 100% of the field instead of just the front half.
        local startX, startZ, startAngle = task.posX, task.posZ, 0
        if AFDCourseGen ~= nil then
            local course = AFDCourseGen.getOrCreateCourse(task, vehicle)
            if course ~= nil and course.waypoints ~= nil and #course.waypoints >= 2 then
                -- Pick first inner-lane point when available (safely away from outer fences/trees)
                local p1, p2 = course.waypoints[1], course.waypoints[2]
                for idx, wp in ipairs(course.waypoints) do
                    if not wp.isHeadland and course.waypoints[idx + 1] ~= nil then
                        p1 = wp
                        p2 = course.waypoints[idx + 1]
                        break
                    end
                end
                startX, startZ = p1.x, p1.z
                local dx, dz = p2.x - p1.x, p2.z - p1.z
                if (dx * dx + dz * dz) > 0.01 and MathUtil ~= nil and MathUtil.getYRotationFromDirection ~= nil then
                    startAngle = MathUtil.getYRotationFromDirection(dx, dz)
                end
            end
        end

        if job.positionAngleParameter ~= nil then
            job.positionAngleParameter:setPosition(startX, startZ)
            job.positionAngleParameter:setAngle(startAngle)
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
    -- Detect fast-failing jobs (e.g., "target is unreachable") and put that field on a 90s cooldown
    local now = g_time or 0
    if AFDTaskQueue ~= nil and AFDTaskQueue.locks ~= nil then
        for fieldId, lock in pairs(AFDTaskQueue.locks) do
            if not activeIds[lock.vehicleId] then
                local startedAt = AFDAIDispatcher.dispatchTimes[fieldId]
                if startedAt ~= nil and (now - startedAt) < AFDAIDispatcher.FAST_FAIL_MS then
                    AFDAIDispatcher.fieldCooldowns[fieldId] = now + AFDAIDispatcher.FAIL_COOLDOWN_MS
                    AutoFarmDirector.log(string.format("Field %d stopped quickly — cooldown 90s (prevents unreachable loop)", fieldId))
                end
                AFDAIDispatcher.dispatchTimes[fieldId] = nil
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

    -- Respect concurrent job cap so narrow farm roads never jam up
    if AFDTaskQueue.getActiveLockCount() >= AFDAIDispatcher.MAX_ACTIVE_JOBS then
        AFDAIDispatcher.lastActionText = string.format("Running %d/%d max jobs", AFDTaskQueue.getActiveLockCount(), AFDAIDispatcher.MAX_ACTIVE_JOBS)
        return 0
    end

    for _, task in ipairs(pending) do
        if AFDTaskQueue.getActiveLockCount() >= AFDAIDispatcher.MAX_ACTIVE_JOBS then
            break
        end
        local onCooldown = (AFDAIDispatcher.fieldCooldowns[task.fieldId] or 0) > now
        if not AFDTaskQueue.isFieldLocked(task.fieldId) and not onCooldown then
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
                            AFDAIDispatcher.dispatchTimes[task.fieldId] = now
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
