# 「添加助记收藏」完整流程 + 跳转 截图清单（gs-mac 实测）

- 采集时间：2026-12-03 02:37~02:42 UTC（本机 10:37~10:42）
- 目标机：gs-mac（macOS，1920×1080，scaleFactor=1，截图与屏幕坐标 1:1）
- 被测：PhpStorm 2026.3（中文 UI）+ 插件 Favorites 1.8.7，项目 `~/PhpstormProjects/FavoritesE2E`（a.php）
- 执行方式：`tests/Peekaboo/capture_mnemonic.sh`（GUI 会话的 Terminal 内执行；`screencapture -x` 全屏 + `peekaboo see/click`，AppleScript 按键）
- 权限自检（GUI Terminal 内）：Screen Recording / Accessibility / Event Synthesizing 全部 Granted —— 见 [00-permissions.txt](00-permissions.txt)
- 本次 run：`mnemonic-20261203T023729Z`（16 个步骤 **16 PASS / 0 FAIL**，退出码 0；见 [steps.tsv](steps.tsv)、[summary.txt](summary.txt)、[run.log](run.log)）
- 跑前夹具：[01-fixture.txt](01-fixture.txt) —— a.php 46 行（sha256 `0b902d0b…04bf4`），favorites.xml 里没有任何 `mnemonicBookmarks`

> 图片是**全屏**截图（1920×1080），IDE 窗口、弹窗、状态栏都在画面里；除 [27b](27b-mnemonic-gutter-zoom.png) 是行号区局部放大（原图仍是 27）外，其余全部为整屏，不做像素断言。

---

## 1. 产物清单

| # | 文件 | 截的是什么 | 预期 | 实际（截图/状态栏/XML 为准） | 结论 |
|---|---|---|---|---|---|
| 20 | [20-editor-before.png](20-editor-before.png) | 初始状态：a.php 置前、Favorites 工具窗口（项目收藏 2 条 seed）、光标 12:1 | 干净初始态 | 窗口标题 `FavoritesE2E – a.php`；`项目收藏 (2)`；编辑器显示 a.php 第 1~33 行；状态栏 `12:1` | PASS |
| 21 | [21-cursor-line12.png](21-cursor-line12.png) | 点击编辑器第 12 行后（含状态栏） | 状态栏 `12:` | 点击 (1077,393)（两次点击标定行高 25.4px，第 1 次即命中）→ 状态栏 `12:31`；光标落在第 12 行 `public function sum(...)` | PASS |
| 22 | [22-findaction-mnemonic.png](22-findaction-mnemonic.png) | 帮助 > 查找操作…，输入框已粘贴「添加助记收藏」 | 弹窗 + 输入内容 + 高亮结果 | 查找操作弹窗（所有/类/文件/符号/操作/文本）；输入框 `添加助记收藏`；结果第 1 行 `添加助记收藏 ⇧F3` 高亮（底部「添加助记收藏」） | PASS |
| 23 | [23-scope-dialog.png](23-scope-dialog.png) | 执行后的「添加到哪个收藏分组?」弹窗 | 项目/共享/全局三作用域 + 分组树 | 标题「添加到哪个收藏分组?」；树：`项目收藏` → 收藏（默认）/ **B（蓝色高亮）** / C / A；`共享收藏` → 收藏（默认）；`全局收藏` → 收藏（默认）；底部提示「输入过滤 / Enter 选中 / Esc 取消 / 右键管理分组」；状态栏 `12:31` | PASS（⚠️ 默认高亮是 B，见 §3.1） |
| 24 | [24-mnemonic-dialog.png](24-mnemonic-dialog.png) | 「选择助记符（项目收藏）」对话框 | 0-9/A-Z 网格、灰色占用项、取消/确定 | 标题「选择助记符（项目收藏）」；提示「点击选择助记符（灰色为「项目收藏」中已占用，不可选）：」；0-9/A-Z 共 36 个按钮；`描述(可选)` 输入框；取消 / 确定（确定灰显） | PASS |
| 25 | [25-mnemonic-selected-6.png](25-mnemonic-selected-6.png) | 点击数字 `6` 之后 | 6 高亮、确定可用 | `6` 按钮蓝色高亮（其余数字/字母未变）；`确定` 变为可点击的蓝色按钮；对话框仍在（未自动关闭） | PASS |
| 26 | [26-added-notification.png](26-added-notification.png) | 点「确定」后的成功通知 | 通知/树刷新 | 通知「**添加收藏成功** / 已添加助记收藏 [6] 到「项目收藏/B」（行 12）」+「确定」按钮；左侧 `项目收藏 (2)`→`(3)`、`B (1)`→`(2)` | PASS |
| 27 | [27-editor-gutter-icon-6.png](27-editor-gutter-icon-6.png) | 编辑器第 12 行行号区 | 带 `6` 的助记符图标 | 第 12 行行号区出现黄框 `6` 图标（行号 12 左侧）；左侧 `项目收藏 (3)`、`B (2)`；状态栏 `12:31` | PASS |
| 27b | [27b-mnemonic-gutter-zoom.png](27b-mnemonic-gutter-zoom.png) | 行号区局部放大（x=755,y=365 200×56 → 1260px） | 能看清图标位置 | 可见 `11` / 第 12 行行号的上下位置、红色菱形标记（x≈771~783）与黄框 `6` 图标（x≈792~806，中心 ≈799，y≈414） | PASS |
| 28 | [28-xml-mnemonic.txt](28-xml-mnemonic.txt) | `.idea/favorites.xml` 断言（不是截图） | `key=6` / `lineNumber=11`(0 基) / `scope=项目` | `mnemonicBookmarks` → `entry key="6"` → `value/BookmarkData`：`filePath=a.php`、`lineNumber=11`、`mnemonic=6`、`listName=B`、`type=LINE`；5 项强断言全 PASS；徽标 `项目收藏 (3)` | **PASS** |
| 29 | [29-tree-mnemonic-entry.png](29-tree-mnemonic-entry.png) | Favorites 工具窗口展开后的助记条目 | 带 `[6]` 的行条目 | `项目收藏 (3)` → `B (2)` → `sub/b.php`（`1: <?php`）与 `a.php` → **`[6] 12:`（选中高亮）**；右侧编辑器同屏可见第 12 行 `[6]` 图标 | PASS |
| 30 | [30-before-jump-line30.png](30-before-jump-line30.png) | 跳转前把光标放到第 30 行 | 状态栏 `30:` | 点击 (1077,851) → 状态栏 `30:31`，光标在第 30 行 `public function filter(...)`；第 12 行 `[6]` 图标仍在画面里 | PASS |
| 31 | [31-after-gutter-click-jump.png](31-after-gutter-click-jump.png) | 点击第 12 行行号区 `[6]` 图标（795,409） | 状态栏回到 `12:` | 状态栏 `12:1`；第 12 行被选中（行高亮），光标回到第 12 行；树里 `[6] 12:` 仍选中 | **PASS** |
| 32 | [32-after-ctrl6-jump.png](32-after-ctrl6-jump.png) | 光标先回第 30 行，再按 `Ctrl+6` | 状态栏回到 `12:` | 按前 `30:31`；`key code 22 + control` 后状态栏 `12:1`（**Ctrl+6 生效**；`Ctrl+Alt+6` 无需尝试） | **PASS** |
| 33a | [33a-open-bphp.png](33a-open-bphp.png) | 项目树双击打开 `sub/b.php` | 切到 b.php | 标签页 `b.php` 激活；正文 `class BClass`；状态栏 `1:1`；面包屑 `FavoritesE2E > sub > b.php` | PASS |
| 33 | [33-jump-from-other-file.png](33-jump-from-other-file.png) | 在 b.php 里按同一键位（`Ctrl+6`） | 跳回 a.php 第 12 行 | 标签页切回 `a.php`；窗口标题 `FavoritesE2E – a.php`；状态栏 `12:1`；第 12 行 `[6]` 图标在画面里 | **PASS** |

辅助文件：

- [steps.tsv](steps.tsv)：脚本最后一步运行的原始结果行（16 行，全 ok）。
- [summary.txt](summary.txt)：run 汇总（16 步 16 pass、助记符 6、生效键位 Ctrl+6、gutter 命中 dx=50、a.php 46 行未变）。
- [24-ax.txt](24-ax.txt) / [26-ax.txt](26-ax.txt) / [29-ax.txt](29-ax.txt) / [33-ax.txt](33-ax.txt)：动作后抓的 AX 元素表（24 用于确认 0-9/A-Z 按钮网格与「确定」禁用态；29 用于确认 `[6] 12:` 条目文案；33 用于确认项目树节点）。
- [00-permissions.txt](00-permissions.txt)：GUI 会话内的 peekaboo 权限状态。
- [run.log](run.log)：完整脚本日志（含行高标定、点击坐标、flush、XML 断言输出）。

---

## 2. 强断言（不看截图也能判定的部分）

### 2.1 XML 落盘

见 [28-xml-mnemonic.txt](28-xml-mnemonic.txt)：

```xml
<entry key="6">
  <value>
    <BookmarkData>
      <option name="filePath" value="a.php" />
      <option name="lineNumber" value="11" />   <!-- 0 基 → 编辑器第 12 行 -->
      <option name="mnemonic" value="6" />
      <option name="listName" value="B" />
      <option name="type" value="LINE" />
    </BookmarkData>
  </value>
</entry>
```

- 强断言：`mnemonicBookmarks 存在` / `entry key=6` / `filePath=a.php` / `lineNumber=11` / `type=LINE` / `id 非空` → **全部 PASS**；
- 作用域：写在 `~/PhpstormProjects/FavoritesE2E/.idea/favorites.xml`（project 级），即**项目收藏**；共享/全局 XML 均无该条目；
- `listName=B`（非强断言，但如实记录：作用域弹窗的默认高亮是 B，不是任务书写的「收藏」，见 §3.1）。

### 2.2 状态栏行号

| 步骤 | 操作 | 状态栏 | 结论 |
|---|---|---|---|
| 21 | 点击编辑器第 12 行 | `12:31` | 定位成功 |
| 30 | 点击编辑器第 30 行 | `30:31` | 定位成功 |
| 31 | 点击第 12 行行号区 `[6]` 图标 (795,409) | `12:1` | **行号区图标可跳转** |
| 32 | 第 30 行处按 `Ctrl+6` | `12:1` | **Ctrl+6 可跳转** |
| 33 | b.php 里按 `Ctrl+6` | `12:1`（标题 a.php） | **跨文件跳回** |

---

## 3. 与预期 / 任务书不一致的地方（本轮实测）

### 3.1 作用域弹窗的默认高亮是「B」，不是「收藏」

- 任务书写「直接 Enter（默认 项目收藏 > 收藏）」；实际弹窗（[23](23-scope-dialog.png)）里 **`B` 是蓝色高亮**，`收藏（默认）` 只是排在第一项。
- 结果：助记符进的是 `项目收藏/B`（XML `listName=B`），通知文案也写「到「项目收藏/B」」。
- 判断：这是「记住上次使用的列表」的行为（本机之前往 B 加过收藏），不是本次流程的错误；**作用域仍是项目收藏**，强断言按 `scope=项目` 判定通过。若产品希望默认回到「收藏」，需要另立需求。
- 脚本没有去改动高亮项（否则截图就不再是「默认行为」）。

### 3.2 XML 落盘不是实时的（测试侧关键坑）

- 插件只在内存里改 `PersistentStateComponent` 的 State；`.idea/favorites.xml` 由 IDE 在**设置对话框点「确定」（saveSettings）/ 退出**时才写盘。
- 实测：点完助记符「确定」后 30s 内 XML 仍无 `mnemonicBookmarks`；同一份 XML 在别人点过一次「设置 → 确定」后才出现。
- 因此脚本在 28 步先做 `flush_persistence`（打开设置 → AX 找「确定」→ 坐标点击 → 校验设置窗关闭）再断言，之后 XML **1~2 秒内**出现；这条路径本轮稳定复现。
- 影响：任何「加完立刻读 XML」的用例都会被这个延迟坑到；建议测试统一走 flush，或产品侧在增删收藏后主动 `saveSettings`。

### 3.3 助记符对话框的「确定」AX `enabled` 读不到

- `peekaboo see --window-index 0` 拿到的 `确定` 元素没有 `enabled` 字段（`enabled=none`），点 6 前后都读不到 true/false。
- 替代证据：[25](25-mnemonic-selected-6.png) 里 `6` 高亮、`确定` 由灰变蓝；最终以 [28](28-xml-mnemonic.txt) 的 XML 断言为准。截图判读与 XML 一致。

### 3.4 行高不均匀，行号定位必须「点击 → 读状态栏 → 收敛」

- 编辑器里有 inlay hint「1 个用法」，同一文件不同行的高度不一致（本轮标定 25.4px/行，但局部会差半行）。
- 早期直接用固定行高估算会来回落到 11/13 行；最终实现：点两个纵向点读真实行号 → 拟合行高 → 按目标行点击 → 用「实际落点」重新锚定，最多 6 次，失败退回纯键盘 `Cmd+Home + Down×N`（只移动光标，不写文件）。
- 第 12 行落点 `y=393`、第 30 行 `y=851`，本轮都是 1 次命中。

### 3.5 并发干扰（另一代理同时跑 capture_menus）

- 首轮（`mnemonic-20261203T021923Z`、`20261203T022939Z`）失败原因：另一个代理在同一台 Mac 上跑 `capture_menus.sh --hide-off`，反复打开/关闭「设置」窗口并发送 Esc：
  - 09:49 我的「作用域弹窗 Enter」被它抢焦点；
  - 09:51 点到 `6` 之后对话框被它的 Esc 取消（XML 没落盘）。
- 已在脚本里加两重防护：① 每步前检测 `capture-menus` 进程，等待其结束（最多 240s）；② 每步前把残留「设置」窗口抬到最前再 Esc 关掉。
- 最终这一轮（16/16）是在对方进程退出、IDE 只剩主窗口时跑完的。

---

## 4. 与「书签跳转」的对照

| 跳转入口 | 原生书签行为 | 助记收藏实测 | 一致性 |
|---|---|---|---|
| 行号区图标单击 | 跳到书签行 | 点第 12 行 `[6]` 图标 → 状态栏 `12:1` | ✅ 一致（插件 `BookmarkGutterHelper` 的 `LineMarkerInfo` 点击回调直接 `navigateToBookmark`） |
| 键盘 `Ctrl+6`（原生 Goto numbered bookmark） | 跳到 6 号书签 | `Ctrl+6` → `12:1` | ✅ 一致（插件用 `replaceAction` 接管 `GotoBookmark6`，保留原生键位） |
| 跨文件跳转 | 打开目标文件并定位 | b.php → `Ctrl+6` → a.php `12:1` | ✅ 一致 |
| 插件自带 `Ctrl+Alt+6` | — | 未使用（`Ctrl+6` 已生效，按设计先试原生键位） | SKIP（不需要） |

结论：**助记收藏的跳转行为与书签一致**，行号区图标单击和 `Ctrl+6` 两条入口都可用；本轮不需要依赖「只能点击」的降级路径（README 11.x 里「合成键位不可靠」的问题在 `Ctrl+6` 上**没有复现**——AppleScript `key code 22 + control` 稳定生效，连续两轮都是第一次就命中）。

---

## 5. 命令

```bash
# （SSH 侧）整轮：20→33，约 3 分钟；产物在 ~/favorites-e2e/screenshots/mnemonic-<ts>/
ssh gs-mac 'export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin; \
  cd ~/favorites-e2e/tests/Peekaboo && bash capture_mnemonic.sh --timeout 1200'

# 单步重试
bash capture_mnemonic.sh --only 24,25,26

# 复位（删掉本流程加的助记收藏，便于整轮重跑）
bash capture_mnemonic.sh --reset

# 关掉本流程开过的 Terminal 窗口（按窗口名 capture-mnemonic 匹配，不碰用户的）
bash capture_mnemonic.sh --close-terminal
```

---

## 6. 收尾状态

- 跑完后 IDE 停在 a.php、第 12 行、Favorites 工具窗口可见，无模态框/无保存提示（脚本每步都 `ensure_clean` + 收尾 `menu_close`）。
- a.php 在整轮前后都是 46 行、sha256 `0b902d0b…04bf4`（见 [01-fixture.txt](01-fixture.txt) 与 [summary.txt](summary.txt)），本轮没有把按键写进正文。
- 本流程开过的 Terminal 窗口已用 `--close-terminal` 关闭（窗口名 `capture-mnemonic-*`）。
