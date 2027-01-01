-- AutoFarmDirector - Smart Seasonal Crop Planner (Phase 3)
-- Maps each FS22 period (1=Mar .. 12=Feb) to valid profitable crops
-- and automatically configures compatible seeders/planters when seasonalPlanting is ON.

AFDSeasonManager = {}

-- Priority-ordered planting recommendations per FS22 growth period
AFDSeasonManager.CROP_CALENDAR = {
    [1]  = { "OAT", "BARLEY", "CANOLA", "MAIZE", "SUNFLOWER", "SOYBEAN", "WHEAT" }, -- Mar
    [2]  = { "MAIZE", "SOYBEAN", "SUNFLOWER", "OAT", "BARLEY", "CANOLA" },          -- Apr
    [3]  = { "MAIZE", "SOYBEAN", "SUNFLOWER" },                                     -- May
    [4]  = {},                                                                       -- Jun
    [5]  = {},                                                                       -- Jul
    [6]  = { "CANOLA" },                                                             -- Aug
    [7]  = { "WHEAT", "BARLEY", "CANOLA" },                                         -- Sep
    [8]  = { "WHEAT", "BARLEY" },                                                   -- Oct
    [9]  = {},                                                                       -- Nov
    [10] = {},                                                                       -- Dec
    [11] = {},                                                                       -- Jan
    [12] = {},                                                                       -- Feb
}

function AFDSeasonManager.getCandidatesForPeriod(period)
    return AFDSeasonManager.CROP_CALENDAR[period] or {}
end

function AFDSeasonManager.getRecommendedCropName(period)
    local list = AFDSeasonManager.getCandidatesForPeriod(period)
    if #list == 0 then
        return "Wait"
    end
    return list[1]
end

-- Find attached sowing machine implement recursively
local function findSowingMachine(vehicle)
    if vehicle == nil then
        return nil
    end
    if vehicle.spec_sowingMachine ~= nil then
        return vehicle
    end
    if vehicle.getAttachedImplements ~= nil then
        for _, attached in ipairs(vehicle:getAttachedImplements() or {}) do
            local found = findSowingMachine(attached.object)
            if found ~= nil then
                return found
            end
        end
    end
    return nil
end

local function seederSupportsFruitIndex(seeder, fruitTypeIndex)
    if seeder == nil or seeder.spec_sowingMachine == nil then
        return false
    end
    local spec = seeder.spec_sowingMachine
    if spec.seeds ~= nil then
        for _, seedFruitIdx in ipairs(spec.seeds) do
            if seedFruitIdx == fruitTypeIndex then
                return true
            end
        end
    end
    return false
end

-- Automatically pick & apply the best seasonal crop for the vehicle's seeder/planter
function AFDSeasonManager.selectBestSeedForVehicle(vehicle, period)
    if not AFDConfig.get("seasonalPlanting") then
        return true, "seasonalPlanting OFF (keeping manual seed)"
    end
    if g_fruitTypeManager == nil then
        return false, "fruitTypeManager unavailable"
    end

    local seeder = findSowingMachine(vehicle)
    if seeder == nil then
        return false, "no sowing machine attached"
    end

    local candidates = AFDSeasonManager.getCandidatesForPeriod(period)
    if #candidates == 0 then
        return false, "no planting window this month"
    end

    for _, cropName in ipairs(candidates) do
        local ft = g_fruitTypeManager:getFruitTypeByName(cropName)
        if ft ~= nil and ft.index ~= nil and seederSupportsFruitIndex(seeder, ft.index) then
            local ok = pcall(function()
                if seeder.setSeedFruitType ~= nil then
                    seeder:setSeedFruitType(ft.index)
                end
            end)
            if ok then
                return true, cropName
            end
        end
    end

    return false, "no matching seasonal crop for this implement"
end
