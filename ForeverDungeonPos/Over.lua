-- 把遊戲自己的小地圖疊到手冊的地圖上：一樣的比例、一樣北朝上。小地圖中間的箭頭是遊戲畫的，永遠是你真的在的地方。
-- 小地圖沒有地形的地方是黑的，遊戲不准插件拿掉。所以在它上面用「加亮」的方式，把手冊的底圖同樣濃淡再畫一次：
--   黑的＋底圖＝原本的底圖（看起來就是透明的），地形＋底圖＝你附近的地板亮起來。邊緣慢慢淡掉，不會有一圈框。
-- 知道你在哪（手冊自己算的、Twinmap）→ 直接疊在那裡；一時不知道 → 先放回右上角，知道了再疊；沿路線推的（改版後）→ 按住拖到地形吻合，放開就從那裡繼續推。
-- 遊戲只有一個小地圖（插件不能再做一個），所以是借右上角那個來用：收起來、關地圖、出副本、登出都會原樣放回去。打怪中不借，還隨時可以還。
local _, ns = ...
local Over = {}
ns.Over = Over

local ALPHA, DRAG = 0.9, 0.6      -- 疊著的時候、拖的時候地板多亮
local LEAST, MOST = 0.38, 0.8     -- 小地圖的直徑佔視窗短邊的幾成：太大就放大一級、太小就縮小一級
local DISC = "WhiteCircle-RaidBlips"
local SOFT = "Interface\\AddOns\\ForeverDungeonPos\\soft" -- 小地圖改成這個形狀：圓的，邊緣慢慢淡掉
local LENS = "Interface\\AddOns\\ForeverDungeonPos\\lens" -- 補底圖用的：一樣的圓，中間箭頭那一點少補一些，箭頭才看得清楚
local min, max, abs = math.min, math.max, math.abs

local on = false                  -- 要不要疊
local lent                        -- 小地圖原本的樣子（借來的時候才有）
local shape, cutting              -- 小地圖原本的形狀（別的插件可能改成方的）；正在換形狀的是我自己
local base, grip, watch, glass    -- 小地圖的新家；按住拖用的透明蓋子；一直看著要不要放回去；補底圖的那一片
local seat                        -- 現在疊在哪張地圖：{ view, map, slug, floor, px, py, level = 地圖原本第幾層 }
local pull                        -- 正在拖：{ 游標 x, y, 開始時的 px, py }
local seen, said = -9, false
local radii = {}                  -- 小地圖每一級看得到幾碼（室內室外不一樣，看到就記）

local function ui() return UIParent:GetEffectiveScale() or 1 end
local function cursor()
    local x, y = GetCursorPosition()
    return x / ui(), y / ui()
end
local function stuck() return InCombatLockdown() and Minimap:IsProtected() and true or false end -- 打怪中遊戲不准動它（平常不會，除非別的插件把受保護的東西掛上去）
local get = C_CVar and C_CVar.GetCVar or GetCVar
local set = C_CVar and C_CVar.SetCVar or SetCVar

-- ===== 形狀 =====
local function cut(file)
    cutting = true
    pcall(Minimap.SetMaskTexture, Minimap, file)
    cutting = nil
end
hooksecurefunc(Minimap, "SetMaskTexture", function(_, file)
    if cutting then return end
    shape = file
    if lent then cut(SOFT) end -- 疊著的時候別人（例：遊戲重設小地圖）改了形狀：記下來，先維持我們的
end)
local function round() -- 原本的形狀：看過別人換就用那個；沒看過，方的問得出來，不然就是遊戲自己的圓形
    local ok, kind = pcall(GetMinimapShape or error)
    return shape or ok and kind == "SQUARE" and "Interface\\ChatFrame\\ChatFrameBackground" or "ui-hud-minimap-frame-generic-mask"
end

-- ===== 借、還 =====
local function borrow()
    local points = {}
    for i = 1, Minimap:GetNumPoints() or 0 do points[i] = { Minimap:GetPoint(i) } end
    lent = { parent = Minimap:GetParent(), points = points, w = Minimap:GetWidth(), h = Minimap:GetHeight(), scale = Minimap:GetScale(), alpha = Minimap:GetAlpha(),
        strata = Minimap:GetFrameStrata(), level = Minimap:GetFrameLevel(), zoom = Minimap:GetZoom(), mouse = Minimap:IsMouseEnabled(), wheel = Minimap:IsMouseWheelEnabled(), kids = {} }
    for _, list in ipairs({ { Minimap:GetChildren() }, { Minimap:GetRegions() } }) do -- 外框、別的插件掛在小地圖邊上的小圖示：先收起來
        for _, kid in ipairs(list) do
            if kid:IsShown() and not (kid.IsProtected and kid:IsProtected()) then lent.kids[#lent.kids + 1] = kid; kid:Hide() end
        end
    end
    cut(SOFT)
    if get("rotateMinimap") == "1" then ns.db.spin = true; set("rotateMinimap", "0") end -- 手冊的地圖北朝上，小地圖不能跟著人轉
    Minimap:SetParent(base)
    Minimap:SetScale(1)
    Minimap:ClearAllPoints()
    Minimap:SetPoint("CENTER", base, "CENTER")
    Minimap:EnableMouse(false)
    Minimap:EnableMouseWheel(false)
    ns.Log.Event("小地圖疊上去")
end

function Over.Straight() -- 轉動的設定還回去（上次沒還成就登入時再還）
    if ns.db.spin then ns.db.spin = nil; set("rotateMinimap", "1") end
end

local function giveBack()
    if lent and stuck() then return end -- 打完再還（watch 會一直試）
    if seat then
        if seat.level then seat.view.canvas:SetFrameLevel(seat.level) end
        if seat.view.__mpMark then seat.view.__mpMark:SetAlpha(1) end
        seat = nil
    end
    pull = nil
    if base then base:Hide() end
    if not lent then return end
    local o = lent
    lent = nil
    Minimap:SetParent(o.parent)
    cut(round())
    Minimap:SetScale(o.scale)
    Minimap:SetFrameStrata(o.strata)
    Minimap:SetFrameLevel(o.level)
    Minimap:ClearAllPoints()
    for _, p in ipairs(o.points) do Minimap:SetPoint(unpack(p, 1, 5)) end
    Minimap:SetSize(o.w, o.h)
    Minimap:SetZoom(o.zoom == 0 and 1 or 0) -- 換過大小要動一下縮放，遊戲才會重畫
    Minimap:SetZoom(o.zoom)
    Minimap:SetAlpha(o.alpha)
    Minimap:EnableMouse(o.mouse)
    Minimap:EnableMouseWheel(o.wheel)
    for _, kid in ipairs(o.kids) do kid:Show() end
    Over.Straight()
    ns.Log.Event("小地圖放回去")
end

-- ===== 疊在哪、多大 =====
local function place()
    local canvas = seat.view.canvas
    local k = (canvas:GetEffectiveScale() or 1) / ui()
    base:ClearAllPoints()
    base:SetPoint("CENTER", canvas, "CENTER", (seat.px - 0.5) * canvas:GetWidth() * k, (0.5 - seat.py) * canvas:GetHeight() * k)
end

local function size()
    local view = seat.view
    local canvas, stage = view.canvas, view.canvas:GetParent()
    local _, _, wide, high = ns.Ground.ToWorld(seat.map, seat.slug, seat.floor, seat.px, seat.py)
    local radius = C_Minimap and C_Minimap.GetViewRadius and ns.Number(C_Minimap.GetViewRadius())
    if not wide or not radius or radius <= 0 then return false end
    local across = radius * (wide * canvas:GetWidth() + high * canvas:GetHeight()) * (canvas:GetEffectiveScale() or 1) / ui() -- 手冊的圖橫的直的差一點點，取中間
    local room = min(stage:GetWidth(), stage:GetHeight()) * (stage:GetEffectiveScale() or 1) / ui()
    local zoom, most = Minimap:GetZoom(), (Minimap:GetZoomLevels() or 6) - 1
    radii[zoom] = radius
    if across > MOST * room and zoom < most then
        Minimap:SetZoom(zoom + 1)
    elseif zoom > 0 and across < LEAST * room and (radii[zoom - 1] or 0) * across / radius <= MOST * room then
        Minimap:SetZoom(zoom - 1)
    end
    if abs((Minimap:GetWidth() or 0) - across) > 1 then
        base:SetSize(across, across)
        Minimap:SetSize(across, across)
        zoom = Minimap:GetZoom()
        Minimap:SetZoom(zoom == 0 and 1 or zoom - 1)
        Minimap:SetZoom(zoom)
    end
    return true
end

-- 圖上的「你」現在是照路線推的（改版後才會）：不準、可以拖。不是的話就是遊戲或 Twinmap 說的
local function rough() return ns.Pushing() and ns.Track.App() == nil end

-- 補底圖：手冊的底圖有幾塊就蓋幾塊，跟著它一起動
local function patch()
    local view, n = seat.view, 0
    local function copy(t)
        local file = t and t:IsShown() and t:GetTexture()
        if not file then return end
        n = n + 1
        local c = glass[n]
        if not c then
            c = glass:CreateTexture(nil, "BACKGROUND")
            c:SetBlendMode("ADD")
            c:AddMaskTexture(glass.lens)
            glass[n] = c
        end
        if c.file ~= file then c.file = file; c:SetTexture(file) end
        if c.under ~= t then c.under = t; c:ClearAllPoints(); c:SetAllPoints(t) end
        c:SetTexCoord(t:GetTexCoord())
        c:SetVertexColor(t:GetVertexColor())
        c:Show()
    end
    for _, t in ipairs(view.tiles or {}) do copy(t) end
    copy(view.custom or view.customTex)
    for i = n + 1, #glass do glass[i]:Hide() end
end
local function bright(a) Minimap:SetAlpha(a); glass:SetAlpha(a) end -- 兩層一定要一樣濃，黑的才會剛好補回來

local function build()
    base = CreateFrame("Frame", nil, UIParent)
    base:Hide()
    glass = CreateFrame("Frame", nil, base)
    glass:SetAllPoints()
    glass.lens = glass:CreateMaskTexture()
    glass.lens:SetTexture(LENS, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    glass.lens:SetAllPoints()
    grip = CreateFrame("Frame", nil, base)
    grip:SetAllPoints()
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or not seat then return end
        local x, y = cursor()
        pull = { x = x, y = y, px = seat.px, py = seat.py }
        bright(DRAG)
    end)
    local function drop()
        if not pull or not seat then return end
        pull = nil
        bright(ALPHA)
        ns.Walk.Set(seat.map, seat.slug, seat.floor, seat.px, seat.py, "拖的")
    end
    grip:SetScript("OnMouseUp", drop)
    grip:SetScript("OnHide", drop)
    watch = CreateFrame("Frame")
    watch:SetScript("OnUpdate", function()
        if not lent then return end
        if not on or not seat or GetTime() - seen > 0.4 or not seat.view.canvas:IsVisible() then return giveBack() end -- 關掉了、地圖收起來了
        if not pull then return end
        local x, y = cursor()
        local canvas = seat.view.canvas
        local k = (canvas:GetEffectiveScale() or 1) / ui()
        seat.px = max(0, min(1, pull.px + (x - pull.x) / (canvas:GetWidth() * k)))
        seat.py = max(0, min(1, pull.py - (y - pull.y) / (canvas:GetHeight() * k)))
        place()
    end)
end

-- 手冊每 0.1 秒更新它的「你」，跟著它
function Over.Draw(view)
    if not on then return end
    local canvas, slug, floor = view.canvas, view.__mpId, view.__mpFloor
    if not canvas or not slug or not canvas:IsVisible() or (canvas:GetWidth() or 0) <= 1 then return end
    if seat and seat.view ~= view and seat.view.canvas:IsVisible() and GetTime() - seen < 0.3 then return end -- 已經疊在另一張開著的地圖
    local map = ns.Here()
    if not map or ns.Ground.MapOf(slug) ~= map or not ns.Ground.ToWorld(map, slug, floor, 0.5, 0.5) then return end -- 這張圖沒對過座標：不疊（借走的 0.4 秒後放回去）
    local px, py = ns.Number(view.__mpPx), ns.Number(view.__mpPy)
    if not (px and py) and not rough() then return end -- 現在不知道你在哪：不疊，免得箭頭放在錯的地方
    if not base then build() end
    if not lent or not seat or seat.view ~= view then
        if InCombatLockdown() or lent and stuck() then return end
        giveBack()
        base:SetParent(Minimap:IsProtected() and UIParent or canvas:GetParent()) -- 放在手冊的視窗裡：超出視窗的地方會被裁掉、跟著它一起變透明
        borrow()
        seat = { view = view }
    end
    base:SetScale(ui() / (base:GetParent():GetEffectiveScale() or 1)) -- 手冊的視窗自己有縮放；這裡一律用一般介面的大小算
    seen = GetTime()
    if seat.slug ~= slug or seat.floor ~= floor then seat.slug, seat.floor, seat.px, pull = slug, floor, nil, nil end
    seat.map = map
    if not pull then seat.px, seat.py = px or seat.px or 0.5, py or seat.py or 0.5 end
    if not size() then return end
    -- 上下順序：手冊的底圖 → 小地圖 → 補的底圖 → 路線、首領。底圖往下讓一層，小地圖就放得進去
    if not seat.level then
        local level = canvas:GetFrameLevel()
        if level > 0 then seat.level = level; canvas:SetFrameLevel(level - 1) end
        base:SetFrameStrata(canvas:GetFrameStrata())
        base:SetFrameLevel(level)
        Minimap:SetFrameStrata(canvas:GetFrameStrata())
        Minimap:SetFrameLevel(level)
        glass:SetFrameLevel(level + 1) -- 跟路線同一層，但畫在最底（BACKGROUND）：路線一樣在上面
        grip:SetFrameLevel(level + 30)
    end
    grip:EnableMouse(rough())
    if view.__mpMark then view.__mpMark:SetAlpha(0) end -- 小地圖自己有箭頭（還會轉），手冊的圓點先收起來
    if not pull then bright(ALPHA) end
    patch()
    place()
    base:Show()
end

-- ===== 沿路線推的「你」：畫一圈「大概在這裡面」 =====
local rings = setmetatable({}, { __mode = "k" })
function Over.Ring(view)
    local f, canvas = rings[view], view.canvas
    local x, _, _, _, _, _, from = ns.Walk.At()
    local px, py = ns.Number(view.__mpPx), ns.Number(view.__mpPy)
    local show = x and rough() and canvas and px and py and canvas:IsVisible()
    if not show then if f then f:Hide() end return end
    if not f then
        f = CreateFrame("Frame", nil, canvas)
        f.disc = f:CreateTexture(nil, "ARTWORK")
        f.disc:SetAllPoints()
        f.disc:SetAtlas(DISC)
        f.disc:SetVertexColor(0.3, 0.9, 1, 0.22)
        rings[view] = f
    end
    local _, _, wide = ns.Ground.ToWorld(ns.Here() or 0, view.__mpId, view.__mpFloor, px, py)
    if not wide then f:Hide() return end
    local yards = min(60, (from == "拖的" and 5 or 10) + 0.25 * ns.Walk.Since())
    f:SetFrameLevel((canvas:GetFrameLevel() or 1) + 18)
    f:SetSize(2 * yards * wide * canvas:GetWidth(), 2 * yards * wide * canvas:GetWidth())
    f:ClearAllPoints()
    f:SetPoint("CENTER", canvas, "CENTER", (px - 0.5) * canvas:GetWidth(), (0.5 - py) * canvas:GetHeight())
    f:Show()
end

-- ===== 開關 =====
function Over.Toggle(want)
    if want == nil then want = not on end
    if want and not ns.Ground.Book() then return ns.Say("要先裝無限副本手冊。") end
    on = want
    ns.db.over = want or nil -- 記住：下次進副本照這次的
    if not on then giveBack() return end
    if not ns.Here() or not ns.MapOpen() then return ns.Say("好，在副本裡打開手冊的地圖就會疊上去。") end
    if InCombatLockdown() then return ns.Say("好，打完這場就疊上去。") end
    if not rough() and not ns.Track.Place(GetTime(), 0) then return ns.Say("好，手冊一找到你在哪就疊上去。") end
    if not said then
        said = true
        ns.Say("小地圖疊到手冊的地圖上了：箭頭是你，亮起來的是你附近的地板。" .. (rough() and "亮的地方跟走道對不起來，就按住拖到吻合。" or "") .. "再按一次放回右上角。")
    end
end
function Over.On() return on end
function Over.Login() on = ns.db.over == true end
Over.Release = giveBack

-- 手冊迷你地圖右下角「人物居中跟隨」那顆鈕的左邊；大張的地圖在右下角
local buttons = setmetatable({}, { __mode = "k" })
function Over.Button(view)
    local b = buttons[view]
    if not b then
        local stage = view.canvas and view.canvas:GetParent()
        if not stage then return end
        local host, beside = stage, nil
        if ns.Ground.IsMini(view) then
            local f = stage
            for _ = 1, 4 do
                f = f and f:GetParent()
                if f and f.followBtn then host, beside = f, f.followBtn break end
            end
        end
        b = CreateFrame("Button", nil, host)
        b:SetSize(24, 24)
        if beside then b:SetPoint("RIGHT", beside, "LEFT", -5, 0) else b:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -8, 8) end
        b:SetFrameLevel((beside or host):GetFrameLevel() + (beside and 0 or 40))
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b:SetScript("OnClick", function() Over.Toggle() end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("小地圖疊上來", 1, 0.82, 0)
            GameTooltip:AddLine("把遊戲的小地圖疊到這張地圖上：箭頭是你，亮起來的是你附近的地板。", 1, 1, 1, true)
            GameTooltip:AddLine((rough() and "亮的地方跟走道對不起來：按住拖到吻合。" or "") .. "再按一次放回右上角。", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        buttons[view] = b
    end
    b.icon:SetVertexColor(on and 0.4 or 1, 1, on and 0.6 or 1)
    b:SetShown(ns.Here() ~= nil and view.__mpId ~= nil and ns.Ground.MapOf(view.__mpId) == ns.Here())
end
