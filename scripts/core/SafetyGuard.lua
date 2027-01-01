-- AutoFarmDirector - Safety & Prevention Engine (Layer 1)
-- Handles:
--   1. Strict pre-dispatch validation (header attached, sufficient HP, tank not full, no duplicate lock)
--   2. Collision / Yield Watchdog (detects blocking vehicles ahead, pauses safely, resumes when clear)
--   3. Stuck detection with retry cap (prevents infinite reverse/forward loops)
--   4. Player-override auto-unlock (entering an active vehicle releases its lock)

AFDSafetyGuard = {}
AFDSafetyGuard.YIELD_DISTANCE_M  = 15.0   -- Wider safe distance ahead for large implements/wings
AFDSafetyGuard.STUCK_TIME_MS     = 20000  -- 20s without movement triggers stuck recovery
AFDSafetyGuard.STUCK_MIN_MOVE_M  = 0.5    -- Minimum displacement to count as moving
AFDSafetyGuard.MAX_STUCK_RETRIES = 2

AFDSafetyGuard.vehicleStates = {} -- [vehicleId] = { x, z, idleMs, retries, yielding, stuck, recoveryMs, recoveryDir, cooldownUntil }
AFDSafetyGuard.stepAsideCooldowns = {} -- [vehicleId] = g_time until next step-aside attempt
AFDSafetyGuard.RETRY_COOLDOWN_MS = 60000 -- wait 60s before re-dispatching a repeatedly stuck vehicle
AFDSafetyGuard.RECOVERY_DURATION_MS = 3500
AFDSafetyGuard.STEP_ASIDE_DIST_M = 25.0  -- Clear distance long enough for tractor + trailer combos
AFDSafetyGuard.STEP_ASIDE_COOLDOWN_MS = 20000 -- prevent Aside spam loop on same vehicle
AFDSafetyGuard.stats = {
    yielding = 0,
    stuck = 0,
    rejected = 0,
    steppedAside = 0,
}

function AFDSafetyGuard.reset()
    AFDSafetyGuard.vehicleStates = {}
    AFDSafetyGuard.stepAsideCooldowns = {}
    AFDSafetyGuard.stats = { yielding = 0, stuck = 0, rejected = 0, steppedAside = 0 }
end

local function hasAttachedHeader(combine)
    if combine == nil or combine.getAttachedImplements == nil then
        return false
    end
    for _, attached in ipairs(combine:getAttachedImplements() or {}) do
        local obj = attached.object
        if obj ~= nil and obj.spec_cutter ~= nil then
            return true
        end
    end
    return false
end

local function getTractorPowerHp(vehicle)
    if vehicle == nil or vehicle.spec_motorized == nil then
        return 9999 -- unknown, don't block
    end
    local power = 0
    pcall(function()
        if vehicle.spec_motorized.motor ~= nil and vehicle.spec_motorized.motor.peakMotorPower ~= nil then
            -- peakMotorPower is in kW; convert to approximate HP
            power = vehicle.spec_motorized.motor.peakMotorPower * 1.36
        end
    end)
    return power > 0 and power or 9999
end

local function getMaxRequiredPowerHp(vehicle)
    local maxReq = 0
    local function inspect(obj)
        if obj == nil then return end
        pcall(function()
            if obj.spec_powerConsumer ~= nil then
                local req = obj.spec_powerConsumer.neededMinPtoPower or obj.spec_powerConsumer.neededMaxPtoPower or 0
                if req > maxReq then
                    maxReq = req
                end
            end
        end)
        if obj.getAttachedImplements ~= nil then
            for _, child in ipairs(obj:getAttachedImplements() or {}) do
                inspect(child.object)
            end
        end
    end
    inspect(vehicle)
    return maxReq
end

local function getCombineFillPercent(combine)
    local pct = 0
    pcall(function()
        local idx = combine.spec_combine and combine.spec_combine.fillUnitIndex
        if idx ~= nil and combine.getFillUnitFillLevelPercentage ~= nil then
            pct = (combine:getFillUnitFillLevelPercentage(idx) or 0) * 100
        end
    end)
    return pct
end

-- Returns true if vehicle is already locked on any field in TaskQueue
function AFDSafetyGuard.isVehicleLockedAnywhere(vehicleId)
    if AFDTaskQueue == nil or AFDTaskQueue.locks == nil then
        return false
    end
    for _, lock in pairs(AFDTaskQueue.locks) do
        if lock.vehicleId == vehicleId then
            return true
        end
    end
    return false
end

-- Strict pre-dispatch validator
function AFDSafetyGuard.validateVehicleForTask(vehicle, task)
    if vehicle == nil or vehicle.isDeleted then
        return false, "vehicle missing/deleted"
    end
    if vehicle.getIsEntered ~= nil and vehicle:getIsEntered() then
        return false, "player is driving"
    end
    if vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive() then
        return false, "AI already active"
    end
    if AFDSafetyGuard.isVehicleLockedAnywhere(vehicle.id) then
        return false, "vehicle already assigned to another field"
    end
    local st = AFDSafetyGuard.vehicleStates[vehicle.id]
    if st ~= nil and st.cooldownUntil ~= nil and (g_time or 0) < st.cooldownUntil then
        return false, "vehicle cooling down after stuck"
    end

    if task.taskType == "HARVEST" then
        if not hasAttachedHeader(vehicle) then
            AFDSafetyGuard.stats.rejected = AFDSafetyGuard.stats.rejected + 1
            return false, "harvester has no header attached"
        end
        if getCombineFillPercent(vehicle) >= 95 then
            AFDSafetyGuard.stats.rejected = AFDSafetyGuard.stats.rejected + 1
            return false, "harvester tank is full (>=95%)"
        end
    else
        -- Check approximate HP compatibility for pulled implements
        local reqHp = getMaxRequiredPowerHp(vehicle)
        local availHp = getTractorPowerHp(vehicle)
        if reqHp > 0 and availHp < (reqHp * 0.85) then
            AFDSafetyGuard.stats.rejected = AFDSafetyGuard.stats.rejected + 1
            return false, string.format("insufficient HP (%.0f < %.0f)", availHp, reqHp)
        end
        -- Prevent dispatching empty fertilizer/seeder when helper auto-buy is OFF
        if (task.taskType == "FERTILIZE" or task.taskType == "SEED") and not AFDConfig.get("autoRefill") then
            local hasMaterial = false
            pcall(function()
                for _, att in ipairs(vehicle:getAttachedImplements() or {}) do
                    local obj = att.object
                    if obj ~= nil and obj.getFillUnits ~= nil and obj.getFillUnitFillLevelPercentage ~= nil then
                        for idx, _ in pairs(obj:getFillUnits() or {}) do
                            if (obj:getFillUnitFillLevelPercentage(idx) or 0) > 0.01 then
                                hasMaterial = true
                                break
                            end
                        end
                    end
                end
            end)
            if not hasMaterial then
                AFDSafetyGuard.stats.rejected = AFDSafetyGuard.stats.rejected + 1
                return false, "implement empty and autoRefill OFF"
            end
        end
    end

    return true, nil
end

local function isVehicleFlipped(vehicle)
    if vehicle == nil or vehicle.rootNode == nil or localDirectionToWorld == nil then
        return false
    end
    local flipped = false
    pcall(function()
        local _, upY, _ = localDirectionToWorld(vehicle.rootNode, 0, 1, 0)
        if upY ~= nil and upY < 0.55 then
            flipped = true
        end
    end)
    return flipped
end

-- Collect vehicle and all implements/trailers coupled in the same train
local function getCoupledRoot(vehicle)
    if vehicle == nil then return nil end
    if vehicle.getRootVehicle ~= nil then
        local ok, root = pcall(function() return vehicle:getRootVehicle() end)
        if ok and root ~= nil then
            return root
        end
    end
    return vehicle
end

local function isSameVehicleTrain(a, b)
    if a == nil or b == nil then return false end
    if a == b then return true end
    local rootA = getCoupledRoot(a)
    local rootB = getCoupledRoot(b)
    if rootA ~= nil and rootB ~= nil and rootA == rootB then
        return true
    end
    return false
end

-- Returns (isBlocked, blockingVehicle)
local function isVehicleBlockedAhead(vehicle, allVehicles)
    if vehicle.rootNode == nil or getWorldTranslation == nil or localDirectionToWorld == nil then
        return false, nil
    end
    local blocked = false
    local blocker = nil
    pcall(function()
        local vx, _, vz = getWorldTranslation(vehicle.rootNode)
        local fx, _, fz = localDirectionToWorld(vehicle.rootNode, 0, 0, 1)
        local fLen = math.sqrt(fx * fx + fz * fz)
        if fLen < 0.001 then return end
        fx, fz = fx / fLen, fz / fLen

        for _, other in ipairs(allVehicles) do
            -- CRITICAL: Ignore self AND all implements/headers/trailers attached to the same tractor/harvester!
            if not isSameVehicleTrain(vehicle, other) and not other.isDeleted and other.rootNode ~= nil then
                local ox, _, oz = getWorldTranslation(other.rootNode)
                local dx, dz = ox - vx, oz - vz
                local distSq = dx * dx + dz * dz
                if distSq > 1.5 and distSq < (AFDSafetyGuard.YIELD_DISTANCE_M * AFDSafetyGuard.YIELD_DISTANCE_M) then
                    local dist = math.sqrt(distSq)
                    local dot = (dx / dist) * fx + (dz / dist) * fz
                    -- Only trigger on vehicles actually in the front cone (~63 deg)
                    if dot > 0.45 then
                        blocked = true
                        blocker = getCoupledRoot(other) or other
                        return
                    end
                end
            end
        end
    end)
    return blocked, blocker
end

-- Pick the most open escape direction around blocker (Right, Left, Forward, Reverse)
local function findClearStepAsideTarget(activeVehicle, blocker, allVehicles)
    local tx, tz = nil, nil
    pcall(function()
        local bx, _, bz = getWorldTranslation(blocker.rootNode)
        local fx, _, fz = localDirectionToWorld(activeVehicle.rootNode, 0, 0, 1)
        local fLen = math.sqrt(fx * fx + fz * fz)
        if fLen < 0.001 then return end
        fx, fz = fx / fLen, fz / fLen

        local d = AFDSafetyGuard.STEP_ASIDE_DIST_M
        local candidates = {
            { x = bx + fz * d,  z = bz - fx * d },  -- Right of active path
            { x = bx - fz * d,  z = bz + fx * d },  -- Left of active path
            { x = bx + fx * d,  z = bz + fz * d },  -- Forward along path
            { x = bx - fx * d,  z = bz - fz * d },  -- Reverse along path
        }

        local bestClearance = -1
        for _, cand in ipairs(candidates) do
            local minDist = math.huge
            for _, other in ipairs(allVehicles or {}) do
                if not isSameVehicleTrain(blocker, other) and not other.isDeleted and other.rootNode ~= nil then
                    local ox, _, oz = getWorldTranslation(other.rootNode)
                    local dist = math.sqrt((ox - cand.x) ^ 2 + (oz - cand.z) ^ 2)
                    if dist < minDist then
                        minDist = dist
                    end
                end
            end
            if minDist > bestClearance then
                bestClearance = minDist
                tx, tz = cand.x, cand.z
            end
        end
    end)
    return tx, tz
end

-- Request an idle owned vehicle to physically drive clear using FS22's real AIJobGoTo pathfinder
local function triggerStepAside(activeVehicle, blocker, farmId, allVehicles)
    if blocker == nil or blocker.isDeleted then return false end

    local now = g_time or 0
    if (AFDSafetyGuard.stepAsideCooldowns[blocker.id] or 0) > now then
        return false
    end

    local owner = blocker.getOwnerFarmId ~= nil and blocker:getOwnerFarmId() or 0
    if owner ~= farmId then return false end
    if blocker.spec_drivable == nil or blocker.spec_motorized == nil then return false end
    if blocker.getIsEntered ~= nil and blocker:getIsEntered() then return false end

    local isBlockerActive = (blocker.getIsAIActive ~= nil and blocker:getIsAIActive())
        or (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(blocker.id))
    if isBlockerActive then return false end

    if g_currentMission == nil or g_currentMission.aiSystem == nil or not g_currentMission.aiSystem.isServer then
        return false
    end
    if g_currentMission.aiSystem.getAILimitedReached ~= nil and g_currentMission.aiSystem:getAILimitedReached() then
        return false
    end
    if g_currentMission.aiJobTypeManager == nil or AIJobType == nil or AIJobType.GOTO == nil then
        return false
    end

    local tx, tz = findClearStepAsideTarget(activeVehicle, blocker, allVehicles)
    if tx == nil or tz == nil then return false end

    -- Always set cooldown first so a single parked tractor never spams Aside: 54!
    AFDSafetyGuard.stepAsideCooldowns[blocker.id] = now + AFDSafetyGuard.STEP_ASIDE_COOLDOWN_MS

    local ok, started = pcall(function()
        local job = g_currentMission.aiJobTypeManager:createJob(AIJobType.GOTO)
        if job == nil then return false end
        if job.getIsAvailableForVehicle ~= nil and not job:getIsAvailableForVehicle(blocker) then
            return false
        end

        local bx, _, bz = getWorldTranslation(blocker.rootNode)
        local dx, dz = tx - bx, tz - bz
        local angle = 0
        if (dx * dx + dz * dz) > 0.01 and MathUtil ~= nil and MathUtil.getYRotationFromDirection ~= nil then
            angle = MathUtil.getYRotationFromDirection(dx, dz)
        end

        job.vehicleParameter:setVehicle(blocker)
        job.positionAngleParameter:setPosition(tx, tz)
        job.positionAngleParameter:setAngle(angle)

        local isValid = job:validate(farmId)
        if not isValid then return false end
        if job.getIsStartable ~= nil and not job:getIsStartable(nil) then return false end

        job:setValues()
        g_currentMission.aiSystem:startJob(job, farmId)
        return true
    end)

    if ok and started then
        AFDSafetyGuard.stats.steppedAside = AFDSafetyGuard.stats.steppedAside + 1
        local bName = blocker.getName ~= nil and blocker:getName() or "Idle Vehicle"
        AutoFarmDirector.log("Auto Step-Aside (AIJobGoTo) dispatched for: " .. bName)
        return true
    end
    return false
end

local function updateStepAsideJobs(dt)
    -- Native AIJobGoTo drives itself through FS22's physics & pathfinder; nothing to tick here!
end

-- Periodic safety tick: handles player-override unlock, yield-to-resume, and stuck detection
function AFDSafetyGuard.tick(dt)
    if g_currentMission == nil or g_currentMission.vehicles == nil then
        return
    end

    local yieldingCount = 0
    local stuckCount = 0
    local farmId = AFDFieldScanner.getPlayerFarmId()
    local allVehicles = g_currentMission.vehicles

    -- 1. Release locks for any vehicle the player jumped into
    if AFDTaskQueue ~= nil and AFDTaskQueue.locks ~= nil then
        local toUnlock = {}
        for fieldId, lock in pairs(AFDTaskQueue.locks) do
            for _, v in ipairs(allVehicles) do
                if v.id == lock.vehicleId and v.getIsEntered ~= nil and v:getIsEntered() then
                    table.insert(toUnlock, fieldId)
                    AutoFarmDirector.log(string.format("Player override: released lock on Field %d", fieldId))
                    break
                end
            end
        end
        for _, fieldId in ipairs(toUnlock) do
            AFDTaskQueue.unlockField(fieldId)
        end
    end

    -- 2. Drive any idle vehicles currently stepping aside
    updateStepAsideJobs(dt)

    -- 3. Monitor ONLY drivable motorized root vehicles (never attached headers/cultivators/trailers!)
    for _, v in ipairs(allVehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        local isRootDrivable = (v.spec_drivable ~= nil and v.spec_motorized ~= nil)
        local isAI = (v.getIsAIActive ~= nil and v:getIsAIActive()) or (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id))
        if owner == farmId and not v.isDeleted and isRootDrivable and isAI then
            local st = AFDSafetyGuard.vehicleStates[v.id]
            local x, z = 0, 0
            pcall(function()
                x, _, z = getWorldTranslation(v.rootNode)
            end)

            if st == nil then
                st = { x = x, z = z, idleMs = 0, retries = 0, yielding = false, stuck = false, recoveryMs = 0, recoveryDir = 1 }
                AFDSafetyGuard.vehicleStates[v.id] = st
            end

            -- Stop immediately if vehicle is flipped/tipped over (stops BOTH WaypointDriver & native AI!)
            if isVehicleFlipped(v) then
                if AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id) then
                    AFDWaypointDriver.stopCourse(v.id, "vehicle tipped/flipped")
                end
                pcall(function()
                    if v.stopCurrentAIJob ~= nil then
                        v:stopCurrentAIJob(AIMessageErrorBlockedByObject and AIMessageErrorBlockedByObject.new() or nil)
                    end
                end)
                if AFDTaskQueue ~= nil and AFDTaskQueue.locks ~= nil then
                    for fieldId, lock in pairs(AFDTaskQueue.locks) do
                        if lock.vehicleId == v.id then
                            AFDTaskQueue.unlockField(fieldId)
                        end
                    end
                end
                st.cooldownUntil = (g_time or 0) + AFDSafetyGuard.RETRY_COOLDOWN_MS
                stuckCount = stuckCount + 1
            elseif (st.recoveryMs or 0) > 0 then
                st.recoveryMs = st.recoveryMs - (dt or 0)
                pcall(function()
                    if AIVehicleUtil ~= nil and AIVehicleUtil.driveInDirection ~= nil then
                        AIVehicleUtil.driveInDirection(v, dt, 35, 1, 0.5, 5, true, false, 0.5 * st.recoveryDir, -0.86, 5, 1.0)
                    end
                end)
                if st.recoveryMs <= 0 then
                    st.recoveryMs = 0
                    st.idleMs = 0
                    st.x, st.z = x, z
                end
                stuckCount = stuckCount + 1
            else
            local blocked, blocker = isVehicleBlockedAhead(v, allVehicles)
            if blocked then
                if not st.yielding then
                    st.yielding = true
                    local vName = v.getName ~= nil and v:getName() or "Vehicle"
                    AutoFarmDirector.log("Yielding for obstacle ahead: " .. vName)
                end
                -- If the blocking vehicle is one of our idle parked vehicles, move it aside automatically!
                triggerStepAside(v, blocker, farmId, allVehicles)
                -- Only force-brake our custom WaypointDriver (let native AI steer itself smoothly around obstacles)
                if AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id) then
                    pcall(function()
                        if v.setAccelerationPedalInput ~= nil then
                            v:setAccelerationPedalInput(0)
                        end
                        if v.setBrakePedalInput ~= nil then
                            v:setBrakePedalInput(1)
                        end
                    end)
                end
                st.idleMs = 0 -- do NOT count yielding as stuck
                yieldingCount = yieldingCount + 1
            else
                if st.yielding then
                    st.yielding = false
                    pcall(function()
                        if v.setBrakePedalInput ~= nil then
                            v:setBrakePedalInput(0)
                        end
                    end)
                    local vName = v.getName ~= nil and v:getName() or "Vehicle"
                    AutoFarmDirector.log("Path clear, resuming: " .. vName)
                end

                local moved = math.sqrt((x - st.x) * (x - st.x) + (z - st.z) * (z - st.z))
                if moved >= AFDSafetyGuard.STUCK_MIN_MOVE_M then
                    st.x = x
                    st.z = z
                    st.idleMs = 0
                    st.retries = 0
                    st.stuck = false
                else
                    st.idleMs = st.idleMs + (dt or 0)
                    if st.idleMs >= AFDSafetyGuard.STUCK_TIME_MS then
                        st.idleMs = 0
                        st.retries = st.retries + 1
                        st.stuck = true
                        local vName = v.getName ~= nil and v:getName() or "Vehicle"
                        AutoFarmDirector.log(string.format("Stuck detected (%d/%d): %s", st.retries, AFDSafetyGuard.MAX_STUCK_RETRIES, vName))
                        if st.retries < AFDSafetyGuard.MAX_STUCK_RETRIES then
                            -- Trigger physical Reverse + Steer recovery maneuver
                            st.recoveryMs = AFDSafetyGuard.RECOVERY_DURATION_MS
                            st.recoveryDir = (st.retries % 2 == 1) and 1 or -1
                            AutoFarmDirector.log(string.format("Starting reverse recovery maneuver for %s", vName))
                        else
                            if g_currentMission.showBlinkingWarning ~= nil then
                                g_currentMission:showBlinkingWarning(
                                    string.format("AFD: %s is stuck — check vehicle!", vName),
                                    3000
                                )
                            end
                            -- Release any field lock AND stop both WaypointDriver & native AI job cleanly
                            if AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id) then
                                AFDWaypointDriver.stopCourse(v.id, "stuck max retries")
                            end
                            pcall(function()
                                if v.stopCurrentAIJob ~= nil then
                                    v:stopCurrentAIJob(AIMessageErrorBlockedByObject and AIMessageErrorBlockedByObject.new() or nil)
                                end
                            end)
                            if AFDTaskQueue ~= nil and AFDTaskQueue.locks ~= nil then
                                for fieldId, lock in pairs(AFDTaskQueue.locks) do
                                    if lock.vehicleId == v.id then
                                        AFDTaskQueue.unlockField(fieldId)
                                    end
                                end
                            end
                            st.retries = 0
                            st.stuck = false
                            st.cooldownUntil = (g_time or 0) + AFDSafetyGuard.RETRY_COOLDOWN_MS
                        end
                    end
                end
                if st.stuck then
                    stuckCount = stuckCount + 1
                end
            end
            end
        else
            AFDSafetyGuard.vehicleStates[v.id] = nil
        end
    end

    AFDSafetyGuard.stats.yielding = yieldingCount
    AFDSafetyGuard.stats.stuck = stuckCount
end

function AFDSafetyGuard.getStatusSummary()
    local s = AFDSafetyGuard.stats
    return string.format("Yield: %d | Stuck: %d | Aside: %d | Guard: %d", s.yielding, s.stuck, s.steppedAside, s.rejected)
end
