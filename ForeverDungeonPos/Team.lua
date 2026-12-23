-- 隊友：每個人的插件把自己的位置告訴隊伍（插件之間的隱藏訊息，聊天框看不到），手冊的副本地圖上就看得到彼此。
-- 遊戲在副本裡不說隊友在哪，所以對方也要裝這個插件。打首領的時候遊戲不讓插件互傳：點先停在最後的地方，打完就接上。
-- 另外：有人在小地圖點標點，也在手冊的地圖上畫出來（這個對方不用裝）。
local _, ns = ...
local Team = {}
ns.Team = Team

local PREFIX = "FDPos"
local OFF = 3               -- 別人推算的我、跟真的我差超過 3 碼才再說一次（直直跑、站著不動就不用說）
local AHEAD = 2.5           -- 照他最後說的方向最多往前推幾秒
local STILL = 5             -- 沒什麼變也隔幾秒說一次（剛打開地圖的人才看得到）
local LONELY = 12           -- 隊伍裡還沒聽到別人也裝：少說一點
local BURST, RATE = 5, 0.8  -- 遊戲讓一個插件連發 10 則，之後一秒 1 則；留一點餘裕
local OLD, GONE = 12, 60    -- 幾秒沒消息就變淡、就拿掉
local MARK = 8              -- 標點在地圖上留幾秒
local DOT = "WhiteCircle-RaidBlips"     -- 遊戲自己的地圖畫隊友用的那兩種圓點
local RING = "WhiteDotCircle-RaidBlips"

local secret = issecretvalue or function() return false end
local min, max, abs = math.min, math.max, math.abs

local peers, marks = {}, {} -- peers[誰] = { map, x, y, z, vx, vy, t, … }；marks = 有人點的標點。誰＝遊戲給的 guid（1.60.2 起才有），不然就用名字
Team.peers, Team.marks = peers, marks
local heard = false         -- 隊伍裡聽到過別人
local sent = { t = -99 }
local tokens, filled, hold = BURST, 0, 0
local shut, opened = nil, -99 -- 遊戲正在擋插件互傳（從幾點開始）、上次放行是幾點
Team.count = {}             -- 給紀錄看：說了幾則、聽到幾則、被擋幾次、鎖住幾秒

local function text(v) return not secret(v) and type(v) == "string" and v ~= "" and v or nil end
local function on() return ns.db and ns.db.team ~= false end
local function add(what, n) Team.count[what] = (Team.count[what] or 0) + (n or 1) end

-- ===== 隊伍裡誰是誰 =====
local function channel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    return IsInRaid() and "RAID" or IsInGroup() and "PARTY" or nil
end

-- 名字拆成幾段：永恆的名字是「名 姓」兩段，別的版本是「名-伺服器」
local function split(a, b)
    local out = {}
    for w in ((text(a) or "") .. " " .. (text(b) or "")):lower():gmatch("[^ %-]+") do out[#out + 1] = w end
    return out
end

local function same(a, b) -- 一個是另一個的開頭 → 同一個人；回傳對上幾段
    local n = min(#a, #b)
    for i = 1, n do if a[i] ~= b[i] then return 0 end end
    return n
end

local known = {}
local function unitOf(sender, guid)
    local key = guid or sender
    if known[key] then return known[key] end
    local parts = split(sender)
    local best, most, twice = nil, 0, false
    local raid = IsInRaid()
    for i = 1, raid and GetNumGroupMembers() or 4 do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) then
            local n = guid and text(UnitGUID(unit)) == guid and 99 or same(parts, split(UnitName(unit)))
            if n > most then best, most, twice = unit, n, false elseif n > 0 and n == most then twice = true end
        end
    end
    if guid and guid == text(UnitGUID("player")) or same(parts, split(UnitName("player"))) >= most then return end -- 自己的回音
    if twice then return end
    known[key] = best
    return best
end

function Team.Roster() -- 隊伍有變
    wipe(known)
    if not IsInGroup() then wipe(peers); heard = false end
end

-- ===== 說 =====
local function locked()
    local ask = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    local ok, v = pcall(ask or error)
    return ok and v == true
end

local function tell(msg, now)
    tokens, filled = min(BURST, tokens + (now - filled) * RATE), now
    local ch = channel()
    if not ch or shut or tokens < 1 or now < hold then return end
    tokens = tokens - 1
    local ok, r = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, ch)
    if ok and (r == nil or r == true or r == 0) then add("說") return true end
    hold = now + 3
    add("沒說成 " .. (ok and tostring(r) or "報錯"))
end

-- 照他說的方向和速度往前推（說的人也用同一個算法，看別人推得準不準）
local function ahead(p, now)
    local k = min(now - p.t, AHEAD)
    return p.x + p.vx * k, p.y + p.vy * k
end

-- 副本裡一秒叫四次：我在哪、往哪走（一秒幾碼）
function Team.Tick(now, map, x, y, z, vx, vy)
    if locked() then
        if not shut then shut = now; ns.Log.Event("遊戲擋住插件互傳") end
    elseif shut then
        add("鎖住秒數", now - shut)
        shut, opened = nil, now
        ns.Log.Event("插件互傳恢復")
    end
    if not x or not on() then return end
    local dt, off = now - sent.t, 0
    if sent.map ~= map then off = 1e9
    elseif sent.x then local sx, sy = ahead(sent, now); off = max(abs(x - sx), abs(y - sy)) end
    if dt < 0.35 or (heard and off < OFF and dt < STILL) or (not heard and dt < LONELY) then return end
    if abs(vx) + abs(vy) < 0.5 then vx, vy = 0, 0 end
    if tell(("1 %d %.1f %.1f %.1f %.1f %.1f"):format(map, x, y, z or 0, vx, vy), now) then
        sent.t, sent.map, sent.x, sent.y, sent.vx, sent.vy = now, map, x, y, vx, vy
    end
end

function Team.Leave(now) -- 出副本：叫大家把我的點拿掉
    sent = { t = -99 }
    if on() and heard then tell("0", now) end
end

-- ===== 聽 =====
local function markAt(map, x, y, z, now, who, guid)
    for _, q in ipairs(marks) do
        if q.map == map and now - q.t < 4 and abs(q.x - x) + abs(q.y - y) < 20 then
            if not q.who then q.who, q.guid = who, guid end
            return
        end
    end
    marks[#marks + 1] = { map = map, x = x, y = y, z = z, t = now, who = who, guid = guid }
    if #marks > 5 then table.remove(marks, 1) end
end

function Team.Hear(prefix, msg, _, sender, _, _, _, _, _, guid)
    if text(prefix) ~= PREFIX then return end
    msg, sender, guid = text(msg), text(sender), text(guid) -- 1.60.2 起多給 guid
    local unit = msg and sender and unitOf(sender, guid)
    if not unit then return end
    local now = GetTime()
    if not heard then -- 第一次聽到隊友 → 我也馬上說一次
        heard, sent.t = true, min(sent.t, now - LONELY)
        ns.Log.Event("聽到隊友")
        if not ns.db.met then
            ns.db.met = true
            ns.Say(("收到隊友「%s」的位置 ✓ 手冊的副本地圖上會有他的點。"):format(text((UnitName(unit))) or "?"))
        end
    end
    local key = guid or sender
    if msg == "0" then peers[key] = nil return end
    local kind, rest = msg:match("^(%d) (.+)$")
    local v = {}
    for w in (rest or ""):gmatch("%S+") do v[#v + 1] = ns.Number(tonumber(w)) end
    local map, x, y, z, vx, vy = unpack(v)
    if not z or abs(x) > 2e4 or abs(y) > 2e4 then return end
    add("聽到")
    if kind == "2" then return markAt(map, x, y, z, now, sender, guid) end
    if kind ~= "1" then return end
    local p, ox, oy = peers[key], 0, 0
    if p and p.map == map then -- 從現在畫的地方慢慢移到新的地方，不要用跳的
        local px, py = Team.Where(p, now)
        if abs(px - x) + abs(py - y) < 40 then ox, oy = px - x, py - y end
    end
    vx, vy = vx or 0, vy or 0
    if vx * vx + vy * vy > 900 then vx, vy = 0, 0 end
    peers[key] = { map = map, x = x, y = y, z = z, vx = vx, vy = vy, t = now, ox = ox, oy = oy, who = sender, guid = guid }
end

function Team.Where(p, now) -- 現在要把他畫在哪
    local x, y = ahead(p, now)
    local k = max(0, 1 - (now - p.t) / 0.4)
    return x + p.ox * k, y + p.oy * k
end

-- 小地圖上出現新的標點：mine＝是我點的（告訴隊友是誰點的）
function Team.Mark(now, map, x, y, z, mine)
    markAt(map, x, y, z, now, mine and "我" or nil)
    if mine and on() then tell(("2 %d %.1f %.1f %.1f"):format(map, x, y, z or 0), now) end
end

-- ===== 畫（手冊每 0.1 秒更新它自己的「你」，跟著它畫） =====
local pools = setmetatable({}, { __mode = "k" }) -- 每張地圖自己的一組點
Team.pools = pools

local function pin(pool, i, canvas)
    local f = pool[i]
    if not f then
        f = CreateFrame("Frame", nil, canvas)
        f.dot = f:CreateTexture(nil, "OVERLAY")
        f.dot:SetPoint("CENTER")
        f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        local font, size = f.name:GetFont()
        if font then f.name:SetFont(font, size or 10, "OUTLINE") end
        f.name:SetPoint("TOP", f, "BOTTOM", 0, 1)
        pool[i] = f
    end
    return f
end

local function put(f, view, px, py, size, art, r, g, b, alpha, label)
    local canvas = view.canvas
    local s = (UIParent:GetEffectiveScale() or 1) / (canvas:GetEffectiveScale() or 1) -- 地圖放大縮小，點和字都一樣大
    f:SetScale(s)
    f:SetSize(size, size)
    f:SetFrameLevel((canvas:GetFrameLevel() or 1) + 19)
    f:ClearAllPoints()
    f:SetPoint("CENTER", canvas, "CENTER", (px - 0.5) * canvas:GetWidth() / s, (0.5 - py) * canvas:GetHeight() / s)
    f.dot:SetAtlas(art)
    f.dot:SetSize(size, size)
    f.dot:SetVertexColor(r, g, b)
    f.name:SetText(label or "")
    f.name:SetTextColor(r, g, b)
    f:SetAlpha(alpha)
    f:Show()
end

local function who(unit)
    local _, class = UnitClass(unit)
    local c = text(class) and RAID_CLASS_COLORS[class]
    if UnitIsDeadOrGhost(unit) then c = { r = 0.6, g = 0.6, b = 0.6 } end
    c = c or { r = 1, g = 1, b = 1 }
    return text((UnitName(unit))) or "?", c.r, c.g, c.b
end

local LEVEL = { [-1] = "（樓下）", [0] = "", [1] = "（樓上）" }
function Team.Draw(view)
    local canvas, id, floor = view.canvas, view.__mpId, view.__mpFloor
    if not canvas or (not pools[view] and not next(peers) and not marks[1]) then return end
    local pool, n = pools[view] or {}, 0
    pools[view] = pool
    if on() and id and canvas:IsVisible() and (canvas:GetWidth() or 0) > 1 then
        local now, raid = GetTime(), IsInRaid()
        local small = ns.Ground.IsMini(view) and 0.8 or 1
        for key, p in pairs(peers) do
            local unit = unitOf(p.who, p.guid)
            local quiet = shut and 0 or now - max(p.t, opened) -- 遊戲擋著的時候不算他沒消息
            if not unit or quiet > GONE then
                peers[key] = nil
            else
                local x, y = Team.Where(p, now)
                local px, py, level = ns.Ground.ToPicture(p.map, id, floor, x, y, p.z)
                if px and px > -0.02 and px < 1.02 and py > -0.02 and py < 1.02 then
                    n = n + 1
                    local name, r, g, b = who(unit)
                    put(pin(pool, n, canvas), view, px, py, 15 * small, DOT, r, g, b,
                        (now - p.t > OLD or level ~= 0) and 0.5 or 1, not raid and name .. LEVEL[level] or nil)
                end
            end
        end
        for i = #marks, 1, -1 do
            local q = marks[i]
            local age = now - q.t
            if age > MARK then
                table.remove(marks, i)
            else
                local px, py = ns.Ground.ToPicture(q.map, id, floor, q.x, q.y, q.z)
                if px and px > -0.02 and px < 1.02 and py > -0.02 and py < 1.02 then
                    n = n + 1
                    local unit = q.who and q.who ~= "我" and unitOf(q.who, q.guid)
                    put(pin(pool, n, canvas), view, px, py, (20 + 8 * abs(math.sin(age * 4))) * small, RING, 1, 0.82, 0.1,
                        min(1, MARK - age), unit and who(unit) .. "點的" or q.who == "我" and "你點的" or "有人點的")
                end
            end
        end
    end
    for i = n + 1, #pool do pool[i]:Hide() end
end

-- 誰有裝、多久前聽到（/副本定位 會說）
function Team.Status()
    if not IsInGroup() then return "沒有隊伍" end
    if not on() then return "關（/副本定位 隊友 可以打開）" end
    local out = {}
    for _, p in pairs(peers) do
        local unit = unitOf(p.who, p.guid)
        if unit then out[#out + 1] = ("%s（%d 秒前）"):format(who(unit), GetTime() - p.t) end
    end
    return (out[1] and table.concat(out, "、") or "還沒聽到任何人（對方也要裝「副本定位」、人在副本裡）") .. (shut and "；現在遊戲擋著不讓插件互傳" or "")
end

function Team.Login()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    local df = ns.Ground.Book()
    local MP = df and df.MapPlayer
    if type(MP) == "table" and type(MP.Sync) == "function" then hooksecurefunc(MP, "Sync", Team.Draw) end
end
