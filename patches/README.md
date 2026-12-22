# 共用補丁

這裡放「改別人插件的一小段程式」的補丁。

**規矩（2026-11-15 起）：我們做的補丁一律做成這裡的共用補丁**，不再做只在一台電腦的本機補丁，這樣用「更新插件」的每個人（包括朋友）雙擊就會拿到。補丁沒用了（作者自己修好）就在 `addons_list.json` 標 `"retired": true`，大家一起停。

更新程式（v1.3.6 起）每次雙擊時會讀線上清單的 `patches`，
下載補丁檔（檢查碼要對），在你的電腦上把那個插件的檔案補好；補過了就不再補，被插件的新版蓋掉就再補一次。

- 補丁裡**不放原作者的程式碼**：要改的位置用「每一行的 SHA-256 檢查碼」認，補丁只寫我們改的部分。
- 原作者改到那幾行（檢查碼對不上）時，整個補丁不補、檔案不動，畫面會寫「套不上」。
- 補之前的原檔留在 `插件更新\本機補丁\補之前的原檔\<日期時間>\`。
- **作者自己修好了**：作者的新版本來就會整個蓋掉舊檔（補丁跟著沒了）；我們再把那個補丁標成停用（`"retired": true`），大家就不再補，不會擋到作者。
  補丁檔也可以寫 `maxVersion`＋`versionFolder`（只補到那一版），插件比它新就不補。
- 不想要補丁：`addons.json` 寫 `"sharedPatches": false`（全部不要），或 `"skipPatches": ["補丁 id"]`（某幾個不要）。

| id | 插件 | 修什麼 |
|---|---|---|
| df-class-simtab | 無限副本手冊 職業模組 | **11/22 停用：作者 DungeonsForever 職業模組 2.0.3 自己改成貼在分頁旁的自己的按鈕（不再加進暴雪的分頁清單），清單標 retired。** 「天賦模擬」原本被加進暴雪天賦視窗的分頁清單，打怪中按 N 會被遊戲擋下（介面功能因插件而失效）。改成貼在分頁旁邊的一顆自己的按鈕。 |
| spf-secret-title | Shortest Path Forever | **11/14 停用：作者 v1.37.0 自己修好了（同一處改用 canaccessvalue），清單標 retired。** 11/13 起，滑鼠移到小地圖時，提示框第一行有時是遊戲不讓插件讀的值（密封值）；v1.34.3 直接拿來比對會出錯。補丁在比對前先問「是不是密封值」，是就跳過（那時不改成路線目的地名字）。 |
| questie-questlog-taint | Questie | **11/26 停用：Questie 12.13.0 起在永恆上自己先處理好（12.15.0 TrackerUtils:ShowQuestLog 的 Forever 那段先 return），我們加的那幾行永遠跑不到，清單標 retired。** 在 Questie 追蹤清單上點任務名字（或右鍵「顯示任務日誌」），Questie 用插件程式叫暴雪打開任務日誌，世界地圖那次登入就被記成「插件動過」，之後戰鬥中按 M 開地圖會被遊戲擋下（介面功能因插件而失效）。在永恆上改成不從 Questie 開，聊天框提示「請按 L 打開任務日誌」。 |
| ofa-map-taint-questlog | OneForAll（UI/DungeonHelpers.lua） | 地城頁任務旁的任務日誌按鈕原本用插件程式開任務日誌（永恆的任務日誌在世界地圖裡，同上會被擋；跟 Questie 那個一樣）。改成只把任務選好，提示「請按 L 打開任務日誌」。 |
| ofa-map-taint-gearmarks | OneForAll（UI/GearMarks.lua） | 找「獎勵有裝備」的任務時原本用插件程式開任務日誌（同上）。改成只選好，提示按 L。 |
| ofa-map-taint-dungeonmap | OneForAll（UI/DungeonMap.lua） | 地城地圖視窗的「世界地圖」按鈕、副本裡 M 被 OneForAll 接走但那裡沒有地城地圖時，原本用插件程式開世界地圖（同上）。改成提示「請按 L 打開世界地圖」。 |
| ofa-tracker-marks-combat | OneForAll（UI/RunTracker.lua） | 地城追蹤器在戰鬥中被收起來時，會順手去收「團隊標記」那一列；那一列是遊戲保護的框，戰鬥中插件不能動 → 跳「介面功能因插件而失效」（12/19 記到 8 次，6.19.1 還在）。改成戰鬥中先不動它，打完它自己會收。 |
| polestar-zhtw-plus-texts | Polestar 中文包（Polestar_zhTW\Texts.lua） | 不是修錯，是接線：在中文包把指南句子交給 Polestar 那一行之前，加一行讓「Polestar 中文補充」（`!PolestarPlus_zhTW`）先補上作者還沒翻的句子（作者有翻的不動）。沒裝中文補充的話這一行什麼都不做。Polestar 出新版蓋掉就再補一次。 |
| polestar-zhtw-plus-ui | Polestar 中文包（Polestar_zhTW\Interface.lua） | 同上，介面文字：在 `local L = ns.L` 之後加一行，讓中文補充先放進作者沒翻的介面字（作者後面有翻的會蓋過去，作者優先）。 |
| df-mapfloor-scale | 無限副本手冊（Core/MapWindow.lua） | 進副本跳出的小地圖底下那排樓層按鈕（例：奧達曼「守衛者大廳／卡茲格羅斯的王座／奧達曼副本外地圖」）跑到地圖右邊外面。原因：小地圖縮成 76%、按鈕那排跟主視窗一樣 100%，作者對齊時直接拿兩個不同縮放的座標相減，按鈕停在「地圖離螢幕左邊的距離 × 1.32」的地方（地圖越靠右偏越多）。補丁在後面加一行：先換成螢幕上的位置再算要移多少。2.1.88（11/12）起有，2.1.139 還沒修。 |
| df-profbid-secret | 無限副本手冊 專業模組（Core/ProfFollowEngine.lua） | 開著專業路線時，手冊會聽系統訊息、每 2 秒掃一次聊天框找「競標成功」。副本、戰場裡的訊息是遊戲保密的，插件一讀就報錯，而且掃聊天框會卡在那一則一直重報。補丁加一行：保密的先跳過。 |
| df-routestyle-nil | 無限副本手冊（Core/MapUI.lua） | 副本地圖的「路線」選單按「路線樣式」會報錯：叫到一個寫在下面才宣告的函式。樣式有存，但地圖不會馬上重畫。補丁加一行：先借到那個函式。 |
| df-darkmoon-rep | 無限副本手冊 探索模組（DungeonsForeverExplore/Core/ExploreDarkmoon.lua） | 打開「探索 → 暗月馬戲團」那一頁，遊戲查不到你的暗月聲望時會改叫一個永恆沒有的舊函式，一叫就報錯。補丁加一行：沒有舊函式就當 0。 |
| gi-raidswap-say | GearInsight 團本頁（GearInsight_Forever_Raid/RaidAssignUI.lua） | 「任務分配」裡右鍵點名字互換、按「全本換人」會報錯：叫到一個寫在下面才宣告的函式。互換有做，但畫面不更新、也沒有提示。補丁加一行：先有一個同樣用途的函式。 |
| details-bg-end | Details!（core/parser_nocleu1.lua） | 戰場結束那一下，如果整場都沒打到架、或中途重新載入過介面，Details 會報一次錯（拿不到最後一場戰鬥的編號、沒記到開始時間）。補丁加兩行：沒有就用 0。 |
