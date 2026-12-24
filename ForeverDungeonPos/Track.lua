-- 我在哪。遊戲在副本裡不告訴插件，只能跟別人借：
--   1 手冊自己的定位（遊戲 1.60.1 還能用；1.60.2 起遊戲把它靠的東西收回去）
--   2 插旗：在附近插路標，看遊戲說不說「到了」（Flag.lua、Find.lua；1.60.2 以後手冊的不能用了才用）
--   3 Twinmap：另外裝的程式，在遊戲外面看螢幕上的小地圖，認出你在哪，再傳回遊戲（人在隊伍裡它才傳，大約晚一兩秒）
-- 試過、行不通：小地圖的標點。遊戲在副本裡一律說標點在 0, 0，自己點的也一樣（Forever Dungeon Routes 0.5.5 實測）。
local _, ns = ...
local Track = {}
ns.Track = Track

local LATE = 0.6   -- Twinmap 說的是大約幾秒前的位置（0～1.5 秒，往前推太多會衝過頭；0.6 是照手冊路線跑出來誤差最小的）
local AHEAD = 9    -- 照剛剛走的方向最多先往前推幾碼
local LOST = 40    -- 走了這麼多碼它還說同一個地方＝跟丟了
local HOLD = 3     -- 它說不知道了：最後的地方先留幾秒
local sqrt, min, abs = math.sqrt, math.min, math.abs

local map
local fix                 -- Twinmap 最後說的：x, y, z；dx, dy＝往哪走；from＝它看到的那一刻總共走了幾碼；seen＝最後一次還這樣說
local way, steps, noted   -- 進來到現在走了幾碼；最近 4 秒每 0.2 秒記一筆 { 時間, 走了幾碼 }
local before = {}         -- 手冊的定位半秒前說的

function Track.Reset(id)
    map, fix, way, steps, noted, before = id, nil, 0, {}, -9, {}
end

-- Twinmap 傳回遊戲的東西放在它的存檔裡（here＝你在哪；alive＝程式還開著，每分鐘報一次電腦的時間）
local function app()
    local db = rawget(_G, "TwinmapForeverDB")
    local parts = type(db) == "table" and type(db.inbox) == "table" and db.inbox.parts
    if type(parts) ~= "table" then return end
    local h, alive = parts.here, ns.Number(parts.alive)
    if type(h) ~= "table" or ns.Number(h.i) ~= map or alive and abs(time() - alive) > 180 then return end
    local x, y = ns.Number(h.x), ns.Number(h.y)
    if x and y then return x, y, ns.Number(h.l) end
end

local function wayAt(t) -- 那時候總共走了幾碼
    for i = #steps, 1, -1 do if steps[i][1] <= t then return steps[i][2] end end
    return steps[1] and steps[1][2] or way
end

-- 在副本裡每一格叫一次；v＝現在一秒走幾碼（戰鬥中遊戲可能不說）
function Track.Step(now, el, v)
    if not rawget(_G, "TwinmapForeverDB") then return end
    way = way + (v or 0) * el
    if now - noted < 0.2 then return end
    noted = now
    steps[#steps + 1] = { now, way }
    if #steps > 20 then table.remove(steps, 1) end
    local x, y, level = app()
    if not x then
        if fix and now - fix.seen > HOLD then fix = nil end
    elseif fix and fix.x == x and fix.y == y then
        fix.seen = now
    else
        local gone, dx, dy = fix and sqrt((x - fix.x) ^ 2 + (y - fix.y) ^ 2) or 99, 0, 0
        if gone < 2 then dx, dy = fix.dx, fix.dy elseif gone < 60 then dx, dy = (x - fix.x) / gone, (y - fix.y) / gone end
        local old = fix or {}
        local z, miss = ns.Ground.Height(map, x, y, level, old.x, old.y, old.z, old.miss)
        fix = { x = x, y = y, z = z, miss = miss, dx = dx, dy = dy, from = wayAt(now - LATE), seen = now }
    end
end

-- Twinmap 說的，加上之後走的：北, 西, 高, 往哪走（長度 1 的方向）。沒有＝nil
function Track.App()
    if not fix or way - fix.from > LOST then return end
    local on = min(way - fix.from, AHEAD)
    return fix.x + fix.dx * on, fix.y + fix.dy * on, fix.z, fix.dx, fix.dy
end

-- 給隊友的：北, 西, 高, 一秒往北幾碼, 一秒往西幾碼, 哪裡來的, 照這個方向最多推幾秒
function Track.Place(now, v)
    v = v or 0
    local x, y, z, spread = ns.Ground.Truth()
    if x and spread < 8 then
        local ox, oy = before.x or x, before.y or y
        local gone = sqrt((x - ox) ^ 2 + (y - oy) ^ 2)
        if not before.t or now - before.t > 0.6 then before.x, before.y, before.t = x, y, now end
        if v == 0 or gone < 0.7 then return x, y, z, 0, 0, "手冊" end
        return x, y, z, (x - ox) / gone * v, (y - oy) / gone * v, "手冊" -- 方向看剛剛走的，快慢問遊戲
    end
    local dx, dy, pace
    x, y, z, dx, dy = Track.App()
    if x then return x, y, z, dx * v, dy * v, "Twinmap", 0.5 end
    x, y, z, dx, dy, pace = ns.Find.At(now)
    if x then return x, y, z, dx * pace, dy * pace, "插旗" end
end

Track.Reset()
