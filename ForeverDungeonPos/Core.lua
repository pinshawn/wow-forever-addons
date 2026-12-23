-- 副本定位（ForeverDungeonPos）：在無限副本手冊的副本地圖上看得到隊友；遊戲 1.60.2 之後，有開 Twinmap 的人也看得到自己。
-- 手冊的檔案一個字都不改；沒裝手冊就什麼都不做。
local ADDON, ns = ...
local Track, Ground, Log, Team = ns.Track, ns.Ground, ns.Log, ns.Team
ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"

local secret = issecretvalue or function() return false end
local db
local here      -- 在副本裡才有：{ map, name, since }
local loading   -- 載入畫面中

local function say(text) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff副本定位|r：" .. text) end
ns.Say = say

local function speed()
    local ok, v = pcall(GetUnitSpeed, "player")
    return ok and ns.Number(v) or nil -- 戰鬥中遊戲可能不說
end

-- 遊戲還給不給「標記畫在哪」（1.60.2 起不給插件）：不給的話手冊自己的定位就沒了
local function markerGone()
    return not (C_Navigation and C_Navigation.GetFrame)
end

-- ===== 告訴手冊「你」在哪（手冊本來就留著的接口：全域 DungeonNavLocator） =====
-- 自動＝手冊自己的定位不能用了才接手；開＝現在就用 Twinmap 的；關＝不告訴
local Nav = { source = ADDON }
ns.Nav = Nav
function Nav.IsRunning()
    if not here or db.mode == "off" or not (db.mode == "on" or markerGone()) then return false end
    return Track.App() ~= nil
end
function Nav.Get()
    local x, y, z, dx, dy = Track.App()
    -- 最後一個「可能差幾碼」不給：Twinmap 看到沒有這個數字就不會拿去用（那是它自己說的，再讀回去會繞圈）
    if x then return x, y, z, math.atan2(dy, dx), 0, speed() or 0 end
end

-- ===== 遊戲到底給插件什麼（寫進紀錄；改版後看這幾行就知道還有沒有別的路） =====
local function answer(ok, ...)
    if not ok then return "報錯" end
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        out[i] = secret(v) and "保密" or type(v) == "number" and ("%.3f"):format(v) or tostring(v)
    end
    return out[1] and table.concat(out, ", ") or "什麼都沒回"
end
local function look()
    local S = markerGone() and rawget(_G, "SuperTrackedFrame")
    if type(S) ~= "table" or not S.GetArrow then return end
    Log.Event("標記的箭頭：" .. answer(pcall(function() return select(4, S:GetArrow():GetPoint(1)) end)))
    Log.Event("標記的圖示：" .. answer(pcall(function() return S:GetIcon():GetCenter() end)))
end
-- 在副本裡點一下小地圖：看遊戲肯不肯說標點在哪（別人實測是 0, 0，也就是不給）
local function clicked()
    local run = here
    if not run then return end
    C_Timer.After(0.6, function()
        if here ~= run then return end
        db.ping = answer(pcall(Minimap.GetPingPosition, Minimap))
        Log.Event("點小地圖，遊戲說標點在：" .. db.ping)
    end)
end

-- ===== 進、出副本 =====
local function leave()
    if not here then return end
    here = nil
    Ground.Rest()
    Team.Leave(GetTime())
    Log.Finish()
end

local function enter(how)
    local on, kind = IsInInstance()
    if not on or (kind ~= "party" and kind ~= "raid") then return end
    local name, _, _, _, _, _, _, map = GetInstanceInfo()
    map = ns.Number(map)
    if not map then return end
    local run = { map = map, name = name, since = GetTime() }
    here = run
    Track.Reset(map)
    Log.Begin(map, name, how)
    C_Timer.After(20, function() if here == run then look() end end)
end

-- ===== 每一格 =====
local f = CreateFrame("Frame")
ns.frame = f
local acc, from = 0, nil
f:SetScript("OnUpdate", function(_, el)
    if not db or loading then return end
    if here then Track.Step(GetTime(), el, speed()) end
    acc = acc + el
    if acc < 0.25 then return end
    acc = 0
    if not IsInGroup() then return Ground.Rest() end
    local now = GetTime()
    if not here then return Team.Tick(now) end
    -- 有隊友在看這個副本的地圖 → 我的手冊沒開也請它在背後算一下（打怪、團隊副本時不跑，省電腦）
    local why
    local asked, slug = Team.Wanted(now, here.map)
    if not asked then Ground.Rest()
    elseif db.back == false then why = 6
    elseif InCombatLockdown() or UnitIsDeadOrGhost("player") then why = 4; Ground.Rest()
    elseif IsInRaid() then why = 7
    else why = Ground.Run(now, here.map, slug) end
    local x, y, z, vx, vy, src, most = Track.Place(now, speed())
    if src ~= from then from = src; Log.Event("我在哪：" .. (src or "不知道")) end
    Team.Tick(now, here.map, x, y, z, vx, vy, most, why)
end)

local on = {}
function on.ADDON_LOADED(name)
    if name ~= ADDON then return end
    f:UnregisterEvent("ADDON_LOADED")
    db = type(ForeverDungeonPosDB) == "table" and ForeverDungeonPosDB or {}
    if db.v ~= 3 then db = { v = 3, mode = db.mode == "off" and "off" or "auto", team = db.team, met = db.met } end -- 0.2 以前記的標點、門都用不到了
    db.runs, ForeverDungeonPosDB, ns.db = db.runs or {}, db, db
end
function on.PLAYER_LOGIN()
    -- 別的插件（Dungeon Maps Navigation）也用這個名字：它在就不搶
    if rawget(_G, "DungeonNavLocator") == nil then _G.DungeonNavLocator = Nav end
    Team.Login()
    pcall(Minimap.HookScript, Minimap, "OnMouseUp", clicked)
end
function on.PLAYER_ENTERING_WORLD(login, reload)
    loading = nil
    leave()
    enter(login and "登入" or reload and "重新載入" or "走進來")
end
function on.PLAYER_LEAVING_WORLD() loading = true end
function on.PLAYER_LOGOUT() Log.Finish() end
on.CHAT_MSG_ADDON, on.GROUP_ROSTER_UPDATE = Team.Hear, Team.Roster

f:SetScript("OnEvent", function(_, event, ...) on[event](...) end)
for event in pairs(on) do f:RegisterEvent(event) end

-- ===== 指令 =====
local function app()
    local t = rawget(_G, "TwinmapForeverDB")
    if type(t) ~= "table" then return "沒裝" end
    local parts = type(t.inbox) == "table" and t.inbox.parts
    local alive = type(parts) == "table" and ns.Number(parts.alive)
    return alive and math.abs(time() - alive) < 180 and "開著" or "有裝，外面那個程式沒開"
end

SLASH_FOREVERDUNGEONPOS1, SLASH_FOREVERDUNGEONPOS2 = "/副本定位", "/fdpos"
SlashCmdList.FOREVERDUNGEONPOS = function(msg)
    msg = strtrim(msg or "")
    if msg == "開" or msg == "on" then db.mode = "on" return say("開：手冊的「你」現在就用 Twinmap 說的（要裝 Twinmap、在隊伍裡）。") end
    if msg == "關" or msg == "off" then db.mode = "off" return say("關：不告訴手冊「你」在哪。隊友照樣看得到。") end
    if msg == "自動" or msg == "auto" then db.mode = "auto" return say("自動：手冊自己的定位不能用的時候才接手。") end
    if msg == "隊友" or msg == "team" then
        if db.team == false then db.team = nil else db.team = false end
        return say(db.team == false and "隊友：關。不說我在哪，也不畫隊友。" or "隊友：開。")
    end
    if msg == "背後" or msg == "back" then
        if db.back == false then db.back = nil else db.back = false; Ground.Rest() end
        return say(db.back == false and "背後定位：關。我的手冊地圖開著的時候，隊友才看得到我。" or "背後定位：開。隊友在看地圖，我的地圖沒開也會告訴他我在哪。")
    end
    say(("%s 版。隊友：%s"):format(ns.VERSION, Team.Status()))
    if here then
        local x, y, z, _, _, src = Track.Place(GetTime(), 0)
        say(("我：在%s，%s。"):format(here.name or "?", x and ("%s說在 %.0f, %.0f，高 %.0f"):format(src, x, y, z)
            or markerGone() and "這版遊戲不讓插件知道位置（要另外開 Twinmap）" or "現在不知道（手冊的副本地圖開著才會算）"))
    end
    say(("手冊的「你」：%s。Twinmap：%s。%s"):format(Nav.IsRunning() and "用 Twinmap 說的" or markerGone() and "沒有" or "手冊自己算",
        app(), db.ping and "小地圖標點：遊戲說 " .. db.ping .. "。" or ""))
    say("指令：|cffffd100/副本定位 隊友|r（開／關）、背後（開／關）、開、關、自動。")
end
