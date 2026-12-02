# 右键菜单 / 添加收藏弹窗 截图清单（gs-mac 实测）

- 采集时间：2026-12-02 12:27~12:35 UTC（本机 20:27~20:35）
- 目标机：gs-mac（macOS，1920×1080，scaleFactor=1，截图与屏幕坐标 1:1）
- 被测：PhpStorm 2026.3（中文 UI）+ 插件 Favorites 1.8.7，项目 `~/PhpstormProjects/FavoritesE2E`（a.php）
- 采集方式：`tests/Peekaboo/capture_menus.sh`（GUI 会话的 Terminal 内执行；`screencapture -x` 全屏，含独立菜单窗口）
- 权限自检（同在 GUI Terminal 内）：Screen Recording / Accessibility / Event Synthesizing 全部 Granted —— 见 [00-permissions.txt](00-permissions.txt)
- 关键设置状态：设置 → 工具 → Favorites 里「隐藏 PhpStorm 原生书签界面」= **已勾选**（见 09 图）

> 图片是**全屏**截图（1920×1080），菜单/弹窗按原位置出现在画面里；右键后等 2.0s 再截（`screencapture` 在菜单开启动画未结束时会把行高/位置截偏）。

---

## 1. 产物清单

| # | 文件 | 截的是什么 | 预期 | 实际（菜单项文字以截图为准） | 结论 |
|---|---|---|---|---|---|
| 01 | [01-editor-body-context-menu.png](01-editor-body-context-menu.png) | 编辑器正文右键（光标在 a.php 第 11 行附近，锚点 1116,295） | 一级「添加收藏」「添加助记收藏」，**无**「收藏 >」二级 | **无**「收藏 >」二级；同时也**没有**「添加收藏」「添加助记收藏」。菜单项：显示上下文操作 ⇧⇧ / 粘贴 ⇧V / 复制粘贴特殊 > / 添加到智能体上下文 / 列选择模式 ⇧⌘8 / 转到 > / 折叠 > / 重命名… ⇧F6（灰） / 重构 > / 生成… ⌘N / 运行 > / 调试 > / 更多运行调试 > / 打开位置 > / 本地历史记录 > / 与剪贴板比较 / 图表 | ⚠️ 见 §2.1：无「收藏 >」符合设计，但一级两项也消失了 |
| 02 | [02-editor-gutter-context-menu.png](02-editor-gutter-context-menu.png) | 行号区（gutter）右键（锚点 800,335） | 一级「添加收藏」「添加助记收藏」，无「收藏 >」 | **添加收藏 F3 / 添加助记收藏 ⇧F3** / 自动换行 / 配置自动换行 / 外观 > / Show Code Notes Icon / Configure Code Notes… / 配置装订区域图标… | ✅ 与设计一致（原生 ToggleBookmark 被接管成一级两项，且被隐藏的原生书签组在此位置仍在） |
| 03 | [03-editor-tab-context-menu.png](03-editor-tab-context-menu.png) | a.php 编辑器标签页右键（锚点 812,108） | 有「收藏 >」二级，置底 | 关闭 ⌘W / 关闭其他标签页 ⇧⌘W / 关闭所有标签页 / 添加到智能体上下文 / 复制路径引用… > / 向右拆分 / 向下拆分 / 固定标签页 / 在新窗口中打开标签页 ⇧F4 / 配置编辑器标签页… / 书签 > / 重写文件类型 / 运行 > / 调试 > / 更多运行调试 > / 打开位置 > / 本地历史记录 > / 重命名文件… / **收藏 >**（置底） | ✅ 与设计一致 |
| 03b | [03b-editor-tab-favorites-submenu.png](03b-editor-tab-favorites-submenu.png) | 03 的「收藏 >」展开（鼠标 hover 到 870,668） | 只有「添加收藏」「添加助记收藏」 | **添加收藏 ⌃⌘F11 / 添加助记收藏 ⌃⇧⌘F11**（快捷键列的修饰键字形以截图为准） | ✅ 只有两项，无旧项 |
| 04 | [04-project-view-context-menu.png](04-project-view-context-menu.png) | Project 工具窗口里 a.php 右键（锚点 380,193） | 有「收藏 >」二级，置底 | 新建 > / 剪切 ⌘X / 复制 ⌘C / 复制路径引用… > / 粘贴 ⌘V / 添加到智能体上下文 / 查找用法 ⌥F7 / 检查代码… / 重命名… ⇧F6 / 重构 > / 书签 > / 重新设置代码格式 ⌥⌘L / 优化 import ⌥⌘O / 删除… ⌫ / 重写文件类型 / 添加到忽略列表… > / 运行 > / 调试 > / 更多运行调试 > / 在右侧拆分部分打开 / 打开位置 > / 本地历史记录 > / 修复文件上的 IDE / 从磁盘重新加载 / 比较对象… ⌘D / 将文件标记为 > / 图表 / **收藏 >**（置底） | ✅ 与设计一致 |
| 04b | [04b-project-view-favorites-submenu.png](04b-project-view-favorites-submenu.png) | 04 的「收藏 >」展开（hover 到 496,970） | 只有「添加收藏」「添加助记收藏」 | **添加收藏 ⌃⌘F11 / 添加助记收藏 ⌃⇧⌘F11**（同上，快捷键列以截图为准） | ✅ 只有两项，无旧项 |
| 05 | [05-navbar-context-menu.png](05-navbar-context-menu.png) | 底部导航栏（面包屑 `FavoritesE2E > a.php`）右键（锚点 409,958） | 有「收藏 >」二级（plugin.xml 挂到了 NavbarPopupMenu） | 新建 > / 剪切 ⌘X / 复制 ⌘C / 复制路径引用… > / 粘贴 ⌘V / 跳转到源 / 查找用法 ⌥F7 / 重命名… ⇧F6 / 重构 > / 重新设置代码格式 / 优化 import / 删除… / 重写文件类型 / 添加到忽略列表… > / 运行 > / 调试 > / 更多运行调试 > / 在右侧拆分部分打开 / 打开位置 > / 本地历史记录 > / 从磁盘重新加载 / 将文件标记为 > / 图表 —— **没有「收藏 >」** | ❌ 见 §2.2 |
| 06 | [06-favorites-tree-context-menu.png](06-favorites-tree-context-menu.png) | Favorites 工具窗口树里对**收藏行条目**右键（`1: <?php`，锚点 429,373；先展开 a.php 文件节点） | 跳转 / 重命名别名 / 设置助记符 / 移动到列表 / 删除 等 | **跳转 / 重命名别名… / 设置助记符 / 移动到列表 > / 新建列表 / 重命名列表 / 删除列表 / 删除收藏** | ✅ 条目齐全（注意：在**文件节点** a.php 上右键只有 添加收藏 / 跳转 / 新建列表 / 项目视图操作，见 §2.4） |
| 07 | [07-add-scope-group-dialog.png](07-add-scope-group-dialog.png) | 「添加收藏」的「作用域 + 分组」弹窗（帮助 → 查找操作 → 粘贴「添加收藏」→ Enter） | 三作用域 + 分组树 | 标题「**添加到哪个收藏分组？**」；树：**项目收藏** → 收藏（默认，高亮）/ B / C / A；**共享收藏** → 收藏（默认）；**全局收藏** → 收藏（默认）；底部提示「输入过滤 / Enter 选中 / Esc 取消 / 右键管理分组」 | ✅ 截到弹窗（截完 Esc 取消，未真正添加） |
| 08 | [08-add-mnemonic-dialog.png](08-add-mnemonic-dialog.png) | 「添加助记收藏」的「选择助记符（项目收藏）」对话框（查找操作 → 粘贴「添加助记收藏」→ Enter，再 Enter 选中「收藏（默认）」） | 助记符选择对话框 | 标题「**选择助记符（项目收藏）**」；提示「点击选择助记符（灰色为「项目收藏」中已占用，不可选）：」；按钮矩阵 0-9 / A-Z；「描述(可选)」输入框；取消 / 确定（确定此时为灰） | ✅ 截到对话框（Esc 取消，未真正添加；本流程结束时 `项目收藏` 仍是 (2) 条） |
| 09 | [09-settings-favorites-page.png](09-settings-favorites-page.png) | 设置 → 工具 → Favorites 设置页（Cmd+, → 设置搜索框输入 `Favorites` → 点结果节点） | 设置页 | 窗口「设置 – FavoritesE2E」，面包屑「**工具 > Favorites**」；左侧过滤后的树 工具 > **Favorites**（选中）；右侧：☑ **隐藏 PhpStorm 原生书签界面（快捷键始终由本插件接管，收藏加入当前项目）** + 按钮「重置导入提示」+ 说明「重置后下次打开项目时将重新检测原生书签并提示导入」 | ✅ |
| 10 | [10-toolwindow-overview.png](10-toolwindow-overview.png) | Favorites 工具窗口整体（无菜单） | 四根节点 + 工具栏 | 标题 Favorites；工具栏 添加收藏 / 删除收藏 / 重命名别名 / 添加助记收藏 / 导入原生书签 / 配置共享项目 / 全部展开 / 全部折叠 / 刷新 / 收藏设置 / 新建规则 / 刷新规则；搜索框 + 排序「按添加顺序」；四根节点 **项目收藏 (2)** / **共享收藏 (0)**（未配置共享项目）/ **全局收藏 (0)** / **规则匹配 (0 规则/0 条)**；项目收藏下 收藏(0) / B(1) > sub / C(0) / A(1) > a.php | ✅ |

辅助文件：

- [steps.tsv](steps.tsv)：脚本最后一步运行（09）的原始结果行（每步一行：id / 文件名 / 结果 / 备注）。所有步骤的合并结果见 [steps-all.tsv](steps-all.tsv)。
- [07-ax.txt](07-ax.txt) / [08-ax.txt](08-ax.txt) / [09-ax.txt](09-ax.txt)：动作后抓的 AX 元素表（07/08 用于确认弹窗节点，09 确认设置页文案）。
- [00-permissions.txt](00-permissions.txt)：GUI 会话内的 peekaboo 权限状态。

---

## 2. 与预期 / 文档不一致的地方（本轮实测）

### 2.1 编辑器正文右键：两个「收藏」入口都没有（⚠️ 最值得关注）

- 预期（任务书）：一级「添加收藏」「添加助记收藏」，没有「收藏 >」二级。
- 实际（01 图）：**没有「收藏 >」二级（符合 1.8.0 设计），但连一级的「添加收藏」「添加助记收藏」也没有** —— 正文右键里完全没有收藏入口。
- 原因（可从 02/09/代码三方对上）：
  - `plugin.xml` 里 1.8.0 已移除 `EditorPopupMenu` / `EditorGutterPopupMenu` 上的 `Favorites.Group`，正文右键靠「原生 ToggleBookmark 被 replaceAction 成 添加收藏」来提供入口；
  - 该设置页「隐藏 PhpStorm 原生书签界面」**为勾选状态**（09 图），`NativeBookmarkActionIntegration.hideNativeActions()` 会把原生「书签」右键组按 id/结构清扫整组隐藏；
  - 委托项（添加收藏/添加助记收藏）挂在这个被隐藏的原生书签组里 → 随组一起消失。
- 对照：行号区右键（02）**仍有**这两项 —— 说明同样的接管在「未被隐藏的书签组」（gutter 的书签组）里正常；差异只出现在正文右键那条路径。
- 建议（供产品侧判断，本次不改代码）：要么在「隐藏原生书签界面」开启时把两条委托项挂到一个不被隐藏的组/直接作为一级项；要么在设置项描述里说明「开启后编辑器正文右键不再有收藏入口」。

### 2.2 导航栏（底部面包屑）右键：没有「收藏 >」（❌ 与 plugin.xml 声明不一致）

- 预期：`plugin.xml` 里 `Favorites.Group` 通过 `<add-to-group group-id="NavbarPopupMenu" anchor="last"/>` 挂在导航栏右键，且置底。
- 实际（05 图）：导航栏右键菜单里从「新建」一直到「图表」共 23 项，**最后一项是「图表」，没有「收藏 >」**。
- 最可能的原因：`FavoritesActionGroup.update()` 的可见性判定是「有项目 且（`CommonDataKeys.EDITOR` 非空 或 选中文件集合非空）才显示」，否则整组隐藏。2026.3 的 `NavbarPopupMenu` 数据上下文里既没有 EDITOR，`AddActionSupport.selectedFilesForUpdate()` 的多键回退（VIRTUAL_FILE_ARRAY / VIRTUAL_FILE / NAVIGATABLE / PSI / SELECTED_ITEMS / BGT_DATA_PROVIDER）也没解析出文件，于是整组被判为「不适用」隐藏。
- 结论：导航栏右键实际看不到收藏入口；`plugin.xml` 的挂载点声明与实际行为不符。

### 2.3 项目视图 / 编辑器标签页：与预期一致

- 04/04b、03/03b：`收藏 >` 都在菜单**最后一项**，子菜单**只有「添加收藏」「添加助记收藏」两个**，没有历史遗留的「收藏文件夹/收藏文件」等旧项。

### 2.4 收藏树右键：要右键「行条目」而不是「文件节点」

- 收藏树里 a.php 是**文件节点**（行收藏按文件聚合成一层）。直接右键 a.php：只有 添加收藏 / 跳转 / 新建列表 / 项目视图操作 >（走的是「未收藏真实节点」分支，`selectedBookmarks` 为空）。
- 先在 a.php 上展开出行条目（截图里显示为 `1: <?php`）再右键，才是完整收藏菜单：跳转 / 重命名别名… / 设置助记符 / 移动到列表 > / 新建列表 / 重命名列表 / 删除列表 / 删除收藏（06 图）。
- 也就是说 README / 任务书里列的「跳转/重命名别名/设置助记符/移动到列表/删除」在**行条目**上，文件节点上没有。

---

## 3. 未捕获项

无。10 张主图 + 2 张子菜单展开图全部截到（菜单/弹窗都在画面里，已逐张人工核对）。

需要注意的两条「坑」（脚本里已处理，复跑时不用再踩）：

1. 右键菜单是独立 NSMenu 窗口，**菜单项文字不进 AX 树**（`peekaboo see` 只给主窗口，菜单窗口 `window-index=1/2` 拿不到元素）。子菜单只能用「先截图量出「收藏 >」行的像素位置 → `peekaboo move` hover 过去 → 再截一张」的方式展开。实测偏移：标签页锚点 (812,108) → (870,668)；项目视图锚点 (380,193) → (496,970)。
2. `screencapture` 太早会把菜单开启动画截成中间态（行高偏小、位置偏高）。右键后 **2.0s** 再截才稳定（0.5s/0.9s 都截到过偏态）。

---

## 4. 复跑

```bash
# SSH 侧（gs-mac）：自动投递到 GUI 会话的 Terminal 里跑并等待
ssh gs-mac
cd ~/favorites-e2e/tests/Peekaboo
bash capture_menus.sh                 # 全部步骤
bash capture_menus.sh --only 03,04    # 只跑指定步骤（含 03b/04b 子菜单）
bash capture_menus.sh --only 01 --no-wait
bash capture_menus.sh --close-terminal
```

产物固定落在 `~/favorites-e2e/screenshots/menus-<ts>/`，日志/退出码/完成标记是 `~/favorites-e2e/capture-menus-<ts>.{log,rc,done}`。
