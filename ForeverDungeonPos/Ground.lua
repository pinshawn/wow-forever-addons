-- 無限副本手冊的東西（只在遊戲裡用，不抄進來）：地板多高、地圖怎麼對、它自己的定位說人在哪。沒裝手冊就都沒有。
local _, ns = ...
local Ground = {}
ns.Ground = Ground

local STEP, CLIMB = 2, 3.5  -- 沿路每 2 碼看一次地板；一次最多上下 3.5 碼
local abs, sqrt, min, max, ceil = math.abs, math.sqrt, math.min, math.max, math.ceil
local secret = issecretvalue or function() return false end

-- 遊戲會把某些數字「保密」（插件拿到也不能算）：不是普通的數字就當作沒有
function ns.Number(v)
    if not secret(v) and type(v) == "number" and v == v and v < math.huge and v > -math.huge then return v end
end

local function book()
    local df = rawget(_G, "DF_NS")
    return type(df) == "table" and df or nil
end
Ground.Book = book

-- ===== 地板多高 =====
local levels, flags = {}, {}
local function floors(map, x, y) -- 這個地方每一層地板的高度放進 levels，回傳幾層；這個副本沒有資料＝nil
    local df = book()
    local g = df and df.Ground
    if not g or type(g.All) ~= "function" or type(g.Has) ~= "function" then return end
    local ok, has = pcall(g.Has, map)
    if not ok or not has then return end
    local fine, n = pcall(g.All, map, x, y, levels, flags)
    return fine and n or 0
end

local function nearest(n, z)
    local best, gap
    for k = 1, n do
        local off = abs(levels[k] - z)
        if not gap or off < gap then best, gap = levels[k], off end
    end
    return best, gap
end

-- 沿路跟著地板從（x0, y0, z0）走到（x, y）：樓上樓下疊在一起也分得出來。走到的地方找不到差不多高的地板（位置差一點、落在牆裡）就先照舊；
-- 連續 4 次都找不到（掉下去、坐電梯）才改用最近的那一層。回傳：多高、連續幾次找不到
local AROUND = { { 0, 0 }, { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 } }
local function walk(map, x0, y0, z0, x, y, miss)
    local z, steps = z0, max(1, ceil(sqrt((x - x0) ^ 2 + (y - y0) ^ 2) / STEP))
    for s = 1, steps do
        local best, gap = nearest(floors(map, x0 + (x - x0) * s / steps, y0 + (y - y0) * s / steps) or 0, z)
        if best and gap <= CLIMB then z = best end
    end
    local near, off
    for _, o in ipairs(AROUND) do
        local best, gap = nearest(floors(map, x + o[1], y + o[2]) or 0, z)
        if best and (not off or gap < off) then near, off = best, gap end
    end
    if near and (off <= 2 * CLIMB or miss >= 3) then return near, 0 end
    return z, near and miss + 1 or miss
end

-- 這裡多高。知道上一個地方（x0, y0, z0）就從那裡走過去；不知道：離門口近的從門口走過去；
-- 都沒有就看離手冊的哪個樣本點近，最後才用「第幾層」（0 起，Twinmap 會說）猜。
local kept
function Ground.Height(map, x, y, level, x0, y0, z0, miss)
    if z0 and (x - x0) ^ 2 + (y - y0) ^ 2 < 3600 then return walk(map, x0, y0, z0, x, y, miss or 0) end
    for _, d in ipairs(ns.Doors[map] or {}) do
        if (x - d[1]) ^ 2 + (y - d[2]) ^ 2 < 3600 then return walk(map, d[1], d[2], d[3], x, y, 0) end
    end
    local n
    for _, o in ipairs(AROUND) do
        n = floors(map, x + o[1], y + o[2])
        if n ~= 0 then break end
    end
    if not n or n == 0 then return z0 or 0, 0 end
    local list = {}
    for k = 1, n do list[k] = levels[k] end
    table.sort(list)
    for k = #list, 2, -1 do if list[k] - list[k - 1] < 1.5 then table.remove(list, k) end end
    local best, gap
    for _, s in ipairs(kept(book(), "mapZones", map) or {}) do
        for _, h in ipairs(list) do
            local d = s.x and s.y and s.z and (x - s.x) ^ 2 + (y - s.y) ^ 2 + 4 * (h - s.z) ^ 2
            if d and d < 1600 and (not gap or d < gap) then best, gap = h, d end
        end
    end
    return best or list[min((level or 0) + 1, #list)], 0
end

-- 從高度 z 的地方走一小步到（x, y），腳下多高：上得去 3 碼內、跳得下去 15 碼內，挑最高的；走不過去＝nil。沒說 z＝全部每一層
function Ground.Next(map, x, y, z)
    local n = floors(map, x, y) or 0
    if not z then return unpack(levels, 1, n) end
    local best
    for k = 1, n do
        local h = levels[k]
        if h <= z + 3 and h >= z - 15 and (not best or h > best) then best = h end
    end
    return best
end

-- ===== 地圖 =====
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
    return slug ~= nil and own[slug] or false
end

-- 這張圖是哪個副本的（人在外面打開副本地圖，也問得到裡面的隊友）
local home = {}
function Ground.MapOf(slug)
    local df = book()
    if not df or slug == nil then return end
    if home[slug] == nil then
        home[slug] = false
        for _, list in ipairs({ df.InstanceMap and df.InstanceMap.inst or {}, df.SubzoneWing or {} }) do
            for map in pairs(list) do if belongs(df, map, slug) then home[slug] = map end end
        end
    end
    return home[slug] or nil
end

-- 手冊存檔裡的一張表（沒有就用它附的預設）
function kept(df, name, key)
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

-- 一張圖怎麼對座標：圖上的點（0～1）＝ a·北 + b·西 + c, d·北 + e·西 + f。不是這個副本的圖、沒對過座標：nil
-- 監獄島那張圖分兩區、各有各的對法：手冊是看「我」在哪一區，這裡要看「那個點」在哪一區（near＝離那一區多遠）
local function sheet(map, slug, floor, near)
    local df = book()
    if not df or not belongs(df, map, slug) or not (df.MapCalib and df.MapCalib.Get) then return end
    local key, m, gap = slug .. "|" .. tostring(floor), nil, nil
    local parts = kept(df, "mapRegions", key)
    for _, t in ipairs(parts and kept(df, "mapAreaTags", key) or {}) do
        local d = parts[t.n] and near(t, parts[t.n])
        if d and (not gap or d < gap) then m, gap = parts[t.n], d end
    end
    if not m then
        local ok, a = pcall(df.MapCalib.Get, slug, floor)
        m = ok and a
    end
    if type(m) == "table" and m.a then return m, df end
end

-- 世界座標 → 手冊那張圖上的一點（0～1）；第三個是在哪一層（看上面）
function Ground.ToPicture(map, slug, floor, x, y, z)
    local m, df = sheet(map, slug, floor, function(t) return (x - t.x) ^ 2 + (y - t.y) ^ 2 + 4 * (z - (t.z or z)) ^ 2 end)
    if m then return m.a * x + m.b * y + m.c, m.d * x + m.e * y + m.f, level(df, map, slug, floor, x, y, z) end
end

-- 反過來：圖上的一點 → 北, 西；第三、四個是這張圖一碼有多寬、多高（0～1）
function Ground.ToWorld(map, slug, floor, px, py)
    local m = sheet(map, slug, floor, function(t, a) return (a.a * t.x + a.b * t.y + a.c - px) ^ 2 + (a.d * t.x + a.e * t.y + a.f - py) ^ 2 end)
    local det = m and m.a * m.e - m.b * m.d
    if not det or det == 0 then return end
    local u, v = px - m.c, py - m.f
    return (m.e * u - m.b * v) / det, (m.a * v - m.d * u) / det, sqrt(m.a ^ 2 + m.b ^ 2), sqrt(m.d ^ 2 + m.e ^ 2)
end

-- 圖上這個地方的地板多高：樓上樓下疊在一起就挑最靠近 z0 的（z0＝剛剛的高度，或這一層樣本點的高度，或門口的）
function Ground.Level(map, slug, floor, x, y, z0)
    local df, gap = book(), 3600
    for _, s in ipairs(df and kept(df, "mapZones", map) or {}) do
        local d = s.x and s.y and s.z and s.slug == slug and s.floor == floor and (x - s.x) ^ 2 + (y - s.y) ^ 2
        if d and d < gap then z0, gap = s.z, d end
    end
    z0 = z0 or (ns.Doors[map] or { { 0, 0, 0 } })[1][3]
    local near, off
    for _, o in ipairs(AROUND) do
        local best, away = nearest(floors(map, x + o[1], y + o[2]) or 0, z0)
        if best and (not off or away < off - 0.5) then near, off = best, away end
    end
    return near or z0
end

-- 手冊的迷你小地圖（點要畫小一點）
function Ground.IsMini(view)
    local df = book()
    local W = df and df.MapWindowModule
    local ok, mini = pcall(W and W.IsMiniView or error, view)
    return ok and mini == true
end

-- ===== 手冊自己的定位（遊戲 1.60.1 還有；1.60.2 把它靠的東西收回去） =====
local function locator()
    local df = book()
    local L = df and df.PathLocator
    if type(L) == "table" and type(L.Start) == "function" and type(L.Stop) == "function" and type(L.IsRunning) == "function"
        and type(L.Diag) == "function" and type(L.Get) == "function" then return L, df end
end

-- 它現在說人在哪：北, 西, 高, 可能差幾碼。沒在跑、還沒把握＝nil
function Ground.Truth()
    local L = locator()
    if not L then return end
    local ok, d = pcall(L.Diag)
    if not ok or type(d) ~= "table" or not d.running or not d.sure then return end
    if ns.Nav and rawget(_G, "DungeonNavLocator") == ns.Nav and ns.Nav.IsRunning() then return end -- 問到的會是我們自己
    local fine, x, y, z, _, age, _, spread = pcall(L.Get)
    x, y = fine and ns.Number(x), fine and ns.Number(y)
    if x and y and (ns.Number(age) or 9) < 0.3 then return x, y, ns.Number(z) or 0, ns.Number(spread) or 99 end
end

-- 插旗的時候請手冊的定位讓開（兩個搶同一個標記）；false＝還給它
local start
function Ground.Aside(aside)
    local L = locator()
    if not L then return end
    if aside and not start then
        start, L.Start = L.Start, function() return false end
        pcall(L.Stop)
    elseif not aside and start then
        L.Start, start = start, nil
    end
end

-- 手冊自己算的，不管現在圖上的「你」是誰給的（「試」的時候對答案）：北, 西, 高, 可能差幾碼。給了 map 而它沒在跑，就叫它跑
function Ground.Own(map)
    local L = locator()
    local ok, d = pcall(L and L.Diag or error)
    if not ok or type(d) ~= "table" then return end
    if d.running and d.sure then return ns.Number(d.x), ns.Number(d.y), ns.Number(d.z), ns.Number(d.spread) or 99 end
    if map and not d.running then pcall(L.Start, map) end
end

-- 它只有自己的地圖開著才跑。隊友在看地圖、我的沒開 → 請它在背後跑一下（跑的時候任務那個菱形標記會先收起來，停了就還）。
-- 回傳跑不起來的原因（號碼看 Team.lua 的 WHY），在跑＝nil
local ours, triedAt, failed = false, -9, nil
function Ground.Run(now, map, slug)
    local L, df = locator()
    if not L then return 1 end
    if not (C_Navigation and C_Navigation.GetFrame) then return 2 end
    if L.IsRunning() then return end
    ours = false
    if now - triedAt < 3 then return failed or 3 end
    triedAt, failed = now, nil
    local M, MC = df.MapModule, df.MapCalib
    if type(M) ~= "table" or type(MC) ~= "table" or MC.NoLocate and MC.NoLocate[map] or MC.LocationEnabled and not MC.LocationEnabled() then return 3 end
    -- 它用「手冊現在選著哪張圖」決定從哪裡開始找；我可能正停在別的副本那一頁 → 叫它開始的那一下換成這個副本的
    local was = M.curId
    local ok, own = pcall(MC.CurrentSlug or error)
    M.curId = ok and belongs(df, map, own) and own or belongs(df, map, was) and was or belongs(df, map, slug) and slug or nil
    local fine, started = pcall(L.Start, map)
    M.curId = was
    ours = fine and started == true
    if ours then ns.Log.Event("背後定位：開始") return end
    failed = 5
    return failed
end

function Ground.Rest() -- 沒人在看了、開打了
    if not ours then return end
    local L, df = locator()
    local MP = df and df.MapPlayer
    if type(MP) == "table" and MP.ActiveView and MP.ActiveView() then return end -- 我自己正開著地圖：它還要用，關掉再停
    ours = false
    if L then pcall(L.Stop) end
    ns.Log.Event("背後定位：停")
end
