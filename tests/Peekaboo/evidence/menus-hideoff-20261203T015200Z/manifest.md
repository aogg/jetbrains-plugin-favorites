# 「隐藏 PhpStorm 原生书签界面 = 关闭」时的右键菜单截图清单（gs-mac 实测）

- 采集时间：2026-12-03 01:49~02:06 UTC（本机 09:49~10:06）
- 目标机：gs-mac（macOS，1920×1080，scaleFactor=1，截图与屏幕坐标 1:1）
- 被测：PhpStorm 2026.3（中文 UI）+ 插件 Favorites **1.8.7**，项目 `~/PhpstormProjects/FavoritesE2E`（a.php）
- 采集方式：`tests/Peekaboo/capture_menus.sh --hide-off`（GUI 会话的 Terminal 内执行；
  `screencapture -x` 全屏，含独立 NSMenu 菜单窗口）
- 权限自检（同在 GUI Terminal 内）：Screen Recording / Accessibility / Event Synthesizing 全部 Granted
  —— 见 [00-permissions.txt](00-permissions.txt)
- 关键设置状态：设置 → 工具 → Favorites 里「隐藏 PhpStorm 原生书签界面」= **未勾选**（关闭），
  截完再恢复成**勾选（默认）**。两侧的开关值都已用「AX 复选框 + settings.xml」双证据确认，
  见 [settings-state.md](settings-state.md)

> 图片是**全屏**截图（1920×1080），菜单按原位置出现在画面里；右键后等 2.0s 再截
> （`screencapture` 在菜单开启动画未结束时会把行高/位置截偏）。

---

## 1. 这一次要回答的问题

上一轮（`menus-20261202T123000Z`）拍的是「**隐藏 = 开**」的状态：行号区右键只有插件的两项。
用户指出：**把隐藏关掉之后，原生书签组和插件项应该同时出现**，需要截图证明。

本轮就是把开关关掉，逐张拍行号区 / 项目视图 / 编辑器标签页的右键菜单，再恢复开关。

---

## 2. 产物清单

| # | 文件 | 截的是什么 | 预期 | 实际（菜单项文字以截图为准） | 结论 |
|---|---|---|---|---|---|
| 09a | [09a-settings-hide-on.png](09a-settings-hide-on.png) | 设置 → 工具 → Favorites（基线：**勾选**） | ☑ 隐藏 PhpStorm 原生书签界面 | 复选框 **已勾选**（蓝色对勾）；AX `value=1`；settings.xml 无该 option（=默认 true） | ✅ 基线确认 |
| 09b | [09b-settings-hide-off.png](09b-settings-hide-off.png) | 同上，点掉复选框并「应用(A)」之后 | ☐ 未勾选 | 复选框 **未勾选**（空框）；AX `value=0`；settings.xml `hideNativeBookmarks="false"`；「应用(A)」变灰（已无待应用改动） | ✅ 切换 + 应用成功 |
| 11 | [11-gutter-menu-hide-off.png](11-gutter-menu-hide-off.png) | **行号区（gutter）右键**，锚点 800,364 | 原生书签组 + 插件两项同时出现 | **添加收藏（Favorites） F3** / **添加助记收藏（Favorites） ⇧F3** / ─── / 自动换行 / 配置自动换行 / 外观 > / Show Code Notes Icon / Configure Code Notes… / 配置装订区域图标… —— **没有** 添加书签 / 编辑书签 / 切换书签 / 删除助记符 / 按助记符切换 | ⚠️ 插件项带上了（Favorites）后缀，但**原生书签组没出现**（见 §3.1） |
| 11-ref | [11-ref-gutter-menu-hide-on.png](11-ref-gutter-menu-hide-on.png) | 同一锚点的**隐藏 = 开**对照（09:05 另跑一次 `--only 11`） | 只有插件两项、无后缀 | **添加收藏 F3** / **添加助记收藏 ⇧F3** / ─── / 自动换行 / 配置自动换行 / 外观 > / Show Code Notes Icon / Configure Code Notes… / 配置装订区域图标… | ✅ 与 11 逐项一致，**唯一差别是没有（Favorites）后缀** |
| 12 | [12-project-view-menu-hide-off.png](12-project-view-menu-hide-off.png) | Project 工具窗口里 a.php 右键，锚点 380,193 | 原生「书签 >」与插件「收藏（Favorites） >」同屏 | 新建 > / 剪切 ⌘X / 复制 ⌘C / 复制路径/引用… > / 粘贴 ⌘V / 添加到智能体上下文 / 查找用法 ⌥F7 / 检查代码… / 重命名… ⇧F6 / 重构 > / **书签 >** / 重新设置代码格式 ⌥⌘L / 优化 import ⌥⌘O / 删除… ⌫ / 重写文件类型 / 添加到忽略列表… > / 运行 > / 调试 > / 更多运行调试 > / 在右侧拆分部分打开 / 打开位置 > / 本地历史记录 > / 修复文件上的 IDE / 从磁盘重新加载 / 比较对象… ⌘D / 将文件标记为 > / 图表 / **收藏（Favorites） >**（置底） | ✅ 同屏（原生书签组在，「收藏」组带后缀） |
| 12b | [12b-project-view-favorites-submenu-hide-off.png](12b-project-view-favorites-submenu-hide-off.png) | 12 的「收藏（Favorites） >」展开（hover 496,970） | 只有两项，且带（Favorites） | **添加收藏（Favorites） ⌃⌘F11** / **添加助记收藏（Favorites） ⌃⇧⌘F11** | ✅ 只有两项，无历史遗留项 |
| 13 | [13-tab-menu-hide-off.png](13-tab-menu-hide-off.png) | a.php 编辑器标签页右键，锚点 812,108 | 原生「书签 >」与插件「收藏（Favorites） >」同屏 | 关闭 ⌘W / 关闭其他标签页 / 关闭所有标签页 / 添加到智能体上下文 / 复制路径/引用… > / 向右拆分 / 向下拆分 / 固定标签页 / 在新窗口中打开标签页 ⇧F4 / 配置编辑器标签页… / **书签 >** / 重写文件类型 / 运行 > / 调试 > / 更多运行调试 > / 打开位置 > / 本地历史记录 > / 重命名文件… / **收藏（Favorites） >**（置底） | ✅ 同屏 |
| 13b | [13b-tab-favorites-submenu-hide-off.png](13b-tab-favorites-submenu-hide-off.png) | 13 的「收藏（Favorites） >」展开（hover 870,668） | 只有两项，且带（Favorites） | **添加收藏（Favorites） ⌃⌘F11** / **添加助记收藏（Favorites） ⌃⇧⌘F11** | ✅ |
| 14 | [14-settings-restored-on.png](14-settings-restored-on.png) | 把开关勾回去并应用之后的设置页 | ☑（恢复默认） | 复选框 **已勾选**；AX `value=1`；settings.xml 里 `hideNativeBookmarks` 那条被删掉（=默认 true） | ✅ 无残留改动 |

辅助文件：

- [steps.tsv](steps.tsv)：本次（合并成一个 ts 目录）每步的原始结果行。
- [settings-state.md](settings-state.md)：开关两侧的 AX / settings.xml 证据、时间线，以及两次「假成功」的教训。
- [00-permissions.txt](00-permissions.txt)：GUI 会话内的 peekaboo 权限状态。

---

## 3. 结论：与用户预期 / README 的差异

### 3.1 行号区（重点）：关闭隐藏后 **仍然没有原生书签组**（⚠️ 与用户预期不一致）

- 用户预期：关闭「隐藏原生书签界面」后，行号区右键里 **原生书签组（添加书签 / 编辑书签 / 切换书签 /
  删除助记符 / 按助记符切换或 0-9 列表）** 与插件两项应该同时出现。
- 实测（11 图）：关闭隐藏后行号区菜单只有
  `添加收藏（Favorites） F3`、`添加助记收藏（Favorites） ⇧F3`、`自动换行`、`配置自动换行`、
  `外观 >`、`Show Code Notes Icon`、`Configure Code Notes…`、`配置装订区域图标…`；
  **一条原生书签项都没有**。
- 与「隐藏 = 开」对照（11-ref 图）：**逐项完全一致**，唯一差别是插件两项多了 `（Favorites）` 后缀。
- 原因（不是开关没生效，而是行号区本来就没有独立的原生书签组）：
  1. PhpStorm 2026.3 的 `EditorGutterPopupMenu` 组定义在
     `lib/intellij.platform.ide.impl.jar` 的 `idea/PlatformActions.xml` 里，内容只有
     `EditorToggleUseSoftWraps`（自动换行）、`ConfigureSoftWraps`（配置自动换行）、
     `ToggleFocusMode`、`EditorGutterPopupMenu.Appearance`（外观 >）四项，**没有任何书签组/书签动作**；
  2. 行号区里唯一和书签有关的是原生 `ToggleBookmark`（F3）与 `ToggleBookmarkWithMnemonic`（⇧F3）
     （截图里它们就排在最上面、在「自动换行」之前），而这两个动作
     **被本插件无条件 `replaceAction` 接管**（`NativeBookmarkActionIntegration.applyTo`，
     与「隐藏」开关无关），所以行号区永远只显示「添加收藏 / 添加助记收藏」这两项；
  3. 开关只影响 ①残余原生动作/原生书签**菜单组**的可见性 ②插件菜单文案是否加（Favorites）后缀。
     行号区里没有「可被隐藏的原生书签组」，所以关掉开关后也就没有「重新出现」的东西。
- 结论：**行号区这个位置的产品行为与用户预期不符，但根因是行号区没有独立原生书签组**，
  不是本次开关没生效。若一定要在行号区同时显示「原生书签动作 + 插件项」，
  只能由产品侧决定：把插件两项从原生 `ToggleBookmark*` 的接管里拆出来（或额外挂原生书签子菜单）。

### 3.2 项目视图 / 编辑器标签页：原生「书签 >」与插件「收藏（Favorites） >」**确实同屏**

- 12 图：`… 重构 > / 书签 > …` 与置底的 `收藏（Favorites） >` 同时出现；12b 展开后只有两项且都带后缀。
- 13 图：`… 配置编辑器标签页… / 书签 > …` 与置底的 `收藏（Favorites） >` 同时出现；13b 同上。
- 也就是说「关闭隐藏 → 原生书签组和插件项同时显示」在**项目视图/标签页**是成立的，
  在**行号区**不成立（原因见 §3.1）。

### 3.3 关闭隐藏后**唯一稳定可见**的变化，是菜单文案多了「（Favorites）」后缀

| 位置 | 隐藏 = 开（12/02 图 / 本轮 11-ref） | 隐藏 = 关（本轮 11/12/13） |
|---|---|---|
| 行号区 | 添加收藏 F3 / 添加助记收藏 ⇧F3 | 添加收藏（Favorites） F3 / 添加助记收藏（Favorites） ⇧F3 |
| 项目视图 | … 书签 > … 收藏 > | … 书签 > … 收藏（Favorites） > |
| 编辑器标签页 | … 书签 > … 收藏 > | … 书签 > … 收藏（Favorites） > |
| 菜单项数量/顺序 | — | **与隐藏=开 完全相同** |

### 3.4 附带发现：「隐藏 = 开」时原生「书签 >」**并没有被隐藏**（隐藏不彻底）

- 12/02 那轮（开关 = 勾选，插件两项无后缀）的项目视图 04 图里，`书签 >` 就已经在菜单里了
  （见 `../menus-20261202T123000Z/04-project-view-context-menu.png`，紧跟在「重构 >」之后）。
- 本轮 11-ref（同一天、开关 = 勾选）也复现了同样的行号区菜单。
- 即：`hideNativeActions()` 的「按 id 隐藏 + 结构清扫」并没有把**项目视图/标签页右键里的「书签 >」组**
  隐藏掉；`plugin.xml` 里 1.8.0 的语义是「隐藏原生书签界面」，实际只隐藏了部分入口
  （`书签` 工具窗口、残余原生动作、`EditorPopupMenu` 里的书签组等）。
  这一点在上一轮 manifest 里没有明确写出来，本轮补上。

---

## 4. 环境侧注意事项（本轮踩到，脚本已处理）

1. **设置窗口「看不见」不等于没打开**：Java/Swing 的 AX 只暴露「当前有焦点的窗口」。
   设置窗弹出来但没拿到焦点时，`peekaboo see --window-index 0..4` 里**根本找不到它**，
   于是脚本以为没打开、继续发 `Cmd+,`，而右键锚点其实已经落在设置窗上
   → 首轮因此拍出三张「设置页」当菜单图（已全部作废重拍）。
   现在脚本：① 用 System Events 按窗口名找设置窗 → ② 点它标题栏给焦点 → ③ 再抓 AX；
   右键截图前后各截一次锚点小区域（`screencapture -R`），锚点区域没变化就判「菜单没弹出」并重试。
2. **设置窗没焦点时 Esc 关不掉**：Esc 会落到主窗口。必须先点标题栏给焦点再 Esc。
3. **`Cmd+,` 不可靠**：IDE 前台但键盘焦点在 Terminal 时连发 3 次都打空；
   改成菜单栏 `PhpStorm > 设置…`（先点开菜单、等展开、再点菜单项）后稳定。
4. **只回读 AX 复选框会假成功**：「应用(A)」点歪时复选框仍是目标值，但设置没落盘。
   现在以 `favorites.settings.xml` 为准（见 settings-state.md）。
5. **本机同时有另一个会话在做 GUI 自动化**（同一台 gs-mac 上出现
   `capture_mnemonic.sh` 与 `screenshots/mnemonic-scratch1..4`）。
   它会把 IDE 光标/窗口/弹窗抢走，导致抓图时锚点漂移（本轮行号区锚点 800,335 → 800,364 → 800,379）、
   设置窗打不开。脚本现在每次动作前都 `ensure_no_settings`（清掉设置窗与多余窗口）+ 重新取 AX。
   **因此本轮 09a/14 截图里 Favorites 树的条数（项目收藏 (3)、B (2)）包含了对方测试写入的收藏，
   不属于本次流程**；本次流程没有执行任何「添加收藏」，`a.php` 正文未被改动。

---

## 5. 未捕获项

- `11b-gutter-submenu-hide-off.png`：**按设计跳过** —— 行号区菜单里没有需要 hover 的子菜单
  （插件两项是一级项，「外观 >」与书签无关）。`steps.tsv` 里记的是 `skip`，不是失败。
- 其余 9 张全部截到，菜单/弹窗都在画面里，已逐张人工核对。

---

## 6. 复跑

```bash
# SSH 侧（gs-mac）：自动投递到 GUI 会话的 Terminal 里跑并等待
ssh gs-mac
cd ~/favorites-e2e/tests/Peekaboo

bash capture_menus.sh --hide-off               # H0 → H1 → 11 → 12/12b → 13/13b → H2（约 3 分钟）
bash capture_menus.sh --hide-off --only H1,11  # 单步重试
bash capture_menus.sh --hide-off --no-wait     # 投递后立刻返回
bash capture_menus.sh --close-terminal         # 关掉脚本开过的 Terminal 窗口

# 产物：~/favorites-e2e/screenshots/menus-hideoff-<ts>/
#      日志/退出码/完成标记：~/favorites-e2e/capture-menus-hideoff-<ts>.{log,rc,done}
```

开关一定会回到「勾选（默认）」：脚本 H0 先归一成勾选，H2 收尾再勾回去，
两步都要求 `favorites.settings.xml` 与 AX 复选框同时等于目标值才算 ok。
