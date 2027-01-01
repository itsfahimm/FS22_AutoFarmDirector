-- AutoFarmDirector - Configuration & Modular Feature Toggles
-- Players can turn individual automation modules ON/OFF to match their play style.

AFDConfig = {}
AFDConfig.DEFAULT_SETTINGS = {
    -- Master switch
    enabled          = false,   -- Start OFF by default for safety
    hudVisible       = true,    -- Show compact status overlay

    -- Fieldwork modules (used by Phase 2+)
    autoHarvest      = true,
    autoCultivate    = true,
    autoSeed         = true,
    autoFertilize    = true,
    autoWeed         = true,
    seasonalPlanting = true,

    -- Logistics & economy modules (opt-in / configurable in Phase 4-5)
    autoRefill       = true,
    autoSell         = false,   -- OFF by default so player keeps control of market timing
    autoBuyVehicles  = false,   -- OFF by default so player controls spending
    autoBuyLand      = false,   -- OFF by default so player controls expansion
    useCourseplay    = true,    -- Prefer Courseplay when installed (Phase 2 bridge)

    -- Tuning
    scanIntervalMs   = 5000,    -- Scan farm state every 5 seconds
    minCashReserve   = 50000,   -- Safety buffer for future auto-buy modules
    debugLogging     = true,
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
    return true
end

function AFDConfig.toggle(key)
    if type(AFDConfig.settings[key]) == "boolean" then
        AFDConfig.settings[key] = not AFDConfig.settings[key]
        return AFDConfig.settings[key]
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
        { key = "seasonalPlanting", label = "SSN" },
        { key = "autoSell",         label = "SEL" },
        { key = "autoBuyVehicles",  label = "BUY-V" },
        { key = "autoBuyLand",      label = "BUY-L" },
    }
    for _, item in ipairs(checks) do
        if AFDConfig.settings[item.key] then
            table.insert(labels, item.label)
        end
    end
    return table.concat(labels, " ")
end

-- Stub save/load for Phase 6 XML persistence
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
        end
    end
    saveXMLFile(xmlFile)
    delete(xmlFile)
end

AFDConfig.reset()
