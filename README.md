# 渦輪嘉年華 TURBO CARNIVAL

WALLDY STUDIO 的 3D 黏土風卡丁車網頁遊戲（Godot 4.3）。8 位車手、8 條賽道，可單人或最多 4 支手機連線對戰。

- 遊玩：https://unicornwall-chen.github.io/turbo-carnival/
- 推送到 `main` 後，GitHub Actions 會自動匯出並發佈到 GitHub Pages（Settings → Pages → Source 選 GitHub Actions）。
- 連線使用 PeerJS（WebRTC 點對點），程式在 `web/`，會自動打包進遊戲。

操作：方向鍵／WASD 駕駛、Shift 漂移、空白鍵用道具、R 倒車；手機使用畫面上的觸控鍵。

第三方程式：PeerJS（MIT）、jsQR（Apache-2.0），授權文件在 `web/`。
