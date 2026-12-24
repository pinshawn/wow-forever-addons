-- 旗子：遊戲地圖上自己放的路標。你離它 10 碼內，遊戲會說「到了」。怎麼靠它找到你在哪，在 Find.lua；這裡只管插、聽、借、還。
-- 2026-12-24 在塑造者殿堂量過（103 支）：9 碼會說、11 碼不說；插下去同一格畫面就說；0.05 秒換一支，每次都跟得上；
--   說過一次以後要先插到遠的地方，下一次才會再說；副本裡的座標直接當成大陸上的座標來插，要插對大陸才會說。
local _, ns = ...
local Flag = {}
ns.Flag = Flag

local WORLD = { { 1, 1414, "卡林多" }, { 0, 1415, "東部王國" } } -- 大陸編號、它的地圖
local ST = C_SuperTrack
local heard, loan, mine -- 上一支旗子說了沒；跟遊戲借走的東西；現在這一下是我自己在插

local function ask(f, ...) -- 問遊戲一件事；報錯、保密都當作沒有
    local ok, a, b = pcall(f or error, ...)
    if not ok or issecretvalue and (issecretvalue(a) or issecretvalue(b)) then return end
    return a, b
end

-- ===== 插 =====
local function pos(world, x, y, map) -- 世界上的一點 → 地圖上的位置（0～1）
    local ok, _, p = pcall(C_Map.GetMapPosFromWorldPos, world[1], CreateVector2D(x, y), map)
    if ok and p then return p.x, p.y end
end

local function spot(world, x, y) -- 這一點要插在哪張地圖的哪裡
    if world.whole == nil then -- 整塊大陸的地圖能插就都插在那張，算一次對法就好
        local u0, v0 = pos(world, 0, 0, world[2])
        local u1, v1 = pos(world, 1000, 1000, world[2])
        if not u0 or not u1 then return end -- 地圖還沒讀好：下次再算
        world.whole = ask(C_Map.CanSetUserWaypointOnMap, world[2]) == true and { u0, (u1 - u0) / 1000, v0, (v1 - v0) / 1000 } or false
    end
    local w = world.whole
    if w then return world[2], w[1] + w[2] * y, w[3] + w[4] * x end
    local u, v = pos(world, x, y, world[2])
    local info = u and ask(C_Map.GetMapInfoAtPosition, world[2], u, v) -- 不行就插在那個地區的地圖
    if info and info.mapID and ask(C_Map.CanSetUserWaypointOnMap, info.mapID) == true then return info.mapID, pos(world, x, y, info.mapID) end
end

-- 插在第 world 塊大陸的（北 x, 西 y, 高 z）
function Flag.Plant(world, x, y, z)
    heard = false
    local map, u, v = spot(WORLD[world], x, y)
    if not u or u < 0 or u > 1 or v < 0 or v > 1 then return end
    local quest = ns.Number(ask(ST.GetSuperTrackedQuestID))
    if quest and quest ~= 0 then loan.quest, loan.way, loan.kind = quest, nil, nil end -- 你剛剛改追別的任務：停的時候還你這個
    ns.Log.Count("插旗")
    mine = true
    pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(map, u, v, z))
    pcall(ST.SetSuperTrackedUserWaypoint, true)
    mine = nil
end

function Flag.Heard() return heard end -- 上一支說「到了」沒
Flag.WORLD = WORLD

-- ===== 借、還 =====
-- 別的插件看到「旗子換了」會去算路線；遊戲自己聽到「到了」可能會跳字：借的時候先不通知它們
local HUSH = { "USER_WAYPOINT_UPDATED", "NAVIGATION_DESTINATION_REACHED" }
local ear = CreateFrame("Frame")
ear:SetScript("OnEvent", function(_, event)
    if event == "NAVIGATION_DESTINATION_REACHED" then heard = true
    elseif loan and not mine then loan.point = ask(C_Map.GetUserWaypoint) end -- 不是我插的：你（或別的插件）換了旗子，停的時候還這一支
end)
pcall(ear.RegisterEvent, ear, "USER_WAYPOINT_UPDATED")
if not pcall(ear.RegisterEvent, ear, "NAVIGATION_DESTINATION_REACHED") then
    pcall(function() SuperTrackedFrame:AddDestinationReachedCallback(function() heard = true end) end) -- 遊戲 1.60.2 自己開給插件的另一個門
end

local function icon(show) -- 畫面上那個菱形標記
    local S = rawget(_G, "SuperTrackedFrame")
    if not S or not S.SetTargetAlphaForState then return end
    pcall(S.SetTargetAlphaForState, S, Enum.NavigationState.Occluded, show and 0.6 or 0)
    pcall(S.SetTargetAlphaForState, S, Enum.NavigationState.InRange, show and 1 or 0)
end

function Flag.Hush() -- 借著的時候一秒看一次：剛打開的世界地圖這種，會多出新的在聽
    for _, event in ipairs(HUSH) do
        for _, f in ipairs(GetFramesRegisteredForEvent and { GetFramesRegisteredForEvent(event) } or {}) do
            if f ~= ear and pcall(f.UnregisterEvent, f, event) then table.insert(loan.quiet, { f, event }) end
        end
    end
end

function Flag.Take() -- 記住你原本插的旗子、追的東西；已經借了就回 true
    if loan then return true end
    local kind, id = ask(ST.GetSuperTrackedMapPin)
    loan = { point = ask(C_Map.GetUserWaypoint), way = ask(ST.IsSuperTrackingUserWaypoint), quest = ns.Number(ask(ST.GetSuperTrackedQuestID)), kind = kind, id = id, quiet = {} }
    Flag.Hush()
    icon(false)
end

function Flag.Return() -- 原樣放回去
    local k = loan
    loan = nil
    if not k then return end
    if k.point then pcall(C_Map.SetUserWaypoint, k.point) else pcall(C_Map.ClearUserWaypoint) end
    if k.way then pcall(ST.SetSuperTrackedUserWaypoint, true)
    elseif k.quest and k.quest ~= 0 then pcall(ST.SetSuperTrackedQuestID, k.quest)
    elseif k.kind then pcall(ST.SetSuperTrackedMapPin, k.kind, k.id)
    else pcall(ST.ClearAllSuperTracked) end
    icon(true)
    for _, q in ipairs(k.quiet) do pcall(q[1].RegisterEvent, q[1], q[2]) end
end
