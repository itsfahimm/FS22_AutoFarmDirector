-- AutoFarmDirector - Configuration & Modular 3-Mode Feature Toggles
-- Credit: XE Fahim JR
-- Supports boolean (ON/OFF) toggles and 3-mode (OFF / ASK / AUTO) automation controls.

AFDConfig = {}
AFDConfig.MODES = { "OFF", "ASK", "AUTO" }

AFDConfig.DEFAULT_SETTINGS = {
    -- Master switch
    enabled             = false,
    hudVisible          = true,

    -- Fieldwork boolean modules
    autoHarvest         = true,
    autoCultivate       = true,
    autoSeed            = true,
    autoFertilize       = true,
    autoWeed            = true,
    autoBale            = false,
    seasonalPlanting    = true,
    autoRefill          = true,
    autoNightLights     = true,

    -- Legacy booleans synced for compatibility
    autoSell            = false,
    autoBuyVehicles     = false,
    autoBuyLand         = false,

    -- 3-Mode Automation Controls: "OFF" | "ASK" | "AUTO"
    mode_buyLand        = "ASK",
    mode_buyVehicles    = "ASK",
    mode_buyBuildings   = "ASK",
    mode_sellCrops      = "OFF",
    mode_repairVehicles = "ASK",
    mode_moneySuggest   = "ASK",
    mode_seasonalOps    = "ASK",

    -- Tuning
    scanIntervalMs      = 5000,
    minCashReserve      = 50000,
    debugLogging        = true,
}

AFDConfig.settings = {}

function AFDConfig.reset()
    AFDConfig.settings = {}
    for k, v in pairs(AFDConfig.DEFAULT_SETTINGS) do
        AFDConfig.settings[k] = v
    end
end

function AFDConfig.get(key)
    return AFDConfig.settings[key]
end

function AFDConfig.set(key, value)
    if AFDConfig.DEFAULT_SETTINGS[key] == nil then
        return false
    end
    AFDConfig.settings[key] = value
    -- Keep legacy booleans aligned with 3-mode values
    if key == "mode_buyLand" then AFDConfig.settings.autoBuyLand = (value == "AUTO") end
    if key == "mode_buyVehicles" then AFDConfig.settings.autoBuyVehicles = (value == "AUTO") end
    if key == "mode_sellCrops" then AFDConfig.settings.autoSell = (value == "AUTO") end
    return true
end

function AFDConfig.cycleMode(key)
    local cur = AFDConfig.settings[key] or "OFF"
    local nextVal = "OFF"
    if cur == "OFF" then nextVal = "ASK"
    elseif cur == "ASK" then nextVal = "AUTO"
    else nextVal = "OFF" end
    AFDConfig.set(key, nextVal)
    return nextVal
end

function AFDConfig.toggle(key)
    local v = AFDConfig.settings[key]
    if type(v) == "boolean" then
        AFDConfig.settings[key] = not v
        return AFDConfig.settings[key]
    elseif type(v) == "string" then
        return AFDConfig.cycleMode(key)
    end
    return nil
end

function AFDConfig.getActiveModulesSummary()
    local labels = {}
    local checks = {
        { key = "autoHarvest",      label = "HRV" },
        { key = "autoCultivate",    label = "CLT" },
        { key = "autoSeed",         label = "SED" },
        { key = "autoFertilize",    label = "FRT" },
        { key = "autoWeed",         label = "WED" },
        { key = "autoBale",         label = "BAL" },
        { key = "seasonalPlanting", label = "SSN" },
    }
    for _, item in ipairs(checks) do
        if AFDConfig.settings[item.key] then
            table.insert(labels, item.label)
        end
    end
    return table.concat(labels, " ")
end

function AFDConfig.loadFromSavegame(savegameDirectory)
    AFDConfig.reset()
    if savegameDirectory == nil then
        return
    end
    local path = savegameDirectory .. "/autoFarmDirector.xml"
    if not fileExists(path) then
        return
    end
    local xmlFile = loadXMLFile("AFDConfigXML", path)
    if xmlFile == nil or xmlFile == 0 then
        return
    end
    for k, defaultVal in pairs(AFDConfig.DEFAULT_SETTINGS) do
        local xmlKey = "autoFarmDirector.settings#" .. k
        if type(defaultVal) == "boolean" then
            AFDConfig.settings[k] = Utils.getNoNil(getXMLBool(xmlFile, xmlKey), defaultVal)
        elseif type(defaultVal) == "number" then
            AFDConfig.settings[k] = Utils.getNoNil(getXMLFloat(xmlFile, xmlKey), defaultVal)
        elseif type(defaultVal) == "string" then
            AFDConfig.settings[k] = Utils.getNoNil(getXMLString(xmlFile, xmlKey), defaultVal)
        end
    end
    delete(xmlFile)
end

function AFDConfig.saveToSavegame(savegameDirectory)
    if savegameDirectory == nil then
        return
    end
    local path = savegameDirectory .. "/autoFarmDirector.xml"
    local xmlFile = createXMLFile("AFDConfigXML", path, "autoFarmDirector")
    if xmlFile == nil or xmlFile == 0 then
        return
    end
    for k, v in pairs(AFDConfig.settings) do
        local xmlKey = "autoFarmDirector.settings#" .. k
        if type(v) == "boolean" then
            setXMLBool(xmlFile, xmlKey, v)
        elseif type(v) == "number" then
            setXMLFloat(xmlFile, xmlKey, v)
        elseif type(v) == "string" then
            setXMLString(xmlFile, xmlKey, v)
        end
    end
    saveXMLFile(xmlFile)
    delete(xmlFile)
end

AFDConfig.reset()
