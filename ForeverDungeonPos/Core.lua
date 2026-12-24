-- 副本定位（ForeverDungeonPos）：在無限副本手冊的副本地圖上看得到隊友；改版 1.60.2 以後手冊算不出你在哪，用插旗找（Find.lua）；還可以把遊戲的小地圖疊上去。
-- 手冊的檔案一個字都不改；沒裝手冊就什麼都不做。
local ADDON, ns = ...
local Track, Ground, Log, Team, Walk, Find, Over = ns.Track, ns.Ground, ns.Log, ns.Team, ns.Walk, ns.Find, ns.Over
ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"

local secret = issecretvalue or function() return false end
local db
local here      -- 在副本裡才有：{ map, name, since, door＝剛走進來, spots＝從哪裡找起, looked＝有人看過地圖了, try＝正在「試」 }
local loading   -- 載入畫面中

local function say(text) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff副本定位|r：" .. text) end
ns.Say = say
function ns.Here() return here and here.map end

local function speed()
    local ok, v = pcall(GetUnitSpeed, "player")
    return ok and ns.Number(v) or nil -- 戰鬥中遊戲可能不說
end

-- 遊戲還給不給「標記畫在哪」（1.60.2 起不給插件）：不給的話手冊自己的定位就沒了
local function markerGone()
    return not (C_Navigation and C_Navigation.GetFrame)
end

-- ===== 告訴手冊「你」在哪（手冊本來就留著的接口：全域 DungeonNavLocator） =====
-- 自動＝手冊自己的定位不能用了才接手（先用 Twinmap 說的，沒有就插旗找；遊戲連旗子都不理，才沿路線推）；開＝現在就用 Twinmap 的；關＝不告訴
local Nav = { source = ADDON }
ns.Nav = Nav
local function need() -- 手冊自己算不出你在哪，要我們找
    return here and db.mode ~= "off" and (here.try or markerGone()) and true or false
end
local function pushing() return need() and Find.Dead() end -- 要不要沿路線推
ns.Pushing = pushing

local function where() -- 我們說你在哪：北, 西, 高, 往哪走
    local x, y, z, dx, dy = Track.App()
    if x and (db.mode == "on" or need()) then return x, y, z, dx, dy end
    if not need() then return end
    local still = here.try and here.try.hold
    if still then return still[1], still[2], still[3], 0, 0 end
    x, y, z, dx, dy = Find.At(GetTime())
    if x then return x, y, z, dx, dy end
    if pushing() then return Walk.At() end
end
function Nav.IsRunning() return here ~= nil and db.mode ~= "off" and where() ~= nil end
function Nav.Get()
    local x, y, z, dx, dy = where()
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
local finishTry
local function leave()
    if not here then return end
    finishTry()
    Over.Release()
    Find.Clear()
    Walk.Clear()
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
    local run = { map = map, name = name, since = GetTime(), door = how == "走進來", spots = Walk.Doors(map) }
    if not run.door and db.last and db.last.map == map then table.insert(run.spots, 1, db.last) end -- 重新載入：從剛剛的地方找
    db.last = nil
    here = run
    Track.Reset(map)
    Log.Begin(map, name, how)
    C_Timer.After(20, function() if here == run then look() end end)
end

-- ===== 改版 1.60.2 以後沒開 Twinmap：插旗找（Find.lua）；遊戲不理旗子才沿路線推（Walk.lua） =====
local last = {} -- 手冊的地圖現在開著哪一張：slug, floor, t
function ns.MapOpen() return last.t ~= nil and GetTime() - last.t < 0.5 end
local function slugNow() -- 我在哪一張圖（血色修道院一個副本分四張）
    local df = Ground.Book()
    local ok, s = pcall(df and df.MapCalib and df.MapCalib.CurrentSlug or error)
    if ok and type(s) == "string" and Ground.MapOf(s) == here.map then return s end
    return last.slug and Ground.MapOf(last.slug) == here.map and last.slug or nil
end

-- 「試」：現在就看改版後的樣子。插旗和手冊自己的定位搶同一個標記，不能同時跑：平常插旗，你站著不動的時候換手冊算一次，對答案
local function check(now)
    local try, v = here.try, speed()
    local x, y, z = Find.At(now)
    try.all, try.known = try.all + 1, try.known + ((x or try.hold) and 1 or 0)
    if not try.hold then
        if v ~= 0 or not x then try.still = now return end
        if now - try.still < 1.5 or now - try.t < 12 then return end
        try.hold, try.t = { x, y, z }, now
        Find.Rest()
        Ground.Aside(false)
        Ground.Own(here.map)
        return
    end
    local ox, oy, oz, spread = Ground.Own(here.map)
    local ready = ox and spread < 3 and now - try.t > 1
    if not ready and v == 0 and now - try.t < 6 then return end
    if ready then
        x, y, z = unpack(try.hold)
        try.off[#try.off + 1] = math.sqrt((x - ox) ^ 2 + (y - oy) ^ 2)
        try.rows[#try.rows + 1] = ("%.0f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f"):format(now - here.since, ox, oy, oz or 0, spread, x, y, z)
    end
    try.hold, try.still = nil, now
    Ground.Aside(true)
end
finishTry = function()
    local try = here and here.try
    if not try then return end
    here.try = nil
    Find.Rest()
    Ground.Aside(false)
    table.sort(try.off)
    local n = #try.off
    db.tries = db.tries or {}
    table.insert(db.tries, { map = here.map, at = time(), rows = table.concat(try.rows, ";"), known = try.known, all = try.all, pace = db.pace })
    while #db.tries > 4 do table.remove(db.tries, 1) end
    say(("試改版後：看得到你的時間 %d%%。%s"):format(try.known / math.max(1, try.all) * 100,
        n > 0 and ("跟手冊自己算的比了 %d 次，一半的時候差 %.1f 碼以內、最多差 %.1f 碼。"):format(n, try.off[math.ceil(n / 2)], try.off[n]) or "你沒有站著不動超過兩秒，沒比到差幾碼。"))
end

local hinted
local function guide(now) -- 一秒四次
    if not need() or not Ground.Book() then return end
    if here.try then check(now) end
    here.looked = here.looked or ns.MapOpen() or IsInGroup() and Team.Wanted(now, here.map)
    local x, y, z = Track.App()
    if x then
        Find.Rest()
    elseif here.looked and not (here.try and here.try.hold) then -- 有人看過地圖就一直找到出副本：停下來再找要好幾秒
        Find.Run(now, here.map, here.spots, 0.2)
        x, y, z = Find.At(now)
    end
    -- 沿路線推的也一直跟著：遊戲不理旗子的時候才有得用
    if here.door then
        local slug = slugNow()
        if slug and Walk.Enter(here.map, slug) or now - here.since > 15 then here.door = nil end
    end
    if x then
        local slug = slugNow()
        if slug then here.door = nil; Walk.Follow(here.map, slug, last.slug == slug and last.floor or 1, x, y, z) end
        return
    end
    if pushing() and not hinted and not here.try and ns.MapOpen() then
        hinted = true
        say("這版遊戲不讓插件知道你在哪。地圖上的「你」是照手冊路線往前推的，只是大概；歪了就按地圖右下角那顆「小地圖」鈕，按住拖到亮起來的地板跟走道吻合。")
    end
end

-- ===== 每一格 =====
local f = CreateFrame("Frame")
ns.frame = f
local acc, from = 0, nil
f:SetScript("OnUpdate", function(_, el)
    if not db or loading then return end
    if here then
        local now, v = GetTime(), speed()
        Track.Step(now, el, v)
        Find.Step(now, v)
        if need() then Walk.Step(el, v) end
    end
    acc = acc + el
    if acc < 0.25 then return end
    acc = 0
    if here then guide(GetTime()) end
    if not IsInGroup() then return Ground.Rest() end
    local now = GetTime()
    if not here then return Team.Tick(now) end
    -- 有隊友在看這個副本的地圖 → 我的手冊沒開也請它在背後算一下（打怪、團隊副本時不跑，省電腦）
    local why
    local asked, slug = Team.Wanted(now, here.map)
    if not asked then Ground.Rest()
    elseif need() then why = Find.Dead() and 2 or 3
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
    local build = (select(2, GetBuildInfo()))
    if db.build ~= build then db.build, db.pace, db.world = build, nil, {} end -- 遊戲改版：旗子的事重新試
    Team.Login()
    Over.Straight()
    Over.Login()
    local df = Ground.Book()
    local MP = df and df.MapPlayer
    if type(MP) == "table" and type(MP.Sync) == "function" then
        hooksecurefunc(MP, "Sync", function(view)
            if view.__mpId and view.canvas and view.canvas:IsVisible() then last.slug, last.floor, last.t = view.__mpId, view.__mpFloor, GetTime() end
            Over.Button(view)
            Over.Draw(view)
            Over.Ring(view)
        end)
    end
    pcall(Minimap.HookScript, Minimap, "OnMouseUp", clicked)
end
function on.PLAYER_ENTERING_WORLD(login, reload)
    loading = nil
    leave()
    enter(login and "登入" or reload and "重新載入" or "走進來")
end
function on.PLAYER_LEAVING_WORLD()
    loading = true
    Over.Release()
    Find.Rest() -- 載入畫面之前把旗子放回去
end
function on.PLAYER_LOGOUT()
    if here then finishTry() end
    Find.Rest()
    db.last = Find.Last()
    Over.Release()
    Log.Finish()
end
function on.ENCOUNTER_START(_, name)
    if not here or not pushing() or secret(name) or type(name) ~= "string" then return end
    local slug = slugNow()
    if slug then Walk.Boss(here.map, slug, name) end
end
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
    if msg == "小地圖" or msg == "map" then return Over.Toggle() end
    if msg == "試" or msg == "try" then
        if not here then return say("要在副本裡才能試。") end
        if here.try then return finishTry() end
        if markerGone() then return say("這版遊戲已經是改版後的樣子了，不用試。") end
        local x, y, z = Ground.Own()
        if x then table.insert(here.spots, 1, { x = x, y = y, z = z }) end
        here.try = { t = GetTime(), still = GetTime(), off = {}, rows = {}, known = 0, all = 0 }
        here.looked = true
        Ground.Aside(true)
        return say("試改版後：開。地圖上的「你」現在是插旗找到的（遊戲改版以後就是這樣）。照常打；你站著的時候我會跟手冊自己算的對一下。再打一次 /副本定位 試 就關，會告訴你差幾碼。")
    end
    say(("%s 版。隊友：%s"):format(ns.VERSION, Team.Status()))
    if here then
        local x, y, z, _, _, src = Track.Place(GetTime(), 0)
        say(("我：在%s，%s。"):format(here.name or "?", x and ("%s說在 %.0f, %.0f，高 %.0f"):format(src, x, y, z)
            or pushing() and "這版遊戲不讓插件知道位置（沿路線推的只是大概）" or need() and "還在找" or "現在不知道（手冊的副本地圖開著才會算）"))
    end
    say(("手冊的「你」：%s。Twinmap：%s。%s"):format(Nav.IsRunning() and (Track.App() and "用 Twinmap 說的" or pushing() and "沿路線推的（大概）" or "插旗找到的") or need() and "還在找" or "手冊自己算",
        app(), db.ping and "小地圖標點：遊戲說 " .. db.ping .. "。" or ""))
    say("指令：|cffffd100/副本定位 小地圖|r（疊上去／放回去）、隊友（開／關）、背後（開／關）、試（先看改版後的樣子）、開、關、自動。")
end
