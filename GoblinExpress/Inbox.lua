local _, ns = ...

--[[============================================================================
  GoblinExpress v0.1.0 - Inbox.lua
  Reverse-order Open All / Gold Only state machine with:
    - Reverse iteration (GetInboxNumItems() down to 1), re-reading headers
      after every MAIL_INBOX_UPDATE (no stale indices).
    - 50-shown / 100-total cap handling with ~60s throttled CheckInbox().
    - Bag-space guard counting ONLY regular bags (bagFamily == 0).
    - AH mail detection via GetInboxInvoiceInfo(i).
    - GM mail detection via 13th return (isGM) of GetInboxHeaderInfo(i).
    - Crimson COD highlight via hooksecurefunc("InboxFrame_Update", ...).
    - Clean abort on MAIL_CLOSED or PLAYER_REGEN_DISABLED.
============================================================================]]

local Inbox = {}
ns.Inbox = Inbox

local Core = ns.Core

local STEP_DELAY = 0.15
local STALL_TIMEOUT = 1.5
local CHECK_INBOX_COOLDOWN = 61

local state = {
    active = false,
    mode = nil, -- "ALL" or "GOLD"
    scanIndex = 0,
    waitingForUpdate = false,
    waitingForCheckInbox = false,
    openedCount = 0,
    moneyGained = 0,
    itemsTaken = 0,
    skippedCOD = 0,
    skippedAH = 0,
    skippedGM = 0,
    stoppedForBags = false,
    lastCheckInbox = 0,
    stepTimer = nil,
    stallTimer = nil,
    checkTimer = nil,
    pendingMailMeta = nil,
}

local statusCallback = nil

function Inbox.SetStatusCallback(fn)
    statusCallback = fn
end

local function NotifyStatus(text)
    if statusCallback then
        statusCallback(text, state.active)
    end
end

local function CancelTimers()
    if state.stepTimer then
        state.stepTimer:Cancel()
        state.stepTimer = nil
    end
    if state.stallTimer then
        state.stallTimer:Cancel()
        state.stallTimer = nil
    end
    if state.checkTimer then
        state.checkTimer:Cancel()
        state.checkTimer = nil
    end
end

-- Count ONLY regular bag free slots (bagFamily == 0) so specialty bags
-- (herb/soul/quiver/enchanting) never fool the bag-space guard.
function Inbox.GetRegularFreeBagSlots()
    local totalFree = 0
    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local freeSlots, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
        if bagFamily == 0 and freeSlots and freeSlots > 0 then
            totalFree = totalFree + freeSlots
        end
    end
    return totalFree
end

local function IsAHMail(index)
    if not GetInboxInvoiceInfo then return false end
    local invoiceType = GetInboxInvoiceInfo(index)
    return invoiceType ~= nil
end

local function PrintSummary(reason)
    local parts = {}
    if state.moneyGained > 0 then
        parts[#parts + 1] = "+" .. Core.FormatMoney(state.moneyGained)
    end
    if state.itemsTaken > 0 then
        parts[#parts + 1] = ("%d item(s)"):format(state.itemsTaken)
    end
    local detail = #parts > 0 and table.concat(parts, ", ") or "nothing to loot"
    local suffix = reason and (" (" .. reason .. ")") or ""
    Core.Print(("Opened %d mail(s): %s%s"):format(state.openedCount, detail, suffix))
end

function Inbox.Stop(reason, silent)
    if not state.active then return end
    CancelTimers()
    state.active = false
    state.waitingForUpdate = false
    state.waitingForCheckInbox = false
    state.pendingMailMeta = nil
    if not silent then
        PrintSummary(reason)
    end
    NotifyStatus(reason or "Idle")
end

function Inbox.IsActive()
    return state.active
end

local ProcessNext -- forward declaration

local function ScheduleStep(delay)
    if state.stepTimer then
        state.stepTimer:Cancel()
        state.stepTimer = nil
    end
    if not state.active then return end
    state.stepTimer = C_Timer.NewTimer(delay or STEP_DELAY, function()
        state.stepTimer = nil
        if state.active then
            ProcessNext()
        end
    end)
end

local function ScheduleCheckInbox()
    local now = GetTime()
    local elapsed = now - state.lastCheckInbox
    local wait = math.max(0.5, CHECK_INBOX_COOLDOWN - elapsed)
    state.waitingForCheckInbox = true
    NotifyStatus(("50-mail cap reached; refreshing inbox in %ds..."):format(math.ceil(wait)))
    if state.checkTimer then
        state.checkTimer:Cancel()
        state.checkTimer = nil
    end
    state.checkTimer = C_Timer.NewTimer(wait, function()
        state.checkTimer = nil
        if not state.active then return end
        if not MailFrame or not MailFrame:IsShown() then
            Inbox.Stop("mailbox closed", true)
            return
        end
        state.lastCheckInbox = GetTime()
        NotifyStatus("Checking inbox for remaining mail...")
        CheckInbox()
        ScheduleStep(1.0)
    end)
end

local function VerifyAndFlushPendingMeta()
    local meta = state.pendingMailMeta
    if not meta then return end
    state.pendingMailMeta = nil

    local curNum = GetInboxNumItems() or 0
    local tookMoney = 0
    local tookItems = 0

    if curNum < (meta.beforeNumItems or 0) then
        -- Mail entry was cleared/removed from inbox
        tookMoney = meta.money or 0
        tookItems = meta.items or 0
    elseif meta.mailIndex and meta.mailIndex <= curNum then
        -- Mail still present: only credit actual reduction in money/attachments
        local _, _, _, _, curMoney, _, _, curHasItem = GetInboxHeaderInfo(meta.mailIndex)
        curMoney = curMoney or 0
        curHasItem = curHasItem or 0
        if (meta.money or 0) > curMoney then
            tookMoney = (meta.money or 0) - curMoney
        end
        if (meta.items or 0) > curHasItem then
            tookItems = (meta.items or 0) - curHasItem
        end
    end

    if tookMoney > 0 or tookItems > 0 then
        state.openedCount = state.openedCount + 1
        state.moneyGained = state.moneyGained + tookMoney
        state.itemsTaken = state.itemsTaken + tookItems
        Core.RecordLedger("IN", meta.sender, meta.subject, tookMoney, tookItems, meta.mode)
    end
end

ProcessNext = function()
    if not state.active then return end
    if InCombatLockdown() then
        Inbox.Stop("paused for combat")
        return
    end
    if not MailFrame or not MailFrame:IsShown() then
        Inbox.Stop("mailbox closed", true)
        return
    end

    local settings = Core.DB().settings
    local numItems, totalItems = GetInboxNumItems()
    numItems = numItems or 0
    totalItems = totalItems or numItems

    if state.scanIndex > numItems then
        state.scanIndex = numItems
    end

    while state.scanIndex >= 1 do
        local idx = state.scanIndex
        local _, _, sender, subject, money, CODAmount, _, hasItem, _, _, _, _, isGM = GetInboxHeaderInfo(idx)
        money = money or 0
        CODAmount = CODAmount or 0
        local itemCount = hasItem or 0

        local skip = false
        if CODAmount > 0 then
            if settings.skipCOD then
                state.skippedCOD = state.skippedCOD + 1
                skip = true
            else
                -- Even if skipCOD is false, never auto-pay COD in Open All
                state.skippedCOD = state.skippedCOD + 1
                skip = true
            end
        elseif isGM and settings.skipGM then
            state.skippedGM = state.skippedGM + 1
            skip = true
        elseif settings.skipAH and IsAHMail(idx) then
            state.skippedAH = state.skippedAH + 1
            skip = true
        end

        if not skip then
            if state.mode == "GOLD" then
                if money > 0 then
                    state.waitingForUpdate = true
                    state.pendingMailMeta = {
                        mailIndex = idx,
                        beforeNumItems = numItems,
                        sender = sender or "Unknown",
                        subject = subject or "",
                        money = money,
                        items = 0,
                        mode = "Gold Only",
                    }
                    state.scanIndex = idx - 1
                    NotifyStatus(("Taking %s from #%d..."):format(Core.FormatMoney(money), idx))
                    TakeInboxMoney(idx)
                    if state.stallTimer then state.stallTimer:Cancel() end
                    state.stallTimer = C_Timer.NewTimer(STALL_TIMEOUT, function()
                        state.stallTimer = nil
                        if state.active and state.waitingForUpdate then
                            state.waitingForUpdate = false
                            -- Do not blindly credit on timeout; drop unconfirmed pending meta
                            state.pendingMailMeta = nil
                            ScheduleStep(STEP_DELAY)
                        end
                    end)
                    return
                end
            else -- mode == "ALL"
                if money > 0 or itemCount > 0 then
                    if itemCount > 0 then
                        local freeRegular = Inbox.GetRegularFreeBagSlots()
                        local reserve = tonumber(settings.bagReserve) or 1
                        if (freeRegular - itemCount) < reserve then
                            state.stoppedForBags = true
                            Inbox.Stop(("bag guard: %d free regular slot(s), mail has %d item(s), reserve %d"):format(freeRegular, itemCount, reserve))
                            return
                        end
                    end
                    state.waitingForUpdate = true
                    state.pendingMailMeta = {
                        mailIndex = idx,
                        beforeNumItems = numItems,
                        sender = sender or "Unknown",
                        subject = subject or "",
                        money = money,
                        items = itemCount,
                        mode = "Open All",
                    }
                    state.scanIndex = idx - 1
                    NotifyStatus(("Looting mail #%d/%d..."):format(idx, numItems))
                    AutoLootMailItem(idx)
                    if state.stallTimer then state.stallTimer:Cancel() end
                    state.stallTimer = C_Timer.NewTimer(STALL_TIMEOUT, function()
                        state.stallTimer = nil
                        if state.active and state.waitingForUpdate then
                            state.waitingForUpdate = false
                            -- Do not blindly credit on timeout; drop unconfirmed pending meta
                            state.pendingMailMeta = nil
                            ScheduleStep(STEP_DELAY)
                        end
                    end)
                    return
                end
            end
        end

        state.scanIndex = idx - 1
    end

    -- Reverse pass finished. Check if 50-shown / 100-total cap has more mail waiting.
    local remainingShown, remainingTotal = GetInboxNumItems()
    remainingShown = remainingShown or 0
    remainingTotal = remainingTotal or remainingShown
    if remainingTotal > remainingShown and remainingShown < 50 then
        state.scanIndex = remainingShown
        ScheduleCheckInbox()
        return
    end

    Inbox.Stop("complete")
end

function Inbox.Start(mode)
    if state.active then
        Inbox.Stop("cancelled")
        return
    end
    if InCombatLockdown() then
        Core.Print("Cannot open mail during combat.")
        return
    end
    if not MailFrame or not MailFrame:IsShown() then
        Core.Print("Open a mailbox first.")
        return
    end

    local numItems = GetInboxNumItems() or 0
    if numItems == 0 then
        Core.Print("Inbox is empty.")
        NotifyStatus("Inbox empty")
        return
    end

    CancelTimers()
    state.active = true
    state.mode = (mode == "GOLD") and "GOLD" or "ALL"
    state.scanIndex = numItems
    state.waitingForUpdate = false
    state.waitingForCheckInbox = false
    state.openedCount = 0
    state.moneyGained = 0
    state.itemsTaken = 0
    state.skippedCOD = 0
    state.skippedAH = 0
    state.skippedGM = 0
    state.stoppedForBags = false
    state.pendingMailMeta = nil

    NotifyStatus(state.mode == "GOLD" and "Opening gold..." or "Opening all...")
    ProcessNext()
end

-- ---- COD Highlighting on Blizzard Inbox Rows ----

local codOverlays = {}

local function EnsureCODOverlay(button, i)
    if codOverlays[i] then return codOverlays[i] end
    local ov = CreateFrame("Frame", nil, button, "BackdropTemplate")
    ov:SetAllPoints(button)
    ov:SetFrameLevel(button:GetFrameLevel() + 1)
    ov:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    ov:SetBackdropColor(0.55, 0.06, 0.06, 0.28)
    ov:SetBackdropBorderColor(0.95, 0.22, 0.22, 0.90)
    ov:EnableMouse(false)

    local tag = ov:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tag:SetPoint("TOPRIGHT", -6, -4)
    tag:SetText("|cffff5555COD|r")
    ov.tag = tag

    ov:Hide()
    codOverlays[i] = ov
    return ov
end

local function RefreshCODHighlights()
    if not InboxFrame or not InboxFrame:IsShown() then return end
    local perPage = INBOXITEMS_TO_DISPLAY or 7
    local page = InboxFrame.pageNum or 1
    local offset = (page - 1) * perPage
    local numItems = GetInboxNumItems() or 0

    for i = 1, perPage do
        local btn = _G["MailItem" .. i]
        if btn then
            local ov = EnsureCODOverlay(btn, i)
            local mailIndex = offset + i
            if mailIndex <= numItems then
                local _, _, _, _, _, CODAmount = GetInboxHeaderInfo(mailIndex)
                if CODAmount and CODAmount > 0 then
                    ov.tag:SetText("|cffff5555COD: " .. Core.FormatMoney(CODAmount) .. "|r")
                    ov:Show()
                else
                    ov:Hide()
                end
            else
                ov:Hide()
            end
        end
    end
end

-- ---- Event Handling ----

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("MAIL_INBOX_UPDATE")
eventFrame:RegisterEvent("MAIL_CLOSED")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("MAIL_SHOW")

eventFrame:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SHOW" then
        state.lastCheckInbox = GetTime()
        RefreshCODHighlights()
    elseif event == "MAIL_CLOSED" then
        Inbox.Stop("mailbox closed", true)
    elseif event == "PLAYER_REGEN_DISABLED" then
        Inbox.Stop("paused for combat")
    elseif event == "MAIL_INBOX_UPDATE" then
        RefreshCODHighlights()
        if not state.active then return end
        if state.waitingForCheckInbox then
            state.waitingForCheckInbox = false
            local numItems = GetInboxNumItems() or 0
            state.scanIndex = numItems
            ScheduleStep(STEP_DELAY)
            return
        end
        if state.waitingForUpdate then
            state.waitingForUpdate = false
            if state.stallTimer then
                state.stallTimer:Cancel()
                state.stallTimer = nil
            end
            VerifyAndFlushPendingMeta()
            -- Re-clamp scanIndex to current GetInboxNumItems() after removal
            local numItems = GetInboxNumItems() or 0
            if state.scanIndex > numItems then
                state.scanIndex = numItems
            end
            ScheduleStep(STEP_DELAY)
        end
    end
end)

function Inbox.Init()
    if InboxMixin and type(InboxMixin.Update) == "function" then
        hooksecurefunc(InboxMixin, "Update", RefreshCODHighlights)
    end
    if type(InboxFrame_Update) == "function" then
        hooksecurefunc("InboxFrame_Update", RefreshCODHighlights)
    end
    if type(InboxFrame_OnClick) == "function" then
        hooksecurefunc("InboxFrame_OnClick", function(_, index)
            if not index then return end
            local _, _, sender, subject, _, CODAmount = GetInboxHeaderInfo(index)
            local threshold = tonumber(Core.DB().settings.codConfirmCopper) or 10000
            if CODAmount and CODAmount > 0 and CODAmount >= threshold then
                if ns.UI and ns.UI.ShowCODWarning then
                    ns.UI.ShowCODWarning(index, sender, subject, CODAmount)
                end
            end
        end)
    end
end
