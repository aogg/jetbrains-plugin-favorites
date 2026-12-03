# 1.8.9 行号区验收证据（run-id `20261203T132600Z`）

- 机器：gs-mac（macOS，GUI 登录会话，`peekaboo permissions status --no-remote` = SR/AX/ES 全 Granted）
- IDE：PhpStorm 2026.3.0.1（PS-263.7307.352），中文 UI，项目 `~/PhpstormProjects/FavoritesE2E`
- 插件：1.8.9（`plugins/favorites/lib/instrumented-jetbrains-plugin-favorites-1.8.9.jar`，文件系统兜底安装后重启）
- 执行方式：`bash capture_menus.sh --gutter189 --hover 100,10`（脚本自动投递到 GUI 会话 Terminal 执行）
- 截图根目录（机器上）：`~/favorites-e2e/screenshots/gutter-189-20261203T132600Z/`

## 文件与结论

| 文件 | 查看内容 | 结论 |
|---|---|---|
| `gutter-189-hide-on.png` | 隐藏=开（默认）行号区右键菜单 | 只有「收藏（收藏插件） ▸」+ 自动换行 / 配置自动换行 / 外观 / 代码笔记项；**没有任何原生书签项**；OCR `native=no plugin=has` |
| `gutter-189-submenu-hide-on.png` | 展开「收藏（收藏插件） ▸」 | 子菜单 = 「添加收藏 ⌃⌥F11」「添加助记收藏 ⌃⌥⇧F11」；OCR `submenu=has` |
| `gutter-189-hide-off.png` | 隐藏=关 行号区右键菜单 | 「收藏（收藏插件） ▸」+ 原生「添加书签 F3」「添加助记书签… ⇧F3」+ 自动换行 等；OCR `native=has plugin=has` |
| `gutter-189-submenu-hide-off.png` | 隐藏=关 展开子菜单 | 子菜单 = 「添加收藏（Favorites） ⌃⌥F11」「添加助记收藏（Favorites） ⌃⌥⇧F11」，原生两项仍在顶层；OCR `submenu=has` |
| `gutter-189-settings-restored.png` | 设置 → 工具 → Favorites | 「隐藏 PhpStorm 原生书签界面」**已恢复勾选**（`favorites.settings.xml` 删除 `hideNativeBookmarks` option） |
| `09a-settings-hide-on.png` / `09b-settings-hide-off.png` | 切换开关前后的设置页 | G0/G1 的切换凭据（AX value=1/xml=1 → AX value=0/xml=0） |
| `51-gutter-band.png` | 最终行号区竖条（重启 IDE、清掉测试断点后） | 第 12 行 `[6]` 助记符图标；第 22 行匿名书签图标 |
| `52-add-anonymous-success-dialog.png` | 查找操作「添加收藏」→ 作用域弹窗确认后 | 提示框「添加收藏成功 / 已添加收藏（行 22）到「项目收藏/B」」，状态栏 22:1，徽标 项目收藏 (4) |
| `52b-add-anonymous-gutter-icon.png` | 添加后行号区竖条 | 第 22 行出现匿名书签图标（第 12 行 `[6]` 仍在） |
| `*.ocr.txt` | Vision OCR 文本 | 行号区菜单/子菜单的可机读文本（`steps.tsv` 里的 `native=` / `plugin=` / `submenu=` 判定来源） |
| `steps.tsv` | 首轮全流程的步骤记录 | G0/40/40b/G1/41/41b 全 ok；G2 首轮因设置窗口未拿到焦点失败，随后**单独重跑 G2 成功**（见下） |

## 分步重跑（run-id 复用）

- `G2`：独立运行 `bash capture_menus.sh --gutter189 --only G2`（run-id `20261203T132242Z`）→ `ok 应用后 AX=1 xml=1`，
  设置文件已恢复默认（勾选）。
- `50` / `52`：首轮 50 的「添加收藏」把之前测试留下的行 20 空白行收藏切换掉了；为取得「添加」证据，
  按 `PK_STEP50_LINE=22` 重跑 52（添加在第 22 行代码行，`52*` 两张截图），落盘后
  `favorites.xml` 中该匿名收藏 `lineNumber=21`（0 基）、`listName=B`。

## 平台事实（2026.3 实测）

行号区右键里的原生书签入口**只有两个动作**：`ToggleBookmark`（菜单显示「添加书签」，键位 F3）与
`ToggleBookmarkWithMnemonic`（「添加助记书签…」，⇧F3）。「编辑书签 / 删除助记符」等其它原生书签动作
不在行号区菜单里（它们属于编辑菜单等其它位置），本插件仍按开关逐动作隐藏。

## 收尾状态

IDE 正常运行（仅主窗口、无模态框），设置恢复勾选，`a.php` 保持 46 行、内容未改；
测试期间误设的 `a.php:12` PHP 断点已清除；本流程打开的 Terminal 窗口已全部关闭。
