-- 導路分工（ForeverGuideSplit）：Polestar 和 最短路徑（Shortest Path Forever）同時只讓一個帶路。
-- 有開 Polestar：最短路徑「規劃旅程的按鍵」改 Alt、「放地圖標記就開旅程」關 → 地圖 Shift-點、放標記都交給 Polestar（有地面軌跡）。
-- 沒開 Polestar：換回這個人原本的兩個設定（記在 ForeverGuideSplitDB.saved）。
-- 只在「Polestar 開／沒開」變了的那次登入才動 → 之後玩家自己在最短路徑設定改回 Shift，下次登入也不會被蓋掉。
-- 地面軌跡：第一次看到 Polestar 時打開一次（用 Polestar 自己的 /polestar trail on）；之後玩家自己關掉就不再動。
-- 最短路徑的設定表＝全域 ShortestPathForeverDB（它的 Core.lua：ns.db = ShortestPathForeverDB；按鍵、標記都是用的時候才讀）。

local ADDON = ...
local OUR = { journeyKey = "alt", mapPinRoutes = false }
local KEYS = { "journeyKey", "mapPinRoutes" }

local function say(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff導路分工|r：" .. msg)
end

local function loaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
    return IsAddOnLoaded and IsAddOnLoaded(name)
end

-- Polestar 的 /polestar 指令（它沒有公開的設定接口，用它自己的指令最穩）
local function polestarSlash()
    for key, fn in pairs(SlashCmdList) do
        for i = 1, 9 do
            local s = _G["SLASH_" .. key .. i]
            if not s then break end
            if type(s) == "string" and s:lower() == "/polestar" then return fn end
        end
    end
end

local function spfDB()
    if loaded("ShortestPathForever") and type(ShortestPathForeverDB) == "table" then return ShortestPathForeverDB end
end

local function value(v) return v == nil and "（沒設）" or tostring(v) end

-- 有開 Polestar：記下原本的、改成讓路
local function applyYield(db)
    local saved = {}
    for _, k in ipairs(KEYS) do saved[k] = db[k] end
    ForeverGuideSplitDB.saved = saved
    for _, k in ipairs(KEYS) do db[k] = OUR[k] end
    ForeverGuideSplitDB.applied = true
    say("有開 Polestar → 最短路徑改成 Alt-點地圖才開旅程、放地圖標記不開旅程；Shift-點交給 Polestar。")
end

-- 沒開 Polestar：換回原本的（玩家自己改過的不動）
local function restore(db)
    local saved = ForeverGuideSplitDB.saved or {}
    local back = {}
    for _, k in ipairs(KEYS) do
        if db[k] == OUR[k] then
            if saved[k] == nil then db[k] = nil else db[k] = saved[k] end
            back[#back + 1] = k
        end
    end
    ForeverGuideSplitDB.applied = false
    ForeverGuideSplitDB.saved = nil
    if #back > 0 then say("沒開 Polestar → 最短路徑換回原本的設定（Shift-點、放地圖標記都會開旅程）。") end
end

local function trailOnce()
    if ForeverGuideSplitDB.trailDone then return end
    local fn = polestarSlash()
    if not fn then return end
    ForeverGuideSplitDB.trailDone = true
    local ok = pcall(fn, "trail on")
    if ok then say("第一次幫你打開 Polestar 的地面軌跡（不要的話打 /polestar trail off，之後不會再幫你開）。") end
end

local function run()
    ForeverGuideSplitDB = ForeverGuideSplitDB or {}
    local polestar = loaded("Polestar")
    local db = spfDB()
    if db then
        if polestar and not ForeverGuideSplitDB.applied then
            applyYield(db)
        elseif not polestar and ForeverGuideSplitDB.applied then
            restore(db)
        end
    end
    if polestar then trailOnce() end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    C_Timer.After(3, function()
        local ok, err = pcall(run)
        if not ok then say("出錯了，沒有改任何設定：" .. tostring(err)) end
    end)
end)

SLASH_FOREVERGUIDESPLIT1 = "/導路"
SLASH_FOREVERGUIDESPLIT2 = "/guidesplit"
SlashCmdList.FOREVERGUIDESPLIT = function()
    local db = spfDB()
    local d = ForeverGuideSplitDB or {}
    say(("Polestar：%s；最短路徑：%s"):format(loaded("Polestar") and "有開" or "沒開", db and "有開" or "沒開"))
    if db then
        say(("最短路徑 規劃旅程的按鍵＝%s、放地圖標記就開旅程＝%s；導路分工%s"):format(
            value(db.journeyKey), value(db.mapPinRoutes), d.applied and "有讓給 Polestar" or "沒有動它"))
        if d.saved then
            say(("你原本的：按鍵＝%s、放地圖標記＝%s（沒開 Polestar 時會換回來）"):format(value(d.saved.journeyKey), value(d.saved.mapPinRoutes)))
        end
    end
end
