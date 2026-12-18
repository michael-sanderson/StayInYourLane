local addonName, ns = ...
local Watch = ns.Watch
local UI = {}
ns.UI = UI

local COLUMN_WIDTH = 256
local COLUMN_GAP = 16
local HEADER_HEIGHT = 42
local VIEWPORT_HEIGHT = 412
local CUE_HEIGHT = 18
local SCROLL_STEP = 40
local ROW_SPACING = 9
local FOCUS_BTN_SIZE = 18

local CHECK_ICON = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14:0:0|t"

local trackerFrame
local ghostFrame
local mainColumn
local dungeonColumn
local collapsed = false
local blizzSuppressionHooked = false
local pendingQuestLogSelection = nil
local combatOpenFrame = nil
local pendingRender, pendingVisibility, pendingReset
local function LockedDown() return InCombatLockdown and InCombatLockdown() end

local COLUMN_HEIGHT = HEADER_HEIGHT + CUE_HEIGHT + 6 + VIEWPORT_HEIGHT + CUE_HEIGHT

local function HideTooltip()
    GameTooltip:Hide()
end

local function GetMaxScroll(col)
    return math.max(0, (col.contentHeight or 0) - col.scrollFrame:GetHeight())
end

local function ApplyClassicShadow(fontString)
    fontString:SetShadowColor(0, 0, 0, 0.98)
    fontString:SetShadowOffset(1.2, -1.2)
end

local function NormalizeDifficultyColor(level)
    local r, g, b = Watch.GetDifficultyColor(level)
    r = math.min(1.0, math.max(0.2, r or 1.0))
    g = math.min(1.0, math.max(0.2, g or 0.82))
    b = math.min(1.0, math.max(0.1, b or 0.0))
    return r, g, b
end

local function IsInCombat()
    if InCombatLockdown and InCombatLockdown() then
        return true
    end
    if UnitAffectingCombat and UnitAffectingCombat("player") then
        return true
    end
    return false
end

local function ResolveCurrentQuestLogIndex(questLogIndex, questID)
    if questID and C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, idx = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        if ok and type(idx) == "number" and idx > 0 then
            return idx
        end
    end
    if questID and C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local num = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, num do
            local info = C_QuestLog.GetInfo(i)
            if info and info.questID == questID then
                return i
            end
        end
    end
    if questID and GetQuestLogIndexByID then
        local ok, idx = pcall(GetQuestLogIndexByID, questID)
        if ok and type(idx) == "number" and idx > 0 then
            return idx
        end
    end
    return questLogIndex
end

local function ExpandParentHeaderIfCollapsed(targetIndex)
    if not targetIndex or not ExpandQuestHeader then return end
    if C_QuestLog and C_QuestLog.GetInfo then
        for i = targetIndex - 1, 1, -1 do
            local info = C_QuestLog.GetInfo(i)
            if info and info.isHeader then
                if info.isCollapsed then
                    pcall(ExpandQuestHeader, i)
                end
                break
            end
        end
    elseif GetQuestLogTitle then
        for i = targetIndex - 1, 1, -1 do
            local _, _, _, isHeader, isCollapsed = GetQuestLogTitle(i)
            if isHeader then
                if isCollapsed then
                    pcall(ExpandQuestHeader, i)
                end
                break
            end
        end
    end
end

local function SelectQuestInLog(entry)
    if not entry or entry.isDummy then return end

    if IsInCombat() then
        pendingQuestLogSelection = {
            index = entry.index,
            questID = entry.questID
        }
        return
    end

    pendingQuestLogSelection = nil

    if entry.questID and QuestMapFrame_OpenToQuestDetails then
        local success = pcall(
            QuestMapFrame_OpenToQuestDetails,
            entry.questID
        )

        if success then
            return
        end
    end

    local resolvedIndex = ResolveCurrentQuestLogIndex(
        entry.index,
        entry.questID
    )

    if resolvedIndex and resolvedIndex > 0 then
        ExpandParentHeaderIfCollapsed(resolvedIndex)
        resolvedIndex = ResolveCurrentQuestLogIndex(
            resolvedIndex,
            entry.questID
        )
    end

    if QuestLogFrame and not QuestLogFrame:IsShown() then
        if ToggleQuestLog then
            pcall(ToggleQuestLog)
        elseif ShowUIPanel then
            pcall(ShowUIPanel, QuestLogFrame)
        end
    end

    if resolvedIndex and resolvedIndex > 0 then
        if SelectQuestLogEntry then
            pcall(SelectQuestLogEntry, resolvedIndex)
        end

        if QuestLog_SetSelection then
            pcall(QuestLog_SetSelection, resolvedIndex)
        end
    end

    if C_QuestLog and C_QuestLog.SetSelectedQuest and entry.questID then
        pcall(C_QuestLog.SetSelectedQuest, entry.questID)
    end

    if QuestLog_Update then
        pcall(QuestLog_Update)
    end
end

local function EnsureCombatOpenWatcher()
    if combatOpenFrame then return end
    combatOpenFrame = CreateFrame("Frame")
    combatOpenFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    combatOpenFrame:SetScript("OnEvent", function()
        if pendingReset then pendingReset = nil; UI.ResetLayout() end
        if pendingRender then
            local render = pendingRender
            pendingRender = nil
            render()
        end
        if pendingVisibility ~= nil then
            local visible = pendingVisibility
            pendingVisibility = nil
            UI.SetVisible(visible)
        end
        if pendingQuestLogSelection then
            local target = pendingQuestLogSelection
            pendingQuestLogSelection = nil
            SelectQuestInLog(target)
        end
    end)
end

local function GetObjectiveLines(entry)
    if entry and type(entry.dummyObjectives) == "table" then
        return entry.dummyObjectives
    end

    local questLogIndex = entry and entry.index
    local questID = entry and entry.questID
    local lines = {}

    if C_QuestLog and C_QuestLog.GetQuestObjectives and questID then
        local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, questID)
        if ok and type(objectives) == "table" then
            for _, obj in ipairs(objectives) do
                if obj and obj.text and obj.text ~= "" then
                    lines[#lines + 1] = {
                        text = obj.text,
                        finished = obj.finished and true or false,
                    }
                end
            end
        end
    end
    if #lines == 0 and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard and questLogIndex then
        local count = GetNumQuestLeaderBoards(questLogIndex) or 0
        for i = 1, count do
            local text, _, finished = GetQuestLogLeaderBoard(i, questLogIndex)
            if text and text ~= "" then
                lines[#lines + 1] = {
                    text = text,
                    finished = finished and true or false,
                }
            end
        end
    end
    return lines
end

local function SaveFramePosition()
    if not trackerFrame or not StayInYourLaneDB then return end
    local point, _, relativePoint, xOfs, yOfs = trackerFrame:GetPoint(1)
    if point then
        StayInYourLaneDB.point = { point, relativePoint, xOfs, yOfs }
    end
end

function UI.ApplySavedPosition()
    if not trackerFrame then return end
    trackerFrame:ClearAllPoints()
    if StayInYourLaneDB and type(StayInYourLaneDB.point) == "table" then
        local p, rp, x, y = unpack(StayInYourLaneDB.point)
        trackerFrame:SetPoint(p or "TOPRIGHT", UIParent, rp or "TOPRIGHT", x or -70, y or -220)
    else
        trackerFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -70, -220)
    end
end

function UI.ResetLayout()
    if LockedDown() then pendingReset = true; return end
    collapsed = false
    if StayInYourLaneDB then
        StayInYourLaneDB.point = nil
        StayInYourLaneDB.collapsed = false
        StayInYourLaneDB.locked = false
    end
    UI.ApplySavedPosition()
    UI.UpdateLockVisuals()
end

function UI.UpdateLockVisuals()
    if not mainColumn or not mainColumn.lockTag then return end
    local isLocked = (StayInYourLaneDB and StayInYourLaneDB.locked) and true or false
    if isLocked then
        mainColumn.lockTag:SetText("|cff888888[Locked]|r")
        if ghostFrame then
            ghostFrame:Hide()
        end
    else
        mainColumn.lockTag:SetText("|cff66ff99[Drag]|r")
    end
end

function UI.SetBlizzardTrackerSuppressed(suppress)
    local blizz = ObjectiveTrackerFrame or WatchFrame
    if not blizz then return end

    if not blizzSuppressionHooked then
        blizzSuppressionHooked = true
        blizz:HookScript("OnShow", function(self)
            if StayInYourLaneDB and StayInYourLaneDB.enabled then
                self:Hide()
            end
        end)
    end

    if suppress then
        blizz:Hide()
    else
        blizz:Show()
    end
end

local function UpdateScrollIndicators(col)
    if not col or not col.scrollFrame then return end

    if collapsed or not col.scrollFrame:IsShown() then
        col.topCue:Hide()
        col.bottomCue:Hide()
        return
    end

    local current = col.scrollFrame:GetVerticalScroll() or 0
    local maxScroll = GetMaxScroll(col)

    if maxScroll <= 1 then
        col.topCue:Hide()
        col.bottomCue:Hide()
        return
    end

    col.topCue:SetShown(current > 2)
    col.bottomCue:SetShown(current < (maxScroll - 2))
end

local function ApplyCollapseState()
    if LockedDown() then return end
    if not mainColumn then return end

    if mainColumn.collapseBtn then
        mainColumn.collapseBtn:SetText(collapsed and "+" or "–")
    end

    if mainColumn.scrollFrame then
        mainColumn.scrollFrame:SetShown(not collapsed)
    end

    if collapsed then
        UpdateScrollIndicators(mainColumn)
        if dungeonColumn then
            dungeonColumn:Hide()
            UpdateScrollIndicators(dungeonColumn)
        end
        return
    end

    UpdateScrollIndicators(mainColumn)

    if dungeonColumn then
        local showDungeons = not (StayInYourLaneDB and StayInYourLaneDB.showDungeons == false)
        local shouldShowDungeonCol = dungeonColumn.hasItems and showDungeons
        dungeonColumn:SetShown(shouldShowDungeonCol)
        if dungeonColumn.scrollFrame then
            dungeonColumn.scrollFrame:SetShown(shouldShowDungeonCol)
        end
        UpdateScrollIndicators(dungeonColumn)
    end
end

local function CreateDragGhost(parent)
    local fullWidth = (COLUMN_WIDTH * 2) + COLUMN_GAP
    local fullHeight = COLUMN_HEIGHT

    local g = CreateFrame("Frame", nil, parent)
    g:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    g:SetSize(fullWidth, fullHeight)
    g:SetFrameStrata("MEDIUM")
    g:SetFrameLevel(1)
    g:Hide()

    local fill = g:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(1.0, 0.82, 0.0, 0.07)

    local function CreateBorder(dimension, firstPoint, secondPoint)
        local border = g:CreateTexture(nil, "BORDER")
        if dimension == "height" then
            border:SetHeight(1)
        else
            border:SetWidth(1)
        end
        border:SetPoint(firstPoint, g, firstPoint, 0, 0)
        border:SetPoint(secondPoint, g, secondPoint, 0, 0)
        border:SetColorTexture(1.0, 0.82, 0.0, 0.55)
    end
    CreateBorder("height", "TOPLEFT", "TOPRIGHT")
    CreateBorder("height", "BOTTOMLEFT", "BOTTOMRIGHT")
    CreateBorder("width", "TOPLEFT", "BOTTOMLEFT")
    CreateBorder("width", "TOPRIGHT", "BOTTOMRIGHT")

    local dungeonZoneLabel = g:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dungeonZoneLabel:SetPoint("TOPLEFT", g, "TOPLEFT", 6, -6)
    dungeonZoneLabel:SetText("|cffffd24dMax Footprint: Dungeon Column + Zone Column|r")
    ApplyClassicShadow(dungeonZoneLabel)

    return g
end

local function CreateRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetWidth(COLUMN_WIDTH)

    local clickBtn = CreateFrame("Button", nil, row)
    clickBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    clickBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
    clickBtn:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    clickBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    clickBtn:RegisterForClicks("LeftButtonUp")
    row.clickBtn = clickBtn

    row.highlight = clickBtn:CreateTexture(nil, "BACKGROUND")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 0.82, 0, 0.10)
    row.highlight:Hide()

    row.title = clickBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", clickBtn, "TOPLEFT", 0, 0)
    row.title:SetPoint("TOPRIGHT", clickBtn, "TOPRIGHT", 0, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(true)
    ApplyClassicShadow(row.title)

    row.objectives = clickBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.objectives:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 12, -3)
    row.objectives:SetPoint("TOPRIGHT", clickBtn, "TOPRIGHT", 0, 0)
    row.objectives:SetJustifyH("LEFT")
    row.objectives:SetWordWrap(true)
    row.objectives:SetSpacing(2)
    ApplyClassicShadow(row.objectives)

    row.timer = clickBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.timer:SetPoint("TOPLEFT", row.objectives, "BOTTOMLEFT", 0, -3)
    row.timer:SetTextColor(1, 0.75, 0.3)
    row.timer:Hide()
    local focusBtn = CreateFrame("Button", nil, row)
    focusBtn:SetSize(FOCUS_BTN_SIZE, FOCUS_BTN_SIZE)
    focusBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    focusBtn:SetFrameLevel(clickBtn:GetFrameLevel() + 3)
    focusBtn:RegisterForClicks("LeftButtonUp")
    -- Native radio-button atlas: unchecked ring and checked centre.
    local radio = focusBtn:CreateTexture(nil, "OVERLAY")
    radio:SetAllPoints(focusBtn)
    radio:SetTexture("Interface\\Buttons\\UI-RadioButton")
    radio:SetTexCoord(0, 0.25, 0, 1)
    local checked = focusBtn:CreateTexture(nil, "OVERLAY", nil, 1)
    checked:SetAllPoints(focusBtn)
    checked:SetTexture("Interface\\Buttons\\UI-RadioButton")
    checked:SetTexCoord(0.25, 0.5, 0, 1)
    local elite = focusBtn:CreateTexture(nil, "OVERLAY", nil, 2)
    elite:SetAllPoints(focusBtn)
    elite:SetTexture("Interface\\AddOns\\StayInYourLane\\Media\\EliteFocus.tga")
    elite:Hide()
    function focusBtn:SetEliteVisual(isElite)
        elite:SetShown(isElite and true or false)
    end
    function focusBtn:SetTargetVisual(focused)
        if focused then
            radio:SetVertexColor(1, 0.82, 0.3)
        else
            radio:SetVertexColor(0.75, 0.75, 0.75)
        end
        checked:SetShown(focused)
    end
    focusBtn:SetTargetVisual(false)
    focusBtn:SetScript("OnClick", function(self)
        if self.entry and ns.FocusQuestEntry then
            ns.FocusQuestEntry(self.entry)
        elseif self.questID and ns.ToggleFocusedQuest then
            ns.ToggleFocusedQuest(self.questID)
        end
    end)
    focusBtn:SetScript("OnEnter", function(self)
        if not self.questID then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("TomTom Focus", 1.0, 0.82, 0.0)
        if self.entry and self.entry.isElite then
            GameTooltip:AddLine("Elite Quest", 1, 0.82, 0.3)
        end
        GameTooltip:AddLine(
            self.isFocused and "Click: Unfocus quest (remove waypoint)" or "Click: Focus this quest for TomTom",
            0.85, 0.85, 0.85
        )
        GameTooltip:Show()
    end)
    focusBtn:SetScript("OnLeave", HideTooltip)
    focusBtn:Hide()
    row.focusBtn = focusBtn

    local item = CreateFrame("Button", nil, row, "SecureActionButtonTemplate")
    item:SetSize(FOCUS_BTN_SIZE, FOCUS_BTN_SIZE)
    item:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    item:SetFrameLevel(clickBtn:GetFrameLevel() + 4)
    item:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    item:SetAttribute("type1", "item")
    item.icon = item:CreateTexture(nil, "ARTWORK")
    item.icon:SetAllPoints()
    item.cooldown = CreateFrame("Cooldown", nil, item, "CooldownFrameTemplate")
    item.cooldown:SetAllPoints(item)
    item.cooldown:EnableMouse(false)
    item:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    item:SetScript("OnEnter", function(self)
        if not self.itemLink then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(self.itemLink)
        GameTooltip:Show()
    end)
    item:SetScript("OnLeave", HideTooltip)
    item:Hide()
    row.itemBtn = item

    clickBtn:SetScript("OnEnter", function(self)
        row.highlight:Show()
        if row.questID then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(row.questTitle or "Quest", 1, 0.82, 0)
            GameTooltip:AddLine("Click: Open in Quest Log", 0.85, 0.85, 0.85)
            GameTooltip:AddLine("Scroll Wheel: Scroll quest list", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end
    end)

    clickBtn:SetScript("OnLeave", function()
        row.highlight:Hide()
        GameTooltip:Hide()
    end)

    clickBtn:SetScript("OnClick", function(_, mouseButton)
        if mouseButton ~= "LeftButton" then return end
        SelectQuestInLog(row.entry)
    end)

    return row
end

local function CreateScrollCue(col, scrollFrame, isTop)
    local cue = CreateFrame("Frame", nil, col)
    cue:SetHeight(CUE_HEIGHT)
    cue:SetFrameLevel(scrollFrame:GetFrameLevel() + 2)
    if isTop then
        cue:SetPoint("BOTTOMLEFT", scrollFrame, "TOPLEFT", 0, 2)
        cue:SetPoint("BOTTOMRIGHT", scrollFrame, "TOPRIGHT", 0, 2)
    else
        cue:SetPoint("TOPLEFT", scrollFrame, "BOTTOMLEFT", 0, -2)
        cue:SetPoint("TOPRIGHT", scrollFrame, "BOTTOMRIGHT", 0, -2)
    end
    cue:Hide()

    local rule = cue:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    if isTop then
        rule:SetPoint("BOTTOMLEFT", cue, "BOTTOMLEFT", 0, 0)
        rule:SetPoint("BOTTOMRIGHT", cue, "BOTTOMRIGHT", 0, 0)
    else
        rule:SetPoint("TOPLEFT", cue, "TOPLEFT", 0, 0)
        rule:SetPoint("TOPRIGHT", cue, "TOPRIGHT", 0, 0)
    end
    rule:SetColorTexture(1.0, 0.82, 0.0, 0.25)

    local label = cue:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER", cue, "CENTER", 0, 0)
    label:SetText(isTop and "|cffffd24d▲ Scroll up ▲|r" or "|cffffd24d▼ Scroll for more ▼|r")
    ApplyClassicShadow(label)

    return cue
end

local function ToggleDungeonColumn()
    if LockedDown() then return end
    if ns.ToggleDungeonColumn then
        ns.ToggleDungeonColumn()
    end
end

local function CreateTrackerColumn(parent, isPrimary)
    local col = CreateFrame("Frame", nil, parent)
    col:SetSize(COLUMN_WIDTH, COLUMN_HEIGHT)

    local header = CreateFrame("Button", nil, col)
    header:SetPoint("TOPLEFT", col, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, 0)
    header:SetHeight(HEADER_HEIGHT)
    header:RegisterForDrag("LeftButton")
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    col.header = header

    header.hoverBg = header:CreateTexture(nil, "BACKGROUND")
    header.hoverBg:SetAllPoints()
    header.hoverBg:SetColorTexture(1.0, 0.82, 0.0, 0.08)
    header.hoverBg:Hide()

    local line = header:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    line:SetColorTexture(1.0, 0.82, 0.0, 0.45)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", header, "LEFT", 2, 1)
    title:SetJustifyH("LEFT")
    title:SetTextColor(1.0, 0.82, 0.0, 1)
    ApplyClassicShadow(title)
    col.title = title
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", header, "TOPLEFT", 2, -2)
    title:SetPoint("TOPRIGHT", header, "TOPRIGHT", -48, -2)
    title:SetWordWrap(false)
    local summary = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summary:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 2, 5)
    summary:SetJustifyH("LEFT")
    col.summary = summary

    if isPrimary then
        local lockTag = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        lockTag:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -3, 5)
        ApplyClassicShadow(lockTag)
        col.lockTag = lockTag

        local dungeonBtn = CreateFrame("Button", nil, header)
        dungeonBtn:SetSize(22, 22)
        dungeonBtn:SetPoint("TOPRIGHT", header, "TOPRIGHT", -24, 0)
        dungeonBtn:RegisterForClicks("LeftButtonUp")
        dungeonBtn.label = dungeonBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        dungeonBtn.label:SetPoint("CENTER", dungeonBtn, "CENTER", 0, 1)
        dungeonBtn.label:SetTextColor(0.65, 0.85, 1.0, 0.95)
        ApplyClassicShadow(dungeonBtn.label)
        dungeonBtn:SetScript("OnClick", ToggleDungeonColumn)
        dungeonBtn:SetScript("OnEnter", function(self)
            local shown = not (StayInYourLaneDB and StayInYourLaneDB.showDungeons == false)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Dungeon Column", 0.65, 0.85, 1.0)
            GameTooltip:AddLine("Click: " .. (shown and "Collapse / hide dungeon column" or "Expand / show dungeon column"), 0.85, 0.85, 0.85)
            GameTooltip:AddLine("Command: /siyl dungeons", 0.65, 0.65, 0.65)
            GameTooltip:Show()
        end)
        dungeonBtn:SetScript("OnLeave", HideTooltip)
        dungeonBtn:Hide()
        col.dungeonBtn = dungeonBtn

        local collapseBtn = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        collapseBtn:SetPoint("TOPRIGHT", header, "TOPRIGHT", -2, -2)
        collapseBtn:SetTextColor(1.0, 0.82, 0.0, 0.95)
        ApplyClassicShadow(collapseBtn)
        col.collapseBtn = collapseBtn

        header:SetScript("OnDragStart", function()
            if LockedDown() then return end
            if StayInYourLaneDB and StayInYourLaneDB.locked then
                return
            end
            if ghostFrame then
                ghostFrame:Show()
            end
            trackerFrame:StartMoving()
        end)

        header:SetScript("OnDragStop", function()
            if LockedDown() then return end
            trackerFrame:StopMovingOrSizing()
            if ghostFrame then
                ghostFrame:Hide()
            end
            SaveFramePosition()
        end)

        header:SetScript("OnClick", function(_, mouseButton)
            if LockedDown() then return end
            if mouseButton == "RightButton" then
                if StayInYourLaneDB then
                    StayInYourLaneDB.locked = not (StayInYourLaneDB.locked and true or false)
                    UI.UpdateLockVisuals()
                    Watch.Log(StayInYourLaneDB.locked and "Tracker locked." or "Tracker unlocked.")
                end
                return
            end
            collapsed = not collapsed
            if StayInYourLaneDB then
                StayInYourLaneDB.collapsed = collapsed
            end
            ApplyCollapseState()
            Watch.Log(collapsed and "Tracker collapsed." or "Tracker expanded.")
        end)

        header:SetScript("OnEnter", function(self)
            local isLocked = (StayInYourLaneDB and StayInYourLaneDB.locked) and true or false
            if not isLocked then
                self.hoverBg:Show()
            end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("StayInYourLane", 1.0, 0.82, 0.0)
            if not isLocked then
                GameTooltip:AddLine("Click and Drag: Move tracker (shows full footprint)", 0.4, 1.0, 0.6)
            else
                GameTooltip:AddLine("Position is locked", 0.8, 0.8, 0.8)
            end
            GameTooltip:AddLine("Left-Click: Collapse / Expand entire tracker", 0.85, 0.85, 0.85)
            GameTooltip:AddLine("Right-Click: " .. (isLocked and "Unlock position" or "Lock position"), 0.85, 0.85, 0.85)
            GameTooltip:Show()
        end)

        header:SetScript("OnLeave", function(self)
            self.hoverBg:Hide()
            GameTooltip:Hide()
        end)
    else
        local foldBtn = CreateFrame("Button", nil, header)
        foldBtn:SetSize(22, HEADER_HEIGHT)
        foldBtn:SetPoint("RIGHT", header, "RIGHT", -2, 0)
        foldBtn:RegisterForClicks("LeftButtonUp")
        foldBtn.label = foldBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        foldBtn.label:SetPoint("CENTER", foldBtn, "CENTER", 0, 1)
        foldBtn.label:SetTextColor(1.0, 0.82, 0.0, 0.95)
        foldBtn.label:SetText("»")
        ApplyClassicShadow(foldBtn.label)

        foldBtn:SetScript("OnClick", ToggleDungeonColumn)

        foldBtn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Collapse Dungeon Column", 1.0, 0.82, 0.0)
            GameTooltip:AddLine("Click: Hide dungeon quests for this zone (/siyl dungeons)", 0.85, 0.85, 0.85)
            GameTooltip:Show()
        end)

        foldBtn:SetScript("OnLeave", HideTooltip)
        col.foldBtn = foldBtn
    end

    local scrollFrame = CreateFrame("ScrollFrame", nil, col)
    scrollFrame:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(CUE_HEIGHT + 4))
    scrollFrame:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -(CUE_HEIGHT + 4))
    scrollFrame:SetHeight(VIEWPORT_HEIGHT)
    scrollFrame:EnableMouseWheel(true)
    col.scrollFrame = scrollFrame

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetWidth(COLUMN_WIDTH)
    scrollChild:SetHeight(1)
    scrollFrame:SetScrollChild(scrollChild)
    col.scrollChild = scrollChild
    col.rows = {}
    col.contentHeight = 0

    local emptyHint = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyHint:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, -4)
    emptyHint:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, -4)
    emptyHint:SetJustifyH("LEFT")
    emptyHint:SetText("|cff999999No quests tracked in this zone.|r")
    emptyHint:Hide()
    col.emptyHint = emptyHint

    col.topCue = CreateScrollCue(col, scrollFrame, true)
    col.bottomCue = CreateScrollCue(col, scrollFrame, false)

    scrollFrame:SetScript("OnMouseWheel", function(self, delta)
        if LockedDown() then return end
        local maxScroll = GetMaxScroll(col)
        if maxScroll <= 0 then
            self:SetVerticalScroll(0)
            UpdateScrollIndicators(col)
            return
        end
        local current = self:GetVerticalScroll() or 0
        local nextScroll = current - (delta * SCROLL_STEP)
        if nextScroll < 0 then
            nextScroll = 0
        elseif nextScroll > maxScroll then
            nextScroll = maxScroll
        end
        self:SetVerticalScroll(nextScroll)
        UpdateScrollIndicators(col)
    end)

    return col
end

-- Only use the special item explicitly associated with this quest by the client.
local function UpdateQuestItem(row, entry)
    local item = row.itemBtn
    local link, texture
    if not entry.isDummy and GetQuestLogSpecialItemInfo then
        local index = ResolveCurrentQuestLogIndex(entry.index, entry.questID)
        if index and index > 0 then
            link, texture = GetQuestLogSpecialItemInfo(index)
        end
    end
    local itemID = type(link) == "string" and link:match("item:(%d+)")
    item.cooldown:SetCooldown(0, 0)
    item.icon:SetDesaturated(false)
    item.itemLink = itemID and link or nil
    item:SetAttribute("item1", itemID and ("item:" .. itemID) or nil)
    item.icon:SetTexture(itemID and texture or nil)
    item:SetShown(itemID ~= nil and itemID ~= false)
end

local function QuestTimeLeft(entry)
    if not entry or entry.isDummy then return nil end
    if C_QuestLog and C_QuestLog.GetQuestTimeLeftSeconds then
        local ok, seconds = pcall(C_QuestLog.GetQuestTimeLeftSeconds, entry.questID)
        if ok and type(seconds) == "number" and seconds > 0 then return seconds end
    end
    if GetQuestLogTimeLeft then
        local index = ResolveCurrentQuestLogIndex(entry.index, entry.questID)
        local ok, seconds = pcall(GetQuestLogTimeLeft, index)
        if ok and type(seconds) == "number" and seconds > 0 then return seconds end
    end
end

local function RefreshRowStatus(row)
    if row.timer:IsShown() then
        local seconds = QuestTimeLeft(row.entry)
        if seconds then
            seconds = math.ceil(seconds)
            row.timer:SetText(string.format("Time left: %d:%02d", math.floor(seconds / 60), seconds % 60))
            row.timer:SetTextColor(1, seconds <= 60 and 0.3 or 0.75, 0.3)
        else
            row.timer:SetText("Time left: --")
        end
    end
    local item = row.itemBtn
    if item:IsShown() and item.itemLink and GetQuestLogSpecialItemCooldown then
        local index = ResolveCurrentQuestLogIndex(row.entry.index, row.entry.questID)
        local link = index and GetQuestLogSpecialItemInfo and GetQuestLogSpecialItemInfo(index)
        if link == item.itemLink then
            local start, duration, enabled = GetQuestLogSpecialItemCooldown(index)
            item.cooldown:SetCooldown(start or 0, duration or 0)
            item.icon:SetDesaturated(enabled == 0 or enabled == false)
        else
            item.cooldown:SetCooldown(0, 0)
            item.icon:SetDesaturated(true)
        end
    end
end

local function PopulateColumn(col, headerLabel, entries, resetScroll, emptyText)
    col.title:SetText(headerLabel)
    local ready = 0
    for _, entry in ipairs(entries) do
        if entry.forceComplete or Watch.IsQuestComplete(entry.index, entry.questID) then ready = ready + 1 end
    end
    col.summary:SetText(string.format("|cffbbbbbb%d active|r  |cff66dd99%d ready|r", #entries - ready, ready))
    local yOffset = 0
    local tomtomAvailable = ns.IsTomTomAvailable and ns.IsTomTomAvailable()
        and not (StayInYourLaneDB and StayInYourLaneDB.tomtomEnabled == false)
    local manualFocusID = tomtomAvailable and ns.GetFocusedQuestID and ns.GetFocusedQuestID() or nil

    for idx, entry in ipairs(entries) do
        local row = col.rows[idx]
        if not row then
            row = CreateRow(col.scrollChild)
            col.rows[idx] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", col.scrollChild, "TOPLEFT", 0, -yOffset)

        row.entry = entry
        row.questID = entry.questID
        row.questLogIndex = entry.index
        row.questTitle = entry.title
        row.isDummy = entry.isDummy and true or false

        UpdateQuestItem(row, entry)
        local slotWidth = FOCUS_BTN_SIZE + 4
        row.focusBtn:ClearAllPoints()
        row.focusBtn:SetPoint("TOPLEFT", row, "TOPLEFT", slotWidth, 0)
        local isManualFocused = tomtomAvailable and (manualFocusID == entry.questID)
        row.focusBtn.entry = entry
        row.focusBtn.questID = entry.questID
        row.focusBtn.isFocused = isManualFocused
        row.focusBtn:SetTargetVisual(isManualFocused)
        row.focusBtn:SetEliteVisual(entry.isElite and not entry.isDummy)
        row.focusBtn:SetShown(not entry.isDummy)
        row.title:SetPoint("TOPLEFT", row.clickBtn, "TOPLEFT", slotWidth * 2, 0)

        local isComplete = entry.forceComplete or Watch.IsQuestComplete(entry.index, entry.questID)
        local r, g, b = NormalizeDifficultyColor(entry.level)
        local lvlPrefix = (entry.level and entry.level > 0 and entry.level < 9999)
            and string.format("[%d%s] ", entry.level, entry.isElite and "+" or "")
            or (entry.isElite and "[Elite] " or "")

        if isComplete then
            row.title:SetTextColor(1.0, 0.84, 0.1, 1)
            row.title:SetText(lvlPrefix .. entry.title .. " " .. CHECK_ICON)
        else
            row.title:SetTextColor(r, g, b, 1)
            row.title:SetText(lvlPrefix .. entry.title)
        end

        local objLines = GetObjectiveLines(entry)
        local formattedLines = {}
        if isComplete then
            formattedLines[1] = CHECK_ICON .. " |cff33ff99Ready for turn-in|r"
        else
            for _, line in ipairs(objLines) do
                if line.finished then
                    formattedLines[#formattedLines + 1] = CHECK_ICON .. " |cff33ff99" .. line.text .. "|r"
                else
                    formattedLines[#formattedLines + 1] = "|cffe6e6e6- " .. line.text .. "|r"
                end
            end
        end

        local objText = table.concat(formattedLines, "\n")
        row.objectives:SetText(objText)
        row.objectives:ClearAllPoints()
        row.objectives:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 12, -3)
        row.objectives:SetPoint("TOPRIGHT", row.clickBtn, "TOPRIGHT", 0, 0)
        row.timer:SetShown(not isComplete and QuestTimeLeft(entry) ~= nil)
        RefreshRowStatus(row)

        local titleH = row.title:GetStringHeight() or 15
        local objH = (objText ~= "") and (row.objectives:GetStringHeight() or 14) or 0
        local rowH = math.max(FOCUS_BTN_SIZE, titleH) + (objH > 0 and (3 + objH) or 0) + ROW_SPACING

        if row.timer:IsShown() then rowH = rowH + 16 end
        row:SetHeight(rowH)
        row:Show()
        yOffset = yOffset + rowH
    end

    for i = #entries + 1, #col.rows do
        col.rows[i].itemBtn:SetAttribute("item1", nil)
        col.rows[i].itemBtn.itemLink = nil
        col.rows[i].itemBtn:Hide()
        col.rows[i]:Hide()
    end

    if col.emptyHint then
        if #entries == 0 and emptyText then
            col.emptyHint:SetText("|cff999999" .. emptyText .. "|r")
            col.emptyHint:Show()
            yOffset = 22
        else
            col.emptyHint:Hide()
        end
    end

    col.contentHeight = yOffset
    col.scrollChild:SetHeight(math.max(1, yOffset))

    local maxScroll = math.max(0, yOffset - col.scrollFrame:GetHeight())
    if resetScroll or (col.scrollFrame:GetVerticalScroll() or 0) > maxScroll then
        col.scrollFrame:SetVerticalScroll(0)
    end
    UpdateScrollIndicators(col)
end

function UI.Init()
    if trackerFrame then return end

    EnsureCombatOpenWatcher()
    collapsed = (StayInYourLaneDB and StayInYourLaneDB.collapsed) and true or false

    trackerFrame = CreateFrame("Frame", "StayInYourLaneTracker", UIParent)
    trackerFrame:SetSize(COLUMN_WIDTH, COLUMN_HEIGHT)
    trackerFrame:SetMovable(true)
    trackerFrame:SetClampedToScreen(true)
    UI.ApplySavedPosition()

    ghostFrame = CreateDragGhost(trackerFrame)

    mainColumn = CreateTrackerColumn(trackerFrame, true)
    mainColumn:SetPoint("TOPRIGHT", trackerFrame, "TOPRIGHT", 0, 0)

    dungeonColumn = CreateTrackerColumn(trackerFrame, false)
    dungeonColumn:SetPoint("TOPRIGHT", mainColumn, "TOPLEFT", -COLUMN_GAP, 0)
    dungeonColumn:Hide()

    UI.UpdateLockVisuals()
    local elapsed = 0
    trackerFrame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.25 then return end
        elapsed = 0
        for _, col in ipairs({mainColumn, dungeonColumn}) do
            if col.scrollFrame:IsVisible() then
                for _, row in ipairs(col.rows) do
                    if row:IsShown() then RefreshRowStatus(row) end
                end
            end
        end
    end)
end

function UI.SetVisible(visible)
    if LockedDown() then pendingVisibility = visible and true or false; return end
    if trackerFrame then
        trackerFrame:SetShown(visible and true or false)
    end
end

function UI.RenderTransit(transitLabel, message, resetScroll)
    if LockedDown() then
        pendingVisibility = nil
        pendingRender = function() UI.RenderTransit(transitLabel, message, resetScroll) end
        return
    end
    if not trackerFrame then
        UI.Init()
    end

    trackerFrame:Show()
    UI.UpdateLockVisuals()

    if mainColumn.dungeonBtn then
        mainColumn.dungeonBtn:Hide()
    end
    if dungeonColumn then
        dungeonColumn.hasItems = false
    end

    PopulateColumn(mainColumn, transitLabel or "In Transit", {}, resetScroll, message or "Tracking temporarily paused.")
    mainColumn.summary:SetText("")
    ApplyCollapseState()
end

function UI.Render(zoneName, zoneQuests, dungeonGroups, resetScroll, hasZoneDungeonQuests)
    -- Secure item buttons protect their parent layout. Keep the last rendered
    -- rows intact during combat, then apply the latest requested render.
    if LockedDown() then
        pendingVisibility = nil
        pendingRender = function() UI.Render(zoneName, zoneQuests, dungeonGroups, resetScroll, hasZoneDungeonQuests) end
        return
    end
    if not trackerFrame then
        UI.Init()
    end

    local hasDungeonGroupsArg = (type(dungeonGroups) == "table")
    dungeonGroups = dungeonGroups or {}
    local flatDungeonQuests = {}
    local dungeonHeaderName = nil

    for _, grp in ipairs(dungeonGroups) do
        if grp and type(grp.quests) == "table" and #grp.quests > 0 then
            if not dungeonHeaderName then
                dungeonHeaderName = grp.dungeonName
            elseif dungeonHeaderName ~= "Dungeon Quests" then
                dungeonHeaderName = "Dungeon Quests"
            end
            for _, q in ipairs(grp.quests) do
                flatDungeonQuests[#flatDungeonQuests + 1] = q
            end
        end
    end

    local anyDungeonAvailable = (#flatDungeonQuests > 0) or (hasZoneDungeonQuests and true or false)

    trackerFrame:Show()
    UI.UpdateLockVisuals()

    if mainColumn.dungeonBtn then
        local showDungeons = not (StayInYourLaneDB and StayInYourLaneDB.showDungeons == false)
        if anyDungeonAvailable then
            mainColumn.dungeonBtn:Show()
            mainColumn.dungeonBtn.label:SetText(showDungeons and "»" or "«")
        else
            mainColumn.dungeonBtn:Hide()
        end
    end

    local mainTitle = string.format("%s (%d)", zoneName or "Quests", #zoneQuests)
    PopulateColumn(mainColumn, mainTitle, zoneQuests, resetScroll, "No quests tracked in this zone.")

    if #flatDungeonQuests > 0 then
        dungeonColumn.hasItems = true
        local dTitle = string.format("%s (%d)", dungeonHeaderName or "Dungeons", #flatDungeonQuests)
        PopulateColumn(dungeonColumn, dTitle, flatDungeonQuests, resetScroll, nil)
    elseif hasDungeonGroupsArg then
        dungeonColumn.hasItems = false
    end

    ApplyCollapseState()
end