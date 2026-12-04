local addonName, ns = ...

--[[============================================================================
  GoblinExpress v0.1.0 - Core.lua
  SavedVariables, normalized Name-Realm + faction alt registry, Mail Ledger,
  money formatting, slash commands (/gexpress), and Addon Compartment entrypoint.
============================================================================]]

local Core = {}
ns.Core = Core

local VERSION = "0.1.0"
Core.VERSION = VERSION
Core.ADDON_NAME = addonName or "GoblinExpress"

local LEDGER_CAP = 100
local RECENT_CAP = 15

local DEFAULTS = {
    alts = {},
    recentRecipients = {},
    ledger = {},
    protectedItems = {},
    protectedInitialized = false,
    settings = {
        bagReserve = 1,
        skipCOD = true,
        skipAH = false,
        skipGM = true,
        codConfirmCopper = 10000, -- 1g
    },
    categoryTargets = {},
    frameScale = 1,
}

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = {}
            end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

function Core.DB()
    if type(GoblinExpressDB) ~= "table" then
        GoblinExpressDB = {}
    end
    CopyDefaults(GoblinExpressDB, DEFAULTS)
    if not GoblinExpressDB.protectedInitialized then
        GoblinExpressDB.protectedItems[6948] = true -- Hearthstone default once
        GoblinExpressDB.protectedInitialized = true
    end
    return GoblinExpressDB
end

function Core.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffcc44[GoblinExpress]|r " .. tostring(msg))
end

function Core.NormalizeRealm(realm)
    if realm and realm ~= "" then
        return (realm:gsub("[%s%-]", ""))
    end
    if GetNormalizedRealmName then
        local nr = GetNormalizedRealmName()
        if nr and nr ~= "" then return nr end
    end
    local r = GetRealmName and GetRealmName() or "UnknownRealm"
    return (r:gsub("[%s%-]", ""))
end

function Core.NormalizeName(name, realm)
    if not name or name == "" then return "" end
    local base, explicitRealm = name:match("^([^%-]+)%-(.+)$")
    if base and explicitRealm then
        return base .. "-" .. Core.NormalizeRealm(explicitRealm)
    end
    return name .. "-" .. Core.NormalizeRealm(realm)
end

function Core.ShortName(fullName)
    if not fullName then return "" end
    local myRealm = Core.NormalizeRealm()
    local base, realm = fullName:match("^([^%-]+)%-(.+)$")
    if base and realm and realm == myRealm then
        return base
    end
    return fullName
end

function Core.GetPlayerInfo()
    -- On WoW Forever, UnitFullName("player") returns (firstName, surname), NOT (name, realm).
    -- Always read realm from GetNormalizedRealmName() / GetRealmName().
    local name = UnitName("player") or "Unknown"
    local realm = Core.NormalizeRealm(nil)
    local fullName = name .. "-" .. realm
    local _, classFile = UnitClass("player")
    local faction = UnitFactionGroup("player") or "Neutral"
    return {
        name = name,
        realm = realm,
        fullName = fullName,
        classFile = classFile or "WARRIOR",
        faction = faction,
    }
end

function Core.GetPlayerKey()
    return Core.GetPlayerInfo().fullName
end

function Core.RegisterCurrentAlt()
    local db = Core.DB()
    local info = Core.GetPlayerInfo()
    local existing = db.alts[info.fullName]
    local role = existing and existing.role or ""
    db.alts[info.fullName] = {
        name = info.name,
        realm = info.realm,
        fullName = info.fullName,
        classFile = info.classFile,
        faction = info.faction,
        role = role,
        lastSeen = GetServerTime and GetServerTime() or time(),
    }
end

function Core.GetSameRealmFactionAlts(includeSelf)
    local db = Core.DB()
    local me = Core.GetPlayerInfo()
    local list = {}
    for fullName, entry in pairs(db.alts) do
        if type(entry) == "table"
            and entry.realm == me.realm
            and entry.faction == me.faction
            and (includeSelf or fullName ~= me.fullName)
        then
            list[#list + 1] = entry
        end
    end
    table.sort(list, function(a, b)
        return (a.name or "") < (b.name or "")
    end)
    return list
end

function Core.SetAltRole(fullName, role)
    local db = Core.DB()
    if db.alts[fullName] then
        db.alts[fullName].role = tostring(role or ""):sub(1, 24)
    end
end

function Core.RemoveAlt(fullName)
    local db = Core.DB()
    if fullName ~= Core.GetPlayerKey() then
        db.alts[fullName] = nil
    end
end

function Core.RecordRecentRecipient(recipient)
    if not recipient or recipient == "" then return end
    local norm = Core.NormalizeName(recipient)
    if norm == Core.GetPlayerKey() then return end
    local db = Core.DB()
    local rec = db.recentRecipients
    for i = #rec, 1, -1 do
        if rec[i] == norm then
            table.remove(rec, i)
        end
    end
    table.insert(rec, 1, norm)
    while #rec > RECENT_CAP do
        table.remove(rec)
    end
end

function Core.RecordLedger(direction, peer, subject, money, itemCount, summary)
    local db = Core.DB()
    local key = Core.GetPlayerKey()
    if type(db.ledger[key]) ~= "table" then
        db.ledger[key] = {}
    end
    local entries = db.ledger[key]
    table.insert(entries, 1, {
        ts = GetServerTime and GetServerTime() or time(),
        dir = direction == "OUT" and "OUT" or "IN",
        peer = peer or "Unknown",
        subject = subject or "",
        money = tonumber(money) or 0,
        items = tonumber(itemCount) or 0,
        summary = summary or "",
    })
    while #entries > LEDGER_CAP do
        table.remove(entries)
    end
    if ns.UI and ns.UI.RefreshLedger then
        ns.UI.RefreshLedger()
    end
end

function Core.GetLedger()
    local db = Core.DB()
    local key = Core.GetPlayerKey()
    if type(db.ledger[key]) ~= "table" then
        db.ledger[key] = {}
    end
    return db.ledger[key]
end

function Core.ClearLedger()
    local db = Core.DB()
    db.ledger[Core.GetPlayerKey()] = {}
end

function Core.FormatMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper < 0 then copper = 0 end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return ("%dg %02ds %02dc"):format(g, s, c)
    elseif s > 0 then
        return ("%ds %02dc"):format(s, c)
    end
    return ("%dc"):format(c)
end

function Core.GetClassColorHex(classFile)
    if C_ClassColor and C_ClassColor.GetClassColor and classFile then
        local c = C_ClassColor.GetClassColor(classFile)
        if c and c.GenerateHexColor then
            return c:GenerateHexColor()
        end
    end
    if RAID_CLASS_COLORS and classFile and RAID_CLASS_COLORS[classFile] then
        local c = RAID_CLASS_COLORS[classFile]
        return ("ff%02x%02x%02x"):format(
            math.floor((c.r or 1) * 255 + 0.5),
            math.floor((c.g or 1) * 255 + 0.5),
            math.floor((c.b or 1) * 255 + 0.5)
        )
    end
    return "ffe8e0cc"
end

function Core.FormatTimestamp(ts)
    if not ts then return "" end
    return date("%m/%d %H:%M", ts)
end

-- ---- Initialization & Slash Commands ----

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        Core.DB()
        Core.RegisterCurrentAlt()
        if ns.Inbox and ns.Inbox.Init then ns.Inbox.Init() end
        if ns.Router and ns.Router.Init then ns.Router.Init() end
        if ns.UI and ns.UI.Init then ns.UI.Init() end
    end
end)

SLASH_GOBLINEXPRESS1 = "/gexpress"
SLASH_GOBLINEXPRESS2 = "/goblinexpress"
SlashCmdList["GOBLINEXPRESS"] = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, arg = msg:match("^(%S+)%s*(.*)$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "ui" or cmd == "config" then
        if ns.UI and ns.UI.ToggleMainWindow then
            ns.UI.ToggleMainWindow()
        end
    elseif cmd == "ledger" then
        if ns.UI and ns.UI.ShowTab then
            ns.UI.ShowTab(3)
        end
    elseif cmd == "alts" then
        if ns.UI and ns.UI.ShowTab then
            ns.UI.ShowTab(2)
        end
    elseif cmd == "reserve" then
        local n = tonumber(arg)
        if n and n >= 0 and n <= 20 then
            Core.DB().settings.bagReserve = math.floor(n)
            Core.Print(("Bag reserve set to %d free regular slot(s)."):format(Core.DB().settings.bagReserve))
            if ns.UI and ns.UI.RefreshMainWindow then ns.UI.RefreshMainWindow() end
        else
            Core.Print("Usage: /gexpress reserve <0-20>")
        end
    elseif cmd == "protect" then
        local id = tonumber(arg)
        if id and id > 0 then
            local prot = Core.DB().protectedItems
            if prot[id] then
                prot[id] = nil
                Core.Print(("Removed itemID %d from Protected List."):format(id))
            else
                prot[id] = true
                Core.Print(("Added itemID %d to Protected List."):format(id))
            end
            if ns.UI and ns.UI.RefreshMainWindow then ns.UI.RefreshMainWindow() end
        else
            Core.Print("Usage: /gexpress protect <itemID>")
        end
    elseif cmd == "help" then
        Core.Print("Commands: /gexpress (toggle window), /gexpress ledger, /gexpress alts, /gexpress reserve <N>, /gexpress protect <itemID>")
    else
        if ns.UI and ns.UI.ToggleMainWindow then
            ns.UI.ToggleMainWindow()
        end
    end
end

function GoblinExpress_OnAddonCompartmentClick()
    if ns.UI and ns.UI.ToggleMainWindow then
        ns.UI.ToggleMainWindow()
    end
end
