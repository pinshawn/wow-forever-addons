-- 用旗子找自己（遊戲 1.60.2 以後手冊的定位不能用了，就靠這個）。
-- 怎麼問：旗子插在「猜你在的地方」10 碼外，圓圈的邊剛好切過你。說「到了」＝你比猜的更靠近旗子；沒說＝在另一邊。北、西輪流問，越問越準。
-- 連續好幾支都沒說：插在正中間確認；還是沒說就是跟丟了，從那裡沿著地板往外找。
local _, ns = ...
local Flag = ns.Flag
local Find = {}
ns.Find = Find

local REACH, FAR = 9.9, 120         -- 離旗子幾碼內會說到了（問的時候會自己校準）；說過一次以後要先插多遠
local WALK, STAND = 0.05, 0.25      -- 走著、站著：幾秒問一次
local FUZZ, TURN, PACE = 0.5, 40, 5 -- 旗子本身可能差幾碼；走路的人多會轉彎；剛起步可能一秒走幾碼
local CELL, WIDE, TALL, LEVEL = 4, 15, 26, 7 -- 找人的時候地板幾碼切一格、旗子怎麼排（看 search）
local GIVEUP, NEVER = 120, 60       -- 進來以後幾秒都沒聽到就算了；這個副本從來沒聽到過的

local sqrt, min, max, floor = math.sqrt, math.min, math.max, math.floor
local run   -- 正在找的這一趟
local last  -- 停下來的時候你在哪：{ map, x, y, z }
local dead  -- 這一趟試過，遊戲不理旗子

-- ===== 猜一個方向（北或西）：p＝在哪、v＝一秒走幾碼；pp, pv, vv＝有多沒把握 =====
local function axis(p) return { p = p, v = 0, pp = 25, pv = 0, vv = PACE * PACE, side = 1 } end

local function drift(k, dt) -- 過了 dt 秒
    k.p = k.p + k.v * dt
    k.pp = k.pp + 2 * dt * k.pv + dt * dt * k.vv + TURN * dt ^ 3 / 3
    k.pv = k.pv + dt * k.vv + TURN * dt * dt / 2
    k.vv = k.vv + TURN * dt
end

local function learn(k, side) -- 知道他在猜的地方的哪一邊（1＝比較北／西，-1＝另一邊）：往那邊挪，也更有把握
    local s = k.pp + FUZZ * FUZZ
    local push, cut = side * 0.798 / sqrt(s), 0.637 / s -- 常態分布砍一半之後的平均、變異少掉的比例
    k.p, k.v = k.p + push * k.pp, k.v + push * k.pv
    k.vv = k.vv - cut * k.pv * k.pv
    k.pv = k.pv - cut * k.pv * k.pp
    k.pp = k.pp - cut * k.pp * k.pp
end

-- ===== 迷路了：從 spots 這幾個地方沿著地板往外找，一次給一個要插旗的地方 =====
-- 地板 4 碼切一格，走得過去的格子才算。旗子排成蜂巢（中心隔 15 碼、上下 7 碼一層），一支剛好管滿 10 碼：淹到新的蜂巢格就插一支。
-- 先找 24 碼內，沒有就從頭再找、範圍加倍到 96 碼；還沒有，手冊路線上的每個地方也當起點，再從 24 碼開始；
-- 整輪都沒有，下一輪插高一點（可能在水裡游泳，離地板很遠）。
local function hive(x, y) -- 最近的蜂巢格中心：兩組錯開的長方格，挑近的
    local a, b = floor(x / WIDE + 0.5) * WIDE, floor(y / TALL + 0.5) * TALL
    local c, d = (floor(x / WIDE) + 0.5) * WIDE, (floor(y / TALL) + 0.5) * TALL
    if (x - a) ^ 2 + (y - b) ^ 2 < (x - c) ^ 2 + (y - d) ^ 2 then return a, b end
    return c, d
end

local function key(x, y, z) return ((floor(x) + 32768) * 65536 + floor(y) + 32768) * 1024 + z + 512 end

local function search(map, spots)
    local queue, head, seen, asked
    local limit, route, lift = 12, nil, 0
    local function add(x, y, z, far)
        local k = key(x / CELL + 0.5, y / CELL + 0.5, floor(z / 5))
        if far > limit or seen[k] then return end
        seen[k] = true
        queue[#queue + 1] = { x = x, y = y, z = z, far = far }
    end
    local function around(s) -- 起點，和它旁邊的每一層：樓下可能（剛掉下去），樓上比較不可能
        add(s.x, s.y, s.z, 0)
        for a = -2 * CELL, 2 * CELL, CELL do
            for b = -2 * CELL, 2 * CELL, CELL do
                for _, z in ipairs({ ns.Ground.Next(map, s.x + a, s.y + b) }) do add(s.x + a, s.y + b, z, z < s.z + 4 and 12 or 36) end
            end
        end
    end
    return function()
        while true do
            local n = queue and queue[head]
            if n then
                head = head + 1
                for a = -CELL, CELL, CELL do
                    for b = -CELL, CELL, CELL do
                        local z = ns.Ground.Next(map, n.x + a, n.y + b, n.z)
                        if z then add(n.x + a, n.y + b, z, n.far + sqrt(a * a + b * b)) end
                    end
                end
                local x, y = hive(n.x, n.y)
                local level = floor(n.z / LEVEL)
                local k = key(x, y, level)
                if not asked[k] then
                    asked[k] = true
                    return { x = x, y = y, z = (level + 0.5) * LEVEL + lift, floor = n.z, lift = lift }
                end
            else
                limit = limit * 2
                if limit > (route and 200 or 100) then
                    limit, lift = 24, route and (lift + LEVEL) % (3 * LEVEL) or 0
                    route = route or ns.Walk.Places(map)
                end
                queue, head, seen, asked = {}, 1, {}, {}
                for _, s in ipairs(spots) do around(s) end
                for _, s in ipairs(route or {}) do add(s.x, s.y, s.z, 0) end
                if route and not queue[1] then return end
            end
        end
    end
end

local function hunt(spots)
    run.north, run.west, run.stood, run.check, run.c, run.try = nil, nil, nil, nil, nil, search(run.map, spots)
end

-- ===== 遊戲多快會回答（找到你以後試一次就記住，遊戲改版再試） =====
-- "同一格"＝插下去馬上說，一格畫面可以問很多支；"每格"＝一格換一支跟得上；"慢"＝0.05 秒換一支
local function pace(how)
    ns.db.pace, run.rounds = how, nil
    ns.Log.Event("插旗：遊戲回答" .. how)
end

local function plant(dx, dy) -- 插在離「猜你在的地方」往北 dx、往西 dy 碼
    Flag.Plant(run.world, run.north.p + dx, run.west.p + dy, run.z + run.lift)
end

local function instant() -- 同一格裡插遠的、插腳下，三次都馬上說？
    for _ = 1, 3 do
        plant(FAR, 0)
        plant(0, 0)
        if not Flag.Heard() then return false end
    end
    return true
end

-- ===== 一支一支問 =====
local function answer(now) -- 上一支說了沒
    local what, yes, north, west = run.asking, Flag.Heard(), run.north, run.west
    run.asking = nil
    if not what then return end
    if yes then run.again = true end -- 說過了：下一支先插遠的
    if what == "seek" then
        if not yes then return end
        local c = run.c
        run.north, run.west, run.z, run.lift, run.miss, run.hx, run.hy = axis(c.x), axis(c.y), c.floor, c.lift, 0, c.x, c.y
        run.try, run.c, run.none, run.ever, ns.db.world[run.map] = nil, nil, 0, true, run.world
        ns.Log.Event(("插旗：找到你了（%s，%.1f 秒）"):format(Flag.WORLD[run.world][3], now - run.lost))
    elseif what == "middle" then
        if yes then -- 人在 10 碼內，邊上卻一直沒說：猜得沒有我以為的準
            run.none, north.pp, west.pp = 0, max(9, north.pp), max(9, west.pp)
        else
            ns.Log.Event("插旗：跟丟了")
            run.lost = now
            hunt({ { x = north.p, y = west.p, z = run.z } })
        end
    elseif what == "pace" then
        run.again, run.rounds = true, run.rounds + 1
        if not yes then pace("慢") elseif run.rounds == 3 then pace("每格") end
    else
        local k = run[what]
        learn(k, yes and k.side or -k.side)
        run.reach = max(8.5, min(11, run.reach + (yes and 0.03 or -0.03))) -- 圓圈的邊真的在你身上的話，說和不說各一半
        run.none = yes and 0 or run.none + 1
        run.check = run.none >= 6
    end
end

local function pass(dt, v) -- 從上一支到現在過了多久、他走了多少；v＝0 確定站著，nil＝遊戲不說（打怪中）
    if not run.north then return end
    for _, k in ipairs({ run.north, run.west }) do
        if v == 0 then
            k.v, k.pv, k.vv, k.pp = 0, 0, 0, k.pp + 0.05 * dt
        else
            if run.stood then k.vv = PACE * PACE end -- 剛起步：往哪走還不知道
            drift(k, dt)
        end
    end
    run.stood = v == 0
    local vx, vy = run.north.v, run.west.v
    local fast = sqrt(vx * vx + vy * vy)
    if fast > 2 then run.dx, run.dy = vx / fast, vy / fast end -- 站著的時候記得剛剛往哪走
    local x, y = run.north.p, run.west.p
    if (x - run.hx) ^ 2 + (y - run.hy) ^ 2 < 4 then return end -- 走了 2 碼就看一次地板多高
    run.z, run.miss = ns.Ground.Height(run.map, x, y, nil, run.hx, run.hy, run.z, run.miss)
    run.hx, run.hy = x, y
end

local function question() -- 下一支插哪
    local north, west = run.north, run.west
    if run.again then
        run.again = nil
        return plant(FAR, 0)
    end
    if not north then
        local known = ns.db.world[run.map]
        if known or not run.c or run.world == #Flag.WORLD then
            run.c, run.world = run.try(), known or 1
        else
            run.world = run.world + 1 -- 還不知道這個副本算哪塊大陸：每個地方兩塊都插
        end
        if not run.c then return end -- 沒有地方可以找
        run.asking = "seek"
        return Flag.Plant(run.world, run.c.x, run.c.y, run.c.z)
    end
    if not ns.db.pace and not run.rounds and north.pp + west.pp < 5 then
        if instant() then pace("同一格") else run.rounds = 0 end
        run.again = true
        return
    end
    if run.rounds or run.check then
        run.check, run.asking = nil, run.rounds and "pace" or "middle"
        return plant(0, 0)
    end
    local what = north.pp > west.pp and "north" or "west"
    local k = run[what]
    k.side = -k.side -- 兩邊輪流：圓圈大小估錯的話，兩邊會抵掉
    run.asking = what
    local off = k.side * run.reach
    plant(k == north and off or 0, k == west and off or 0)
end

-- 每一格叫一次。v＝現在一秒走幾碼（打怪中遊戲可能不說＝nil）
function Find.Step(now, v)
    if not run or now < run.at and not (run.stood and v ~= 0) then return end -- 站著的時候慢慢問，一起步馬上問
    if not Flag.Take() then run.at, run.hush = now + WALK, now return end
    if now - run.hush > 1 then run.hush = now; Flag.Hush() end
    if not run.ever and now - run.lost > (ns.db.world[run.map] and GIVEUP or NEVER) then
        dead = true
        ns.Log.Event("插旗：遊戲沒有反應，不插了")
        return Find.Rest()
    end
    local rest = run.stood and run.north and run.north.pp + run.west.pp < 0.5 -- 站著、也問清楚了：慢慢問就好
    local many = ns.db.pace == "同一格" and not rest
    for _ = 1, many and (run.north and 5 or 20) or 1 do
        answer(now)
        pass(now - run.t, v)
        run.t = now
        question()
    end
    if run.rounds or not run.north and now - run.lost < 60 and ns.db.pace and ns.db.pace ~= "慢" then return end -- 找人、試速度的時候每一格都問
    run.at = now + (rest and STAND or many and 2 * WALK or WALK)
end

-- ===== 給外面用的 =====
-- 開始找。spots＝可能在哪幾個地方（{ x, y, z }）；剛剛在這個副本停過就從停的地方找。wait＝先等幾秒（等別人把旗子放好）
function Find.Run(now, map, spots, wait)
    if run or dead then return end
    if last and last.map == map then spots = { last } end
    run = { map = map, t = now, at = now + (wait or 0), lost = now, reach = REACH, none = 0 }
    hunt(spots)
    ns.Log.Event("插旗：開始")
end

function Find.Rest()
    if not run then return end
    if run.north then last = { map = run.map, x = run.north.p, y = run.west.p, z = run.z } end
    run = nil
    Flag.Return()
    ns.Log.Event("插旗：停")
end

function Find.Clear() run, last, dead = nil, nil, nil; Flag.Return() end -- 換了地方
function Find.Dead() return dead or false end -- 試過了，遊戲不理旗子
function Find.Last() return last end          -- 停下來的時候在哪（存起來，重新載入以後從那裡找）

-- 你在哪：北, 西, 高, 往哪走（長度 1 的方向）, 一秒幾碼。還在找、還沒把握＝nil
function Find.At(now)
    local n, w = run and run.north, run and run.west
    if not n or n.pp + w.pp > 12 then return end
    local dt = min(now - run.t, 0.3)
    return n.p + n.v * dt, w.p + w.v * dt, run.z, run.dx or 0, run.dy or 0, sqrt(n.v * n.v + w.v * w.v)
end
