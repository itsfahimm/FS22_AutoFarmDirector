-- AutoFarmDirector - Custom Premium Approval Popup UI
-- Credit: XE Fahim JR
-- Queue-based interactive card: [Y] Approve | [N] Skip (supports keyboard & mouse click)

AFDApprovalPopup = {}
AFDApprovalPopup.queue = {}
AFDApprovalPopup.current = nil

function AFDApprovalPopup.clear()
    AFDApprovalPopup.queue = {}
    AFDApprovalPopup.current = nil
end

function AFDApprovalPopup.enqueue(title, description, onApprove, onSkip, dedupeKey)
    if dedupeKey ~= nil then
        if AFDApprovalPopup.current ~= nil and AFDApprovalPopup.current.dedupeKey == dedupeKey then
            return
        end
        for _, item in ipairs(AFDApprovalPopup.queue) do
            if item.dedupeKey == dedupeKey then
                return
            end
        end
    end

    table.insert(AFDApprovalPopup.queue, {
        title = tostring(title or "Recommendation"),
        description = tostring(description or ""),
        onApprove = onApprove,
        onSkip = onSkip,
        dedupeKey = dedupeKey,
    })

    if AFDApprovalPopup.current == nil then
        AFDApprovalPopup.advance()
    end
end

function AFDApprovalPopup.advance()
    if #AFDApprovalPopup.queue > 0 then
        AFDApprovalPopup.current = table.remove(AFDApprovalPopup.queue, 1)
    else
        AFDApprovalPopup.current = nil
    end
end

function AFDApprovalPopup.approve()
    local item = AFDApprovalPopup.current
    if item == nil then return end
    AFDApprovalPopup.current = nil
    if item.onApprove ~= nil then
        pcall(item.onApprove)
    end
    AFDApprovalPopup.advance()
end

function AFDApprovalPopup.skip()
    local item = AFDApprovalPopup.current
    if item == nil then return end
    AFDApprovalPopup.current = nil
    if item.onSkip ~= nil then
        pcall(item.onSkip)
    end
    AFDApprovalPopup.advance()
end

function AFDApprovalPopup.keyEvent(sym, isDown)
    if not isDown or AFDApprovalPopup.current == nil then
        return false
    end
    if sym == Input.KEY_y then
        AFDApprovalPopup.approve()
        return true
    elseif sym == Input.KEY_n then
        AFDApprovalPopup.skip()
        return true
    end
    return false
end

function AFDApprovalPopup.mouseEvent(posX, posY, isDown, button)
    if not isDown or button ~= Input.MOUSE_BUTTON_LEFT or AFDApprovalPopup.current == nil then
        return false
    end
    -- Button hitboxes match draw() coordinates
    if posY >= 0.785 and posY <= 0.822 then
        if posX >= 0.365 and posX <= 0.492 then
            AFDApprovalPopup.approve()
            return true
        elseif posX >= 0.508 and posX <= 0.635 then
            AFDApprovalPopup.skip()
            return true
        end
    end
    return false
end

function AFDApprovalPopup.draw()
    local item = AFDApprovalPopup.current
    if item == nil then
        return
    end
    if g_currentMission == nil or g_gui == nil or g_gui:getIsGuiVisible() then
        return
    end

    local cardX = 0.35
    local cardY = 0.775
    local cardW = 0.30
    local cardH = 0.145

    if drawFilledRect ~= nil then
        pcall(function()
            -- Outer subtle border
            drawFilledRect(cardX - 0.002, cardY - 0.003, cardW + 0.004, cardH + 0.006, 0.16, 0.78, 0.44, 0.90)
            -- Dark glass body
            drawFilledRect(cardX, cardY, cardW, cardH, 0.03, 0.05, 0.08, 0.92)
            -- Top accent bar
            drawFilledRect(cardX, cardY + cardH - 0.006, cardW, 0.006, 0.22, 0.92, 0.52, 1.0)
            -- Approve button
            drawFilledRect(0.365, 0.787, 0.127, 0.033, 0.13, 0.58, 0.31, 0.95)
            -- Skip button
            drawFilledRect(0.508, 0.787, 0.127, 0.033, 0.58, 0.18, 0.18, 0.95)
        end)
    end

    setTextAlignment(RenderText.ALIGN_CENTER)

    -- Brand tag
    setTextBold(false)
    setTextColor(0.55, 0.95, 0.70, 0.95)
    renderText(0.50, cardY + cardH - 0.025, 0.011, "AUTO FARM DIRECTOR  •  XE Fahim JR")

    -- Title
    setTextBold(true)
    setTextColor(1.0, 1.0, 1.0, 1.0)
    renderText(0.50, cardY + cardH - 0.052, 0.016, item.title)

    -- Description
    setTextBold(false)
    setTextColor(0.88, 0.92, 0.96, 0.95)
    renderText(0.50, cardY + cardH - 0.079, 0.0125, item.description)

    -- Buttons
    setTextBold(true)
    setTextColor(1.0, 1.0, 1.0, 1.0)
    renderText(0.4285, 0.797, 0.013, "[Y] APPROVE")
    renderText(0.5715, 0.797, 0.013, "[N] SKIP")

    setTextBold(false)
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
end
