-- AutoFarmDirector - Economy & Expansion Manager (Phase 5)
-- Strictly opt-in modules (autoBuyLand / autoBuyVehicles are OFF by default).
-- Always enforces minCashReserve safety buffer and a purchase cooldown.

AFDEconomyManager = {}
AFDEconomyManager.cooldownTimer = 0
AFDEconomyManager.PURCHASE_COOLDOWN_MS = 60000 -- at most 1 auto-buy check per 60s
AFDEconomyManager.lastEconomyNote = "Idle"

local function getFarmMoney(farmId)
    if g_farmManager == nil then
        return 0
    end
    local farm = g_farmManager:getFarmById(farmId)
    if farm == nil then
        return 0
    end
    return farm.money or 0
end

function AFDEconomyManager.tryBuyNextFarmland(farmId, cash)
    if not AFDConfig.get("autoBuyLand") then
        return false
    end
    if g_farmlandManager == nil or FarmlandStateEvent == nil then
        return false
    end

    local reserve = AFDConfig.get("minCashReserve") or 50000
    local bestLand = nil
    local bestPrice = math.huge

    local ok = pcall(function()
        local farmlands = g_farmlandManager:getFarmlands() or {}
        for _, land in pairs(farmlands) do
            local owner = g_farmlandManager:getFarmlandOwner(land.id)
            local price = land.price or 0
            if owner == 0 and price > 0 and land.showOnFarmlandsScreen ~= false then
                if price < bestPrice and (cash - price) >= reserve then
                    bestLand = land
                    bestPrice = price
                end
            end
        end
    end)

    if not ok or bestLand == nil then
        return false
    end

    local bought = pcall(function()
        if g_server ~= nil and g_farmlandManager.setLandOwnership ~= nil then
            -- Single-player / server-authoritative purchase
            g_farmlandManager:setLandOwnership(bestLand.id, farmId)
            if g_currentMission ~= nil and g_currentMission.addMoney ~= nil then
                g_currentMission:addMoney(-bestPrice, farmId, MoneyType and MoneyType.FIELD_BUY or nil, true)
            end
        elseif g_client ~= nil and g_client:getServerConnection() ~= nil then
            g_client:getServerConnection():sendEvent(FarmlandStateEvent.new(bestLand.id, farmId, true))
        end
    end)

    if bought then
        AFDEconomyManager.lastEconomyNote = string.format("Bought Farmland #%d (€%d)", bestLand.id, math.floor(bestPrice))
        AutoFarmDirector.log(AFDEconomyManager.lastEconomyNote)
        if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
            g_currentMission:showBlinkingWarning("AFD: " .. AFDEconomyManager.lastEconomyNote, 3000)
        end
        return true
    end
    return false
end

function AFDEconomyManager.checkMissingEquipment()
    if not AFDConfig.get("autoBuyVehicles") then
        return nil
    end

    local scan = AFDVehicleRegistry.lastScan
    local hasRole = {
        HARVESTER  = false,
        TRACTOR    = false,
        CULTIVATOR = false,
        SEEDER     = false,
        SPRAYER    = false,
    }

    for _, v in ipairs(scan.vehicles or {}) do
        local r = v.role or ""
        if string.find(r, "HARVESTER") then hasRole.HARVESTER = true end
        if string.find(r, "TRACTOR") then hasRole.TRACTOR = true end
        if string.find(r, "CULTIVATOR") then hasRole.CULTIVATOR = true end
        if string.find(r, "SEEDER") then hasRole.SEEDER = true end
        if string.find(r, "SPRAYER") then hasRole.SPRAYER = true end
    end

    local missing = {}
    for role, present in pairs(hasRole) do
        if not present then
            table.insert(missing, role)
        end
    end

    if #missing > 0 then
        AFDEconomyManager.lastEconomyNote = "Missing: " .. table.concat(missing, ", ")
        if AFDConfig.get("debugLogging") then
            AutoFarmDirector.log("Equipment check — " .. AFDEconomyManager.lastEconomyNote)
        end
        return missing
    end
    return {}
end

function AFDEconomyManager.tick(dt)
    if not AFDConfig.get("enabled") then
        return
    end
    if not AFDConfig.get("autoBuyLand") and not AFDConfig.get("autoBuyVehicles") then
        return
    end

    AFDEconomyManager.cooldownTimer = AFDEconomyManager.cooldownTimer + (dt or 0)
    if AFDEconomyManager.cooldownTimer < AFDEconomyManager.PURCHASE_COOLDOWN_MS then
        return
    end
    AFDEconomyManager.cooldownTimer = 0

    local farmId = AFDFieldScanner.getPlayerFarmId()
    local cash = getFarmMoney(farmId)

    AFDEconomyManager.tryBuyNextFarmland(farmId, cash)
    AFDEconomyManager.checkMissingEquipment()
end
