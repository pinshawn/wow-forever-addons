-- 拍賣場掃描 — 我們自己寫的，GPL-3.0
--
-- 0.4 起只留滑鼠提示：
--   1. 無限副本手冊（2.2.1 起）在拍賣行最上面有自己的「掃描行情」按鈕，會跟伺服器要「全場清單」
--      （整個拍賣場的每一筆掛單；遊戲規定 15 分鐘只能要一次）。
--      手冊（或任何插件）要了清單，我們就順便讀同一份，算出每樣東西
--      「有直購價的在賣幾個、一個最低多少錢」存起來。我們自己不去要，不搶那 15 分鐘的名額。
--   2. 滑鼠指到物品時，在遊戲「售價：」那行下面顯示「拍賣：」一個的最低價（一樣靠左，數字對齊）；
--      指著一堆（2 個以上）時後面加「（一個）　這 N 個：整堆的價錢」（跟 0.3.2 一樣）。
-- 0.4 拿掉的：打開拍賣場自動掃、摘要掃描、拍賣場下面的「掃描」分頁、給手冊的 EasyAuctionAPI
--   （手冊 2.2.1 已經不讀別的插件的掃描了）。
-- 不做什麼：不自己跟伺服器要清單、不幫你買、不幫你賣、不自動出價。

local ADDON = ...
local COOLDOWN = 15 * 60          -- 遊戲規定：全場清單 15 分鐘只能要一次 → 15 分鐘內不會有第二份新清單
local FALLBACK = { 30, 60, 120, 180 }   -- 有人要了清單、卻一直沒收到通知時，這幾個秒數再看一次

local DB                          -- 存檔（ForeverAHScanDB），ADDON_LOADED 後才有
local S = { state = "idle" }      -- idle／reading（讀全場清單）
local ahOpen = false

local function now() return time() end
local function say(msg) print("|cff66ccff拍賣場掃描|r：" .. msg) end

-- 哪個市場：伺服器＋陣營（永恆的用戶端有時不給伺服器名稱，那就只分陣營）
local function scopeKey()
	local realm = (GetRealmName and GetRealmName()) or ""
	if realm == "" and GetNormalizedRealmName then realm = GetNormalizedRealmName() or "" end
	local faction = (UnitFactionGroup and UnitFactionGroup("player")) or ""
	return (realm ~= "" and realm or "?") .. "-" .. (faction ~= "" and faction or "?")
end

local function currentScan()
	return DB and DB.scans and DB.scans[scopeKey()] or nil
end

local function ago(t)
	local s = now() - (t or 0)
	if s < 0 then s = 0 end
	if s < 60 then return "剛剛" end
	if s < 3600 then return ("%d 分鐘前"):format(math.floor(s / 60)) end
	if s < 2 * 86400 then return ("%d 小時前"):format(math.floor(s / 3600)) end
	return ("%d 天前"):format(math.floor(s / 86400))
end

local function commas(n)
	n = tostring(math.floor(n or 0))
	local out = n:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- 錢：數字後面直接接金銀銅小圖示，中間不留空白
-- 永恆的用戶端沒有 GetCoinTextureString，自己組
local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0|t"
local function money(c)
	c = math.floor((c or 0) + 0.5)
	local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	if g > 0 then return ("%s%s%02d%s%02d%s"):format(commas(g), GOLD, s, SILVER, cu, COPPER) end
	if s > 0 then return ("%d%s%02d%s"):format(s, SILVER, cu, COPPER) end
	return ("%d%s"):format(cu, COPPER)
end

local function auctionatorLoaded()
	local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
	return f and f("Auctionator") and true or false
end

-- 有沒有裝無限副本手冊的專業模組（它才有「掃描行情」按鈕）
local function hasDFProf()
	if C_AddOns and C_AddOns.GetAddOnInfo then
		local ok, name = pcall(C_AddOns.GetAddOnInfo, "DungeonsForeverProf")
		return ok and name ~= nil
	end
	if GetAddOnInfo then
		local ok, name = pcall(GetAddOnInfo, "DungeonsForeverProf")
		return ok and name ~= nil
	end
	return true
end

local function replicateCount()
	if not (C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems) then return 0 end
	local ok, n = pcall(C_AuctionHouse.GetNumReplicateItems)
	return (ok and type(n) == "number") and n or 0
end

----------------------------------------------------------------------
-- 讀全場清單（別人要的；我們只讀）
----------------------------------------------------------------------
local reader = CreateFrame("Frame")

local function setIdle()
	reader:SetScript("OnUpdate", nil)
	S.state, S.acc = "idle", nil
end

-- items：[物品編號] = { 在賣幾個（只算有直購價的）, 一個最低多少銅 }
local function store(items, count, rows, seenAt)
	DB.scans = DB.scans or {}
	DB.scans[scopeKey()] = { t = seenAt, done = now(), rows = rows, count = count, items = items, method = "full" }
end

local function finishRead()
	reader:SetScript("OnUpdate", nil)
	local rows, total, seenAt = S.rows, S.total, S.seenAt
	local items, count = {}, 0
	for id, a in pairs(S.acc) do
		if a.q > 0 and a.min then items[id] = { a.q, math.floor(a.min + 0.5) } else items[id] = { 0 } end
		count = count + 1
	end
	setIdle()
	if rows == 0 then
		say("這次讀到的清單是空的，沒有更新（滑鼠提示照用上一次的）")
		return
	end
	store(items, count, rows, seenAt)
	local skipped = total - rows
	say(("讀好了：%s 樣東西、%s 筆掛單%s。滑鼠提示的拍賣價更新了。"):format(commas(count), commas(rows),
		skipped > 0 and ("（另有 %s 筆認不出是什麼東西，沒算）"):format(commas(skipped)) or ""))
end

-- 一筆掛單是什麼東西：GetReplicateItemInfo 第 17 個值；物品資料還沒載入時那裡是空的，
-- 改從連結（GetReplicateItemLink）裡拿編號。0.3.2 沒有這一步，剛上線就讀會少很多筆（11/30 06:54 那次）。
local function rowItemID(i, itemID)
	if type(itemID) == "number" and itemID > 0 then return itemID end
	local getLink = C_AuctionHouse.GetReplicateItemLink
	if not getLink then return nil end
	local ok, link = pcall(getLink, i)
	if ok and type(link) == "string" then return tonumber(link:match("item:(%d+)")) end
	return nil
end

local function stepRead()
	local t0 = debugprofilestop and debugprofilestop() or 0
	local get = C_AuctionHouse.GetReplicateItemInfo
	while S.i < S.total do
		local i = S.i
		local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = get(i)
		S.i = i + 1
		itemID = rowItemID(i, itemID)
		if itemID and itemID > 0 and type(count) == "number" and count > 0 then
			S.rows = S.rows + 1
			local a = S.acc[itemID]
			if not a then a = { q = 0 }; S.acc[itemID] = a end
			if type(buyout) == "number" and buyout > 0 then   -- 只能競標的不算「買得到」
				local unit = buyout / count
				a.q = a.q + count
				if not a.min or unit < a.min then a.min = unit end
			end
		end
		if S.i % 250 == 0 and debugprofilestop and debugprofilestop() - t0 > 12 then break end
	end
	if S.i >= S.total then finishRead() end
end

local function startReading()
	S.pendingSince, S.prevCount = nil, nil
	local total = replicateCount()
	if total <= 0 then return end
	S.state, S.total, S.i, S.rows, S.acc, S.seenAt = "reading", total, 0, 0, {}, now()
	DB.lastRead = now()
	reader:SetScript("OnUpdate", stepRead)
end

-- 有人（手冊的「掃描行情」、或別的插件）跟伺服器要了全場清單：記下來，等清單到了就讀。
-- 萬一一直沒收到「清單到了」的通知，30／60／120／180 秒再看一次：清單筆數變了就讀。
local function onRequest()
	if not DB then return end
	local mark = now()
	S.pendingSince, S.prevCount = mark, replicateCount()
	if C_Timer and C_Timer.After then
		for _, sec in ipairs(FALLBACK) do
			C_Timer.After(sec, function()
				if S.pendingSince ~= mark or S.state ~= "idle" or not ahOpen then return end
				local n = replicateCount()
				if n > 0 and n ~= S.prevCount then startReading() end
			end)
		end
	end
end
if C_AuctionHouse and type(C_AuctionHouse.ReplicateItems) == "function" and hooksecurefunc then
	hooksecurefunc(C_AuctionHouse, "ReplicateItems", onRequest)
end

local function statusText()
	local lines = {}
	if S.state == "reading" then
		lines[#lines + 1] = ("正在讀全場清單 %d%%"):format(math.floor(S.i / math.max(1, S.total) * 100))
	end
	local sc = currentScan()
	if sc then
		lines[#lines + 1] = ("上次讀到的價錢：%s（%s 樣東西%s）"):format(ago(sc.t), commas(sc.count or 0),
			sc.method == "full" and ("、" .. commas(sc.rows or 0) .. " 筆掛單") or "，摘要")
	else
		lines[#lines + 1] = "還沒有價錢"
	end
	if hasDFProf() then
		lines[#lines + 1] = "要更新價錢：打開拍賣行，按最上面無限副本手冊的「掃描行情」，我會順便讀"
	else
		lines[#lines + 1] = "沒有裝無限副本手冊：沒有東西去要全場清單，拍賣價不會更新"
	end
	return table.concat(lines, "；")
end

----------------------------------------------------------------------
-- 事件
----------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		ForeverAHScanDB = ForeverAHScanDB or {}
		DB = ForeverAHScanDB
		DB.scans = DB.scans or {}
		if DB.lastRead == nil then
			local last = 0
			for _, sc in pairs(DB.scans) do if type(sc) == "table" and (sc.done or 0) > last then last = sc.done end end
			DB.lastRead = last
		end
		-- 0.3.x 的設定用不到了
		DB.auto, DB.summaryCheck, DB.lastRequest = nil, nil, nil
		if (DB.v or 1) < 2 then
			DB.v = 2
			if C_Timer and C_Timer.After then
				C_Timer.After(8, function()
					say("0.4 起只留滑鼠提示的拍賣價，不自己掃了。要更新價錢：打開拍賣行，按最上面無限副本手冊的「掃描行情」，我會順便讀。")
				end)
			end
		end
	elseif event == "AUCTION_HOUSE_SHOW" then
		ahOpen = true
		pcall(events.RegisterEvent, events, "REPLICATE_ITEM_LIST_UPDATE")
	elseif event == "AUCTION_HOUSE_CLOSED" then
		ahOpen = false
		pcall(events.UnregisterEvent, events, "REPLICATE_ITEM_LIST_UPDATE")
		S.pendingSince, S.prevCount = nil, nil
		if S.state == "reading" then
			setIdle()
			say("拍賣行在讀清單的時候關掉了，這次沒讀完（滑鼠提示照用上一次的）")
		end
	elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
		-- 這個通知同一份清單會來很多次 → 每份只讀一次。
		-- 有人剛要了清單：讀；不知道誰要的、但離上次讀已經 15 分鐘以上（一定是新的一份）：也讀。
		if S.state == "reading" then return end
		if S.pendingSince or now() - (DB.lastRead or 0) >= COOLDOWN then startReading() end
	end
end)

ForeverAHScan = { Status = function() return statusText() end }

----------------------------------------------------------------------
-- 滑鼠提示：跟遊戲的「售價：」同一個樣子（靠左）
----------------------------------------------------------------------
local function tooltipOn()
	if not DB then return false end
	if DB.tooltip == nil then return not auctionatorLoaded() end   -- 預設：沒裝 Auctionator 才顯示
	return DB.tooltip
end

-- 一堆有幾個（0.3.2）：遊戲的「售價：」指著一堆時寫的是整堆加起來，所以先用
-- 那行的整堆售價 ÷ 一個的售價（GetItemInfo 第 11 個值）算出個數，跟遊戲用的是同一個數；
-- 沒有售價的東西，再看滑鼠指的是不是背包格子。都拿不到就當 1 個。
local issecret = issecretvalue or function() return false end
local SELL_LINE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice

local function unitSellPrice(itemID)
	local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not f then return nil end
	local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(f, itemID)
	if ok and type(sell) == "number" and sell > 0 then return sell end
	return nil
end

local function stackFromSellLine(data, itemID)
	if not (SELL_LINE and type(data) == "table" and type(data.lines) == "table") then return nil end
	local unit = unitSellPrice(itemID)
	if not unit then return nil end
	for _, line in ipairs(data.lines) do
		if type(line) == "table" and line.type == SELL_LINE then
			local price = line.price
			if type(price) == "number" and not issecret(price) then
				local n = math.floor(price / unit + 0.5)
				if n >= 1 and n * unit == price then return n end
			end
			return nil
		end
	end
	return nil
end

local function stackFromBagSlot(tt, itemID)
	if not (tt and tt.GetOwner and C_Container and C_Container.GetContainerItemInfo) then return nil end
	local ok, bag, slot = pcall(function()
		local owner = tt:GetOwner()
		if type(owner) ~= "table" or not owner.GetBagID or not owner.GetID then return nil end
		return owner:GetBagID(), owner:GetID()
	end)
	if not ok or type(bag) ~= "number" or type(slot) ~= "number" then return nil end
	local ok2, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if ok2 and type(info) == "table" and info.itemID == itemID and type(info.stackCount) == "number" then
		return info.stackCount
	end
	return nil
end

local function stackCount(tt, data, itemID)
	return stackFromSellLine(data, itemID) or stackFromBagSlot(tt, itemID) or 1
end

local function addLine(tt, itemID, count)
	if not (tt and itemID and tooltipOn()) then return end
	local sc = currentScan()
	if not sc then return end
	local it = sc.items[itemID]
	if it and (it[1] or 0) > 0 then
		-- 跟遊戲的「售價：19●」一樣靠左：「拍賣：」也是兩個字＋冒號，數字會跟售價的數字對齊
		local line = "|cffffd100拍賣：|r" .. money(it[2])
		if count and count >= 2 then
			-- 0.3.2：指著一堆（2 個以上）時，後面加「（一個）　這 N 個：整堆」，跟售價比同樣的數量
			line = line .. "|cff9d9d9d（一個）|r　|cffffd100這 " .. count .. " 個：|r" .. money(it[2] * count)
		end
		tt:AddLine(line, 1, 1, 1)
	else
		tt:AddLine("|cffffd100拍賣：|r沒人在賣", 0.6, 0.6, 0.6)
	end
	tt:Show()
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
		if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
		local id = data and data.id
		if not id and tt.GetItem then
			local _, link = tt:GetItem()
			id = link and tonumber(link:match("item:(%d+)"))
		end
		if id then addLine(tt, id, stackCount(tt, data, id)) end
	end)
elseif GameTooltip and GameTooltip.HookScript then
	GameTooltip:HookScript("OnTooltipSetItem", function(tt)
		local _, link = tt:GetItem()
		local id = link and tonumber(link:match("item:(%d+)"))
		if id then addLine(tt, id, stackFromBagSlot(tt, id) or 1) end
	end)
end


----------------------------------------------------------------------
-- 指令
----------------------------------------------------------------------
SLASH_FOREVERAHSCAN1 = "/拍賣掃描"
SLASH_FOREVERAHSCAN2 = "/ahscan"
SlashCmdList.FOREVERAHSCAN = function(msg)
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "提示" or msg == "tooltip" then
		DB.tooltip = not tooltipOn()
		say("滑鼠提示顯示拍賣場價錢：" .. (DB.tooltip and "開" or "關"))
	elseif msg == "掃" or msg == "scan" or msg == "自動" or msg == "auto" then
		say("0.4 起不自己掃了：打開拍賣行，按最上面無限副本手冊的「掃描行情」，我會順便讀同一份清單。")
	else
		say(statusText())
		say("指令：/拍賣掃描 提示（開關滑鼠提示的價錢）")
	end
end
