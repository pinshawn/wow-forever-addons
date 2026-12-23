-- 導路分工（ForeverGuideSplit）：Polestar 和 最短路徑（Shortest Path Forever）同時只讓一個帶路。
-- 有開 Polestar：最短路徑「規劃旅程的按鍵」改 Alt、「放地圖標記就開旅程」關 → 地圖 Shift-點、放標記都交給 Polestar（有地面軌跡）。
-- 沒開 Polestar：換回這個人原本的兩個設定（記在 ForeverGuideSplitDB.saved）。
-- 只在「Polestar 開／沒開」變了的那次登入才動 → 之後玩家自己在最短路徑設定改回 Shift，下次登入也不會被蓋掉。
-- 地面軌跡：第一次看到 Polestar 時打開一次（用 Polestar 自己的 /polestar trail on），外觀先填成 LOOK 那組；之後玩家自己關掉就不再動。
-- 遊戲 1.60.2 起插件對不準鏡頭：真的變成那樣的那天，把地面軌跡關一次、改看 Polestar 的箭頭（0.5）。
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

-- 「遊戲標記在畫面哪裡」的函式，1.60.2 測試版收回去只給遊戲自己用（官方文件 InGameNavigationDocumentation.lua 標 SecureOnly，插件讀到 nil）。
-- Polestar 的地面軌跡靠它對準鏡頭；讀不到不會報錯，但只剩腳邊幾顆（12/23 模擬：約 160 顆 → 4～40 顆，一轉鏡頭就變短）。
-- 12/23 他：「不然把星星路徑關掉吧?」→ 現在的 1.60.1 照舊；函式真的不見的那天自動關一次。
-- 玩家自己再打開（/polestar trail on）就不再關；哪天遊戲又給了，把我們關的打開回來。
local function markerGone()
    return not (type(C_Navigation) == "table" and type(C_Navigation.GetFrame) == "function")
end

-- Polestar 的設定（只存跟預設不一樣的：軌跡預設關、箭頭預設開）
local function polestarNav(key)
    local root = type(PolestarDB) == "table" and PolestarDB.settings
    local nav = type(root) == "table" and root.nav
    if type(nav) == "table" then return nav[key] end
end
local function trailIsOn() return polestarNav("worldTrail") == true end

local function trailByClient()
    local d = ForeverGuideSplitDB
    if not markerGone() then
        if d.trailOff ~= nil then
            local ours = d.trailOff
            d.trailOff = nil
            local fn = ours and not trailIsOn() and polestarSlash()
            if fn and pcall(fn, "trail on") then say("遊戲又讓插件對準鏡頭了 → 把之前幫你關掉的地面軌跡打開回來。") end
        end
        trailOnce()
        return
    end
    if d.trailOff ~= nil then return end        -- 這種版本已經處理過一次
    if not trailIsOn() then
        d.trailOff, d.trailDone = false, true   -- 本來就沒開：不用關，也不要再幫忙打開
        return
    end
    if polestarNav("arrow") == false then       -- 他把箭頭關了、只看軌跡：關掉就沒有東西帶路了，先留著
        d.trailOff, d.trailDone = false, true
        say("遊戲這一版不再讓插件知道鏡頭的角度，Polestar 的地面軌跡（金色星星）會只剩腳邊幾顆。你把 Polestar 的箭頭關掉了，所以先不關軌跡；建議到 Polestar 設定 → 指南 → 箭頭與路線 把箭頭打開。")
        return
    end
    local fn = polestarSlash()
    if fn and pcall(fn, "trail off") then
        d.trailOff, d.trailDone = true, true    -- true＝是我們關的
        say("遊戲這一版不再讓插件知道鏡頭的角度，Polestar 的地面軌跡（金色星星）會只剩腳邊幾顆 → 先幫你關掉，改看 Polestar 的箭頭。想看的話打 /polestar trail on，之後不會再幫你關。")
    end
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
    if polestar then trailByClient() end
end

-- 戰鬥中站著打時藏起地面軌跡（12/16 他：「戰鬥中的時候就把它關掉」→ 05:18「移動被怪打 那個路徑就不見了 但我在任務地區打怪的時候
-- 那東西一直出現就很煩」）：戰鬥中「停下來」超過 STILL 秒才藏；一開始移動（邊走邊被打）馬上顯示；離開戰鬥馬上顯示。
-- 移動用 PLAYER_STARTED_MOVING／PLAYER_STOPPED_MOVING 事件判斷：戰鬥中速度、距離這些數字遊戲可能藏起來（Render.lua 182–187），事件照樣收得到。
-- Polestar 沒有這個選項（Polestar_GroundTrail\Render.lua：軌跡照指南的開關、不照戰鬥自動隱藏）。
-- 軌跡畫在 PolestarUIParent 底下一個沒名字的框（Render.lua ensureGround → newOwner：框上有 stars、halos、ribbonBed、ribbonChev）。
-- 藏＝把那個框調成全透明；Polestar 自己不會改那個框的透明度，所以不會打架。不改任何設定、不洗聊天框。
-- 軌跡框是第一次要畫時才做出來的：要藏但還找不到時每秒再找一次。
local STILL = 0.6       -- 戰鬥中停下多久才藏
local MOVE_SHOW = 1.0   -- 戰鬥中要連續走多久才回來（打怪時挪一下位置不會冒出來；0.3 版會一閃一閃，12/16 05:22 他說）
local FADE = 0.25       -- 淡入、淡出要幾秒（不要一下有一下沒有）
local inCombat, moving, movingSince, token = false, false, 0, 0
local target, ticker = 1, nil
local fader = CreateFrame("Frame")
local fadeFrame

local function trailFrame()
    local P = _G.PolestarUIParent
    if not (P and P.GetChildren) then return end
    for _, c in ipairs({ P:GetChildren() }) do
        if type(c.stars) == "table" and type(c.halos) == "table" and type(c.ribbonBed) == "table" and type(c.ribbonChev) == "table" then
            return c
        end
    end
end

local function stopTicker()
    if ticker then ticker:Cancel(); ticker = nil end
end

-- 把軌跡框的透明度慢慢帶到 target（框還沒做出來：要藏的話每秒再找）
local function fadeTo(t)
    target = t
    local c = fadeFrame or trailFrame()
    if not c then
        if t == 0 and not ticker and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(1, function()
                local c2 = trailFrame()
                if c2 then stopTicker(); fadeFrame = c2; fadeTo(target) end
            end)
        end
        return
    end
    stopTicker()
    fadeFrame = c
    fader:SetScript("OnUpdate", function(self, elapsed)
        local a = fadeFrame:GetAlpha() or 1
        local step = (elapsed or 0) / FADE
        if a < target then a = math.min(target, a + step) else a = math.max(target, a - step) end
        fadeFrame:SetAlpha(a)
        if a == target then self:SetScript("OnUpdate", nil) end
    end)
end

local function apply()
    local d = ForeverGuideSplitDB or {}
    if d.combatHide == false or not inCombat then fadeTo(1) return end
    if not moving then fadeTo(0) return end
    local walked = GetTime() - movingSince
    if walked >= MOVE_SHOW - 0.05 then fadeTo(1) return end
    -- 戰鬥中剛開始走：先維持原樣，走滿 MOVE_SHOW 秒再看一次
    C_Timer.After(MOVE_SHOW - walked, function() if moving and inCombat then pcall(apply) end end)
end

local function later(sec)
    token = token + 1
    local mine = token
    C_Timer.After(sec, function()
        if mine == token then pcall(apply) end
    end)
end

local function onEvent(event)
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        -- 一進戰鬥：站著的話等 STILL 秒再藏；在走的話照原樣（還是看得到）
        if not moving then later(STILL) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
        token = token + 1
        apply()
    elseif event == "PLAYER_STARTED_MOVING" then
        moving = true
        movingSince = GetTime()
        if inCombat then later(MOVE_SHOW) end
    elseif event == "PLAYER_STOPPED_MOVING" then
        moving = false
        if inCombat then later(STILL) end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("PLAYER_STARTED_MOVING")
f:RegisterEvent("PLAYER_STOPPED_MOVING")
local started = false
f:SetScript("OnEvent", function(self, event)
    if event ~= "PLAYER_ENTERING_WORLD" then
        pcall(onEvent, event)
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
        say(ForeverGuideSplitDB.combatHide and "戰鬥中站著打時藏起地面軌跡：開（邊走邊打照樣顯示）" or "戰鬥中藏起地面軌跡：關（戰鬥中也照畫）")
        pcall(apply)
        return
    end
    local db = spfDB()
    local d = ForeverGuideSplitDB
    say(("戰鬥中站著打時藏起地面軌跡：%s（/導路 戰鬥 切換）"):format(d.combatHide == false and "關" or "開"))
    if markerGone() then
        say(("這個遊戲版本插件對不準鏡頭：地面軌跡只剩腳邊幾顆（現在：%s；要看打 /polestar trail on）"):format(trailIsOn() and "開" or "關"))
    end
    say(("Polestar：%s；最短路徑：%s"):format(loaded("Polestar") and "有開" or "沒開", db and "有開" or "沒開"))
    if db then
        say(("最短路徑 規劃旅程的按鍵＝%s、放地圖標記就開旅程＝%s；導路分工%s"):format(
            value(db.journeyKey), value(db.mapPinRoutes), d.applied and "有讓給 Polestar" or "沒有動它"))
        if d.saved then
            say(("你原本的：按鍵＝%s、放地圖標記＝%s（沒開 Polestar 時會換回來）"):format(value(d.saved.journeyKey), value(d.saved.mapPinRoutes)))
        end
    end
end
