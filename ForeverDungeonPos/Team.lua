-- 隊友：手冊的副本地圖上看得到彼此。遊戲在副本裡不說隊友在哪，所以每個人的插件自己算，用插件之間的隱藏訊息告訴隊伍（聊天框看不到）。
-- 訊息只有四種：
--   3 副本 哪張圖        我打開地圖了，請大家說在哪（看著的時候 10 秒問一次；沒有人問就都不說話）
--   1 副本 x y z vx vy 秒 我在這裡、往這邊走，最多照這個方向推幾秒（有人問之後 25 秒內才說）
--   4 副本 原因          我有裝，但現在不知道自己在哪
--   0                    我出副本了
-- 打首領的時候遊戲不讓插件互傳：點先停在最後的地方，打完就接上。
-- 隊友沒裝這個、但開著 Twinmap：它自己會說（TwinmapF「2 副本 x y 第幾層」），一樣畫出來。
local _, ns = ...
local Team = {}
ns.Team = Team

local PREFIX, TWIN = "FDPos", "TwinmapF"
local ASK, KEEP = 10, 25    -- 幾秒問一次；有人問之後，幾秒內要一直說
local OFF, STILL = 3, 8     -- 別人推算的我、跟真的我差超過 3 碼才再說一次；沒什麼變也 8 秒說一次
local AHEAD = 2.5           -- 照他最後說的方向最多往前推幾秒
local BURST, RATE = 5, 0.8  -- 遊戲讓一個插件連發 10 則，之後一秒 1 則；留一點餘裕
local OLD, GONE = 12, 60    -- 幾秒沒消息就變淡、就拿掉
local DOT = "WhiteCircle-RaidBlips" -- 遊戲自己的地圖畫隊友用的圓點
local WHY = { "沒有裝無限副本手冊", "這版遊戲不讓插件知道位置，要另外開 Twinmap", "手冊還沒算出來", "正在打怪", "手冊的定位開不起來（開著世界地圖？）", "他把背後定位關掉了",
    "團隊裡要自己開著地圖才會算" }

local secret = issecretvalue or function() return false end
local min, max, abs = math.min, math.max, math.abs

local peers = {}            -- peers[誰] = { map, x, y, z, vx, vy, t, … }；誰＝遊戲給的 guid（1.60.2 起才有），不然就用名字
local mute = {}             -- mute[誰] = 有裝但不知道自己在哪：{ who, guid, why, t }
local look = { t = -99 }    -- 我最後一次看著哪張副本地圖
local asked = { t = -99 }   -- 我最後一次問
local want = { till = -99 } -- 有隊友想知道：map, slug, 從幾點, 到幾點
local sent = { t = -99 }    -- 我最後一次說的
local tokens, filled, hold = BURST, 0, 0
local shut, opened = nil, -99 -- 遊戲正在擋插件互傳（從幾點開始）、上次放行是幾點
Team.peers = peers

local function text(v) return not secret(v) and type(v) == "string" and v ~= "" and v or nil end
local function on() return ns.db and ns.db.team ~= false end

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
    if not IsInGroup() then wipe(peers); wipe(mute); want = { till = -99 } end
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
    if ok and (r == nil or r == true or r == 0) then ns.Log.Count("說") return true end
    hold = now + 1.5
    ns.Log.Count("沒說成 " .. (ok and tostring(r) or "報錯"))
end

-- 照他說的方向和速度往前推（說的人也用同一個算法，看別人推得準不準）
local function ahead(p, now)
    local k = min(now - p.t, p.most)
    return p.x + p.vx * k, p.y + p.vy * k
end

-- 有隊友正在看這個副本的地圖嗎：是、他看的是哪一張
function Team.Wanted(now, map)
    if on() and want.map == map and now < want.till then return true, want.slug end
end

-- 在隊伍裡一秒叫四次。map＝我在哪個副本（在外面＝nil）；x～vy＝我在哪、一秒往哪走幾碼；most＝可以照這個方向推幾秒；why＝不知道的話是為什麼
function Team.Tick(now, map, x, y, z, vx, vy, most, why)
    if locked() then
        if not shut then shut = now; ns.Log.Event("遊戲擋住插件互傳") end
    elseif shut then
        shut, opened = nil, now
        ns.Log.Event("插件互傳恢復")
    end
    if not on() then return end
    if now - look.t < 0.5 then -- 我正在看：問大家
        local m = ns.Ground.MapOf(look.slug)
        if m and (m ~= asked.map or now - asked.t >= ASK) and tell(("3 %d %s"):format(m, look.slug), now) then asked.map, asked.t = m, now end
    end
    if not map or not Team.Wanted(now, map) then return end
    if not x then
        if now - want.since > 5 and now - (want.said or -99) > 12 and tell(("4 %d %d"):format(map, why or 3), now) then want.said = now end
        return
    end
    local dt, off = now - sent.t, 1e9
    if sent.map == map then local sx, sy = ahead(sent, now); off = max(abs(x - sx), abs(y - sy)) end
    if dt < 0.35 or off < OFF and dt < STILL then return end
    if abs(vx) + abs(vy) < 0.5 then vx, vy = 0, 0 end
    most = most or AHEAD
    if tell(("1 %d %.1f %.1f %.1f %.1f %.1f %.1f"):format(map, x, y, z or 0, vx, vy, most), now) then
        sent = { t = now, map = map, x = x, y = y, vx = vx, vy = vy, most = most }
    end
end

function Team.Leave(now) -- 出副本：叫大家把我的點拿掉
    if on() and sent.map then tell("0", now) end
    sent, want = { t = -99 }, { till = -99 }
end

-- ===== 聽 =====
local function wish(now, map, slug) -- 有隊友想知道大家在哪
    if want.map ~= map or now > want.till then want = { map = map, since = now }; ns.Log.Event("有隊友在看地圖") end
    want.till, want.slug = now + KEEP, slug or want.slug
end

function Team.Where(p, now) -- 現在要把他畫在哪
    local x, y = ahead(p, now)
    local k = max(0, 1 - (now - p.t) / 0.4)
    return x + p.ox * k, y + p.oy * k
end

local function put(key, now, map, x, y, z, vx, vy, sender, guid, most, app)
    local p, ox, oy = peers[key], 0, 0
    if p and p.map == map then -- 從現在畫的地方慢慢移到新的地方，不要用跳的
        local px, py = Team.Where(p, now)
        if abs(px - x) + abs(py - y) < 40 then ox, oy = px - x, py - y end
    end
    if vx * vx + vy * vy > 900 then vx, vy = 0, 0 end
    peers[key] = { map = map, x = x, y = y, z = z, vx = vx, vy = vy, t = now, ox = ox, oy = oy, who = sender, guid = guid, most = most, app = app }
    mute[key] = nil
end

function Team.Hear(prefix, msg, _, sender, _, _, _, _, _, guid)
    prefix = text(prefix)
    if prefix ~= PREFIX and prefix ~= TWIN then return end
    msg, sender, guid = text(msg), text(sender), text(guid) -- 1.60.2 起多給 guid
    local unit = msg and sender and unitOf(sender, guid)
    if not unit then return end
    local now, key = GetTime(), guid or sender
    if msg == "0" then peers[key], mute[key] = nil, nil return end
    local kind, rest = msg:match("^(%d) (.+)$")
    local v, last = {}, nil
    for w in (rest or ""):gmatch("%S+") do last = w; v[#v + 1] = ns.Number(tonumber(w)) end
    local map, x, y, z, vx, vy, most = unpack(v)
    if not map then return end
    if prefix == TWIN then
        local p = peers[key]
        if kind ~= "2" or not y or abs(x) > 2e4 or abs(y) > 2e4 or p and not p.app and now - p.t < 4 then return end -- 他自己這個插件說的比較準
        local dt = p and p.map == map and now - p.t or 9
        local dx, dy = dt < 5 and x - p.x or 0, dt < 5 and y - p.y or 0
        if abs(dx) + abs(dy) < 1.5 or dt < 0.5 then dx, dy = 0, 0 end
        local old, miss = p and p.map == map and p or {}, nil
        z, miss = ns.Ground.Height(map, x, y, z, old.x, old.y, old.z, old.miss)
        put(key, now, map, x, y, z, dx / dt, dy / dt, sender, guid, 1.2, true)
        peers[key].miss = miss
    elseif kind == "3" then
        wish(now, map, last)
        sent.t = -99 -- 馬上說一次：他可能剛打開
        return
    elseif kind == "4" then
        mute[key] = { who = sender, guid = guid, why = WHY[x or 3] or WHY[3], t = now }
        if peers[key] then peers[key].there = now end -- 人還在、只是現在算不出來：點留在最後的地方（變淡）
        return
    elseif kind == "1" and z and abs(x) < 2e4 and abs(y) < 2e4 then
        put(key, now, map, x, y, z, vx or 0, vy or 0, sender, guid, max(0, min(most or AHEAD, AHEAD)))
        if not most then wish(now, map) end -- 0.2 版（沒說推幾秒）不會問：它在說話就是地圖開著，當作他想知道
    else
        return
    end
    ns.Log.Count("聽到")
    if not ns.db.met then
        ns.db.met = true
        ns.Say(("收到隊友「%s」的位置 ✓ 手冊的副本地圖上會有他的點。"):format(text((UnitName(unit))) or "?"))
    end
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
        f.dot:SetAtlas(DOT)
        f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        local font, size = f.name:GetFont()
        if font then f.name:SetFont(font, size or 10, "OUTLINE") end
        f.name:SetPoint("TOP", f, "BOTTOM", 0, 1)
        pool[i] = f
    end
    return f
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
    if not canvas then return end
    local shown = on() and id and canvas:IsVisible() and (canvas:GetWidth() or 0) > 1
    if shown then look.t, look.slug = GetTime(), id end
    if not pools[view] and not next(peers) then return end
    local pool, n = pools[view] or {}, 0
    pools[view] = pool
    if shown then
        local now, raid = GetTime(), IsInRaid()
        local size = ns.Ground.IsMini(view) and 12 or 15
        local s = (UIParent:GetEffectiveScale() or 1) / (canvas:GetEffectiveScale() or 1) -- 地圖放大縮小，點和字都一樣大
        for key, p in pairs(peers) do
            local unit = unitOf(p.who, p.guid)
            local quiet = shut and 0 or now - max(p.t, p.there or 0, opened) -- 遊戲擋著的時候不算他沒消息
            if not unit or quiet > GONE then
                peers[key] = nil
            else
                local x, y = Team.Where(p, now)
                local px, py, level = ns.Ground.ToPicture(p.map, id, floor, x, y, p.z)
                if px and px > -0.02 and px < 1.02 and py > -0.02 and py < 1.02 then
                    n = n + 1
                    local f, name, r, g, b = pin(pool, n, canvas), who(unit)
                    f:SetScale(s)
                    f:SetSize(size, size)
                    f:SetFrameLevel((canvas:GetFrameLevel() or 1) + 19)
                    f:ClearAllPoints()
                    f:SetPoint("CENTER", canvas, "CENTER", (px - 0.5) * canvas:GetWidth() / s, (0.5 - py) * canvas:GetHeight() / s)
                    f.dot:SetSize(size, size)
                    f.dot:SetVertexColor(r, g, b)
                    f.name:SetText(raid and "" or name .. LEVEL[level])
                    f.name:SetTextColor(r, g, b)
                    f:SetAlpha((now - p.t > OLD or level ~= 0) and 0.5 or 1)
                    f:Show()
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
    local out, now = {}, GetTime()
    for _, p in pairs(peers) do
        local unit = unitOf(p.who, p.guid)
        if unit then out[#out + 1] = ("%s（%d 秒前）"):format(who(unit), now - p.t) end
    end
    for _, p in pairs(mute) do
        local unit = unitOf(p.who, p.guid)
        if unit and now - p.t < 60 then out[#out + 1] = ("%s（有裝，不知道自己在哪：%s）"):format(who(unit), p.why) end
    end
    return (out[1] and table.concat(out, "、") or "還沒聽到任何人。先打開手冊的副本地圖等幾秒再看；對方也要裝「副本定位」和手冊、人在副本裡")
        .. (shut and "；現在遊戲擋著不讓插件互傳" or "")
end

function Team.Login()
    for _, p in ipairs({ PREFIX, TWIN }) do
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, p) end
    end
    local df = ns.Ground.Book()
    local MP = df and df.MapPlayer
    if type(MP) == "table" and type(MP.Sync) == "function" then hooksecurefunc(MP, "Sync", Team.Draw) end
end
