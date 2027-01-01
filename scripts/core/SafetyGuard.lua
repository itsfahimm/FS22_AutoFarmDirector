-- AutoFarmDirector - Safety & Prevention Engine (Layer 1)
-- Handles:
--   1. Strict pre-dispatch validation (header attached, sufficient HP, tank not full, no duplicate lock)
--   2. Collision / Yield Watchdog (detects blocking vehicles ahead, pauses safely, resumes when clear)
--   3. Stuck detection with retry cap (prevents infinite reverse/forward loops)
--   4. Player-override auto-unlock (entering an active vehicle releases its lock)

AFDSafetyGuard = {}
AFDSafetyGuard.YIELD_DISTANCE_M  = 10.0   -- Distance ahead to detect blocking vehicle
AFDSafetyGuard.STUCK_TIME_MS     = 20000  -- 20s without movement triggers stuck warning
AFDSafetyGuard.STUCK_MIN_MOVE_M  = 0.5    -- Minimum displacement to count as moving
AFDSafetyGuard.MAX_STUCK_RETRIES = 2

AFDSafetyGuard.vehicleStates = {} -- [vehicleId] = { x, z, idleMs, retries, yielding, stuck }
AFDSafetyGuard.stats = {
    yielding = 0,
    stuck = 0,
    rejected = 0,
}

function AFDSafetyGuard.reset()
    AFDSafetyGuard.vehicleStates = {}
    AFDSafetyGuard.stats = { yielding = 0, stuck = 0, rejected = 0 }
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
    end

    return true, nil
end

local function isVehicleBlockedAhead(vehicle, allVehicles)
    if vehicle.rootNode == nil or getWorldTranslation == nil or localDirectionToWorld == nil then
        return false
    end
    local blocked = false
    pcall(function()
        local vx, _, vz = getWorldTranslation(vehicle.rootNode)
        local fx, _, fz = localDirectionToWorld(vehicle.rootNode, 0, 0, 1)
        local fLen = math.sqrt(fx * fx + fz * fz)
        if fLen < 0.001 then return end
        fx, fz = fx / fLen, fz / fLen

        for _, other in ipairs(allVehicles) do
            if other ~= vehicle and not other.isDeleted and other.rootNode ~= nil then
                local ox, _, oz = getWorldTranslation(other.rootNode)
                local dx, dz = ox - vx, oz - vz
                local distSq = dx * dx + dz * dz
                if distSq > 1.0 and distSq < (AFDSafetyGuard.YIELD_DISTANCE_M * AFDSafetyGuard.YIELD_DISTANCE_M) then
                    local dist = math.sqrt(distSq)
                    local dot = (dx / dist) * fx + (dz / dist) * fz
                    -- Only consider objects in front cone (~45 deg)
                    if dot > 0.70 then
                        blocked = true
                        return
                    end
                end
            end
        end
    end)
    return blocked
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

    -- 2. Monitor active AI vehicles for collision yield & stuck state
    for _, v in ipairs(allVehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        local isAI = (v.getIsAIActive ~= nil and v:getIsAIActive()) or (AFDWaypointDriver ~= nil and AFDWaypointDriver.isDriving(v.id))
        if owner == farmId and not v.isDeleted and isAI then
            local st = AFDSafetyGuard.vehicleStates[v.id]
            local x, z = 0, 0
            pcall(function()
                x, _, z = getWorldTranslation(v.rootNode)
            end)

            if st == nil then
                st = { x = x, z = z, idleMs = 0, retries = 0, yielding = false, stuck = false }
                AFDSafetyGuard.vehicleStates[v.id] = st
            end

            local blocked = isVehicleBlockedAhead(v, allVehicles)
            if blocked then
                if not st.yielding then
                    st.yielding = true
                    local vName = v.getName ~= nil and v:getName() or "Vehicle"
                    AutoFarmDirector.log("Yielding for obstacle ahead: " .. vName)
                end
                -- Actively hold/brake safely while obstacle is in front cone
                pcall(function()
                    if v.setAccelerationPedalInput ~= nil then
                        v:setAccelerationPedalInput(0)
                    end
                    if v.setBrakePedalInput ~= nil then
                        v:setBrakePedalInput(1)
                    end
                end)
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
                        if st.retries >= AFDSafetyGuard.MAX_STUCK_RETRIES then
                            if g_currentMission.showBlinkingWarning ~= nil then
                                g_currentMission:showBlinkingWarning(
                                    string.format("AFD: %s is stuck — check vehicle!", vName),
                                    3000
                                )
                            end
                            -- Release any field lock so it does not stay deadlocked
                            if AFDTaskQueue ~= nil and AFDTaskQueue.locks ~= nil then
                                for fieldId, lock in pairs(AFDTaskQueue.locks) do
                                    if lock.vehicleId == v.id then
                                        AFDTaskQueue.unlockField(fieldId)
                                    end
                                end
                            end
                        end
                    end
                end
                if st.stuck then
                    stuckCount = stuckCount + 1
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
    return string.format("Yield: %d | Stuck: %d | Guarded: %d", s.yielding, s.stuck, s.rejected)
end
