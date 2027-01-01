-- AutoFarmDirector - State Persistence (Layer 4)
-- Saves and restores active field locks and custom road waypoint graph per savegame.

AFDStatePersistence = {}
AFDStatePersistence.FILENAME = "autoFarmDirectorState.xml"

function AFDStatePersistence.save(savegameDirectory)
    if savegameDirectory == nil then
        return false
    end

    local path = savegameDirectory .. "/" .. AFDStatePersistence.FILENAME
    local ok = pcall(function()
        local xmlFile = createXMLFile("AFDStateXML", path, "autoFarmDirectorState")
        if xmlFile == nil or xmlFile == 0 then
            return
        end

        -- 1. Save active field locks
        if AFDTaskQueue ~= nil and AFDTaskQueue.locks ~= nil then
            local i = 0
            for fieldId, lock in pairs(AFDTaskQueue.locks) do
                local key = string.format("autoFarmDirectorState.locks.lock(%d)", i)
                setXMLInt(xmlFile, key .. "#fieldId", fieldId)
                setXMLInt(xmlFile, key .. "#vehicleId", lock.vehicleId or 0)
                setXMLString(xmlFile, key .. "#taskType", tostring(lock.taskType or ""))
                i = i + 1
            end
        end

        -- 2. Save custom road waypoint graph
        if AFDRoadNavigator ~= nil and AFDRoadNavigator.nodes ~= nil then
            local i = 0
            for id, node in pairs(AFDRoadNavigator.nodes) do
                local key = string.format("autoFarmDirectorState.roadGraph.node(%d)", i)
                setXMLInt(xmlFile, key .. "#id", id)
                setXMLFloat(xmlFile, key .. "#x", node.x or 0)
                setXMLFloat(xmlFile, key .. "#z", node.z or 0)
                setXMLString(xmlFile, key .. "#label", tostring(node.label or ""))

                local e = 0
                for _, edge in ipairs(node.neighbors or {}) do
                    local eKey = string.format("%s.edge(%d)", key, e)
                    setXMLInt(xmlFile, eKey .. "#to", edge.id or 0)
                    setXMLFloat(xmlFile, eKey .. "#cost", edge.cost or 0)
                    e = e + 1
                end
                i = i + 1
            end
        end

        saveXMLFile(xmlFile)
        delete(xmlFile)
    end)

    return ok
end

function AFDStatePersistence.load(savegameDirectory)
    if savegameDirectory == nil then
        return false
    end

    local path = savegameDirectory .. "/" .. AFDStatePersistence.FILENAME
    if not fileExists(path) then
        return false
    end

    local ok = pcall(function()
        local xmlFile = loadXMLFile("AFDStateXML", path)
        if xmlFile == nil or xmlFile == 0 then
            return
        end

        -- 1. Restore active field locks
        if AFDTaskQueue ~= nil then
            AFDTaskQueue.locks = {}
            local i = 0
            while true do
                local key = string.format("autoFarmDirectorState.locks.lock(%d)", i)
                if not hasXMLProperty(xmlFile, key) then
                    break
                end
                local fieldId = getXMLInt(xmlFile, key .. "#fieldId")
                local vehicleId = getXMLInt(xmlFile, key .. "#vehicleId")
                local taskType = getXMLString(xmlFile, key .. "#taskType") or ""
                if fieldId ~= nil and vehicleId ~= nil and vehicleId > 0 then
                    AFDTaskQueue.lockField(fieldId, vehicleId, taskType)
                end
                i = i + 1
            end
        end

        -- 2. Restore custom road waypoint graph
        if AFDRoadNavigator ~= nil then
            AFDRoadNavigator.clearGraph()
            local maxId = 0
            local i = 0
            while true do
                local key = string.format("autoFarmDirectorState.roadGraph.node(%d)", i)
                if not hasXMLProperty(xmlFile, key) then
                    break
                end
                local id = getXMLInt(xmlFile, key .. "#id")
                local x = getXMLFloat(xmlFile, key .. "#x") or 0
                local z = getXMLFloat(xmlFile, key .. "#z") or 0
                local label = getXMLString(xmlFile, key .. "#label") or ""
                if id ~= nil then
                    local neighbors = {}
                    local e = 0
                    while true do
                        local eKey = string.format("%s.edge(%d)", key, e)
                        if not hasXMLProperty(xmlFile, eKey) then
                            break
                        end
                        local toId = getXMLInt(xmlFile, eKey .. "#to")
                        local cost = getXMLFloat(xmlFile, eKey .. "#cost") or 0
                        if toId ~= nil then
                            table.insert(neighbors, { id = toId, cost = cost })
                        end
                        e = e + 1
                    end
                    AFDRoadNavigator.nodes[id] = {
                        id = id,
                        x = x,
                        z = z,
                        label = label,
                        neighbors = neighbors,
                    }
                    if id > maxId then
                        maxId = id
                    end
                end
                i = i + 1
            end
            AFDRoadNavigator.nextNodeId = maxId + 1
        end

        delete(xmlFile)
    end)

    return ok
end
