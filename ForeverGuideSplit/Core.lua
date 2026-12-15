-- 導路分工（ForeverGuideSplit）：Polestar 和 最短路徑（Shortest Path Forever）同時只讓一個帶路。
-- 有開 Polestar：最短路徑「規劃旅程的按鍵」改 Alt、「放地圖標記就開旅程」關 → 地圖 Shift-點、放標記都交給 Polestar（有地面軌跡）。
-- 沒開 Polestar：換回這個人原本的兩個設定（記在 ForeverGuideSplitDB.saved）。
-- 只在「Polestar 開／沒開」變了的那次登入才動 → 之後玩家自己在最短路徑設定改回 Shift，下次登入也不會被蓋掉。
-- 地面軌跡：第一次看到 Polestar 時打開一次（用 Polestar 自己的 /polestar trail on），外觀先填成 LOOK 那組；之後玩家自己關掉就不再動。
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

-- 地面軌跡的外觀（12/16 他說「調整成我現在的設定，我覺得這樣最好看」：他的 PolestarDB.settings.nav）
-- Polestar 的預設：長度 30、大小 14、流動 0.7、高度 0（Nav/WorldTrail.lua W.DEFAULTS）。
local LOOK = {
    worldTrailLength = 80, worldTrailSize = 28, worldTrailFlow = 1, worldTrailLift = -2.2,
}
local CUSTOM_LOOK = {   -- 外觀選單「自訂」記的那一組（Polestar 自己存的樣子照抄）
    groundLength = 80, intensity = 0.75, groundStyle = "sparkles", groundGap = 1.4, subtlety = 0.35,
    groundFade = 0.5, color = "gold", speed = 1, groundAhead = 4.5, groundWidth = 2.6, size = 28,
}

-- 只填「還是預設（沒存值）」的：朋友自己調過的外觀不蓋掉。要在打開軌跡之前寫，打開時 Polestar 才會照這組畫。
local function applyLook()
    local root = type(PolestarDB) == "table" and PolestarDB.settings
    if type(root) ~= "table" then return false end
    if type(root.nav) ~= "table" then root.nav = {} end
    local nav = root.nav
    for k, v in pairs(LOOK) do
        if nav[k] == nil then nav[k] = v end
    end
    local c = nav.worldTrailCustomLook
    if type(c) ~= "table" or next(c) == nil then
        local copy = {}
        for k, v in pairs(CUSTOM_LOOK) do copy[k] = v end
        nav.worldTrailCustomLook = copy
    end
    return true
end

local function trailOnce()
    if ForeverGuideSplitDB.trailDone then return end
    local fn = polestarSlash()
    if not fn then return end
    ForeverGuideSplitDB.trailDone = true
    pcall(applyLook)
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

-- 戰鬥中藏起地面軌跡（12/16 他：「那個路徑能不能戰鬥中的時候就把它關掉」）。
-- Polestar 沒有這個選項（Polestar_GroundTrail\Render.lua：軌跡照指南的開關、不照戰鬥自動隱藏）。
-- 軌跡畫在 PolestarUIParent 底下一個沒名字的框（Render.lua ensureGround → newOwner：框上有 stars、halos、ribbonBed、ribbonChev）。
-- 戰鬥一開始把那個框調成全透明，戰鬥結束調回來；Polestar 自己不會改那個框的透明度，所以不會打架。不改任何設定、不洗聊天框。
-- 軌跡框是第一次要畫時才做出來的：戰鬥中每秒再找一次。
local hiddenFrame, ticker

local function trailFrame()
    local P = _G.PolestarUIParent
    if not (P and P.GetChildren) then return end
    for _, c in ipairs({ P:GetChildren() }) do
        if type(c.stars) == "table" and type(c.halos) == "table" and type(c.ribbonBed) == "table" and type(c.ribbonChev) == "table" then
            return c
        end
    end
end

local function combatOn()
    local d = ForeverGuideSplitDB or {}
    if d.combatHide == false then return end
    local c = trailFrame()
    if c then
        c:SetAlpha(0)
        hiddenFrame = c
        if ticker then ticker:Cancel(); ticker = nil end
    elseif not ticker and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1, function()
            local c2 = trailFrame()
            if c2 then c2:SetAlpha(0); hiddenFrame = c2; ticker:Cancel(); ticker = nil end
        end)
    end
end

local function combatOff()
    if ticker then ticker:Cancel(); ticker = nil end
    if hiddenFrame then hiddenFrame:SetAlpha(1); hiddenFrame = nil end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
local started = false
f:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_DISABLED" then
        pcall(combatOn)
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        pcall(combatOff)
        return
    end
    if started then return end
    started = true
    C_Timer.After(3, function()
        local ok, err = pcall(run)
        if not ok then say("出錯了，沒有改任何設定：" .. tostring(err)) end
    end)
end)

SLASH_FOREVERGUIDESPLIT1 = "/導路"
SLASH_FOREVERGUIDESPLIT2 = "/guidesplit"
SlashCmdList.FOREVERGUIDESPLIT = function(msg)
    ForeverGuideSplitDB = ForeverGuideSplitDB or {}
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "戰鬥" or msg == "combat" then
        ForeverGuideSplitDB.combatHide = (ForeverGuideSplitDB.combatHide == false)
        say(ForeverGuideSplitDB.combatHide and "戰鬥中藏起地面軌跡：開" or "戰鬥中藏起地面軌跡：關（戰鬥中也照畫）")
        if not ForeverGuideSplitDB.combatHide then pcall(combatOff) end
        return
    end
    local db = spfDB()
    local d = ForeverGuideSplitDB
    say(("戰鬥中藏起地面軌跡：%s（/導路 戰鬥 切換）"):format(d.combatHide == false and "關" or "開"))
    say(("Polestar：%s；最短路徑：%s"):format(loaded("Polestar") and "有開" or "沒開", db and "有開" or "沒開"))
    if db then
        say(("最短路徑 規劃旅程的按鍵＝%s、放地圖標記就開旅程＝%s；導路分工%s"):format(
            value(db.journeyKey), value(db.mapPinRoutes), d.applied and "有讓給 Polestar" or "沒有動它"))
        if d.saved then
            say(("你原本的：按鍵＝%s、放地圖標記＝%s（沒開 Polestar 時會換回來）"):format(value(d.saved.journeyKey), value(d.saved.mapPinRoutes)))
        end
    end
end
