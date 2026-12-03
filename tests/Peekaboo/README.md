# Favorites × PhpStorm 2026.3 GUI 自动化测试（Peekaboo 驱动）

本目录是 [PLAN.md](PLAN.md) 的脚本实现。被测对象是本仓库插件 Favorites（1.8.8 起为「原生书签界面隐藏修复」版本；2026-12-03 用 **1.8.9** 验证行号区改造，见第 14 节），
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

---

## 10. 在 GUI 会话执行（获得屏幕录制 / 截图 / 元素级点击）

### 10.1 为什么必须换执行位置

上一轮（`20261202T0910Z`）所有命令都由 **SSH 进程**执行，`peekaboo permissions status` 显示
`Screen Recording: 未授予`，于是截图是壁纸、`click --on <元素ID>` 失败、部分合成按键静默丢失。
本轮实测：**把命令放进 GUI 登录会话的 Terminal 里执行，同一个 peekaboo 就能拿到屏幕录制**：

```
# 在 GUI 会话的 Terminal 里
$ peekaboo permissions status --no-remote
Source: local runtime
Screen Recording (Required): Granted
Accessibility (Required): Granted
Event Synthesizing (Optional): Granted
```

同一时刻 SSH 侧看到的仍是：

```
$ peekaboo bridge status
Selected: remote onDemand via .../daemon-*.sock (perm: SR=N AX=Y ES=Y)
```

即：**授权只给 GUI 会话里的进程**。SSH 起的 daemon 没有 SR，CLI 会自动回退到本地运行时
（debug 日志 `rejected onDemand host ... missing Screen Recording`），但只要命令本身由 SSH 进程派生，
本地运行时同样没有 SR。结论：**GUI 自动化必须通过 `open -a Terminal <script>.command` 触发**。

### 10.2 用法

```bash
# SSH 侧触发（脚本内部用 open -a Terminal 拉起，然后轮询 done 文件）
bash run_in_terminal.sh --only smoke --wait
bash run_in_terminal.sh --case BM-01 --wait
bash run_in_terminal.sh --only install --reinstall --wait     # 干净重装（先卸载再走 GUI 安装）
bash run_in_terminal.sh --run-id 20261202T1200Z               # 固定 run-id，多阶段共用一份证据
bash run_in_terminal.sh --close-all                           # 关掉本流程开过的 Terminal 窗口
```

固定产物（便于 SSH 侧轮询）：

| 文件 | 内容 |
|---|---|
| `~/favorites-e2e/last-run.log` | 套件完整 stdout/stderr（首行 run-tag、末行退出码） |
| `~/favorites-e2e/last-run.rc` | 套件退出码（0=无 FAIL） |
| `~/favorites-e2e/last-run.done` | 完成标记（run-id / 起止时间 / 退出码） |

启动器注入的环境变量：`PK_GUI_SESSION=1`、`PK_LOCAL_RUNTIME=1`、`PK_SR=1`、`PK_RUN_ID`、
`PK_EVIDENCE_DIR`、`PK_FORCE_REINSTALL`。`lib/env.sh` 据此把 `PK_SR` 打开（截图可用），
`lib/pk.sh` 据此给 `see/click/press/drag` 追加 `--no-remote`（强制本地运行时，避开无 SR 的 bridge）。

### 10.3 两种模式的能力差异（实测定稿）

| 能力 | SSH 进程（旧模式） | GUI 会话 Terminal（本轮） |
|---|---|---|
| AX 树读取 | ✅ | ✅ |
| 坐标点击 / 拖拽 | ✅ | ✅ |
| 键盘注入（AppleScript `key code`） | ⚠️ 时好时坏 | ⚠️ **仍不稳定**：`Cmd+A`/`Down` 有效，`Cmd+Shift+A`、`Ctrl+Alt+F11`、`Ctrl+Alt+Shift+F11` 无效 |
| 元素级点击 `click --on` | ❌ | ✅（`focused_element.role` 可读，可断言 AXTextArea） |
| 窗口截图 `see --path` | ❌（壁纸/失败） | ✅（能看到 gutter、弹窗、对话框） |
| `peekaboo press` | ❌ 无效果 | ❌ 无效果（本轮实测连 `press Down` 都不动光标） |

### 10.4 因此固化的「稳定动作入口」

1. **聚焦编辑器**：`ide_focus_editor` —— 元素级点击编辑器 textField，再断言
   `focused_element.role ∈ {AXTextArea, AXTextField}`；失败退回坐标点击。
2. **定位行**：`ide_goto_line` —— `Cmd+Home` + `Down×(N-1)`，用状态栏「行:列」校验；
   失败退回 `帮助 > 查找操作… → 转到行/列…`。
3. **执行动作（收藏/安装插件）**：`os_find_action` —— **菜单栏 `帮助 > 查找操作…`**（不是 `Cmd+Shift+A`）
   → `pbcopy` + `Cmd+V` 粘贴动作名 → `Down` 选中目标项 → `Enter`。
   查找操作弹窗是轻量窗口，**不进 AX 树**，但会出现在 System Events 的 window 列表里（无名窗口），
   用「窗口数 > 1」判断它是否存在。
4. **弹窗/对话框确认**：`os_confirm_popup_enter` —— **只在确认有弹窗时才按 Enter**，
   避免把回车写进编辑器正文（上一轮曾把 a.php 写成 `class AServicea`，已 Cmd+Z 还原）。
5. **视觉证据**：`evidence_screenshot` 在 `PK_SR=1` 时走 `peekaboo see --path`（只截 IDE 窗口），
   关键节点另外用 `screencapture` 截整屏（右键菜单等独立弹窗）。

### 10.5 已知风险

- 合成按键会偶发「漏掉修饰键」把普通字符打进编辑器（实测 `Cmd+Shift+A` → 编辑器出现 `a`）。
  所有写操作类用例都要在结束后校验文件内容/行号，必要时 `Cmd+Z`。
- 新建 Terminal 窗口会让 Terminal 变成前台应用；**每次按键前都要重新激活 IDE 并校验前台**
  （`os_keycode` 已内置），中途 `screencapture` 也建议放在按键之间而非粘贴之前。

---

## 11. 第二轮实测（2026-12-02 11:00Z 起，GUI 会话执行）

### 11.1 模型验证：换了执行位置，能力真的变了

| 验证项 | 结果 |
|---|---|
| `peekaboo permissions status --no-remote`（Terminal 内） | SR / Accessibility / Event Synthesizing **全部 Granted** |
| `peekaboo see --app PhpStorm --path x.png --json` | 成功，窗口截图 180~204KB，能看清 gutter、收藏树、弹窗 |
| `peekaboo click --on <元素ID> --foreground` | 成功；`data.focused_element.role = AXTextArea`（可断言编辑器已聚焦） |
| `peekaboo press <任意键>` | **仍然无效**（连 `press Down` 都不动光标），一律改用 AppleScript |
| AppleScript `key code`（带 `tell process "phpstorm"`） | 方向键/Cmd+A/Cmd+S 有效；**⌃⌥F11、⌃⌥⇧F11、Cmd+Shift+A 无效** |

结论：GUI 会话解决的是**截图与元素级点击**；**键盘注入的可靠性仍然不足**，
所以所有「动作入口」必须走菜单/查找操作，键位只作第一尝试并必须验证结果。

### 11.2 本轮验证到的可复现路径

1. **GUI 安装插件（成功）**：
   `帮助 > 查找操作…` → 粘贴 `从磁盘安装插件` → `Enter` → 文件对话框
   → `Cmd+Shift+G` → 粘贴 zip 绝对路径 → `Enter` → `Enter`
   → 「第三方插件声明」按 `Enter`（默认按钮=接受）→「PhpStorm 和插件更新」按 `Enter`（重启）
   → 重启后插件出现在 `plugins/jetbrains-plugin-favorites`（注意：**不是** `plugins/favorites`）。
   逐步截图见 `evidence/<run>/INSTALL-01/gui-aux/step-01..NN-*.png`。
2. **添加行收藏（成功，但行号有风险）**：
   元素级点击聚焦编辑器 → `Cmd+Home` + `Down×(N-1)` 定位（用状态栏 `行:列` 校验）
   → 查找操作 `添加收藏` → 作用域选择弹窗 `Enter` → 成功提示 `Enter` → 徽标 `(N)` +1、`Cmd+S` 后 XML 出现对应 `lineNumber`。
3. **删除收藏**：同一入口（切换语义），徽标 -1。

### 11.3 仍然失败/未完成的点（必须记录，不要当 PASS）

- **键入竞态（曾写脏 a.php）**：查找操作弹窗没拿到焦点时，粘贴的「添加收藏」会落进编辑器正文，
  回车还会插入换行。本轮 a.php 被写脏一次（`class AService` 后出现「添加收藏」与断行），
  已用磁盘还原 + 重启 IDE 复原。**修复方向**：`os_paste_text` 前必须验证「弹窗窗口存在且为最前窗口」，
  并在用例结束时比对文件 sha256，异常即失败重跑。
- **行号断言漂移**：BM-01 的「徽标 +1」通过，但 XML 里落到的行是 0 基 8 而不是 4 ——
  就是上面键入竞态导致光标/内容被扰动。行号断言必须先保证文档未被修改。
- **`peekaboo press` 依然无效**：不要再依赖它。

### 11.4 环境侧结论

- GUI 安装的插件目录名是 **`jetbrains-plugin-favorites`**（zip 顶层目录名），
  文件系统兜底装的是 `favorites`；断言/清理都要两者都认（`lib/env.sh` 的 `ide_plugin_dir()`）。
- 磁盘安装的插件每次启动会弹「无法更新插件：无法确定 Favorites 的安装来源」——属预期（非 Marketplace 安装）。

---

## 12. 右键菜单 / 添加收藏弹窗截图（capture_menus.sh，2026-12-02 新增）

本套件原本只做「断言」，没有「拍给人看」的界面截图。`capture_menus.sh` 补这一块：
把插件的各处右键菜单、添加收藏的两个弹窗、设置页、工具窗口逐个动作 → 截图 → 关闭菜单，
产出固定文件名的一组 PNG + 清单，用来人工回看界面长什么样。

### 12.1 用法（仍在 GUI 会话执行，不能由 SSH 直接跑）

```bash
ssh gs-mac && cd ~/favorites-e2e/tests/Peekaboo
bash capture_menus.sh                    # 全部步骤（自动投递到 GUI 会话 Terminal 并等待）
bash capture_menus.sh --only 03,04       # 只跑指定步骤（03 含 03b 子菜单、04 含 04b）
bash capture_menus.sh --no-wait          # 投递后立刻返回
bash capture_menus.sh --close-terminal   # 关掉本脚本开过的 Terminal 窗口（按窗口名 capture-menus 匹配）
bash capture_menus.sh --hide-off         # 「关闭隐藏原生书签界面」模式：切开关 → 截 4 张 → 恢复开关（见 12.4）
```

产物：`~/favorites-e2e/screenshots/menus-<ts>/{01..10}.png` + `steps.tsv`；
日志/退出码/完成标记是 `~/favorites-e2e/capture-menus-<ts>.{log,rc,done}`。

步骤与文件（编号=文件名前缀）：

| 编号 | 内容 |
|---|---|
| 01 | 编辑器正文右键 |
| 02 | 行号区（gutter）右键 |
| 03 / 03b | 编辑器标签页右键 / 展开「收藏 >」子菜单 |
| 04 / 04b | Project 工具窗口文件右键 / 展开「收藏 >」子菜单 |
| 05 | 底部导航栏（面包屑）右键 |
| 06 | Favorites 树里收藏行条目右键 |
| 07 | 「添加收藏」的「作用域+分组」弹窗（截完 Esc，不真的添加） |
| 08 | 「添加助记收藏」的「选择助记符（项目收藏）」对话框（截完 Esc） |
| 09 | 设置 → 工具 → Favorites 设置页 |
| 10 | Favorites 工具窗口整体 |
| 15 | 主菜单「编辑」（2026-12-03 新增：检验编辑菜单里的原生「书签」组是否按开关隐藏/恢复） |

> 菜单项文字不进 AX 树（见 12.2），`02/03/04/11/12/13/15` 会额外跑 macOS Vision OCR，
> 把截图文字落到 `<png>.ocr.txt`，并在 `steps.tsv` 里记 `ocr=has书签` / `ocr=no书签`，作为机读判据。

### 12.2 本轮实测踩到的坑（脚本里已处理）

1. **必须在 GUI 会话的 Terminal 里跑**：SSH 进程没有 Screen Recording，`screencapture -x` 只得到壁纸；
   同样命令放进 Terminal 后 `peekaboo permissions status --no-remote` 三项全 Granted。
   脚本默认「自我投递」：生成 `.command` → `open -a Terminal` → 轮询 done 文件。
2. **右键菜单文字不进 AX 树**：`peekaboo see --app PhpStorm` 只给主窗口，菜单是独立无标题窗口
   （`--window-index 1/2` 也拿不到元素）。所以：
   - 菜单本身用 `screencapture -x` 全屏截（包含菜单窗口）；
   - 子菜单只能「先截图量出「收藏 >」行的像素位置 → `peekaboo move` hover → 再截」。
     实测偏移（相对右键锚点）：标签页 `58,560`（锚点 812,108 → 870,668）；项目视图 `116,777`（380,193 → 496,970）。
3. **截图要等菜单动画画完**：右键后 0.5s/0.9s 截到过「行高偏小、位置偏高」的中间态，
   `PK_SNAP_DELAY` 默认已改成 **2.0s**。
4. **左侧工具窗口按钮是切换语义**：对已打开的 Favorites 再点一次会关掉它，
   所以脚本先按 AX（`项目收藏` / `项目结构树`）判断是否已可见，可见就不点。
5. **设置页两个坑**：① `Cmd+,` 偶尔注入丢失（整轮跑时实测丢过一次），脚本最多补发 3 次；
   ② 类别树会滚动，`工具` 在 788 / 488 / 433 都出现过，固定坐标会点到「任务 / 共享索引」。
   脚本改成「按窗口标题挑设置窗口 → 设置搜索框输入 `Favorites` → 点结果节点」，失败才退固定坐标。
6. **收藏树的「收藏节点」是行条目**：直接右键文件节点 a.php 只有
   `添加收藏 / 跳转 / 新建列表 / 项目视图操作`；要先展开文件节点、右键 `1: <?php` 这条行条目，
   才是 跳转 / 重命名别名… / 设置助记符 / 移动到列表 > / 删除收藏 的完整菜单。

### 12.3 本轮结论（详见 `evidence/menus-20261202T123000Z/manifest.md`）

- ✅ 标签页、项目视图的「收藏 >」都在菜单置底，子菜单只有「添加收藏」「添加助记收藏」（无旧项）；
  行号区右键有一级「添加收藏（F3）」「添加助记收藏（⇧F3）」。
- ⚠️ **编辑器正文右键在「隐藏原生书签界面」= 开时没有任何收藏入口**（既无「收藏 >」，也无一级两项）：
  原生书签右键组被整组隐藏，而两条委托项正挂在该组里。行号区不受影响。
- ❌ **底部导航栏右键没有「收藏 >」**：`plugin.xml` 已挂到 `NavbarPopupMenu`，
  但 `FavoritesActionGroup.update()` 要求「编辑器上下文或选中文件集合非空」，
  2026.3 导航栏 popup 里两者都解析不到 → 整组隐藏。

### 12.4 `--hide-off` 模式：关闭「隐藏 PhpStorm 原生书签界面」后的右键菜单（2026-12-03 新增）

上一轮（12.3）拍的是「隐藏 = 开」的状态。用户提出：关掉隐藏之后，原生书签组应该和插件项同时出现。
`capture_menus.sh` 因此增加了 `--hide-off` 模式：**先把开关归一成勾选 → 取消勾选并应用 → 截 4 张 → 勾回去**。

```bash
bash capture_menus.sh --hide-off                 # H0 → H1 → 11 → 12/12b → 13/13b → H2（约 3 分钟）
bash capture_menus.sh --hide-off --only H1,11    # 单步重试
bash capture_menus.sh --hide-off --close-terminal
```

产物落在 `~/favorites-e2e/screenshots/menus-hideoff-<ts>/`（日志/rc/done 用 `capture-menus-hideoff-<ts>.*`）：

| 编号 | 内容 |
|---|---|
| 09a | 设置页，开关**已勾选**（基线） |
| 09b | 设置页，开关**已取消勾选**并「应用(A)」 |
| 11 / 11b | **行号区（gutter）右键** / 有子菜单时展开 |
| 12 / 12b | 项目视图 a.php 右键 / 展开「收藏（Favorites） >」 |
| 13 / 13b | 编辑器标签页右键 / 展开「收藏（Favorites） >」 |
| 14 | 设置页，开关**恢复勾选**（默认） |

**实测结论（详见 `evidence/menus-hideoff-20261203T015200Z/manifest.md`）**：

- ✅ **项目视图 / 编辑器标签页**：原生「书签 >」与插件「收藏（Favorites） >」**同屏**；
  子菜单仍只有「添加收藏（Favorites）」「添加助记收藏（Favorites）」两项。
- ⚠️ **行号区（gutter）关掉隐藏后仍然没有原生书签组**：
  与「隐藏 = 开」逐项一致，唯一差别是插件两项多了「（Favorites）」后缀。
  原因不是开关没生效 —— PhpStorm 2026.3 的 `EditorGutterPopupMenu` 组定义里根本没有书签组
  （只有 自动换行 / 配置自动换行 / ToggleFocusMode / 外观 >，见 `lib/intellij.platform.ide.impl.jar`
  的 `idea/PlatformActions.xml`），行号区唯一的书签入口就是原生 `ToggleBookmark`（F3）与
  `ToggleBookmarkWithMnemonic`（⇧F3），而这两个动作被插件**无条件** `replaceAction` 接管。
  所以「关闭隐藏 → 原生书签组重新出现」在行号区不成立，需要产品侧决定是否拆开接管。
- ℹ️ 附带发现：「隐藏 = 开」时**原生「书签 >」其实并没有被隐藏**（项目视图/标签页里一直在，
  见 `evidence/menus-20261202T123000Z/04-project-view-context-menu.png`），
  说明 1.8.x 的隐藏并不彻底（只隐藏了书签工具窗口与部分残余动作/组）。
- 开关两侧的判定**不能只看 AX 复选框**：必须同时看
  `options/favorites.settings.xml` 里 `hideNativeBookmarks`（勾选时 IDEA 会删掉该 option）。
  H0/H2 都要求 AX 与设置文件同时等于目标值才记 ok。

**--hide-off 模式踩到的坑（脚本已处理）**：

1. **设置窗口「AX 里看不见」≠ 没打开**：Swing 的 AX 只暴露有焦点的窗口。设置窗弹出但没拿到焦点时
   `peekaboo see --window-index 0..4` 找不到它 → 脚本继续发 `Cmd+,`，而右键锚点已经落在设置窗上，
   截出来的是设置页（本轮首跑就中过一次，三张图作废重拍）。
   现在：System Events 按窗口名找设置窗 → 点标题栏给焦点 → 再抓 AX；右键前后各截一次锚点小区域
   （`screencapture -R`），区域没变化就判「菜单没弹出」并重试一次。
2. **设置窗没焦点时 Esc 关不掉**（Esc 落到主窗口），必须先点标题栏再 Esc。
3. **`Cmd+,` 不可靠**（IDE 在前台但键盘焦点在 Terminal 时连发 3 次都打空）：
   改用菜单栏 `PhpStorm > 设置…`（先点开菜单 → 等展开 → 再点菜单项），稳定。
4. **只回读 AX 复选框会假成功**：「应用(A)」被点歪时复选框仍是目标值、但设置没落盘；
   复核用的 `see_settings_window` 失败时 `SETTINGS_SEE` 还指向旧快照。
   现在以设置文件为准（最多等 8s）。
5. **同一台机器可能有别的会话在做 GUI 自动化**（本轮遇到 `capture_mnemonic.sh` + `mnemonic-scratch1..4`）：
   会抢焦点、挪光标、弹出对话框。脚本每次动作前 `ensure_no_settings`（清设置窗 + 多余窗口），
   并重新取 AX；行号区锚点会因此漂移（实测 800,335 → 800,364 → 800,379，都仍在行号列内）。

### 12.5 「添加助记收藏」完整流程 + 跳转（capture_mnemonic.sh，2026-12-03 新增）

`capture_menus.sh` 只负责「拍界面」，不验证功能。`capture_mnemonic.sh` 把「添加助记收藏」当成一个
完整功能跑一遍并逐步截图：**添加 → 落盘 → 行号区图标 → 工具窗口条目 → 跳转（回到目标行）**，
产物是固定文件名的 20~33 一组 PNG + `28-xml-mnemonic.txt`。

```bash
bash capture_mnemonic.sh                     # 20→33 整轮（约 3~5 分钟）
bash capture_mnemonic.sh --only 24,25,26     # 单步重试
bash capture_mnemonic.sh --reset             # 删掉本流程加的助记收藏（复位后整轮可重跑）
bash capture_mnemonic.sh --close-terminal    # 关掉窗口名含 capture-mnemonic 的 Terminal
```

产物：`~/favorites-e2e/screenshots/mnemonic-<ts>/{20..33}*.png` + `28-xml-mnemonic.txt` + `steps.tsv`；
日志/rc/done 为 `~/favorites-e2e/capture-mnemonic-<ts>.*`。
本轮证据：[`evidence/mnemonic-20261203T023729Z/manifest.md`](evidence/mnemonic-20261203T023729Z/manifest.md)
（16 步 16 PASS，退出码 0）。

**结论（与「书签跳转」对照）**：

- ✅ **行号区图标单击可跳转**：第 30 行 → 点第 12 行行号区的 `[6]` 图标 (795,409) → 状态栏 `12:1`。
  与原生书签一致（`BookmarkGutterHelper` 的 `LineMarkerInfo` 点击回调直接 `navigateToBookmark`）。
- ✅ **`Ctrl+6` 可跳转**：第 30 行 → `Ctrl+6`（AppleScript `key code 22 + control`）→ `12:1`。
  插件用 `replaceAction` 接管了原生 `GotoBookmark6`（保留原生键位），本轮**两轮都是第一次就命中**，
  README 11.3 里「合成键位不可靠」的问题在 `Ctrl+6` 上没有复现。插件自带的 `Ctrl+Alt+6` 因此没有用上。
- ✅ **跨文件跳回**：项目树双击 `sub/b.php` → `Ctrl+6` → 切回 `a.php` 且状态栏 `12:1`。
- ✅ XML 断言：`entry key=6` / `filePath=a.php` / `lineNumber=11`（0 基）/ `type=LINE` / 项目级
  `.idea/favorites.xml`（scope=项目）。

**本轮踩到、脚本已处理的坑**：

1. **XML 不是实时落盘**：插件 `saveAll` 只更新内存 `PersistentStateComponent`，`.idea/favorites.xml`
   要等 IDE **设置对话框点「确定」（saveSettings）或退出**才写。加完 30s 内读 XML 会读不到。
   脚本第 28 步先 `flush_persistence`（打开设置 → AX 找「确定」→ 坐标点击 → 校验窗口关闭）再断言，
   flush 后 1~2 秒即可见。
2. **助记符对话框的「确定」AX `enabled` 读不到**（点 6 前后都是 `enabled=none`）：
   改用「6 高亮 + 确定由灰变蓝」截图 + 最终 XML 断言，不依赖该字段。
3. **行高不均匀**（有 inlay hint「1 个用法」）：固定行高估算会在 11/13 行之间来回跳。
   改成「点两个点读真实行号 → 拟合行高 → 按目标行点击 → 用实际落点重新锚定」，
   失败退回纯键盘 `Cmd+Home + Down×N`（只移动光标，不写文件；**不要用查找操作兜底**，
   弹窗失焦时回车会写进正文）。
4. **作用域弹窗的默认高亮是「B」而不是「收藏」**（本机上次用过的列表）：
   直接 Enter 会落到 `项目收藏/B`（XML `listName=B`）。不算失败（scope 仍是项目），
   但强断言不能写死 `listName=收藏`。
5. **并发干扰**：另一会话同时跑 `capture_menus.sh` 会开/关设置窗并反复发 Esc，
   把作用域弹窗的 Enter 抢走、把助记符对话框 Esc 掉。脚本每步前检测 `capture-menus` 进程并等待，
   以及把残留设置窗抬到最前再 Esc；最终整轮是在对方退出后跑完的。

---

## 13. 原生书签菜单隐藏修复真机验证（1.8.8，2026-12-03）

1.8.7 的「隐藏 PhpStorm 原生书签界面」在 PhpStorm 2026.3 失效：项目视图/标签页右键仍出现原生「书签 ▸」。
1.8.8 改成「包装组 + 包装动作」机制后，在 gs-mac 真机重跑「隐藏=开 / 隐藏=关 / 来回切」：

```bash
# 隐藏 = 开（默认）：行号区 / 标签页 / 项目视图 / 编辑菜单
bash capture_menus.sh --only 02,03,04,15
# 隐藏 = 关：H0 归一勾选 → H1 取消勾选 → 行号区/项目视图/标签页/编辑菜单 → H2 恢复勾选
bash capture_menus.sh --hide-off --only H0,H1,11,12,13,15,H2
# 幂等复查：H2（又勾回去）之后重拍项目视图右键
bash capture_menus.sh --only 04
```

判定要点（证据与逐图断言：
[evidence/hide-native-1.8.8-20261203T124900Z/manifest.md](evidence/hide-native-1.8.8-20261203T124900Z/manifest.md)）：

| 设置 | 位置 | 期望 | 结果 |
|---|---|---|---|
| ☑ 开 | 项目视图右键 / 标签页右键 | 菜单里没有原生「书签 ▸」；插件「收藏 ▸」仍在 | ✅ |
| ☑ 开 | 行号区右键 | **保留**「添加收藏 F3」「添加助记收藏 ⇧F3」；原生残项（添加书签/编辑书签）不出现 | ✅ |
| ☑ 开 | 主菜单「编辑」 | 没有「书签」组 | ✅ |
| ☐ 关 | 项目视图右键 / 标签页右键 | 原生「书签 ▸」与「收藏（Favorites） ▸」同屏 | ✅ |
| ☐ 关 | 主菜单「编辑」 | 「书签 ▸」恢复出现 | ✅ |
| ☑→☐→☑ | 项目视图右键 | 来回切不重启，先出现再消失（幂等） | ✅ |

本轮的坑（脚本 / manifest 已记录）：

1. **行号区的原生书签组不能整组隐藏**：`popup@BookmarkContextMenu` 是挂在 `EditorGutterPopupMenu` 上的
   内联组，组内就是接管的 `ToggleBookmark`/`ToggleBookmarkWithMnemonic`（添加收藏 F3 / 添加助记收藏 ⇧F3）。
   首版整组包装后实测行号区菜单只剩 `自动换行/外观…`，两个插件入口消失；改成只包装组内原生残项动作。
2. **菜单文字只能靠 OCR**：右键菜单是独立 NSMenu，文字不进 AX 树；`lib/ocr.swift`（Vision）把截图文字
   落成 `<png>.ocr.txt`，`steps.tsv` 记 `ocr=has书签/ocr=no书签`。
3. **hover 展开子菜单在 2026.3 不稳定**：`peekaboo move` 注入到 NSMenu 上常常只移动光标、Swing 子菜单不弹，
   `12b/13b` 本轮未展开（不纳入 PASS 判据）；主菜单截图已包含需要判定的两行。
4. 修复前对照见 `evidence/hide-native-1.8.8-20261203T124900Z/before/`
  （1.8.7 隐藏=开 的项目视图右键，菜单里仍有「书签 >」）。

## 14. 1.8.9 行号区验收（capture_menus.sh --gutter189，2026-12-03）

1.8.9 的行为变化：去掉对原生 `ToggleBookmark`（F3）/ `ToggleBookmarkWithMnemonic`（⇧F3）的接管，
行号区恢复原生书签项；插件入口改为行号区子菜单 **「收藏（收藏插件） ▸」**。本轮用
`capture_menus.sh` 新增的 `--gutter189` 模式做真机验收。

### 14.1 用法（仍在 GUI 会话执行）

```bash
ssh gs-mac && cd ~/favorites-e2e/tests/Peekaboo
bash capture_menus.sh --gutter189 --hover 100,10          # 全流程（G0 → 40/40b → G1 → 41/41b → G2 → 50/51）
bash capture_menus.sh --gutter189 --hover 100,10 --only 40,40b
bash capture_menus.sh --gutter189 --close-terminal        # 关窗口名含 capture-menus-gutter189 的 Terminal
PK_MENUS_TS=20261203T132600Z bash capture_menus.sh --gutter189 --only 51   # 固定 run-id 补单步
```

产物：`~/favorites-e2e/screenshots/gutter-189-<ts>/{steps.tsv,*.png,*.ocr.txt}`；
日志/rc/done：`~/favorites-e2e/capture-menus-gutter189-<ts>.{log,rc,done}`。

| 编号 | 内容 | 固定文件名 |
|---|---|---|
| G0 | 开关归一成「勾选（默认）」 | `09a-settings-hide-on.png` |
| 40 | 隐藏=开 行号区右键 | `gutter-189-hide-on.png` (+OCR) |
| 40b | 隐藏=开 展开「收藏（收藏插件） ▸」 | `gutter-189-submenu-hide-on.png` |
| G1 | 切到「隐藏原生书签界面 = 关闭」 | `09b-settings-hide-off.png` |
| 41 | 隐藏=关 行号区右键 | `gutter-189-hide-off.png` (+OCR) |
| 41b | 隐藏=关 展开子菜单 | `gutter-189-submenu-hide-off.png` |
| G2 | 恢复「勾选」 | `gutter-189-settings-restored.png` |
| 50 / 51 / 52 | 查找操作「添加收藏」回归 / 行号区竖条 / 带成功提示框的添加回归 | `50*`、`51-gutter-band.png`、`52*` |

### 14.2 本轮结果（run-id `20261203T132600Z`，证据见
[`evidence/gutter-189-20261203T132600Z/manifest.md`](evidence/gutter-189-20261203T132600Z/manifest.md)）

- 40（隐藏=开）：`native=no plugin=has submenu=no` —— 菜单只有「收藏（收藏插件） ▸」+ 自动换行/配置自动换行/外观/代码笔记项，
  **没有任何原生书签项**
- 40b：`submenu=has` —— 子菜单「添加收藏 ⌃⌥F11」「添加助记收藏 ⌃⌥⇧F11」
- 41（隐藏=关）：`native=has plugin=has` —— 原生「添加书签 F3」「添加助记书签… ⇧F3」与「收藏（收藏插件） ▸」同屏
- 41b：`submenu=has` —— 子菜单两项带「（Favorites）」后缀，原生项仍在
- G2：`AX=1 xml=1`（设置恢复勾选，`favorites.settings.xml` 删除 `hideNativeBookmarks` option）
- 50/52：查找操作「添加收藏」→ 作用域弹窗确认 → 徽标 +1、提示框「添加收藏成功 / 已添加收藏（行 22）到「项目收藏/B」」、
  行号区第 22 行书签图标（`52*` 两张）；`favorites.xml` 落盘后 `lineNumber=21`（0 基）
- 「添加助记收藏」用 [`capture_mnemonic.sh`](capture_mnemonic.sh) 复核：16/16 PASS
  （工具窗口 `[6] 12:` 条目、行号区 `[6]` 图标、`Ctrl+6` 与点击图标跳转）

### 14.3 本轮踩到的坑（脚本已处理）

1. **`capture_menus.sh` 原先没有 source `lib/ide.sh`**：`ide_goto_line` / `ide_toggle_bookmark_findaction`
   在 step 50 里会报 command not found（现已补 source）。
2. **子菜单展开判定不能只看 OCR**：首版只 grep「添加助记收藏」，Vision 偶发漏掉弹窗里的短行 →
   误判未展开、3 次重试全失败（而截图里子菜单明明开着）。现在改双判据：OCR 命中两个子项
   （`submenu=has`）**或**「菜单右侧区域」右键后像素 diff 变化（`verify=region`）。
3. **hover 偏移**：2026.3 / 1920×1080 下实测相对行号区右键锚点 `dx=100,dy=10`（锚点 800,379 → 900,389）；
   未配置 `--hover` 时回退键盘 `Down → Right` 展开。
4. **Terminal 窗口 tag**：gutter189 模式的启动器名是 `capture-menus-gutter189-<ts>.command`，
   `--close-terminal` 按 `capture-menus-gutter189` 匹配；AppleScript 边遍历边关会漏窗口，需要重复调用
   （本轮连调 3 次才全部关掉）。
5. **提示框会被「整链确认」自动回车关掉**：`lib/ide.sh` 的 `ide_toggle_bookmark_findaction` 会用
   `os_confirm_popup_enter` 连续确认，于是「添加收藏成功」信息框一闪而过、截图里看不到。
   新增 step 52 单独把信息框留在画面上截图（`52-add-anonymous-success-dialog.png`）后再回车关闭。
6. **空白行不会有 gutter 图标**：行收藏落在空白行时没有 PSI 叶子，`LineMarkerProvider` 不会画图标
   （1.8.9 实测：定位漂到第 20 行空白行时徽标 +1、XML 也有记录，但行号区没有图标）；
   回归用例定位到第 22 行代码行，图标正常出现。
7. **误设断点**：早期点击行号区跳转时误命中行号列，给 `a.php:12` 设了一个 PHP 行断点（行号区出现红色标记），
   已从 `workspace.xml` 清掉；后续跑 `31` 步时注意点图标而不是行号列。

