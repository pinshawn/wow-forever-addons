-- 無限副本手冊 補強（ForeverDFFix）：專業升級路線（副本地圖上看得到自己＝Locate.lua）
-- 手冊（DungeonsForever 專業模組）算不出升級路線、一步都沒排出來時，
-- 畫面只寫「資料或價格不完整」，真正的原因清單只在「有步驟」時才顯示，所以永遠看不到。
-- 這個插件只「讀」手冊算完的結果（DF_NS.ProfModule.autoSnapshot 那一份），
-- 把原因：①接在狀態那行後面（短的）②印在聊天框（每次算完一次，/手冊原因 看全部）。
-- 0.3.2：整份原因的紀錄（查問題用，五份約 600 KB，每次進遊戲都要讀）平常不存了，打 /手冊原因 錄 才存。
-- 不改手冊的檔案（只在手冊算路線那一步外面包一層：檢查、需要時請它換個條件再算）。

local ADDON = ...
local TAG = "|cff66ccff手冊補強|r："
local MAX_LINES = 12

local DB
local hooked = false
local reported = setmetatable({}, { __mode = "k" })   -- 這一份結果印過了沒
local cache = setmetatable({}, { __mode = "k" })      -- 這一份結果整理好的原因

local function say(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(TAG .. msg)
    end
end

local function now() return (time and time()) or 0 end

local function itemName(id)
    id = tonumber(id)
    if not id then return nil end
    local n
    if C_Item and C_Item.GetItemNameByID then
        local ok, v = pcall(C_Item.GetItemNameByID, id)
        if ok and type(v) == "string" and v ~= "" then n = v end
    end
    if not n and GetItemInfo then
        local ok, v = pcall(GetItemInfo, id)
        if ok and type(v) == "string" and v ~= "" then n = v end
    end
    return n
end

local function spellName(id)
    id = tonumber(id)
    if not id then return nil end
    if C_Spell and C_Spell.GetSpellName then
        local ok, v = pcall(C_Spell.GetSpellName, id)
        if ok and type(v) == "string" and v ~= "" then return v end
    end
    if GetSpellInfo then
        local ok, v = pcall(GetSpellInfo, id)
        if ok and type(v) == "string" and v ~= "" then return v end
    end
    return nil
end

-- 手冊自己的說明（它的繁中翻譯）；拿不到就用我們的
local OUR_TEXT = {
    levelGap = "這一段沒有能用的升級配方",
    materialUnavailable = "材料沒有買得到、也做不出來的來源",
    auctionSupplyLimited = "拍賣行的數量不夠",
    clientDataPending = "配方的材料還沒從遊戲讀到（打開這個專業的視窗一次）",
    outputConflict = "一次做出幾個還沒從遊戲讀到（打開這個專業的視窗一次）",
    availabilityUnknown = "配方的學習條件還沒確認",
    materialPriceUnknown = "材料沒有價錢",
    vendorPriceUnknown = "商人價錢還沒確認",
    excluded = "被排除（排除頁或設定）",
    notLearned = "配方還沒學",
    learningDataMissing = "配方沒有確認過的學法",
    formulaUnavailable = "圖紙沒有可靠的買法",
    skillRequired = "技能等級不夠",
    professionMissing = "沒有這個專業",
    solverError = "手冊算路線時出錯",
    -- 0.2.2：拍賣行全場掃描（手冊算路線一定要有一份；沒有就整個不算）
    scanRequired = "手冊還沒有這個陣營拍賣行的「全場掃描」（到拍賣行按手冊的「掃描行情」，等它跑完）",
    replicateScanRequired = "手冊還沒有這個陣營拍賣行的「全場掃描」（到拍賣行按手冊的「掃描行情」，等它跑完）",
    replicateModeDisabled = "手冊的拍賣行掃描被關掉了（手冊設定裡「拍賣行掃描」打勾，再到拍賣行按「掃描行情」）",
    replicateModeUnknown = "手冊的拍賣行掃描狀態不明（到拍賣行按「掃描行情」，等它跑完）",
    expired = "拍賣行全場掃描超過 2 天、過期了（到拍賣行重按「掃描行情」）",
    mismatch = "存著的全場掃描是別的陣營或規則的（在現在這個陣營的拍賣行重按「掃描行情」）",
    invalid = "存著的全場掃描壞掉了（到拍賣行重按「掃描行情」）",
}

local SCAN_CODES = {
    scanRequired = true, replicateScanRequired = true, replicateModeDisabled = true, replicateModeUnknown = true,
    expired = true, mismatch = true, invalid = true,
}

-- 手冊自己對掃描的說明（PD.ReplicateScanMessage）；拿不到就用上面我們的
local function scanText(code)
    local PD = _G.DF_NS and _G.DF_NS.ProfModule
    if PD and type(PD.ReplicateScanMessage) == "function" then
        local ok, t = pcall(PD.ReplicateScanMessage, code)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    return nil
end

local function dfText(d)
    local ns = _G.DF_NS
    local eco = ns and ns.ProfEconomy
    if eco and type(eco.DiagnosticText) == "function" then
        local ok, t = pcall(eco.DiagnosticText, d)
        if ok and type(t) == "string" and t ~= "" and t ~= d.code then return t end
    end
    return nil
end

local function describe(d)
    if type(d) ~= "table" then return tostring(d), tostring(d) end
    local code = tostring(d.code or "?")
    local text
    if SCAN_CODES[code] then text = scanText(code) or OUR_TEXT[code] end
    text = text or dfText(d) or OUR_TEXT[code] or code
    local bits = {}
    local item = tonumber(d.item)
    if item then bits[#bits + 1] = "物品：" .. (itemName(item) or "?") .. " #" .. item end
    local sp = tonumber(d.spell)
    if sp then bits[#bits + 1] = "配方：" .. (spellName(sp) or "?") .. " #" .. sp
    elseif type(d.recipe) == "string" then bits[#bits + 1] = "配方：" .. d.recipe end
    if tonumber(d.required) then
        bits[#bits + 1] = "要 " .. d.required .. (tonumber(d.available) and ("、有 " .. d.available) or "")
    end
    local full = text .. (#bits > 0 and ("（" .. table.concat(bits, "；") .. "）") or "") .. " [" .. code .. "]"
    return full, code
end

local function hasSteps(plan)
    return type(plan) == "table" and type(plan.steps) == "table" and #plan.steps > 0
end

-- 這一份結果要不要管：算完了、一步都沒有、不是「已經到目標」
local function stuck(plan)
    if type(plan) ~= "table" then return false end
    if plan.status == "searching" or plan.restoring then return false end
    if hasSteps(plan) then return false end
    if plan.status == "complete" and plan.targetReached then return false end
    return plan.status == "incomplete" or plan.status == "infeasible" or plan.feasible == false
end

local PRIORITY = {
    scanRequired = 0, replicateScanRequired = 0, replicateModeDisabled = 0, replicateModeUnknown = 0,
    expired = 0, mismatch = 0, invalid = 0,
    solverError = 1, materialUnavailable = 2, auctionSupplyLimited = 2, clientDataPending = 3, outputConflict = 3,
    availabilityUnknown = 4, materialPriceUnknown = 4, vendorPriceUnknown = 4, learningDataMissing = 5,
    formulaUnavailable = 5, skillRequired = 5, professionMissing = 5, levelGap = 8, excluded = 9, notLearned = 9,
}

local function collect(plan)
    local c = cache[plan]
    if c then return c end
    c = { blockers = {}, all = {}, codes = {}, gaps = {} }
    local seenB, seenA, tmp = {}, {}, {}
    -- 學不到的配方（手冊「學習資料不足」那種；手冊一樣只在有步驟時才顯示）
    local PD = _G.DF_NS and _G.DF_NS.ProfModule
    local gaps = plan.blockingLearningGaps
    if (type(gaps) ~= "table" or #gaps == 0) and plan.learningComplete == false then gaps = plan.learningGaps end
    if PD and type(PD.BlockingLearningGaps) == "function" then
        local ok, g = pcall(PD.BlockingLearningGaps, plan)
        if ok and type(g) == "table" and #g > 0 then gaps = g end
    end
    local seenG = {}
    for _, g in ipairs(type(gaps) == "table" and gaps or {}) do
        local text
        if PD and type(PD.LearningGapText) == "function" then
            local ok, t = pcall(PD.LearningGapText, g)
            if ok and type(t) == "string" then text = t end
        end
        if not text and type(g) == "table" then
            local sp = tonumber(g.spell)
            text = (sp and ((spellName(sp) or "?") .. " #" .. sp) or "配方") .. "：學習來源還沒確認"
        end
        if text and not seenG[text] then seenG[text] = true; c.gaps[#c.gaps + 1] = text end
    end
    for _, d in ipairs(plan.blockingDiagnostics or {}) do
        local full = describe(d)
        if not seenB[full] then seenB[full] = true; c.blockers[#c.blockers + 1] = full end
    end
    for i, d in ipairs(plan.diagnostics or {}) do
        local full, code = describe(d)
        if not seenA[full] then
            seenA[full] = true
            tmp[#tmp + 1] = { full = full, code = code, i = i }
            c.codes[code] = (c.codes[code] or 0) + 1
        end
    end
    table.sort(tmp, function(x, y)
        local px, py = PRIORITY[x.code] or 6, PRIORITY[y.code] or 6
        if px ~= py then return px < py end
        return x.i < y.i
    end)
    for i, e in ipairs(tmp) do c.all[i] = e.full end
    -- 最主要的那一個：先挑真的有東西的原因，levelGap、excluded 放最後
    local best, bestP
    for code in pairs(c.codes) do
        local pr = PRIORITY[code] or 6
        if not bestP or pr < bestP or (pr == bestP and code < best) then best, bestP = code, pr end
    end
    c.main = best
    cache[plan] = c
    return c
end

local SHORT = {
    scanRequired = "沒有拍賣行全場掃描（到拍賣行按「掃描行情」）",
    replicateScanRequired = "沒有拍賣行全場掃描（到拍賣行按「掃描行情」）",
    replicateModeDisabled = "手冊的拍賣行掃描被關掉",
    replicateModeUnknown = "拍賣行掃描狀態不明",
    expired = "拍賣行掃描過期（重按「掃描行情」）",
    mismatch = "掃描是別的陣營的（重按「掃描行情」）",
    invalid = "掃描壞掉（重按「掃描行情」）",
    materialUnavailable = "材料沒來源",
    auctionSupplyLimited = "拍賣行數量不夠",
    clientDataPending = "配方資料沒讀到",
    outputConflict = "產量沒讀到",
    availabilityUnknown = "學習條件沒確認",
    materialPriceUnknown = "材料沒價錢",
    learningDataMissing = "配方沒學法",
    formulaUnavailable = "圖紙買不到",
    skillRequired = "技能等級不夠",
    levelGap = "這段沒配方可用",
}

local function shortReason(plan)
    local c = collect(plan)
    if #c.gaps > 0 then return "原因：有 " .. #c.gaps .. " 個配方學不到（/手冊原因）" end
    if not c.main then
        if plan.budgetLimited or plan.searchTermination == "cpu_limit" then return "原因：算太久被停下" end
        return "原因：手冊沒留原因（打 /手冊原因）"
    end
    local n = 0
    for _ in pairs(c.codes) do n = n + 1 end
    local s = "原因：" .. (SHORT[c.main] or c.main)
    if n > 1 then s = s .. " 等 " .. n .. " 類" end
    return s .. "（/手冊原因）"
end

local function save(plan, slug)
    if not DB or not DB.captureOn then return end
    local c = collect(plan)
    local rec = {
        t = now(), slug = slug, status = plan.status, feasible = plan.feasible,
        start = plan.start, plannedTo = plan.plannedTo, target = plan.target,
        scheme = plan.scheme, reserveMode = plan.reserveMode, routeRiskMode = plan.routeRiskMode,
        searchTermination = plan.searchTermination, budgetLimited = plan.budgetLimited,
        searchCpuMs = plan.searchCpuMs, expanded = plan.expanded,
        blockers = {}, all = {}, raw = {},
    }
    for i, s in ipairs(c.blockers) do rec.blockers[i] = s end
    rec.gaps = {}
    for i, s in ipairs(c.gaps) do rec.gaps[i] = s end
    for i, s in ipairs(c.all) do if i <= 400 then rec.all[i] = s end end
    rec.allCount = #c.all
    rec.rawBlockers = {}
    for i, d in ipairs(plan.blockingDiagnostics or {}) do
        if type(d) == "table" then
            rec.rawBlockers[i] = { code = d.code, item = d.item, recipe = d.recipe, spell = d.spell,
                required = d.required, available = d.available }
        end
    end
    rec.rawGaps = {}
    for i, g in ipairs(plan.blockingLearningGaps or plan.learningGaps or {}) do
        if i > 100 then break end
        if type(g) == "table" then
            local reasons = {}
            for j, r in ipairs(g.missingReasons or {}) do
                if type(r) == "table" then reasons[j] = tostring(r.code or r.kind or r.type or "?")
                else reasons[j] = tostring(r) end
            end
            rec.rawGaps[i] = { code = g.code, spell = g.spell, item = g.item, recipe = g.recipe, reasons = reasons }
        end
    end
    rec.learningBlocked = plan.learningBlocked
    rec.learningComplete = plan.learningComplete
    rec.targetReached = plan.targetReached
    -- 原始欄位也留一份（給要對程式的人看）
    for i, d in ipairs(plan.diagnostics or {}) do
        if i > 400 then break end
        if type(d) == "table" then
            rec.raw[i] = { code = d.code, item = d.item, recipe = d.recipe, spell = d.spell,
                profession = d.profession, required = d.required, available = d.available }
        end
    end
    DB.last = rec
    DB.history = DB.history or {}
    table.insert(DB.history, 1, rec)
    while #DB.history > 5 do table.remove(DB.history) end
end

local function curSlug(PD)
    return PD and (PD.autoSnapshotSlug or PD.cur) or nil
end

-- ── 0.3：排不到目標時「還差哪些材料」（算路線那邊記下來，這裡寫在狀態那行和聊天框）──
local shortInfo = {}             -- 專業 → 上一次「排不到目標、還差哪些材料」
-- 礦（還差錠的時候說：拍賣行有礦、有採礦的話可以自己熔）
local ORE_OF = {
    [2840] = 2770, [3576] = 2771, [2842] = 2775, [3575] = 2772, [3577] = 2776,
    [3860] = 3858, [6037] = 7911, [12359] = 10620, [11371] = 11370,
}
local function partialOf(plan, PD)
    if type(plan) ~= "table" or plan.status == "searching" or plan.restoring then return nil end
    local slug = plan.slug or (PD and PD.autoSnapshotSlug)
    local info = slug and shortInfo[slug]
    if not info then return nil end
    local to, tg = tonumber(plan.plannedTo) or tonumber(plan.start) or 0, tonumber(plan.target) or 0
    if to >= tg then return nil end
    if info.t ~= tg or math.abs((info.reached or 0) - to) > 2 then return nil end
    return info, slug
end
local function shortList(info, maxItems)
    local parts = {}
    for i, it in ipairs(info.items or {}) do
        if i > (maxItems or 3) then parts[#parts + 1] = "等 " .. #info.items .. " 樣"; break end
        parts[#parts + 1] = string.format("%s 還差 %d 個", itemName(it.id) or ("#" .. it.id), it.need - it.have)
    end
    return table.concat(parts, "、")
end
local shortReported = setmetatable({}, { __mode = "k" })
local function reportShort(plan, info, slug, force)
    if shortReported[plan] and not force then return end
    shortReported[plan] = true
    say(string.format("無限副本手冊排到 %d 級（%s，目標 %d）就排不下去：拍賣行的材料不夠。前面的步驟可以先照做。",
        info.reached or 0, tostring(slug or "?"), info.t or 0))
    if info.noRoute then
        say("  後面沒有能用的配方（被設定排除、或學不到；打 /手冊原因 看手冊的原因）。")
        return
    end
    if #(info.items or {}) == 0 then
        say("  算不出還差哪些（後面那段太難排）；等拍賣行補貨後再按「開始計算」。")
        return
    end
    say("  要升到 " .. tostring(info.t) .. "，還差這些（手冊挑「另外要弄的最少」的排法算的）：")
    for i, it in ipairs(info.items) do
        if i > MAX_LINES then say("  還有 " .. (#info.items - MAX_LINES) .. " 樣，打 /手冊原因 看全部。"); break end
        local line = string.format("  %d. %s 還差 %d 個（要 %d、拍賣行剩 %d）", i, itemName(it.id) or ("#" .. it.id), it.need - it.have, it.need, it.have)
        if it.ore and (it.oreHave or 0) > 0 then
            line = line .. string.format("；拍賣行有 %s %d 個，有採礦可以買礦自己熔", itemName(it.ore) or ("#" .. it.ore), it.oreHave)
        end
        say(line)
    end
    say("  可以：自己採／打怪拿、或等拍賣行補貨，再按「開始計算」（會從你那時的等級接著排）。")
end

local function report(plan, PD, force)
    if not stuck(plan) then return end
    if reported[plan] and not force then return end
    reported[plan] = true
    local slug = curSlug(PD)
    save(plan, slug)
    local c = collect(plan)
    local at = tonumber(plan.plannedTo) or tonumber(plan.start)
    if c.main and SCAN_CODES[c.main] then
        say(string.format("無限副本手冊這次沒有算升級路線（%s，%s 級 → %s 級）：%s",
            tostring(slug or "?"), tostring(at or "?"), tostring(plan.target or "?"), OUR_TEXT[c.main] or c.main))
        local dft = scanText(c.main)
        if dft then say("  手冊自己的說明：" .. dft) end
        say("  1. 到拍賣行，跟拍賣師說話打開拍賣行視窗。")
        say("  2. 按視窗最上面無限副本手冊的「掃描行情」（看不到這個按鈕：手冊主視窗設定裡「拍賣行掃描」要打勾）。")
        say("  3. 等它跑完（等待 → 掃描中 → 整理中 → 好了）再關拍賣行；中途關掉要重來。")
        say("  4. 說要等、或沒反應：遊戲規定「全場清單」15 分鐘只能要一次（所有插件一起算，例如 Auctionator 的全場掃描也算），等 15 分鐘再按。")
        say("  5. 好了以後回 手冊 → 專業 → 升級 按「開始計算」。掃描是每個陣營各一份，換陣營要再掃一次；超過 2 天要重掃。")
        return
    end
    say(string.format("無限副本手冊這次算不出升級路線（%s，%s 級 → %s 級；手冊只寫「資料或價格不完整」，原因藏起來了）。",
        tostring(slug or "?"), tostring(at or "?"), tostring(plan.target or "?")))
    local lines = {}
    for _, s in ipairs(c.blockers) do lines[#lines + 1] = "卡在這一級：" .. s end
    for _, s in ipairs(c.gaps) do lines[#lines + 1] = "學不到：" .. s end
    for _, s in ipairs(c.all) do lines[#lines + 1] = s end
    if #lines == 0 then
        if plan.budgetLimited or plan.searchTermination == "cpu_limit" then
            lines[1] = "手冊算了太久（電腦算的時間上限）一段都沒排出來，被停下了。"
        else
            lines[1] = "手冊沒有留下原因。"
        end
    end
    local shown = 0
    for i, s in ipairs(lines) do
        if i > MAX_LINES then break end
        say("  " .. i .. ". " .. s); shown = i
    end
    if #lines > shown then say("  還有 " .. (#lines - shown) .. " 項，打 /手冊原因 看全部。") end
end

local function install()
    if hooked then return true end
    local ns = _G.DF_NS
    local PD = ns and ns.ProfModule
    if type(PD) ~= "table" or type(PD.PlanStatusParts) ~= "function" then return false end
    local orig = PD.PlanStatusParts
    PD.PlanStatusParts = function(plan, ...)
        local a, b = orig(plan, ...)
        local ok, extra = pcall(function()
            local info, slug = partialOf(plan, PD)
            if info and hasSteps(plan) then
                if PD.autoSnapshot == plan then reportShort(plan, info, slug) end
                if info.noRoute then return "原因：後面沒有能用的配方（/手冊原因）" end
                return "原因：拍賣行材料不夠" .. (#(info.items or {}) > 0 and ("：" .. shortList(info, 2)) or "") .. "（/手冊原因）"
            end
            if not stuck(plan) then return nil end
            if PD.autoSnapshot == plan then report(plan, PD) end
            return shortReason(plan)
        end)
        if ok and extra and type(a) == "string" then
            if b then b = b .. "　" .. extra else b = extra end
        end
        return a, b
    end
    hooked = true
    return true
end


-- ── 0.1.2：錄下手冊算路線那一步的輸入（給雲端重算、找出為什麼一級都升不上去）──
-- 手冊的路線是 DF_NS.ProfRouteSolver.OptimizerCore.solve_profession_route 算的（純 Lua、不碰遊戲）。
-- 包一層：照原樣呼叫、照原樣回傳；另外把那一次的輸入（配方、行情、角色、選項）複製一份存起來。
-- 只錄每次「開始計算」的第一次（整段）和最小的那次（現在等級 → 下一級），各一份；其他只記結果。
-- 0.2.1 起預設不錄（查問題時打 /手冊原因 錄 才開，再打一次關）。
local cap = { last = 0, n = 0 }
local NODE_CAP = 400000

local function deepcopy(v, seen, budget)
    local tv = type(v)
    if tv ~= "table" then
        if tv == "function" or tv == "userdata" or tv == "thread" then return nil end
        if tv == "number" and (v ~= v or v == math.huge or v == -math.huge) then return tostring(v) end
        return v
    end
    if budget.path[v] then return "<cycle>" end   -- 自己指自己：遊戲寫存檔會出事，改成字
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    budget.path[v] = true
    for k, x in pairs(v) do
        budget.n = budget.n + 1
        if budget.n > NODE_CAP then budget.cut = true; break end
        local kk = k
        if type(k) == "table" or type(k) == "function" or type(k) == "userdata" then kk = nil end
        if kk ~= nil then
            local y = deepcopy(x, seen, budget)
            if y ~= nil then out[kk] = y end
        end
    end
    budget.path[v] = nil
    return out
end

local function summarize(res)
    if type(res) ~= "table" then return { type = type(res) } end
    return { status = res.status, reached = res.reached_skill, optimal = res.is_optimal,
        steps = type(res.steps) == "table" and #res.steps or nil, reason = res.reason or res.message,
        cost = res.total_cost_copper or res.gross_cost_copper }
end

local function record(problem, market, player, options, s, t, res)
    if not DB or not DB.captureOn then return end
    local now = (GetTime and GetTime()) or 0
    if now - cap.last > 5 then
        cap.n = 0
        DB.capture = { at = (time and time()) or 0, slug = (_G.DF_NS and _G.DF_NS.ProfModule and _G.DF_NS.ProfModule.cur) or nil,
            calls = {}, full = {} }
    end
    cap.last = now
    cap.n = cap.n + 1
    local C = DB.capture
    if not C then return end
    local sm = summarize(res)
    sm.s, sm.t, sm.i = s, t, cap.n
    sm.recipes = 0
    for _ in pairs(type(problem) == "table" and problem.recipes or {}) do sm.recipes = sm.recipes + 1 end
    if #C.calls < 60 then C.calls[#C.calls + 1] = sm end
    local want = (cap.n == 1) or (tonumber(t) and tonumber(s) and tonumber(t) - tonumber(s) == 1 and not C.full.small)
    if not want then return end
    local budget = { n = 0, path = {} }
    local seen = {}
    local rec = { s = s, t = t, result = deepcopy(res, seen, budget), problem = deepcopy(problem, seen, budget),
        market = deepcopy(market, seen, budget), player = deepcopy(player, seen, budget), options = deepcopy(options, seen, budget) }
    rec.nodes, rec.cut = budget.n, budget.cut
    if cap.n == 1 then C.full.first = rec else C.full.small = rec end
end

-- ── 0.2：修「整條路線被丟掉」──
-- 手冊算路線的程式用「平均要做幾次」（可以是 16.4 次）去對拍賣行的數量，
-- 排好後手冊又把每一步改成整數次（17 次）去買材料；只要有一樣東西因為進位多要了幾個、
-- 超過拍賣行的數量（例：藍色能量水晶要 68 個、拍賣行 67 個），手冊就把整條路線丟掉，一步都不給。
-- 這裡在算路線的程式外面加一層：算完先照手冊的買法（整數次）對一次數量；不夠的那幾樣，
-- 告訴它「拍賣行比實際少一點」再算一次（最多 6 次），直到照整數次買也夠，才交回給手冊。
-- 不改手冊的檔案，也不改手冊買材料、算錢的方法。
local MAX_TRIES = 6

local function pack(...) return { n = select("#", ...), ... } end

local function rawBuy(market, id)
    if type(market) ~= "table" then return nil end
    if type(market.buy_fn) == "function" then return market.buy_fn(id) end
    if type(market.buy) == "table" then return market.buy[id] or market.buy[tostring(id)] end
    return nil
end

local function tierTotal(raw)
    if raw == nil then return 0 end
    if type(raw) == "number" then
        if raw < 0 or raw ~= raw then return 0 end
        return math.huge
    end
    if type(raw) ~= "table" then return 0 end
    local total = 0
    for i = 1, #raw do
        local t = raw[i]
        if type(t) == "table" then
            local p = t.unit_price or t.unitPrice
            local q = t.max_qty or t.maxQty or math.huge
            if p and p >= 0 and q > 0 then total = total + q end
        end
    end
    return total
end

local function supplyOf(problem, market, id)
    local total = tierTotal(rawBuy(market, id))
    local vs = type(problem) == "table" and type(problem.vendor_supply) == "table" and
        (problem.vendor_supply[id] or problem.vendor_supply[tostring(id)]) or nil
    return total + tierTotal(vs)
end

local function recipeOf(problem, sid)
    local rs = type(problem) == "table" and problem.recipes
    if type(rs) ~= "table" then return nil end
    return rs[sid] or rs[tonumber(sid) or -1] or rs[tostring(sid)]
end

-- 照手冊的買法（每一步整數次、先用前面做出來的）算每樣東西要從外面買幾個
local function integerDemand(problem, player, sol)
    local inv, demand, per = {}, {}, {}
    if type(player) == "table" and player.use_owned_inventory and type(player.owned_items) == "table" then
        for k, v in pairs(player.owned_items) do
            local id = tonumber(k)
            if id and tonumber(v) then inv[id] = tonumber(v) end
        end
    end
    local function need(id, req, q)
        id = tonumber(id)
        if not id or not req or req <= 0 then return end
        local miss = math.max(0, req - (inv[id] or 0))
        if miss > 0 then demand[id] = (demand[id] or 0) + miss end
        inv[id] = (inv[id] or 0) + miss - req
        if q and q > (per[id] or 0) then per[id] = q end
    end
    for _, st in ipairs(sol.steps or {}) do
        local n = tonumber(st.planned_crafts) or 0
        if st.kind == "tool_buy" then
            local tid = st.outputs and st.outputs[1] and tonumber(st.outputs[1][1])
            if tid then need(tid, 1, 1); inv[tid] = (inv[tid] or 0) + 1 end
        elseif st.kind == "essence_convert" then
            local a = st.reagents and st.reagents[1]
            local b = st.outputs and st.outputs[1]
            if a and b then
                need(a[1], tonumber(a[2]) or 0, (tonumber(a[2]) or 0) / math.max(1, n))
                local bid = tonumber(b[1])
                if bid then inv[bid] = (inv[bid] or 0) + (tonumber(b[2]) or 0) end
            end
        elseif st.kind ~= "gather" and st.spell_id and n > 0 then
            local r = recipeOf(problem, st.spell_id)
            for _, m in ipairs(r and r.reagents or {}) do
                local q = tonumber(m[2]) or 0
                need(m[1], q * n, q)
            end
            for _, o in ipairs(r and r.outputs or {}) do
                local oid = tonumber(o[1])
                if oid then inv[oid] = (inv[oid] or 0) + (tonumber(o[2]) or 0) * n end
            end
        end
    end
    return demand, per
end

local function shortages(problem, market, player, sol)
    local demand, per = integerDemand(problem, player, sol)
    local short, any = {}, false
    for id, d in pairs(demand) do
        local have = supplyOf(problem, market, id)
        if have < math.huge and d > have + 1e-6 then
            short[id] = { need = d, have = have, per = per[id] or 1 }
            any = true
        end
    end
    return any and short or nil
end

-- 給算路線的程式一份「某幾樣東西拍賣行比較少」的行情（其他照舊；手冊原本那份不動）
local function cappedMarket(market, caps)
    local m2 = {}
    for k, v in pairs(market) do m2[k] = v end
    m2.buy = nil
    m2.buy_fn = function(id)
        local raw = rawBuy(market, id)
        local cap = caps[tonumber(id) or id]
        if cap == nil or raw == nil then return raw end
        if type(raw) == "number" then
            if raw < 0 then return raw end
            return { { unit_price = raw, max_qty = cap, bundle_size = 1, source = "market", real_item_id = id } }
        end
        local tiers = {}
        for i = 1, #raw do tiers[#tiers + 1] = raw[i] end
        table.sort(tiers, function(a, b)
            return (a.unit_price or a.unitPrice or 0) < (b.unit_price or b.unitPrice or 0)
        end)
        local out, left = {}, cap
        for _, t in ipairs(tiers) do
            if left <= 0 then break end
            local q = t.max_qty or t.maxQty or math.huge
            local nt = {}
            for k, v in pairs(t) do nt[k] = v end
            nt.max_qty, nt.maxQty = math.min(q, left), nil
            out[#out + 1] = nt
            left = left - nt.max_qty
        end
        return out
    end
    return m2
end

-- 0.3.1：背景試算（換個設定再算一次）時為 true：算路線那層照算，但不在聊天框說、不改「還差哪些材料」
local inBg = false

local fixNote = { last = 0 }
local function noteFix(entry, quiet)
    if not DB or inBg then return end
    DB.fixLog = DB.fixLog or {}
    table.insert(DB.fixLog, 1, entry)
    while #DB.fixLog > 20 do table.remove(DB.fixLog) end
    if quiet then return end
    local now = (GetTime and GetTime()) or 0
    if now - fixNote.last < 10 then return end   -- 同一次計算只說一次
    fixNote.last = now
    local names = {}
    for _, it in ipairs(entry.items or {}) do
        names[#names + 1] = string.format("%s 要 %d、拍賣行 %d", itemName(it.id) or ("#" .. it.id), it.need, it.have)
        if #names >= 3 then break end
    end
    if entry.ok then
        say("手冊排的路線因為進位多要了幾個材料（" .. table.concat(names, "；") .. "），本來會整條被丟掉；已請它少用一點重排，第 " .. entry.tries .. " 次排成。")
    else
        say("手冊排的路線材料不夠（" .. table.concat(names, "；") .. "），重排 " .. entry.tries .. " 次還是不夠，照手冊原本的結果。")
    end
end

local rawNote = { last = 0 }
local function noteRaw(entry, quiet)
    if not DB or inBg then return end
    DB.rawLog = DB.rawLog or {}
    table.insert(DB.rawLog, 1, entry)
    while #DB.rawLog > 20 do table.remove(DB.rawLog) end
    if quiet then return end
    local now = (GetTime and GetTime()) or 0
    if now - rawNote.last < 10 then return end   -- 同一次計算只說一次
    rawNote.last = now
    local names = {}
    for _, it in ipairs(entry.items or {}) do
        names[#names + 1] = string.format("%s（拍賣行 %d 個）", itemName(it.id) or ("#" .. it.id), it.have)
        if #names >= 3 then break end
    end
    say("手冊排 " .. tostring(entry.s) .. "→" .. tostring(entry.target) .. " 級這段排不出來（它不會「一部分自己做、一部分直接買」中間材料）；已請它不用 "
        .. table.concat(names, "、") .. "，改成直接買做好的，排到 " .. tostring(entry.reached) .. " 級。")
end

local extNote = { last = 0 }
local function noteExt(entry)
    if inBg then return end
    local now = (GetTime and GetTime()) or 0
    if now - extNote.last < 10 then return end   -- 同一次計算只說一次
    extNote.last = now
    say("手冊整段（" .. tostring(entry.s) .. "→" .. tostring(entry.target) .. " 級）一次排不出來；補強分 " .. tostring(entry.segs)
        .. " 段接著排，排到 " .. tostring(entry.reached) .. " 級" .. ((tonumber(entry.reached) or 0) < (tonumber(entry.target) or 0) and "（後面拍賣行材料不夠，見下面）" or "") .. "。")
end

local function bad(sol)
    return type(sol) ~= "table" or sol.status == "unreachable" or type(sol.steps) ~= "table" or #sol.steps == 0
end

-- ── 0.2.2：中間材料（自己做得出來、拍賣行也買得到的，例：粗製磨刀石）──
-- 手冊算路線的程式有個毛病：一樣中間材料「一部分自己做（原料不夠全做）、一部分直接買」時，它排不出來，
-- 整段算成「到不了」。例：鍛造 105→150 要約 76 個粗製磨刀石；拍賣行有 117 個，粗石只有 80 個（只夠做 40 個）
-- → 手冊說到不了；把粗石拿掉它就會改成直接買磨刀石、排得出來（雲端用手冊原本的程式＋他的行情試過）。
-- 這裡：某一段到不了（或只到一半）時，請它在「這幾樣原料當作拍賣行沒有」的行情下再算一次；
-- 只有排得比原本遠、而且照整數次買也夠，才換成新的。少給選項排出來的路線，在原本的行情下一定也買得到。
local function reachedOf(sol, s)
    if type(sol) ~= "table" or sol.status == "unreachable" or type(sol.steps) ~= "table" or #sol.steps == 0 then
        return tonumber(s) or 0
    end
    return tonumber(sol.reached_skill) or tonumber(s) or 0
end

-- 做中間材料的那個配方，如果在這一段（s→t）也拿來升級，就不能拿掉它的原料（拿掉了那幾級就沒得升，白算）
local function levelsIn(r, s, t)
    local lo = tonumber(r.min_skill) or tonumber(r.orange) or 0
    local hi = tonumber(r.grey) or 0
    return hi > (tonumber(s) or 0) and lo < (tonumber(t) or 0)
end

local function intermediateRaws(problem, market, s, t)
    local rs = type(problem) == "table" and problem.recipes
    if type(rs) ~= "table" then return nil end
    local usedAs = {}
    for _, r in pairs(rs) do
        for _, m in ipairs(type(r) == "table" and r.reagents or {}) do
            local id = tonumber(m[1]); if id then usedAs[id] = true end
        end
    end
    local list, seen = {}, {}
    for _, r in pairs(rs) do
        for _, o in ipairs((type(r) == "table" and not levelsIn(r, s, t)) and r.outputs or {}) do
            local oid = tonumber(o[1])
            if oid and usedAs[oid] and supplyOf(problem, market, oid) > 0 then
                for _, m in ipairs(r.reagents or {}) do
                    local id = tonumber(m[1])
                    if id and id ~= oid and not seen[id] then
                        local have = supplyOf(problem, market, id)
                        if have > 0 and have < math.huge then
                            seen[id] = true
                            list[#list + 1] = { id = id, via = oid, have = have }
                        end
                    end
                end
            end
        end
    end
    -- 剩最少的原料先試（原料剩一點點、做不夠又要買，最容易卡住）
    table.sort(list, function(a, b) if a.have ~= b.have then return a.have < b.have end return a.id < b.id end)
    return #list > 0 and list or nil
end

local MAX_RAW_TRIES = 3
local RAW_BUDGET_MS = 2500   -- 「拿掉原料再算」每一段最多花多久
local function clockMs()
    if debugprofilestop then
        local ok, v = pcall(debugprofilestop)
        if ok and type(v) == "number" then return v end
    end
    return ((GetTime and GetTime()) or 0) * 1000
end
-- 同一個專業、同一個起點，試過沒用，就先不要再試（手冊會一直縮小目標重算，每次都試會把時間用光）
local rawMiss, extMiss, rawGood = {}, {}, {}
local RAW_MISS_SEC = 90
local function rawKey(problem, s)
    return tostring(type(problem) == "table" and problem.profession or "?") .. ":" .. tostring(s)
end
-- 「整數次買不夠重排」＋「拿掉原料再算」最多多花多久：同一個專業、同一個起點，90 秒內 3 秒
local spent = {}
local EXTRA_BUDGET_MS = 3000
local function budgetEntry(rk)
    local nowT = (GetTime and GetTime()) or 0
    local e = spent[rk]
    if not e or nowT - e.at > RAW_MISS_SEC then
        e = { at = nowT, ms = 0 }
        spent[rk] = e
    end
    return e
end

-- ── 0.3：接著排（一段到不了，就從排得到的地方接著排下一段，直到 300）──
-- 手冊把整段（例 55→300）丟給算路線的程式，到不了就只往下縮、排出前面一段，後面就不排了（「已計算至 104」）。
-- 但常常是「整段一起算」才到不了：前面用掉的材料、中間材料的毛病，分段算反而排得出來。
-- 這裡：一段排到 r 級就停時，用「前面幾段買掉的材料扣掉後的拍賣行」從 r 接著排，一段一段接到目標，
-- 接起來交給手冊（手冊會照整數次再對一次拍賣行數量，接起來的也一樣過得了才會用）。
-- 真的排不到目標：記下「還差哪些材料、差幾個」，在狀態那行和聊天框寫出來。
local EXT_BUDGET_MS = 15000      -- 接著排最多多花多久
local CPU_LIMIT_MS = 30000       -- 手冊算一條路線的時間上限（原本 8 秒；只在開著補強時調高）
local MAX_SEGS = 8

-- 前面幾段已經買掉的（used[物品] = 個數）從最便宜的扣掉，剩下的才給下一段
local function consumedMarket(market, used)
    local m2 = {}
    for k, v in pairs(market) do m2[k] = v end
    m2.buy = nil
    m2.buy_fn = function(id)
        local raw = rawBuy(market, id)
        local u = used[tonumber(id) or id]
        if not u or u <= 0 or raw == nil or type(raw) ~= "table" then return raw end
        local tiers = {}
        for i = 1, #raw do tiers[#tiers + 1] = raw[i] end
        table.sort(tiers, function(a, b)
            return (a.unit_price or a.unitPrice or 0) < (b.unit_price or b.unitPrice or 0)
        end)
        local out, skip = {}, u
        for _, t in ipairs(tiers) do
            local q = t.max_qty or t.maxQty or math.huge
            if skip >= q then
                skip = skip - q
            else
                local nt = {}
                for k, v in pairs(t) do nt[k] = v end
                nt.max_qty, nt.maxQty = q - skip, nil
                skip = 0
                out[#out + 1] = nt
            end
        end
        return out
    end
    return m2
end

-- 前面那段學了哪些配方、買了哪些工具：下一段當作已經會、已經有（不再算一次學費、不再買一次工具）
local function advancePlayer(problem, player, sol)
    local p2 = {}
    for k, v in pairs(player) do p2[k] = v end
    local known, tools = {}, {}
    for k, v in pairs(type(player.known_recipes) == "table" and player.known_recipes or {}) do known[k] = v end
    for k, v in pairs(type(player.owned_tools) == "table" and player.owned_tools or {}) do tools[k] = v end
    local isTool = {}
    for _, t in ipairs(type(problem.tools) == "table" and problem.tools or {}) do
        if type(t) == "table" and t.item_id then isTool[t.item_id] = true end
    end
    for _, st in ipairs(sol.steps or {}) do
        if st.kind == "tool_buy" then
            local tid = st.outputs and st.outputs[1] and tonumber(st.outputs[1][1])
            if tid then tools[tid] = true end
        elseif st.spell_id and st.kind ~= "gather" and st.kind ~= "essence_convert" then
            known[st.spell_id] = true
            local r = recipeOf(problem, st.spell_id)
            for _, o in ipairs(r and r.outputs or {}) do
                local oid = tonumber(o[1])
                if oid and isTool[oid] then tools[oid] = true end
            end
        end
    end
    p2.known_recipes, p2.owned_tools = known, tools
    return p2
end

-- 一條排到目標、但照整數次買有幾樣不夠的路線：從頭取最長的一截（最後一步是升級的那步），照整數次買都夠就用這一截。
-- 這一截是手冊「整條一起想過」排出來的前半段，比一段一段貪心往前排更不會把後面要用的材料先用掉。
local function salvagePrefix(problem, mkt, ply, sol, a)
    local steps = type(sol) == "table" and sol.steps
    if type(steps) ~= "table" or #steps == 0 then return nil end
    for k = #steps, 1, -1 do
        local st = steps[k]
        local fr, to = tonumber(st.from_skill), tonumber(st.to_skill)
        if fr and to and to > fr and to > (tonumber(a) or 0) then
            local pre = {}
            for i = 1, k do pre[i] = steps[i] end
            local cand = {}
            for kk, v in pairs(sol) do cand[kk] = v end
            cand.steps = pre
            cand.reached_skill = to
            cand.status = "complete"
            cand.is_optimal = false
            if not shortages(problem, mkt, ply, cand) then return cand end
        end
    end
    return nil
end

-- 幾段接成一段（手冊只看：steps、reached_skill、status、is_optimal、預算那幾欄、prep_confidence、safe_gross_cost_copper）
local function combine(segs, s, t)
    local last = segs[#segs]
    local out = {}
    for k, v in pairs(last) do out[k] = v end
    local steps = {}
    for _, sg in ipairs(segs) do
        for _, st in ipairs(sg.steps or {}) do steps[#steps + 1] = st end
    end
    out.steps = steps
    out.start_skill = s
    out.target_skill = t
    out.reached_skill = reachedOf(last, s)
    out.status = "complete"
    out.is_optimal = false
    for _, key in ipairs({ "gross_cost_copper", "safe_gross_cost_copper", "planned_gross_cost_copper", "objective_value_copper",
        "anti_farm_net_spend_copper", "gross_std_copper", "owned_opportunity_cost_copper" }) do
        local sum, all = 0, true
        for _, sg in ipairs(segs) do
            local v = tonumber(sg[key])
            if v then sum = sum + v else all = false end
        end
        if all then out[key] = sum end
    end
    local pc
    for _, sg in ipairs(segs) do
        local v = tonumber(sg.prep_confidence)
        if v and (not pc or v < pc) then pc = v end
    end
    out.prep_confidence = pc or out.prep_confidence
    out.foreverStitched = #segs
    return out
end

local function noteShort(info)
    if inBg then return end
    shortInfo[info.prof or "?"] = info
    if not DB then return end
    DB.shortLog = DB.shortLog or {}
    table.insert(DB.shortLog, 1, info)
    while #DB.shortLog > 10 do table.remove(DB.shortLog) end
end


-- ── 0.3.1：背景試算（只提醒，不改你的設定）──
-- 手冊算完以後，補強在背景用「換一個手冊設定」的條件再算一次（手冊同一套算路線的程式），比較好才在聊天框說：
--  1. 聯合升級另一主專業（手冊設定，預設關）：你另一個主專業能做的材料（例：採礦把礦熔成錠）也算進來。
--     有學另一個能做東西的主專業、這個設定是關的時候試；排得比較遠、或照你選的算法便宜 3% 以上（且至少 1 金）才說。
--  2. 排除的那幾類（只在排不到目標時試）：掉落綁定圖紙、任務配方、限量商人、通貨兌換、營地製造台、副本裡的商人和訓練師。
--     全部打開算一次，排得比較遠才說，並列出這條路線要先拿到哪些圖紙、要打開哪幾個設定。
-- 手冊的設定一個都不改；背景每個畫面只算一點點（BG_SLICE_MS），你一按「開始計算」就把背景那份丟掉。
local BG_SLICE_MS = 4
local BG_MAX_SEC = 180
local mainOpts = {}               -- 專業 → 手冊這次算路線用的選項（複製一份）
local altSeen = {}                -- 已經試算過的那份結果
local bgState = nil               -- { slug, base, tasks, i, job, started }
local CRAFT_PARTNER = { alchemy = true, blacksmithing = true, enchanting = true, engineering = true,
    leatherworking = true, tailoring = true, mining = true }
local PROF_ZH = { alchemy = "煉金", blacksmithing = "鍛造", enchanting = "附魔", engineering = "工程",
    leatherworking = "製皮", tailoring = "裁縫", mining = "採礦", cooking = "烹飪", ["first-aid"] = "急救" }
local EXCL_MODS = {
    allowDropFormulas = true, allowLimitedFormulas = true, allowCurrencyFormulas = true,
    excludeQuestRecipes = false, excludeQuestTrainers = false, excludeQuestVendors = false,
    excludeInstanceVendors = false, excludeInstanceTrainers = false,
    excludeT2CampStations = false, excludeT3CampStations = false,
}
local EXCL_DEFAULT = {
    allowDropFormulas = false, allowLimitedFormulas = false, allowCurrencyFormulas = false,
    excludeQuestRecipes = true, excludeQuestTrainers = true, excludeQuestVendors = true,
    excludeInstanceVendors = true, excludeInstanceTrainers = true,
    excludeT2CampStations = true, excludeT3CampStations = true,
}

local function shallowCopy(t)
    local o = {}
    for k, v in pairs(t) do o[k] = v end
    return o
end

local function money(c)
    c = tonumber(c) or 0
    local neg = c < 0
    c = math.floor(math.abs(c) + 0.5)
    local g, sv = math.floor(c / 10000), math.floor((c % 10000) / 100)
    local txt = (g > 0 and (g .. " 金" .. (sv > 0 and (" " .. sv .. " 銀") or "")) or (sv .. " 銀"))
    return (neg and "－" or "") .. txt
end

local function finalResult(r)
    return type(r) == "table" and r.status ~= "searching" and not r.inFlight and not r.finalizing and not r.restoring
end

local function objectiveOf(r)
    if type(r) ~= "table" then return nil end
    if r.scheme == "net" then return tonumber(r.netTotal) end
    return tonumber(r.total)
end

local function reachOf(r)
    if type(r) ~= "table" then return 0 end
    if type(r.steps) ~= "table" or #r.steps == 0 then return tonumber(r.start) or 0 end
    return tonumber(r.plannedTo) or tonumber(r.start) or 0
end

local function noteAlt(entry)
    if not DB then return end
    DB.altLog = DB.altLog or {}
    table.insert(DB.altLog, 1, entry)
    while #DB.altLog > 20 do table.remove(DB.altLog) end
end

local function reportSecondary(task, base, r, slug)
    local b, n = reachOf(base), reachOf(r)
    local tg = tonumber(base.target) or 0
    local who = PROF_ZH[task.other] or task.other
    -- 另一個專業做了哪些材料
    local made, seen = {}, {}
    for _, st in ipairs(type(r.steps) == "table" and r.steps or {}) do
        if type(st) == "table" and st.profession and st.profession ~= slug and tonumber(st.item) and not seen[st.item] then
            seen[st.item] = true
            made[#made + 1] = itemName(st.item) or ("#" .. st.item)
            if #made >= 5 then break end
        end
    end
    local madeTxt = #made > 0 and ("（用" .. who .. "做：" .. table.concat(made, "、") .. "）") or ""
    if n > b then
        say(string.format("補強試算：在手冊設定打開「聯合升級另一主專業」%s，可以排到 %d 級（現在 %d）。設定沒有幫你改，要不要開你決定。", madeTxt, n, b))
        return true
    end
    if n >= b and n > 0 then
        local o0, o1 = objectiveOf(base), objectiveOf(r)
        if o0 and o1 and o0 - o1 >= 10000 and o0 - o1 >= math.abs(o0) * 0.03 then
            local label = base.scheme == "net" and "淨花費（賣掉做出來的東西以後）" or "總花費"
            say(string.format("補強試算：在手冊設定打開「聯合升級另一主專業」%s，同樣升到 %d 級，%s從 %s 變 %s（省 %s）。設定沒有幫你改，要不要開你決定。",
                madeTxt, n, label, money(o0), money(o1), money(o0 - o1)))
            if base.scheme == "net" and tonumber(r.total) and tonumber(base.total) and tonumber(r.total) > tonumber(base.total) then
                say(string.format("  注意：先要拿出來的錢會變多（%s → %s），省的是賣掉做出來的東西以後。", money(base.total), money(r.total)))
            end
            return true
        end
    end
    return false
end

local ACQ_SETTING = {
    drop = "允許掉落拾取綁定圖紙", quest = "允許任務配方與任務NPC", currency = "允許通貨兌換圖紙",
}
local function reportExcluded(task, base, r, slug)
    local b, n = reachOf(base), reachOf(r)
    if n <= b then return false end
    local needSet, needSetList, items = {}, {}, {}
    local function addSet(name) if name and not needSet[name] then needSet[name] = true; needSetList[#needSetList + 1] = "「" .. name .. "」" end end
    for _, f in ipairs(type(r.formulas) == "table" and r.formulas or {}) do
        if type(f) == "table" then
            local kind
            if f.sourceType == "acquire" then kind = f.acquisitionKind end
            if kind and ACQ_SETTING[kind] then
                addSet(ACQ_SETTING[kind])
                local how = kind == "drop" and "打怪／寶箱掉落" or kind == "quest" and "任務" or "通貨兌換"
                if #items < 6 then items[#items + 1] = (itemName(f.id) or ("#" .. tostring(f.id))) .. "（" .. how .. "）" end
            elseif f.sourceType == "vendor" and f.limited then
                addSet("允許限量商人圖紙")
                if #items < 6 then items[#items + 1] = (itemName(f.id) or ("#" .. tostring(f.id))) .. "（限量商人）" end
            end
        end
    end
    local E = _G.DF_NS and _G.DF_NS.ProfEconomy
    for _, st in ipairs(type(r.steps) == "table" and r.steps or {}) do
        if type(st) == "table" and st.stationKey and E and type(E.StationCategory) == "function" then
            local ok, cat = pcall(E.StationCategory, st.stationKey, slug)
            if ok and cat == "t2_camp" then addSet("允許 T2 營地製造台")
            elseif ok and cat == "t3_camp" then addSet("允許 T3 營地製造台") end
        end
    end
    if #needSetList == 0 then needSetList[1] = "（排除的那幾類全部打開）" end
    say(string.format("補強試算：在手冊設定打開 %s，可以排到 %d 級（現在 %d）。%s設定沒有幫你改，要不要開你決定。",
        table.concat(needSetList, "、"), n, b, #items > 0 and ("要先拿到：" .. table.concat(items, "、") .. "。") or ""))
    return true
end

local function bgFinishTask()
    local st = bgState
    if not st then return end
    local task = st.tasks[st.i]
    local r = st.job and st.job.result
    local said = false
    if type(r) == "table" and finalResult(r) then
        local ok, v
        if task.kind == "secondary" then ok, v = pcall(reportSecondary, task, st.base, r, st.slug)
        else ok, v = pcall(reportExcluded, task, st.base, r, st.slug) end
        said = ok and v or false
        pcall(noteAlt, { t = now(), slug = st.slug, kind = task.kind, other = task.other, baseReach = reachOf(st.base), reach = reachOf(r),
            baseObj = objectiveOf(st.base), obj = objectiveOf(r), said = said })
    end
    st.job = nil
    st.i = st.i + 1
end

local bgFrame
local function bgStep()
    local st = bgState
    if not st then if bgFrame then bgFrame:Hide() end return end
    local S = _G.DF_NS and _G.DF_NS.ProfRouteSolver
    if not S or (GetTime and (GetTime() - st.started) > BG_MAX_SEC) then bgState = nil return end
    if not st.job then
        local task = st.tasks[st.i]
        if not task then bgState = nil return end
        local ok, job = pcall(st.newJob, st.slug, task.opts)
        if not ok or type(job) ~= "table" then st.i = st.i + 1 return end
        st.job = job
        return
    end
    inBg = true
    local ok, done = pcall(S.Run, st.job, BG_SLICE_MS)
    inBg = false
    if not ok then st.job = nil; st.i = st.i + 1 return end
    if done or st.job.finished then bgFinishTask() end
end

local function startAlternatives(slug, base, newJob)
    if DB and (DB.fixOff or DB.altOff) then return end
    local m = mainOpts[slug]
    if not m or type(m.opts) ~= "table" then return end
    local opts = m.opts
    if opts.snapshot or opts.scheme == "fixed" or opts.scheme == "fishing" then return end
    local tasks = {}
    -- 1. 聯合升級另一主專業
    if not opts.allowSecondaryLeveling then
        local E = _G.DF_NS and _G.DF_NS.ProfEconomy
        local okP, profs = pcall(function() return E and E.Professions and E.Professions() or {} end)
        local other
        for s2, v in pairs(okP and type(profs) == "table" and profs or {}) do
            if s2 ~= slug and CRAFT_PARTNER[s2] and type(v) == "table" and not v.unlearned and (tonumber(v.cur) or 0) > 0 then other = s2 end
        end
        if other then
            local o2 = shallowCopy(opts)
            o2.allowSecondaryLeveling = true
            tasks[#tasks + 1] = { kind = "secondary", other = other, opts = o2 }
        end
    end
    -- 2. 排除的那幾類（只在排不到目標時）
    if reachOf(base) < (tonumber(base.target) or 0) then
        local o2, changed = shallowCopy(opts), false
        for k, v in pairs(EXCL_MODS) do
            local cur = opts[k]
            if cur == nil then cur = EXCL_DEFAULT[k] end
            if cur ~= v then o2[k] = v; changed = true end
        end
        if changed then tasks[#tasks + 1] = { kind = "excluded", opts = o2 } end
    end
    if #tasks == 0 then return end
    bgState = { slug = slug, base = base, tasks = tasks, i = 1, started = (GetTime and GetTime()) or 0, newJob = newJob }
    if not bgFrame then
        bgFrame = CreateFrame("Frame")
        bgFrame:SetScript("OnUpdate", function() bgStep() end)
    end
    bgFrame:Show()
end

local hookedOC = false
local function hookOptimizer()
    if hookedOC then return true end
    local S = _G.DF_NS and _G.DF_NS.ProfRouteSolver
    local OC = S and S.OptimizerCore
    if type(OC) ~= "table" or type(OC.solve_profession_route) ~= "function" then return false end
    local orig = OC.solve_profession_route

    -- 手冊算一條路線的時間上限調高（接著排要多算幾段）：包 NewJob，只改這次的選項，不動手冊的設定表
    if type(S.NewJob) == "function" then
        local origNew = S.NewJob
        S.NewJob = function(slug, opts, ...)
            if type(opts) == "table" and not (DB and DB.fixOff) then
                local cur = tonumber(opts.cpuLimitMs) or 8000
                if cur < CPU_LIMIT_MS then opts.cpuLimitMs = CPU_LIMIT_MS end
            end
            if type(slug) == "string" and type(opts) == "table" then
                mainOpts[slug] = { opts = shallowCopy(opts), at = (GetTime and GetTime()) or 0 }
            end
            bgState = nil   -- 你一按「開始計算」，背景試算那份就不要了
            return origNew(slug, opts, ...)
        end
        -- 手冊算完（結果不是「計算中」）→ 背景試算（只提醒）
        local RA = _G.DF_NS and _G.DF_NS.ProfRouteAuto
        if RA and type(RA.OnPlanChanged) == "function" then
            RA.OnPlanChanged(function(slug, result)
                if inBg or type(slug) ~= "string" or not finalResult(result) or not mainOpts[slug] then return end
                local key = tostring(result.planID) .. "|" .. tostring(result.cacheSignature) .. "|" .. tostring(result.plannedTo) .. "|" .. tostring(result.status)
                if altSeen[key] then return end
                altSeen[key] = true
                pcall(startAlternatives, slug, result, origNew)
            end)
        end
    end

    -- 不能包在 pcall 裡呼叫原本的：手冊算的時候會讓出（coroutine yield），pcall 會擋住
    OC.solve_profession_route = function(problem, market, player, options, s, t, ...)
        local extra = pack(...)
        local res = pack(orig(problem, market, player, options, s, t, ...))
        if (DB and DB.fixOff) or type(market) ~= "table" or type(problem) ~= "table" then
            pcall(record, problem, market, player, options, s, t, unpack(res, 1, res.n))
            return unpack(res, 1, res.n)
        end
        local prof = tostring(problem.profession or "?")

        -- 一段：照手冊算 → 整數次買不夠就請它少用一點重排（0.2）→ 還到不了就試拿掉中間材料的原料（0.2.2）
        -- mkt＝這一段用的拍賣行（接著排時是扣掉前面買的）；夠不夠也對 mkt。回傳：結果、是不是「整數次買不夠又修不好」、紀錄
        -- 手冊自己：一段少於 10 級時，換配方不加成本、每個配方至少升 1 級就好（不然至少要 5 級，一兩級的小段永遠排不出來）
        local smallOpts = nil
        local function optsFor(a, b)
            if type(options) ~= "table" or (tonumber(b) or 0) - (tonumber(a) or 0) >= 10 then return options end
            if options.min_segment_points == 1 and (options.switch_cost_ratio or 0) == 0 then return options end
            if not smallOpts then
                smallOpts = {}
                for k, v in pairs(options) do smallOpts[k] = v end
                smallOpts.min_segment_points = 1
                smallOpts.switch_cost_ratio = 0.0
            end
            return smallOpts
        end
        local function solveSeg(mkt, ply, a, b, first)
            local segT0 = clockMs()
            local options = optsFor(a, b)
            local r = first or pack(orig(problem, mkt, ply, options, a, b, unpack(extra, 1, extra.n)))
            local rk = rawKey(problem, a)
            local bud = budgetEntry(rk)
            local function repair(base, rr, maxTries)
                if bad(rr[1]) then return rr, nil end
                local ok, short = pcall(shortages, problem, mkt, ply, rr[1])
                if not ok or not short then return rr, nil end
                if bud.ms >= EXTRA_BUDGET_MS then maxTries = 0 end
                local caps, tries, firstList = {}, 0, {}
                for id, x in pairs(short) do firstList[#firstList + 1] = { id = id, need = x.need, have = x.have } end
                table.sort(firstList, function(x, y) return x.id < y.id end)
                local best = nil
                while ok and short and tries < (maxTries or MAX_TRIES) do
                    tries = tries + 1
                    for id, x in pairs(short) do
                        local cur = caps[id] or x.have
                        caps[id] = math.max(0, math.floor(cur - math.max(x.need - x.have, x.per, 1)))
                    end
                    local okm, m2 = pcall(cappedMarket, base, caps)
                    if not okm then break end
                    local c0 = clockMs()
                    local r2 = pack(orig(problem, m2, ply, options, a, b, unpack(extra, 1, extra.n)))
                    bud.ms = bud.ms + (clockMs() - c0)
                    if bad(r2[1]) then break end
                    ok, short = pcall(shortages, problem, mkt, ply, r2[1])
                    if ok and not short then best = r2 end
                end
                return best, { t = (time and time()) or 0, s = a, target = b, tries = tries, ok = best ~= nil, items = firstList }
            end

            local fixed, entry = repair(mkt, r)
            local broken = false
            if entry then
                if fixed then r = fixed else broken = true end
            end
            local rawUsed = nil
            local nowT = (GetTime and GetTime()) or 0
            if DB and DB.traceOn then
                DB.trace = DB.trace or {}
                if #DB.trace < 300 then DB.trace[#DB.trace + 1] = string.format("  seg %s->%s bud=%.0f miss=%s", tostring(a), tostring(b), bud.ms, tostring(rawMiss[rk])) end
            end
            local good = rawGood[rk]
            if good and nowT - good.at > RAW_MISS_SEC then good = nil; rawGood[rk] = nil end
            local missed = rawMiss[rk] and nowT - rawMiss[rk] < RAW_MISS_SEC
            if tonumber(b) and (broken or reachedOf(r[1], a) < tonumber(b)) and (good or (bud.ms < EXTRA_BUDGET_MS and not missed)) then
                local okL, raws = pcall(intermediateRaws, problem, mkt, a, b)
                if okL and raws then
                    -- 試的順序：這個起點之前試成功過的那一組 → 全部一起拿掉 → 一樣一樣（剩最少的先）
                    local sets = {}
                    if good then
                        local byId = {}
                        for _, x in ipairs(raws) do byId[x.id] = x end
                        local gs = {}
                        for _, id in ipairs(good.ids) do if byId[id] then gs[#gs + 1] = byId[id] end end
                        if #gs > 0 then sets[#sets + 1] = gs end
                    end
                    if not missed and bud.ms < EXTRA_BUDGET_MS then
                        if #raws > 1 then sets[#sets + 1] = raws end
                        for i = 1, math.min(#raws, MAX_RAW_TRIES) do sets[#sets + 1] = { raws[i] } end
                    end
                    local baseReach = broken and (tonumber(a) or 0) or reachedOf(r[1], a)
                    local got, improved, brokenBest = nil, false, nil
                    local t0 = clockMs()
                    for i, set in ipairs(sets) do
                        if i > 1 and (clockMs() - t0 > RAW_BUDGET_MS or bud.ms >= EXTRA_BUDGET_MS) then break end
                        local caps = {}
                        for _, x in ipairs(set) do caps[x.id] = 0 end
                        local okm, m2 = pcall(cappedMarket, mkt, caps)
                        if okm then
                            local c0 = clockMs()
                            local r2 = pack(orig(problem, m2, ply, options, a, b, unpack(extra, 1, extra.n)))
                            bud.ms = bud.ms + (clockMs() - c0)
                            if DB and DB.traceOn and DB.trace and #DB.trace < 300 then
                                local ids = {}
                                for _, x in ipairs(set) do ids[#ids + 1] = tostring(x.id) .. "(" .. tostring(x.have) .. ")" end
                                DB.trace[#DB.trace + 1] = string.format("   raw try %s->%s drop %s → reach %s status %s", tostring(a), tostring(b),
                                    table.concat(ids, ","), tostring(reachedOf(r2[1], a)), tostring(r2[1] and r2[1].status))
                            end
                            if reachedOf(r2[1], a) > baseReach then
                                -- 拿掉這組原料確實排得比較遠：記起來，這個起點之後（手冊往下縮目標再算）先用這組
                                if not improved then
                                    local ids = {}
                                    for _, x in ipairs(set) do ids[#ids + 1] = x.id end
                                    rawGood[rk] = { ids = ids, at = nowT }
                                    improved = true
                                end
                                local r3, e3 = repair(m2, r2, 3)
                                if r3 then
                                    got = { res = r3, set = set, fix = e3 }
                                    baseReach = reachedOf(r3[1], a)
                                    if baseReach >= tonumber(b) then break end
                                elseif not brokenBest or reachedOf(r2[1], a) > reachedOf(brokenBest.res[1], a) then
                                    -- 排得到、但照整數次買有一兩樣不夠：留著，接著排時取它前面買得起的那一截
                                    brokenBest = { res = r2, set = set, fix = e3 }
                                end
                            end
                        end
                    end
                    if got then
                        r, broken, rawUsed = got.res, false, got
                        if got.fix then entry = got.fix end
                        rawMiss[rk] = nil
                    elseif brokenBest and (broken or bad(r[1])) then
                        r, broken, rawUsed = brokenBest.res, true, brokenBest
                        if brokenBest.fix then entry = brokenBest.fix end
                    elseif not improved then
                        rawMiss[rk] = nowT
                    end
                end
            end
            if DB and DB.traceOn then
                DB.trace = DB.trace or {}
                if #DB.trace < 300 then
                    DB.trace[#DB.trace + 1] = string.format("%s %s->%s reach=%s broken=%s raw=%s fix=%s %.0fms",
                        prof, tostring(a), tostring(b), tostring(reachedOf(r[1], a)), tostring(broken), tostring(rawUsed ~= nil), tostring(entry and entry.ok), clockMs() - segT0)
                end
            end
            return r, broken, entry, rawUsed
        end

        -- 注意：會呼叫手冊算路線（會讓出）的地方都不能包 pcall；只有不會讓出的小工具包 pcall
        local r1, broken, entry, rawUsed = solveSeg(market, player, s, t, res)
        res = r1
        local function noteFirst(quiet)
            if entry then pcall(noteFix, entry, quiet) end
            if rawUsed and not broken then
                local items = {}
                for _, x in ipairs(rawUsed.set) do items[#items + 1] = { id = x.id, via = x.via, have = x.have } end
                pcall(noteRaw, { t = (time and time()) or 0, s = s, target = t, reached = reachedOf(res[1], s), items = items }, quiet)
            end
        end

        -- 0.3：接著排
        local nT = tonumber(t)
        local ek = rawKey(problem, s)
        local nowT = (GetTime and GetTime()) or 0
        local usable = not broken and not bad(res[1])
        local reach = usable and reachedOf(res[1], s) or (tonumber(s) or 0)
        if nT and reach < nT and not (extMiss[ek] and nowT - extMiss[ek] < RAW_MISS_SEC) then
            local function extend()
                local t0 = clockMs()
                local function timeLeft() return clockMs() - t0 < EXT_BUDGET_MS end
                local segs, used = {}, {}
                local cur, ply, mkt = tonumber(s) or 0, player, market
                local function takeSeg(sol)
                    local okD, d = pcall(integerDemand, problem, ply, sol)
                    if not okD then return false end
                    local okP, p2 = pcall(advancePlayer, problem, ply, sol)
                    if not okP then return false end
                    for id, q in pairs(d) do used[id] = (used[id] or 0) + q end
                    local okM, m2 = pcall(consumedMarket, market, used)
                    if not okM then return false end
                    segs[#segs + 1] = sol
                    ply, mkt = p2, m2
                    cur = reachedOf(sol, cur)
                    return true
                end
                local skipFull = true          -- 第一段整段（s→t）上面已經算過
                if usable and reach > cur then
                    if not takeSeg(res[1]) then return nil end
                end
                local guard = 0
                while cur < nT and guard < MAX_SEGS and timeLeft() do
                    guard = guard + 1
                    local got = nil
                    if not skipFull then
                        local rr, br = solveSeg(mkt, ply, cur, nT)
                        if not br and not bad(rr[1]) and reachedOf(rr[1], cur) > cur then
                            got = rr[1]
                        elseif br and not bad(rr[1]) then
                            local okP, pre = pcall(salvagePrefix, problem, mkt, ply, rr[1], cur)
                            if okP and pre and reachedOf(pre, cur) > cur then got = pre end
                        end
                    elseif broken and not bad(res[1]) then
                        local okP, pre = pcall(salvagePrefix, problem, mkt, ply, res[1], cur)
                        if okP and pre and reachedOf(pre, cur) > cur then got = pre end
                    end
                    skipFull = false
                    if not got then
                        -- 往下縮：找從 cur 排得到的最高那一級
                        local lo, hi = cur + 1, nT - 1
                        while lo <= hi and timeLeft() do
                            local mid = math.floor((lo + hi) / 2)
                            local rr, br = solveSeg(mkt, ply, cur, mid)
                            if not br and not bad(rr[1]) and reachedOf(rr[1], cur) >= mid then
                                got = rr[1]; lo = mid + 1
                            else
                                hi = mid - 1
                            end
                        end
                    end
                    if not got then break end
                    if not takeSeg(got) then break end
                end
                -- 排不到目標：算「還差哪些材料」（剩下那段當拍賣行要多少有多少，排一條，看要買的比拍賣行剩下的多多少）
                if cur < nT and timeLeft() then
                    local inf = {}
                    for k, v in pairs(market) do inf[k] = v end
                    inf.buy = nil
                    inf.buy_fn = function(id)
                        -- 拍賣行剩的照原價；超過的當作「另外弄到」，價錢算很貴（十倍、至少 5 金），讓它挑最少要另外弄的那條
                        local raw = rawBuy(mkt, id)
                        if type(raw) == "number" then return raw end
                        local out, maxP = {}, 0
                        for i = 1, (type(raw) == "table" and #raw or 0) do
                            local nt = {}
                            for k2, v2 in pairs(raw[i]) do nt[k2] = v2 end
                            out[#out + 1] = nt
                            local p0 = tonumber(nt.unit_price or nt.unitPrice) or 0
                            if p0 > maxP then maxP = p0 end
                        end
                        if maxP <= 0 then
                            local orig0 = rawBuy(market, id)
                            if type(orig0) == "table" then
                                for i = 1, #orig0 do
                                    local p0 = tonumber(orig0[i].unit_price or orig0[i].unitPrice) or 0
                                    if p0 > maxP then maxP = p0 end
                                end
                            end
                        end
                        out[#out + 1] = { unit_price = math.max(maxP * 10, 50000), max_qty = math.huge, bundle_size = 1,
                            source = "market", real_item_id = id }
                        return out
                    end
                    local rr = pack(orig(problem, inf, ply, options, cur, nT, unpack(extra, 1, extra.n)))
                    local items = {}
                    if not bad(rr[1]) then
                        local okD, d = pcall(integerDemand, problem, ply, rr[1])
                        for id, need in pairs(okD and d or {}) do
                            local have = supplyOf(problem, mkt, id)
                            if need > have then
                                local ore = ORE_OF[id]
                                items[#items + 1] = { id = id, need = need, have = have, ore = ore,
                                    oreHave = ore and supplyOf(problem, market, ore) or nil }
                            end
                        end
                        table.sort(items, function(x, y) return (x.need - x.have) > (y.need - y.have) end)
                    end
                    pcall(noteShort, { prof = prof, s = tonumber(s), t = nT, reached = cur, items = items,
                        noRoute = bad(rr[1]) or nil, at = (time and time()) or 0 })
                end
                if #segs == 0 then return nil end
                local okC, sol = pcall(combine, segs, tonumber(s) or 0, nT)
                if not okC then return nil end
                -- 接起來的整條照手冊的買法對原本的拍賣行再對一次（不夠就不用）
                local okSh, short = pcall(shortages, problem, market, player, sol)
                if not okSh or short then return nil end
                if cur >= nT and not inBg then shortInfo[prof] = nil end
                return sol
            end
            local ext = extend()
            local okE = true
            if okE and ext then
                noteFirst(true)
                local keep = res
                res = pack(ext, unpack(keep, 2, keep.n))   -- 第二個以後的回傳值照原本的（手冊只用第一個）
                if res.n < keep.n then res.n = keep.n end
                broken = false
                extMiss[ek] = nil
                pcall(noteExt, { s = s, target = t, reached = reachedOf(ext, s), segs = ext.foreverStitched })
                if DB and not inBg then
                    DB.extLog = DB.extLog or {}
                    table.insert(DB.extLog, 1, { t = (time and time()) or 0, prof = prof, s = s, target = t,
                        reached = reachedOf(ext, s), segs = ext.foreverStitched })
                    while #DB.extLog > 20 do table.remove(DB.extLog) end
                end
            else
                extMiss[ek] = nowT
                noteFirst(false)
            end
        else
            noteFirst(false)
            if nT and reach >= nT and not inBg then shortInfo[prof] = nil end
        end

        if broken then
            -- 照整數次買怎樣都不夠：原樣交回，手冊會把整條路線丟掉、一步都不給。
            -- 改成交回「到不了」，手冊就會自己把目標往下縮、排出買得到的那一段。
            local copy = {}
            for k, v in pairs(res[1]) do copy[k] = v end
            copy.status, copy.steps, copy.reached_skill = "unreachable", {}, tonumber(s) or copy.start_skill
            res = pack(copy)
        end
        pcall(record, problem, market, player, options, s, t, unpack(res, 1, res.n))
        return unpack(res, 1, res.n)
    end
    hookedOC = true
    return true
end

ForeverDFFixInternal = { shortages = shortages, cappedMarket = cappedMarket, integerDemand = integerDemand, intermediateRaws = intermediateRaws,
    consumedMarket = consumedMarket, combine = combine, shortInfo = shortInfo,
    bgActive = function() return bgState ~= nil end }

SLASH_FOREVERDFFIX1 = "/手冊原因"
SLASH_FOREVERDFFIX2 = "/dffix"
SlashCmdList.FOREVERDFFIX = function(msg)
    msg = type(msg) == "string" and msg:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if msg == "試算" or msg == "alt" then
        if DB then
            DB.altOff = not DB.altOff or nil
            say(DB.altOff and "背景試算關掉了（算完不再試「聯合升級」「排除的打開」）。再打一次 /手冊原因 試算 打開。"
                or "背景試算打開了：算完會在背景試「聯合升級另一主專業」和（排不到目標時）「排除的配方打開」，比較好才說。")
        end
        return
    end
    if msg == "錄" or msg == "capture" then
        if DB then
            DB.captureOn = not DB.captureOn or nil
            if not DB.captureOn then DB.capture, DB.history, DB.last = nil, nil, nil end
            say(DB.captureOn and "開始錄：之後每次「開始計算」都把手冊算路線的輸入存一份（/reload 後寫進存檔）。再打 /手冊原因 錄 關掉。"
                or "不錄了，錄過的那份也清掉。")
        end
        return
    end
    local ns = _G.DF_NS
    local PD = ns and ns.ProfModule
    local plan = PD and PD.autoSnapshot
    local sinfo, sslug = partialOf(plan, PD)
    if sinfo and hasSteps(plan) then
        reportShort(plan, sinfo, sslug, true)
        return
    end
    if stuck(plan) then
        local c = collect(plan)
        say("全部原因（" .. #c.all .. " 項）：")
        for _, s in ipairs(c.blockers) do say("  卡在這一級：" .. s) end
        for _, s in ipairs(c.gaps) do say("  學不到：" .. s) end
        for i, s in ipairs(c.all) do say("  " .. i .. ". " .. s) end
        if #c.all == 0 and #c.blockers == 0 and #c.gaps == 0 then say("  手冊沒有留下原因。") end
        save(plan, curSlug(PD))
        return
    end
    if not hooked then
        say("還沒接上無限副本手冊（要先打開手冊的「專業」頁一次）。")
    elseif not plan then
        say("手冊現在沒有算好的路線：到 手冊 → 專業 → 升級 按「開始計算」，算完再打 /手冊原因。")
    else
        say("手冊這次有算出路線（或還在算），沒有要補的原因。")
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        ForeverDFFixDB = type(ForeverDFFixDB) == "table" and ForeverDFFixDB or {}
        DB = ForeverDFFixDB
        DB.v = 5
        DB.captureOff = nil
        if not DB.captureOn then DB.capture, DB.history, DB.last = nil, nil, nil end   -- 查問題用的那幾份（很大）不留
    end
    if not hooked then install() end
    if not hookedOC then hookOptimizer() end
end)

ForeverDFFix = {
    Install = install,
    Stuck = stuck,
    Collect = collect,
    ShortReason = shortReason,
    Report = report,
}
