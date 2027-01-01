-- AutoFarmDirector - Bale Automation Manager
-- Detects Round vs Square balers and matching bale loaders,
-- preventing Round/Square loader mismatches.

AFDBaleManager = {}
AFDBaleManager.lastSummary = "Idle"

local function detectBaleShape(vehicle)
    if vehicle == nil then return nil end
    local name = string.lower(tostring((vehicle.getName and vehicle:getName()) or vehicle.typeName or ""))
    local isRound = false
    local isSquare = false

    pcall(function()
        if vehicle.spec_baler ~= nil and vehicle.spec_baler.baleTypes ~= nil then
            for _, bt in ipairs(vehicle.spec_baler.baleTypes) do
                if bt.isRoundbale then
                    isRound = true
                else
                    isSquare = true
                end
            end
        end
    end)

    if not isRound and not isSquare then
        if string.find(name, "round") or string.find(name, "rbm") or string.find(name, "zr5") then
            isRound = true
        elseif string.find(name, "square") or string.find(name, "quadrant") or string.find(name, "arcusin") then
            isSquare = true
        end
    end

    if isRound and not isSquare then return "ROUND" end
    if isSquare and not isRound then return "SQUARE" end
    return nil
end

function AFDBaleManager.scanEquipment()
    local balers = { ROUND = {}, SQUARE = {} }
    local loaders = { ROUND = {}, SQUARE = {} }

    if g_currentMission == nil or g_currentMission.vehicles == nil then
        return balers, loaders
    end

    local farmId = AFDFieldScanner.getPlayerFarmId()
    for _, v in ipairs(g_currentMission.vehicles) do
        local owner = v.getOwnerFarmId ~= nil and v:getOwnerFarmId() or 0
        if owner == farmId and not v.isDeleted then
            if v.spec_baler ~= nil then
                local shape = detectBaleShape(v)
                if shape ~= nil then
                    table.insert(balers[shape], v)
                end
            elseif v.spec_baleLoader ~= nil then
                local shape = detectBaleShape(v)
                if shape ~= nil then
                    table.insert(loaders[shape], v)
                end
            end
        end
    end

    return balers, loaders
end

function AFDBaleManager.getMatchingLoader(balerVehicle)
    local shape = detectBaleShape(balerVehicle)
    if shape == nil then
        return nil, nil
    end
    local _, loaders = AFDBaleManager.scanEquipment()
    local list = loaders[shape] or {}
    if #list > 0 then
        return list[1], shape
    end
    return nil, shape
end

function AFDBaleManager.tick()
    if not AFDConfig.get("enabled") or not AFDConfig.get("autoBale") then
        return
    end
    local balers, loaders = AFDBaleManager.scanEquipment()
    AFDBaleManager.lastSummary = string.format(
        "Balers(R:%d S:%d) Loaders(R:%d S:%d)",
        #balers.ROUND, #balers.SQUARE, #loaders.ROUND, #loaders.SQUARE
    )
end
