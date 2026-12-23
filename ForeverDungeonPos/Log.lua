-- 紀錄：每進一次副本記一份（最多 8 份），存在 WTF\...\SavedVariables\ForeverDungeonPos.lua。出問題時給寫插件的人看。
local _, ns = ...
local Log = {}
ns.Log = Log

local RUNS, EVENTS = 8, 120
local run, started

function Log.Begin(map, name, how)
    local runs = ns.db.runs
    run, started = { map = map, name = name, how = how, at = time(), build = (select(2, GetBuildInfo())), v = ns.VERSION, n = {}, e = {} }, GetTime()
    runs[#runs + 1] = run
    while #runs > RUNS do table.remove(runs, 1) end
end

function Log.Event(text)
    if run and #run.e < EVENTS then run.e[#run.e + 1] = ("%.1f %s"):format(GetTime() - started, text) end
end

function Log.Count(what, n)
    if run then run.n[what] = (run.n[what] or 0) + (n or 1) end
end

function Log.Finish()
    if run then run.min = math.floor((GetTime() - started) / 6) / 10 end
    run = nil
end
