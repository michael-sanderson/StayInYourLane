local addonName, ns = ...
local Watch = ns.Watch
local UI = ns.UI
local capture, debugWindow
local history, lastDecisions = {}, {}
local function DebugEnabled() return StayInYourLaneDB and StayInYourLaneDB.debugEnabled == true end
local function Plain(value)
    return (tostring(value):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("||", "|"))
end
local function print(...)
    if not capture then _G.print(...) end
    if capture then
        local fields = {}
        for i=1,select("#", ...) do fields[i] = Plain(select(i,...)) end
        capture[#capture+1] = table.concat(fields, " ")
    end
end
ns.DebugCapture = function(msg)
    if capture then capture[#capture+1] = Plain(msg); return true end
    return false
end
local function Remember(line)
    if not DebugEnabled() then return end
    history[#history+1] = date("%H:%M:%S") .. " " .. line
    if #history > 300 then table.remove(history,1) end
end
local function ShowDebugOutput(text)
    if not debugWindow then
        local f = CreateFrame("Frame", "StayInYourLaneDebugFrame", UIParent, "BackdropTemplate")
        f:SetSize(780, 540); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true); f:EnableMouse(true); f:SetMovable(true)
        f:RegisterForDrag("LeftButton"); f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize=24, insets={left=6,right=6,top=6,bottom=6}})
        local title=f:CreateFontString(nil,"OVERLAY","GameFontNormalLarge"); title:SetPoint("TOP",0,-18); title:SetText("StayInYourLane - Debug Output")
        local hint=f:CreateFontString(nil,"OVERLAY","GameFontHighlight"); hint:SetPoint("BOTTOM",0,18); hint:SetText("Ctrl+C to copy all output | Escape to close")
        local close=CreateFrame("Button",nil,f,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-4,-4)
        local scroll=CreateFrame("ScrollFrame",nil,f,"UIPanelScrollFrameTemplate"); scroll:SetPoint("TOPLEFT",24,-50); scroll:SetPoint("BOTTOMRIGHT",-44,42)
        local edit=CreateFrame("EditBox",nil,scroll); edit:SetMultiLine(true); edit:SetAutoFocus(false); edit:SetFontObject(ChatFontNormal); edit:SetWidth(710); edit:SetHeight(440); edit:EnableMouse(true)
        scroll:SetScrollChild(edit); edit:SetScript("OnEscapePressed",function(self) self:ClearFocus(); f:Hide() end)
        f:SetScript("OnHide",function() edit:ClearFocus() end)
        f.edit, f.scroll=edit,scroll; debugWindow=f
        if UISpecialFrames then table.insert(UISpecialFrames,"StayInYourLaneDebugFrame") end
    end
    local f=debugWindow; f:SetScale(math.min(1, UIParent:GetWidth()/820, UIParent:GetHeight()/580)); f:Show(); f.edit:SetText(text); f.edit:SetHeight(math.max(440, (select(2,text:gsub("\n",""))+1)*22+40)); f.scroll:SetVerticalScroll(0); f.edit:SetFocus(); f.edit:HighlightText()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED")
frame:RegisterEvent("ZONE_CHANGED_INDOORS")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("QUEST_ACCEPTED")
frame:RegisterEvent("QUEST_LOG_UPDATE")
frame:RegisterEvent("QUEST_WATCH_UPDATE")
frame:RegisterEvent("UNIT_QUEST_LOG_CHANGED")

local lastMapID, lastZone, lastWasTransport, lastInInstance
local transportPollTimer = nil
local loginAnnounced = false
local mapQuestLookup = {}
local zoneQuests = {}
local dungeonGroupsMap = {}
local dungeonGroupsList = {}
local hasZoneDungeonQuests = false
local allWatchTargets = {}
local focusedQuestID = nil
local focusRetryPending = false
local savedAutoQuestProgress = nil
local activeTomTomWaypoint = nil
local activeTomTomQuestID = nil
local activeTomTomX = nil
local activeTomTomY = nil
local activeTomTomMapID = nil

local UpdateQuestTracking
local ResyncNow
local RefreshFocusedTomTomWaypoint

-- Shared state and client access
local function GetPlayerMapID()
    return (C_Map and C_Map.GetBestMapForUnit) and C_Map.GetBestMapForUnit("player") or nil
end

local function GetQuestLogCount()
    return (C_QuestLog and C_QuestLog.GetNumQuestLogEntries) and C_QuestLog.GetNumQuestLogEntries() or 0
end

local function ClearTrackingLists()
    wipe(zoneQuests)
    wipe(dungeonGroupsMap)
    wipe(dungeonGroupsList)
    wipe(allWatchTargets)
    hasZoneDungeonQuests = false
end

local function RenderCurrentTracking()
    local zoneName = (lastZone and lastZone ~= "") and lastZone or "Quests"
    UI.Render(zoneName, zoneQuests, dungeonGroupsList, false, hasZoneDungeonQuests)
end

function ns.IsTomTomAvailable()
    return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function"
end

function ns.GetFocusedQuestID()
    if not ns.IsTomTomAvailable() then
        focusedQuestID = nil
        return nil
    end
    return focusedQuestID
end

-- Transport detection
local function IsPlayerOnTransport()
    if UnitOnTaxi and UnitOnTaxi("player") then
        return true
    end
    if UnitInVehicle and UnitInVehicle("player") then
        return true
    end
    if UnitHasVehicleUI and UnitHasVehicleUI("player") then
        return true
    end
    return false
end

local function IsPlayerInInstance()
    if IsInInstance then
        local ok, inInstance = pcall(IsInInstance)
        if ok then
            return inInstance and true or false
        end
    end
    return false
end

local function StopTransportPoll()
    if transportPollTimer and transportPollTimer.Cancel then
        transportPollTimer:Cancel()
    end
    transportPollTimer = nil
end

local function EnsureTransportPoll()
    if transportPollTimer or not C_Timer or not C_Timer.NewTicker then
        return
    end
    transportPollTimer = C_Timer.NewTicker(0.5, function()
        if not (StayInYourLaneDB and StayInYourLaneDB.enabled) then
            StopTransportPoll()
            return
        end
        if not lastWasTransport then
            StopTransportPoll()
            return
        end
        if not IsPlayerOnTransport() and ResyncNow then
            ResyncNow()
        end
    end)
end

-- Blizzard tracker settings
local function SetAutoQuestProgressSuppressed(suppress)
    if not SetCVar or not GetCVar then return end
    if suppress then
        if savedAutoQuestProgress == nil then
            savedAutoQuestProgress = GetCVar("autoQuestProgress")
        end
        if GetCVar("autoQuestProgress") ~= "0" then
            pcall(SetCVar, "autoQuestProgress", "0")
        end
    else
        if savedAutoQuestProgress ~= nil then
            pcall(SetCVar, "autoQuestProgress", savedAutoQuestProgress)
            savedAutoQuestProgress = nil
        end
    end
end

-- Managed waypoint state
local function ClearManagedTomTomWaypoint()
    if activeTomTomWaypoint and type(TomTom) == "table" and type(TomTom.RemoveWaypoint) == "function" then
        pcall(TomTom.RemoveWaypoint, TomTom, activeTomTomWaypoint)
    end
    activeTomTomWaypoint = nil
    activeTomTomQuestID = nil
    activeTomTomX = nil
    activeTomTomY = nil
    activeTomTomMapID = nil
end

local function FindTrackedEntryByQuestID(questID)
    if not questID then return nil end
    for _, entry in ipairs(zoneQuests) do
        if entry.questID == questID then
            return entry
        end
    end
    for _, grp in ipairs(dungeonGroupsList) do
        for _, entry in ipairs(grp.quests) do
            if entry.questID == questID then
                return entry
            end
        end
    end
    return nil
end

local function ResolveActiveFocusEntry()
    if not ns.IsTomTomAvailable() then
        focusedQuestID = nil
        return nil
    end

    if focusedQuestID ~= nil then
        local manualEntry = FindTrackedEntryByQuestID(focusedQuestID)
        if manualEntry then
            return manualEntry
        end

        focusedQuestID = nil
    end

    return nil
end

-- Map and coordinate resolution
local function CollectMapQuestsInto(lookup, mapID)
    wipe(lookup)
    if not mapID or mapID <= 0 or not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then
        return
    end
    local ok, questsOnMap = pcall(C_QuestLog.GetQuestsOnMap, mapID)
    if ok and type(questsOnMap) == "table" then
        for _, questInfo in ipairs(questsOnMap) do
            if questInfo and questInfo.questID then
                lookup[questInfo.questID] = {
                    x = questInfo.x,
                    y = questInfo.y,
                    mapID = mapID,
                    rawMapID = questInfo.mapID,
                }
            end
        end
    end
end

local function GetQuestAssignedUiMapID(questID)
    if GetQuestUiMapID and questID then
        local ok, qMap = pcall(GetQuestUiMapID, questID)
        if ok and type(qMap) == "number" and qMap > 0 then
            return qMap
        end
    end
    return nil
end

local function GetMapNameByID(mapID)
    if mapID and mapID > 0 and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and info and type(info.name) == "string" and info.name ~= "" then
            return info.name
        end
    end
    return nil
end

local function IsChildMapOf(childMapID, parentMapID)
    if not childMapID or childMapID <= 0 or not parentMapID or parentMapID <= 0 then
        return false
    end
    if not (C_Map and C_Map.GetMapInfo) then
        return false
    end
    local curID = childMapID
    for _ = 1, 6 do
        local ok, info = pcall(C_Map.GetMapInfo, curID)
        if not ok or not info then
            break
        end
        if info.parentMapID == parentMapID then
            return true
        end
        if not info.parentMapID or info.parentMapID == 0 or info.parentMapID == curID then
            break
        end
        curID = info.parentMapID
    end
    return false
end

local function ResolveQuestIconCoords(questID, primaryMapID, lookup, trace)
    local candidateMaps = {}
    if primaryMapID and primaryMapID > 0 then
        candidateMaps[#candidateMaps + 1] = primaryMapID
    end
    local assignedMapID = GetQuestAssignedUiMapID(questID)
    if assignedMapID and assignedMapID > 0 and assignedMapID ~= primaryMapID then
        candidateMaps[#candidateMaps + 1] = assignedMapID
    end

    if C_QuestLog and C_QuestLog.GetNextWaypointForMap then
        for _, mID in ipairs(candidateMaps) do
            local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, mID)
            if trace then trace[#trace+1] = string.format("waypoint map=%s ok=%s x=%s y=%s", tostring(mID), tostring(ok), tostring(x), tostring(y)) end
            if ok and type(x) == "number" and type(y) == "number" then
                return mID, x, y, "waypoint"
            end
        end
    end

    if lookup and type(lookup[questID]) == "table" then
        local info = lookup[questID]
        if type(info.x) == "number" and type(info.y) == "number" then
            return info.mapID or primaryMapID, info.x, info.y, "map_icon"
        end
    end

    if assignedMapID and assignedMapID ~= primaryMapID and C_QuestLog and C_QuestLog.GetQuestsOnMap then
        local ok, questsOnAssigned = pcall(C_QuestLog.GetQuestsOnMap, assignedMapID)
        if ok and type(questsOnAssigned) == "table" then
            for _, questInfo in ipairs(questsOnAssigned) do
                if questInfo and questInfo.questID == questID
                    and type(questInfo.x) == "number" and type(questInfo.y) == "number" then
                    return assignedMapID, questInfo.x, questInfo.y, "map_icon"
                end
            end
        end
    end

    if C_QuestPOI and C_QuestPOI.GetQuestPOIs then
        for _, mID in ipairs(candidateMaps) do
            local ok, pois = pcall(C_QuestPOI.GetQuestPOIs, mID)
            if ok and type(pois) == "table" then
                for _, poi in ipairs(pois) do
                    if poi and poi.questID == questID
                        and type(poi.x) == "number" and type(poi.y) == "number" then
                        return mID, poi.x, poi.y, "poi"
                    end
                end
            end
        end
    end

    return primaryMapID, nil, nil, nil
end

-- TomTom focus integration
function ns.SetTomTomWaypointForEntry(entry, force)
    if not ns.IsTomTomAvailable() then
        return
    end

    local wpMapID = entry and (entry.coordMapID or entry.mapID)
    if not entry or not wpMapID or type(entry.x) ~= "number" or type(entry.y) ~= "number" then
        if force then
            ClearManagedTomTomWaypoint()
        end
        return
    end

    local coordsChanged = (activeTomTomX ~= entry.x) or (activeTomTomY ~= entry.y) or (activeTomTomMapID ~= wpMapID)
    if not force and not coordsChanged and activeTomTomQuestID == entry.questID and activeTomTomWaypoint then
        return
    end

    ClearManagedTomTomWaypoint()

    local title = entry.title or "Quest Objective"
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, wpMapID, entry.x, entry.y, {
        title = title,
        persistent = false,
        minimap = true,
        world = true,
        crazy = true,
    })

    if ok and uid then
        activeTomTomWaypoint = uid
        activeTomTomQuestID = entry.questID
        activeTomTomMapID = wpMapID
        activeTomTomX = entry.x
        activeTomTomY = entry.y
        if type(TomTom.SetCrazyArrow) == "function" then
            local arrival = (TomTom.profile and TomTom.profile.arrow and TomTom.profile.arrow.arrival) or nil
            pcall(TomTom.SetCrazyArrow, TomTom, uid, arrival, title)
        end
    end
end

RefreshFocusedTomTomWaypoint = function(force)
    if not ns.IsTomTomAvailable() then
        focusedQuestID = nil
        ClearManagedTomTomWaypoint()
        return
    end

    local autoEnabled = not (StayInYourLaneDB and StayInYourLaneDB.tomtomEnabled == false)
    if not autoEnabled then
        ClearManagedTomTomWaypoint()
        return
    end

    local focusEntry = ResolveActiveFocusEntry()
    if not focusEntry then
        ClearManagedTomTomWaypoint()
        return
    end

    local curMapID = lastMapID or (GetPlayerMapID())
    -- Never reuse a previous objective when fresh coordinates are unavailable.
    focusEntry.coordMapID = nil
    focusEntry.x, focusEntry.y, focusEntry.coordSource = nil, nil, nil
    if curMapID then
        CollectMapQuestsInto(mapQuestLookup, curMapID)
        local cMapID, wpX, wpY, cSrc = ResolveQuestIconCoords(focusEntry.questID, curMapID, mapQuestLookup)
        if type(wpX) == "number" and type(wpY) == "number" then
            focusEntry.mapID = curMapID
            focusEntry.coordMapID = cMapID
            focusEntry.x = wpX
            focusEntry.y = wpY
            focusEntry.coordSource = cSrc
        end
    end

    if type(focusEntry.x) ~= "number" or type(focusEntry.y) ~= "number" then
        ClearManagedTomTomWaypoint()
        return
    end
    ns.SetTomTomWaypointForEntry(focusEntry, force)
end

local function CanSetQuestFocus()
    if not ns.IsTomTomAvailable() then
        Watch.Log("TomTom is required for quest focus. Please install or enable TomTom.")
        return false
    end
    if StayInYourLaneDB and StayInYourLaneDB.tomtomEnabled == false then
        Watch.Log("TomTom integration is disabled. Use /siyl tomtom to enable it.")
        return false
    end
    return true
end

function ns.FocusQuestEntry(entry)
    if not entry or not entry.questID or not CanSetQuestFocus() then
        return
    end

    if focusedQuestID == entry.questID then
        focusedQuestID = nil
    else
        focusedQuestID = entry.questID
    end

    if StayInYourLaneDB and StayInYourLaneDB.enabled then
        RenderCurrentTracking()
        RefreshFocusedTomTomWaypoint(true)
    end
end

function ns.ToggleFocusedQuest(questID)
    local entry = FindTrackedEntryByQuestID(questID)
    if entry then
        ns.FocusQuestEntry(entry)
        return
    end
    if not questID or not CanSetQuestFocus() then
        return
    end
    if focusedQuestID == questID then
        focusedQuestID = nil
    else
        focusedQuestID = questID
    end
    RefreshFocusedTomTomWaypoint(true)
end

function ns.ClearFocusedQuest()
    if not ns.IsTomTomAvailable() then
        focusedQuestID = nil
        return
    end
    focusedQuestID = nil
    if StayInYourLaneDB and StayInYourLaneDB.enabled then
        RenderCurrentTracking()
        RefreshFocusedTomTomWaypoint(true)
    end
end

-- Dungeon geography
-- English quest-header aliases by outdoor entrance zone (Classic + Forever).
local dungeonHeadersByMap, dungeonHeadersByZone = {}, {}
local function RegisterDungeonHeaders(mapID, zoneName, ...)
    local headers = {}
    for i = 1, select("#", ...) do
        headers[string.lower((select(i, ...)))] = true
    end
    if mapID then dungeonHeadersByMap[mapID] = headers end
    dungeonHeadersByZone[string.lower(zoneName)] = headers
end
RegisterDungeonHeaders(1454, "Orgrimmar", "Ragefire Chasm")
RegisterDungeonHeaders(1413, "The Barrens", "Wailing Caverns", "Razorfen Kraul", "Razorfen Downs")
RegisterDungeonHeaders(1436, "Westfall", "The Deadmines", "Deadmines")
RegisterDungeonHeaders(1421, "Silverpine Forest", "Shadowfang Keep")
RegisterDungeonHeaders(1453, "Stormwind City", "The Stockade", "The Stockades", "Stockade")
RegisterDungeonHeaders(1440, "Ashenvale", "Blackfathom Deeps")
RegisterDungeonHeaders(1420, "Tirisfal Glades", "Scarlet Monastery", "Scarlet Monastery Graveyard", "Scarlet Monastery Library", "Scarlet Monastery Armory", "Scarlet Monastery Cathedral", "Ruins of Lordaeron")
RegisterDungeonHeaders(1426, "Dun Morogh", "Gnomeregan")
RegisterDungeonHeaders(1418, "Badlands", "Uldaman")
RegisterDungeonHeaders(1446, "Tanaris", "Zul'Farrak")
RegisterDungeonHeaders(1443, "Desolace", "Maraudon")
RegisterDungeonHeaders(1435, "Swamp of Sorrows", "The Temple of Atal'Hakkar", "Temple of Atal'Hakkar", "Sunken Temple", "The Sunken Temple")
RegisterDungeonHeaders(1427, "Searing Gorge", "Blackrock Depths", "Blackrock Spire", "Lower Blackrock Spire", "Upper Blackrock Spire")
RegisterDungeonHeaders(1428, "Burning Steppes", "Blackrock Depths", "Blackrock Spire", "Lower Blackrock Spire", "Upper Blackrock Spire")
RegisterDungeonHeaders(1444, "Feralas", "Dire Maul", "Dire Maul East", "Dire Maul West", "Dire Maul North")
RegisterDungeonHeaders(1422, "Western Plaguelands", "Scholomance")
RegisterDungeonHeaders(1423, "Eastern Plaguelands", "Stratholme", "Stratholme Main Gate", "Stratholme Service Gate")
RegisterDungeonHeaders(1455, "Ironforge", "The Hall of Thanes", "Hall of Thanes")
RegisterDungeonHeaders(1437, "Wetlands", "Excavation Site: Wetlands", "Excavation Site")
RegisterDungeonHeaders(1416, "Alterac Mountains", "City of Dalaran")
RegisterDungeonHeaders(1434, "Stranglethorn Vale", "The Drowned City", "Drowned City")
RegisterDungeonHeaders(2548, "Riverglades", "Krol'dok Stronghold")
RegisterDungeonHeaders(1445, "Dustwallow Marsh", "Alcaz Prison")
RegisterDungeonHeaders(1447, "Azshara", "Blackmaw Hold")
RegisterDungeonHeaders(1449, "Un'Goro Crater", "Shaper's Terrace")

-- Explicit equivalent instance names, independent of outdoor entrance geography.
local dungeonAliases = {}
local function RegisterDungeonAliases(canonical, ...)
    canonical = string.lower(canonical)
    dungeonAliases[canonical] = canonical
    for i = 1, select("#", ...) do
        dungeonAliases[string.lower((select(i, ...)))] = canonical
    end
end
RegisterDungeonAliases("Temple of Atal'Hakkar", "The Temple of Atal'Hakkar", "Sunken Temple", "The Sunken Temple")
RegisterDungeonAliases("Deadmines", "The Deadmines")
RegisterDungeonAliases("Stockade", "The Stockade", "The Stockades")
RegisterDungeonAliases("Hall of Thanes", "The Hall of Thanes")
RegisterDungeonAliases("Drowned City", "The Drowned City")
local function MatchesDungeonAlias(a, b)
    return dungeonAliases[a] ~= nil and dungeonAliases[a] == dungeonAliases[b]
end

-- Resolve outdoor submaps to their containing zone, never by instance name alone.
local function GetTrackingLocation()
    local mapID = GetPlayerMapID()
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local inInstance = IsPlayerInInstance()
    if inInstance then return mapID, zone, true end
    local id = mapID
    local seen = {}
    while id and id > 0 and not seen[id] and C_Map and C_Map.GetMapInfo do
        seen[id] = true
        local info = C_Map.GetMapInfo(id)
        if not info then break end
        if dungeonHeadersByMap[id] or info.mapType == ((Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3) then
            local name = info.name or zone
            -- Some entrance maps are themselves labelled as zones.
            local lower = string.lower(name)
            local isEntrance = false
            for _, headers in pairs(dungeonHeadersByMap) do
                if headers[lower] then isEntrance = true; break end
            end
            if not isEntrance then return id, name, false end
        end
        id = info.parentMapID
    end
    -- Fallback for clients whose entrance map has no usable parent chain.
    local lower = string.lower(zone)
    local candidate
    for outdoorID, headers in pairs(dungeonHeadersByMap) do
        if headers[lower] then
            if candidate then return mapID, zone, false end -- ambiguous entrance
            candidate = outdoorID
        end
    end
    if candidate then return candidate, GetMapNameByID(candidate) or zone, false end
    return mapID, zone, false
end

local function MatchesOutdoorDungeonHeader(mapID, zoneLower, headerLower)
    local headers = dungeonHeadersByMap[mapID] or dungeonHeadersByZone[zoneLower]
    if not headers and mapID then
        headers = dungeonHeadersByZone[string.lower(GetMapNameByID(mapID) or "")]
    end
    return headers and headers[headerLower] == true
end

-- Match whole dungeon names in objective text, not quest titles or headers.
local function ObjectiveDungeonMatch(questID, questLogIndex, zoneLower)
    if zoneLower == "" then return false end
    local function Match(text)
        if type(text) ~= "string" then return false end
        text = string.lower(text)
        local function Contains(name)
            local pattern = name:gsub("([^%w])", "%%%1")
            return text:find("%f[%w]" .. pattern .. "%f[%W]") ~= nil
        end
        -- Reject text naming a different known dungeon as well (ambiguous).
        local found = Contains(zoneLower)
        for name in pairs(dungeonAliases) do
            if Contains(name) then
                if name == zoneLower or MatchesDungeonAlias(zoneLower, name) then found = true
                else return false end
            end
        end
        for _, headers in pairs(dungeonHeadersByMap) do
            for name in pairs(headers) do
                if Contains(name) then
                    if name == zoneLower or MatchesDungeonAlias(zoneLower, name) then found = true
                    else return false end
                end
            end
        end
        return found
    end
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, questID)
        if ok and type(objectives) == "table" then
            for _, obj in ipairs(objectives) do
                if not obj.finished and Match(obj.text) then return true end
            end
        end
    end
    -- Quest summary often names the dungeon even when the counter only names a boss.
    -- This API is index-based and does not require changing the selected quest.
    if C_QuestLog and C_QuestLog.GetQuestLogQuestText then
        local ok, _, objective = pcall(C_QuestLog.GetQuestLogQuestText, questLogIndex)
        if ok and Match(objective) then return true end
    end
    return false
end

-- Quest eligibility and routing
local function EvaluateQuestForZone(questLogIndex, questID, headerTitle, mapID, zoneName, lookup, allowDungeonColumn, inInstance, trace)
    local isComplete = Watch.IsQuestComplete(questLogIndex, questID)
    local zoneLower = string.lower(zoneName or "")
    local headerLower = string.lower(headerTitle or "")
    local matchesCurrentZoneHeader = (zoneLower ~= "" and headerTitle and headerTitle ~= "" and headerLower == zoneLower)
    local rawIsDungeon = Watch.IsDungeonQuest(questID)
    local questMapID = GetQuestAssignedUiMapID(questID)
    local questMapName = GetMapNameByID(questMapID)
    local questMapLower = string.lower(questMapName or "")
    local isChildDungeonMap = questMapID and mapID and IsChildMapOf(questMapID, mapID)
    

    if trace then
        trace.complete, trace.dungeon, trace.assigned = isComplete, rawIsDungeon, questMapID
        trace.headerMatch, trace.childMatch = matchesCurrentZoneHeader, isChildDungeonMap
    end
    if inInstance then
        local matchesDungeonInstance = matchesCurrentZoneHeader
            or MatchesDungeonAlias(zoneLower, headerLower)
            or MatchesDungeonAlias(zoneLower, questMapLower)
            or (questMapID and mapID and questMapID == mapID)
            or (zoneLower ~= "" and questMapLower == zoneLower)
            or (zoneLower ~= "" and headerTitle and headerTitle ~= "" and string.find(headerLower, zoneLower, 1, true))

        if trace then trace.instanceMatch = matchesDungeonInstance end
        if isComplete then
            return nil, nil, nil, nil, nil, nil, "rejected_outside_current_dungeon"
        end
        local marker = lookup and lookup[questID]
        local rawMap = marker and marker.rawMapID
        local markerLocal = rawMap and mapID and (rawMap == mapID or IsChildMapOf(rawMap, mapID)) or false
        local reason
        if matchesDungeonInstance then reason = "inside_current_dungeon"
        elseif isChildDungeonMap then reason = "inside_dungeon_child_map"
        elseif markerLocal then reason = "inside_dungeon_local_marker"
        elseif ObjectiveDungeonMatch(questID, questLogIndex, zoneLower) then reason = "inside_dungeon_objective_text" end
        if trace then
            trace.markerLocal = markerLocal
            trace.foreignMarker = rawMap ~= nil and not markerLocal
            trace.localIcon = markerLocal
            trace.objectiveTextMatch = reason == "inside_dungeon_objective_text"
        end
        if reason then
            local cMap, wpX, wpY, cSrc = ResolveQuestIconCoords(questID, mapID, lookup, trace and trace.probes)
            -- Never attach projected foreign coordinates to a newly eligible instance quest.
            if cSrc == "map_icon" and cMap == mapID and not markerLocal then
                cMap, wpX, wpY, cSrc = nil, nil, nil, nil
            end
            if cMap and cMap ~= mapID and not IsChildMapOf(cMap, mapID) then
                cMap, wpX, wpY, cSrc = nil, nil, nil, nil
            end
            if trace then trace.localCoords = cMap == mapID and type(wpX) == "number" and type(wpY) == "number" end
            return "zone", cMap, wpX, wpY, cSrc, nil, reason
        end
        return nil, nil, nil, nil, nil, nil, "rejected_outside_current_dungeon"
    end

    local function RouteAs(coordMapID, wpX, wpY, coordSource, reason, treatAsDungeon)
        local shouldUseDungeonCol = (rawIsDungeon or treatAsDungeon) and not isComplete
        if shouldUseDungeonCol then
            local groupName = (headerTitle and headerTitle ~= "") and headerTitle or questMapName or zoneName
            if allowDungeonColumn then
                return "dungeon", coordMapID, wpX, wpY, coordSource, groupName, reason
            end
            return "hidden_dungeon", coordMapID, wpX, wpY, coordSource, groupName, reason
        end
        return "zone", coordMapID, wpX, wpY, coordSource, nil, reason
    end

    if not isComplete and MatchesOutdoorDungeonHeader(mapID, zoneLower, headerLower) then
        local cMap, wpX, wpY, cSrc = ResolveQuestIconCoords(questID, mapID, lookup, trace and trace.probes)
        return RouteAs(cMap, wpX, wpY, cSrc, "dungeon_header_match", true)
    end

    -- Coordinates on an assigned remote map are not evidence of local eligibility.
    local cMap, wpX, wpY, cSrc = ResolveQuestIconCoords(questID, mapID, lookup, trace and trace.probes)
    local localCoords = cMap == mapID and type(wpX) == "number" and type(wpY) == "number"
    local marker = lookup and lookup[questID]
    local rawMap = marker and marker.rawMapID
    local markerLocal = rawMap and (rawMap == mapID or IsChildMapOf(rawMap, mapID)) or false
    local foreignMarker = rawMap and not markerLocal or false
    local localIcon = marker ~= nil and markerLocal
    -- Projected map icons are not independent evidence of regional ownership.
    if not rawIsDungeon then
        if cSrc == "map_icon" then localCoords = localCoords and markerLocal end
        if foreignMarker and cSrc == "poi" then localCoords = false end
    else
        -- Preserve existing dungeon eligibility.
        localIcon = marker ~= nil
    end
    if trace then trace.markerLocal, trace.foreignMarker = markerLocal, foreignMarker end
    if trace then trace.localCoords, trace.localIcon = localCoords, localIcon; trace.coordMap, trace.x, trace.y, trace.source = cMap, wpX, wpY, cSrc end
    if rawIsDungeon and not isComplete then
        if matchesCurrentZoneHeader or isChildDungeonMap or questMapID == mapID or localCoords or localIcon then
            return RouteAs(cMap, wpX, wpY, cSrc, "zone_dungeon_sidebar", true)
        end
        return nil, nil, nil, nil, nil, nil, "rejected_remote_dungeon"
    end
    if localCoords or localIcon then
        return RouteAs(cMap, wpX, wpY, cSrc, "local_objective", false)
    end

    if questMapID and mapID and mapID > 0 then
        if questMapID == mapID then
            local cMap, wpX, wpY, cSrc = ResolveQuestIconCoords(questID, mapID, lookup, trace and trace.probes)
            return RouteAs(cMap, wpX, wpY, cSrc, "quest_ui_map_id", false)
        end
        return nil, nil, nil, nil, nil, nil, foreignMarker and not rawIsDungeon and "rejected_foreign_marker" or "rejected_other_ui_map"
    end

    if foreignMarker and not rawIsDungeon then
        return nil, nil, nil, nil, nil, nil, "rejected_foreign_marker"
    end

    if not isComplete and matchesCurrentZoneHeader then
        return RouteAs(mapID, nil, nil, nil, "header_match", false)
    end

    return nil, nil, nil, nil, nil, nil, "no_match"
end

-- Sorting and diagnostics
local function CompareByLowestLevelDesc(a, b)
    if a.level ~= b.level then
        return a.level > b.level
    end
    return a.questID > b.questID
end

local function CompareForDisplay(a, b)
    if a.level ~= b.level then
        return a.level < b.level
    end
    return a.questID < b.questID
end

local function ResolveZoneQuery(query)
    local trimmed = strtrim(query or "")
    if trimmed == "" then
        local curMap, curZone = GetTrackingLocation()
        if curZone ~= "" then
            return curMap, curZone
        end
        return nil, nil
    end

    local targetLower = string.lower(trimmed)
    local bestMapID = nil
    local bestName = trimmed

    if C_Map and C_Map.GetMapInfo then
        for id = 1, 3000 do
            local ok, info = pcall(C_Map.GetMapInfo, id)
            if ok and info and type(info.name) == "string" and info.name ~= "" then
                local nameLower = string.lower(info.name)
                if nameLower == targetLower then
                    return id, info.name
                elseif not bestMapID and string.find(nameLower, targetLower, 1, true) then
                    bestMapID = id
                    bestName = info.name
                end
            end
        end
    end

    local numEntries = GetQuestLogCount()
    for i = 1, numEntries do
        local info = C_QuestLog.GetInfo(i)
        if info and info.isHeader and type(info.title) == "string" and info.title ~= "" then
            local titleLower = string.lower(info.title)
            if titleLower == targetLower then
                return bestMapID, info.title
            elseif not bestMapID and string.find(titleLower, targetLower, 1, true) then
                bestName = info.title
            end
        end
    end

    return bestMapID, bestName
end

-- Iterate visible quest entries while retaining their current log header.
local function VisibleQuestEntries()
    local count, index, header = GetQuestLogCount(), 0, ""
    return function()
        while index < count do
            index = index + 1
            local info = C_QuestLog.GetInfo(index)
            if info then
                if info.isHeader then
                    header = info.title or ""
                elseif not info.isHidden and info.questID then
                    return index, info, header
                end
            end
        end
    end
end

local function MapLabel(id)
    return tostring(id) .. " (" .. (GetMapNameByID(id) or "unknown") .. ")"
end
local function TraceQuest(i, info, header, mapID, zone, lookup, allow, instance)
    local t={probes={}}
    local route, cm, x, y, src, group, reason=EvaluateQuestForZone(i,info.questID,header,mapID,zone,lookup,allow,instance,t)
    local raw=lookup[info.questID]
    local lines={string.format("%s (%s) | %s | header=%s | dungeon=%s",info.title or "Quest",info.questID,t.complete and "COMPLETE" or "ACTIVE",header,tostring(t.dungeon)),
        "requested="..MapLabel(mapID).." assigned="..MapLabel(t.assigned),
        "lookup="..tostring(raw~=nil).." raw="..MapLabel(raw and raw.rawMapID).." stored="..MapLabel(raw and raw.mapID).." rawXY="..tostring(raw and raw.x)..","..tostring(raw and raw.y),
        "resolved="..MapLabel(t.coordMap or cm).." XY="..tostring(t.x or x)..","..tostring(t.y or y).." source="..tostring(t.source or src),
        "localCoords="..tostring(t.localCoords).." localIcon="..tostring(t.localIcon).." headerMatch="..tostring(t.headerMatch).." childMatch="..tostring(t.childMatch).." instanceMatch="..tostring(t.instanceMatch),
        "markerLocal="..tostring(t.markerLocal).." foreignMarker="..tostring(t.foreignMarker).." objectiveTextMatch="..tostring(t.objectiveTextMatch),
        "decision="..tostring(route or "REJECTED").." reason="..tostring(reason).." group="..tostring(group)}
    for _,probe in ipairs(t.probes) do lines[#lines+1]=probe end
    if raw and raw.rawMapID and raw.rawMapID~=mapID then lines[#lines+1]="WARNING: raw marker map differs from requested map" end
    return route, table.concat(lines,"\n"), group
end

local function CheckZone(query)
    local verbose = DebugEnabled() or (query or ""):lower():match("%s+verbose$") ~= nil
    query = (query or ""):gsub("%s+[Vv][Ee][Rr][Bb][Oo][Ss][Ee]$", "")
    local mapID, zoneName = ResolveZoneQuery(query)
    if not zoneName or not mapID then
        Watch.Log("Usage: /siyl check [zone name] (defaults to your current zone)")
        return
    end

    local previewLookup = {}
    CollectMapQuestsInto(previewLookup, mapID)
    local inInstance = strtrim(query or "") == "" and IsPlayerInInstance()
    if verbose then Watch.Log("Requested="..MapLabel(mapID).." player="..MapLabel(GetPlayerMapID()).." instance="..tostring(inInstance).." (preview includes hidden dungeon column)") end

    local matchedZone = {}
    local matchedDungeon = {}

    for i, info, currentHeader in VisibleQuestEntries() do
        local matchType, dungeonName, detail
        if verbose then
            matchType,detail,dungeonName=TraceQuest(i,info,currentHeader,mapID,zoneName,previewLookup,true,inInstance)
        else
            local cm,x,y,src
            matchType,cm,x,y,src,dungeonName=EvaluateQuestForZone(i,info.questID,currentHeader,mapID,zoneName,previewLookup,true,inInstance)
        end
        if matchType then
            local row = {
                index = i,
                questID = info.questID,
                title = info.title or "Quest",
                level = Watch.GetQuestLevel(i, info.questID, info),
                isElite = Watch.IsEliteQuest(info.questID, info),
                isComplete = Watch.IsQuestComplete(i, info.questID),
                dungeonName = dungeonName,
                detail = detail,
            }
            if matchType == "dungeon" or matchType == "hidden_dungeon" then
                matchedDungeon[#matchedDungeon + 1] = row
            else
                matchedZone[#matchedZone + 1] = row
            end
        end
    end

    table.sort(matchedZone, CompareForDisplay)
    table.sort(matchedDungeon, CompareForDisplay)

    local total = #matchedZone + #matchedDungeon
    if verbose then local ready=0; for _,rows in ipairs({matchedZone,matchedDungeon}) do for _,row in ipairs(rows) do if row.isComplete then ready=ready+1 end end end; print("Active="..(total-ready).." Ready="..ready) end
    Watch.Log(string.format("Zone Check: |cffffff00%s|r — %s.", zoneName, Watch.FormatCount(total)))

    if total == 0 then
        print("  |cffaaaaaaNo quests in your log match this zone step.|r")
        return
    end

    print("  |cff33ff99Lvl | Status | Quest (Tracker Order)|r")
    local idx = 0
    local function PrintRow(entry, tag)
        idx = idx + 1
        local r, g, b = Watch.GetDifficultyColor(entry.level)
        local hex = string.format("%02x%02x%02x",
            math.floor((r or 1) * 255 + 0.5),
            math.floor((g or 1) * 255 + 0.5),
            math.floor((b or 1) * 255 + 0.5)
        )
        local lvlStr = (entry.level and entry.level > 0 and entry.level < 9999)
            and string.format("%3d", entry.level) or "  ?"
        local statusStr = entry.isComplete and "|cffffd700DONE  |r" or "|cff88ccffACTIVE|r"
        local suffix = tag and (" |cff99bbee[" .. tag .. "]|r") or ""
        print(string.format("  %d. [%s] %s |cff%s%s|r%s", idx, lvlStr, statusStr, hex, entry.title, suffix))
        if entry.detail then print(entry.detail) end
    end

    for _, entry in ipairs(matchedZone) do
        PrintRow(entry, nil)
    end
    for _, entry in ipairs(matchedDungeon) do
        PrintRow(entry, entry.dungeonName)
    end
end

local function CheckQuestDiagnostics(query)
    local target, region=(query or ""):match("^(.-)%s*@%s*(.+)$")
    target=strtrim(target or query or "")
    if target=="" then Watch.Log("Usage: /siyl checkq <name or ID> [@ region]"); return end
    local mapID, zone, instance=GetTrackingLocation()
    if region then mapID,zone=ResolveZoneQuery(region); instance=false end
    if not mapID then Watch.Log("Unknown region: "..tostring(region)); return end
    local lookup={}; CollectMapQuestsInto(lookup,mapID)
    Watch.Log("Quest dry-run: "..MapLabel(mapID).." | player="..MapLabel(GetPlayerMapID()).." | instance="..tostring(instance))
    local found=false
    for i,info,header in VisibleQuestEntries() do
        if tonumber(target)==info.questID or (not tonumber(target) and (info.title or ""):lower():find(target:lower(),1,true)) then
            found=true; local _,detail=TraceQuest(i,info,header,mapID,zone,lookup,StayInYourLaneDB.showDungeons~=false,instance); print(detail)
        end
    end
    if not found then Watch.Log("No matching quest in log.") end
end
local function CompareZones(query)
    local a,b=(query or ""):match("^(.-)%s*@%s*(.+)$")
    if not a then Watch.Log("Usage: /siyl compare Region A @ Region B"); return end
    local am,an=ResolveZoneQuery(a); local bm,bn=ResolveZoneQuery(b)
    if not am or not bm then Watch.Log("Unknown region."); return end
    local al,bl={},{}; CollectMapQuestsInto(al,am); CollectMapQuestsInto(bl,bm)
    Watch.Log("Compare "..MapLabel(am).." vs "..MapLabel(bm))
    for i,info,header in VisibleQuestEntries() do
        local ar,ad=TraceQuest(i,info,header,am,an,al,true,false)
        local br,bd=TraceQuest(i,info,header,bm,bn,bl,true,false)
        if ar or br then print((info.title or "Quest").." | "..tostring(ar or "NO").." / "..tostring(br or "NO")); if ar and br then print(ad); print(bd) end end
    end
end

local function PadRight(str, width)
    local s = tostring(str or "")
    if #s >= width then
        return string.sub(s, 1, width)
    end
    return s .. string.rep(" ", width - #s)
end

local function PrintCompleteTableau()
    local ready = {}
    local zoneCounts = {}

    for i, info, currentHeader in VisibleQuestEntries() do
        if Watch.IsQuestComplete(i, info.questID) then
            local turnInZone = currentHeader ~= "" and currentHeader or "Unknown"
            local qMap = GetQuestAssignedUiMapID(info.questID)
            local mName = GetMapNameByID(qMap)
            if mName then
                turnInZone = mName
            end
            ready[#ready + 1] = {
                title = info.title or "Quest",
                level = Watch.GetQuestLevel(i, info.questID, info),
                isElite = Watch.IsEliteQuest(info.questID, info),
                zone = turnInZone,
            }
            zoneCounts[turnInZone] = (zoneCounts[turnInZone] or 0) + 1
        end
    end

    local distinctZones = 0
    for _ in pairs(zoneCounts) do
        distinctZones = distinctZones + 1
    end

    Watch.Log(string.format(
        "Complete Quest Tableau: |cffffff00%s|r across |cffffff00%d %s|r.",
        Watch.FormatCount(#ready),
        distinctZones,
        distinctZones == 1 and "zone" or "zones"
    ))

    if #ready == 0 then
        print("  |cffaaaaaaNo completed quests waiting for hand-in.|r")
        return
    end

    table.sort(ready, function(a, b)
        if a.zone ~= b.zone then return a.zone < b.zone end
        if a.level ~= b.level then return a.level < b.level end
        return a.title < b.title
    end)

    local zoneW, lvlW, questW = 18, 3, 28
    for _, item in ipairs(ready) do
        if #item.zone > zoneW then zoneW = math.min(24, #item.zone) end
        if #item.title > questW then questW = math.min(34, #item.title) end
    end

    local border = string.format("  |cff666666+%s+%s+%s+|r",
        string.rep("-", zoneW + 2),
        string.rep("-", lvlW + 2),
        string.rep("-", questW + 2)
    )

    print(border)
    print(string.format("  |cff666666|||r |cffffd700%s|r |cff666666|||r |cffffd700%s|r |cff666666|||r |cffffd700%s|r |cff666666|||r",
        PadRight("TURN-IN ZONE", zoneW),
        PadRight("LVL", lvlW),
        PadRight("QUEST", questW)
    ))
    print(border)

    for _, item in ipairs(ready) do
        local lvlText = (item.level and item.level > 0 and item.level < 9999)
            and string.format("%3d", item.level) or "  ?"
        print(string.format("  |cff666666|||r |cff99ccff%s|r |cff666666|||r |cffffffff%s|r |cff666666|||r |cff33ff99%s|r |cff666666|||r",
            PadRight(item.zone, zoneW),
            PadRight(lvlText, lvlW),
            PadRight(item.title, questW)
        ))
    end

    print(border)
end

local function PrintStatus()
    local enabled = (StayInYourLaneDB and StayInYourLaneDB.enabled) and "|cff33ff99ON|r" or "|cffff5555OFF|r"
    local locked = (StayInYourLaneDB and StayInYourLaneDB.locked) and "|cffffd700LOCKED|r" or "|cff33ff99UNLOCKED|r"
    local dungeons = (StayInYourLaneDB and StayInYourLaneDB.showDungeons ~= false) and "|cff33ff99ON|r" or "|cffff5555OFF|r"
    local tomtomState
    if not ns.IsTomTomAvailable() then
        tomtomState = "|cff888888Not Installed|r"
    elseif not (StayInYourLaneDB and StayInYourLaneDB.tomtomEnabled == false) then
        tomtomState = "|cff33ff99ON|r"
    else
        tomtomState = "|cffff5555OFF|r"
    end

    local zone = lastWasTransport and "In Transit"
        or ((lastZone and lastZone ~= "") and lastZone or (GetRealZoneText and GetRealZoneText() or "Unknown"))
    local tracked = #allWatchTargets
    local total = 0
    local numEntries = GetQuestLogCount()
    for i = 1, numEntries do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and not info.isHidden and info.questID then
            total = total + 1
        end
    end

    Watch.Log(string.format(
        "Zone: |cffffff00%s|r | Tracked: |cffffff00%d/%d|r | Tracker: %s (%s) | Dungeons: %s | TomTom: %s",
        zone, tracked, total, enabled, locked, dungeons, tomtomState
    ))
end

local function PrintHelp()
    Watch.Log("Available commands (also via /stayinyourlane):")
    print("  /siyl check [zone] verbose - Show routing evidence.")
    print("  /siyl checkq <name or ID> @ [zone] - Inspect a remote region.")
    print("  /siyl debug on|off|status|log - Capture command output and inspect live history.")
    print("  /siyl compare Region A @ Region B - Compare routing.")
    print("  /siyl about — Open the About window.")
    print("  |cffffff00/siyl toggle|r — Enable or disable the custom tracker.")
    print("  |cffffff00/siyl lock|r — Lock or unlock the tracker position (or Right-Click header).")
    print("  |cffffff00/siyl dungeons|r — Collapse/expand the adjacent dungeon quest column.")
    print("  |cffffff00/siyl complete|r — Print a summary tableau of all quests ready for hand-in.")
    print("  |cffffff00/siyl check [zone]|r — Preview quest order for a zone (defaults to current zone).")
    print("  |cffffff00/siyl checkq <quest>|r — Dry-run API diagnostics for a specific quest.")
    print("  |cffffff00/siyl resync|r — Force an immediate zone and quest resync.")
    if ns.IsTomTomAvailable() then
        print("  |cffffff00/siyl tomtom|r — Toggle SIYL TomTom integration (click [○]/[●] next to an outdoor quest to focus).")
        print("  |cffffff00/siyl focus|r — Clear manual quest focus and remove its waypoint.")
    end
    print("  |cffffff00/siyl status|r — Show active zone, tracked count, lock, and toggle states.")
    print("  |cffffff00/siyl reset|r — Reset tracker position, unlock, and expand.")
end

local function AnnounceUpdate(reason, zoneName, count, zoneChanged)
    local hasResolvedZone = (zoneName and zoneName ~= "" and zoneName ~= "this area")
    if not hasResolvedZone then return end

    local countText = Watch.FormatCount(count)
    if reason == "login" then
        if not loginAnnounced then
            loginAnnounced = true
            Watch.Log(string.format("Tracking quests for |cffffff00%s|r (%s tracked).", zoneName, countText))
        end
    elseif zoneChanged then
        Watch.Log(string.format("Entered |cffffff00%s|r — %s tracked.", zoneName, countText))
    end
end

-- Session-only notification state; never announce on login or zone changes.
local previousRegional, pendingHandins = {}, {}
local function NotifyRegionalProgress(mapID, zoneName, zoneChanged, inInstance, reason, current)
    if zoneChanged or inInstance or reason == "login" or reason == "toggle" or reason == "resync" then
        previousRegional, pendingHandins = current, {}
        return
    end
    local hadQuests = next(previousRegional) ~= nil
    for id, old in pairs(previousRegional) do
        if not old.complete then pendingHandins[id] = old.title end
    end
    local stillInLog, allRemoved = {}, true
    for index, info in VisibleQuestEntries() do
        local id = info.questID
        stillInLog[id] = true
        if previousRegional[id] then allRemoved = false end
        if pendingHandins[id] and Watch.IsQuestComplete(index, id) and not current[id] then
            local destination = GetQuestAssignedUiMapID(id)
            local name = GetMapNameByID(destination)
            if destination and destination ~= mapID and name and name ~= zoneName then
                Watch.Log(pendingHandins[id] .. " is ready for turn-in in " .. name .. ".")
                pendingHandins[id] = nil
            end
        elseif current[id] and current[id].complete then
            pendingHandins[id] = nil
        end
    end
    for id in pairs(pendingHandins) do if not stillInLog[id] then pendingHandins[id] = nil end end
    if hadQuests and not next(current) and allRemoved then
        Watch.Log("You're all caught up in " .. zoneName .. "! No regional quests remaining in your log.")
    end
    previousRegional = current
end

-- Tracking lifecycle
UpdateQuestTracking = function(force, reason)
    if not StayInYourLaneDB or not StayInYourLaneDB.enabled then
        StopTransportPoll()
        ClearManagedTomTomWaypoint()
        UI.SetBlizzardTrackerSuppressed(false)
        UI.SetVisible(false)
        return
    end

    SetAutoQuestProgressSuppressed(true)
    UI.SetBlizzardTrackerSuppressed(true)

    local mapID, currentZone, inInstance = GetTrackingLocation()
    local onTransport = IsPlayerOnTransport()

    if onTransport then
        local wasTransport = lastWasTransport and true or false
        lastWasTransport = true
        lastMapID, lastZone, lastInInstance = nil, nil, nil
        focusedQuestID = nil
        ClearManagedTomTomWaypoint()
        ClearTrackingLists()
        UI.RenderTransit("In Transit", "Tracking temporarily paused.", not wasTransport)
        EnsureTransportPoll()
        return
    end

    if (not mapID or mapID == 0) and (not currentZone or currentZone == "") then
        if lastWasTransport then
            EnsureTransportPoll()
        end
        return
    end

    local exitedTransport = lastWasTransport and true or false
    if exitedTransport and ResyncNow then
        lastWasTransport = false
        StopTransportPoll()
        ResyncNow()
        return
    end

    local zoneChanged = (mapID ~= lastMapID) or (currentZone ~= lastZone) or (inInstance ~= lastInInstance)
    if not force and not zoneChanged then
        RefreshFocusedTomTomWaypoint(false)
        return
    end

    Remember("refresh="..tostring(reason).." map="..MapLabel(mapID).." instance="..tostring(inInstance).." changed="..tostring(zoneChanged))
    lastMapID, lastZone, lastInInstance = mapID, currentZone, inInstance
    CollectMapQuestsInto(mapQuestLookup, mapID)
    ClearTrackingLists()

    local showDungeons = not (StayInYourLaneDB and StayInYourLaneDB.showDungeons == false)
    hasZoneDungeonQuests = false

    for i, info, currentHeader in VisibleQuestEntries() do
        local matchType, cMapID, wpX, wpY, cSrc, dungeonName, routeReason = EvaluateQuestForZone(
            i, info.questID, currentHeader, mapID, currentZone, mapQuestLookup, showDungeons, inInstance
        )
        if DebugEnabled() then
            local signature=table.concat({tostring(mapID),tostring(matchType),tostring(routeReason),tostring(cMapID),tostring(wpX),tostring(wpY),tostring(cSrc),tostring(Watch.IsQuestComplete(i,info.questID))},"/")
            if lastDecisions[info.questID]~=signature then Remember((info.title or "Quest").." "..signature); lastDecisions[info.questID]=signature end
        end

        local shouldWatch = matchType == "dungeon" or matchType == "zone"
        if not shouldWatch and Watch.IsWatched(i, info.questID) then
            Watch.SetWatched(i, info.questID, false)
        end

        if not inInstance and (matchType == "dungeon" or matchType == "hidden_dungeon") then
            hasZoneDungeonQuests = true
        end

        if matchType == "dungeon" or matchType == "zone" then
            local entry = {
                index = i,
                questID = info.questID,
                title = info.title or "Quest",
                level = Watch.GetQuestLevel(i, info.questID, info),
                isElite = Watch.IsEliteQuest(info.questID, info),
                mapID = mapID,
                coordMapID = cMapID,
                x = wpX,
                y = wpY,
                coordSource = cSrc,
            }
            allWatchTargets[#allWatchTargets + 1] = entry

            if matchType == "dungeon" and dungeonName and not inInstance then
                local grp = dungeonGroupsMap[dungeonName]
                if not grp then
                    grp = { dungeonName = dungeonName, quests = {} }
                    dungeonGroupsMap[dungeonName] = grp
                    dungeonGroupsList[#dungeonGroupsList + 1] = grp
                end
                grp.quests[#grp.quests + 1] = entry
            else
                zoneQuests[#zoneQuests + 1] = entry
            end
        end
    end

    table.sort(allWatchTargets, CompareByLowestLevelDesc)

    for _, entry in ipairs(allWatchTargets) do
        if not Watch.IsWatched(entry.index, entry.questID) then
            Watch.SetWatched(entry.index, entry.questID, true)
        end
    end

    table.sort(zoneQuests, CompareForDisplay)
    table.sort(dungeonGroupsList, function(a, b) return a.dungeonName < b.dungeonName end)
    for _, grp in ipairs(dungeonGroupsList) do
        table.sort(grp.quests, CompareForDisplay)
    end

    local zoneName = (currentZone ~= "") and currentZone or "this area"
    local current = {}
    for _, entry in ipairs(zoneQuests) do
        current[entry.questID] = {title = entry.title, complete = Watch.IsQuestComplete(entry.index, entry.questID)}
    end
    NotifyRegionalProgress(mapID, zoneName, zoneChanged, inInstance, reason, current)
    ResolveActiveFocusEntry()
    UI.Render(zoneName, zoneQuests, dungeonGroupsList, zoneChanged, hasZoneDungeonQuests)
    RefreshFocusedTomTomWaypoint(force and reason ~= "quest_progress")

    AnnounceUpdate(reason, zoneName, #allWatchTargets, zoneChanged)
end

local function SetAddonEnabled(enabled)
    StayInYourLaneDB.enabled = enabled
    Watch.Log(enabled and "Addon enabled." or "Addon disabled. Blizzard tracker restored.")
    ns.Minimap.UpdateVisuals()

    if enabled then
        lastMapID, lastZone, lastWasTransport, lastInInstance = nil, nil, nil, nil
        StopTransportPoll()
        SetAutoQuestProgressSuppressed(true)
        UI.SetBlizzardTrackerSuppressed(true)
        UpdateQuestTracking(true, "toggle")
    else
        focusedQuestID = nil
        StopTransportPoll()
        ClearManagedTomTomWaypoint()
        SetAutoQuestProgressSuppressed(false)
        UI.SetVisible(false)
        UI.SetBlizzardTrackerSuppressed(false)
    end
end

ResyncNow = function()
    if not StayInYourLaneDB.enabled then
        return
    end
    lastMapID, lastZone, lastWasTransport, lastInInstance = nil, nil, nil, nil
    StopTransportPoll()
    UpdateQuestTracking(true, "resync")
end

function ns.ToggleDungeonColumn()
    if not StayInYourLaneDB then return end
    StayInYourLaneDB.showDungeons = not (StayInYourLaneDB.showDungeons ~= false)
    Watch.Log(StayInYourLaneDB.showDungeons and "Dungeon column enabled." or "Dungeon column disabled.")
    if StayInYourLaneDB.enabled then
        lastMapID, lastZone = nil, nil
        UpdateQuestTracking(true, "resync")
    end
end

-- Slash commands
SLASH_STAYINYOURLANE1 = "/siyl"
SLASH_STAYINYOURLANE2 = "/stayinyourlane"
local function HandleCommand(msg)
    local raw = strtrim(msg or "")
    local subcmd, rest = string.match(raw, "^(%S+)%s*(.-)$")
    subcmd = string.lower(subcmd or "")

    if subcmd == "" or subcmd == "toggle" then
        SetAddonEnabled(not StayInYourLaneDB.enabled)
    elseif subcmd == "lock" or subcmd == "unlock" then
        StayInYourLaneDB.locked = not (StayInYourLaneDB.locked and true or false)
        UI.UpdateLockVisuals()
        Watch.Log(StayInYourLaneDB.locked and "Tracker locked." or "Tracker unlocked.")
    elseif subcmd == "resync" or subcmd == "refresh" or subcmd == "sync" then
        ResyncNow()
    elseif subcmd == "debug" then
        local mode=strtrim(rest or ""):lower()
        if mode=="on" or mode=="off" then StayInYourLaneDB.debugEnabled=mode=="on"; if mode=="off" then history={}; lastDecisions={}; if debugWindow then debugWindow:Hide() end end end
        Watch.Log("Debug "..(DebugEnabled() and "ON" or "OFF").." | /siyl debug on|off|status|log")
        if mode=="log" then for _,line in ipairs(history) do print(line) end end
    elseif subcmd == "compare" then
        CompareZones(rest)
    elseif subcmd == "check" then
        CheckZone(rest)
    elseif subcmd == "checkq" or subcmd == "qcheck" or subcmd == "inspect" then
        CheckQuestDiagnostics(rest)
    elseif subcmd == "complete" or subcmd == "completed" or subcmd == "ready" or subcmd == "turnins" then
        PrintCompleteTableau()
    elseif subcmd == "dungeons" or subcmd == "dungeon" then
        ns.ToggleDungeonColumn()
    elseif subcmd == "focus" then
        ns.ClearFocusedQuest()
    elseif subcmd == "tomtom" or subcmd == "tt" then
        local currentlyEnabled = not (StayInYourLaneDB and StayInYourLaneDB.tomtomEnabled == false)
        StayInYourLaneDB.tomtomEnabled = not currentlyEnabled
        Watch.Log(StayInYourLaneDB.tomtomEnabled and "TomTom integration enabled." or "TomTom integration disabled.")
        if StayInYourLaneDB.tomtomEnabled and not ns.IsTomTomAvailable() then Watch.Log("TomTom is not loaded; install or enable it to use quest focus.") end
        if StayInYourLaneDB.tomtomEnabled then
            RefreshFocusedTomTomWaypoint(true)
        else
            focusedQuestID = nil
            ClearManagedTomTomWaypoint()
            if StayInYourLaneDB.enabled then
                RenderCurrentTracking()
            end
        end
    elseif subcmd == "about" then
        ns.Minimap.ShowAbout()
    elseif subcmd == "status" then
        PrintStatus()
    elseif subcmd == "reset" then
        UI.ResetLayout()
        Watch.Log("Tracker layout reset.")
    elseif subcmd == "help" or subcmd == "?" then
        PrintHelp()
    else
        Watch.Log("Unknown command. Type /siyl help for available commands.")
    end
end

SlashCmdList["STAYINYOURLANE"] = function(msg)
    local raw=strtrim(msg or "")
    local enabling=raw:lower():match("^debug%s+on$")
    if (DebugEnabled() or enabling) and not raw:lower():match("^debug%s+off$") then capture={} end
    local ok,err=pcall(HandleCommand,msg)
    if not ok then Watch.Log("Command error: "..tostring(err)); if geterrorhandler then geterrorhandler()(err) end end
    local lines=capture; capture=nil
    if lines and #lines>0 and DebugEnabled() then
        ShowDebugOutput("StayInYourLane 1.5.6-test | "..date("%Y-%m-%d %H:%M:%S").."\n/siyl "..raw.."\n\n"..table.concat(lines,"\n"))
    end
end

-- Login and acceptance deliberately refresh twice for delayed client data.
local function ScheduleTrackingUpdates(reason, firstDelay, secondDelay)
    local function Refresh()
        UpdateQuestTracking(true, reason)
    end
    C_Timer.After(firstDelay, Refresh)
    C_Timer.After(secondDelay, Refresh)
end

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        StayInYourLaneDB = StayInYourLaneDB or {}
        local defaults = { enabled = true, angle = 220, locked = false,
            showDungeons = true, tomtomEnabled = true }
        for key, value in pairs(defaults) do
            if StayInYourLaneDB[key] == nil then
                StayInYourLaneDB[key] = value
            end
        end
        UI.Init()
        ns.Minimap.Create(SetAddonEnabled, ResyncNow)
        if StayInYourLaneDB.enabled then
            SetAutoQuestProgressSuppressed(true)
            UI.SetBlizzardTrackerSuppressed(true)
        else
            UI.SetVisible(false)
            UI.SetBlizzardTrackerSuppressed(false)
        end
        return
    end

    if not (StayInYourLaneDB and StayInYourLaneDB.enabled) then
        return
    end

    if event == "PLAYER_ENTERING_WORLD" then
        ScheduleTrackingUpdates("login", 0.5, 2.0)
        return
    end

    if event == "QUEST_ACCEPTED" then
        ScheduleTrackingUpdates("quest_accepted", 0.2, 0.8)
        return
    end

    if event == "QUEST_WATCH_UPDATE" or event == "QUEST_LOG_UPDATE" or (event == "UNIT_QUEST_LOG_CHANGED" and arg1 == "player") then
        C_Timer.After(0.2, function()
            if StayInYourLaneDB and StayInYourLaneDB.enabled then
                UpdateQuestTracking(true, "quest_progress")
            end
        end)
        -- Blizzard may publish the next objective coordinates after the log update.
        -- Coalesce event bursts and retry only the focused waypoint, not quest watches.
        if focusedQuestID and not focusRetryPending then
            focusRetryPending = true
            local questID = focusedQuestID
            for _, delay in ipairs({0.8, 1.6, 3.0}) do
                local finalRetry = delay == 3.0
                C_Timer.After(delay, function()
                    if finalRetry then focusRetryPending = false end
                    if StayInYourLaneDB and StayInYourLaneDB.enabled
                        and StayInYourLaneDB.tomtomEnabled ~= false
                        and focusedQuestID == questID then
                        RefreshFocusedTomTomWaypoint(false)
                    end
                end)
            end
        end
        return
    end

    C_Timer.After(0.5, function() UpdateQuestTracking(false, "zone") end)
end)