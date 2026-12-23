-- 無限副本手冊的資料（只在遊戲裡讀，不抄進來）：地板有多高、地圖怎麼對、路線從哪開始、它自己的定位現在說在哪。
-- 沒裝手冊也能跑，只是高度會是 0。
local _, ns = ...
local Ground = {}
ns.Ground = Ground

local STEP, CLIMB, LOSE = 2, 3.5, 4   -- 一次最多走 2 碼看一次；一步最多上下 3.5 碼；連 4 次接不上就不算
local abs, sqrt, max, ceil = math.abs, math.sqrt, math.max, math.ceil

local function book()
    local df = rawget(_G, "DF_NS")
    return type(df) == "table" and df or nil
end
Ground.Book = book

local function floors(map)
    local df = book()
    local g = df and df.Ground
    if g and type(g.All) == "function" and type(g.Has) == "function" then
        local ok, has = pcall(g.Has, map)
        if ok and has then return g end
    end
end

local levels, flags = {}, {}
local function all(g, map, x, y)
    local ok, n = pcall(g.All, map, x, y, levels, flags)
    return ok and n or 0
end

-- 這裡站得了人嗎：true／false；沒有資料＝nil
function Ground.Stands(x, y)
    local g = floors(ns.Track.map)
    if not g then return nil end
    for _, o in ipairs({ { 0, 0 }, { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 } }) do
        if all(g, ns.Track.map, x + o[1], y + o[2]) > 0 then return true end
    end
    return false
end

-- 高度：同一個地方可能好幾層。每一層都當成一種可能，跟著走，接不上的就丟掉。
local ways, at = {}, {}

function Ground.Begin(map, x, y, z)
    ways, at = {}, { map = map, x = x, y = y }
    local g = floors(map)
    if not g then
        if z then ways[1] = { z = z, miss = 0 } end
        return
    end
    local n = all(g, map, x, y)
    if n == 0 then n = all(g, map, x + 2, y) end
    if n == 0 then n = all(g, map, x, y + 2) end
    for k = 1, n do
        local h, fresh = levels[k], true
        for _, w in ipairs(ways) do if abs(w.z - h) < 1.5 then fresh = false end end
        if fresh then ways[#ways + 1] = { z = h, miss = 0, off = z and abs(h - z) or 0 } end
    end
    if z then
        table.sort(ways, function(a, b) return a.off < b.off end)
        if ways[1] and ways[1].off <= CLIMB then ways = { ways[1] } end -- 知道高度：就是那一層
        if not ways[1] then ways[1] = { z = z, miss = 0 } end
    end
end

function Ground.Go(x, y)
    if not at.x then return end
    local dx, dy = x - at.x, y - at.y
    local way = sqrt(dx * dx + dy * dy)
    if way < 0.75 then return end
    local g = floors(at.map)
    if not g then at.x, at.y = x, y return end
    if way > 60 then return Ground.Begin(at.map, x, y, Ground.Height()) end
    local steps = max(1, ceil(way / STEP))
    local falling = IsFalling and IsFalling()
    for s = 1, steps do
        local n = all(g, at.map, at.x + dx * s / steps, at.y + dy * s / steps)
        for _, w in ipairs(ways) do
            local best, gap
            for k = 1, n do
                local off = abs(levels[k] - w.z)
                if not gap or off < gap then best, gap = levels[k], off end
            end
            if best and gap <= CLIMB then
                w.z, w.miss = best, 0
            else
                w.miss = w.miss + 1
                if best and w.miss >= LOSE then -- 掉下去、坐電梯：改到最近的那一層
                    w.z, w.miss, w.lost = best, 0, (w.lost or 0) + 1
                elseif falling then
                    for k = 1, n do
                        if levels[k] < w.z and (not w.fall or levels[k] > w.fall) then w.fall = levels[k] end
                    end
                    if w.fall then w.z, w.miss, w.fall = w.fall, 0, nil end
                end
            end
        end
    end
    at.x, at.y = x, y
    if ways[2] then
        table.sort(ways, function(a, b) return (a.lost or 0) < (b.lost or 0) end)
        for k = #ways, 2, -1 do
            local drop = (ways[k].lost or 0) > (ways[1].lost or 0)
            for j = 1, k - 1 do if abs(ways[j].z - ways[k].z) < 1.5 then drop = true end end
            if drop then table.remove(ways, k) end
        end
    end
end

function Ground.Height()
    return ways[1] and ways[1].z, #ways
end

-- 手冊那張圖上的一點（0～1）→ 世界座標
function Ground.FromPicture(slug, floor, px, py)
    local df = book()
    local get = df and df.MapCalib and df.MapCalib.Get
    if type(get) ~= "function" then return end
    local ok, m = pcall(get, slug, floor)
    if not ok or type(m) ~= "table" or not m.a then return end
    local det = m.a * m.e - m.b * m.d
    if det == 0 then return end
    return (m.e * (px - m.c) - m.b * (py - m.f)) / det, (-m.d * (px - m.c) + m.a * (py - m.f)) / det
end

-- 沒有公開門口資料的副本：用手冊路線的起點（「入口」）估，差個 5～15 碼
function Ground.RouteDoor(map)
    local df = book()
    local slug = df and df.InstanceMap and df.InstanceMap.inst and df.InstanceMap.inst[map]
    local route = slug and df.DungeonRoute and df.DungeonRoute[slug]
    if type(route) ~= "table" then return end
    for floor = 1, 9 do
        local list = route[floor]
        for _, leg in ipairs(type(list) == "table" and list or {}) do
            local from, p = leg.from, type(leg.pts) == "table" and leg.pts[1]
            if type(from) == "string" and from:find("入口", 1, true) and p then
                local x, y = Ground.FromPicture(slug, floor, p[1] / 100, p[2] / 100)
                if x then return x, y end
            end
        end
    end
end

-- 手冊自己的定位（遊戲 1.60.1 以前還有）現在說在哪：拿來對答案
function Ground.Truth()
    local df = book()
    local L = df and df.PathLocator
    if type(L) ~= "table" or type(L.Diag) ~= "function" or type(L.Get) ~= "function" then return end
    local ok, d = pcall(L.Diag)
    if not ok or type(d) ~= "table" or not d.running or not d.sure then return end
    local pub = rawget(_G, "DungeonNavLocator")
    if pub and pub.IsRunning and pub.IsRunning() then return end -- 問到的會是我們自己
    local ok2, x, y, z, _, age, _, spread = pcall(L.Get)
    x, y = ok2 and ns.Number(x), ok2 and ns.Number(y)
    if x and y and (ns.Number(age) or 9) < 0.3 then return x, y, ns.Number(z) or 0, ns.Number(spread) or 99 end
end
