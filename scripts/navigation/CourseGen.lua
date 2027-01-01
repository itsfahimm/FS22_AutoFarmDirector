-- AutoFarmDirector - Standalone Field Course Generator (Layer 2)
-- Builds headland loops + alternating up/down inner lanes for any owned field.
-- Completely self-contained with caching for low CPU/RAM overhead.

AFDCourseGen = {}
AFDCourseGen.cache = {}          -- [cacheKey] = course
AFDCourseGen.DEFAULT_WIDTH = 6.0 -- fallback meters if implement width cannot be read
AFDCourseGen.DEFAULT_HEADLANDS = 2
AFDCourseGen.POINT_SPACING_M = 8.0

function AFDCourseGen.clearCache()
    AFDCourseGen.cache = {}
end

-- Estimate working width from vehicle or attached implements
function AFDCourseGen.detectWorkWidth(vehicle)
    if vehicle == nil then
        return AFDCourseGen.DEFAULT_WIDTH
    end

    local maxWidth = 0
    local function inspect(obj)
        if obj == nil then return end
        pcall(function()
            if obj.spec_workArea ~= nil and obj.spec_workArea.workAreas ~= nil then
                for _, wa in ipairs(obj.spec_workArea.workAreas) do
                    if wa.start ~= nil and wa.width ~= nil and getWorldTranslation ~= nil then
                        local sx, _, sz = getWorldTranslation(wa.start)
                        local wx, _, wz = getWorldTranslation(wa.width)
                        local dist = math.sqrt((wx - sx) * (wx - sx) + (wz - sz) * (wz - sz))
                        if dist > maxWidth and dist < 60 then
                            maxWidth = dist
                        end
                    end
                end
            end
        end)
        if obj.getAttachedImplements ~= nil then
            for _, attached in ipairs(obj:getAttachedImplements() or {}) do
                inspect(attached.object)
            end
        end
    end

    inspect(vehicle)
    if maxWidth < 1.0 then
        return AFDCourseGen.DEFAULT_WIDTH
    end
    return math.floor(maxWidth * 10 + 0.5) / 10
end

-- Build a clean rectangular bounding box around a field using FS22 fieldDimensions or area fallback
local function getFieldBounds(fieldInfo)
    local minX, maxX, minZ, maxZ = nil, nil, nil, nil

    pcall(function()
        if g_fieldManager ~= nil then
            local allFields = g_fieldManager:getFields() or {}
            for _, f in ipairs(allFields) do
                if f.fieldId == fieldInfo.fieldId and f.fieldDimensions ~= nil then
                    local num = getNumOfChildren(f.fieldDimensions)
                    for i = 0, num - 1 do
                        local dim = getChildAt(f.fieldDimensions, i)
                        if dim ~= nil and dim ~= 0 then
                            local subCount = getNumOfChildren(dim)
                            for c = 0, math.min(subCount - 1, 2) do
                                local n = getChildAt(dim, c)
                                if n ~= nil and n ~= 0 then
                                    local x, _, z = getWorldTranslation(n)
                                    minX = (minX == nil) and x or math.min(minX, x)
                                    maxX = (maxX == nil) and x or math.max(maxX, x)
                                    minZ = (minZ == nil) and z or math.min(minZ, z)
                                    maxZ = (maxZ == nil) and z or math.max(maxZ, z)
                                end
                            end
                        end
                    end
                    break
                end
            end
        end
    end)

    -- Fallback: approximate square from center point + area in hectares (1 ha = 10,000 m^2)
    if minX == nil or maxX == nil or minZ == nil or maxZ == nil or (maxX - minX) < 5 or (maxZ - minZ) < 5 then
        local areaM2 = math.max((fieldInfo.areaHa or 1.0) * 10000, 1600)
        local half = math.sqrt(areaM2) * 0.5
        local cx = fieldInfo.posX or 0
        local cz = fieldInfo.posZ or 0
        minX, maxX = cx - half, cx + half
        minZ, maxZ = cz - half, cz + half
    end

    return minX, maxX, minZ, maxZ
end

-- Check whether (x, z) actually lies on owned/farmable field ground (handles L-shaped & curved fields)
local function isPointInsideField(x, z, fieldFarmlandId)
    local inside = true
    pcall(function()
        if g_farmlandManager ~= nil and fieldFarmlandId ~= nil then
            local owner = g_farmlandManager:getFarmlandIdAtWorldPosition(x, z)
            if owner ~= nil and owner ~= fieldFarmlandId then
                inside = false
                return
            end
        end
        if g_currentMission ~= nil and g_currentMission.fieldGroundSystem ~= nil and FieldDensityMap ~= nil and FieldDensityMap.GROUND_TYPE ~= nil then
            local gType = g_currentMission.fieldGroundSystem:getValueAtWorldPos(FieldDensityMap.GROUND_TYPE, x, z) or 0
            local fIdx = 0
            if FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
                fIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(x, z) or 0
            end
            if gType == 0 and fIdx == 0 then
                inside = false
            end
        end
    end)
    return inside
end

local function addSegment(waypoints, x1, z1, x2, z2, isHeadland, laneIndex, fieldFarmlandId)
    local dx = x2 - x1
    local dz = z2 - z1
    local len = math.sqrt(dx * dx + dz * dz)
    local steps = math.max(1, math.floor(len / AFDCourseGen.POINT_SPACING_M))
    for i = 0, steps do
        local t = i / steps
        local px = x1 + dx * t
        local pz = z1 + dz * t
        if isPointInsideField(px, pz, fieldFarmlandId) then
            table.insert(waypoints, {
                x = px,
                z = pz,
                isHeadland = isHeadland,
                laneIndex = laneIndex,
            })
        end
    end
end

function AFDCourseGen.generateForField(fieldInfo, workWidth, numHeadlands)
    local width = math.max(workWidth or AFDCourseGen.DEFAULT_WIDTH, 1.5)
    local headlands = math.max(numHeadlands or AFDCourseGen.DEFAULT_HEADLANDS, 0)
    local minX, maxX, minZ, maxZ = getFieldBounds(fieldInfo)
    local farmlandId = fieldInfo.farmlandId

    local waypoints = {}
    local inset = width * 0.5

    -- 1. Headland loops (outside -> inside)
    local hCount = 0
    for h = 1, headlands do
        local x0 = minX + inset
        local x1 = maxX - inset
        local z0 = minZ + inset
        local z1 = maxZ - inset
        if (x1 - x0) < width or (z1 - z0) < width then
            break
        end
        addSegment(waypoints, x0, z0, x1, z0, true, h, farmlandId)
        addSegment(waypoints, x1, z0, x1, z1, true, h, farmlandId)
        addSegment(waypoints, x1, z1, x0, z1, true, h, farmlandId)
        addSegment(waypoints, x0, z1, x0, z0, true, h, farmlandId)
        inset = inset + width
        hCount = h
    end

    -- 2. Alternating up/down inner lanes along longest axis
    local innerX0 = minX + inset
    local innerX1 = maxX - inset
    local innerZ0 = minZ + inset
    local innerZ1 = maxZ - inset
    local lanes = 0

    if innerX1 > innerX0 and innerZ1 > innerZ0 then
        local spanX = innerX1 - innerX0
        local spanZ = innerZ1 - innerZ0
        local forward = true

        if spanZ >= spanX then
            local numLanes = math.max(1, math.ceil(spanX / width))
            local step = spanX / numLanes
            for i = 0, numLanes - 1 do
                local lx = innerX0 + (i + 0.5) * step
                if forward then
                    addSegment(waypoints, lx, innerZ0, lx, innerZ1, false, i + 1, farmlandId)
                else
                    addSegment(waypoints, lx, innerZ1, lx, innerZ0, false, i + 1, farmlandId)
                end
                forward = not forward
                lanes = lanes + 1
            end
        else
            local numLanes = math.max(1, math.ceil(spanZ / width))
            local step = spanZ / numLanes
            for i = 0, numLanes - 1 do
                local lz = innerZ0 + (i + 0.5) * step
                if forward then
                    addSegment(waypoints, innerX0, lz, innerX1, lz, false, i + 1, farmlandId)
                else
                    addSegment(waypoints, innerX1, lz, innerX0, lz, false, i + 1, farmlandId)
                end
                forward = not forward
                lanes = lanes + 1
            end
        end
    end

    return {
        fieldId = fieldInfo.fieldId,
        workWidth = width,
        headlands = hCount,
        lanes = lanes,
        waypoints = waypoints,
    }
end

function AFDCourseGen.getOrCreateCourse(fieldInfo, vehicle, numHeadlands)
    local width = AFDCourseGen.detectWorkWidth(vehicle)
    local hl = numHeadlands or AFDCourseGen.DEFAULT_HEADLANDS
    local key = string.format("%d_%.1f_%d", fieldInfo.fieldId or 0, width, hl)

    if AFDCourseGen.cache[key] ~= nil then
        return AFDCourseGen.cache[key]
    end

    local course = AFDCourseGen.generateForField(fieldInfo, width, hl)
    AFDCourseGen.cache[key] = course
    return course
end

function AFDCourseGen.getCourseSummary(course)
    if course == nil then
        return "No course"
    end
    return string.format("F%d: %d pts (%d HL, %d lanes, %.1fm)",
        course.fieldId or 0,
        #(course.waypoints or {}),
        course.headlands or 0,
        course.lanes or 0,
        course.workWidth or 0
    )
end
