-- ForeverQuestMark: a skull on the nameplate of a quest mob that Polestar
-- leaves bare (World of Warcraft: Forever).
--
-- Copyright (C) 2026 wow-forever-addons
-- This program is free software: you can redistribute it and/or modify it
-- under the terms of the GNU General Public License as published by the Free
-- Software Foundation, version 3 of the License (see LICENSE.txt).
--
-- Two cases, decided by the plate's GUID as it appeared:
--
-- 1. Secret GUID (mostly inside Forever's instances). Nameplate quest icons
--    (Polestar, Questie) find a mob by the npc id in its GUID, so they draw
--    nothing there. C_QuestLog.UnitIsRelatedToActiveQuest has no secret flag
--    in Forever's API documentation (1.60.1, QuestLogDocumentation.lua) and
--    answered on real mobs inside the Stockade (webjhon/addonsWoWForever
--    pull request 7).
--      * The game is asked whether the unit is related to one of the
--        player's active quests (kill targets and mobs that drop a quest item
--        both count; Stakeout's FOREVER-PROBE.md). A secret answer is "no".
--      * The game may keep saying "related" after an objective is done
--        (ForeverAddons-Issues issue 1). Inside an instance, when the quest
--        log has a header with the instance's name and every quest under it
--        is complete, no mark is drawn.
--      * No "3/8": the game only says related or not.
--
-- 2. Readable GUID (out in the world). Polestar's quest data keeps only the
--    eight likeliest droppers of an item (forge-data questdb.rs,
--    max_droppers) and leaves out the items a quest needs without asking for
--    them (the "handed over" field), so some quest mobs get no icon. Questie
--    knows them: the bag or sword it draws on plates and on the target
--    portrait comes from QuestieTooltips.lookupByKey["m_<npc id>"], the
--    objectives (and required source items) of the quests in the log.
--      * Polestar already shows its icon on the plate: left alone.
--      * Questie's own nameplate icons are on: left to Questie.
--      * Otherwise, an objective there that is not completed (same test as
--        Questie's QuestieNameplate GetValidIcon) gets the skull, with
--        "collected/needed" when the quest log counts it. An item the quest
--        only needs (no count) is skipped once it is in the bags, and every
--        objective of a quest that is complete or ready to turn in is skipped.
--
-- Only units the player can attack get the mark. The mark is the game's raid
-- skull, the same texture Polestar uses on nameplates, left of the health bar.

local ADDON = ...
local DB

local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local ICON_SIZE, ICON_MIN, ICON_MAX = 16, 14, 20
local ICON_GAP = 3
local ICON_LIFT = 5

local issecret = issecretvalue or function() return false end
local hasSecrets = issecretvalue ~= nil

local secretAtAdd = {} -- unit -> true when its GUID was secret as the plate appeared
local readableNpc = {} -- unit -> npc id when its GUID was readable as the plate appeared
local icons = {}       -- unit -> icon frame
local pool = {}

local function say(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff副本任務怪標記：|r" .. msg)
end

local function plateFor(unit)
	if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
	if ok and type(plate) == "table" then return plate end
	return nil
end

local function shown(f)
	if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
	if f.IsForbidden and f:IsForbidden() then return false end
	return f:IsShown() and true or false
end

-- true / false / nil (nil: could not ask, or the answer was secret).
local function safeCall(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	-- 0.2.1: check for a secret before comparing; comparing a secret (even with nil)
	-- is a Lua error (e.g. answers the game hides in battlegrounds).
	if not ok or issecret(v) or v == nil then return nil end
	return v
end

local function guidIsSecret(unit)
	if not hasSecrets then return false end
	local ok, guid = pcall(UnitGUID, unit)
	if not ok then return false end
	return issecret(guid) and true or false
end

-- The npc id in a readable creature GUID, or nil.
local function npcIdOf(unit)
	local ok, guid = pcall(UnitGUID, unit)
	if not ok or type(guid) ~= "string" or issecret(guid) then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
	return nil
end

---------------------------------------------------------------------------
-- This instance's quests: the quest log header named like the instance.
---------------------------------------------------------------------------

-- found (number of quests under the header), done (how many are complete).
local function instanceQuests()
	if not (IsInInstance and C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return 0, 0 end
	local inside = safeCall(IsInInstance)
	if not inside then return 0, 0 end
	local name = GetInstanceInfo and safeCall(GetInstanceInfo)
	if type(name) ~= "string" or name == "" then return 0, 0 end
	local n = safeCall(C_QuestLog.GetNumQuestLogEntries) or 0
	local inGroup, found, done = false, 0, 0
	for i = 1, n do
		local ok, info = pcall(C_QuestLog.GetInfo, i)
		if ok and type(info) == "table" and not issecret(info.title) then
			if info.isHeader then
				inGroup = (info.title == name)
			elseif inGroup and not info.isHidden and type(info.questID) == "number" then
				found = found + 1
				local q = info.questID
				if safeCall(C_QuestLog.IsComplete, q) or safeCall(C_QuestLog.ReadyForTurnIn, q) then
					done = done + 1
				end
			end
		end
	end
	return found, done
end

-- Cached per refresh round; cleared when the quest log or the zone changes.
local instanceCache
local function instanceAllDone()
	if not instanceCache then
		local found, done = instanceQuests()
		instanceCache = { found = found, done = done }
	end
	return instanceCache.found > 0 and instanceCache.done >= instanceCache.found
end

---------------------------------------------------------------------------
-- Decision
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Questie and Polestar (readable GUIDs)
---------------------------------------------------------------------------

-- QuestieTooltips.lookupByKey, or nil when Questie is not there (yet).
local function questieLookup()
	local loader = rawget(_G, "QuestieLoader")
	if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
	local ok, tips = pcall(loader.ImportModule, loader, "QuestieTooltips")
	if not ok or type(tips) ~= "table" or type(tips.lookupByKey) ~= "table" then return nil end
	return tips.lookupByKey
end

-- Questie's own nameplate icons on (it then draws on these plates itself).
local function questiePlatesOn()
	local q = rawget(_G, "Questie")
	local ok, on = pcall(function() return q.db.profile.nameplateEnabled end)
	return ok and on == true
end

-- Polestar's quest icon is shown on this unit's plate.
local function polestarShowing(unit)
	local p = rawget(_G, "Polestar")
	local q = type(p) == "table" and p.QuestDB
	if type(q) ~= "table" or type(q.NameplateIcon) ~= "function" then return false end
	local ok, f = pcall(q.NameplateIcon, unit)
	return ok and shown(f)
end

local function questDone(questId)
	if type(questId) ~= "number" or not C_QuestLog then return false end
	return safeCall(C_QuestLog.IsComplete, questId) == true or safeCall(C_QuestLog.ReadyForTurnIn, questId) == true
end

local function inBags(itemId)
	if type(itemId) ~= "number" then return false end
	local count = C_Item and C_Item.GetItemCount or GetItemCount
	local n = safeCall(count, itemId)
	return type(n) == "number" and n > 0
end

local function questTitle(questId)
	local t = C_QuestLog and safeCall(C_QuestLog.GetTitleForQuestID, questId)
	if type(t) == "string" and t ~= "" then return t end
	return "任務 " .. tostring(questId)
end

-- want (bool), why (Chinese), count ("3/8" or nil) from Questie's objectives
-- for this npc: the first one not completed, preferring one with a count.
local function questieWants(npc)
	local lookup = questieLookup()
	if not lookup then return false, "沒有 Questie（野外不補）" end
	local tips = lookup["m_" .. npc]
	if type(tips) ~= "table" then return false, "Questie 也說這隻跟你的任務沒關" end
	local found, foundWhy, count
	for _, tip in pairs(tips) do
		local o = type(tip) == "table" and tip.objective
		if type(o) == "table" and type(o.Update) == "function" then
			pcall(o.Update, o)
			local qid = tip.questId
			local special = o.isSpecial or o.IsRequiredSourceItem
			local skip = o.Completed or not o.Icon or questDone(qid)
				or (special and o.Type == "item" and o.RealObjectiveIndex == nil and inBags(o.Id))
			if not skip then
				local c
				if not special and type(o.Collected) == "number" and type(o.Needed) == "number" and o.Needed > 0 then
					c = o.Collected .. "/" .. o.Needed
				end
				if not found or (c and not count) then
					found = true
					count = c
					foundWhy = "Questie 說：" .. questTitle(qid) .. "「" .. tostring(o.Description or "?") .. "」"
						.. (special and "（要用、不用交）" or "")
				end
			end
		end
	end
	if found then return true, foundWhy, count end
	return false, "Questie 說的目標都做完了（或東西已經在包包）"
end

---------------------------------------------------------------------------
-- Decision
---------------------------------------------------------------------------

local function wantedSecret(unit)
	if safeCall(UnitIsDead, unit) == true then return false, "這隻已經死了" end
	if safeCall(UnitCanAttack, "player", unit) == false then return false, "這隻不能打" end
	local related = C_QuestLog and safeCall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
	if related == nil then return false, "遊戲沒回答有沒有關（被藏或不支援）" end
	if not related then return false, "遊戲說跟你的任務沒關" end
	if instanceAllDone() then return false, "這個副本的任務你都做完了" end
	return true, "遊戲說跟你的任務有關"
end

local function wantedReadable(unit, npc)
	if DB.questie == false then return false, "野外補 Questie 關著（/任務怪 野外 打開）" end
	if safeCall(UnitIsDead, unit) == true then return false, "這隻已經死了" end
	if safeCall(UnitCanAttack, "player", unit) == false then return false, "這隻不能打" end
	if polestarShowing(unit) then return false, "Polestar 已經畫了" end
	if questiePlatesOn() then return false, "Questie 自己的名條圖示開著：交給 Questie 畫" end
	return questieWants(npc)
end

-- want (bool), why (short Chinese reason, for /任務怪 測), count (or nil).
local function wanted(unit)
	if not DB.enabled then return false, "插件關著（/任務怪 打開）" end
	if secretAtAdd[unit] then return wantedSecret(unit) end
	local npc = readableNpc[unit]
	if npc then return wantedReadable(unit, npc) end
	return false, "不是怪（或讀不到是哪隻）"
end

---------------------------------------------------------------------------
-- Icons
---------------------------------------------------------------------------

local function place(f, plate)
	local uf = plate.UnitFrame
	local bar = shown(uf) and shown(uf.healthBar) and uf.healthBar or nil
	local ok = pcall(function()
		f:SetParent(plate)
		f:ClearAllPoints()
		if bar then
			local s = math.floor(bar:GetHeight() + 0.5)
			if s < ICON_MIN then s = ICON_MIN elseif s > ICON_MAX then s = ICON_MAX end
			f:SetSize(s, s)
			f:SetPoint("RIGHT", bar, "LEFT", -ICON_GAP, 0)
			f:SetFrameStrata(bar:GetFrameStrata())
			f:SetFrameLevel(bar:GetFrameLevel() + ICON_LIFT)
		else
			f:SetSize(ICON_SIZE, ICON_SIZE)
			f:SetPoint("BOTTOM", plate, "TOP", 0, -2)
		end
	end)
	return ok
end

local function release(unit)
	local f = icons[unit]
	if not f then return end
	icons[unit] = nil
	f:Hide()
	f.count:SetText("")
	f.count:Hide()
	f:ClearAllPoints()
	f:SetParent(nil)
	pool[#pool + 1] = f
end

local function newIcon()
	local f = CreateFrame("Frame")
	f.tex = f:CreateTexture(nil, "OVERLAY")
	f.tex:SetAllPoints(f)
	f.tex:SetTexture(SKULL)
	f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.count:SetPoint("RIGHT", f, "LEFT", -1, 0)
	f.count:Hide()
	return f
end

local function setCount(f, count)
	if count then
		f.count:SetText(count)
		f.count:Show()
	else
		f.count:SetText("")
		f.count:Hide()
	end
end

local function update(unit)
	local want, _, count = wanted(unit)
	if not want then
		release(unit)
		return
	end
	if icons[unit] then
		setCount(icons[unit], count)
		icons[unit]:Show()
		return
	end
	local plate = plateFor(unit)
	if not plate then return end
	local f = pool[#pool]
	if f then
		pool[#pool] = nil
	else
		f = newIcon()
	end
	if not place(f, plate) then
		f:Hide()
		pool[#pool + 1] = f
		return
	end
	icons[unit] = f
	setCount(f, count)
	f:Show()
end

local function plateUnit(plate)
	if type(plate) ~= "table" then return nil end
	local u = plate.namePlateUnitToken
	if type(u) ~= "string" and type(plate.UnitFrame) == "table" then u = plate.UnitFrame.unit end
	return type(u) == "string" and u or nil
end

-- Remember how the plate's GUID looked as it appeared.
local function noteAdded(unit)
	if guidIsSecret(unit) then
		secretAtAdd[unit] = true
		readableNpc[unit] = nil
	else
		secretAtAdd[unit] = nil
		readableNpc[unit] = npcIdOf(unit)
	end
end

-- Plates already up (after a /reload or a loading screen): treated as if
-- they had just appeared.
local function scanPlates()
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
	local ok, plates = pcall(C_NamePlate.GetNamePlates)
	if not ok or type(plates) ~= "table" then return end
	for _, plate in ipairs(plates) do
		local u = plateUnit(plate)
		if u and secretAtAdd[u] == nil and readableNpc[u] == nil then noteAdded(u) end
	end
end

local function refreshAll()
	instanceCache = nil
	for unit in pairs(secretAtAdd) do update(unit) end
	for unit in pairs(readableNpc) do update(unit) end
end

-- Readable plates again: Polestar may draw its icon after us (its handler
-- for the same event, or its quest data catching up), and Questie fills its
-- objectives some seconds after login.
local RECHECK = 0.5
local sinceCheck = 0
local function recheckReadable(_, elapsed)
	sinceCheck = sinceCheck + (elapsed or 0)
	if sinceCheck < RECHECK then return end
	sinceCheck = 0
	if not (DB and DB.enabled) or DB.questie == false then return end
	for unit in pairs(readableNpc) do update(unit) end
end

local pending = false
local function refreshSoon()
	if pending then return end
	pending = true
	local function run()
		pending = false
		refreshAll()
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		ForeverQuestMarkDB = type(ForeverQuestMarkDB) == "table" and ForeverQuestMarkDB or {}
		DB = ForeverQuestMarkDB
		if DB.enabled == nil then DB.enabled = true end
		ev:UnregisterEvent("ADDON_LOADED")
		ev:RegisterEvent("NAME_PLATE_UNIT_ADDED")
		ev:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
		ev:RegisterEvent("QUEST_LOG_UPDATE")
		ev:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
		ev:RegisterEvent("PLAYER_ENTERING_WORLD")
		ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
		ev:SetScript("OnUpdate", recheckReadable)
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		if type(arg1) ~= "string" then return end
		release(arg1)
		noteAdded(arg1)
		local npc = readableNpc[arg1]
		if npc and C_Timer and C_Timer.After then
			-- Polestar draws in its own handler for this event (maybe after
			-- this one): look a moment later so the two never show together.
			local unit = arg1
			C_Timer.After(0.1, function()
				if readableNpc[unit] == npc then update(unit) end
			end)
		else
			update(arg1)
		end
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		if type(arg1) ~= "string" then return end
		secretAtAdd[arg1] = nil
		readableNpc[arg1] = nil
		release(arg1)
	elseif event == "UNIT_QUEST_LOG_CHANGED" then
		if arg1 == "player" then refreshSoon() end
	elseif event == "PLAYER_ENTERING_WORLD" then
		scanPlates()
		refreshSoon()
	else
		refreshSoon()
	end
end)

---------------------------------------------------------------------------
-- /任務怪
---------------------------------------------------------------------------

local function yn(v) if v == nil then return "不知道" end return v and "是" or "否" end

local function test()
	local u = "target"
	if not (UnitExists and UnitExists(u)) then
		say("先點選一隻怪，再打 /任務怪 測")
		return
	end
	local related = C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest
	local okR, r = false, nil
	if type(related) == "function" then okR, r = pcall(related, u) end
	local rText = not okR and "問不到" or issecret(r) and "被藏" or (r and "有關" or "沒關")
	local found, done = instanceQuests()
	say(("編號被藏：%s｜遊戲說：%s｜可以打：%s｜這個副本的任務：%d 個、做完 %d 個"):format(
		yn(guidIsSecret(u)), rText, yn(safeCall(UnitCanAttack, "player", u)), found, done))
	-- The target's own plate decides the mark: its GUID state as it appeared.
	if C_NamePlate and C_NamePlate.GetNamePlates then
		local ok, plates = pcall(C_NamePlate.GetNamePlates)
		if ok and type(plates) == "table" then
			for _, plate in ipairs(plates) do
				local pu = plateUnit(plate)
				if pu and safeCall(UnitIsUnit, pu, u) then
					local want, why, count = wanted(pu)
					say((want and ("名條：有骷髏" .. (count and (" " .. count) or "") .. "（") or "名條：沒骷髏（") .. why .. "）")
					return
				end
			end
		end
	end
	say("這隻現在沒有名條（太遠或名條關著）")
end

SLASH_FOREVERQUESTMARK1 = "/任務怪"
SLASH_FOREVERQUESTMARK2 = "/fqm"
SlashCmdList.FOREVERQUESTMARK = function(msg)
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "測" or msg == "test" then
		test()
		return
	end
	if msg == "野外" or msg == "questie" then
		DB.questie = (DB.questie == false)
		refreshAll()
		say(DB.questie and "野外補 Questie 打開了（Polestar 沒標、Questie 說要打的怪，名條左邊畫骷髏）。"
			or "野外補 Questie 關掉了（只剩副本裡的）。再打一次 /任務怪 野外 打開。")
		return
	end
	DB.enabled = not DB.enabled
	refreshAll()
	say(DB.enabled and "打開了（任務怪名條左邊會有骷髏）。" or "關掉了。再打一次 /任務怪 打開。")
end
