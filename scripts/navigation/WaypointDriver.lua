-- AutoFarmDirector - Standalone Waypoint-by-Waypoint Course Driver
-- Drives a vehicle along a CourseGen waypoint list with:
--   * Initial alignment to waypoint #1 heading
--   * Automatic implement unfold / lower / turn-on in WORKING mode
--   * Pure-pursuit heading steering (AIVehicleUtil.driveInDirection)
--   * Safe yield/pause integration with AFDSafetyGuard
--   * Clean player-override stop and field-lock release

AFDWaypointDriver = {}
AFDWaypointDriver.active = {} -- [vehicleId] = { vehicle, course, task, wpIndex, state, lastLaneIndex }

AFDWaypointDriver.WP_REACH_DIST_M   = 4.5
AFDWaypointDriver.TURN_DETECT_DIST  = 18.0
AFDWaypointDriver.WORK_SPEED_KPH    = 12
AFDWaypointDriver.TURN_SPEED_KPH    = 7
AFDWaypointDriver.ALIGN_SPEED_KPH   = 10

function AFDWaypointDriver.clear()
    AFDWaypointDriver.active = {}
end

function AFDWaypointDriver.getActiveCount()
    local c = 0
    for _ in pairs(AFDWaypointDriver.active) do
        c = c + 1
    end
    return c
end

function AFDWaypointDriver.isDriving(vehicleId)
    return AFDWaypointDriver.active[vehicleId] ~= nil
end

local function setImplementsActive(vehicle, active)
    if vehicle == nil then return end
    local function apply(obj)
        if obj == nil then return end
        pcall(function()
            -- Only unfold/lower/turn on when explicitly entering WORKING state inside the field
            if obj.aiImplementStartLine ~= nil and active then
                obj:aiImplementStartLine()
            elseif obj.aiImplementEndLine ~= nil and not active then
                obj:aiImplementEndLine()
            end
            if obj.setIsTurnedOn ~= nil then
                obj:setIsTurnedOn(active, true)
            end
            if obj.setLoweredAll ~= nil then
                obj:setLoweredAll(active)
            end
        end)
        if obj.getAttachedImplements ~= nil then
            for _, attached in ipairs(obj:getAttachedImplements() or {}) do
                apply(attached.object)
            end
        end
    end
    apply(vehicle)
end

-- Explicitly keep implements raised and turned off while traveling from yard to field (prevents hitting parked vehicles)
local function prepareForSafeTravel(vehicle)
    setImplementsActive(vehicle, false)
    local function fold(obj)
        if obj == nil then return end
        pcall(function()
            if obj.setFoldDirection ~= nil and obj.getIsFoldAllowed ~= nil and obj:getIsFoldAllowed(-1, false) then
                obj:setFoldDirection(-1)
            end
        end)
        if obj.getAttachedImplements ~= nil then
            for _, attached in ipairs(obj:getAttachedImplements() or {}) do
                fold(attached.object)
            end
        end
    end
    fold(vehicle)
end

local function stopVehicle(vehicle)
    if vehicle == nil or vehicle.isDeleted then return end
    pcall(function()
        if vehicle.setAccelerationPedalInput ~= nil then
            vehicle:setAccelerationPedalInput(0)
        end
        if vehicle.setBrakePedalInput ~= nil then
            vehicle:setBrakePedalInput(1)
        end
        if AIVehicleUtil ~= nil and AIVehicleUtil.driveInDirection ~= nil then
            AIVehicleUtil.driveInDirection(vehicle, 0, 0, 0, 1, 0, false, true, 0, 0, 0, 1)
        end
    end)
end

function AFDWaypointDriver.startCourse(vehicle, course, task)
    if vehicle == nil or course == nil or course.waypoints == nil or #course.waypoints == 0 then
        return false, "invalid course or vehicle"
    end

    -- Ensure engine is started so AIVehicleUtil.driveInDirection actually moves the vehicle
    pcall(function()
        if vehicle.getIsMotorStarted ~= nil and not vehicle:getIsMotorStarted() and vehicle.startMotor ~= nil then
            vehicle:startMotor()
        end
        if vehicle.setBrakePedalInput ~= nil then
            vehicle:setBrakePedalInput(0)
        end
        if vehicle.raiseAIEvent ~= nil then
            vehicle:raiseAIEvent("onAIFieldWorkerStart", "onAIImplementStart")
        end
    end)

    -- Always keep implements raised/folded & OFF while traveling from yard to waypoint #1
    prepareForSafeTravel(vehicle)

    AFDWaypointDriver.active[vehicle.id] = {
        vehicle = vehicle,
        course = course,
        task = task,
        wpIndex = 1,
        state = "ALIGN",
        lastLaneIndex = course.waypoints[1].laneIndex,
        implementsOn = false,
    }

    if AFDTaskQueue ~= nil and task ~= nil and task.fieldId ~= nil then
        AFDTaskQueue.lockField(task.fieldId, vehicle.id, task.taskType)
    end

    local vName = vehicle.getName ~= nil and vehicle:getName() or "Vehicle"
    AutoFarmDirector.log(string.format("WaypointDriver started: %s -> %s", vName, AFDCourseGen.getCourseSummary(course)))
    return true, nil
end

function AFDWaypointDriver.stopCourse(vehicleId, reason)
    local job = AFDWaypointDriver.active[vehicleId]
    if job == nil then return end

    setImplementsActive(job.vehicle, false)
    stopVehicle(job.vehicle)

    if AFDTaskQueue ~= nil and job.task ~= nil and job.task.fieldId ~= nil then
        AFDTaskQueue.unlockField(job.task.fieldId)
    end

    local vName = (job.vehicle and job.vehicle.getName) and job.vehicle:getName() or "Vehicle"
    AutoFarmDirector.log(string.format("WaypointDriver stopped (%s): %s", tostring(reason or "done"), vName))
    AFDWaypointDriver.active[vehicleId] = nil
end

local function driveTowardPoint(vehicle, dt, tx, tz, maxSpeedKph)
    local ok = pcall(function()
        if vehicle.rootNode == nil or getWorldTranslation == nil or worldToLocal == nil then
            return
        end
        local lx, _, lz = worldToLocal(vehicle.rootNode, tx, 0, tz)
        local dist = math.sqrt(lx * lx + lz * lz)
        if dist < 0.01 then return end

        local dirX = lx / dist
        local dirZ = lz / dist
        local moveForwards = (dirZ >= -0.25)

        -- Slow down automatically on sharp turns so articulated trailers don't jackknife
        local turnAngle = math.abs(math.atan2(dirX, math.max(math.abs(dirZ), 0.01)))
        local adjustedSpeed = maxSpeedKph
        if turnAngle > 0.6 then
            adjustedSpeed = math.max(5, maxSpeedKph * 0.5)
        elseif turnAngle > 0.3 then
            adjustedSpeed = math.max(6, maxSpeedKph * 0.75)
        end

        if AIVehicleUtil ~= nil and AIVehicleUtil.driveInDirection ~= nil then
            AIVehicleUtil.driveInDirection(
                vehicle,
                dt,
                35,            -- max steering angle deg
                1,             -- acceleration
                0.5,           -- slow acceleration
                adjustedSpeed, -- target speed limit
                true,          -- allowedToDrive
                moveForwards,
                dirX,
                dirZ,
                adjustedSpeed,
                1.0
            )
        end
    end)
    return ok
end

function AFDWaypointDriver.update(dt)
    if g_currentMission == nil or g_currentMission.paused then
        return
    end
    if not AFDConfig.get("enabled") then
        return
    end

    local finishedIds = {}
    for vehicleId, job in pairs(AFDWaypointDriver.active) do
        local v = job.vehicle
        if v == nil or v.isDeleted then
            table.insert(finishedIds, { id = vehicleId, reason = "deleted" })
        elseif v.getIsEntered ~= nil and v:getIsEntered() then
            table.insert(finishedIds, { id = vehicleId, reason = "player override" })
        else
            -- Respect SafetyGuard yield pause
            local guardState = AFDSafetyGuard and AFDSafetyGuard.vehicleStates and AFDSafetyGuard.vehicleStates[vehicleId]
            if guardState ~= nil and guardState.yielding then
                stopVehicle(v)
            else
                local wp = job.course.waypoints[job.wpIndex]
                if wp == nil then
                    table.insert(finishedIds, { id = vehicleId, reason = "course completed" })
                else
                    local vx, vz = 0, 0
                    pcall(function()
                        vx, _, vz = getWorldTranslation(v.rootNode)
                    end)
                    local dx = wp.x - vx
                    local dz = wp.z - vz
                    local dist = math.sqrt(dx * dx + dz * dz)

                    if dist <= AFDWaypointDriver.WP_REACH_DIST_M then
                        local prevWp = wp
                        job.wpIndex = job.wpIndex + 1
                        local nextWp = job.course.waypoints[job.wpIndex]
                        if nextWp == nil then
                            table.insert(finishedIds, { id = vehicleId, reason = "course completed" })
                        elseif job.state == "ALIGN" then
                            -- Just arrived at Waypoint #1 inside the field: now switch to WORKING and activate implements
                            job.state = "WORKING"
                            if not job.implementsOn then
                                setImplementsActive(v, true)
                                job.implementsOn = true
                            end
                        else
                            -- Detect jump between lanes (headland / U-turn)
                            local jumpDist = math.sqrt((nextWp.x - prevWp.x) ^ 2 + (nextWp.z - prevWp.z) ^ 2)
                            if jumpDist > AFDWaypointDriver.TURN_DETECT_DIST or nextWp.laneIndex ~= prevWp.laneIndex then
                                job.state = "TURN"
                                if job.implementsOn then
                                    setImplementsActive(v, false)
                                    job.implementsOn = false
                                end
                            else
                                job.state = "WORKING"
                                if not job.implementsOn then
                                    setImplementsActive(v, true)
                                    job.implementsOn = true
                                end
                            end
                        end
                    else
                        local targetSpeed = AFDWaypointDriver.WORK_SPEED_KPH
                        if job.state == "ALIGN" then
                            targetSpeed = AFDWaypointDriver.ALIGN_SPEED_KPH
                        elseif job.state == "TURN" then
                            targetSpeed = AFDWaypointDriver.TURN_SPEED_KPH
                        end
                        driveTowardPoint(v, dt, wp.x, wp.z, targetSpeed)
                    end
                end
            end
        end
    end

    for _, item in ipairs(finishedIds) do
        AFDWaypointDriver.stopCourse(item.id, item.reason)
    end
end
