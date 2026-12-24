-- 改版 1.60.2 以後遊戲不告訴插件人在哪。沒開 Twinmap 的話，「你」就照手冊的路線往前推：
--   進門＝門口；走多快問遊戲（打怪時它不說，就當作站著）；首領開打＝就在他旁邊。
--   推歪了：把遊戲的小地圖疊上來拖到地形吻合（Over.lua），從那裡繼續推。
-- 只會往前：走回頭、進旁邊的房間都不知道。
local _, ns = ...
local Walk = {}
ns.Walk = Walk

local JOIN, NEXT = 40, 25 -- 離路線幾碼內算在路上；一段走完，幾碼內有別段就接下去
local sqrt = math.sqrt

local at    -- 推到哪：map, slug, floor, x, y, z, miss, dx, dy, leg（第幾段）, i（下一個點）, way（推了幾碼）, from（從哪來的）
local legs = {}

-- 手冊這張圖的路線，一段一段換成世界座標：{ floor = 第幾層, { 北, 西 }, … }
local function route(map, slug)
    if legs[slug] then return legs[slug] end
    local out, df = {}, ns.Ground.Book()
    legs[slug] = out
    local floors = {}
    for floor in pairs(df and df.DungeonRoute and df.DungeonRoute[slug] or {}) do if type(floor) == "number" then floors[#floors + 1] = floor end end
    table.sort(floors)
    for _, floor in ipairs(floors) do
        for _, one in ipairs(df.DungeonRoute[slug][floor]) do
            local leg = { floor = floor }
            for _, p in ipairs(type(one.pts) == "table" and one.pts or {}) do
                local x, y = ns.Ground.ToWorld(map, slug, floor, p[1] / 100, p[2] / 100)
                if x then leg[#leg + 1] = { x, y } end
            end
            if #leg > 1 then out[#out + 1] = leg end
        end
    end
    return out
end

-- 這個副本每張圖的路線上，每隔 15 碼一個地方（北、西、高）：插旗找人的時候，不知道從哪找就從這些地方找
function Walk.Places(map)
    local df, out = ns.Ground.Book(), {}
    for slug in pairs(df and type(df.DungeonRoute) == "table" and df.DungeonRoute or {}) do
        for _, leg in ipairs(ns.Ground.MapOf(slug) == map and route(map, slug) or {}) do
            local gone = 15
            for i, p in ipairs(leg) do
                local q = leg[i - 1] or p
                local far = sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2)
                local at = 15 - gone
                while at <= far do
                    local f = far > 0 and at / far or 0
                    local x, y = q[1] + (p[1] - q[1]) * f, q[2] + (p[2] - q[2]) * f
                    out[#out + 1] = { x = x, y = y, z = ns.Ground.Level(map, slug, leg.floor, x, y) }
                    at = at + 15
                end
                gone = 15 - (at - far)
            end
        end
    end
    return out
end

-- 離（x, y）最近的一段路：第幾段、下一個點、離幾碼。好幾段疊在一起（去跟回走同一條）：差不多近就接著原本那一段（on, k）往後的
local function nearest(list, floor, x, y, done, on, k0)
    local leg, i, gap, least
    for n, l in ipairs(list) do
        if l.floor == floor and not done[n] then
            for k = 2, #l do
                local a, b = l[k - 1], l[k]
                local dx, dy = b[1] - a[1], b[2] - a[2]
                local len = dx * dx + dy * dy
                local t = len > 0 and math.max(0, math.min(1, ((x - a[1]) * dx + (y - a[2]) * dy) / len)) or 0
                local d = sqrt((a[1] + dx * t - x) ^ 2 + (a[2] + dy * t - y) ^ 2)
                local cost = d + (not on and 0 or n == on and (k >= k0 and 0 or 5) or n > on and 5 or 8)
                if not least or cost < least then leg, i, gap, least = n, k, d, cost end
            end
        end
    end
    return leg, i, gap
end

local function join(on, k) -- 踏上離現在最近的那一段
    local leg, i, gap = nearest(route(at.map, at.slug), at.floor, at.x, at.y, at.done, on, k)
    if leg and gap <= JOIN then at.leg, at.i = leg, i else at.leg = nil end
end

local function follow() -- 這一段走完了：接下一段（同一層先，再來是樓梯通到的別層）
    local list, best, gap = route(at.map, at.slug), nil, nil
    at.done[at.leg], at.leg = true, nil
    for n, l in ipairs(list) do
        if not at.done[n] then
            local d = sqrt((l[1][1] - at.x) ^ 2 + (l[1][2] - at.y) ^ 2)
            if d <= NEXT then
                if l.floor ~= at.floor then d = d + NEXT end
                if not gap or d < gap then best, gap = n, d end
            end
        end
    end
    if best then at.leg, at.i, at.floor = best, 1, list[best].floor return end
    join()
end

local function put(map, slug, floor, x, y, z, from)
    local was = at and at.map == map and at or nil
    local way = was and was.way or 0
    at = { map = map, slug = slug, floor = floor, x = x, y = y, z = z, miss = 0, dx = 0, dy = 0, way = way, from_way = way, from = from, done = {} }
    if was and was.slug == slug then join(was.leg, was.i) else join() end
    return was and sqrt((x - was.x) ^ 2 + (y - was.y) ^ 2)
end

-- 他在圖上的這一點（拖小地圖、門口、首領旁邊）
function Walk.Set(map, slug, floor, px, py, from)
    local x, y = ns.Ground.ToWorld(map, slug, floor, px, py)
    if not x then return false end
    local z0 = at and at.map == map and at.slug == slug and at.floor == floor and (x - at.x) ^ 2 + (y - at.y) ^ 2 < 900 and at.z or nil
    local moved = put(map, slug, floor, x, y, ns.Ground.Level(map, slug, floor, x, y, z0), from)
    ns.Log.Event(("我在哪：%s → %s 第 %d 層 %.1f, %.1f%s"):format(from, slug, floor, px * 100, py * 100, moved and ("，跟原本推的差 %.0f 碼"):format(moved) or ""))
    return true
end

-- Twinmap、插旗說得出來的時候跟著它：它跟丟了，就從最後的地方接著推
function Walk.Follow(map, slug, floor, x, y, z)
    if at and at.map == map and (x - at.x) ^ 2 + (y - at.y) ^ 2 < 25 then return end
    put(map, slug, floor, x, y, z, "準的")
end

-- 進門以後可能站在哪幾個地方：我們自己記的門口；沒記到的副本用手冊標的入口
function Walk.Doors(map)
    local out, df = {}, ns.Ground.Book()
    for _, d in ipairs(ns.Doors[map] or {}) do out[#out + 1] = { x = d[1], y = d[2], z = d[3] } end
    if out[1] or not df then return out end
    for slug, pins in pairs(type(df.MapPins) == "table" and df.MapPins or {}) do
        for _, p in ipairs(ns.Ground.MapOf(slug) == map and type(pins) == "table" and type(pins.entrance) == "table" and pins.entrance or {}) do
            local floor = tonumber(p[4]) or 1
            local x, y = ns.Ground.ToWorld(map, slug, floor, p[1] / 100, p[2] / 100)
            if x then out[#out + 1] = { x = x, y = y, z = ns.Ground.Level(map, slug, floor, x, y) } end
        end
    end
    return out
end

-- 進門：門口裡面的位置是我們自己記的（好幾個門：挑離這張圖路線最近的那個）；沒記到的副本用手冊標的入口
function Walk.Enter(map, slug)
    local df = ns.Ground.Book()
    if not df or not slug then return false end
    local list, best, gap = route(map, slug), nil, nil
    local function try(floor, px, py)
        local x, y = ns.Ground.ToWorld(map, slug, floor, px, py)
        if not x then return end
        local _, _, d = nearest(list, floor, x, y, {})
        d = d or 1e4
        if not gap or d < gap then best, gap = { floor, px, py }, d end
    end
    for floor = 1, 9 do
        for _, d in ipairs(ns.Doors[map] or {}) do
            local px, py = ns.Ground.ToPicture(map, slug, floor, d[1], d[2], d[3])
            if px and px > 0 and px < 1 and py > 0 and py < 1 then try(floor, px, py) end
        end
    end
    local pins = not best and type(df.MapPins) == "table" and df.MapPins[slug]
    for _, p in ipairs(type(pins) == "table" and type(pins.entrance) == "table" and pins.entrance or {}) do
        try(tonumber(p[4]) or 1, p[1] / 100, p[2] / 100)
    end
    return best and Walk.Set(map, slug, best[1], best[2], best[3], "門口") or false
end

-- 首領開打：手冊知道他站在圖上哪裡
function Walk.Boss(map, slug, name)
    local df = ns.Ground.Book()
    local ask = df and type(df.BossKill) == "table" and df.BossKill.Name
    local ok, en = pcall(ask or error, slug, name)
    local list = ok and en and type(df.BossPos) == "table" and df.BossPos[slug]
    local p = type(list) == "table" and type(list[en]) == "table" and list[en][1]
    return p and Walk.Set(map, slug, tonumber(p[3]) or 1, p[1] / 100, p[2] / 100, "首領開打") or false
end

function Walk.Clear() at = nil end

-- 每一格：v＝現在一秒走幾碼
function Walk.Step(el, v)
    if not at or not v or v <= 0 then return end
    local go, x0, y0 = v * el, at.x, at.y
    at.way = at.way + go
    while go > 0 and at.leg do
        local leg = route(at.map, at.slug)[at.leg]
        local q = leg[at.i]
        if not q then
            follow()
        else
            local dx, dy = q[1] - at.x, q[2] - at.y
            local far = sqrt(dx * dx + dy * dy)
            if far > 0 then at.dx, at.dy = dx / far, dy / far end
            if far > go then
                at.x, at.y, go = at.x + at.dx * go, at.y + at.dy * go, 0
            else
                at.x, at.y, go, at.i = q[1], q[2], go - far, at.i + 1
            end
        end
    end
    at.gone = (at.gone or 0) + sqrt((at.x - x0) ^ 2 + (at.y - y0) ^ 2)
    if at.gone < 2 then return end
    at.gone = 0
    at.z, at.miss = ns.Ground.Height(at.map, at.x, at.y, nil, at.hx or x0, at.hy or y0, at.z, at.miss)
    at.hx, at.hy = at.x, at.y
end

-- 上次確定（門口、首領、拖的）以後推了幾碼
function Walk.Since() return at and at.way - at.from_way or 0 end

-- 北, 西, 高, 往哪走（長度 1 的方向）, 推了幾碼, 哪來的
function Walk.At()
    if at then return at.x, at.y, at.z, at.dx, at.dy, at.way, at.from end
end
