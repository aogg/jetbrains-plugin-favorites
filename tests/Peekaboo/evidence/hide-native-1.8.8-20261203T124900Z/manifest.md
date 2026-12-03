# 「隐藏 PhpStorm 原生书签界面」在 PhpStorm 2026.3 失效 —— 修复与真机验证（1.8.8）

- 验证机器：**gs-mac**（macOS 15.3.1 arm64，GUI 会话已登录）
- IDE：**PhpStorm 2026.3.0.1** build `PS-263.7307.352`，dataDirectoryName=`PhpStorm2026.3`
- 插件：**Favorites 1.8.8**（`jetbrains-plugin-favorites-1.8.8.zip`，sha256
  `3c22c31f282b0986c8d5765e50c601e279683abdd3fd64bd926ecc874092f6b3`），
  文件系统安装到 `~/Library/Application Support/JetBrains/PhpStorm2026.3/plugins/favorites`
- 测试项目：`~/PhpstormProjects/FavoritesE2E`（a.php / c.php / sub/b.php，已 Trust）
- 采集时间：2026-12-03 20:40~20:49（本地），UTC `20261203T1240Z ~ 20261203T1248Z`
- 执行方式：`capture_menus.sh`（自我投递到 GUI 会话 Terminal；SR/AX/ES 三项权限均 Granted）

---

## 1. 修复前（1.8.7，隐藏 = 勾选）

`before/04-project-view-context-menu-1.8.7-hide-on.png`（历史证据
`../menus-20261202T123000Z/04-project-view-context-menu.png`）：
项目视图右键菜单里**有原生「书签 >」组**，展开只有一项「添加收藏 F3」——用户报告的 bug 现场。

## 2. 根因（gs-mac 真机 `idea.log` + 平台代码对照）

1. **改 `templatePresentation.isVisible` 在 263 完全无效**：
   - `~/Library/Logs/JetBrains/PhpStorm2026.3/idea.1.log`（1.8.7 运行期）：
     ```
     WARN - #c.i.o.a.Presentation - Template presentations must not be used directly
       at Presentation.assertNotTemplatePresentation(Presentation.java:665)
       at Presentation.setVisible(Presentation.java:443)
       at ...NativeBookmarkActionIntegration.hideAction(NativeBookmarkActionIntegration.kt:575)
     ```
     同一告警在「关闭隐藏 → 恢复」路径也出现（`restoreHiddenActions`，2026-12-03 09:29:04 段）。
   - 平台 263 的动作渲染（`ActionUpdater.kt`）：菜单展开时对每个动作/组先
     `presentation.setEnabledAndVisible(true)`，然后**只对「自定义了 update()」的动作**调用 update；
     XML 注册的 `DefaultActionGroup` 没有自定义 update（`DefaultActionGroup` 本身不覆写 update），
     于是 template 里的 `isVisible=false` 被重置回可见 —— 组照常出现。
2. **旧结构清扫本身也不合法**：1.8.4 加的 `sweepAndHideNativeBookmarkGroups` 用 `getChildren(null)` 遍历，
   263 判为非法调用，日志里刷 `SEVERE - Do not call getChildren(null) ...`（同一日志 2026-12-03 09:21:25 段），
   而且它最后仍走 `templatePresentation`，所以并没有把组藏掉。
3. **组实例本身是找得到的**（不是「id 找不到」）：修复版启动日志（`idea.1.log` 2026-12-03 20:31:53.322~.332）：
   ```
   INFO - Favorites 原生书签界面：已包装原生组 groupId=Bookmarks, class=com.intellij.openapi.actionSystem.DefaultActionGroup, hideNative=true
   INFO - Favorites 原生书签界面：已包装原生组 groupId=EditBookmarksGroup, ...
   INFO - Favorites 原生书签界面：已包装原生组 groupId=popup@ExpandableBookmarkContextMenu, ...
   ```

## 3. 修复机制（1.8.8）

- **包装组**：`ActionManager.replaceAction(组id, NativeBookmarkVisibilityGroup(原生组))`。
  包装组是 `DefaultActionGroup` 子类，**自己实现 `update()`**，按设置实时 `presentation.isVisible=false`；
  `getChildren()` / `actionPerformed()` 全部委托原生组 → 关闭开关后原生项照旧可用。
  覆盖组：`popup@ExpandableBookmarkContextMenu`（项目视图/标签页右键）、`EditBookmarksGroup`（编辑菜单）、
  `Bookmarks`（老版本总组）。
- **行号区例外（重要）**：`popup@BookmarkContextMenu` 是挂在 `EditorGutterPopupMenu` 上的**内联组**，
  组内就放着本插件接管后的 `ToggleBookmark`/`ToggleBookmarkWithMnemonic`（即「添加收藏 F3」「添加助记收藏 ⇧F3」）。
  首版曾整组包装，真机实测行号区菜单只剩 `自动换行/外观…`、两个插件入口消失；
  因此改为**不包装该组**，只把组内原生残项动作
  （`AddAnotherBookmark` / `EditBookmark` / `DeleteMnemonicFromBookmark` / `ShowTypeBookmarks`）
  用 `NativeBookmarkVisibilityAction` 逐个包装隐藏。
- 切换设置不再需要重新 replaceAction：包装者每次菜单打开都会读设置；
  安装本身幂等（已是包装类直接跳过）。

## 4. 判定方式（截图 + OCR + 运行日志）

- 右键菜单/主菜单是独立 NSMenu 窗口，**菜单项文字不进 AX 树**（见 README 12.2），
  因此本轮的文本判据用 **macOS Vision OCR**：`capture_menus.sh` 对每张截图调用
  `lib/ocr.swift` 生成 `<png>.ocr.txt`，并在 `steps.tsv` 里记 `ocr=has书签` / `ocr=no书签`。
- 每张主判据截图都由人眼复核（菜单确实展开、可读），OCR 文本与截图一致。

## 5. PASS / FAIL 总表

### 5.1 隐藏 = ☑ 开（默认）—— 目录 `hide-on/`

| 用例 | 断言 | 证据（仓库内） | OCR | 结果 |
|---|---|---|---|---|
| 04 项目视图右键（a.php） | 菜单中**没有**原生「书签 ▸」组；插件「收藏 ▸」仍在底部 | `hide-on/04-project-view-context-menu.png` | `ocr=no书签` | ✅ PASS |
| 03 编辑器标签页右键 | 菜单中**没有**原生「书签 ▸」组；「收藏」仍在底部 | `hide-on/03-editor-tab-context-menu.png` | `ocr=no书签` | ✅ PASS |
| 02 行号区右键 | 插件两项「添加收藏 F3」「添加助记收藏 ⇧F3」**仍在**；原生残项（添加书签/编辑书签）不出现 | `hide-on/02-editor-gutter-context-menu.png` | `ocr=no书签`（且文本含「添加收藏」「添加助记收藏」） | ✅ PASS |
| 15 主菜单「编辑」 | 编辑菜单里**没有**「书签」组 | `hide-on/15-edit-menu.png` | `ocr=no书签` | ✅ PASS |

> 修复前对照：`before/04-project-view-context-menu-1.8.7-hide-on.png`（同一入口、同一设置，菜单里有「书签 >」）。

### 5.2 隐藏 = ☐ 关 —— 目录 `hide-off/`

设置切换由脚本完成：`09a`（基线勾选）→ `09b`（取消勾选并 Apply，AX `value=0` / 设置文件 `hideNativeBookmarks=0`）。

| 用例 | 断言 | 证据 | OCR | 结果 |
|---|---|---|---|---|
| 09b 设置页 | 复选框已取消勾选（AX=0 且设置文件=0） | `hide-off/09b-settings-hide-off.png` | — | ✅ PASS |
| 12 项目视图右键 | **同时出现**原生「书签 >」与插件「收藏（Favorites） >」 | `hide-off/12-project-view-menu-hide-off.png` | `ocr=has书签`（文本同时含「收藏（Favorites）」） | ✅ PASS |
| 13 编辑器标签页右键 | 同时出现原生「书签 >」与「收藏（Favorites） >」 | `hide-off/13-tab-menu-hide-off.png` | `ocr=has书签` | ✅ PASS |
| 15 主菜单「编辑」 | 编辑菜单里「书签 >」恢复出现 | `hide-off/15-edit-menu.png` | `ocr=has书签` | ✅ PASS |
| 11 行号区右键 | 原生书签组（平台 2026.3 本来就没挂到行号区）+ 插件两项（带（Favorites）后缀） | `hide-off/11-gutter-menu-hide-off.png` | `ocr=no书签` | ✅ PASS（与 1.8.7 的 §12.4 结论一致：行号区本来没有原生书签组） |
| 14 设置页 | 收尾把开关恢复成勾选（AX=1 且设置文件=1） | `hide-off/14-settings-restored-on.png` | — | ✅ PASS |

### 5.3 幂等：关 → 开 再切回来（不重启 IDE）—— 目录 `rehide-after-toggle/`

| 用例 | 断言 | 证据 | OCR | 结果 |
|---|---|---|---|---|
| 04（H2 之后重拍） | 设置已恢复勾选后，项目视图右键菜单**再次没有**「书签 ▸」 | `rehide-after-toggle/04-project-view-context-menu.png` | `ocr=no书签` | ✅ PASS |

## 6. 未覆盖 / 限制（如实记录）

- `12b/13b`（hover 展开「收藏（Favorites） >」子菜单）本轮**没有成功展开**（peekaboo `move` 注入到
  NSMenu 上只移动光标、Swing 子菜单未弹出；已尝试两段移动仍无效），因此这两张不作 PASS 判据，也未入库。
  主菜单截图已包含需要判定的「书签 >」「收藏（Favorites） >」两行。
- 「隐藏 = 关」只验证了原生组/原生项**出现**；未逐项点击验证原生动作执行结果（1.8.7 的
  `menus-hideoff-20261203T015200Z` 已覆盖同机同版本的点击路径）。
- 修复前的 1.8.7 证据沿用历史目录 `../menus-20261202T123000Z/`、`../menus-hideoff-20261203T015200Z/`。

## 7. 复跑

```bash
# 构建机：打包并把 zip + 脚本推到 gs-mac
./gradlew test buildPlugin
scp build/distributions/jetbrains-plugin-favorites-1.8.8.zip gs-mac:~/favorites-e2e/artifacts/
rsync -a --exclude evidence tests/Peekaboo/ gs-mac:~/favorites-e2e/tests/Peekaboo/

# gs-mac：安装 1.8.8（退出并重启 IDE）
cd ~/favorites-e2e/tests/Peekaboo
PLUGIN_VERSION=1.8.8 bash install_plugin_fs.sh --zip ~/favorites-e2e/artifacts/jetbrains-plugin-favorites-1.8.8.zip --force

# gs-mac（GUI 会话执行，脚本自我投递）：隐藏=开 的四张
bash capture_menus.sh --only 02,03,04,15
# 隐藏=关：H0 归一勾选 → H1 取消勾选 → 11/12/13/15 → H2 恢复勾选
bash capture_menus.sh --hide-off --only H0,H1,11,12,13,15,H2
# 幂等：H2 之后再拍一次项目视图
bash capture_menus.sh --only 04
```

产物：`~/favorites-e2e/screenshots/menus[-hideoff]-<ts>/`（PNG + `*.ocr.txt` + `steps.tsv`）。
