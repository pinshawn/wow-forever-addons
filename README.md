# 魔獸世界：永恆（WoW Forever）自製小插件

給「插件自動更新」程式讀的插件來源：更新程式會讀這裡每個插件 `.toc` 的 `## Version:`，比你電腦裡的新就下載這個專案、換上新版（舊版會先備份）。

| 資料夾 | 插件 | 做什麼 |
|---|---|---|
| `AAA_NowarSansSwitch` | 有愛黑體切換 | 整個遊戲（包含插件）的字換成有愛黑體；插件裡的簡體字轉繁體（台灣用字）；「人物外框＋腳下圈圈（自己亮亮的）」一個勾：遊戲內建的自身醒目標示，只有自己看得到；小地圖「字」圓鈕開關 |
| `OneForAll_zhTW` | OneForAll 繁體中文包 | 把 OneForAll 的介面、地城、任務、物品名稱換成繁體中文；裝備提示的 BiS 跟 GearInsight 重複時，把 OneForAll 的關掉一次（要先裝 OneForAll） |
| `QuestieZoneOnly` | Questie 只顯示這一區 | Questie 任務追蹤標題旁一顆 [只看這區]：開關 Questie 自己的「只顯示目前區域的任務」；副本裡把它漏掉的任務補回來；任務清單進副本、進戰鬥不再自己收成一行（要先裝 Questie 12.18 以後的版本） |
| `!Details_zhTW` | Details! 繁體中文 | Details!（傷害統計）的介面翻成繁體中文，我們自己翻的；不改 Details! 本體（要先裝 Details!） |
| `ForeverLook` | 一鍵推薦外觀 | 在 Polestar 和 Questie 裡各放一套「推薦」設定，跟自己的設定一鍵切換（小地圖「推」圓鈕、/推薦）；自己的設定不會被改 |
| `!PolestarPlus_zhTW` | Polestar 中文補充 | Polestar（練等指南）繁體中文包還沒翻到的句子先補上中文；作者有翻的一律用作者的，作者翻好後從這裡刪掉。要配兩個共用補丁（`polestar-zhtw-plus-texts`、`polestar-zhtw-plus-ui`，更新程式會自動補）；/pszh 看補了幾句（要先裝 Polestar） |
| `ForeverAHScan` | 拍賣場掃描（滑鼠提示拍賣價） | 滑鼠提示在「售價：」下面顯示「拍賣：」一個的最低價，指著一堆時後面加「這 N 個：」整堆的價錢。價錢在無限副本手冊按拍賣行最上面的「掃描行情」時順便讀同一份全場清單，自己不去要（不搶 15 分鐘一次的名額）。0.4 起拿掉自動掃、摘要掃描、「掃描」分頁和給手冊的接口（手冊 2.2.1 起只用自己的掃描）。不幫你買賣 |
| `ForeverDFFix` | 無限副本手冊 補強 | 讓手冊「專業 → 升級」盡量排到目標（預設 300）：材料照整數次買會多要幾個、超過拍賣行數量時請它少用一點重排；中間材料（例：粗製磨刀石）「一部分自己做、一部分直接買」手冊排不出來時請它改成直接買；整段一次排不出來時一段一段接著排；真的排不到就在那行和聊天框寫出拍賣行還差哪些材料、差幾個。算不出來時把手冊藏起來的原因寫出來（含「沒有拍賣行全場掃描」要怎麼做；/手冊原因 看全部）。算一條路線的時間上限從 8 秒調到 30 秒。算完在背景試「聯合升級另一主專業」（例：有採礦就把礦熔成錠）和（排不到時）「排除的配方打開」，比較好才提醒，不改設定（/手冊原因 試算 關掉）。塑造者殿堂、達拉然城、克羅多克要塞的副本地圖也看得到自己（手冊把這三個的定位關掉了，這裡打開）。不改手冊的檔案；要先有手冊專業模組才裝 |
| `ForeverQuestMark` | 副本任務怪標記 | 要打的任務怪，名條左邊標骷髏。副本裡：遊戲藏了怪的編號，Polestar／Questie 認不出來時，改問遊戲「這隻跟你的任務有沒有關」；這個副本的任務都做完就不標。野外：Polestar 沒標、但 Questie 說是你還沒做完的任務要的怪也補上（例：Polestar 每樣任務物品只記最常掉的 8 種怪、任務「要用不用交」的東西它不記），日誌有數字的加「3/5」；東西已經在包包、任務可以交了就不標；要開 Questie（/任務怪 野外 開關）。/任務怪 開關、/任務怪 測 看目標為什麼標或不標。不用 Polestar 也能用 |
| `ForeverGuideSplit` | 導路分工 | 有開 Polestar 的人：地圖 Shift-點交給 Polestar（地面星星路徑），最短路徑改 Alt-點；沒開 Polestar 的人：最短路徑照原本。戰鬥中路徑先收起來 |
| `ForeverDungeonPos` | 副本定位 | 無限副本手冊的副本地圖上看得到隊友（同隊、也裝這個插件和手冊的人；職業顏色的圓點＋名字）。有人在看地圖才會算、才會傳。地圖右下角的「小地圖」鈕可以把遊戲的小地圖疊到手冊的地圖上。遊戲 1.60.2 起手冊自己的定位不能用，它改成在你附近插旗（地圖上的路標），看遊戲說不說「到了」來算你在哪，「你」和隊友的點照樣有；有另外開 Twinmap Forever 的人用 Twinmap 說的。不改手冊的檔案（要先裝無限副本手冊） |

## 線上清單 `addons_list.json`

「插件自動更新」（v1.3 起）每次執行都會先讀這份清單：

- 清單上新加的插件會自動加進每個人的更新清單；標 `autoInstall` 的（這裡自製的小插件）沒裝也會幫忙裝。
- 跟使用者本機 `addons.json` 同一個主資料夾的，以這份清單的寫法為準（作者改了下載位置時，改這裡一次就好）。
- `needs`：要先有哪個插件才裝（例如「Questie 只顯示這一區」要先有 Questie）。
- `optional`：給要的人用的別人的插件：沒裝的不會自己裝；想要的人在自己的 `addons.json` 寫 `"want": ["主資料夾名"]` 就會幫你裝（v1.3.10 起），或自己先放一次，之後就幫你更新。
- `folderPrefix`：一包很多資料夾、名字同一個開頭的（例：Polestar 的 `Polestar_`）：下載裡這個開頭的資料夾全部一起裝、一起更新；作者拿掉的資料夾搬到「插件備份」；你自己另外放的同開頭資料夾（例：Polestar_Recorder）不會動（v1.3.10 起）。
- `json-manifest` 的 `folders` 有寫、你電腦卻少了的資料夾（作者新加的，例：GearInsight 1.5 的 `GearInsight_Forever_Gate`）：版本一樣也會再裝一次同一版補上；下載裡本來就沒有的，同一版只試一次（v1.3.11 起；`github-branch` 從 v1.3.13 起也一樣）。
- `removedFolders`：作者已經拿掉、但你電腦還留著的舊資料夾（例：無限副本手冊的 `DungeonsForeverQuest`）：主插件有裝時搬到「插件備份」，不刪（v1.3.13 起）。
- 換新版後，更新程式會列出各插件資料夾裡 `讀我.txt` 的「改版紀錄」中比本機新的那幾版。

## 手動安裝

把要的資料夾整個放進 `World of Warcraft\_forever_\Interface\AddOns\`，整個重開遊戲。

## 授權

- 有愛黑體切換：字型是 Nowar Sans（有愛黑體）1.0.1 改成 TrueType 外框的版本，依 SIL Open Font License 1.1（`AAA_NowarSansSwitch/Fonts/LICENSE.txt`）散布；依授權，字型名稱改成「WCHei TW TT」，不使用原本的保留名稱。簡轉繁資料取自 OpenCC，Apache License 2.0（`AAA_NowarSansSwitch/OpenCC-LICENSE.txt`）。
- OneForAll 繁體中文包、Questie 只顯示這一區、一鍵推薦外觀、拍賣場掃描、副本任務怪標記：GPL-3.0（各資料夾的 `LICENSE.txt`）。
- 副本定位：GPL-3.0（`ForeverDungeonPos/LICENSE.txt`）；裡面的副本門口座標取自 CMaNGOS classic-db（GPL-3.0）。無限副本手冊的地板和地圖資料、Twinmap Forever 的位置都只在遊戲裡讀，沒有放在這裡。
- Polestar 中文補充：GPL-3.0（`!PolestarPlus_zhTW/LICENSE.txt`）；裡面是 Polestar（GPL-3.0，fitzforge/polestar）指南和介面句子的英文原句和我們的中文翻譯。
- 拍賣場掃描的程式全部是我們自己寫的，不含無限副本手冊、EasyAuction、Auctionator 的程式碼（0.4 起不再提供 `EasyAuctionAPI`）。
- Details! 繁體中文：中文翻譯是我們自己翻的，可以自由分享；檔案裡只有 Details! 字串的代號和我們的中文，沒有 Details! 的程式碼和英文原文（Details! 本體是作者 Tercioo 的作品，保留所有權利）。內附的 LibStub、AceLocale-3.0 來自 Ace3（BSD 式授權，`!Details_zhTW/Libs/Ace3-LICENSE.txt`）。
- 免費分享，不得販售。
