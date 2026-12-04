local _, ns = ...

--[[============================================================================
  GoblinExpress v0.1.0 - Router.lua
  Smart Alt Material Router & Safe Category Fill:
    - NEVER uses C_Container.UseContainerItem (prevents drinking potions or
      opening boxes if Send tab closes).
    - Attaches strictly ONE item per MAIL_SEND_INFO_UPDATE using:
      C_Container.PickupContainerItem(bag, slot) + ClickSendMailItemButton(slot).
    - Reads ATTACHMENTS_MAX_SEND at runtime (never hard-coded 12).
    - Excludes soulbound items via C_Item.IsBound(ItemLocation), quest items,
      locked items, hearthstones, and user Protected List.
    - Combines C_Item.GetItemInfoInstant classID/subClassID with a Classic /
      WoW Forever itemID fallback table.
    - Aborts cleanly on MAIL_CLOSED or PLAYER_REGEN_DISABLED.
============================================================================]]

local Router = {}
ns.Router = Router

local Core = ns.Core

local ATTACH_FALLBACK_SEC = 0.25

-- Enum.ItemClass fallbacks for Classic/Forever 16001
local CLASS_WEAPON      = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
local CLASS_ARMOR       = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4
local CLASS_TRADEGOODS  = (Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7
local CLASS_RECIPE      = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local CLASS_QUEST       = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
local CLASS_CONSUMABLE  = (Enum and Enum.ItemClass and Enum.ItemClass.Consumable) or 0

-- Trade Goods subClassIDs (modern unified & Classic)
-- 5 = Cloth, 6 = Leather, 7 = Metal & Stone, 9 = Herb, 12 = Enchanting
local SUB_CLOTH      = 5
local SUB_LEATHER    = 6
local SUB_ORE        = 7
local SUB_HERB       = 9
local SUB_ENCHANTING = 12

-- Classic / WoW Forever itemID fallback map (used if subClassID differs on custom items)
local ITEM_CATEGORY_FALLBACK = {
    -- Herbs
    [765] = "herbs", [2447] = "herbs", [2449] = "herbs", [785] = "herbs",
    [2450] = "herbs", [2452] = "herbs", [2453] = "herbs", [3820] = "herbs",
    [3355] = "herbs", [3356] = "herbs", [3357] = "herbs", [3818] = "herbs",
    [3821] = "herbs", [3358] = "herbs", [3819] = "herbs", [4625] = "herbs",
    [8831] = "herbs", [8836] = "herbs", [8838] = "herbs", [8839] = "herbs",
    [8845] = "herbs", [8846] = "herbs", [13463] = "herbs", [13464] = "herbs",
    [13465] = "herbs", [13466] = "herbs", [13467] = "herbs", [13468] = "herbs",
    -- Ore / Stone
    [2770] = "ore", [2771] = "ore", [2772] = "ore", [2775] = "ore",
    [2776] = "ore", [3858] = "ore", [7911] = "ore", [10620] = "ore",
    [11370] = "ore", [2835] = "ore", [2836] = "ore", [2838] = "ore",
    [7912] = "ore", [12365] = "ore",
    -- Cloth
    [2589] = "cloth", [2592] = "cloth", [4306] = "cloth", [4338] = "cloth",
    [14047] = "cloth", [14256] = "cloth",
    -- Leather
    [2934] = "leather", [2318] = "leather", [2319] = "leather", [4234] = "leather",
    [4304] = "leather", [8170] = "leather", [15417] = "leather",
    -- Enchanting
    [10940] = "enchanting", [11083] = "enchanting", [11137] = "enchanting",
    [11176] = "enchanting", [16204] = "enchanting", [10938] = "enchanting",
    [10939] = "enchanting", [10998] = "enchanting", [11082] = "enchanting",
    [11134] = "enchanting", [11135] = "enchanting", [11174] = "enchanting",
    [11175] = "enchanting", [16202] = "enchanting", [16203] = "enchanting",
    [10978] = "enchanting", [11084] = "enchanting", [11138] = "enchanting",
    [11139] = "enchanting", [11177] = "enchanting", [11178] = "enchanting",
    [14343] = "enchanting", [14344] = "enchanting", [20725] = "enchanting",
}

Router.CATEGORIES = {
    { key = "herbs",      label = "Herbs",      short = "Herbs" },
    { key = "ore",        label = "Ore & Stone", short = "Ore" },
    { key = "cloth",      label = "Cloth",      short = "Cloth" },
    { key = "leather",    label = "Leather",    short = "Leather" },
    { key = "enchanting", label = "Enchanting", short = "Enchant" },
    { key = "boe",        label = "BoE Greens", short = "BoE" },
    { key = "recipes",    label = "Recipes",    short = "Recipes" },
}

local attachState = {
    active = false,
    queue = {},
    attachedCount = 0,
    pendingSlot = nil,
    categoryLabel = "",
    timer = nil,
}

local pendingOutgoingMail = nil

local statusCallback = nil

function Router.SetStatusCallback(fn)
    statusCallback = fn
end

local function NotifyStatus(msg)
    if statusCallback then
        statusCallback(msg, attachState.active)
    end
end

local function CancelAttachTimer()
    if attachState.timer then
        attachState.timer:Cancel()
        attachState.timer = nil
    end
end

function Router.Abort(reason, silent)
    if not attachState.active then return end
    CancelAttachTimer()
    ClearCursor()
    attachState.active = false
    attachState.pendingSlot = nil
    attachState.queue = {}
    if not silent then
        Core.Print(("Category fill stopped (%s): attached %d item(s)."):format(reason or "cancelled", attachState.attachedCount))
    end
    NotifyStatus(reason or "Idle")
end

function Router.IsAttaching()
    return attachState.active
end

local function IsItemProtectedOrBound(bag, slot, itemID, classID)
    if not itemID then return true end
    local protected = Core.DB().protectedItems
    if protected and protected[itemID] then
        return true
    end
    if classID == CLASS_QUEST then
        return true
    end
    if ItemLocation and ItemLocation.CreateFromBagAndSlot and C_Item and C_Item.IsBound then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        if loc and loc:IsValid() and C_Item.IsBound(loc) then
            return true
        end
    end
    return false
end

local function MatchesCategory(categoryKey, itemID, classID, subClassID, quality)
    local fb = ITEM_CATEGORY_FALLBACK[itemID]
    if fb then
        return fb == categoryKey
    end
    if categoryKey == "herbs" then
        return classID == CLASS_TRADEGOODS and subClassID == SUB_HERB
    elseif categoryKey == "ore" then
        return classID == CLASS_TRADEGOODS and subClassID == SUB_ORE
    elseif categoryKey == "cloth" then
        return classID == CLASS_TRADEGOODS and subClassID == SUB_CLOTH
    elseif categoryKey == "leather" then
        return classID == CLASS_TRADEGOODS and subClassID == SUB_LEATHER
    elseif categoryKey == "enchanting" then
        return classID == CLASS_TRADEGOODS and subClassID == SUB_ENCHANTING
    elseif categoryKey == "boe" then
        return (classID == CLASS_WEAPON or classID == CLASS_ARMOR) and (quality == 2)
    elseif categoryKey == "recipes" then
        return classID == CLASS_RECIPE
    end
    return false
end

local function FindNextFreeSendSlot()
    local maxSend = ATTACHMENTS_MAX_SEND or 12
    for slot = 1, maxSend do
        local name = GetSendMailItem(slot)
        if not name then
            return slot
        end
    end
    return nil
end

local function CountFreeSendSlots()
    local maxSend = ATTACHMENTS_MAX_SEND or 12
    local free = 0
    for slot = 1, maxSend do
        if not GetSendMailItem(slot) then
            free = free + 1
        end
    end
    return free
end

local AttachNext -- forward declaration

local function ConfirmPendingAttach()
    if attachState.pendingSlot then
        local slot = attachState.pendingSlot
        attachState.pendingSlot = nil
        if GetSendMailItem(slot) ~= nil then
            attachState.attachedCount = attachState.attachedCount + 1
            NotifyStatus(("Attaching %s (%d)..."):format(attachState.categoryLabel, attachState.attachedCount))
        end
    end
end

AttachNext = function()
    if not attachState.active then return end
    if InCombatLockdown() then
        Router.Abort("combat started")
        return
    end
    if not MailFrame or not MailFrame:IsShown() or not SendMailFrame or not SendMailFrame:IsShown() then
        Router.Abort("send tab closed", true)
        return
    end

    if #attachState.queue == 0 then
        CancelAttachTimer()
        attachState.active = false
        attachState.pendingSlot = nil
        Core.Print(("Attached %d %s item(s). Review recipient and click Send."):format(
            attachState.attachedCount, attachState.categoryLabel))
        NotifyStatus(("Attached %d %s"):format(attachState.attachedCount, attachState.categoryLabel))
        return
    end

    local sendSlot = FindNextFreeSendSlot()
    if not sendSlot then
        CancelAttachTimer()
        attachState.active = false
        attachState.pendingSlot = nil
        Core.Print(("Mail attachment slots full (%d attached)."):format(attachState.attachedCount))
        NotifyStatus("Attachments full")
        return
    end

    local entry = table.remove(attachState.queue, 1)
    local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
    if not info or info.itemID ~= entry.itemID or info.isLocked then
        -- Item moved or locked; advance immediately
        AttachNext()
        return
    end

    -- Safe attach: PickupContainerItem + ClickSendMailItemButton (NEVER UseContainerItem)
    ClearCursor()
    C_Container.PickupContainerItem(entry.bag, entry.slot)
    if CursorHasItem and CursorHasItem() then
        attachState.pendingSlot = sendSlot
        ClickSendMailItemButton(sendSlot)
        ClearCursor()
        CancelAttachTimer()
        attachState.timer = C_Timer.NewTimer(ATTACH_FALLBACK_SEC, function()
            attachState.timer = nil
            if attachState.active then
                ConfirmPendingAttach()
                AttachNext()
            end
        end)
    else
        ClearCursor()
        AttachNext()
    end
end

function Router.FillCategory(categoryKey)
    if attachState.active then
        Router.Abort("restarted", true)
    end
    if InCombatLockdown() then
        Core.Print("Cannot attach mail items during combat.")
        return
    end
    if not MailFrame or not MailFrame:IsShown() then
        Core.Print("Open a mailbox first.")
        return
    end

    -- Switch to Send Mail tab if needed
    if not SendMailFrame or not SendMailFrame:IsShown() then
        if MailFrameTab2 and MailFrameTab2.Click then
            MailFrameTab2:Click()
        end
    end
    if not SendMailFrame or not SendMailFrame:IsShown() then
        Core.Print("Switch to the Send Mail tab first.")
        return
    end

    local maxSend = ATTACHMENTS_MAX_SEND or 12
    local freeSendSlots = CountFreeSendSlots()
    if freeSendSlots <= 0 then
        Core.Print("All send mail attachment slots are already full.")
        return
    end

    local queue = {}
    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local numSlots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, numSlots do
            if #queue >= freeSendSlots then break end
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not info.isLocked then
                local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(info.itemID)
                if not IsItemProtectedOrBound(bag, slot, info.itemID, classID) then
                    if MatchesCategory(categoryKey, info.itemID, classID, subClassID, info.quality) then
                        queue[#queue + 1] = {
                            bag = bag,
                            slot = slot,
                            itemID = info.itemID,
                        }
                    end
                end
            end
        end
        if #queue >= freeSendSlots then break end
    end

    local label = categoryKey
    for _, cat in ipairs(Router.CATEGORIES) do
        if cat.key == categoryKey then
            label = cat.label
            break
        end
    end

    if #queue == 0 then
        Core.Print(("No unbound %s found in bags."):format(label))
        NotifyStatus("No matching items")
        return
    end

    -- Only set default recipient if recipient box is empty AND draft has no money or existing attachments
    local targetAlt = Core.DB().categoryTargets[categoryKey]
    if targetAlt and targetAlt ~= "" and SendMailNameEditBox then
        local curRecipient = (SendMailNameEditBox:GetText() or ""):match("^%s*(.-)%s*$")
        local draftMoney = GetSendMailMoney and GetSendMailMoney() or 0
        if curRecipient == "" and draftMoney == 0 and freeSendSlots == maxSend then
            SendMailNameEditBox:SetText(Core.ShortName(targetAlt))
        end
    end

    attachState.active = true
    attachState.queue = queue
    attachState.attachedCount = 0
    attachState.pendingSlot = nil
    attachState.categoryLabel = label

    AttachNext()
end

-- ---- Events & Outgoing Mail Ledger Hook ----

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("MAIL_SEND_INFO_UPDATE")
eventFrame:RegisterEvent("MAIL_SEND_SUCCESS")
eventFrame:RegisterEvent("MAIL_FAILED")
eventFrame:RegisterEvent("MAIL_CLOSED")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")

eventFrame:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SEND_INFO_UPDATE" then
        if attachState.active then
            CancelAttachTimer()
            ConfirmPendingAttach()
            AttachNext()
        end
    elseif event == "MAIL_SEND_SUCCESS" then
        if pendingOutgoingMail then
            local m = pendingOutgoingMail
            pendingOutgoingMail = nil
            Core.RecordRecentRecipient(m.target)
            Core.RecordLedger("OUT", m.target, m.subject, m.money, m.count, "Sent")
        end
    elseif event == "MAIL_FAILED" then
        pendingOutgoingMail = nil
    elseif event == "MAIL_CLOSED" then
        pendingOutgoingMail = nil
        Router.Abort("mailbox closed", true)
    elseif event == "PLAYER_REGEN_DISABLED" then
        Router.Abort("combat started")
    end
end)

function Router.Init()
    if type(SendMail) == "function" then
        hooksecurefunc("SendMail", function(target, subject)
            local money = GetSendMailMoney and GetSendMailMoney() or 0
            local maxSend = ATTACHMENTS_MAX_SEND or 12
            local count = 0
            for i = 1, maxSend do
                if GetSendMailItem(i) then
                    count = count + 1
                end
            end
            if target and target ~= "" then
                pendingOutgoingMail = {
                    target = target,
                    subject = subject or "",
                    money = money,
                    count = count,
                }
            else
                pendingOutgoingMail = nil
            end
        end)
    end
end
