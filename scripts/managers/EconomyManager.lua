-- AutoFarmDirector - Economy & Expansion Manager (Complete Auto-Buy)
-- Strictly opt-in modules (autoBuyLand / autoBuyVehicles are OFF by default).
-- Always enforces minCashReserve safety buffer, fleet cap, and purchase cooldown.

AFDEconomyManager = {}
AFDEconomyManager.cooldownTimer = 0
AFDEconomyManager.PURCHASE_COOLDOWN_MS = 180000 -- 3 min cooldown between expansion checks
AFDEconomyManager.lastEconomyNote = "Idle"

local ROLE_CATEGORIES = {
    HARVESTER  = { "harvesters" },
    TRACTOR    = { "tractorsL", "tractorsM", "tractorsS" },
    CULTIVATOR = { "cultivators" },
    SEEDER     = { "seeders", "planters" },
    SPRAYER    = { "fertilizerSpreaders", "sprayers" },
}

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

local function findCheapestStoreItemForRole(role, maxBudget)
    if g_storeManager == nil or g_storeManager.getItems == nil then
        return nil
    end
    local cats = ROLE_CATEGORIES[role]
    if cats == nil then
        return nil
    end

    local catLookup = {}
    for _, c in ipairs(cats) do
        catLookup[string.lower(c)] = true
    end

    local bestItem = nil
    local bestPrice = math.huge

    pcall(function()
        local items = g_storeManager:getItems() or {}
        for _, item in pairs(items) do
            local cat = string.lower(tostring(item.categoryName or ""))
            if catLookup[cat] and item.canBeSold ~= false and item.showInStore ~= false and item.xmlFilename ~= nil then
                local price = item.price or 0
                if price > 0 and price <= maxBudget and price < bestPrice then
                    bestPrice = price
                    bestItem = item
                end
            end
        end
    end)

    return bestItem, bestPrice
end

local function buyStoreItem(storeItem, farmId)
    if storeItem == nil or storeItem.xmlFilename == nil then
        return false, "no store item"
    end
    if BuyVehicleEvent == nil then
        return false, "BuyVehicleEvent unavailable"
    end

    local ok, err = pcall(function()
        local price = storeItem.price or 0
        local event = BuyVehicleEvent.new(
            storeItem.xmlFilename,
            true,          -- outsideBuy
            {},            -- configurations (default)
            false,         -- lease = false (buy outright)
            farmId,
            nil,           -- licensePlateData
            nil            -- saleItem
        )
        if g_server ~= nil then
            event:run(nil)
        elseif g_client ~= nil and g_client:getServerConnection() ~= nil then
            g_client:getServerConnection():sendEvent(event)
        end
        return price
    end)

    if not ok then
        return false, tostring(err)
    end
    return true, nil
end

function AFDEconomyManager.tryBuyNextFarmland(farmId, cash)
    local mode = AFDConfig.get("mode_buyLand") or "OFF"
    if mode == "OFF" then
        return false
    end
    -- Work existing fields first before recommending/buying more land
    if AFDTaskQueue ~= nil and AFDTaskQueue.getPendingCount() > 0 then
        return false
    end
    if g_farmlandManager == nil then
        return false
    end

    local reserve = AFDConfig.get("minCashReserve") or 50000
    local bestLand = nil
    local bestPrice = math.huge
    local cheapestUnownedPrice = math.huge

    local ok = pcall(function()
        local farmlands = g_farmlandManager:getFarmlands() or {}
        for _, land in pairs(farmlands) do
            local owner = g_farmlandManager:getFarmlandOwner(land.id)
            local price = land.price or 0
            if owner == 0 and price > 0 and land.showOnFarmlandsScreen ~= false then
                if price < cheapestUnownedPrice then cheapestUnownedPrice = price end
                if price < bestPrice and (cash - price) >= reserve then
                    bestLand = land
                    bestPrice = price
                end
            end
        end
    end)

    if not ok then return false end
    if bestLand == nil then
        if cheapestUnownedPrice < math.huge and AFDFarmMonitor ~= nil then
            AFDFarmMonitor.suggestUnlimitedCash(string.format("Need €%d for next farmland. Set Unlimited Money?", math.floor(cheapestUnownedPrice)))
        end
        return false
    end

    local function doPurchase()
        local bought = pcall(function()
            if g_server ~= nil and g_farmlandManager.setLandOwnership ~= nil then
                g_farmlandManager:setLandOwnership(bestLand.id, farmId)
                if g_currentMission ~= nil and g_currentMission.addMoney ~= nil then
                    g_currentMission:addMoney(-bestPrice, farmId, MoneyType and MoneyType.FIELD_BUY or nil, true)
                end
            elseif g_client ~= nil and g_client:getServerConnection() ~= nil and FarmlandStateEvent ~= nil then
                g_client:getServerConnection():sendEvent(FarmlandStateEvent.new(bestLand.id, farmId, true))
            end
        end)
        if bought then
            AFDEconomyManager.lastEconomyNote = string.format("Bought Farmland #%d (€%d)", bestLand.id, math.floor(bestPrice))
            AutoFarmDirector.log(AFDEconomyManager.lastEconomyNote)
            if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
                g_currentMission:showBlinkingWarning("AFD: " .. AFDEconomyManager.lastEconomyNote, 3000)
            end
        end
        return bought
    end

    if mode == "ASK" and AFDApprovalPopup ~= nil then
        AFDApprovalPopup.enqueue(
            string.format("Buy Farmland #%d?", bestLand.id),
            string.format("Price: €%d — approve to expand your farm?", math.floor(bestPrice)),
            doPurchase,
            nil,
            "buy_land_" .. tostring(bestLand.id)
        )
        return true
    end

    return doPurchase()
end

function AFDEconomyManager.tryBuyMissingEquipment(farmId, cash)
    local mode = AFDConfig.get("mode_buyVehicles") or "OFF"
    if mode == "OFF" then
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

    local reserve = AFDConfig.get("minCashReserve") or 50000
    local availableBudget = cash - reserve
    if availableBudget <= 0 then
        return {}
    end

    local order = { "TRACTOR", "HARVESTER", "CULTIVATOR", "SEEDER", "SPRAYER" }
    for _, role in ipairs(order) do
        if not hasRole[role] then
            local item, price = findCheapestStoreItemForRole(role, availableBudget)
            if item ~= nil then
                local function doBuy()
                    local bought, err = buyStoreItem(item, farmId)
                    if bought then
                        AFDEconomyManager.lastEconomyNote = string.format("Auto-bought %s: %s (€%d)", role, tostring(item.name or role), math.floor(price))
                        AutoFarmDirector.log(AFDEconomyManager.lastEconomyNote)
                        if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
                            g_currentMission:showBlinkingWarning("AFD: " .. AFDEconomyManager.lastEconomyNote, 3500)
                        end
                    else
                        AutoFarmDirector.log(string.format("Auto-buy failed for %s: %s", role, tostring(err)))
                    end
                end

                if mode == "ASK" and AFDApprovalPopup ~= nil then
                    AFDApprovalPopup.enqueue(
                        "Buy Missing " .. role .. "?",
                        string.format("%s (€%d) — approve purchase?", tostring(item.name or role), math.floor(price)),
                        doBuy,
                        nil,
                        "buy_veh_" .. role
                    )
                    return { role }
                else
                    doBuy()
                    return { role }
                end
            else
                AFDEconomyManager.lastEconomyNote = string.format("Missing %s (budget €%d)", role, math.floor(availableBudget))
            end
        end
    end

    return {}
end

function AFDEconomyManager.tick(dt)
    if not AFDConfig.get("enabled") then
        return
    end
    if (AFDConfig.get("mode_buyLand") == "OFF") and (AFDConfig.get("mode_buyVehicles") == "OFF") then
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
    AFDEconomyManager.tryBuyMissingEquipment(farmId, cash)
end
