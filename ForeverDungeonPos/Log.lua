-- 紀錄：每進一次副本記一份（最多 8 份）。存在 WTF\...\SavedVariables\ForeverDungeonPos.lua，給寫插件的人對答案用。
-- 還在試的時候（前兩趟，或打過「/副本定位 紀錄」）每半秒多記一筆：時間|標點右|標點上|半徑|算出來的北|西|高|手冊定位的北|西|高|它說的誤差|速度
local _, ns = ...
local Log = {}
ns.Log = Log

local MOST, RUNS, EVENTS = 2500, 8, 300
local run, wroteAt, wroteX, wroteY

local function f1(v) return v and ("%.1f"):format(v) or "" end

function Log.Begin(map, name, how)
    local db = ForeverDungeonPosDB
    db.runs = db.runs or {}
    run = { map = map, name = name, how = how, at = time(), t0 = GetTime(), build = (select(2, GetBuildInfo())),
        v = ns.VERSION, s = {}, e = {}, gaps = {}, dx = {}, dy = {} }
    table.insert(db.runs, run)
    while #db.runs > RUNS do table.remove(db.runs, 1) end
    wroteAt, wroteX, wroteY = nil, nil, nil
    return run
end

function Log.Run() return run end

function Log.Event(text)
    if run and #run.e < EVENTS then
        run.e[#run.e + 1] = ("%.1f %s"):format(GetTime() - run.t0, text)
    end
end

-- 半秒叫一次
function Log.Sample(now, speed)
    if not run then return end
    local T = ns.Track
    local tx, ty, tz, ts = ns.Ground.Truth()
    if tx and T.x and not T.wait then
        local d = math.sqrt((T.x - tx) ^ 2 + (T.y - ty) ^ 2)
        if #run.gaps < 4000 then run.gaps[#run.gaps + 1] = math.floor(d * 10 + 0.5) / 10 end
    end
    -- 手冊說的位置 − 進來到現在走的 ＝ 進門那一刻在哪（拿來記住門）
    if tx and T.last and not T.wait and #run.dx < 4000 then
        run.dx[#run.dx + 1], run.dy[#run.dy + 1] = tx - T.rx, ty - T.ry
    end
    local l = T.last
    if not l or #run.s >= MOST or (ForeverDungeonPosDB.tests >= 2 and not ForeverDungeonPosDB.detail) then return end
    if wroteAt and now - wroteAt < 10 and wroteX and (l.dx - wroteX) ^ 2 + (l.dy - wroteY) ^ 2 < 2.25 then return end
    wroteAt, wroteX, wroteY = now, l.dx, l.dy
    local x, y, r = ns.Ping.Raw()
    run.s[#run.s + 1] = table.concat({ f1(now - run.t0), x and ("%.5f"):format(x) or tostring(y), x and ("%.5f"):format(y) or "",
        f1(r), f1(T.x), f1(T.y), f1(T.z), f1(tx), f1(ty), f1(tz), f1(ts), speed and f1(speed) or "" }, "|")
end

local function middle(list)
    if #list == 0 then return end
    local c = {}
    for i, v in ipairs(list) do c[i] = v end
    table.sort(c)
    return c[math.ceil(#c / 2)], c[math.ceil(#c * 0.95)], #c
end

-- 出副本：整理成幾個數字
function Log.Finish()
    if not run then return end
    local T, r = ns.Track, run
    run = nil
    r.min = math.floor((GetTime() - r.t0) / 6) / 10
    r.t0 = nil
    r.src, r.err, r.jumps, r.why = T.src, T.err, T.jumps, T.why
    r.walk, r.seen, r.ratio = math.floor(T.walk or 0), math.floor(T.seen or 0), T.Ratio()
    r.med, r.p95, r.n = middle(r.gaps)
    local x, _, n = middle(r.dx)
    local y = middle(r.dy)
    if x and n >= 30 then
        local near = 0
        for i = 1, n do if math.abs(r.dx[i] - x) < 8 and math.abs(r.dy[i] - y) < 8 then near = near + 1 end end
        r.door = { math.floor(x * 10 + 0.5) / 10, math.floor(y * 10 + 0.5) / 10, near, n } -- 近的幾次／全部幾次
    end
    r.gaps, r.dx, r.dy = nil, nil, nil
    r.team = ns.Team and next(ns.Team.count) and ns.Team.count or nil -- 隊友：說了幾則、聽到幾則、被擋幾次、鎖住幾秒
    return r
end
