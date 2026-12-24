-- 塑造者殿堂 3001、達拉然城 2959、克羅多克要塞 3039：手冊自己不去找你在哪（Core/MapUI.lua 的 MC.NoLocate，2.2.25 加的，沒寫原因），
-- 所以這三張副本地圖上一直沒有「你」。2026-12-24 在塑造者殿堂實際量過：照樣算得出來，站在平地上跟手冊自己的地板只差 0.1 碼。→ 劃掉這三個。
-- 只劃這三個：作者以後再加別的，照他的。手冊一定先載入（toc 的 OptionalDeps），所以這裡直接改得到；沒裝手冊就什麼都不做。
local df = rawget(_G, "DF_NS")
local skip = type(df) == "table" and type(df.MapCalib) == "table" and df.MapCalib.NoLocate
if type(skip) == "table" then
    for _, map in ipairs({ 3001, 2959, 3039 }) do skip[map] = nil end
end
