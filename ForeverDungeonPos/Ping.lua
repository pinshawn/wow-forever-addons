-- 讀小地圖的「標點」。
-- 標點＝在小地圖點一下的那個記號。遊戲把它釘在世界上的一個地方，Minimap:GetPingPosition() 隨時回答「標點在你的右邊／上面多遠」。
-- 單位是「小地圖畫面寬度的幾倍」，乘上畫面寬（C_Minimap.GetViewRadius 的兩倍，碼）就是碼。
-- 這支只負責讀和放標點，還有在室外（遊戲會給自己座標的地方）自己對方向和比例。
local _, ns = ...
local Ping = {}
ns.Ping = Ping

local secret = issecretvalue or function() return false end
local SOUND = 567416 -- 標點的「叮」一聲（SOUNDKIT.MAP_PING 3175）

function ns.Number(v)
    if not secret(v) and type(v) == "number" and v == v and v < math.huge and v > -math.huge then return v end
end

-- 讀數（右, 上）→ 世界（北, 西）：北 = a×右 + b×上，西 = c×右 + d×上。預設：上＝北、右＝東。
Ping.DEFAULT = { a = 0, b = 1, c = -1, d = 0 }
Ping.axes = Ping.DEFAULT

local rotates = false
function Ping.Settings()
    local ok, on = pcall(C_CVar.GetCVarBool, "rotateMinimap")
    rotates = ok and on == true
    return rotates
end

local function raw()
    local ok, x, y = pcall(Minimap.GetPingPosition, Minimap)
    if not ok then return nil, "報錯" end
    if secret(x) or secret(y) then return nil, "保密" end
    x, y = ns.Number(x), ns.Number(y)
    if not x or not y then return nil, "沒給" end
    local ok2, r = pcall(C_Minimap.GetViewRadius)
    r = ok2 and ns.Number(r)
    if not r or r <= 0 then return nil, "沒半徑" end
    return x, y, r
end

-- 小地圖設成「跟著你轉」的人：讀的那一下先叫遊戲當作不轉（同一格就放回去，畫面上看不到）
local function read()
    if not rotates then return raw() end
    pcall(C_Minimap.SetIgnoreRotateMinimap, true)
    local x, y, r = raw()
    pcall(C_Minimap.SetIgnoreRotateMinimap, false)
    return x, y, r
end
Ping.Raw = read

-- 遊戲原原本本回了什麼（寫進紀錄，出問題時看）
function Ping.Describe()
    local out = {}
    local function put(ok, ...)
        for i = 1, select("#", ...) do
            local v = select(i, ...)
            out[#out + 1] = not ok and "報錯" or secret(v) and "保密" or tostring(v)
        end
        if select("#", ...) == 0 then out[#out + 1] = "什麼都沒回" end
    end
    put(pcall(Minimap.GetPingPosition, Minimap))
    out[#out + 1] = "半徑"
    put(pcall(C_Minimap.GetViewRadius))
    return table.concat(out, " ")
end

-- 標點在你的北邊幾碼、西邊幾碼；再給半徑和原始讀數。讀不到：nil, 原因
function Ping.Read()
    local x, y, r = read()
    if not x then return nil, y end
    local u, v, m = x * 2 * r, y * 2 * r, Ping.axes
    return m.a * u + m.b * v, m.c * u + m.d * v, r, x, y
end

-- 在自己腳邊放一個標點（偏 3 個畫面點，讀數就不是 0，馬上知道有沒有放成）。單人不會送出去；在隊伍裡隊友會看到一下。
function Ping.Drop()
    if SpellIsTargeting and SpellIsTargeting() then return false end
    Ping.at = GetTime()
    if MuteSoundFile then pcall(MuteSoundFile, SOUND) end
    local ok = pcall(Minimap.PingLocation, Minimap, 3, 0)
    if UnmuteSoundFile then C_Timer.After(1, function() pcall(UnmuteSoundFile, SOUND) end) end
    return ok
end

-- 室外自己校正：人走了多少（遊戲給的座標）對上標點讀數變了多少。
local fit = { n = 0 }
Ping.fit = fit

local function clear()
    fit.last, fit.n = nil, 0
    fit.uu, fit.uv, fit.vv, fit.xu, fit.xv, fit.yu, fit.yv, fit.way, fit.miss = 0, 0, 0, 0, 0, 0, 0, 0, 0
end
clear()

-- 北 x、西 y＝現在的座標；回傳 "ok"（預設就對）、"fit"（自己算出別的方向比例）、"bad"（對不起來），還不夠就回 nil
function Ping.Calibrate(x, y, gx, gy, r)
    local u, v, was = gx * 2 * r, gy * 2 * r, fit.last
    fit.last = { x = x, y = y, u = u, v = v, r = r }
    if not was or was.r ~= r then return end
    local dx, dy, du, dv = x - was.x, y - was.y, u - was.u, v - was.v
    local way, seen = dx * dx + dy * dy, du * du + dv * dv
    if way < 0.25 or way > 900 or seen > 4 * way * 4 + 25 then return end -- 沒走、傳送、或標點換了
    local m = Ping.DEFAULT
    local ex, ey = dx + m.a * du + m.b * dv, dy + m.c * du + m.d * dv
    fit.n, fit.way, fit.miss = fit.n + 1, fit.way + way, fit.miss + ex * ex + ey * ey
    fit.uu, fit.uv, fit.vv = fit.uu + du * du, fit.uv + du * dv, fit.vv + dv * dv
    fit.xu, fit.xv, fit.yu, fit.yv = fit.xu + dx * du, fit.xv + dx * dv, fit.yu + dy * du, fit.yv + dy * dv
    if fit.n < 12 then return end
    if fit.miss < 0.01 * fit.way then
        Ping.axes, fit.state = Ping.DEFAULT, "ok"
        clear()
        return "ok"
    end
    local det = fit.uu * fit.vv - fit.uv * fit.uv
    if det < 0.02 * (fit.uu + fit.vv) ^ 2 then
        if fit.n > 400 then clear() end
        return
    end
    local a, b = -(fit.xu * fit.vv - fit.xv * fit.uv) / det, -(fit.xv * fit.uu - fit.xu * fit.uv) / det
    local c, d = -(fit.yu * fit.vv - fit.yv * fit.uv) / det, -(fit.yv * fit.uu - fit.yu * fit.uv) / det
    -- 剩下對不起來的部分（最小平方的殘差）
    local rest = fit.way + (a * fit.xu + b * fit.xv + c * fit.yu + d * fit.yv)
    if rest < 0.02 * fit.way then
        Ping.axes = { a = a, b = b, c = c, d = d }
        fit.state = "fit"
    else
        fit.state = "bad"
    end
    clear()
    return fit.state
end
