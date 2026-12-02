# Favorites × PhpStorm 2026.3 GUI 自动化测试（Peekaboo 驱动）

本目录是 [PLAN.md](PLAN.md) 的脚本实现。被测对象是本仓库插件 Favorites（本轮版本 **1.8.7** = 1.8.6 + 263 兼容性修复），
目标机为 **gs-mac**（macOS 15.3.1 arm64，PhpStorm 2026.3.0.1 build PS-263.7307.352）。

> 本机（Peekaboo 所在宿主）**Screen Recording 未授予**，因此：
> 所有观察都走 `peekaboo see --tree --no-screenshot --json`（AX 树），
> 所有判定落在 **持久化 XML / idea.log / AX 文本** 上，**没有任何用例靠截图判定通过**。
> 详见下文「能力边界与降级」。

---

## 1. 前置条件

| 项 | 要求 | 自检方式 |
|---|---|---|
| 机器 | gs-mac（GUI 会话已登录，显示器不息屏、不锁屏） | `env_check.sh` 的 `gui.txt` |
| IDE | `/Applications/PhpStorm.app`，2026.3（dataDirectoryName=`PhpStorm2026.3`） | `phpstorm.json` |
| Peekaboo | 4.9.10，`/usr/local/node-v22.21.1/bin/peekaboo` | `peekaboo.txt` |
| Peekaboo 权限 | Accessibility=已授予（必需）；Event Synthesizing=已授予（必需）；Screen Recording=未授予（不阻塞） | `peekaboo.txt` 的 `permissions_summary` |
| Python | `python3`（3.9+，用于 AX/XML/JSON 解析） | `env.txt` |
| 插件包 | `jetbrains-plugin-favorites-1.8.7.zip`（可用 `--zip` 或 `PLUGIN_ZIP` 指定，或放 `artifacts/`、`~/Downloads/`） | `zip.txt` |
| 测试项目 | `~/PhpstormProjects/FavoritesE2E`（a.php / c.php / sub/b.php，已 Trust） | `paths.txt` |

**PATH 必须补齐**：SSH 非交互会话默认只有 `/usr/bin:/bin:/usr/sbin:/sbin`，脚本已在 `lib/env.sh` 里统一
`export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin`。

**部署方式**（构建机 → gs-mac，二选一）：

```bash
# 方式 A：整个目录推上去（避坑：ssh 嵌套会让 peekaboo daemon 归属更混乱）
scp -r tests/Peekaboo gs-mac:/Users/ao/favorites-e2e/tests/

# 方式 B：构建机打包 zip 一并送过去
scp distributions/jetbrains-plugin-favorites-1.8.7.zip gs-mac:/Users/ao/favorites-e2e/artifacts/
```

之后所有命令都在 **gs-mac 本地**执行（不要用 ssh 嵌套调用）：

```bash
ssh gs-mac
cd ~/favorites-e2e/tests/Peekaboo
```

---

## 2. 一键运行

```bash
bash run_all.sh                 # env → install → smoke → drag → persist，产出 report.md
bash run_all.sh --only env      # 只跑环境自检（不改任何状态）
bash run_all.sh --only install  # 只跑安装阶段（会退出/启动 IDE）
bash run_all.sh --only smoke    # 只跑 P0 冒烟
bash run_all.sh --only drag     # 只跑拖动排序（会重启 IDE 写 seed）
bash run_all.sh --only persist  # 只跑日志扫描与 XML 合法性
```

注意：

- 全流程**串行**，用 `/tmp/favorites-e2e.lock`（mkdir 原子锁）防止两轮并发抢焦点；`--no-lock` 可关闭。
- 运行期间会**接管鼠标键盘**（前台点击/按键），请勿同时操作该机器。
- 退出码：`0` 无 FAIL；`1` 有 FAIL 或环境阻塞。

---

## 3. 单用例运行

```bash
bash tests/install.sh --case INSTALL-04
bash tests/smoke.sh   --case BM-01
bash tests/drag.sh    --case DRAG-01
bash tests/persist.sh --case PERSIST-02
bash run_all.sh       --case DRAG-01      # 自动定位到所属阶段脚本
```

每个用例自带 `case_begin` / `case_end`：独立采集 before/after XML、日志 offset、AX 快照，失败不污染后续用例。

---

## 4. 证据位置

```
evidence/<run-id>/                     # run-id = UTC 时间戳，如 20261202T081500Z
├── 00-env/                            # env.txt / peekaboo.txt / phpstorm.json / paths.txt / zip.txt / gui.txt
├── results.tsv                        # 每条断言一行 + 每条用例汇总一行（报告数据源）
├── report.md                          # 用例表 + 失败详情 + 跳过说明（run_all.sh 生成）
└── <CASE-ID>/                         # 如 BM-01 / DRAG-01 / INSTALL-01
    ├── steps.log                      # 每步操作与命令留痕
    ├── see-before.json / see-after.json
    ├── see-*.detail.txt               # 可读 AX 元素表（诊断用）
    ├── before/ after/                 # 四份 XML 快照（project/rules/global/shared/refs）
    ├── idea-log-slice.txt             # 从用例起点 offset 起的日志增量
    ├── result.txt                     # PASS/FAIL/SKIP + 原因
    └── *.png                          # 仅辅助证据（SR 未授予时通常是壁纸）
```

失败取证规范：元素找不到 → 动作前 AX 快照 + 元素表；断言失败 → before/after XML + 期望/实际；
peekaboo 报错 → 原始 JSON + 重试次数；IDE 崩溃 → 日志尾部 + `pgrep` 输出。

---

## 5. 能力边界与降级（Screen Recording 未授予）

| 能力 | 状态 | 本套件的处理 |
|---|---|---|
| AX 树读取（`see --tree --no-screenshot`） | ✅ 可用 | 全部界面断言的基础 |
| 坐标点击 / 双击 / 右键（`click --at x,y --global --foreground`） | ✅ 可用 | 坐标取自 AX `bounds` 中心（实测 bounds 是**全局屏幕坐标**） |
| 键盘输入（AppleScript `keystroke` / `key code`，peekaboo `press`） | ✅ 可用 | 中文一律 `pbcopy` + Cmd+V，禁止 keystroke 中文 |
| 菜单栏点击（AppleScript `System Events` / `peekaboo menu click`） | ✅ 可用 | 文案用正则候选，不硬编码单一语言 |
| 元素级点击（`click --on <element_id>`） | ❌ 失败（依赖 SR） | **不使用**；只用坐标点击 |
| 带标注截图（`see --path`）/ 像素判定 | ❌ 不可用 | 不用于任何判定；`screencapture` 只作留档 |
| 拖拽（`drag --from --to --foreground`） | ⚠️ 未验证 | 唯一判定依据是 XML 顺序 + 日志；未生效记 SKIP/BLOCKED 并保留坐标 |

其他已知约束：

- macOS 原生 `F11` 是「显示桌面」，本轮优先用插件键位：`Ctrl+Alt+F11`（添加/删除收藏）、
  `Ctrl+Alt+Shift+F11`（助记符收藏）、`Alt+2`（工具窗口）。原生 `F11` 仅作第二验证路径。
- 所有 GUI 动作前都会 `activate PhpStorm` 并断言前台；动作后稳定 0.5~1s 再读 AX。
- 轮询间隔 0.5s，超时明确（IDE 启动 180s / 就绪 120s / 树刷新 15s / XML 落盘 10s）。
- 屏幕坐标不做任何硬编码，全部来自 AX `bounds`。

---

## 6. 目录结构

```
tests/Peekaboo/
├── PLAN.md                 # 测试计划（不改）
├── README.md               # 本文件
├── run_all.sh              # 全量/单阶段/单用例入口 + 报告生成
├── env_check.sh            # 环境自检（ENV-01~04，退出码 0/1/2）
├── install_plugin_gui.sh   # GUI 安装（查找操作 / 设置页两条路径，重试 ≤2）
├── install_plugin_fs.sh    # 文件系统兜底安装（解压到 plugins/favorites，幂等）
├── lib/
│   ├── env.sh              # 常量：PATH / IDE 路径 / 版本 / 超时；fatal / need_cmd / 锁外工具
│   ├── os.sh               # AppleScript 封装：激活/前台/按键/粘贴/菜单/退出/对话框探测
│   ├── pk.sh               # peekaboo 封装：see / click / drag / press / menu / dialog
│   ├── ax.sh               # see JSON 解析（python3）：查找、坐标、半区、等待、断言
│   ├── xml.sh              # Favorites XML 解析与断言（语义比较、列表顺序、sha256）
│   ├── assert.sh           # pass/fail/skip + 断言族 + 用例汇总
│   └── evidence.sh         # run/case 目录、快照、日志增量、全局 XML 备份恢复
├── tests/
│   ├── install.sh          # INSTALL-01 ~ INSTALL-06
│   ├── smoke.sh            # BM-01/02/03 + TREE-01 + TREE-06 + PERSIST-01
│   ├── drag.sh             # DRAG-01 / DRAG-02（允许 BLOCKED）
│   └── persist.sh          # PERSIST-02（日志扫描 + XML 合法性）
├── artifacts/              # 待装 zip 缓存（不入库）
└── evidence/               # 运行证据（不入库）
```

---

## 7. 常见故障

| 现象 | 原因 | 处理 |
|---|---|---|
| `PEEKABOO_BIN 不可执行` | PATH 未补齐 / peekaboo 未安装 | 见第 1 节；`peekaboo --version` 自检 |
| `wait_file_dialog` 超时 | 查找操作没命中「Install Plugin from Disk」 | 看 `INSTALL-01/gui-aux/*.json`；手动确认 IDE 语言（中文/英文）后调整候选文案 |
| GUI 安装一直失败 | 查找操作对中文 UI 不命中 / 齿轮菜单结构变化 | 允许走 `install_plugin_fs.sh` 兜底，此时 **INSTALL-01 记 FAIL**（GUI 路径失败）但插件已装上 |
| AX 一直拿不到窗口 | IDE 在启动 / 有模态框挡着 / 屏幕锁了 | `env_check.sh` 看 `gui.txt`；`os_dismiss_blocking_dialogs` 会自动处理信任/试用弹窗 |
| `Alt+2` 打不开工具窗口 | 键位被其它插件占用 / keymap 改过 | 脚本会自动退到查找操作 `Favorites.ToggleBookmarksToolWindow` |
| 拖拽后 XML 顺序不变 | peekaboo 前台拖拽未真正 drop（已知风险） | 用例会重试 3 次后记 SKIP(BLOCKED)；必要时人工确认鼠标手感/权限 |
| XML 断言一直不更新 | IDE 还没把 `PersistentStateComponent` 落盘 | 脚本轮询到 15s；仍不更新则检查 IDE 是否在弹窗状态（不会落盘） |
| `report.md` 缺失 | 阶段脚本异常退出 | 看控制台最后输出；`results.tsv` 仍然可用，手工重跑 `run_all.sh --case <ID>` |
| 全局收藏被测试数据污染 | 测试前未备份（`evidence/_global-backup/`） | 从备份目录恢复三份 XML；`global_restore` 会在用例结束时自动恢复 |

---

## 8. 真机执行说明（交给下一阶段）

本目录的脚本**已通过静态校验（`bash -n` 全部通过）**，GUI 真机执行由下一阶段代理完成，注意顺序：

1. 先把 `jetbrains-plugin-favorites-1.8.7.zip` 上传到 gs-mac（`artifacts/` 或 `~/Downloads/`）。
2. `bash run_all.sh --only env` → 期望 `exit 2`（SR 未授予属降级）；`00-env/` 六个文件齐全、`zip.txt` 显示
   `version=1.8.7 / since_build=233 / until_build=263.*`。
3. `bash run_all.sh --only install` → 重点看 INSTALL-01/02/04；`INSTALL-04` 的四个根节点是后续一切用例的前提。
4. `bash run_all.sh --only smoke` → BM-01/02 是最关键的行收藏闭环。
5. `bash run_all.sh --only drag` → 若日志无「已调整同级顺序」，按 BLOCKED 处理并在报告中说明。
6. `bash run_all.sh --only persist` → 收尾扫描日志与 XML 合法性。

---

## 9. 实测修订（2026-12-02，gs-mac 真机跑完一轮后回填）

本节记录**真机执行**才发现的问题与脚本改法（不是设计推演）。所有改动都只动测试脚本与本节文档，
没有改插件功能代码。

### 9.1 本轮结论（run-id `20261202T0910Z`，证据见 `evidence/run-20261202T0910Z/20261202T0910Z/`）

| 用例 | 结果 | 说明 |
|---|---|---|
| ENV-01~04 | PASS | 环境自检（SR 未授予为唯一降级项，exit 2 属预期） |
| INSTALL-01 | FAIL（GUI）| 查找操作/设置页两条 GUI 路径均失败；**已用文件系统兜底装成功**（详见 9.2） |
| INSTALL-02~04、06 | PASS | 重启、插件列表、`Alt+2` 工具窗口四根节点（项目收藏/共享收藏/全局收藏/规则匹配）、无阻塞模态框 |
| INSTALL-05 | FAIL | `idea.log` 出现 `PluginException`（产品兼容性告警，见 9.5） |
| BM-01/02/03 | SKIP(BLOCKED) | 合成按键无法触发插件收藏动作（见 9.6），不伪造 PASS |
| TREE-01 | PASS | 四根节点顺序 + 项目收藏徽标 `(2)` 与 `favorites.xml` 条数交叉一致 |
| TREE-06 | PASS | 双击树节点打开编辑器并定位（单击+Enter 会弹「重命名别名」） |
| DRAG-01/02 | PASS | peekaboo 前台拖拽**真实生效**：`收藏,B,A,C → 收藏,A,B,C → 收藏,B,C,A`，日志 before/after 与 XML 顺序一致 |
| PERSIST-01 | PASS | 重启 IDE 后 `favorites.xml` 语义与条数不变 |
| PERSIST-02 | FAIL | 日志扫描命中 `PluginException`（同 9.5，产品问题） |

### 9.2 安装：GUI 路径在 2026.3 上不可自动化，兜底路径可用

实测失败点（证据 `INSTALL-01/gui-install.log`、`gui-aux/latest-see.json`）：

1. `Cmd+Shift+A` 能打开 Search Everywhere，但**弹窗内容不进主窗口 AX 树**：`peekaboo see --app PhpStorm`
   抓到的是弹窗窗口（27 个元素：`文本栏` + `所有/类/文件/符号/操作/文本` 复选框），**结果列表没有任何 label**，
   因此脚本无法确认「Install Plugin from Disk」是否命中，也就不会按 Return。
2. 设置页（`Cmd+,` → 插件）能打开、能出现 `Favorites` 行，但**齿轮按钮不在 AX 树里**（工具栏图标无 label），
   `ax_click_label "齿轮|Gear|..."` 必然失败。
3. 另外：往 Search Everywhere 里粘贴文本时，若弹窗搜索框没拿到焦点，`Cmd+V` 会**直接落进编辑器正文**，
   本轮把 `a.php` 写脏过一次（已还原）。

结论：GUI 安装保留为「记录失败」，以 `install_plugin_fs.sh` 兜底（解压到
`<IDE配置>/plugins/favorites`，校验 `lib/instrumented-*-1.8.7.jar` 与 jar 内 `plugin.xml` 版本）。
兜底安装后 IDE 会弹「无法更新插件：无法确定 Favorites 的安装来源」，属预期（非 Marketplace 安装）。

### 9.3 前台断言：`phpstorm` vs `PhpStorm`（**曾导致 INSTALL-01/04 全线空转**）

`System Events` 返回的进程名是**小写 `phpstorm`**，而 `IDE_NAME=PhpStorm`。旧代码
`[ "$cur" = "$app" ]` 恒为假 → `os_assert_frontmost` 恒返回 1 → 所有「动作前断言前台」的调用
（GUI 安装、`Alt+2` 开工具窗口、粘贴、查找操作）在第一步就 `return 1`，表现为 GUI 安装 3 轮空转、
`INSTALL-04` 打不开工具窗口。现改为**大小写不敏感比较**（`os_name_eq`）。

### 9.4 工具窗口与界面文案

- `Alt+2` 是**切换**语义：窗口本来就开着时再按会关掉。`ide_open_tool_window` 现在先探测
  「项目收藏」根节点，已可见就直接返回，不盲按。
- 工具窗口存在性判定原先用 `RX_FAVORITES`（`收藏|Favorites|收藏夹`），会命中主工具栏
  「项目: FavoritesE2E，菜单」，造成「以为打开成功、实际窗口是关的」。现统一用 `RX_PROJECT_SCOPE`。
- `RX_PROJECT_SCOPE` 去掉裸「项目」、`RX_RULES_ROOT` 去掉裸「规则」：否则会误命中工具栏按钮
  「项目: FavoritesE2E」「新建规则」，让根节点断言假通过、关闭窗口后的「节点消失」断言假失败。
- 收藏树里**单击选中 + Enter 会弹「重命名别名」对话框**，不是跳转。激活节点请用**双击**。

### 9.5 产品侧问题（插件 1.8.7 + PhpStorm 2026.3，本轮实测）

1. `postStartupActivity` 已过时：
   `WARN - #c.i.i.s.i.StartupManagerImpl - Migrate com.aogg.favorites.FavoritesPlugin to ProjectActivity`
   （每次启动一条，伴随 `com.intellij.diagnostic.PluginException`，`plugin.xml:396`）。
   建议迁到 `projectActivity`。
2. `NativeBookmarkActionIntegration.sweepGroupChildren` 调用了 `DefaultActionGroup.getChildren(null)`：
   `SEVERE - #c.i.o.a.DefaultActionGroup - Do not call getChildren(null). Do not expand action groups manually...`
   （每次启动一条，栈顶 `NativeBookmarkActionIntegration.kt:455`）。2026.3 已把它升级为 error 级日志，
   应改用 `getChildActionsOrStubs()` / `AnActionEvent.updateSession`。
3. 拖动排序**只改内存**，`.idea/favorites.xml` 要等 Save All / 项目关闭才落盘（平台
   `PersistentStateComponent` 语义，不算 bug，但脚本必须在拖动后显式 `Cmd+S` 再断言）。

### 9.6 键位注入：`Ctrl+Alt+F11` 在本机无效（BM 用例只能 BLOCKED）

- 裸 `F11` 被 macOS「显示桌面」占用（按下后窗口被隐藏，再按一次才恢复）。
- 插件键位 `Ctrl+Alt+F11`（`plugin.xml` 的 `first-keystroke="ctrl alt F11"`）经
  `peekaboo press` 下发返回 `success=true`，但 XML/AX 无任何变化、日志也没有收藏动作记录；
  再试 `osascript key code 103 using {control down, option down}` 与 `ctrl+alt+fn+f11` 同样无效。
- 编辑器右键菜单、Search Everywhere 结果列表都不进 AX 树，无法按文案点菜单项。

因此 `BM-01/02/03` 判 **SKIP(BLOCKED)** 并在 `result.txt` 写明原因，不用 FAIL 冒充产品缺陷，
也不用 PASS 冒充通过。

### 9.7 持久化格式：`favorites.xml` 的真实序列化形态（**必读**）

IntelliJ `XmlSerializer` 对 bean 字段写成**子 option**，不是属性：

```xml
<ListData>
  <option name="name" value="收藏" />
  <option name="sortType" value="ADDED" />
  <option name="id" value="list-default" />
  <option name="parentId" value="" />
</ListData>
```

旧 seed 用属性式 `<ListData name="收藏" sortType="ADDED" .../>`：不报语法错，但字段全空 →
`BookmarkData.toBookmark()` 抛 `No enum constant com.aogg.favorites.model.BookmarkType.`（`type=""`）→
`Cannot init component state (componentName=FavoritesBookmarks)` → 收藏树只剩四个空根节点、计数全 0；
同时该异常还会让 `BookmarksToolWindowFactory` 初始化失败（`Cannot init toolwindow`）。
`lib/xml.sh` 现在两种形态都能解析；`tests/drag.sh` 的 seed 已改成真实形态。

### 9.8 其他脚本改动

- `lib/env.sh`：`env_resolve_zip` 增加部署根 `~/favorites-e2e/artifacts/`（README 的部署方式），
  否则 `ENV-02` 会误报「缺少待装 zip」；新增 `T_IDE_QUIT_GRACE=20`。
- `lib/os.sh`：`os_quit_ide` 优雅退出只等 20s 就 TERM（实测 AppleScript quit 经常不返回，
  原先每次要干等 180s）。
- `run_all.sh`：分阶段跑时把各阶段退出码落到 `evidence/<run-id>/stage-rc.env`，后续只跑某一阶段
  生成的 `report.md` 不会把「本轮没跑的阶段」显示成 0；报告生成对同名断言/同名用例做「取最后一次」去重。
- `tests/install.sh`：`INSTALL-05` 改用**阶段级**日志 offset（覆盖安装+重启全程），
  否则用例刚开始就取 offset，切片恒为 0 行、断言形同虚设。
- `tests/smoke.sh`：去掉 `Cmd+Shift+O`/`Cmd+L` 的粘贴输入（会污染编辑器正文），
  改为「编辑器已是目标文件则直接用，否则双击项目树节点」+「`Cmd+Up` 后按 Down 逐行移动」。
