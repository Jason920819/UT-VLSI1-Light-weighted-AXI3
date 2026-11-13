# AXI3 Baseline v1 完成報告

日期：2026-11-13。固定版本：`baseline-v1.0.0`。
這份報告說明已完成的電路、功能、測試，以及往後如何與優化版比較。

## 1. 這個專案做的是什麼

這是連接兩個 Master 與兩個 Slave 的交換器。Master 可以是 CPU 或 DMA，
Slave 可以是記憶體或周邊。交換器負責分流、排隊、轉送與回覆，不儲存外部
記憶體內容，也沒有把 CPU、DMA 或記憶體巨集實作在交換器裡面。

```text
Master 0 ─┐                          ┌─ Slave 0
          ├─ AXI3 interface wrapper ─┤
Master 1 ─┘   ↓ registered core       └─ Slave 1
              ├─ 共享 tracker：一個 Master 同時最多一筆讀或寫
              ├─ Read Path：地址暫存、仲裁、R 暫存、錯誤讀取回應
              └─ Write Path：地址暫存、仲裁、W/B 暫存、錯誤寫入回應
```

外部使用五個 channel 的 `axi3_if`；內部保留 packed record，方便合成工具使用。
`axi_interconnect_if_top` 是 interface 接線版；`axi_interconnect_top` 是相同電路的
record 版，也是固定的合成與比較 top。兩者會在同一份測試中逐週期比對輸出。

## 2. 這次實際完成的事情

- 統一 32-bit 地址、128-bit 資料、Master/Slave ID 為 2/3 bits。
- 完成 AW/W/B/AR/R 的轉送、VALID/READY backpressure、ID 延伸與回應路由。
- 支援成功的 1/2-beat INCR burst；每 beat 是 16 bytes，地址必須 16-byte 對齊。
- 支援全部 16 個 WSTRB byte lane，包括全零、全一、單 byte、交錯與稀疏 mask。
- 每個 Master 讀寫合計最多一筆交易；每個 Slave 各有一個 read/write slot。
- Master 同時提出讀寫時輪流優先，避免固定寫入優先造成讀取長期等待。
- 同一 Slave 被兩個 Master 競爭時，以各方向獨立的 round robin 分配使用權。
- 地址、W、R、B 使用小型暫存區；外部輸入不會直接組合傳到外部輸出。
- 未映射地址回 DECERR；地址存在但大小、長度、對齊或邊界不支援時回 SLVERR。
- 完成錯誤交易的全部 beats；不會只報錯卻留下未結束的交易。
- 加入協定 assertions、回歸測試、固定 benchmark、通用合成與比較工具。
- 所有 SystemVerilog 程式與註解使用英文；這份中文報告方便新成員閱讀。

## 3. 一筆讀取怎麼走

Master 提出 AR 後，tracker 先保留讀取方向，再接受並保存地址。
合法地址會競爭對應 Slave 的 read slot，接著把保存的地址送出去。
Slave 回來的 R 先存入一筆 R 暫存區，再交給 Master。
Master 暫時不接收時，資料和 VALID 保持不變；暫存區滿了就停止接收後續資料。
即使 Slave 已送出最後一個 beat，也要等 Master 真正接受最後的 R，才釋放交易。

## 4. 一筆寫入怎麼走

先接受並保存 AW，取得 Slave write slot，等待 Slave 接受 AW 後才接受正常 W。
W 先進一筆暫存區，再逐 beat 送到 Slave；WID 必須符合先前的 AWID，WLAST 必須
符合長度。最後一個 W 被 Slave 接受後，才等待 B，將 B 暫存後交回 Master。
只有 Master 接受 B 才算完成，不是送完 W 就完成。
W 可以提早提出，但必須保持內容等待 WREADY，不能要求 WREADY 先出現才提出 AW。

另一個整合條件是 Slave 必須能先接受 AW，不能一定看到下游 WVALID 才提出 AWREADY。
若組員的 Slave 採用後者，需要 adapter 或後續獨立 AW/W 轉送設計，否則這份保守的
AW-first baseline 會一直等待；目前沒有宣稱相容所有 AXI 裝置的通道相依選擇。

## 5. ID、地址與錯誤

Master 0 的 ID 10 送出去變成 010；Master 1 的 ID 10 變成 110。
回應檢查完整 ID，再去掉 Master 前綴。路由依保存的 owner，不相信錯誤回應 ID。

Slave 0：`0x00000000–0x0000FFFF`；Slave 1：`0x00010000–0x0001FFFF`。
地址不重新編號。成功 burst 不能跨 4 KiB 或 Slave 範圍。

錯誤讀取仍回 `AxLEN+1` 個 beats，資料為零，最後才有 RLAST。
錯誤寫入先吃完 `AxLEN+1` 個 W beats，再回一次 B。錯誤交易不占用真實 Slave。
即使長度超過 baseline 支援的兩個 beats，也能處理 AXI3 宣告的 1–16 beats 錯誤回應。

錯誤地址和來源違反協定是兩回事：錯誤 WID/LAST、錯誤 Slave ID/LAST/EXOKAY
會觸發模擬 assertion；硬體會擋住已捕捉的錯誤內容，需要所有 endpoint 一起 reset。
沒有承諾自動修復不守協定的裝置。

## 6. 如何測試，以及結果

實際執行 Verilator lint、C++ 編譯、assertion-enabled simulation，五組種子全部通過。
測試包括完整 Master/Slave/長度/ID 組合、獨立記憶體 scoreboard、所有 byte lane、
五個 channel 的停頓、同時讀寫、競爭、下一筆地址等待、公平性、地址邊界與 reset。

每組種子的正常階段完成 414 筆交易＝206 writes＋208 reads。
加上錯誤與並行測試後完成 605 筆＝302 writes＋303 reads。
刻意 reset 中止的交易不混進這個平衡統計。
七組獨立的負向測試都觸發指定 assertion；它們是「預期失敗」檢查，不是自動恢復測試。
外部 interface wrapper 與核心輸出相同，176 次時脈間輸入擾動也沒有改變輸出。

也實際跑過 Yosys/slang 通用邏輯合成：無 latch、無組合迴路、無結構錯誤。
對合成後 766 個輸出 bits 做結構追蹤，除了 reset，沒有外部輸入直接組合到輸出的路徑。
結果為 4770 個通用 cells，其中 828 個一位元 DFF 類 cells。
這不是製程標準元件面積，也不是最高時脈或功耗。

## 7. 固定的效能比較資料

| 測試情境 | 交易數 | 總週期 | 平均讀取延遲 | 平均寫入延遲 | 合計 bytes/cycle |
| --- | --- | --- | --- | --- | --- |
| single_master_1beat | 32 | 272 | 5.00 | 6.00 | 1.882 |
| single_master_2beat | 32 | 336 | 7.00 | 8.00 | 3.048 |
| parallel_slaves_2beat | 64 | 336 | 7.00 | 8.00 | 6.095 |
| contended_slave_2beat | 64 | 344 | 7.00 | 8.25 | 5.953 |

延遲從 Master 端地址 handshake 算到最後回應 handshake；總週期也包含固定 driver
提出交易與切換的時間。吞吐量加總讀與寫的 bytes。測試 Slave 可連續提供資料，沒有
刻意加入停頓。這是指定工作負載下的結果，不是所有情況的峰值。
testbench 的 10 ns 時脈只用來模擬，不能當成晶片已達成 100 MHz。

## 8. 為什麼這是一份未做架構效能優化的 baseline

每個 beat 暫存區只有一筆空間，而且先送走舊資料，下一個週期才接受新資料。
沒有同時 pop/refill、fall-through、speculative bypass、較深 FIFO 或多筆 outstanding。
因此單一暫存區最快每兩個 clocks 前進一個 beat；tracker 與仲裁也保留完成後的空檔。
這些是明確、容易分析的未來優化方向。一般合成工具仍會做正常邏輯化簡，兩版應使用
相同合成設定，不能刻意把 baseline 的工具設定變差來製造提升。

## 9. 如何保留並與優化版比較

保留不可移動的 tag `baseline-v1.0.0`。優化請從它建立其他分支，不修改或重貼此 tag。
`results/baseline_v1/` 保存設定、工具版本、RTL/測試雜湊、測試摘要、benchmark 與通用合成結果。

```sh
git switch -c optimization/one-change baseline-v1.0.0
python3 scripts/run_regression.py
python3 scripts/run_synthesis.py
python3 scripts/compare_results.py
```

比較工具會檢查工作負載、工具與交易數是否一致，再算延遲與吞吐量差異。
若換機器或工具版本，先在同一個環境重跑 baseline，再比較優化版。
真實 PPA 必須固定 library、corner、時脈約束、負載、floorplan、工具設定及切換活動。
不能拿改窄資料、移除錯誤回應或減少功能的版本，宣稱是相同功能下的效能優化。

## 10. 還沒完成、以及可改進的地方

baseline 交換器本身沒有待補的 RTL skeleton，但仍需接上組員的實際 Master/Slave，
確認外部 full-AXI adapter 的 sideband 常數與共用 reset，並在課程環境做 VCS、
製程 library synthesis、STA、gate-level 與實體 PPA。尚未完成 formal proof 或完整覆蓋率 signoff。
這些未驗證數據沒有用估計值填入報告。

下一步可先移除暫存區泡泡、減少准入與仲裁空檔，再依 synthesis/timing 結果改善 mux、
共享不會同時使用的控制儲存，或調整 pipeline。每次只改一件事，保留功能並重跑相同測試。
更長 burst、多筆 outstanding、write interleaving、exclusive、CDC 都屬新功能，暫不加入 v1。

PR #2 與舊 PR #3 不應直接疊加合併；本版本以串流核心加薄 interface wrapper 統一架構。
詳細接線與逐週期規則請讀 `read_write_design_and_integration.md`；比較規則請讀
`baseline_comparison.md`。若發現 baseline 正確性錯誤，保留原 tag，另外建立 patch 版本。
