--===========================================================================
-- Questie 只顯示這一區 1.2.1
-- Questie 12.18 起自己有「只顯示目前區域的任務」，所以挑任務的事交給它，這個插件只做三件：
--   1. 任務清單標題旁的切換鈕 [只看這區]／[全部區域]：開關的就是 Questie 那個設定。
--   2. 副本裡補漏：有幾個副本（諾姆瑞根、奧達曼、祖爾法拉克、沉沒的神廟、剃刀沼澤、黑石深淵）的任務，在 Questie 資料裡記在
--      這個副本的另一個區域編號底下，它自己挑的時候會把其中一些藏起來；新副本的任務有的只有任務日誌的標題認得出來。這裡補回來。
--   3. Questie 預設「副本中最小化」是開的：一進副本、每次進戰鬥都把任務清單收成一行標題。
--      每個 Questie 設定檔由這個插件關掉一次（會在聊天框說）；自己再打開的就照你的，不會再關。
-- 不改 Questie 的檔案。
--===========================================================================
local ADDON = ...

local function say(msg)
    print("|cff66ccff[只看這區]|r " .. msg)
end

local QL = QuestieLoader
if type(QL) ~= "table" or type(QL.ImportModule) ~= "function" then
    say("找不到 Questie，這個插件不會有作用。")
    return
end

local QuestSection = QL:ImportModule("QuestSection")
local QuestieTracker = QL:ImportModule("QuestieTracker")
local TrackerHeaderFrame = QL:ImportModule("TrackerHeaderFrame")
local QuestieCombatQueue = QL:ImportModule("QuestieCombatQueue")
local ZoneDB = QL:ImportModule("ZoneDB")

local OPTION = "trackerShowOnlyCurrentZoneQuests" -- Questie 設定→任務清單→只顯示目前區域的任務
local hasOption = type(QuestSection.IsQuestShown) == "function" and type(QuestSection.GetShownZoneId) == "function"

local function questieDB()
    local q = _G.Questie and _G.Questie.db
    if type(q) == "table" and type(q.profile) == "table" and type(q.char) == "table" then return q end
end

local function isOn()
    local q = questieDB()
    return q ~= nil and q.profile[OPTION] == true
end

-----------------------------------------------------------------------------
-- 副本裡補漏
-----------------------------------------------------------------------------
local isSecret = issecretvalue or function() return false end
local dungeon = {} -- id＝現在的副本編號、name＝副本名稱、areas＝這個副本在 Questie 資料裡的全部區域編號

local function readDungeon()
    local inside, kind
    if IsInInstance then inside, kind = IsInInstance() end
    if not (inside and (kind == "party" or kind == "raid") and GetInstanceInfo) then
        dungeon = {}
        return dungeon
    end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    if isSecret(name) or type(name) ~= "string" or name == "" then name = nil end
    if isSecret(id) or type(id) ~= "number" then id = nil end
    if dungeon.inside and dungeon.id == id and dungeon.name == name then return dungeon end
    dungeon = { inside = true, id = id, name = name }
    local main = id and type(ZoneDB.instanceIdToAreaId) == "table" and ZoneDB.instanceIdToAreaId[id]
    if main then
        dungeon.areas = { [main] = true }
        local info = type(ZoneDB.GetDungeons) == "function" and (ZoneDB:GetDungeons() or {})[main]
        if type(info) == "table" and type(info[2]) == "table" then
            for _, area in ipairs(info[2]) do dungeon.areas[area] = true end
        end
    end
    return dungeon
end

-- 這個目標的怪、東西有沒有在這個副本裡（spawnList：編號 → { Spawns = { [區域編號] = 座標 } }）
local function spawnsHere(objective, areas)
    if type(objective) ~= "table" or type(objective.spawnList) ~= "table" then return false end
    for _, spawn in pairs(objective.spawnList) do
        if type(spawn) == "table" and type(spawn.Spawns) == "table" then
            for area in pairs(areas) do
                if spawn.Spawns[area] then return true end
            end
        end
    end
    return false
end

local function belongsHere(quest)
    local d = readDungeon()
    if not d.inside then return false end
    if d.name and quest.zoneName == d.name then return true end -- 任務日誌裡就掛在這個副本的標題底下
    local areas = d.areas
    if not areas then return false end
    if areas[quest.zoneOrSort] then return true end
    for _, objective in pairs(quest.Objectives or {}) do
        if not objective.Completed and spawnsHere(objective.enrichment, areas) then return true end
    end
    local original = quest.enrichment
    for _, special in pairs(type(original) == "table" and original.SpecialObjectives or {}) do
        if not special.Completed and spawnsHere(special, areas) then return true end
    end
    return false
end

local last = {} -- 最近一次畫的時候每個任務的結果（/這區任務 查 用）

if hasOption then
    -- Questie 排序、畫任務、算物品按鈕都用 QuestSection.IsQuestShown(...) 問要不要顯示，換掉欄位就都會用到
    local original = QuestSection.IsQuestShown
    QuestSection.IsQuestShown = function(questId, quest, complete, shownZoneId, ...)
        local show, added = original(questId, quest, complete, shownZoneId, ...), false
        if not show and shownZoneId and type(quest) == "table" and belongsHere(quest) then
            show = original(questId, quest, complete, nil, ...) -- 不管區域再問一次：沒在追蹤的、你設定不顯示的，還是不顯示
            added = show
        end
        if type(quest) == "table" and questId then
            last[questId] = { name = quest.name, zone = quest.zoneName, show = show, added = added }
        end
        return show
    end
end

local function redraw()
    if not (QuestieTracker.started and type(QuestieTracker.Update) == "function") then return end
    QuestieCombatQueue:Queue(function() QuestieTracker:Update() end)
end

-----------------------------------------------------------------------------
-- 追蹤框標題旁的切換鈕：[只看這區] / [全部區域]
-----------------------------------------------------------------------------
local toggleButton
local setOn

local function styleButton()
    if not toggleButton then return end
    toggleButton.text:SetText(isOn() and "|cffffd100[只看這區]|r" or "|cff9d9d9d[全部區域]|r")
    local w = toggleButton.text:GetStringWidth() or 60
    local _, size = toggleButton.text:GetFont()
    toggleButton:SetSize(w + 4, (size or 12) + 4)
end

local function placeButton()
    local header = TrackerHeaderFrame.headerFrame or _G.Questie_HeaderFrame
    if not (header and header.trackedQuests and header.trackedQuests.label) then return end
    if not toggleButton then
        local b = CreateFrame("Button", "QuestieZoneOnlyToggle", header)
        b.text = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        b.text:SetPoint("LEFT", b, "LEFT", 2, 0)
        b:RegisterForClicks("LeftButtonUp")
        b:SetScript("OnClick", function() setOn(nil) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            GameTooltip:AddLine("Questie 只顯示這一區", 1, 0.82, 0)
            GameTooltip:AddLine(isOn() and "現在：只顯示你所在區域的任務" or "現在：顯示全部區域的任務", 1, 1, 1)
            GameTooltip:AddLine("點一下切換（也可以打 /這區任務）", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        toggleButton = b
    end
    local label = header.trackedQuests.label
    local font, size, flags = label:GetFont()
    if font then pcall(toggleButton.text.SetFont, toggleButton.text, font, size, flags) end
    toggleButton:ClearAllPoints()
    toggleButton:SetPoint("LEFT", label, "RIGHT", 6, 0)
    styleButton()
    if header:IsShown() then
        toggleButton:Show()
        -- 讓 Questie 算追蹤框寬度時把這個按鈕也算進去：Questie 每次更新都先重設標題寬度、再用它當追蹤框最小寬度，
        -- 不加的話，任務少、追蹤框變窄時，按鈕會超出框外（框靠右放時會被螢幕右邊切掉）。
        local bw = toggleButton:GetWidth() or 0
        local hw = header:GetWidth() or 0
        if bw > 0 and hw > 0 then header:SetWidth(hw + bw + 6) end
    else
        toggleButton:Hide()
    end
end

if hasOption and type(TrackerHeaderFrame.Update) == "function" then
    hooksecurefunc(TrackerHeaderFrame, "Update", function() pcall(placeButton) end)
end

setOn = function(want)
    local q = questieDB()
    if not (hasOption and q) then
        say("這一版 Questie 沒有「只顯示目前區域的任務」，請先雙擊「更新插件」把 Questie 更新到最新。")
        return
    end
    if want == nil then want = not isOn() end
    q.profile[OPTION] = want and true or false
    QuestieZoneOnlyDB.on = q.profile[OPTION]
    say(want and "只顯示這一區的任務。" or "顯示全部區域的任務。")
    styleButton()
    redraw()
end

-----------------------------------------------------------------------------
-- 登入：把上次的開／關放進 Questie 的設定；關掉「副本中最小化」（每個 Questie 設定檔一次）
-----------------------------------------------------------------------------
local synced = false
local function syncOption()
    if synced or not hasOption then return end
    local q = questieDB()
    if not q then return end
    synced = true
    local want = QuestieZoneOnlyDB.on ~= false -- 沒存過＝開（這個插件就是裝來只看這區的）
    if (q.profile[OPTION] == true) ~= want then
        q.profile[OPTION] = want
        redraw()
    end
end

local function openInDungeons()
    local q = questieDB()
    if not q then return end
    local name = type(q.GetCurrentProfile) == "function" and q:GetCurrentProfile() or "Default"
    local done = type(QuestieZoneOnlyDB.unfolded) == "table" and QuestieZoneOnlyDB.unfolded or {}
    QuestieZoneOnlyDB.unfolded = done
    if done[name] then return end
    done[name] = true
    if not q.profile.minimizeTrackerInInstances then return end
    q.profile.minimizeTrackerInInstances = false
    if type(QuestieTracker.OnMinimizeInInstancesChanged) == "function" then
        QuestieTracker.OnMinimizeInInstancesChanged(false)
    end
    -- 在副本裡 /reload、登出過的話，Questie 忘了清單是它自己收起來的，上面那行不會打開，出了副本也一直收著
    if type(QuestieTracker.Expand) == "function" then
        QuestieCombatQueue:Queue(function()
            if not q.char.isTrackerExpanded then QuestieTracker:Expand() end
        end)
    end
    say("Questie 預設進副本、進戰鬥就把任務清單收起來，已經幫你關掉（Questie 設定→任務清單→副本中最小化，要的話可以自己打開）。")
end

local function whenStarted(triesLeft) -- Questie 還沒準備好：5 秒後再看，最多看一分鐘
    if QuestieTracker.started then
        syncOption()
        openInDungeons()
    elseif triesLeft > 0 then
        C_Timer.After(5, function() whenStarted(triesLeft - 1) end)
    end
end

SLASH_QUESTIEZONEONLY1 = "/這區任務"
SLASH_QUESTIEZONEONLY2 = "/qzone"
SlashCmdList.QUESTIEZONEONLY = function(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "開" or msg == "on" then setOn(true)
    elseif msg == "關" or msg == "off" then setOn(false)
    elseif msg == "查" or msg == "debug" then
        local zoneId = hasOption and QuestSection.GetShownZoneId()
        local d = readDungeon()
        say("現在這裡：" .. (d.name or (GetRealZoneText and GetRealZoneText()) or "？") .. (zoneId and ("（Questie 區域編號 " .. zoneId .. "）")
            or (isOn() and "（Questie 認不出這一區，全部顯示）" or "（顯示全部區域）")))
        local show, hide = {}, {}
        for questId, r in pairs(last) do
            local list = r.show and show or hide
            list[#list + 1] = (r.name or questId) .. "（" .. (r.zone or "沒有標題") .. (r.added and "，副本補的" or "") .. "）"
        end
        if #show + #hide == 0 then say("任務清單還沒畫過（標題是「任務 +」的話，點一下打開再查）。") return end
        table.sort(show) table.sort(hide)
        say("|cff33ff33顯示|r " .. #show .. " 個：" .. table.concat(show, "、"))
        say("|cffff5555藏|r " .. #hide .. " 個：" .. table.concat(hide, "、"))
    else setOn(nil) end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT" }) do events:RegisterEvent(e) end
events:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name ~= ADDON then return end
        if type(QuestieZoneOnlyDB) ~= "table" then QuestieZoneOnlyDB = {} end
        QuestieZoneOnlyDB.debug = nil -- 1.0 版查問題留下的紀錄，用不到了
    elseif event == "PLAYER_LOGIN" then
        syncOption()
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(last)
        C_Timer.After(5, function() whenStarted(12) end)
    elseif event == "PLAYER_LOGOUT" then
        local q = synced and questieDB() -- 在 Questie 設定裡改過開／關的，下次登入照那個
        if q then QuestieZoneOnlyDB.on = q.profile[OPTION] == true end
    end
end)
