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

-- 這張圖是不是這個副本的（血色修道院一個副本分四張圖）
local owns = {}
local function belongs(df, map, slug)
    local own = owns[map]
    if not own then
        own = {}
        owns[map] = own
        local one = df.InstanceMap and df.InstanceMap.inst and df.InstanceMap.inst[map]
        if one then own[one] = true end
        local wings = df.SubzoneWing and df.SubzoneWing[map]
        for _, s in pairs(type(wings) == "table" and wings or {}) do own[s] = true end
    end
    return own[slug]
end

-- 手冊存檔裡的一張表（沒有就用它附的預設）
local function kept(df, name, key)
    local db = rawget(_G, "DungeonsForeverDB")
    local a = type(db) == "table" and type(db[name]) == "table" and db[name][key]
    local b = type(df.MapDefaults) == "table" and type(df.MapDefaults[name]) == "table" and df.MapDefaults[name][key]
    return type(a) == "table" and next(a) and a or type(b) == "table" and next(b) and b or nil
end

-- 他在這張圖的哪一層：0＝就是這一層、1＝樓上、-1＝樓下。看他離哪一層的樣本點近（手冊自己換樓層也是用這些點）；沒有樣本點就當作同一層。
local function level(df, map, slug, floor, x, y, z)
    local mine, other, height
    for _, s in ipairs(kept(df, "mapZones", map) or {}) do
        if s.x and s.y and s.z then
            local d = sqrt((x - s.x) ^ 2 + (y - s.y) ^ 2 + 4 * (z - s.z) ^ 2) -- 高低差算兩倍：樓上樓下常常疊在一起
            if s.slug == slug and s.floor == floor then
                if not mine or d < mine then mine, height = d, s.z end
            elseif not other or d < other then
                other = d
            end
        end
    end
    if not mine or not other or mine <= other + 6 or abs(z - height) < 4 then return 0 end
    return z > height and 1 or -1
end

-- 世界座標 → 手冊那張圖上的一點（0～1）；第三個是在哪一層（看上面）。不是這個副本的圖、沒對過座標：nil
function Ground.ToPicture(map, slug, floor, x, y, z)
    local df = book()
    if not df or not belongs(df, map, slug) or not (df.MapCalib and df.MapCalib.Get) then return end
    local m
    -- 監獄島那張圖分兩區、各有各的對法：手冊是看「我」在哪一區，這裡要看「他」在哪一區
    local key = slug .. "|" .. tostring(floor)
    local parts, gap = kept(df, "mapRegions", key), nil
    for _, t in ipairs(parts and kept(df, "mapAreaTags", key) or {}) do
        local d = (x - t.x) ^ 2 + (y - t.y) ^ 2 + 4 * (z - (t.z or z)) ^ 2
        if parts[t.n] and (not gap or d < gap) then m, gap = parts[t.n], d end
    end
    if not m then
        local ok, a = pcall(df.MapCalib.Get, slug, floor)
        m = ok and a
    end
    if type(m) ~= "table" or not m.a then return end
    return m.a * x + m.b * y + m.c, m.d * x + m.e * y + m.f, level(df, map, slug, floor, x, y, z)
end

-- 手冊的迷你小地圖（點要畫小一點）
function Ground.IsMini(view)
    local df = book()
    local W = df and df.MapWindowModule
    local ok, mini = pcall(W and W.IsMiniView or error, view)
    return ok and mini == true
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
