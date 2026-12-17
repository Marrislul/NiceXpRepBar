-- Nice XP & Rep Bar
--
-- An experience bar that also shows rested XP and the XP waiting in your
-- quest log, with played time, session time, XP per hour and the time left
-- to the next level. Below (or above) it, an optional bar for the reputation
-- you watch. The idea comes from the Experience Bar WeakAura by Luxthos and
-- Daemoos; the code is written from scratch.
--
-- The reputation bar always shows the faction the game watches, so when
-- Auto Rep Bar switches the watched faction, this bar follows. While this
-- addon shows a bar, Blizzard's own XP or reputation bar is hidden (both
-- options, on by default), the same way Bye Bye XPBar hides the XP bar.

local Addon = LibStub("AceAddon-3.0"):NewAddon("NiceXpRepBar", "AceEvent-3.0")
local AceConfig = LibStub("AceConfig-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")

local issecretvalue = issecretvalue or function() return false end
local floor, min, max, format = math.floor, math.min, math.max, string.format

local function IsSecret(value)
    return value ~= nil and issecretvalue(value)
end

local db      -- profile settings
local session -- this character's session data

---------------------------------------------------------------------------
-- Texts on the bars (the options are English only)
---------------------------------------------------------------------------

local L = {
    maxLevel = "Max level",
    timeThisLevel = "Time this level: %s",
    timePlayed = "Time played: %s",
    played = "Played: %s",
    session = "Session: %s",
    levelUpIn = "Level up in: %s (%s XP/h)",
    completed = "Completed: %s",
    rested = "Rested: %s",
    repSession = "This session: %s (%s/h)",
    nextStanding = "Next standing in: %s",
    paragon = "Paragon",
    renown = "Renown %d",
}
if GetLocale() == "deDE" then
    L.maxLevel = "Höchststufe"
    L.timeThisLevel = "Zeit auf dieser Stufe: %s"
    L.timePlayed = "Gespielte Zeit: %s"
    L.played = "Gespielt: %s"
    L.session = "Sitzung: %s"
    L.levelUpIn = "Stufenaufstieg in: %s (%s EP/h)"
    L.completed = "Abgeschlossen: %s"
    L.rested = "Erholt: %s"
    L.repSession = "Diese Sitzung: %s (%s/h)"
    L.nextStanding = "Nächster Rang in: %s"
    L.renown = "Ruhm %d"
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local defaults = {
    profile = {
        locked = false,
        position = nil,   -- { x, y }: top center of the bars, in UIParent units
        xpMode = "leveling", -- "leveling", "always", "never"
        repMode = "always",  -- "always", "maxlevel", "never"
        repAbove = false,
        hideInCombat = false,
        hoverLines = false,  -- texts above and below the bars only on mouseover
        hideBlizzardXP = true,
        hideBlizzardRep = true,
        resetOnReload = false,

        showRested = true,
        showCompleted = true,
        showIncomplete = false,
        xpText = {
            level = true, xp = true, percent = true,
            levelTime = true, played = false, sessionTime = true,
            levelUp = true, completedRested = true,
        },

        repStandingColor = true,
        repText = { name = true, value = true, standing = true, session = true, nextStanding = true },

        width = 600,
        xpHeight = 25,
        repHeight = 18,
        gap = 4,
        scale = 1,
        ticks = false,
        texture = "Interface\\TargetingFrame\\UI-StatusBar",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        outline = "THICKOUTLINE",
        strata = "LOW",
        classColor = false,
        colors = {
            xp = { 0.34, 0.39, 1, 1 },
            xp2 = { 0.78, 0.38, 1, 1 },
            rested = { 0.31, 0.56, 1, 0.5 },
            completed = { 1, 0.59, 0, 1 },
            incomplete = { 1, 0.82, 0, 0.6 },
            background = { 0, 0, 0, 0.5 },
            rep = { 0, 0.6, 0.1, 1 },
            text = { 1, 1, 1, 1 },
        },
    },
    char = {
        session = {},
    },
}

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------

local function FormatTime(seconds)
    seconds = floor(seconds or 0)
    if seconds < 60 then return "< 1m" end
    local days = floor(seconds / 86400)
    local hours = floor(seconds % 86400 / 3600)
    local minutes = floor(seconds % 3600 / 60)
    if days > 0 then return format("%dd %dh %dm", days, hours, minutes) end
    if hours > 0 then return format("%dh %dm", hours, minutes) end
    return format("%dm", minutes)
end

local function Number(n)
    return BreakUpLargeNumbers(floor(n + 0.5))
end

local function Short(n)
    local size = math.abs(n)
    if size >= 1e6 then return format("%.1fM", n / 1e6) end
    if size >= 1e4 then return format("%.1fK", n / 1e3) end
    return Number(n)
end

local function Percent(fraction)
    return format("%.1f%%", fraction * 100)
end

local function ColorCode(color)
    return format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

---------------------------------------------------------------------------
-- Media: a few built-in fonts and textures, plus SharedMedia's if another
-- addon loaded it
---------------------------------------------------------------------------

local FONTS = {
    ["Fonts\\FRIZQT__.TTF"] = "Friz Quadrata",
    ["Fonts\\ARIALN.TTF"] = "Arial Narrow",
    ["Fonts\\SKURRI.TTF"] = "Skurri",
    ["Fonts\\MORPHEUS.TTF"] = "Morpheus",
}
local TEXTURES = {
    ["Interface\\TargetingFrame\\UI-StatusBar"] = "Blizzard",
    ["Interface\\Buttons\\WHITE8X8"] = "Flat",
    ["Interface\\RaidFrame\\Raid-Bar-Hp-Fill"] = "Raid",
    ["Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar"] = "Skill",
}

local function MediaList(builtIn, kind)
    local list = CopyTable(builtIn)
    local LSM = LibStub("LibSharedMedia-3.0", true)
    if LSM then
        for name, path in pairs(LSM:HashTable(kind)) do
            if type(path) == "string" then list[path] = name end
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Session: XP and reputation gained since login
---------------------------------------------------------------------------

local function StartSession()
    wipe(session)
    session.start = GetServerTime()
    session.gainedXP = 0
    session.lastXP = UnitXP("player") or 0
    session.lastMaxXP = UnitXPMax("player") or 0
    session.rep = {} -- factionID -> progress at session start
end

local function SessionSeconds()
    return max(GetServerTime() - (session.start or GetServerTime()), 0)
end

local function NoteXPGain()
    local current, total = UnitXP("player") or 0, UnitXPMax("player") or 0
    local last = session.lastXP or current
    local gained = current - last
    if gained < 0 then -- leveled up: rest of the old level plus the new XP
        gained = (session.lastMaxXP or 0) - last + current
    end
    session.gainedXP = (session.gainedXP or 0) + max(gained, 0)
    session.lastXP, session.lastMaxXP = current, total
end

---------------------------------------------------------------------------
-- Played time (asked from the server once per login or reload)
---------------------------------------------------------------------------

local played -- { total, level, at = GetTime() of the answer }

-- The game prints the answer to /played into the chat. When we ask, the
-- chat windows stop listening for that one answer.
local muted

local function Unmute()
    if not muted then return end
    for _, chatFrame in ipairs(muted) do
        chatFrame:RegisterEvent("TIME_PLAYED_MSG")
    end
    muted = nil
end

local function RequestPlayedQuietly()
    if muted then return end
    muted = {}
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local chatFrame = _G["ChatFrame" .. i]
        if chatFrame and chatFrame:IsEventRegistered("TIME_PLAYED_MSG") then
            chatFrame:UnregisterEvent("TIME_PLAYED_MSG")
            table.insert(muted, chatFrame)
        end
    end
    RequestTimePlayed()
    C_Timer.After(10, Unmute) -- in case no answer comes
end

local function PlayedTotal()
    return played and played.total + (GetTime() - played.at)
end

local function PlayedThisLevel()
    return played and played.level + (GetTime() - played.at)
end

---------------------------------------------------------------------------
-- Experience
---------------------------------------------------------------------------

local function AtMaxLevel()
    if IsXPUserDisabled and IsXPUserDisabled() then return true end
    if GameRulesUtil and GameRulesUtil.IsPlayerAtEffectiveMaxLevel then
        return GameRulesUtil.IsPlayerAtEffectiveMaxLevel()
    end
    return UnitLevel("player") >= GetMaxPlayerLevel()
end

local questXP = { complete = 0, incomplete = 0 }

local function CountQuestXP()
    local complete, incomplete = 0, 0
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local questID = info and not info.isHeader and info.questID
        if questID and questID > 0 then
            local reward = GetQuestLogRewardXP(questID) or 0
            if reward > 0 then
                if C_QuestLog.IsComplete(questID) or C_QuestLog.ReadyForTurnIn(questID) then
                    complete = complete + reward
                else
                    incomplete = incomplete + reward
                end
            end
        end
    end
    questXP.complete, questXP.incomplete = complete, incomplete
end

---------------------------------------------------------------------------
-- Reputation
---------------------------------------------------------------------------

local MAX_REACTION = MAX_REPUTATION_REACTION or 8

-- Where a faction stands: value/max within the current standing, the
-- standing's name and color, and a running total to measure gains with.
-- nil if the game hides the values right now.
local function Progress(data)
    local id = data.factionID
    if IsSecret(id) or IsSecret(data.currentStanding) or IsSecret(data.reaction) then return nil end

    local p = { id = id, name = data.name, reaction = data.reaction, total = data.currentStanding }
    local low, high, value = data.currentReactionThreshold, data.nextReactionThreshold, data.currentStanding

    local friendship = C_GossipInfo and C_GossipInfo.GetFriendshipReputation
        and C_GossipInfo.GetFriendshipReputation(id)

    if C_Reputation.IsFactionParagonForCurrentPlayer and C_Reputation.IsFactionParagonForCurrentPlayer(id) then
        local earned, threshold, _, rewardWaiting = C_Reputation.GetFactionParagonInfo(id)
        earned, threshold = earned or 0, threshold or 1
        low, high, value = 0, threshold, earned % threshold
        if rewardWaiting then value = threshold end
        p.standing = L.paragon
        p.total = data.currentStanding + earned
    elseif C_Reputation.IsMajorFaction and C_Reputation.IsMajorFaction(id)
        and C_MajorFactions and C_MajorFactions.GetMajorFactionData(id) then
        local major = C_MajorFactions.GetMajorFactionData(id)
        low, high, value = 0, major.renownLevelThreshold, major.renownReputationEarned
        p.standing = L.renown:format(major.renownLevel)
        p.color = { 0, 0.6, 1 }
        p.total = major.renownLevel * major.renownLevelThreshold + major.renownReputationEarned
    elseif friendship and friendship.friendshipFactionID and friendship.friendshipFactionID > 0 then
        p.standing = friendship.reaction
        p.total = friendship.standing
        p.reaction = 5 -- friendships use one color
        if friendship.nextThreshold then
            low, high, value = friendship.reactionThreshold, friendship.nextThreshold, friendship.standing
        else
            p.capped = true
        end
    else
        p.standing = GetText("FACTION_STANDING_LABEL" .. data.reaction, UnitSex("player"))
        if data.reaction >= MAX_REACTION then p.capped = true end
    end

    if p.capped or not high or high <= low then
        p.value, p.max, p.capped = 1, 1, true
    else
        p.value, p.max = value - low, high - low
    end
    if not p.color then
        local color = FACTION_BAR_COLORS and FACTION_BAR_COLORS[p.reaction]
        p.color = color and { color.r, color.g, color.b } or { 0, 0.6, 0.1 }
    end
    return p
end

local function WatchedData()
    local data = C_Reputation.GetWatchedFactionData()
    if data and not IsSecret(data.factionID) and data.factionID and data.factionID > 0 then
        return data
    end
end

-- Remember where every faction in the list stands when we first see it this
-- session, so a gain counts even if the bar switches to the faction after it.
local function NoteRepStarts()
    for i = 1, C_Reputation.GetNumFactions() do
        local data = C_Reputation.GetFactionDataByIndex(i)
        if data and not IsSecret(data.factionID) and data.factionID and data.factionID > 0
            and session.rep[data.factionID] == nil and (not data.isHeader or data.isHeaderWithRep) then
            local p = Progress(data)
            if p then session.rep[data.factionID] = p.total end
        end
    end
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------

local root = CreateFrame("Frame", "NiceXpRepBarFrame", UIParent)
root:SetMovable(true)
root:SetClampedToScreen(true)
root:RegisterForDrag("LeftButton")
root:Hide()

-- name -> point on the text, point on the bar, x, y, justify, outside the bar?
local TEXT_SPOTS = {
    left = { "LEFT", "LEFT", 5, 0, "LEFT" },
    center = { "CENTER", "CENTER", 0, 0, "CENTER" },
    right = { "RIGHT", "RIGHT", -5, 0, "RIGHT" },
    topLeft = { "BOTTOMLEFT", "TOPLEFT", 2, 2, "LEFT", true },
    topCenter = { "BOTTOM", "TOP", 0, 2, "CENTER", true },
    topRight = { "BOTTOMRIGHT", "TOPRIGHT", -2, 2, "RIGHT", true },
    bottomLeft = { "TOPLEFT", "BOTTOMLEFT", 2, -2, "LEFT", true },
    bottomRight = { "TOPRIGHT", "BOTTOMRIGHT", -2, -2, "RIGHT", true },
}

local function CreateBar(segmentNames)
    local bar = CreateFrame("Frame", nil, root)
    bar:Hide() -- until Layout places it
    bar.width = 1
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()

    bar.segments = {}
    for i, name in ipairs(segmentNames) do
        bar.segments[name] = bar:CreateTexture(nil, "ARTWORK", nil, i)
    end

    bar.ticks = {}
    for i = 1, 9 do
        local tick = bar:CreateTexture(nil, "OVERLAY")
        tick:SetColorTexture(1, 1, 1, 0.5)
        tick:SetWidth(1)
        bar.ticks[i] = tick
    end

    local textLayer = CreateFrame("Frame", nil, bar)
    textLayer:SetAllPoints()
    textLayer:SetFrameLevel(bar:GetFrameLevel() + 2)
    bar.texts, bar.lines = {}, {}
    for name, spot in pairs(TEXT_SPOTS) do
        local text = textLayer:CreateFontString(nil, "OVERLAY")
        text:SetPoint(spot[1], bar, spot[2], spot[3], spot[4])
        text:SetJustifyH(spot[5])
        text:SetWordWrap(false)
        bar.texts[name] = text
        if spot[6] then table.insert(bar.lines, text) end
    end
    return bar
end

-- XP: fill, then quest XP and rested XP stacked after it.
local xpBar = CreateBar({ "rested", "incomplete", "completed", "fill" })
local repBar = CreateBar({ "fill" })

-- Shows a texture from one fraction of the bar to another.
local function PlaceSegment(bar, texture, from, to)
    from = min(max(from, 0), 1)
    to = min(max(to, 0), 1)
    local width = (to - from) * bar.width
    if width < 0.5 then
        texture:Hide()
        return
    end
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", bar, "TOPLEFT", from * bar.width, 0)
    texture:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", from * bar.width, 0)
    texture:SetWidth(width)
    texture:SetTexCoord(from, to, 0, 1)
    texture:Show()
end

local function SetFill(texture, startColor, endColor)
    texture:SetTexture(db.texture)
    endColor = endColor or startColor
    texture:SetGradient("HORIZONTAL", CreateColor(unpack(startColor)), CreateColor(unpack(endColor)))
end

local function XPColors()
    if db.classColor then
        local color = C_ClassColor.GetClassColor(select(2, UnitClass("player")))
        local rgb = { color.r, color.g, color.b, 1 }
        return rgb, rgb
    end
    return db.colors.xp, db.colors.xp2
end

---------------------------------------------------------------------------
-- What is shown where
---------------------------------------------------------------------------

local inCombat = false
local hovered = false

local function ShowXP()
    if db.xpMode == "never" then return false end
    return db.xpMode == "always" or not AtMaxLevel()
end

local function ShowRep()
    if db.repMode == "never" then return false end
    if db.repMode == "maxlevel" and not AtMaxLevel() then return false end
    return WatchedData() ~= nil
end

local function XPHasTopLine()
    local t = db.xpText
    return t.levelTime or t.played or t.sessionTime
end

local function XPHasBottomLine()
    local t = db.xpText
    return (t.levelUp or t.completedRested) and not AtMaxLevel()
end

local function RepHasBottomLine()
    return db.repText.session or db.repText.nextStanding
end

local function ApplyLook()
    local outline = db.outline ~= "NONE" and db.outline or ""
    for _, bar in ipairs({ xpBar, repBar }) do
        bar.bg:SetColorTexture(unpack(db.colors.background))
        for name, text in pairs(bar.texts) do
            local size = TEXT_SPOTS[name][6] and db.fontSize - 1 or db.fontSize
            text:SetFont(db.font, size, outline)
            if not text:GetFont() then -- font file missing
                text:SetFont(STANDARD_TEXT_FONT, size, outline)
            end
            text:SetTextColor(unpack(db.colors.text))
        end
    end

    local startColor, endColor = XPColors()
    SetFill(xpBar.segments.fill, startColor, endColor)
    SetFill(xpBar.segments.completed, db.colors.completed)
    SetFill(xpBar.segments.incomplete, db.colors.incomplete)
    xpBar.segments.rested:SetColorTexture(unpack(db.colors.rested))

    root:SetFrameStrata(db.strata)
    root:SetScale(db.scale)
end

local function PlaceRoot()
    root:ClearAllPoints()
    local pos = db.position
    if pos then
        root:SetPoint("TOP", UIParent, "BOTTOMLEFT", pos[1] / db.scale, pos[2] / db.scale)
    else
        root:SetPoint("TOP", UIParent, "TOP", 0, -30)
    end
end

local function SavePosition()
    local x, top = root:GetCenter(), root:GetTop()
    if x and top then
        db.position = { x * db.scale, top * db.scale }
    end
    PlaceRoot()
end

local function UpdateMouse()
    local hoverOnly = db.hoverLines
    if root.SetMouseClickEnabled then
        root:SetMouseClickEnabled(not db.locked)
        root:SetMouseMotionEnabled(not db.locked or hoverOnly)
    else
        root:EnableMouse(not db.locked or hoverOnly)
    end
    local alpha = (hoverOnly and not hovered) and 0 or 1
    for _, bar in ipairs({ xpBar, repBar }) do
        for _, line in ipairs(bar.lines) do line:SetAlpha(alpha) end
    end
end

local function PlaceTicks(bar)
    for i, tick in ipairs(bar.ticks) do
        tick:ClearAllPoints()
        tick:SetPoint("TOP", bar, "TOPLEFT", bar.width * i / 10, 0)
        tick:SetPoint("BOTTOM", bar, "BOTTOMLEFT", bar.width * i / 10, 0)
        tick:SetShown(db.ticks)
    end
end

-- Stacks the shown bars from the top, leaving room for their text lines.
local function Layout()
    local lineHeight = db.fontSize + 4
    local blocks = {
        { bar = xpBar, shown = ShowXP(), height = db.xpHeight,
          top = XPHasTopLine(), bottom = XPHasBottomLine() },
        { bar = repBar, shown = ShowRep(), height = db.repHeight,
          top = false, bottom = RepHasBottomLine() },
    }
    if db.repAbove then
        blocks[1], blocks[2] = blocks[2], blocks[1]
    end

    local y = 0
    for _, block in ipairs(blocks) do
        local bar = block.bar
        if block.shown then
            if y > 0 then y = y + db.gap end
            if block.top then y = y + lineHeight end
            bar.width = db.width
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -y)
            bar:SetSize(db.width, block.height)
            PlaceTicks(bar)
            bar:Show()
            y = y + block.height
            if block.bottom then y = y + lineHeight end
        else
            bar:Hide()
        end
    end

    root:SetSize(db.width, max(y, 1))
    root:SetShown(y > 0 and not (db.hideInCombat and inCombat))
    UpdateMouse()
end

---------------------------------------------------------------------------
-- Filling in the values
---------------------------------------------------------------------------

local function UpdateXP()
    if not xpBar:IsShown() then return end
    local t, show, s = xpBar.texts, db.xpText, xpBar.segments
    local level = UnitLevel("player")
    local current, total = UnitXP("player") or 0, UnitXPMax("player") or 0
    local maxed = AtMaxLevel() or total <= 0

    t.left:SetText(show.level and (LEVEL .. " " .. level) or "")

    if maxed then
        PlaceSegment(xpBar, s.fill, 0, 1)
        s.completed:Hide()
        s.incomplete:Hide()
        s.rested:Hide()
        t.center:SetText(show.xp and L.maxLevel or "")
        t.right:SetText("")
        t.bottomLeft:SetText("")
        t.bottomRight:SetText("")
    else
        local done = current / total
        local complete = db.showCompleted and questXP.complete / total or 0
        local incomplete = db.showIncomplete and questXP.incomplete / total or 0
        local restedXP = GetXPExhaustion() or 0
        local rested = db.showRested and restedXP / total or 0

        PlaceSegment(xpBar, s.fill, 0, done)
        PlaceSegment(xpBar, s.completed, done, done + complete)
        PlaceSegment(xpBar, s.incomplete, done + complete, done + complete + incomplete)
        PlaceSegment(xpBar, s.rested, done + complete + incomplete, done + complete + incomplete + rested)

        t.center:SetText(show.xp and format("%s / %s (%s)", Number(current), Number(total), Number(total - current)) or "")
        local percent = Percent(done)
        if questXP.complete > 0 then
            percent = percent .. " (" .. Percent((current + questXP.complete) / total) .. ")"
        end
        t.right:SetText(show.percent and percent or "")

        local seconds = SessionSeconds()
        local perHour = seconds > 0 and (session.gainedXP or 0) / seconds * 3600 or 0
        local eta = perHour > 0 and FormatTime((total - current) / perHour * 3600) or "--"
        t.bottomLeft:SetText(show.levelUp and L.levelUpIn:format(eta, Short(perHour)) or "")

        t.bottomRight:SetText(show.completedRested and (
            L.completed:format(ColorCode(db.colors.completed) .. Percent(questXP.complete / total) .. "|r")
            .. " - " .. L.rested:format(ColorCode(db.colors.rested) .. Percent(restedXP / total) .. "|r")) or "")
    end

    local levelTime, totalTime = PlayedThisLevel(), PlayedTotal()
    if show.levelTime then
        if maxed then
            t.topLeft:SetText(L.timePlayed:format(totalTime and FormatTime(totalTime) or "--"))
        else
            t.topLeft:SetText(L.timeThisLevel:format(levelTime and FormatTime(levelTime) or "--"))
        end
    else
        t.topLeft:SetText("")
    end
    t.topCenter:SetText(show.played and L.played:format(totalTime and FormatTime(totalTime) or "--") or "")
    t.topRight:SetText(show.sessionTime and L.session:format(FormatTime(SessionSeconds())) or "")
end

local function UpdateRep()
    if not repBar:IsShown() then return end
    local data = WatchedData()
    local p = data and Progress(data)
    if not p then return end -- values hidden right now, keep the last ones

    if session.rep[p.id] == nil then session.rep[p.id] = p.total end

    local color = db.repStandingColor and p.color or db.colors.rep
    SetFill(repBar.segments.fill, { color[1], color[2], color[3], color[4] or 1 })
    PlaceSegment(repBar, repBar.segments.fill, 0, p.value / p.max)

    local t, show = repBar.texts, db.repText
    t.left:SetText(show.name and p.name or "")
    t.center:SetText((show.value and not p.capped) and format("%s / %s", Number(p.value), Number(p.max)) or "")
    local standing = p.standing or ""
    if not p.capped then standing = standing .. " " .. Percent(p.value / p.max) end
    t.right:SetText(show.standing and standing or "")

    local gained = p.total - session.rep[p.id]
    local seconds = SessionSeconds()
    local perHour = seconds > 0 and gained / seconds * 3600 or 0
    local sign = gained > 0 and "+" or ""
    t.bottomLeft:SetText(show.session and L.repSession:format(sign .. Short(gained), Short(perHour)) or "")

    local eta = "--"
    if not p.capped and perHour > 0 then
        eta = FormatTime((p.max - p.value) / perHour * 3600)
    end
    t.bottomRight:SetText((show.nextStanding and not p.capped) and L.nextStanding:format(eta) or "")
end

local function Refresh()
    if not db then return end
    Layout()
    UpdateXP()
    UpdateRep()
end

---------------------------------------------------------------------------
-- Hiding Blizzard's XP and reputation bars while ours show them
--
-- Forever has two status bar containers, and which one holds XP or
-- reputation depends on what is shown. Hiding a container (instead of the
-- whole bar manager) keeps the other one working and never calls Blizzard's
-- status bar code, which also lays out the action bars and must not run from
-- an addon. Same approach as Bye Bye XPBar, so both can be installed.
-- Blizzard only calls SetShown when a container gets another bar, so a
-- changed setting shows after a /reload.
---------------------------------------------------------------------------

local blizzardHiddenAtLoad = {}

local function HideBlizzardBars()
    local manager = StatusTrackingBarManager
    if not (manager and manager.barContainers and StatusTrackingBarInfo) then return end
    local bars = StatusTrackingBarInfo.BarsEnum
    local NONE, EXPERIENCE, REPUTATION = bars.None, bars.Experience, bars.Reputation

    local function ShouldHide(barIndex)
        if barIndex == EXPERIENCE then return db.hideBlizzardXP and ShowXP() end
        if barIndex == REPUTATION then return db.hideBlizzardRep and ShowRep() end
        return false
    end

    -- the manager's alpha while a wake-up fade runs (see below)
    local savedAlpha
    local wakeUps = 0
    local function RestoreAlpha()
        if savedAlpha then
            manager:SetAlpha(savedAlpha)
            savedAlpha = nil
        end
    end

    for _, container in ipairs(manager.barContainers) do
        -- UpdateShownState calls SetShown right before Blizzard stacks the
        -- bars, so a container hidden here leaves no gap. Edit Mode keeps it.
        hooksecurefunc(container, "SetShown", function(self)
            if not self.isInEditMode and self:IsShown() and ShouldHide(self.shownBarIndex) then
                self:Hide()
            end
        end)
        -- a fade-in on a hidden container never ends and blocks the manager
        hooksecurefunc(container, "FadeIn", function(self)
            if not self:IsShown() and self.FadeInAnimation:IsPlaying() then
                self.FadeInAnimation:Stop()
            end
        end)
        container.FadeOutAnimation:HookScript("OnFinished", RestoreAlpha)
    end

    -- When a bar moves to the other container (e.g. you start watching a
    -- reputation), Blizzard waits until the old container has faded out. A
    -- hidden container can't fade, so nothing calls the manager again until
    -- its next event and Blizzard's bars stay stuck. Then a hidden container
    -- plays Blizzard's own fade-out while the manager is invisible; the fade's
    -- finish handler is Blizzard code and calls the manager again, untainted.
    hooksecurefunc(manager, "UpdateBarsShown", function(self)
        if savedAlpha or not self:IsVisible() then return end
        local stuck, sleeper = false, nil
        for i, container in ipairs(self.barContainers) do
            if container:IsShown() or container:IsAnimating() then return end
            if container.shownBarIndex ~= (self.shownBarIndices[i] or NONE) then
                stuck = true
            end
            local callbacks = container.animationFinishedCallbacks
            if not sleeper and callbacks and callbacks[self] then sleeper = container end
        end
        if not (stuck and sleeper) then return end

        savedAlpha = self:GetAlpha()
        self:SetAlpha(0)
        sleeper:Show()
        sleeper.FadeOutAnimation:Restart()
        -- in case the fade never finishes
        wakeUps = wakeUps + 1
        local wakeUp = wakeUps
        C_Timer.After(2, function()
            if wakeUp == wakeUps then RestoreAlpha() end
        end)
    end)
end

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------

local function Opt(key)
    return {
        get = function() return db[key] end,
        set = function(_, value) db[key] = value; ApplyLook(); PlaceRoot(); Refresh() end,
    }
end

local function Toggle(order, name, desc, key)
    local o = Opt(key)
    o.type, o.order, o.name, o.desc, o.width = "toggle", order, name, desc, "full"
    return o
end

local function TextToggle(order, name, tableKey, key)
    return {
        type = "toggle", order = order, name = name, width = "full",
        get = function() return db[tableKey][key] end,
        set = function(_, value) db[tableKey][key] = value; Refresh() end,
    }
end

local function Range(order, name, key, low, high, step)
    local o = Opt(key)
    o.type, o.order, o.name, o.min, o.max, o.step = "range", order, name, low, high, step
    o.width = "full"
    return o
end

local function Color(order, name, key)
    return {
        type = "color", order = order, name = name, hasAlpha = true,
        get = function() return unpack(db.colors[key]) end,
        set = function(_, r, g, b, a) db.colors[key] = { r, g, b, a }; ApplyLook(); Refresh() end,
    }
end

local options = {
    type = "group",
    name = "Nice XP & Rep Bar",
    childGroups = "tab",
    args = {
        general = {
            type = "group", order = 1, name = "General",
            args = {
                locked = Toggle(1, "Lock bars", "Stops the bars from being dragged.", "locked"),
                xpMode = {
                    type = "select", order = 2, name = "Experience bar",
                    values = { leveling = "While leveling", always = "Always", never = "Never" },
                    sorting = { "leveling", "always", "never" },
                    get = function() return db.xpMode end,
                    set = function(_, value) db.xpMode = value; Refresh() end,
                },
                repMode = {
                    type = "select", order = 3, name = "Reputation bar",
                    desc = "Shows the reputation you watch. Auto Rep Bar picks it for you.",
                    values = { always = "Always", maxlevel = "Only at max level", never = "Never" },
                    sorting = { "always", "maxlevel", "never" },
                    get = function() return db.repMode end,
                    set = function(_, value) db.repMode = value; Refresh() end,
                },
                repAbove = Toggle(4, "Reputation above experience", nil, "repAbove"),
                hideInCombat = Toggle(5, "Hide in combat", nil, "hideInCombat"),
                hoverLines = Toggle(6, "Texts above and below only on mouseover",
                    "The texts inside the bars always stay.", "hoverLines"),
                hideBlizzardXP = Toggle(6.8, "Hide Blizzard's XP bar",
                    "Only while this addon shows its XP bar. Takes a reload.", "hideBlizzardXP"),
                hideBlizzardRep = Toggle(7, "Hide Blizzard's reputation bar",
                    "Only while this addon shows its reputation bar. Takes a reload.", "hideBlizzardRep"),
                reload = {
                    type = "execute", order = 7.5, name = "Reload now",
                    desc = "Blizzard's bars change after a reload.",
                    hidden = function()
                        return db.hideBlizzardXP == blizzardHiddenAtLoad.xp
                            and db.hideBlizzardRep == blizzardHiddenAtLoad.rep
                    end,
                    func = function() ReloadUI() end,
                },
                resetOnReload = Toggle(8, "New session on /reload",
                    "Otherwise only logging in starts a new session.", "resetOnReload"),
                newSession = {
                    type = "execute", order = 9, name = "New session",
                    desc = "Starts session time, XP per hour and reputation per hour from zero.",
                    func = function() StartSession(); NoteRepStarts(); Refresh() end,
                },
                resetPosition = {
                    type = "execute", order = 10, name = "Reset position",
                    func = function() db.position = nil; PlaceRoot() end,
                },
            },
        },
        xp = {
            type = "group", order = 2, name = "Experience",
            args = {
                showRested = Toggle(1, "Rested XP", nil, "showRested"),
                showCompleted = Toggle(2, "XP from completed quests", nil, "showCompleted"),
                showIncomplete = Toggle(3, "XP from unfinished quests", nil, "showIncomplete"),
                textHeader = { type = "header", order = 10, name = "Texts" },
                level = TextToggle(11, "Level", "xpText", "level"),
                xpValue = TextToggle(12, "XP numbers", "xpText", "xp"),
                percent = TextToggle(13, "Percent", "xpText", "percent"),
                levelTime = TextToggle(14, "Time this level (total played time at max level)", "xpText", "levelTime"),
                played = TextToggle(15, "Total played time", "xpText", "played"),
                sessionTime = TextToggle(16, "Session time", "xpText", "sessionTime"),
                levelUp = TextToggle(17, "Time to level and XP per hour", "xpText", "levelUp"),
                completedRested = TextToggle(18, "Completed and rested XP in percent", "xpText", "completedRested"),
            },
        },
        rep = {
            type = "group", order = 3, name = "Reputation",
            args = {
                repStandingColor = Toggle(1, "Color by standing", "Off: uses the reputation color from the Look tab.", "repStandingColor"),
                textHeader = { type = "header", order = 10, name = "Texts" },
                name = TextToggle(11, "Faction name", "repText", "name"),
                value = TextToggle(12, "Numbers", "repText", "value"),
                standing = TextToggle(13, "Standing and percent", "repText", "standing"),
                session = TextToggle(14, "Gained this session and per hour", "repText", "session"),
                nextStanding = TextToggle(15, "Time to next standing", "repText", "nextStanding"),
            },
        },
        look = {
            type = "group", order = 4, name = "Look",
            args = {
                width = Range(1, "Width", "width", 100, 2000, 1),
                xpHeight = Range(2, "Experience bar height", "xpHeight", 2, 80, 1),
                repHeight = Range(3, "Reputation bar height", "repHeight", 2, 80, 1),
                gap = Range(4, "Space between the bars", "gap", 0, 40, 1),
                scale = Range(5, "Scale", "scale", 0.5, 2, 0.05),
                ticks = Toggle(6, "Marks every 10%", nil, "ticks"),
                texture = {
                    type = "select", order = 7, name = "Bar texture",
                    values = function() return MediaList(TEXTURES, "statusbar") end,
                    get = function() return db.texture end,
                    set = function(_, value) db.texture = value; ApplyLook(); Refresh() end,
                },
                font = {
                    type = "select", order = 8, name = "Font",
                    values = function() return MediaList(FONTS, "font") end,
                    get = function() return db.font end,
                    set = function(_, value) db.font = value; ApplyLook(); Refresh() end,
                },
                fontSize = Range(9, "Font size", "fontSize", 6, 30, 1),
                outline = {
                    type = "select", order = 10, name = "Text outline",
                    values = { NONE = "None", OUTLINE = "Thin", THICKOUTLINE = "Thick" },
                    sorting = { "NONE", "OUTLINE", "THICKOUTLINE" },
                    get = function() return db.outline end,
                    set = function(_, value) db.outline = value; ApplyLook(); Refresh() end,
                },
                strata = {
                    type = "select", order = 11, name = "Frame strata",
                    desc = "Raise it if other frames cover the bars.",
                    values = { BACKGROUND = "Background", LOW = "Low", MEDIUM = "Medium", HIGH = "High", DIALOG = "Dialog" },
                    sorting = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG" },
                    get = function() return db.strata end,
                    set = function(_, value) db.strata = value; ApplyLook() end,
                },
                colorHeader = { type = "header", order = 20, name = "Colors" },
                classColor = Toggle(21, "Class color for experience", nil, "classColor"),
                xpColor = Color(22, "Experience (left)", "xp"),
                xp2Color = Color(23, "Experience (right)", "xp2"),
                restedColor = Color(24, "Rested", "rested"),
                completedColor = Color(25, "Completed quests", "completed"),
                incompleteColor = Color(26, "Unfinished quests", "incomplete"),
                repColor = Color(27, "Reputation", "rep"),
                backgroundColor = Color(28, "Background", "background"),
                textColor = Color(29, "Text", "text"),
                resetColors = {
                    type = "execute", order = 30, name = "Reset colors",
                    func = function()
                        db.colors = CopyTable(defaults.profile.colors)
                        ApplyLook()
                        Refresh()
                    end,
                },
            },
        },
    },
}

local function OpenOptions()
    AceConfigDialog:Open("NiceXpRepBar")
end

SLASH_NICEXPREPBAR1 = "/nicexp"
SLASH_NICEXPREPBAR2 = "/nicebar"
SlashCmdList.NICEXPREPBAR = OpenOptions

---------------------------------------------------------------------------
-- Mouse
---------------------------------------------------------------------------

root:SetScript("OnDragStart", function(self)
    if not db.locked then self:StartMoving() end
end)
root:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
end)
root:SetScript("OnEnter", function() hovered = true; UpdateMouse() end)
root:SetScript("OnLeave", function() hovered = false; UpdateMouse() end)
root:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then OpenOptions() end
end)

---------------------------------------------------------------------------
-- Startup and events
---------------------------------------------------------------------------

function Addon:OnInitialize()
    self.db = LibStub("AceDB-3.0"):New("NiceXpRepBarDB", defaults, true)
    db = self.db.profile
    session = self.db.char.session
    if not session.start then StartSession() end -- set again at login
    session.rep = session.rep or {}
    local function Reload()
        db = self.db.profile
        ApplyLook()
        PlaceRoot()
        Refresh()
    end
    self.db.RegisterCallback(self, "OnProfileChanged", Reload)
    self.db.RegisterCallback(self, "OnProfileCopied", Reload)
    self.db.RegisterCallback(self, "OnProfileReset", Reload)

    AceConfig:RegisterOptionsTable("NiceXpRepBar", options)
    AceConfigDialog:AddToBlizOptions("NiceXpRepBar", "Nice XP & Rep Bar")
    AceConfigDialog:SetDefaultSize("NiceXpRepBar", 640, 600)

    blizzardHiddenAtLoad.xp, blizzardHiddenAtLoad.rep = db.hideBlizzardXP, db.hideBlizzardRep
    HideBlizzardBars()
    ApplyLook()
    PlaceRoot()
end

local questCountQueued = false
local function QueueQuestCount()
    if questCountQueued then return end
    questCountQueued = true
    C_Timer.After(0.2, function()
        questCountQueued = false
        CountQuestXP()
        UpdateXP()
    end)
end

function Addon:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_XP_UPDATE")
    self:RegisterEvent("PLAYER_LEVEL_UP")
    self:RegisterEvent("UPDATE_EXHAUSTION", UpdateXP)
    self:RegisterEvent("ENABLE_XP_GAIN", Refresh)
    self:RegisterEvent("DISABLE_XP_GAIN", Refresh)
    self:RegisterEvent("QUEST_LOG_UPDATE", QueueQuestCount)
    self:RegisterEvent("UNIT_QUEST_LOG_CHANGED", QueueQuestCount)
    self:RegisterEvent("TIME_PLAYED_MSG")
    self:RegisterEvent("UPDATE_FACTION")
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")

    C_Timer.NewTicker(1, function()
        if root:IsShown() then
            UpdateXP()
            UpdateRep()
        end
    end)
end

function Addon:PLAYER_ENTERING_WORLD(_, isLogin, isReload)
    if isLogin or (isReload and db.resetOnReload) or not session.start then
        StartSession()
    end
    if isLogin or isReload then
        RequestPlayedQuietly()
    end
    NoteRepStarts()
    CountQuestXP()
    Refresh()
end

function Addon:PLAYER_XP_UPDATE()
    NoteXPGain()
    UpdateXP()
end

function Addon:PLAYER_LEVEL_UP()
    if played then
        played.total = PlayedTotal()
        played.level = 0
        played.at = GetTime()
    end
    -- the new level shows up in the API a moment later
    C_Timer.After(0.5, Refresh)
end

function Addon:TIME_PLAYED_MSG(_, total, thisLevel)
    played = { total = total or 0, level = thisLevel or 0, at = GetTime() }
    C_Timer.After(0, Unmute)
    UpdateXP()
end

function Addon:UPDATE_FACTION()
    NoteRepStarts()
    Refresh()
end

function Addon:PLAYER_REGEN_DISABLED()
    inCombat = true
    if db.hideInCombat then root:Hide() end
end

function Addon:PLAYER_REGEN_ENABLED()
    inCombat = false
    Layout()
end
