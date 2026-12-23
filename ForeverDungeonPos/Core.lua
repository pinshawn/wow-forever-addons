-- 副本定位（ForeverDungeonPos）：遊戲 1.60.2 把「標記畫在畫面哪裡」收回去之後，無限副本手冊的副本地圖就不知道你在哪。
-- 小地圖還知道 → 用小地圖的標點反推位置（怎麼算看 Track.lua），再用手冊本來就留著的接口（全域 DungeonNavLocator）告訴它。
-- 手冊的檔案一個字都不改；沒裝手冊就只是在旁邊算。
-- 1.60.1（手冊自己的定位還能用）：預設只在旁邊算、跟手冊的比、記下來，不搶。
local ADDON, ns = ...
local Track, Ping, Ground, Log = ns.Track, ns.Ping, ns.Ground, ns.Log
-- 剛換上新版、遊戲還沒整個重開時，新加的檔可能還讀不到：先當作沒有隊友，其他照常
local Team = ns.Team or setmetatable({ Status = function() return "整個重開遊戲之後才有" end }, { __index = function() return function() end end })
ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
local BUILD = (select(2, GetBuildInfo()))

local db
local here            -- 在副本裡才有：{ map, name, since, how, door, … }
local out = {}        -- 室外最後看到的：x, y, m（大陸）, t；px, py＝標點的位置
local summoned, called -- 按了接受召喚、有人召喚我（還沒按）
local loading          -- 載入畫面中：讀數一半是這邊一半是那邊，不看

local function say(text) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff副本定位|r：" .. text) end
ns.Say = say

local function far(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- 遊戲還給不給「標記畫在哪」（1.60.2 起不給插件）
local function markerGone()
    return not (C_Navigation and C_Navigation.GetFrame)
end

local function wanted()
    if not db or db.mode == "off" then return false end
    return db.mode == "on" or markerGone()
end

local function inside()
    local on, kind = IsInInstance()
    if not on or (kind ~= "party" and kind ~= "raid") then return end
    local name, _, _, _, _, _, _, map = GetInstanceInfo()
    return ns.Number(map), name
end

-- 這版遊戲不准插件自己放標點（試過被擋）→ 改請人自己點一下小地圖，效果一樣
local function mustClick() return db.noDrop == BUILD end
local function ask(where, text)
    if where.asked or not (wanted() or db.tests < 2) then return end
    where.asked = true
    say(text)
end

local function speed()
    local ok, v = pcall(GetUnitSpeed, "player")
    return ok and ns.Number(v) or nil
end

local function me() return UnitGUID("player") or UnitName("player") end

-- ===== 門 =====
-- 記住的（真的走過）優先，再來是公開資料，都沒有就用手冊路線的起點估
local function findDoor(map)
    if summoned and GetTime() - summoned < 60 then return end
    local best, gap
    local fresh = out.x and GetTime() - out.t < 180
    for from, list in pairs({ learned = db.doors[map] or {}, table = ns.Doors[map] or {} }) do
        for _, d in ipairs(list) do
            local g = fresh and d[1] == out.m and far(out.x, out.y, d[2], d[3]) or nil
            if g and g < 150 then
                if from == "learned" then g = g - 40 end
                if not gap or g < gap then best, gap = { x = d[4], y = d[5], z = d[6], src = from, err = 3 }, g end
            end
        end
    end
    if best then return best end
    local only = (db.doors[map] and #db.doors[map] == 1 and db.doors[map][1]) or (ns.Doors[map] and #ns.Doors[map] == 1 and ns.Doors[map][1])
    if only then return { x = only[4], y = only[5], z = only[6], src = "only", err = 5 } end
    local x, y = Ground.RouteDoor(map)
    if x then return { x = x, y = y, src = "route", err = 15 } end
end

-- 這個位置是不是剛好在這個副本的某一個門內（血色修道院四個門擠在一起，門外看不準是哪一個）
local function atDoor(map, x, y)
    for _, list in ipairs({ db.doors[map] or {}, ns.Doors[map] or {} }) do
        for _, d in ipairs(list) do if far(x, y, d[4], d[5]) < 20 then return true end end
    end
end

local function learnDoor(map, x, y, z)
    if not (out.x and out.m) then return end
    local list = db.doors[map] or {}
    db.doors[map] = list
    for _, d in ipairs(list) do
        if d[1] == out.m and far(d[2], d[3], out.x, out.y) < 40 then
            local n = math.min(d[7] or 1, 9)
            d[4], d[5], d[6], d[7] = (d[4] * n + x) / (n + 1), (d[5] * n + y) / (n + 1), z or d[6], n + 1
            return
        end
    end
    list[#list + 1] = { out.m, math.floor(out.x + 0.5), math.floor(out.y + 0.5), x, y, z, 1 }
end

-- ===== 進副本：先弄清楚這一刻在哪 =====
local function dropHere(now)
    if mustClick() then return ask(here, "在小地圖上隨便點一下，我才算得出你在哪。") end
    -- 放了都讀不到 → 3 次就停；讀得到、只是會不見 → 可以多放幾次（在隊伍裡少一點，隊友會看到）
    local most = not here.read and 3 or IsInGroup() and 5 or 30
    if here.tries >= most or now - (here.dropAt or 0) < 2 or UnitIsDeadOrGhost("player") then return end
    if here.px and not here.dropped and here.tries == 0 and not Track.px then db.keep = false end -- 帶進來的不見了：這版進門會清掉
    here.tries, here.dropAt, here.dropped = here.tries + 1, now, true
    Log.Event("放標點 " .. here.tries .. (Ping.Drop() and "" or "（沒放成）"))
end

local function anchor(now)
    local l = Track.last
    if not l then
        -- 讀不到標點：可能還沒有標點、或進門被清掉了 → 在腳邊放一個。
        -- 還站著不動就多等一下（帶進來的標點可能晚一點才讀得到）；一開始走就馬上放，不然不知道走了多少。
        local v = speed()
        local since = now - here.since
        if since > (db.keep == false and 0.1 or (v == 0 and 1.5 or 0.1)) then dropHere(now) end
        return
    end
    here.first = here.first or now - here.since -- 進來多久才第一次讀到標點
    -- 重新載入、在副本裡登入：接上次記的
    if here.how ~= "walk" then
        local s = db.last and db.last[me()]
        if s and s.map == here.map and time() - s.t < 6 * 3600 then
            local x, y = s.px and s.px - l.dx, s.py and s.py - l.dy
            if x and far(x, y, s.x, s.y) < 30 then
                Track.Anchor(x, y, s.z, "reload", s.err)
            else
                Track.AnchorStart(s.x, s.y, s.z, "saved", (s.err or 3) + 3)
            end
            Log.Event("接上次的位置（" .. Track.src .. "）")
            return
        end
        if not here.told and now - here.since > 8 and wanted() then
            here.told = true
            say("不知道你在副本的哪裡。打 |cffffd100/副本定位 這裡|r，再到手冊的副本地圖上點你站的地方。")
        end
        return
    end
    local d = here.door
    local dx, dy = d and d.x + Track.rx, d and d.y + Track.ry
    local rough = not d or d.src == "route"   -- 路線起點不可靠（有的差一百多碼）：不能拿來否定帶進來的標點
    local near = 80
    -- 從外面帶進來的標點（最準：不用知道門在哪）
    if here.px and not here.dropped and (Track.jumps == 0 or now - here.since < 3) then
        local x, y = here.px - l.dx, here.py - l.dy
        local gap = d and far(x, y, dx, dy)
        if (not rough and gap < near) or (rough and Ground.Stands(x, y)) or atDoor(here.map, x, y) then
            Track.Anchor(x, y, d and d.z, "carry", 1)
            Log.Event(("帶進來的標點可以用（離門 %s 碼）"):format(gap and ("%.1f"):format(gap) or "?"))
            here.doorAt = { x - Track.rx, y - Track.ry }
            db.keep = true
            return
        end
        if now - here.since < 1 then return end -- 剛載完，讀數可能還是門外的
        if not here.odd then
            here.odd = true
            Log.Event(("帶進來的標點對不上（%.0f, %.0f；離門 %s 碼）"):format(x, y, gap and ("%.0f"):format(gap) or "?"))
        end
    end
    -- 沒放過標點的時候，遊戲可能把「世界的 0,0」當標點：那也是一個知道位置的點
    -- （只看剛進來那一下：之後才出現的標點是人點的，不是遊戲給的）
    if not here.dropped and not here.asked and Track.jumps == 0 and here.first < 1
        and ((not rough and far(-l.dx, -l.dy, dx, dy) < 15) or (rough and Ground.Stands(-l.dx, -l.dy))) then
        Track.Anchor(-l.dx, -l.dy, d and d.z, "origin", 1)
        Log.Event("標點＝世界原點")
        return
    end
    local blindly = here.dark or 0 -- 還沒有標點的時候已經走了幾碼（走太遠就不能當作還在門口）
    if d and not Track.wrong and blindly < 15 then
        Track.AnchorStart(d.x, d.y, d.z, d.src, d.err + blindly)
        Log.Event(("從門開始算（%s）%.0f, %.0f；之前走了 %.0f 碼"):format(d.src, d.x, d.y, blindly))
        return
    end
    -- 手冊自己的定位還在（1.60.1）：先跟它借
    local x, y, z, spread = Ground.Truth()
    if x and spread < 6 then
        Track.Anchor(x, y, z, "book", 5)
        Log.Event(("跟手冊的定位借 %.0f, %.0f"):format(x, y))
        return
    end
    if not here.told and now - here.since > 8 and wanted() then
        here.told = true
        say("不知道你在副本的哪裡。打 |cffffd100/副本定位 這裡|r，再到手冊的副本地圖上點你站的地方。")
    end
end

local function enter(map, name, how)
    Track.Reset(map)
    here = { map = map, name = name, how = how, since = GetTime(), tries = 0, px = out.px, py = out.py }
    here.door = how == "walk" and findDoor(map) or nil
    Team.count = {}
    Log.Begin(map, name, how)
    Log.Event(("門外 %s,%s@%s 標點 %s,%s 軸 %s 門 %s"):format(tostring(out.x and math.floor(out.x)), tostring(out.y and math.floor(out.y)),
        tostring(out.m), tostring(out.px and math.floor(out.px)), tostring(out.py and math.floor(out.py)), tostring(Ping.fit.state),
        here.door and here.door.src or "沒有"))
    Track.Step(GetTime(), 0, speed())
    Log.Event("剛進來：" .. Ping.Describe())
end

local function leave()
    if not here then return end
    local was = here
    local ok, r = pcall(Log.Finish)
    here = nil
    Team.Leave(GetTime())
    if not ok or not r then return end
    -- 走進來那一刻真的在哪（帶進來的標點算的，或跟手冊的定位比出來的）→ 記住這個門
    if was.how == "walk" and was.doorAt then
        learnDoor(was.map, was.doorAt[1], was.doorAt[2], was.door and was.door.z or nil)
    elseif was.how == "walk" and r.door and r.door[3] >= 30 and r.door[3] > 0.6 * r.door[4] then
        learnDoor(was.map, r.door[1], r.door[2], was.door and was.door.z or nil)
    end
    if db.tests < 2 and (r.walk or 0) > 60 then
        if r.ratio and r.ratio > 0.8 and r.ratio < 1.25 then
            db.tests = db.tests + 1
            say(("這趟走了 %d 碼，標點算出 %d 碼。%s"):format(r.walk, r.seen,
                r.n and ("跟手冊原本的定位比了 %d 次，一半差不到 %.1f 碼。"):format(r.n, r.med) or ""))
        end
    end
end

-- 每半秒：看讀數會不會跟著人動
local function cannot(why)
    if here.bad then return end
    here.bad = true
    Log.Event(why)
    if db.tests < 2 then say("這版遊戲在副本裡不給標點的距離，算不出位置（已經記下來）。") end
end
local function health(now)
    local walk, seen = Track.walk, Track.seen
    if not here.read and (here.dark or 0) > 25 and not (mustClick() and Track.why == "沒有標點") then return cannot(("走了 25 碼都讀不到標點（%s）"):format(tostring(Track.why))) end
    if walk < 20 then return end
    if Ping.Settings() and Ping.fit.state == "bad" then -- 小地圖會轉、又沒辦法叫它不轉：方向是亂的
        if not here.bad then here.bad = true; Log.Event("小地圖會轉，方向對不起來") end
        return
    end
    local ratio = seen / walk
    if ratio < 0.3 then
        cannot(("讀數不會動（走 %.0f 碼、標點只動 %.0f 碼）"):format(walk, seen))
    elseif here.bad ~= nil or not here.good then
        here.bad, here.good = nil, true
        Log.Event(("讀得到：走 %.0f 碼、標點算出 %.0f 碼"):format(walk, seen))
        if db.tests < 2 then
            say(("在副本裡讀得到標點 ✓（走了 %d 碼、算出 %d 碼）。"):format(walk, seen))
        end
    end
end

-- ===== 室外：遊戲會給座標 → 記住標點在哪、順便校正方向 =====
local dropped, dropTries, landed = 0, 0, 0   -- 上次放標點、這張地圖放過幾次、什麼時候到這張地圖
local gates
local function nearDoor(m, x, y)
    if not gates then -- 永恆新副本的門外只知道在哪張地圖的幾分之幾 → 問遊戲換成碼
        gates = {}
        for _, g in ipairs(ns.Gates) do
            local ok, land, pos = pcall(C_Map.GetWorldPosFromMapPos, g[2], CreateVector2D(g[3], g[4]))
            if ok and land and pos then gates[#gates + 1] = { land, pos.x, pos.y } end
        end
        for _, list in pairs(ns.Doors) do for _, d in ipairs(list) do gates[#gates + 1] = d end end
    end
    for _, d in ipairs(gates) do if d[1] == m and #d >= 3 and d[3] and far(x, y, d[2], d[3]) < 120 then return true end end
end
local function outdoors(now)
    local ok, x, y, _, m = pcall(UnitPosition, "player")
    x, y, m = ok and ns.Number(x), ok and ns.Number(y), ok and ns.Number(m)
    if not x or not y then return end
    out.x, out.y, out.m, out.t = x, y, m, now
    local dx, dy, r, gx, gy = Ping.Read()
    if dx and not (gx == 0 and gy == 0) then
        local got = Ping.Calibrate(x, y, gx, gy, r)
        if got then
            db.axes = { state = got, a = Ping.axes.a, b = Ping.axes.b, c = Ping.axes.c, d = Ping.axes.d, build = (select(2, GetBuildInfo())) }
        end
        out.px, out.py = x + dx, y + dy
        return
    end
    out.px, out.py = nil, nil
    if now - landed < 3 or dropTries >= 3 or now - dropped < 30 or InCombatLockdown() or UnitIsDeadOrGhost("player") then return end
    -- 在隊伍裡放標點隊友會看到 → 快到副本門口、或有人要把我召喚走，才放
    local soon = called and now - called < 120
    if (IsInGroup() or mustClick()) and not soon and not nearDoor(m, x, y) then return end
    if mustClick() then return ask(out, "快進副本了：先在小地圖上隨便點一下，進去才算得出你在哪。") end
    dropped, dropTries = now, dropTries + 1
    Ping.Drop()
end

-- ===== 告訴隊友 =====
-- 我在哪、往哪走：標點算得準就用它；不然遊戲還沒改版時用手冊自己的定位（手冊的地圖開著才有）
local before = {}
local function place(now)
    local mine = Track.px and Track.x and not here.bad and now - Track.t < 3
    if not mine or Track.err > 8 then
        local x, y, z, spread = Ground.Truth()
        if x and spread < 8 then
            local ox, oy, v = before.x or x, before.y or y, speed() or 0
            local gone = far(x, y, ox, oy)
            if not before.t or now - before.t > 0.6 then before.x, before.y, before.t = x, y, now end
            if v == 0 or gone < 0.7 then return x, y, z, 0, 0 end
            return x, y, z, (x - ox) / gone * v, (y - oy) / gone * v -- 方向看剛剛走的，快慢問遊戲
        end
    end
    if mine then return Track.x, Track.y, Track.z, Track.vx, Track.vy end
end

-- 小地圖上出現新的標點（不是這個插件自己放的）→ 手冊的地圖上也畫出來
local clicked
Track.OnMark = function(x, y)
    local now = GetTime()
    if here and now - (Ping.at or -9) > 2 then Team.Mark(now, here.map, x, y, Track.z or 0, now - (clicked or -9) < 1.5) end
end

-- ===== 告訴手冊 =====
local Nav = { source = ADDON }
ns.Nav = Nav
local function blind(now) -- 戰鬥中讀數被遮住：人大概還在附近，先停在最後的地方
    return Track.why == "保密" and Track.t and now - Track.t < 180
end
function Nav.IsRunning()
    if not here or not wanted() or not Track.px or here.bad or not Track.t then return false end
    local now = GetTime()
    return now - Track.t < 3 or blind(now) or false
end
function Nav.Get()
    if not Track.x or not Track.t then return end
    local now = GetTime()
    return Track.x, Track.y, Track.z or 0, Track.yaw, blind(now) and 0 or now - Track.t, speed() or 0, Track.err or 5
end

-- ===== 事件 =====
local f = CreateFrame("Frame")
ns.frame = f
local acc, tacc = 0, 0
f:SetScript("OnUpdate", function(_, el)
    if not db or loading then return end
    local now = GetTime()
    if here then
        local v = speed()
        if Track.Step(now, el, v) then
            here.read = true
        elseif not here.read and Track.why ~= "保密" then
            here.dark = (here.dark or 0) + (v or 0) * el -- 一直讀不到、人已經走了幾碼
        end
        if not Track.px then anchor(now)
        elseif Track.zeros > 2 then dropHere(now) end -- 走到一半標點不見了：再放一個，從現在的位置接下去
        tacc = tacc + el
        if tacc >= 0.25 then
            tacc = 0
            if IsInGroup() then Team.Tick(now, here.map, place(now)) end
        end
        acc = acc + el
        if acc >= 0.5 then
            acc = 0
            Log.Sample(now, v)
            health(now)
            -- 讀得到／讀不到變了就記一筆；進來 3 秒、30 秒各再看一次遊戲原本回什麼
            local why, n = Track.why or "讀得到", here.looks or 0
            if why ~= here.why then here.why = why; Log.Event(why .. "：" .. Ping.Describe()) end
            if (n == 0 and now - here.since > 3) or (n == 1 and now - here.since > 30) then
                here.looks = n + 1
                Log.Event("再看：" .. Ping.Describe())
            end
        end
    else
        acc = acc + el
        if acc >= 0.25 then
            acc = 0
            outdoors(now)
        end
    end
end)

local on = {}
function on.ADDON_LOADED(name)
    if name ~= ADDON then return end
    f:UnregisterEvent("ADDON_LOADED")
    if type(ForeverDungeonPosDB) ~= "table" then ForeverDungeonPosDB = {} end
    db = ForeverDungeonPosDB
    db.doors, db.last, db.runs = db.doors or {}, db.last or {}, db.runs or {}
    db.tests = db.tests or 2 -- 前兩趟在聊天框報告讀不讀得到（只有幫忙試的人是 0；一般人直接安靜）
    db.mode = db.mode or "auto"
    ns.db = db
    if db.axes and db.axes.state == "fit" and db.axes.a then Ping.axes = db.axes end
end
function on.PLAYER_LOGIN()
    -- 別的插件（Dungeon Maps Navigation）也用這個名字：它在就不搶
    if rawget(_G, "DungeonNavLocator") == nil then _G.DungeonNavLocator = Nav end
    Team.Login()
    pcall(Minimap.HookScript, Minimap, "OnMouseUp", function() clicked = GetTime() end)
end
function on.PLAYER_ENTERING_WORLD(login, reload)
    loading = nil
    dropTries, landed = 0, GetTime()
    Ping.Settings()
    leave()
    local map, name = inside()
    if map then enter(map, name, login and "login" or reload and "reload" or "walk") end
end
function on.PLAYER_LEAVING_WORLD()
    loading = true
    Log.Event("載入畫面")
end
function on.PLAYER_LOGOUT()
    if here and Track.px then
        db.last[me()] = { map = here.map, x = Track.x, y = Track.y, z = Track.z, px = Track.px, py = Track.py, err = Track.err, t = time() }
    end
    if here then pcall(Log.Finish) end
end
function on.CVAR_UPDATE(name)
    if type(name) == "string" and name:lower() == "rotateminimap" then Ping.Settings() end
end
function on.CONFIRM_SUMMON() -- 有人要把我召喚走：還沒標點的話馬上放一個，帶過去
    called, dropped, dropTries = GetTime(), -99, 0
    if here then Log.Event("有人召喚") end
end
-- 遊戲不准插件自己放標點：記住這一版，不再試（不然每次都跳「插件被擋」的視窗）
local function refused(who, what)
    if who ~= ADDON then return end
    Log.Event("被遊戲擋下：" .. tostring(what))
    if mustClick() or GetTime() - (Ping.at or -9) > 0.5 then return end
    db.noDrop = BUILD
    say("這版遊戲不讓插件自己放標點。進副本前，自己在小地圖上隨便點一下就好，其他一樣。")
end
on.ADDON_ACTION_BLOCKED, on.ADDON_ACTION_FORBIDDEN = refused, refused
on.CHAT_MSG_ADDON, on.GROUP_ROSTER_UPDATE = Team.Hear, Team.Roster
function on.PLAYER_ALIVE() Track.Moved(GetTime()); Log.Event("活過來") end
function on.PLAYER_UNGHOST() Track.Moved(GetTime()) end
function on.PLAYER_DEAD() Log.Event("死了") end
function on.PLAYER_FARSIGHT_FOCUS_CHANGED() Log.Event("換視野") end
function on.MINIMAP_UPDATE_ZOOM() Log.Event("小地圖縮放") end
function on.UNIT_SPELLCAST_SUCCEEDED() Track.Cast(GetTime()) end

f:SetScript("OnEvent", function(_, event, ...) on[event](...) end)
for event in pairs(on) do
    if event == "UNIT_SPELLCAST_SUCCEEDED" then f:RegisterUnitEvent(event, "player") else pcall(f.RegisterEvent, f, event) end
end
if C_SummonInfo and C_SummonInfo.ConfirmSummon then
    hooksecurefunc(C_SummonInfo, "ConfirmSummon", function() summoned = GetTime(); Track.Moved(GetTime()) end)
end
if AcceptResurrect then hooksecurefunc("AcceptResurrect", function() Track.Moved(GetTime()) end) end

-- ===== 指令 =====
-- 在手冊的地圖上點「我在這」
local function pick()
    local df = Ground.Book()
    local MP = df and df.MapPlayer
    local v = MP and MP.ActiveView and MP.ActiveView()
    if not here then return say("要在副本裡才用得到。") end
    if not Track.last then return say("現在讀不到小地圖的標點（" .. tostring(Track.why) .. "），先在小地圖上點一下。") end
    if not v or not v.canvas then return say("先把手冊的副本地圖打開，再打一次。") end
    local b = ns.picker or CreateFrame("Button")
    ns.picker = b
    b:SetParent(v.canvas)
    b:ClearAllPoints()
    b:SetAllPoints(v.canvas)
    b:SetFrameLevel(v.canvas:GetFrameLevel() + 60)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        self:Hide()
        if button == "RightButton" then return say("取消。") end
        local cx, cy = GetCursorPosition()
        local s = self:GetEffectiveScale()
        cx, cy = ns.Number(cx), ns.Number(cy)
        local left, top, w, h = self:GetLeft(), self:GetTop(), self:GetWidth(), self:GetHeight()
        if not (cx and cy and left and top and w > 0 and h > 0) then return say("點不到，再試一次。") end
        local x, y = Ground.FromPicture(v.__mpId, v.__mpFloor, (cx / s - left) / w, (top - cy / s) / h)
        if not x then return say("這張圖手冊沒有對過座標，換一張（另一層）再試。") end
        Track.Anchor(x, y, nil, "manual", 8)
        Log.Event(("手動點 %.0f, %.0f"):format(x, y))
        say("好，從這裡開始算。")
    end)
    b:Show()
    say("在手冊的副本地圖上點你站的地方（右鍵取消）。")
end

local SRC = { carry = "從外面帶進來的標點", book = "手冊自己的定位", table = "門口（公開資料）", learned = "門口（走過記住的）", only = "門口（這個副本只有一個門）",
    route = "手冊路線的起點（差個十幾碼）", saved = "上次登出的地方", reload = "重新載入前的", manual = "你自己點的", origin = "世界原點" }
SLASH_FOREVERDUNGEONPOS1, SLASH_FOREVERDUNGEONPOS2 = "/副本定位", "/fdpos"
SlashCmdList.FOREVERDUNGEONPOS = function(msg)
    msg = strtrim(msg or "")
    if msg == "這裡" or msg == "here" then return pick() end
    if msg == "開" or msg == "on" then db.mode = "on" return say("開：手冊的地圖用標點算的位置（遊戲還沒改版也用）。") end
    if msg == "關" or msg == "off" then db.mode = "off" return say("關：不告訴手冊位置。") end
    if msg == "自動" or msg == "auto" then db.mode = "auto" return say("自動：手冊自己的定位不能用的時候才接手。") end
    if msg == "隊友" or msg == "team" then
        db.team = db.team == false and nil or false
        return say(db.team == false and "隊友：關。不說我在哪，也不畫隊友。" or "隊友：開。隊友也裝「副本定位」，副本地圖上就看得到他。")
    end
    if msg == "紀錄" or msg == "log" then db.detail = not db.detail or nil return say(db.detail and "每一趟都記詳細的。" or "不記詳細的了。") end
    say(("%s 版，%s；現在%s。"):format(ns.VERSION,
        db.mode == "on" and "一直開" or db.mode == "off" and "關" or "自動（手冊自己的定位不能用才接手）",
        Nav.IsRunning() and "手冊用的是我算的" or "沒有接手"))
    if not here then
        say(("在室外：小地圖標點%s，方向%s。"):format(out.px and "讀得到" or "還沒有", Ping.fit.state == "ok" and "對過了" or Ping.fit.state == "fit" and "自己校正過" or
            Ping.fit.state == "bad" and "對不起來" or "還沒對（走一段路就好）"))
    elseif Track.px then
        say(("在%s：%.0f, %.0f，高 %.0f；起點＝%s；走 %d 碼、標點算出 %d 碼。"):format(here.name or "?", Track.x, Track.y, Track.z or 0,
            SRC[Track.src] or Track.src, Track.walk, Track.seen))
    else
        say(("在%s：還不知道位置（%s）。"):format(here.name or "?", Track.why or "沒有起點"))
    end
    say("隊友：" .. Team.Status())
    say("指令：|cffffd100/副本定位 這裡|r（自己點位置）、隊友（開／關）、開、關、自動。")
end
