-- 無限副本手冊 補強 0.2.2（ForeverDFFix）
-- 手冊（DungeonsForever 專業模組）算不出升級路線、一步都沒排出來時，
-- 畫面只寫「資料或價格不完整」，真正的原因清單只在「有步驟」時才顯示，所以永遠看不到。
-- 這個插件只「讀」手冊算完的結果（DF_NS.ProfModule.autoSnapshot 那一份），
-- 把原因：①接在狀態那行後面（短的）②印在聊天框（每次算完一次）③存起來（/手冊原因 看全部）。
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
    if not DB then return end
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

local fixNote = { last = 0 }
local function noteFix(entry)
    if not DB then return end
    DB.fixLog = DB.fixLog or {}
    table.insert(DB.fixLog, 1, entry)
    while #DB.fixLog > 20 do table.remove(DB.fixLog) end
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
local function noteRaw(entry)
    if not DB then return end
    DB.rawLog = DB.rawLog or {}
    table.insert(DB.rawLog, 1, entry)
    while #DB.rawLog > 20 do table.remove(DB.rawLog) end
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
    table.sort(list, function(a, b) return a.id < b.id end)
    return #list > 0 and list or nil
end

local MAX_RAW_TRIES = 3
local RAW_BUDGET_MS = 1000   -- 「拿掉原料再算」每一次最多花多久（手冊整條路線只給 8 秒）
local function clockMs()
    if debugprofilestop then
        local ok, v = pcall(debugprofilestop)
        if ok and type(v) == "number" then return v end
    end
    return ((GetTime and GetTime()) or 0) * 1000
end
-- 同一個專業、同一個起點，試過「拿掉原料」沒用，就先不要再試（手冊會一直縮小目標重算，每次都試會把它算路線的時間用光）
local rawMiss = {}
local RAW_MISS_SEC = 90
local function rawKey(problem, s)
    return tostring(type(problem) == "table" and problem.profession or "?") .. ":" .. tostring(s)
end
-- 補強自己多算的時間：同一個專業、同一個起點，90 秒內最多多花 2 秒（手冊整條路線只給 8 秒，不能被我們用光）
local spent = {}
local EXTRA_BUDGET_MS = 2000
local function budgetEntry(rk)
    local nowT = (GetTime and GetTime()) or 0
    local e = spent[rk]
    if not e or nowT - e.at > RAW_MISS_SEC then
        e = { at = nowT, ms = 0 }
        spent[rk] = e
    end
    return e
end
local hookedOC = false
local function hookOptimizer()
    if hookedOC then return true end
    local S = _G.DF_NS and _G.DF_NS.ProfRouteSolver
    local OC = S and S.OptimizerCore
    if type(OC) ~= "table" or type(OC.solve_profession_route) ~= "function" then return false end
    local orig = OC.solve_profession_route
    -- 不能包在 pcall 裡呼叫原本的：手冊算的時候會讓出（coroutine yield），pcall 會擋住
    OC.solve_profession_route = function(problem, market, player, options, s, t, ...)
        local extra = pack(...)
        local res = pack(orig(problem, market, player, options, s, t, ...))
        if (DB and DB.fixOff) or type(market) ~= "table" then
            pcall(record, problem, market, player, options, s, t, unpack(res, 1, res.n))
            return unpack(res, 1, res.n)
        end

        -- 照整數次買不夠的那幾樣，告訴它「拍賣行少一點」再排（0.2）。
        -- base＝這次排路線用的行情（0.2.2 可能已經拿掉幾樣原料）；夠不夠一律對手冊原本的行情。
        -- 回傳：能用的結果（本來就夠、或重排後夠了）；排不出夠的回傳 nil。第二個是要記的紀錄。
        local rk = rawKey(problem, s)
        local bud = budgetEntry(rk)
        local function repair(base, r, maxTries)
            if bad(r[1]) then return r, nil end
            local ok, short = pcall(shortages, problem, market, player, r[1])
            if not ok or not short then return r, nil end
            if bud.ms >= EXTRA_BUDGET_MS then maxTries = 0 end
            local caps, tries, first = {}, 0, {}
            for id, x in pairs(short) do first[#first + 1] = { id = id, need = x.need, have = x.have } end
            table.sort(first, function(a, b) return a.id < b.id end)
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
                local r2 = pack(orig(problem, m2, player, options, s, t, unpack(extra, 1, extra.n)))
                bud.ms = bud.ms + (clockMs() - c0)
                if bad(r2[1]) then break end
                ok, short = pcall(shortages, problem, market, player, r2[1])
                if ok and not short then best = r2 end
            end
            return best, { t = (time and time()) or 0, s = s, target = t, tries = tries, ok = best ~= nil, items = first }
        end

        local fixed, entry = repair(market, res)
        local broken = false
        if entry then
            if fixed then res = fixed else broken = true end
        end

        -- 0.2.2：到不了、只到一半、或整數次買不夠又修不好 → 試「某樣中間材料的原料當作沒有」，讓它改成直接買中間材料。
        -- 只有排得比原本遠、而且照整數次買也夠（或修得好），才換成新的。
        local rawUsed = nil
        local nowT = (GetTime and GetTime()) or 0
        if tonumber(t) and (broken or reachedOf(res[1], s) < tonumber(t)) and bud.ms < EXTRA_BUDGET_MS
            and not (rawMiss[rk] and nowT - rawMiss[rk] < RAW_MISS_SEC) then
            local okL, raws = pcall(intermediateRaws, problem, market, s, t)
            if okL and raws then
                local sets = {}
                for i = 1, math.min(#raws, MAX_RAW_TRIES) do sets[#sets + 1] = { raws[i] } end
                if #raws > 1 then sets[#sets + 1] = raws end
                local baseReach = broken and (tonumber(s) or 0) or reachedOf(res[1], s)
                local got = nil
                local t0 = clockMs()
                for _, set in ipairs(sets) do
                    if clockMs() - t0 > RAW_BUDGET_MS or bud.ms >= EXTRA_BUDGET_MS then break end
                    local caps = {}
                    for _, x in ipairs(set) do caps[x.id] = 0 end
                    local okm, m2 = pcall(cappedMarket, market, caps)
                    if okm then
                        local c0 = clockMs()
                        local r2 = pack(orig(problem, m2, player, options, s, t, unpack(extra, 1, extra.n)))
                        bud.ms = bud.ms + (clockMs() - c0)
                        if reachedOf(r2[1], s) > baseReach then
                            local r3, e3 = repair(m2, r2, 3)
                            if r3 then
                                got = { res = r3, set = set, fix = e3 }
                                baseReach = reachedOf(r3[1], s)
                                if baseReach >= tonumber(t) then break end
                            end
                        end
                    end
                end
                if got then
                    res, broken, rawUsed = got.res, false, got
                    if got.fix then entry = got.fix end
                    rawMiss[rk] = nil
                else
                    rawMiss[rk] = nowT
                end
            end
        end
        if entry then pcall(noteFix, entry) end
        if broken then
            -- 照整數次買怎樣都不夠：原樣交回，手冊會把整條路線丟掉、一步都不給。
            -- 改成交回「到不了」，手冊就會自己把目標往下縮、排出買得到的那一段（可以先照做，之後再算）。
            local copy = {}
            for k, v in pairs(res[1]) do copy[k] = v end
            copy.status, copy.steps, copy.reached_skill = "unreachable", {}, tonumber(s) or copy.start_skill
            res = pack(copy)
        end
        if rawUsed then
            local items = {}
            for _, x in ipairs(rawUsed.set) do items[#items + 1] = { id = x.id, via = x.via, have = x.have } end
            pcall(noteRaw, { t = (time and time()) or 0, s = s, target = t, reached = reachedOf(res[1], s), items = items })
        end
        pcall(record, problem, market, player, options, s, t, unpack(res, 1, res.n))
        return unpack(res, 1, res.n)
    end
    hookedOC = true
    return true
end

ForeverDFFixInternal = { shortages = shortages, cappedMarket = cappedMarket, integerDemand = integerDemand, intermediateRaws = intermediateRaws }

SLASH_FOREVERDFFIX1 = "/手冊原因"
SLASH_FOREVERDFFIX2 = "/dffix"
SlashCmdList.FOREVERDFFIX = function(msg)
    msg = type(msg) == "string" and msg:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if msg == "錄" or msg == "capture" then
        if DB then
            DB.captureOn = not DB.captureOn or nil
            if not DB.captureOn then DB.capture = nil end
            say(DB.captureOn and "開始錄：之後每次「開始計算」都把手冊算路線的輸入存一份（/reload 後寫進存檔）。再打 /手冊原因 錄 關掉。"
                or "不錄了，錄過的那份也清掉。")
        end
        return
    end
    local ns = _G.DF_NS
    local PD = ns and ns.ProfModule
    local plan = PD and PD.autoSnapshot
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
        if not DB.captureOn then DB.capture = nil end   -- 0.1.2／0.2 錄的那份（很大）不留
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
