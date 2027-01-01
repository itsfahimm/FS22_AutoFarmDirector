-- AutoFarmDirector - Priority Task Queue & Field Lock Manager
-- Builds a prioritized list of fieldwork tasks based on active Config modules
-- and ensures only one vehicle is assigned to each field at a time.

AFDTaskQueue = {}
AFDTaskQueue.tasks = {}
AFDTaskQueue.locks = {}  -- [fieldId] = { vehicleId = id, taskType = "HARVEST", assignedAt = time }

AFDTaskQueue.PRIORITY = {
    HARVEST   = 1,
    WEED      = 2,
    CULTIVATE = 3,
    SEED      = 4,
    FERTILIZE = 5,
}

local TASK_TO_CONFIG = {
    HARVEST   = "autoHarvest",
    WEED      = "autoWeed",
    CULTIVATE = "autoCultivate",
    SEED      = "autoSeed",
    FERTILIZE = "autoFertilize",
}

function AFDTaskQueue.clear()
    AFDTaskQueue.tasks = {}
    AFDTaskQueue.locks = {}
end

function AFDTaskQueue.isFieldLocked(fieldId)
    return AFDTaskQueue.locks[fieldId] ~= nil
end

function AFDTaskQueue.lockField(fieldId, vehicleId, taskType)
    AFDTaskQueue.locks[fieldId] = {
        vehicleId = vehicleId,
        taskType = taskType,
        assignedAt = g_time or 0,
    }
end

function AFDTaskQueue.unlockField(fieldId)
    AFDTaskQueue.locks[fieldId] = nil
end

function AFDTaskQueue.releaseLocksForInactiveVehicles(activeVehicleIds)
    local toRelease = {}
    for fieldId, lock in pairs(AFDTaskQueue.locks) do
        if not activeVehicleIds[lock.vehicleId] then
            table.insert(toRelease, fieldId)
        end
    end
    for _, fieldId in ipairs(toRelease) do
        AFDTaskQueue.locks[fieldId] = nil
    end
end

function AFDTaskQueue.getPendingCount()
    return #AFDTaskQueue.tasks
end

function AFDTaskQueue.getActiveLockCount()
    local count = 0
    for _ in pairs(AFDTaskQueue.locks) do
        count = count + 1
    end
    return count
end

local function isModuleEnabled(taskType)
    local cfgKey = TASK_TO_CONFIG[taskType]
    if cfgKey == nil then
        return false
    end
    return AFDConfig.get(cfgKey) == true
end

function AFDTaskQueue.rebuild(fieldScanResult)
    local newTasks = {}
    local fields = (fieldScanResult and fieldScanResult.fields) or {}

    for _, field in ipairs(fields) do
        local fieldId = field.fieldId
        if not AFDTaskQueue.isFieldLocked(fieldId) then
            local taskType = nil

            if field.readyToHarvest and isModuleEnabled("HARVEST") then
                taskType = "HARVEST"
            elseif (field.weedState or 0) > 0 and isModuleEnabled("WEED") then
                taskType = "WEED"
            elseif field.status == "NEEDS_CULTIVATE" and isModuleEnabled("CULTIVATE") then
                taskType = "CULTIVATE"
            elseif field.status == "CULTIVATED" and isModuleEnabled("SEED") then
                taskType = "SEED"
            elseif field.status == "GROWING" and (field.sprayLevel or 0) < 2 and isModuleEnabled("FERTILIZE") then
                taskType = "FERTILIZE"
            end

            if taskType ~= nil then
                table.insert(newTasks, {
                    fieldId = fieldId,
                    farmlandId = field.farmlandId,
                    taskType = taskType,
                    priority = AFDTaskQueue.PRIORITY[taskType] or 99,
                    posX = field.posX or 0,
                    posZ = field.posZ or 0,
                    fruitName = field.fruitName or "NONE",
                    areaHa = field.areaHa or 0,
                })
            end
        end
    end

    table.sort(newTasks, function(a, b)
        if a.priority ~= b.priority then
            return a.priority < b.priority
        end
        return (a.fieldId or 0) < (b.fieldId or 0)
    end)

    AFDTaskQueue.tasks = newTasks
    return newTasks
end
