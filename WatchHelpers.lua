local addonName, ns = ...
local Watch = {}
ns.Watch = Watch

function Watch.Log(msg)
    if ns.DebugCapture and ns.DebugCapture("[StayInYourLane] " .. tostring(msg)) then return end
    print("|cff33ff99[StayInYourLane]|r " .. tostring(msg))
end

function Watch.FormatCount(count)
    return count == 1 and "1 quest" or tostring(count) .. " quests"
end

function Watch.IsWatched(questLogIndex, questID)
    if C_QuestLog and C_QuestLog.GetQuestWatchType and questID then
        local ok, watchType = pcall(C_QuestLog.GetQuestWatchType, questID)
        if ok and watchType ~= nil then
            return true
        end
    end
    if IsQuestWatched and questLogIndex then
        local ok, watched = pcall(IsQuestWatched, questLogIndex)
        if ok then
            return watched and true or false
        end
    end
    return false
end

function Watch.SetWatched(questLogIndex, questID, shouldWatch)
    if shouldWatch then
        if C_QuestLog and C_QuestLog.AddQuestWatch and questID then
            pcall(C_QuestLog.AddQuestWatch, questID, Enum.QuestWatchType and Enum.QuestWatchType.Manual or nil)
        elseif AddQuestWatch and questLogIndex then
            pcall(AddQuestWatch, questLogIndex)
        end
    else
        if C_QuestLog and C_QuestLog.RemoveQuestWatch and questID then
            pcall(C_QuestLog.RemoveQuestWatch, questID)
        elseif RemoveQuestWatch and questLogIndex then
            pcall(RemoveQuestWatch, questLogIndex)
        end
    end
    return Watch.IsWatched(questLogIndex, questID)
end

function Watch.IsQuestComplete(questLogIndex, questID)
    if C_QuestLog and C_QuestLog.IsComplete and questID then
        local ok, complete = pcall(C_QuestLog.IsComplete, questID)
        if ok and complete ~= nil then
            return complete and true or false
        end
    end
    if GetQuestLogTitle and questLogIndex then
        local ok, _, _, _, _, _, isComplete = pcall(GetQuestLogTitle, questLogIndex)
        if ok and isComplete ~= nil then
            return (isComplete == 1 or isComplete == true)
        end
    end
    return false
end

function Watch.GetQuestLevel(questLogIndex, questID, info)
    if info and type(info.level) == "number" and info.level > 0 then
        return info.level
    end
    if C_QuestLog and C_QuestLog.GetQuestDifficultyLevel and questID then
        local ok, lvl = pcall(C_QuestLog.GetQuestDifficultyLevel, questID)
        if ok and type(lvl) == "number" and lvl > 0 then
            return lvl
        end
    end
    if GetQuestLogTitle and questLogIndex then
        local ok, _, lvl = pcall(GetQuestLogTitle, questLogIndex)
        if ok and type(lvl) == "number" and lvl > 0 then
            return lvl
        end
    end
    return 9999
end

function Watch.GetDifficultyColor(level)
    if not level or level <= 0 or level >= 9999 then
        return 1.0, 0.82, 0.0
    end
    if GetQuestDifficultyColor then
        local ok, color = pcall(GetQuestDifficultyColor, level)
        if ok and type(color) == "table" and color.r then
            return color.r, color.g, color.b
        end
    end
    return 1.0, 0.82, 0.0
end

function Watch.IsDungeonQuest(questID)
    if not questID then
        return false
    end

    local dungeonTagID = (Enum and Enum.QuestTag and Enum.QuestTag.Dungeon) or 81

    if GetQuestTagInfo then
        local ok, tagID, tagName = pcall(GetQuestTagInfo, questID)
        if ok then
            if tagID == dungeonTagID
                or (type(tagName) == "string" and string.lower(tagName) == "dungeon") then
                return true
            end
        end
    end

    if C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetLogIndexForQuestID then
        local okIdx, idx = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        if okIdx and type(idx) == "number" and idx > 0 then
            local okInfo, info = pcall(C_QuestLog.GetInfo, idx)
            if okInfo and type(info) == "table" then
                if info.isDungeonQuest or info.tagID == dungeonTagID then
                    return true
                end
            end
        end
    end

    return false
end

-- Elite is an explicit quest classification, not a dungeon/group-size guess.
function Watch.IsEliteQuest(questID, info)
    if not questID then return false end
    local eliteTag = (Enum and Enum.QuestTag and Enum.QuestTag.Elite) or 1
    local function IsEliteTag(tag, name)
        if type(tag) == "table" then
            name = tag.tagName
            tag = tag.tagID
        end
        return tag == eliteTag or (type(name) == "string" and name:lower() == "elite")
    end
    if info and (info.isElite == true or IsEliteTag(info.tagID)) then return true end
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local ok, tag, name = pcall(C_QuestLog.GetQuestTagInfo, questID)
        if ok and IsEliteTag(tag, name) then return true end
    end
    if GetQuestTagInfo then
        local ok, tag, name = pcall(GetQuestTagInfo, questID)
        if ok and IsEliteTag(tag, name) then return true end
    end
    return false
end
