-- AutoFarmDirector - Standalone Road Navigator (Layer 3)
-- Provides:
--   1. Lightweight road waypoint graph + A* shortest-path routing
--   2. Right-of-Way deadlock resolver (Loaded > Harvester > Empty > lowest vehicle.id)
--   3. Road-accessible sell-point selector (skips train/off-map sell points)

AFDRoadNavigator = {}
AFDRoadNavigator.nodes = {}      -- [id] = { id, x, z, label, neighbors = { { id, cost }, ... } }
AFDRoadNavigator.nextNodeId = 1
AFDRoadNavigator.isRecording = false
AFDRoadNavigator.lastRecordedNodeId = nil
AFDRoadNavigator.lastRecordedX = 0
AFDRoadNavigator.lastRecordedZ = 0
AFDRoadNavigator.RECORD_SPACING_M = 10.0

function AFDRoadNavigator.clearGraph()
    AFDRoadNavigator.nodes = {}
    AFDRoadNavigator.nextNodeId = 1
    AFDRoadNavigator.isRecording = false
    AFDRoadNavigator.lastRecordedNodeId = nil
end

function AFDRoadNavigator.toggleRecording()
    if AFDRoadNavigator.isRecording then
        AFDRoadNavigator.isRecording = false
        AFDRoadNavigator.lastRecordedNodeId = nil
        AutoFarmDirector.log("Road recording stopped. Total nodes: " .. tostring(AFDRoadNavigator.getNodeCount()))
        if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
            g_currentMission:showBlinkingWarning("AFD Road Recording: OFF (" .. tostring(AFDRoadNavigator.getNodeCount()) .. " nodes)", 2500)
        end
    else
        AFDRoadNavigator.isRecording = true
        AFDRoadNavigator.lastRecordedNodeId = nil
        AutoFarmDirector.log("Road recording started! Drive along roads to record waypoints.")
        if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
            g_currentMission:showBlinkingWarning("AFD Road Recording: ON (Drive to add waypoints)", 2500)
        end
    end
end

function AFDRoadNavigator.getNodeCount()
    local c = 0
    for _ in pairs(AFDRoadNavigator.nodes) do
        c = c + 1
    end
    return c
end

function AFDRoadNavigator.updateRecording()
    if not AFDRoadNavigator.isRecording then
        return
    end
    if g_currentMission == nil or g_currentMission.controlledVehicle == nil then
        return
    end
    local v = g_currentMission.controlledVehicle
    if v.rootNode == nil or getWorldTranslation == nil then
        return
    end
    local x, z = 0, 0
    local ok = pcall(function()
        x, _, z = getWorldTranslation(v.rootNode)
    end)
    if not ok then return end

    if AFDRoadNavigator.lastRecordedNodeId == nil then
        local nearestId, nearestDist = AFDRoadNavigator.findNearestNode(x, z)
        local newId = AFDRoadNavigator.addNode(x, z, "road")
        if nearestId ~= nil and nearestDist <= 18.0 then
            AFDRoadNavigator.connectNodes(nearestId, newId, true)
        end
        AFDRoadNavigator.lastRecordedNodeId = newId
        AFDRoadNavigator.lastRecordedX = x
        AFDRoadNavigator.lastRecordedZ = z
    else
        local dx = x - AFDRoadNavigator.lastRecordedX
        local dz = z - AFDRoadNavigator.lastRecordedZ
        if math.sqrt(dx * dx + dz * dz) >= AFDRoadNavigator.RECORD_SPACING_M then
            local newId = AFDRoadNavigator.addNode(x, z, "road")
            AFDRoadNavigator.connectNodes(AFDRoadNavigator.lastRecordedNodeId, newId, true)
            AFDRoadNavigator.lastRecordedNodeId = newId
            AFDRoadNavigator.lastRecordedX = x
            AFDRoadNavigator.lastRecordedZ = z
        end
    end
end

local function dist2D(ax, az, bx, bz)
    local dx = bx - ax
    local dz = bz - az
    return math.sqrt(dx * dx + dz * dz)
end

function AFDRoadNavigator.addNode(x, z, label)
    local id = AFDRoadNavigator.nextNodeId
    AFDRoadNavigator.nextNodeId = id + 1
    AFDRoadNavigator.nodes[id] = {
        id = id,
        x = x or 0,
        z = z or 0,
        label = label or "",
        neighbors = {},
    }
    return id
end

function AFDRoadNavigator.connectNodes(aId, bId, bidirectional)
    local a = AFDRoadNavigator.nodes[aId]
    local b = AFDRoadNavigator.nodes[bId]
    if a == nil or b == nil then
        return false
    end
    local cost = dist2D(a.x, a.z, b.x, b.z)
    table.insert(a.neighbors, { id = bId, cost = cost })
    if bidirectional ~= false then
        table.insert(b.neighbors, { id = aId, cost = cost })
    end
    return true
end

function AFDRoadNavigator.findNearestNode(x, z)
    local bestId = nil
    local bestDist = math.huge
    for id, node in pairs(AFDRoadNavigator.nodes) do
        local d = dist2D(x, z, node.x, node.z)
        if d < bestDist then
            bestDist = d
            bestId = id
        end
    end
    return bestId, bestDist
end

-- A* shortest path over the road waypoint graph
function AFDRoadNavigator.findPath(startId, goalId)
    local startNode = AFDRoadNavigator.nodes[startId]
    local goalNode = AFDRoadNavigator.nodes[goalId]
    if startNode == nil or goalNode == nil then
        return nil
    end

    local openSet = { [startId] = true }
    local cameFrom = {}
    local gScore = { [startId] = 0 }
    local fScore = { [startId] = dist2D(startNode.x, startNode.z, goalNode.x, goalNode.z) }

    while true do
        local current = nil
        local lowestF = math.huge
        for id in pairs(openSet) do
            local f = fScore[id] or math.huge
            if f < lowestF then
                lowestF = f
                current = id
            end
        end

        if current == nil then
            return nil -- No path found
        end

        if current == goalId then
            local path = {}
            local step = current
            while step ~= nil do
                table.insert(path, 1, AFDRoadNavigator.nodes[step])
                step = cameFrom[step]
            end
            return path
        end

        openSet[current] = nil
        local curNode = AFDRoadNavigator.nodes[current]
        for _, edge in ipairs(curNode.neighbors) do
            local tentativeG = (gScore[current] or math.huge) + edge.cost
            if tentativeG < (gScore[edge.id] or math.huge) then
                cameFrom[edge.id] = current
                gScore[edge.id] = tentativeG
                local nNode = AFDRoadNavigator.nodes[edge.id]
                fScore[edge.id] = tentativeG + dist2D(nNode.x, nNode.z, goalNode.x, goalNode.z)
                openSet[edge.id] = true
            end
        end
    end
end

-- Priority score for Right-of-Way resolution on narrow roads/bridges
local function getRightOfWayScore(vehicle)
    if vehicle == nil then return 0 end
    local score = 10

    if vehicle.spec_combine ~= nil then
        score = 50
    end

    -- Loaded trailers get highest priority so full grain carts don't stall
    if vehicle.getAttachedImplements ~= nil then
        for _, attached in ipairs(vehicle:getAttachedImplements() or {}) do
            local obj = attached.object
            if obj ~= nil and obj.getFillUnitFillLevelPercentage ~= nil and obj.getFillUnits ~= nil then
                local ok, isLoaded = pcall(function()
                    for idx, _ in pairs(obj:getFillUnits() or {}) do
                        if (obj:getFillUnitFillLevelPercentage(idx) or 0) > 0.10 then
                            return true
                        end
                    end
                    return false
                end)
                if ok and isLoaded then
                    score = 100
                    break
                end
            end
        end
    end

    return score
end

-- Returns (winnerVehicle, yieldVehicle)
function AFDRoadNavigator.resolveRightOfWay(vehicleA, vehicleB)
    local scoreA = getRightOfWayScore(vehicleA)
    local scoreB = getRightOfWayScore(vehicleB)

    if scoreA > scoreB then
        return vehicleA, vehicleB
    elseif scoreB > scoreA then
        return vehicleB, vehicleA
    end

    -- Deterministic tie-break by vehicle ID
    if (vehicleA.id or 0) <= (vehicleB.id or 0) then
        return vehicleA, vehicleB
    end
    return vehicleB, vehicleA
end

-- Skip train / off-map stations (e.g., Marissonne) when picking a trailer sell point
local function isTrainSellPoint(station)
    if station == nil then return false end
    local name = string.lower(tostring(station.stationName or station.name or ""))
    if string.find(name, "train") or string.find(name, "rail") or string.find(name, "marissonne") then
        return true
    end
    if station.isTrainSystem == true or station.hideFromPricesMenu == true then
        return true
    end
    return false
end

function AFDRoadNavigator.getBestRoadSellPoint(fillTypeIndex)
    if g_currentMission == nil or g_currentMission.storageSystem == nil then
        return nil
    end
    local bestStation = nil
    local bestPrice = 0

    pcall(function()
        local stations = g_currentMission.storageSystem:getUnloadingStations() or {}
        for _, station in pairs(stations) do
            if not isTrainSellPoint(station) and station.getIsFillTypeAllowed ~= nil and station:getIsFillTypeAllowed(fillTypeIndex) then
                local price = 0
                if station.getEffectiveFillTypePrice ~= nil then
                    price = station:getEffectiveFillTypePrice(fillTypeIndex) or 0
                end
                if price > bestPrice then
                    bestPrice = price
                    bestStation = station
                end
            end
        end
    end)

    return bestStation, bestPrice
end

-- Build a WaypointDriver course along the recorded A* road graph from vehicle to (targetX, targetZ).
-- Falls back to a direct straight-line waypoint if no road graph is recorded yet.
function AFDRoadNavigator.driveAlongRoadPath(vehicle, targetX, targetZ, task)
    if vehicle == nil or vehicle.rootNode == nil or AFDWaypointDriver == nil then
        return false, "navigator or vehicle unavailable"
    end

    local vx, vz = 0, 0
    local ok = pcall(function()
        vx, _, vz = getWorldTranslation(vehicle.rootNode)
    end)
    if not ok then
        return false, "failed to read vehicle position"
    end

    local waypoints = {}
    local startId, startDist = AFDRoadNavigator.findNearestNode(vx, vz)
    local goalId, goalDist = AFDRoadNavigator.findNearestNode(targetX, targetZ)

    if startId ~= nil and goalId ~= nil and startDist <= 120 and goalDist <= 120 then
        local path = AFDRoadNavigator.findPath(startId, goalId)
        if path ~= nil and #path > 0 then
            for i, node in ipairs(path) do
                table.insert(waypoints, { x = node.x, z = node.z, isHeadland = false, laneIndex = i })
            end
        end
    end

    -- Always append final destination point
    table.insert(waypoints, { x = targetX, z = targetZ, isHeadland = false, laneIndex = #waypoints + 1 })

    local course = {
        fieldId = (task and task.fieldId) or 0,
        workWidth = 3.0,
        headlands = 0,
        lanes = #waypoints,
        waypoints = waypoints,
    }

    return AFDWaypointDriver.startCourse(vehicle, course, task)
end

