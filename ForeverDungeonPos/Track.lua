-- 用標點推出自己在副本的哪裡。
-- 標點釘在世界上不動 → 「我的位置 ＝ 標點的位置 − 標點離我多遠」。標點的位置只要知道一次，之後每一格都算得出來，不會越走越偏。
-- 這支只管算：什麼時候進副本、門在哪、要不要給手冊看，在 Core.lua。
local _, ns = ...
local Track = {}
ns.Track = Track

local RUN = 7            -- 跑步一秒 7 碼
local WAIT = 0.6         -- 讀數突然跳很遠：等這麼久看是誰的原因再決定
local OLD = 6            -- 記得前幾個標點的位置
local sqrt, max, abs = math.sqrt, math.max, math.abs

local function far(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
local off = { bad = 0, n = 0 }

function Track.Reset(map)
    Track.map = map
    Track.px, Track.py, Track.src, Track.err = nil, nil, nil, nil  -- 標點的位置、怎麼知道的、可能差幾碼
    Track.x, Track.y, Track.z, Track.t, Track.yaw = nil, nil, nil, nil, nil
    Track.last, Track.wait, Track.doubt = nil, nil, nil
    Track.rx, Track.ry = 0, 0                  -- 從進來到現在走了多少（換標點也接得起來）
    Track.old, Track.jumps = {}, 0
    Track.walk, Track.seen, Track.vx, Track.vy = 0, 0, 0, 0
    Track.why, Track.zeros, Track.wrong = nil, 0, nil
    off.x, off.y, off.bad, off.n = nil, nil, 0, 0
end
Track.Reset()

-- 不是走過去的（被復活、被召喚、閃現）：那一下標點沒換，是人換了地方
function Track.Moved(now) Track.movedAt = now end
function Track.Cast(now) Track.castAt = now end

-- 知道自己這一刻在哪：反推標點的位置
function Track.Anchor(x, y, z, src, err)
    local l = Track.last
    if not l then return false end
    Track.px, Track.py, Track.src, Track.err = x + l.dx, y + l.dy, src, err or 2
    Track.x, Track.y, Track.t, Track.wait, Track.doubt = x, y, l.t, nil, nil
    if z then Track.z = z end
    ns.Ground.Begin(Track.map, x, y, z)
    Track.z = ns.Ground.Height() or z or Track.z or 0
    return true
end

-- 知道「進來那一刻」在哪：加上到現在走的，就是現在的位置
function Track.AnchorStart(x, y, z, src, err)
    return Track.Anchor(x + Track.rx, y + Track.ry, z, src, err)
end

local function place(now, dx, dy)
    local x, y = Track.px - dx, Track.py - dy
    ns.Ground.Go(x, y)
    Track.x, Track.y, Track.t = x, y, now
    Track.z = ns.Ground.Height() or Track.z
end

-- 讀數跳了一大步，兩種可能：
--   甲 有人（或你自己）點了新的標點 → 人沒動，標點換了
--   乙 人被搬走（復活、召喚、閃現）→ 標點沒換
-- 另外還有「跳回上一個標點」（遠端視野、讀數閃一下）→ 用舊的那個
local function settle(now)
    local w = Track.wait
    Track.wait = nil
    if not w or not w.px then return end
    local l = Track.last
    local pick, px, py, pz = "甲", w.x + w.dx, w.y + w.dy, nil
    for i = #Track.old, 1, -1 do
        local o = Track.old[i]
        if far(o.px - w.dx, o.py - w.dy, o.x, o.y) <= 3 then
            pick, px, py, pz = "回", o.px, o.py, o.z
            for k = #Track.old, i, -1 do Track.old[k] = nil end
            break
        end
    end
    if pick == "甲" then
        local tele = Track.movedAt and Track.movedAt > w.t - 3
        local blink = Track.castAt and w.size <= 45 and Track.castAt > w.t - 0.8 and Track.castAt < w.t + 0.3
        local ok = ns.Ground.Stands(w.px - w.dx, w.py - w.dy)
        if (tele or blink) and ok ~= false then
            pick, px, py, pz = "乙", w.px, w.py, w.z
        end
    end
    if pick ~= "乙" then
        local o = Track.old
        if pick == "甲" then
            o[#o + 1] = { px = w.px, py = w.py, x = w.x, y = w.y, z = w.z }
            if #o > OLD then table.remove(o, 1) end
        end
    end
    -- 另一種可能留著：等一下發現人站在牆裡就換過去
    local other
    if pick == "甲" then other = { w.px, w.py } elseif pick == "乙" then other = { w.x + w.dx, w.y + w.dy } end
    Track.doubt = other and { px = other[1], py = other[2], till = now + 60, bad = 0, good = 0, at = now } or nil
    Track.px, Track.py = px, py
    if l then
        local x, y = px - l.dx, py - l.dy
        if pick ~= "甲" then ns.Ground.Begin(Track.map, x, y, pz or Track.z) end
        place(now, l.dx, l.dy)
    end
    ns.Log.Event(("跳 %.0f 碼 → %s"):format(w.size, pick))
    if pick == "甲" and Track.OnMark then Track.OnMark(px, py) end -- 有人點了新的標點，在 px, py
end

-- 起點是估的（手冊路線起點、上次登出的地方）→ 走一走發現一直站在牆裡，就承認不知道，不要亂畫
local ROUGH = { route = true, only = true, saved = true, manual = true }
local function sane()
    if not ROUGH[Track.src] then return end
    if off.x and far(Track.x, Track.y, off.x, off.y) < 3 then return end
    off.x, off.y, off.n = Track.x, Track.y, off.n + 1
    if ns.Ground.Stands(Track.x, Track.y) == false then off.bad = off.bad + 1 end
    if off.n >= 12 then
        if off.bad >= 7 then
            ns.Log.Event(("起點估錯了（%s，12 次有 %d 次站在牆裡）"):format(Track.src, off.bad))
            Track.px, Track.py, Track.x, Track.y, Track.t, Track.src, Track.wrong = nil, nil, nil, nil, nil, nil, true
        end
        off.n, off.bad = 0, 0
    end
end

-- 站的地方沒有地板、另一種可能卻一直有地板 → 換過去
local function recheck(now)
    local d = Track.doubt
    if not d or not Track.last then return end
    if now > d.till then Track.doubt = nil return end
    if now - d.at < 0.5 or far(Track.x, Track.y, d.x or 0, d.y or 0) < 2 then return end
    d.at, d.x, d.y = now, Track.x, Track.y
    local mine = ns.Ground.Stands(Track.x, Track.y)
    local his = ns.Ground.Stands(d.px - Track.last.dx, d.py - Track.last.dy)
    if mine == nil or his == nil then return end
    if mine == false and his then d.bad = d.bad + 1 elseif mine and his == false then d.good = d.good + 1 end
    if d.good >= 3 then
        Track.doubt = nil
    elseif d.bad >= 4 and d.bad > 2 * d.good then
        Track.px, Track.py, Track.doubt = d.px, d.py, nil
        ns.Ground.Begin(Track.map, Track.px - Track.last.dx, Track.py - Track.last.dy, Track.z)
        place(now, Track.last.dx, Track.last.dy)
        ns.Log.Event("站到牆裡 → 換另一種")
    end
end

-- 每一格叫一次。speed＝遊戲說的現在速度（讀不到給 nil）
function Track.Step(now, dt, speed)
    local dx, dy, r, gx, gy = ns.Ping.Read()
    if not dx then
        Track.why = dy
        return false
    end
    local l = Track.last
    if gx == 0 and gy == 0 then -- 剛好 0：沒有標點（或標點被清掉）
        Track.why, Track.zeros = "沒有標點", Track.zeros + 1
        return false
    end
    Track.why, Track.zeros = nil, 0
    if not l then
        Track.last = { t = now, dx = dx, dy = dy, r = r }
        return true
    end
    local gap = now - l.t
    local mx, my = l.dx - dx, l.dy - dy          -- 標點不動的話，這就是人走的
    local step = sqrt(mx * mx + my * my)
    local allow = 2 + 1.6 * max(speed or 0, RUN) * gap
    if step > allow then
        Track.jumps = Track.jumps + 1
        settle(now)
        local x, y = Track.x, Track.y
        local ax, ay = 0, 0
        if gap < 0.5 then ax, ay = Track.vx * gap, Track.vy * gap end
        Track.rx, Track.ry = Track.rx + ax, Track.ry + ay
        if x then x, y = x + ax, y + ay end
        Track.wait = { t = now, size = step, dx = dx, dy = dy, x = x, y = y, z = Track.z, px = Track.px, py = Track.py }
    else
        Track.seen = Track.seen + step
        Track.rx, Track.ry = Track.rx + mx, Track.ry + my
        if speed and gap < 1 then Track.walk = Track.walk + speed * gap end
        if gap > 0 then
            local k = gap > 0.2 and 1 or gap / 0.2
            Track.vx, Track.vy = Track.vx + (mx / gap - Track.vx) * k, Track.vy + (my / gap - Track.vy) * k
            if Track.vx ^ 2 + Track.vy ^ 2 > 4 then Track.yaw = math.atan2(Track.vy, Track.vx) end
        end
    end
    l.t, l.dx, l.dy, l.r = now, dx, dy, r
    local w = Track.wait
    if w then
        if w.x then -- 等結果的時候先當「人沒被搬走」，照走的量畫
            Track.x, Track.y, Track.t = w.x + w.dx - dx, w.y + w.dy - dy, now
        end
        if now - w.t >= WAIT then settle(now) end
    elseif Track.px then
        place(now, dx, dy)
        recheck(now)
        sane()
    end
    return true
end

-- 走了多少（遊戲說的速度 × 時間）對上標點算出來的：1 左右＝讀得到、比例也對
function Track.Ratio()
    if Track.walk < 15 then return end
    return Track.seen / Track.walk
end
