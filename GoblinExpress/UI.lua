local _, ns = ...

--[[============================================================================
  GoblinExpress v0.1.0 - UI.lua
  Obsidian / tarnished-gold / crimson-accent UI matching GoblinFrame:
    - Docked MailFrame strip (Inbox Open All / Gold Only / Stop + Send Alt Bar
      & 1-Click Category Fill).
    - Custom COD confirmation frame (NEVER StaticPopupDialogs).
    - /gexpress 3-tab window (Settings & Safety, Alts & Routing, Mail Ledger).
    - Blizzard Settings launcher via Settings.RegisterCanvasLayoutCategory.
============================================================================]]

local UI = {}
ns.UI = UI

local Core = ns.Core
local Inbox = ns.Inbox
local Router = ns.Router

local MAIN_W, MAIN_H = 620, 500
local mainFrame
local mailStrip
local codFrame
local activeTab = 1
local tabPanels = {}
local tabButtons = {}

-- ---- Shared Styling Helpers (GoblinFrame Palette) ----

local function ApplyBackdrop(f, bgR, bgG, bgB, bgA, brR, brG, brB, brA)
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    f:SetBackdropColor(bgR or 0.06, bgG or 0.055, bgB or 0.045, bgA or 0.96)
    f:SetBackdropBorderColor(brR or 0.48, brG or 0.38, brB or 0.22, brA or 1)
end

local function MakeCard(parent, w, h)
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card:SetSize(w, h)
    ApplyBackdrop(card, 0.10, 0.088, 0.070, 0.92, 0.32, 0.26, 0.16, 0.95)
    return card
end

local function MakeButton(parent, width, height, text, onClick, isPrimary, fixedWidth)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetHeight(height)
    b:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })

    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", 0, 0)
    b.labelFs = fs
    b.isPrimary = isPrimary and true or false
    b.minWidth = width
    b.fixedWidth = fixedWidth and true or false

    local function ApplyVisual(self, hovered)
        if not self:IsEnabled() then
            self:SetBackdropColor(0.11, 0.10, 0.085, 0.65)
            self:SetBackdropBorderColor(0.28, 0.24, 0.17, 0.65)
            self.labelFs:SetTextColor(0.50, 0.46, 0.39, 1)
        elseif self.isPrimary then
            if hovered then
                self:SetBackdropColor(0.46, 0.14, 0.11, 0.98)
                self:SetBackdropBorderColor(0.86, 0.68, 0.30, 1)
            else
                self:SetBackdropColor(0.36, 0.10, 0.08, 0.96)
                self:SetBackdropBorderColor(0.68, 0.50, 0.22, 0.98)
            end
            self.labelFs:SetTextColor(1.0, 0.85, 0.28, 1)
        else
            if hovered then
                self:SetBackdropColor(0.20, 0.17, 0.13, 0.98)
                self:SetBackdropBorderColor(0.72, 0.58, 0.30, 1)
            else
                self:SetBackdropColor(0.14, 0.12, 0.095, 0.95)
                self:SetBackdropBorderColor(0.38, 0.31, 0.19, 0.95)
            end
            self.labelFs:SetTextColor(0.92, 0.89, 0.82, 1)
        end
    end
    b.ApplyVisual = ApplyVisual

    function b:SetText(str)
        self.labelFs:SetText(str or "")
        if self.fixedWidth then
            self:SetWidth(self.minWidth)
        else
            local textW = math.ceil(self.labelFs:GetStringWidth() or 0)
            self:SetWidth(math.max(self.minWidth, textW + 18))
        end
    end

    local origSetEnabled = b.SetEnabled
    function b:SetEnabled(flag)
        origSetEnabled(self, flag)
        self:ApplyVisual(false)
    end

    b:SetScript("OnEnter", function(self) self:ApplyVisual(true) end)
    b:SetScript("OnLeave", function(self) self:ApplyVisual(false) end)
    b:SetScript("OnClick", onClick)
    b:SetText(text)
    b:ApplyVisual(false)
    return b
end

local function MakeCheck(parent, label, getVal, setVal)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(240, 22)

    local box = CreateFrame("Frame", nil, btn, "BackdropTemplate")
    box:SetSize(16, 16)
    box:SetPoint("LEFT", 0, 0)
    ApplyBackdrop(box, 0.08, 0.07, 0.06, 1, 0.45, 0.36, 0.20, 1)

    local mark = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mark:SetPoint("CENTER", 0, 0)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", box, "RIGHT", 8, 0)
    fs:SetText(label)

    local function Sync()
        local v = getVal() and true or false
        mark:SetText(v and "|cff6ee78aX|r" or "")
    end
    btn.Sync = Sync
    btn:SetScript("OnClick", function()
        setVal(not getVal())
        Sync()
    end)
    Sync()
    return btn
end

-- ---- Custom COD Confirmation Frame (NEVER StaticPopupDialogs) ----

function UI.ShowCODWarning(mailIndex, sender, subject, codAmount)
    if not codFrame then
        codFrame = CreateFrame("Frame", "GoblinExpressCODConfirmFrame", UIParent, "BackdropTemplate")
        codFrame:SetSize(380, 170)
        codFrame:SetPoint("CENTER", 0, 80)
        codFrame:SetFrameStrata("DIALOG")
        codFrame:EnableMouse(true)
        codFrame:SetMovable(true)
        codFrame:RegisterForDrag("LeftButton")
        codFrame:SetScript("OnDragStart", codFrame.StartMoving)
        codFrame:SetScript("OnDragStop", codFrame.StopMovingOrSizing)
        ApplyBackdrop(codFrame, 0.12, 0.04, 0.04, 0.98, 0.90, 0.25, 0.22, 1)

        local title = codFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOP", 0, -14)
        title:SetText("|cffff5555COD Safety Warning|r")

        local body = codFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        body:SetPoint("TOPLEFT", 18, -44)
        body:SetPoint("TOPRIGHT", -18, -44)
        body:SetJustifyH("CENTER")
        body:SetWordWrap(true)
        codFrame.body = body

        local closeMailBtn = MakeButton(codFrame, 150, 26, "Close Mail (Safe)", function()
            codFrame:Hide()
            if OpenMailFrame and OpenMailFrame:IsShown() then
                HideUIPanel(OpenMailFrame)
            end
        end, true)
        closeMailBtn:SetPoint("BOTTOMLEFT", 24, 16)

        local ackBtn = MakeButton(codFrame, 150, 26, "I Understand", function()
            codFrame:Hide()
        end, false)
        ackBtn:SetPoint("BOTTOMRIGHT", -24, 16)
    end

    codFrame.body:SetText(
        ("Mail #%d from |cffffcc44%s|r\nSubject: %s\n\nCash on Delivery: |cffff5555%s|r\nVerify sender and contents before paying.")
        :format(mailIndex, sender or "Unknown", subject or "(none)", Core.FormatMoney(codAmount))
    )
    codFrame:Show()
end

-- ---- Docked MailFrame Strip ----

local function RefreshMailStrip()
    if not mailStrip or not MailFrame or not MailFrame:IsShown() then return end
    local onSend = SendMailFrame and SendMailFrame:IsShown()
    mailStrip.inboxGroup:SetShown(not onSend)
    mailStrip.sendGroup:SetShown(onSend)

    if onSend then
        -- Populate Alt + Recent quick-recipient buttons
        local alts = Core.GetSameRealmFactionAlts(false)
        local recents = Core.DB().recentRecipients or {}
        local shownNames = {}
        local entries = {}

        for _, alt in ipairs(alts) do
            if #entries < 6 then
                entries[#entries + 1] = {
                    fullName = alt.fullName,
                    label = alt.name,
                    color = Core.GetClassColorHex(alt.classFile),
                    role = alt.role,
                }
                shownNames[alt.fullName] = true
            end
        end
        for _, r in ipairs(recents) do
            if #entries < 6 and not shownNames[r] then
                entries[#entries + 1] = {
                    fullName = r,
                    label = Core.ShortName(r),
                    color = "ffd6ceb8",
                    role = "Recent",
                }
                shownNames[r] = true
            end
        end

        for i, btn in ipairs(mailStrip.altButtons) do
            local e = entries[i]
            if e then
                btn.targetName = e.fullName
                btn.roleText = e.role
                btn:SetText("|c" .. e.color .. e.label .. "|r")
                btn:Show()
            else
                btn:Hide()
            end
        end
    end
end

local function CreateMailStrip()
    if mailStrip or not MailFrame then return end
    mailStrip = CreateFrame("Frame", "GoblinExpressMailStrip", MailFrame, "BackdropTemplate")
    mailStrip:SetHeight(88)
    mailStrip:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 0, -32)
    mailStrip:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, -32)
    ApplyBackdrop(mailStrip, 0.06, 0.055, 0.045, 0.96, 0.48, 0.38, 0.22, 1)

    local brand = mailStrip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    brand:SetPoint("TOPLEFT", 10, -6)
    brand:SetText("|cffffcc44GoblinExpress|r")

    local statusFs = mailStrip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusFs:SetPoint("TOPRIGHT", -10, -6)
    statusFs:SetTextColor(0.82, 0.78, 0.68, 1)
    statusFs:SetText("Ready")
    mailStrip.statusFs = statusFs

    -- Inbox Controls Group
    local inboxGroup = CreateFrame("Frame", nil, mailStrip)
    inboxGroup:SetPoint("TOPLEFT", 8, -24)
    inboxGroup:SetPoint("BOTTOMRIGHT", -8, 6)
    mailStrip.inboxGroup = inboxGroup

    local openAllBtn = MakeButton(inboxGroup, 84, 24, "Open All", function()
        Inbox.Start("ALL")
    end, true)
    openAllBtn:SetPoint("LEFT", 0, 0)

    local goldOnlyBtn = MakeButton(inboxGroup, 84, 24, "Gold Only", function()
        Inbox.Start("GOLD")
    end, false)
    goldOnlyBtn:SetPoint("LEFT", openAllBtn, "RIGHT", 6, 0)

    local stopBtn = MakeButton(inboxGroup, 58, 24, "Stop", function()
        Inbox.Stop("stopped by user")
    end, false)
    stopBtn:SetPoint("LEFT", goldOnlyBtn, "RIGHT", 6, 0)
    stopBtn:SetEnabled(false)
    mailStrip.stopBtn = stopBtn

    local cfgBtn = MakeButton(inboxGroup, 72, 24, "Settings", function()
        UI.ToggleMainWindow()
    end, false)
    cfgBtn:SetPoint("RIGHT", 0, 0)

    -- Send Controls Group (Row 1: Alts, Row 2: Category Fill)
    local sendGroup = CreateFrame("Frame", nil, mailStrip)
    sendGroup:SetPoint("TOPLEFT", 8, -20)
    sendGroup:SetPoint("BOTTOMRIGHT", -8, 4)
    sendGroup:Hide()
    mailStrip.sendGroup = sendGroup

    mailStrip.altButtons = {}
    local prevAlt
    for i = 1, 6 do
        local ab = MakeButton(sendGroup, 48, 18, "", function(self)
            if self.targetName and SendMailNameEditBox then
                SendMailNameEditBox:SetText(Core.ShortName(self.targetName))
            end
        end, false)
        if prevAlt then
            ab:SetPoint("TOPLEFT", prevAlt, "TOPRIGHT", 4, 0)
        else
            ab:SetPoint("TOPLEFT", 0, 0)
        end
        ab:SetScript("OnEnter", function(self)
            self:ApplyVisual(true)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.targetName or "", 1, 0.82, 0)
            if self.roleText and self.roleText ~= "" then
                GameTooltip:AddLine("Role: " .. self.roleText, 0.85, 0.85, 0.85)
            end
            GameTooltip:AddLine("Click to set recipient", 0.6, 0.9, 0.6)
            GameTooltip:Show()
        end)
        ab:SetScript("OnLeave", function(self)
            self:ApplyVisual(false)
            GameTooltip:Hide()
        end)
        ab:Hide()
        mailStrip.altButtons[i] = ab
        prevAlt = ab
    end

    for idx, cat in ipairs(Router.CATEGORIES) do
        local cb = MakeButton(sendGroup, 74, 18, cat.short, function()
            Router.FillCategory(cat.key)
        end, cat.key == "herbs")
        local col = (idx - 1) % 4
        local rowIdx = math.floor((idx - 1) / 4)
        cb:SetPoint("TOPLEFT", col * 78, -22 - rowIdx * 21)
        cb:SetScript("OnEnter", function(self)
            self:ApplyVisual(true)
            local tgt = Core.DB().categoryTargets[cat.key]
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Fill " .. cat.label, 1, 0.82, 0)
            if tgt and tgt ~= "" then
                GameTooltip:AddLine("Target: " .. Core.ShortName(tgt), 0.7, 0.9, 0.7)
            end
            GameTooltip:AddLine("Safely attaches unbound items; you still click Send.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function(self)
            self:ApplyVisual(false)
            GameTooltip:Hide()
        end)
    end

    Inbox.SetStatusCallback(function(text, active)
        statusFs:SetText(text or "Ready")
        stopBtn:SetEnabled(active)
    end)
    Router.SetStatusCallback(function(text)
        statusFs:SetText(text or "Ready")
    end)

    MailFrame:HookScript("OnShow", RefreshMailStrip)
    if SendMailFrame then
        SendMailFrame:HookScript("OnShow", RefreshMailStrip)
        SendMailFrame:HookScript("OnHide", RefreshMailStrip)
    end
    RefreshMailStrip()
end

-- ---- Main /gexpress 3-Tab Window ----

local function SelectTab(idx)
    activeTab = idx
    for i, panel in ipairs(tabPanels) do
        panel:SetShown(i == idx)
    end
    for i, btn in ipairs(tabButtons) do
        btn.isPrimary = (i == idx)
        btn:ApplyVisual(false)
    end
    UI.RefreshMainWindow()
end

local function BuildSettingsTab(parent)
    local card = MakeCard(parent, MAIN_W - 28, 220)
    card:SetPoint("TOPLEFT", 14, -10)

    local hdr = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", 14, -12)
    hdr:SetText("|cffffcc44Inbox Safety & Open All|r")

    local s = Core.DB().settings
    local c1 = MakeCheck(card, "Skip COD mails during Open All", function() return Core.DB().settings.skipCOD end, function(v) Core.DB().settings.skipCOD = v end)
    c1:SetPoint("TOPLEFT", 14, -38)

    local c2 = MakeCheck(card, "Skip Auction House mails", function() return Core.DB().settings.skipAH end, function(v) Core.DB().settings.skipAH = v end)
    c2:SetPoint("TOPLEFT", 14, -64)

    local c3 = MakeCheck(card, "Skip GM / Blizzard mails", function() return Core.DB().settings.skipGM end, function(v) Core.DB().settings.skipGM = v end)
    c3:SetPoint("TOPLEFT", 14, -90)

    local resLabel = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    resLabel:SetPoint("TOPLEFT", 14, -126)

    local minusBtn = MakeButton(card, 26, 22, "-", function()
        local cur = Core.DB().settings.bagReserve or 1
        Core.DB().settings.bagReserve = math.max(0, cur - 1)
        UI.RefreshMainWindow()
    end, false, true)
    minusBtn:SetPoint("TOPLEFT", 260, -122)

    local plusBtn = MakeButton(card, 26, 22, "+", function()
        local cur = Core.DB().settings.bagReserve or 1
        Core.DB().settings.bagReserve = math.min(20, cur + 1)
        UI.RefreshMainWindow()
    end, false, true)
    plusBtn:SetPoint("LEFT", minusBtn, "RIGHT", 6, 0)

    local codLabel = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    codLabel:SetPoint("TOPLEFT", 14, -160)

    local codDown = MakeButton(card, 44, 22, "-1g", function()
        local cur = Core.DB().settings.codConfirmCopper or 10000
        Core.DB().settings.codConfirmCopper = math.max(0, cur - 10000)
        UI.RefreshMainWindow()
    end, false, true)
    codDown:SetPoint("TOPLEFT", 260, -156)

    local codUp = MakeButton(card, 44, 22, "+1g", function()
        local cur = Core.DB().settings.codConfirmCopper or 10000
        Core.DB().settings.codConfirmCopper = cur + 10000
        UI.RefreshMainWindow()
    end, false, true)
    codUp:SetPoint("LEFT", codDown, "RIGHT", 6, 0)

    -- Protected items card
    local protCard = MakeCard(parent, MAIN_W - 28, 170)
    protCard:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10)

    local phdr = protCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    phdr:SetPoint("TOPLEFT", 14, -12)
    phdr:SetText("|cffffcc44Protected Item IDs (Never Auto-Attached)|r")

    local idBox = CreateFrame("EditBox", nil, protCard, "BackdropTemplate")
    idBox:SetSize(110, 24)
    idBox:SetPoint("TOPLEFT", 14, -38)
    idBox:SetAutoFocus(false)
    idBox:SetNumeric(true)
    idBox:SetFontObject("GameFontHighlightSmall")
    idBox:SetTextInsets(6, 6, 0, 0)
    ApplyBackdrop(idBox, 0.05, 0.045, 0.04, 1, 0.40, 0.32, 0.20, 1)

    local addBtn = MakeButton(protCard, 90, 24, "Add / Toggle", function()
        local id = tonumber(idBox:GetText())
        if id and id > 0 then
            local p = Core.DB().protectedItems
            if p[id] then p[id] = nil else p[id] = true end
            idBox:SetText("")
            UI.RefreshMainWindow()
        end
    end, true)
    addBtn:SetPoint("LEFT", idBox, "RIGHT", 8, 0)

    local protListFs = protCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    protListFs:SetPoint("TOPLEFT", 14, -74)
    protListFs:SetPoint("BOTTOMRIGHT", -14, 12)
    protListFs:SetJustifyH("LEFT")
    protListFs:SetJustifyV("TOP")
    protListFs:SetWordWrap(true)

    parent.Refresh = function()
        c1.Sync(); c2.Sync(); c3.Sync()
        local cfg = Core.DB().settings
        resLabel:SetText(("Bag-Space Guard Reserve: |cffffcc44%d|r regular free slot(s)"):format(cfg.bagReserve or 1))
        codLabel:SetText(("COD Warning Threshold: |cffffcc44%s|r"):format(Core.FormatMoney(cfg.codConfirmCopper or 10000)))
        local ids = {}
        for id in pairs(Core.DB().protectedItems) do
            ids[#ids + 1] = tostring(id)
        end
        table.sort(ids)
        protListFs:SetText("Protected IDs: " .. (#ids > 0 and table.concat(ids, ", ") or "(none)"))
    end
end

local function BuildAltsTab(parent)
    local altsCard = MakeCard(parent, MAIN_W - 28, 190)
    altsCard:SetPoint("TOPLEFT", 14, -10)

    local hdr = altsCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", 14, -12)
    hdr:SetText("|cffffcc44Same-Realm & Faction Alts|r")

    local altsFs = altsCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    altsFs:SetPoint("TOPLEFT", 14, -36)
    altsFs:SetPoint("BOTTOMRIGHT", -14, 12)
    altsFs:SetJustifyH("LEFT")
    altsFs:SetJustifyV("TOP")
    altsFs:SetWordWrap(true)

    local routeCard = MakeCard(parent, MAIN_W - 28, 200)
    routeCard:SetPoint("TOPLEFT", altsCard, "BOTTOMLEFT", 0, -10)

    local rhdr = routeCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rhdr:SetPoint("TOPLEFT", 14, -12)
    rhdr:SetText("|cffffcc44Category Default Recipients (Click to Cycle Alt)|r")

    local catRows = {}
    for i, cat in ipairs(Router.CATEGORIES) do
        local col = (i <= 4) and 0 or 1
        local row = (i <= 4) and i or (i - 4)
        local btn = MakeButton(routeCard, 270, 26, "", function()
            local alts = Core.GetSameRealmFactionAlts(false)
            local cur = Core.DB().categoryTargets[cat.key]
            local nextTarget = nil
            if #alts > 0 then
                local foundIdx = 0
                for idx, a in ipairs(alts) do
                    if a.fullName == cur then foundIdx = idx break end
                end
                if foundIdx == 0 then
                    nextTarget = alts[1].fullName
                elseif foundIdx < #alts then
                    nextTarget = alts[foundIdx + 1].fullName
                else
                    nextTarget = nil
                end
            end
            Core.DB().categoryTargets[cat.key] = nextTarget
            UI.RefreshMainWindow()
        end, false, true)
        btn:SetPoint("TOPLEFT", 14 + col * 284, -38 - (row - 1) * 34)
        catRows[cat.key] = { btn = btn, label = cat.label }
    end

    parent.Refresh = function()
        local alts = Core.GetSameRealmFactionAlts(true)
        local lines = {}
        for _, a in ipairs(alts) do
            local role = (a.role and a.role ~= "") and (" [" .. a.role .. "]") or ""
            lines[#lines + 1] = ("|c%s%s|r%s  |cff998f7c(%s)|r"):format(
                Core.GetClassColorHex(a.classFile), a.fullName, role, a.faction or "")
        end
        altsFs:SetText(#lines > 0 and table.concat(lines, "\n") or "Log into your alts on this realm to register them automatically.")
        for key, row in pairs(catRows) do
            local tgt = Core.DB().categoryTargets[key]
            row.btn:SetText(("%s: |cffffcc44%s|r"):format(row.label, tgt and Core.ShortName(tgt) or "(current recipient)"))
        end
    end
end

local function BuildLedgerTab(parent)
    local topBar = CreateFrame("Frame", nil, parent)
    topBar:SetSize(MAIN_W - 28, 30)
    topBar:SetPoint("TOPLEFT", 14, -10)

    local searchLbl = topBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchLbl:SetPoint("LEFT", 0, 0)
    searchLbl:SetText("Filter:")

    local searchBox = CreateFrame("EditBox", nil, topBar, "BackdropTemplate")
    searchBox:SetSize(220, 24)
    searchBox:SetPoint("LEFT", searchLbl, "RIGHT", 8, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetTextInsets(6, 6, 0, 0)
    ApplyBackdrop(searchBox, 0.05, 0.045, 0.04, 1, 0.40, 0.32, 0.20, 1)
    searchBox:SetScript("OnTextChanged", function()
        if parent.Refresh then parent.Refresh() end
    end)

    local clearBtn = MakeButton(topBar, 90, 24, "Clear Ledger", function()
        Core.ClearLedger()
        UI.RefreshMainWindow()
    end, false)
    clearBtn:SetPoint("RIGHT", 0, 0)

    local card = MakeCard(parent, MAIN_W - 28, 355)
    card:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 0, -8)

    local scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -10)
    scroll:SetPoint("BOTTOMRIGHT", -28, 10)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(MAIN_W - 70, 340)
    scroll:SetScrollChild(content)

    local listFs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    listFs:SetPoint("TOPLEFT", 0, 0)
    listFs:SetWidth(MAIN_W - 74)
    listFs:SetJustifyH("LEFT")
    listFs:SetJustifyV("TOP")
    listFs:SetWordWrap(true)

    parent.Refresh = function()
        local filter = (searchBox:GetText() or ""):lower()
        local entries = Core.GetLedger()
        local lines = {}
        for _, e in ipairs(entries) do
            local linePlain = ("%s %s %s"):format(e.peer or "", e.subject or "", e.summary or ""):lower()
            if filter == "" or linePlain:find(filter, 1, true) then
                local dirTag = e.dir == "OUT" and "|cffff8866OUT|r" or "|cff6ee78aIN|r"
                local moneyStr = (e.money and e.money > 0) and (" " .. Core.FormatMoney(e.money)) or ""
                local itemStr = (e.items and e.items > 0) and (" [" .. e.items .. " item]") or ""
                lines[#lines + 1] = ("|cff998f7c%s|r %s |cffffcc44%s|r: %s%s%s"):format(
                    Core.FormatTimestamp(e.ts), dirTag, e.peer or "?", e.subject or "", moneyStr, itemStr)
            end
        end
        listFs:SetText(#lines > 0 and table.concat(lines, "\n") or "No mail ledger entries yet.")
        content:SetHeight(math.max(340, (listFs:GetStringHeight() or 300) + 20))
    end
end

local function CreateMainWindow()
    if mainFrame then return mainFrame end
    mainFrame = CreateFrame("Frame", "GoblinExpressMainFrame", UIParent, "BackdropTemplate")
    mainFrame:SetSize(MAIN_W, MAIN_H)
    mainFrame:SetPoint("CENTER")
    mainFrame:SetFrameStrata("HIGH")
    mainFrame:EnableMouse(true)
    mainFrame:SetMovable(true)
    mainFrame:RegisterForDrag("LeftButton")
    mainFrame:SetScript("OnDragStart", mainFrame.StartMoving)
    mainFrame:SetScript("OnDragStop", mainFrame.StopMovingOrSizing)
    ApplyBackdrop(mainFrame, 0.06, 0.055, 0.045, 0.96, 0.48, 0.38, 0.22, 1)

    tinsert(UISpecialFrames, "GoblinExpressMainFrame")

    local title = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("|cffffcc44GoblinExpress|r |cff998f7cv" .. Core.VERSION .. "|r")

    local closeBtn = MakeButton(mainFrame, 24, 24, "X", function() mainFrame:Hide() end, false, true)
    closeBtn:SetPoint("TOPRIGHT", -12, -12)

    local tabNames = { "Settings & Safety", "Alts & Routing", "Mail Ledger" }
    local prevTab
    for i, name in ipairs(tabNames) do
        local tb = MakeButton(mainFrame, 120, 26, name, function() SelectTab(i) end, i == 1)
        if prevTab then
            tb:SetPoint("LEFT", prevTab, "RIGHT", 6, 0)
        else
            tb:SetPoint("TOPLEFT", 14, -44)
        end
        tabButtons[i] = tb
        prevTab = tb

        local panel = CreateFrame("Frame", nil, mainFrame)
        panel:SetPoint("TOPLEFT", 0, -76)
        panel:SetPoint("BOTTOMRIGHT", 0, 10)
        panel:Hide()
        tabPanels[i] = panel
    end

    BuildSettingsTab(tabPanels[1])
    BuildAltsTab(tabPanels[2])
    BuildLedgerTab(tabPanels[3])

    SelectTab(1)
    mainFrame:Hide()
    return mainFrame
end

function UI.RefreshMainWindow()
    if not mainFrame or not mainFrame:IsShown() then return end
    local panel = tabPanels[activeTab]
    if panel and panel.Refresh then
        panel.Refresh()
    end
end

function UI.RefreshLedger()
    if mainFrame and mainFrame:IsShown() and activeTab == 3 and tabPanels[3] and tabPanels[3].Refresh then
        tabPanels[3].Refresh()
    end
end

function UI.ShowTab(idx)
    CreateMainWindow()
    mainFrame:Show()
    SelectTab(idx)
end

function UI.ToggleMainWindow()
    CreateMainWindow()
    if mainFrame:IsShown() then
        mainFrame:Hide()
    else
        mainFrame:Show()
        UI.RefreshMainWindow()
    end
end

-- ---- Blizzard Settings Panel ----

local function RegisterSettingsPanel()
    if not Settings or not Settings.RegisterCanvasLayoutCategory or not Settings.RegisterAddOnCategory then
        return
    end
    local panel = CreateFrame("Frame")
    panel.name = "GoblinExpress"

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("GoblinExpress v" .. Core.VERSION)

    local desc = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetText("Fast mailbox Open All, Gold Only, smart alt material routing, COD safety, and mail ledger.")

    local openBtn = MakeButton(panel, 180, 28, "Open GoblinExpress (/gexpress)", function()
        UI.ToggleMainWindow()
    end, true)
    openBtn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -16)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "GoblinExpress")
    Settings.RegisterAddOnCategory(category)
end

function UI.Init()
    CreateMailStrip()
    RegisterSettingsPanel()
end
