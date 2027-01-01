-- AutoFarmDirector - Vehicle Registry
-- Tracks owned vehicles, classifies roles/implements, and detects idle vs active AI.

AFDVehicleRegistry = {}
AFDVehicleRegistry.lastScan = {
    total = 0,
    idle = 0,
    active = 0,
    tractors = 0,
    harvesters = 0,
    implements = 0,
    vehicles = {},
}

local function classifyVehicle(vehicle)
    local typeName = string.lower(vehicle.typeName or "")
    local specNames = {}

    if vehicle.spec_combine ~= nil or string.find(typeName, "combine") then
        return "HARVESTER"
    end
    if vehicle.spec_drivable ~= nil and vehicle.spec_motorized ~= nil then
        if string.find(typeName, "tractor") then
            return "TRACTOR"
        end
        if string.find(typeName, "car") or string.find(typeName, "truck") then
            return "TRANSPORT"
        end
        return "DRIVABLE"
    end
    if vehicle.spec_cultivator ~= nil then
        table.insert(specNames, "CULTIVATOR")
    end
    if vehicle.spec_sowingMachine ~= nil then
        table.insert(specNames, "SEEDER")
    end
    if vehicle.spec_sprayer ~= nil then
        table.insert(specNames, "SPRAYER")
    end
    if vehicle.spec_weeder ~= nil then
        table.insert(specNames, "WEEDER")
    end
    if vehicle.spec_trailer ~= nil or vehicle.spec_dischargeable ~= nil then
        table.insert(specNames, "TRAILER")
    end

    if #specNames > 0 then
        return table.concat(specNames, "+")
    end
    return "IMPLEMENT"
end

function AFDVehicleRegistry.scan()
    local result = {
        total = 0,
        idle = 0,
        active = 0,
        tractors = 0,
        harvesters = 0,
        implements = 0,
        vehicles = {},
    }

    if g_currentMission == nil or g_currentMission.vehicles == nil then
        AFDVehicleRegistry.lastScan = result
        return result
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()

    for _, vehicle in ipairs(g_currentMission.vehicles) do
        local owner = vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() or 0
        if owner == farmId and not vehicle.isDeleted then
            local role = classifyVehicle(vehicle)
            local isAIActive = false
            local isControlled = false

            if vehicle.getIsAIActive ~= nil then
                isAIActive = vehicle:getIsAIActive() and true or false
            end
            if vehicle.getIsEntered ~= nil then
                isControlled = vehicle:getIsEntered() and true or false
            end

            local isBusy = isAIActive or isControlled
            local entry = {
                id = vehicle.id,
                name = vehicle.getName ~= nil and vehicle:getName() or (vehicle.typeName or "Unknown"),
                typeName = vehicle.typeName or "unknown",
                role = role,
                isAIActive = isAIActive,
                isControlled = isControlled,
                isBusy = isBusy,
            }

            table.insert(result.vehicles, entry)
            result.total = result.total + 1

            if role == "HARVESTER" then
                result.harvesters = result.harvesters + 1
            elseif role == "TRACTOR" then
                result.tractors = result.tractors + 1
            elseif role ~= "DRIVABLE" and role ~= "TRANSPORT" then
                result.implements = result.implements + 1
            end

            if isBusy then
                result.active = result.active + 1
            else
                result.idle = result.idle + 1
            end
        end
    end

    AFDVehicleRegistry.lastScan = result
    return result
end
