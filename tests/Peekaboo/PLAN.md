# Favorites 插件 PhpStorm 2026.3 GUI 端到端测试计划（Peekaboo 驱动）

- 文档版本：v1.0（2026-12-02）
- 被测对象：本仓库插件 Favorites（当前代码版本 1.8.6，测试目标版本 1.8.7 = 1.8.6 + 263 兼容性修复）
- 目标机：gs-mac（macOS 15.3.1 arm64，主机名 aodeMac-mini.local，SSH 别名 gs-mac）
- 目标 IDE：PhpStorm 2026.3.0.1，build PS-263.7307.352，`dataDirectoryName=PhpStorm2026.3`
- 驱动工具：Peekaboo CLI（npm 包 `@steipete/peekaboo`，4.9.10）
- 读者：code 角色（按本计划落地脚本并执行）；manage/tester 角色（按本计划验收）

> 本文件只描述计划，不含脚本实现。脚本、README、evidence 由 code 角色后续产出，目录约定见第 4 节。

---

## 1. 目标、范围、非目标

### 1.1 目标

1. 在 gs-mac 的真实 PhpStorm 2026.3（build 263）中，用「Install Plugin from Disk」安装本插件并验证其可加载、可启用、无异常。
2. 用 Peekaboo 驱动真实 GUI（菜单、快捷键、右键菜单、拖拽、对话框、工具窗口），并以可机读证据（`.idea/favorites.xml`、`favorites.global.xml`、`favorites.shared.xml`、`favorites.shared.refs.xml`、`favorites.rules.xml`、`idea.log`、`peekaboo see --json`）做断言，截图仅作辅助。
3. 重点覆盖 1.8.6 新增的「收藏列表/分组同级拖动排序」，包括允许路径、拒绝路径、默认列表恒第一、来源项目只读、过滤态禁用、重启后保持。
4. 产出一套可重复执行、幂等、可脱离本次会话复跑的自动化脚本架构与证据目录规范，供后续版本回归。

### 1.2 范围

覆盖以下功能域（与第 3 节用例编号一一对应）：

- 环境与兼容性（ENV）：目标机基线、`untilBuild` 263 兼容修复、Peekaboo 权限与 GUI 会话可用性。
- 安装与启动（INSTALL）：磁盘安装、重启、插件列表状态、工具窗口存在性、`idea.log` 清洁度。
- 基础行收藏（BM）：F11 切换、助记符弹窗、gutter 图标、`Ctrl+0-9` / `Ctrl+Alt+A-Z` 跳转、`Ctrl/⌘+点击`。
- 收藏工具窗口（TREE）：四根节点与计数、过滤、排序、展开折叠、刷新、Enter 跳转、F2 重命名别名、Del 删除。
- 文件/文件夹收藏（FILE）：项目视图右键入口、多选批量、作用域+分组弹窗记忆、弹窗内分组管理、编辑器右键菜单形态。
- 列表与分组（LIST）：新建顶级/子分组、重命名、级联删除并入默认列表、移动到列表与跨作用域、默认列表保护。
- 拖动排序（DRAG）：1.8.6 全部语义。
- 共享收藏（SHARED）：配置来源项目、只读镜像、自己集合可写、复制 vs 移动、跨进程刷新。
- 规则匹配（RULE）：正则规则全流程、状态徽标、启停、测试按钮、全刷新/单刷新、持久化；SQL/SSH 按环境标注。
- 原生书签导入（IMPORT）：导入、增量去重、宏路径修复、首次引导。
- 原生界面隐藏开关（HIDE）：两种设置下的菜单名后缀、原生工具窗口显隐、快捷键归属、查找操作可见性。
- 快速访问与设置（QUICK/SET）：`Shift+F11`、`Ctrl+Alt+Shift+B`、`Tools → Favorites` 设置页与「重置导入提示」。
- 持久化与稳定性（PERSIST）：重启后数据与顺序保持、日志无异常、性能（P2）、多项目隔离（P2）。

### 1.3 非目标

1. 不做浏览器 e2e（本插件无 Web 界面；PhpStorm 是桌面 GUI，只能用桌面自动化）。
2. 不替代单元测试：`src/test` 下的 Kotlin 单测仍由 `bash bin/build.sh --test` 负责，本计划只做端到端。
3. 不验证 JetBrains Marketplace 上架流程、签名、插件仓库元数据。
4. 不做真实数据库/真实 SSH 主机的业务正确性验证（SQL/SSH 规则仅在环境满足时冒烟，否则记为跳过，见 RULE-07/08）。
5. 不覆盖 Windows/Linux 版 PhpStorm、不覆盖旧版本 IDE（233~262 仅作为「不再验证」的历史基线）。
6. 不改仓库功能代码（唯一例外：第 2.2 节的前置兼容性修复，由 code 角色打包前完成；测试脚本只校验不修改）。
7. 不做多显示器、多 Space、远程桌面分辨率变更等环境组合测试。

### 1.4 执行顺序与门禁

| 阶段 | 内容 | 门禁（不满足则停止进入下一阶段） |
|---|---|---|
| 阶段 0：环境自检 | ENV-01 ~ ENV-04 | 环境基线可打印；插件 1.8.7 zip 打包成功；AX 权限可用；IDE 能启动并在 `window list` 中可见主窗口 |
| 阶段 1：P0 冒烟 | 全部 P0 用例（28 条） | P0 全绿（允许 0 失败、0 阻塞；D 类跳过不计） |
| 阶段 2：P1 核心功能 | 全部 P1 用例（38 条） | P1 关键路径（安装、行收藏、工具窗口、拖动排序、列表分组、共享配置、规则正则、隐藏开关）全绿；非关键路径失败需有证据与原因 |
| 阶段 3：P2 边界/环境依赖 | 全部 P2 用例（13 条） | 能跑的必须跑完并留证；环境不满足的必须有「跳过理由 + 探测命令输出」 |

执行原则：

- 串行执行，禁止并行（GUI 抢焦点会导致 `see`/`click` 命中错误窗口）。全流程持 `flock` 锁。
- 每个用例开始前做一次环境复位（见 4.4），结束后无论成败都落证据。
- 任一步骤失败立即停止该用例（不继续后续步骤产生「假失败」），保留现场并进入下一条用例。
- 阶段之间允许「打补丁重跑单例」，但不允许跳过失败用例直接宣布通过。

---

## 2. 环境与前置条件

### 2.1 目标机基线（已实测，2026-12-02）

| 项 | 实测值 | 采集方式 |
|---|---|---|
| 操作系统 | macOS 15.3.1（build 24D70 系列，未细采） | `sw_vers -productVersion` |
| 架构 | arm64 | `uname -m` |
| 主机名 | aodeMac-mini.local | `hostname` |
| 登录用户 / 控制台用户 | ao / ao（GUI 会话已登录） | `whoami`、`stat -f%Su /dev/console` |
| 显示器 | 1920 x 1080 @ 60Hz | `system_profiler SPDisplaysDataType` |
| 防休眠 | displaysleep=0（由 RustDesk/UURemote 阻止息屏） | `pmset -g` |
| Node | v22.21.1（`/usr/local/node-v22.21.1`） | `node -v` |
| npm | 10.9.4，global prefix `/usr/local/node-v22.21.1` | `npm -v`、`npm prefix -g` |
| python3 | 3.9.6（可用，用于 XML/JSON 断言） | `python3 -V` |
| PhpStorm | 2026.3.0.1，build 263.7307.352 | `product-info.json` |
| IDE 配置目录 | `~/Library/Application Support/JetBrains/PhpStorm2026.3` | 目录探测 |
| IDE 日志 | `~/Library/Logs/JetBrains/PhpStorm2026.3/idea.log` | 目录探测 |
| 插件安装目录 | `~/Library/Application Support/JetBrains/PhpStorm2026.3/plugins/`（当前**不存在**，说明尚未装过插件） | 目录探测 |
| 当前 IDE 进程 | 未运行（测试前需自行启动） | `pgrep -fl PhpStorm` |
| Peekaboo | 4.9.10，`/usr/local/node-v22.21.1/bin/peekaboo` | `peekaboo --version` |
| Peekaboo 权限 | Screen Recording=**未授予**；Accessibility=已授予；Event Synthesizing=已授予（source=bridge，onDemand daemon） | `peekaboo permissions status --json` |
| 截图能力 | `screencapture -x` 可用（实测产出 4.4MB PNG）；`peekaboo see` **不带截图**可用（实测 AX 树 167 元素），**带截图**当前失败（`WINDOW_NOT_FOUND` / SR 未授予） | 实测 |

关键推论（写脚本前必须知道）：

1. **默认非交互 PATH 里没有 peekaboo**：`peekaboo` 的符号链接在 `/usr/local/node-v22.21.1/bin`，而该目录不在默认 PATH（`/usr/bin:/bin:/usr/sbin:/sbin`）。所有脚本第一行必须：
   `export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin`
   并在 `env_check.sh` 中 `command -v peekaboo` 断言，缺失直接 fail（不是静默跳过）。
2. **当前只有 AX 树可用，像素截图不可用**：因此断言体系必须以 AX 元素 + XML + 日志为主，截图仅作辅助证据；截图取不到时用 `screencapture -x` 兜底（已验证可用，但它是整屏截图，不含元素标注）。
3. SSH 会话在 `Background` launchctl 域（`launchctl managername` 返回 `Background`），TCC 授权对象是按可执行文件归属的；给 `peekaboo` daemon 补 Screen Recording 需要针对其宿主进程操作（见 2.3 与第 5 节风险 R1）。

### 2.2 兼容性前置修复（**打包前必须完成**，否则插件装不上/装上也禁用）

现状：`build.gradle.kts` 中 `patchPluginXml { untilBuild.set("262.*") }`，而目标 IDE 是 build **263**；`version = "1.8.6"`；`plugin.xml` 的 `<version>1.8.6</version>` 与 `distributions/jetbrains-plugin-favorites-1.8.6.zip` 均为 1.8.6。直接安装 1.8.6 会被平台判定不兼容（「Plugin is not compatible with this IDE」或加载后被禁用）。

必须做的修改（只这三处，改完立即打包，不再改功能代码）：

1. `build.gradle.kts`：`untilBuild.set("263.*")`（`sinceBuild` 保持 `233`）。
2. `build.gradle.kts`：`version = "1.8.7"`。
3. `src/main/resources/META-INF/plugin.xml`：`<version>1.8.7</version>`。

打包与校验（在构建机 / 本容器内执行，产物再传到 gs-mac）：

```bash
bash bin/build.sh --clean            # 产出 build/distributions/ 并同步 distributions/
unzip -p distributions/jetbrains-plugin-favorites-1.8.7.zip META-INF/plugin.xml \
  | grep -E "idea-version|<version>"
# 期望：<version>1.8.7</version> 与 since-build="233" until-build="263.*"
shasum -a 256 distributions/jetbrains-plugin-favorites-1.8.7.zip
```

判定：`until-build` 不含 `263` 一律视为**阻塞**（安装用例全部无法执行），必须先修复再进入阶段 1。

### 2.3 Peekaboo 安装与权限（三项）

安装状态（已就绪，无需重装）：`@steipete/peekaboo@4.9.10` 已全局安装，二进制 `/usr/local/node-v22.21.1/bin/peekaboo`。

若需重装/升级（仅当 `peekaboo --version` 不符时）：

```bash
export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:$PATH
npm ls -g --depth=0 | grep peekaboo
npm i -g @steipete/peekaboo@4.9.10        # 用户 ao 对 global prefix 有写权限（实测）
peekaboo --version                        # 期望 Peekaboo 4.9.10
```

三项权限的处置策略：

| 权限 | 现状 | 是否阻塞 | 处置 |
|---|---|---|---|
| Accessibility（必需） | 已授予 | 否 | 不动。若探测为未授予：`peekaboo permissions request accessibility`，然后**需要人工**在「系统设置 → 隐私与安全性 → 辅助功能」勾选宿主进程，脚本标记 SHELL-BLOCKED 并通知人工 |
| Event Synthesizing（可选，合成键鼠需要） | 已授予 | 否 | 不动。未授予时 `press`/`type`/`click` 会拒绝，需 `peekaboo permissions request event-synthesizing` + 人工勾选 |
| Screen Recording（必需，仅影响像素截图） | **未授予** | 不阻塞主流程，阻塞「截图类证据」 | 见下方降级方案 |

Screen Recording 降级方案（脚本默认走 A，B 作为可选增强）：

- 方案 A（默认，零人工）：所有观察用 `peekaboo see --app PhpStorm --tree --no-screenshot --json`；需要图片证据时用 `screencapture -x <path>`（已实测可用，整屏 PNG）。断言一律不依赖像素。
- 方案 B（需人工一次）：给 Peekaboo daemon 的宿主进程授权 Screen Recording。步骤 = 在 GUI 会话里打开「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」，添加/勾选宿主（`peekaboo` daemon 二进制或其父进程），然后重启 daemon（`peekaboo daemon stop` 或杀掉 pid 后下次调用自动起）。**授权动作属人工操作**，脚本只能检测与提示，不能代替。授权后再跑 `peekaboo permissions status --json` 确认 `Screen Recording.isGranted=true`，随后 B 类用例（像素判断）可自动执行。

GUI 会话可用性要求（不满足则整轮不可执行）：

- 必须有已登录的 Aqua 会话（当前 ao 在 console，Finder 已运行）。
- 显示器不能息屏（当前 displaysleep=0，由 RustDesk 阻止；若实测息屏，先 `caffeinate -dimsu -t <秒>` 或唤醒）。
- 屏幕不能锁屏（若锁屏，`see` 返回的窗口会是登录界面，所有用例误判）。

### 2.4 测试项目与数据准备

目录（远程绝对路径，统一按此创建）：

```
/Users/ao/PhpstormProjects/FavoritesE2E        # 主测试项目（用例主体）
/Users/ao/PhpstormProjects/SharedSrc           # 共享收藏的「来源项目」（SHARED-* 用）
/Users/ao/PhpstormProjects/BigPerf             # 性能项目，仅 PERSIST-03 用（P2）
```

FavoritesE2E 初始内容（脚本自动生成，幂等）：

- `a.php`：`<?php` + 至少 40 行，含缩进行（4 空格与 tab 各一段）、含 `class AService`（供正则规则匹配）。
- `sub/b.php`：含 `class BService`。
- `lib/c_service.php`：含 `class CService`（供正则 `.*Service\.php$` 命中 3 个文件）。
- `notes.txt`、`data.csv`：供「仅文件/仅文件夹/全部」与文件类型图标验证。
- `big.php`：2000+ 行、约 1MB（仅 PERSIST-03 用，主流程不打开）。
- `sub2/`、`sub2/nested/`：空目录与嵌套目录，供文件夹收藏与目录跳转。
- `.idea/`：由 IDE 首次打开自动生成；测试前由脚本清理 `favorites*.xml`（见 4.4）。

SharedSrc 初始内容：`src.php` 含 `class SService`，并在其 `.idea/favorites.xml` 中预置 3 条项目收藏（2 条行收藏 + 1 条文件收藏，助记符值为 `S`），用于「来源项目只读镜像」。

### 2.5 UI 语言未知的应对（重要）

目标 IDE 的界面语言未确认（可能是中文、可能是英文；两者菜单文案、工具窗口标签、对话框按钮全不同）。策略：

1. **第一优先：快捷键**。所有能走键位的步骤一律走键位（F11 / Ctrl+F11 / Ctrl+Alt+F11 / Ctrl+Alt+Shift+F11 / Alt+2 / Shift+F11 / Ctrl+0-9 / Ctrl+Alt+A-Z / Cmd+Shift+A / Cmd+, / Alt+1 / Del / F2 / Enter），不依赖任何界面文案。
2. **第二优先：Find Action（查找操作）**。`Cmd+Shift+A` 后输入**动作英文 base 名**（插件动作 id 稳定：`Favorites.AddAnonymousBookmark`、`Favorites.AddMnemonicBookmark`、`Favorites.ImportNativeBookmarks`、`Favorites.ShowBookmarksPopup`、`Favorites.ToggleBookmarksToolWindow`、`Favorites.JumpToMnemonic.X`），Find Action 对 id 与中英文名都能命中。输入后按 Enter 执行。
3. **第三优先：菜单**。用 `peekaboo menu list --app PhpStorm --json` 动态抓菜单树，用正则匹配「收藏|Favorites|书签|Bookmark|设置|Settings|插件|Plugins」找到路径，再 `menu click --path`。**禁止在脚本里硬编码中文或英文菜单路径**（语言未知时会全挂）。
4. **第四优先：坐标兜底**。从 `see` JSON 的 `bounds` 取相对位置点击；坐标只用于「同一窗口内相对稳定的位置」（如工具栏按钮、树节点），且必须每次动作前重新 `see`。
5. **语言探测**：`env_check.sh` 里做一次探测并写入 `env.json`，供脚本选择文案候选：启动 IDE 后 `see --app PhpStorm`，在元素文本里找 `Plugins`/`插件`、`Settings`/`设置`、`Favorites` 之一，据此标记 `UI_LANG=en|zh|unknown`。断言不做语言假设（断言只落在 XML/日志/AX 结构上）。

### 2.6 幂等与清理约定（摘要，细节见 4.4）

- 每个用例前：删除 `FavoritesE2E/.idea/favorites*.xml`、备份并清理 `favorites.global.xml` / `favorites.shared.xml` / `favorites.shared.refs.xml`（IDE 关闭状态下操作），清空 `idea.log` 或记录 offset。
- 每个用例后：恢复全局文件（或按用例需要保留），落证据，必要时重启 IDE。
- 全局 XML 采用「备份 → 用后恢复」，避免污染用户真实配置（当前该机器是测试机，但仍按可恢复方式做）。

### 2.7 环境检查脚本（`env_check.sh`）必须产出的内容

`evidence/<run-id>/00-env/` 下至少 6 个文件：

1. `env.txt`：sw_vers / uname -m / hostname / node -v / python3 -V / npm -v / whoami / console 用户 / pmset 摘要。
2. `peekaboo.txt`：`command -v peekaboo`、`peekaboo --version`、`peekaboo bridge status`、`peekaboo permissions status --json`。
3. `phpstorm.json`：`product-info.json` 的 version/buildNumber/dataDirectoryName + `/Applications/PhpStorm.app` 是否存在。
4. `paths.txt`：IDE 配置目录、plugins 目录、日志目录的存在性与权限；日志文件当前大小（用于后续 offset 断言）。
5. `zip.txt`：待装 zip 的绝对路径、大小、sha256、`META-INF/plugin.xml` 中的 version/idea-version 行。
6. `gui.txt`：console 用户、Finder 是否运行、`peekaboo app list --json`、屏幕是否可截（`screencapture -x /tmp/pk-probe.png` 的退出码与文件大小）。

脚本退出码约定：0 = 全部满足；1 = 有阻塞项（缺 peekaboo / 缺 zip / 版本不兼容 / 无 GUI 会话）；2 = 有降级项（SR 未授予等，可继续但 B 类用例将跳过）。降级项必须打印到 stdout 与 `env.txt`。

---

## 3. 测试用例矩阵

### 3.0 字段与标签说明

- **ID**：`域-序号`，域缩写见各小节标题；编号全局唯一，脚本文件名与 evidence 子目录直接复用（如 `DRAG-03`）。
- **优先级**：P0 = 冒烟/阻塞性；P1 = 核心功能；P2 = 边界、环境依赖、性能。
- **自动化可行性**（最后一列）：
  - **A 直接自动化**：脚本可完成全部操作与断言，无需人眼。
  - **B 需图像判断**：关键判定依赖像素/视觉（当前 SR 未授予时降级为只留 `screencapture` 证据，判定交人工复核）。
  - **C 需人工**：必须人工介入（系统权限弹窗、拖拽手感确认、许可证/信任对话框的首次处理）。
  - **D 环境不满足跳过**：需要本机不存在的环境（数据库驱动、可用 SSH 密钥主机）。
- 表格中的「操作」列里，`pk` 表示 Peekaboo 命令族的简写（见 4.2），`see` 默认指 `peekaboo see --app PhpStorm --tree --no-screenshot --json`。
- XML 断言中的 `L0` 表示 0 基行号（插件内部 0 基；IDE 界面显示 1 基）。

### 3.1 环境与兼容性（ENV）—— 4 条（P0 3 / P1 1 / P2 0）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| ENV-01 | P0 | 能 SSH 到 gs-mac | `export PATH=/usr/local/node-v22.21.1/bin:...`；采集 `sw_vers`、`uname -m`、`node -v`、`python3 -V`、`peekaboo --version`、`product-info.json` | 值与本计划 2.1 节完全一致；`peekaboo` 可执行；`python3` 可用 | `00-env/env.txt`、`phpstorm.json`；`command -v peekaboo` 非空 | A |
| ENV-02 | P0 | 仓库可构建；JDK17 可用 | 按 2.2 节改 3 处 → `bash bin/build.sh --clean` → `unzip -p ... META-INF/plugin.xml` 校验 → `shasum -a 256` | 打包成功；产物 `distributions/jetbrains-plugin-favorites-1.8.7.zip`；`<version>1.8.7</version>`；`since-build="233" until-build="263.*"` | `00-env/zip.txt`（含校验输出与 sha256）；`until-build` 不含 263 即 fail | A |
| ENV-03 | P0 | ENV-01 通过 | `peekaboo permissions status --json`；`peekaboo see --app Finder --tree --no-screenshot --json` 冒烟 | AX=granted 且 `see` 返回 `ui_elements` 非空；记录 SR 状态（当前 N）并标记 B 类降级 | `00-env/peekaboo.txt`；`see` JSON 里 `element_count > 0` | A（判定）+ C（若需补授权） |
| ENV-04 | P1 | ENV-01/03 通过 | `stat -f%Su /dev/console`、`pgrep -fl Finder`、`pmset -g`、`peekaboo window list --app PhpStorm --json`（IDE 启动前后各一次） | console 用户为 ao；Finder 在跑；display 不息屏；IDE 启动后 `window list` 出现主窗口（含 window_id） | `00-env/gui.txt`、`windows-before.json`、`windows-after.json` | A |

### 3.2 安装与启动（INSTALL）—— 6 条（P0 5 / P1 1 / P2 0）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| INSTALL-01 | P0 | ENV-02/03/04 通过；PhpStorm 未运行；FavoritesE2E 已建 | ① `open -na /Applications/PhpStorm.app --args /Users/ao/PhpstormProjects/FavoritesE2E`；② 等主窗口（轮询 `window list`，超时 180s）；③ 若出现「Trust project」对话框：`peekaboo dialog list --app PhpStorm` → `dialog click --button <信任按钮>`（或用 `dialog file`/`--foreground` 兜底）；④ `Cmd+,` 打开 Settings → 左侧选 Plugins（或 `menu click --path "<PhpStorm> > Settings…"` 后 `see` 找 `Plugins`）；⑤ 点 Plugins 页右上齿轮 → 「Install Plugin from Disk…」；⑥ `peekaboo dialog file --path /Users/ao/PhpstormProjects/jetbrains-plugin-favorites-1.8.7.zip --select Open --app PhpStorm --foreground --json`；⑦ 等 2~3s 再 `see` | 出现「Plugin installed successfully」类提示，Plugins 页出现 Restart IDE 按钮/提示；插件行 Status 非报错 | ⑦ 的 `see` JSON 中出现 Restart/重启 元素；`~/Library/Application Support/JetBrains/PhpStorm2026.3/plugins/` 下出现 favorites 目录或 zip 落位；`dialog file` JSON 的 `saved_path_verified`/`selected_file` | A（C 兜底：信任/许可证首次弹窗） |
| INSTALL-02 | P0 | INSTALL-01 成功 | 点击 Plugins 页的「Restart IDE」按钮（或 `Cmd+Q` 后 `open -na`）；轮询 `window list` 等主窗口复现；等 30s 让索引/插件初始化完成 | IDE 正常重启；无「Plugin Error」弹窗；重启后工具窗口可用 | `idea.log` 出现新的启动分节；`window list` 有主窗口；`pgrep -fl PhpStorm` 的 pid 变化 | A |
| INSTALL-03 | P0 | INSTALL-02 完成 | `Cmd+,` → Plugins → Installed → 搜 `Favorites`；`see` 读取该行文本与勾选态 | 列表中存在 `Favorites` 且版本为 `1.8.7`，已启用（未勾掉、无红色错误标记） | `see` JSON 中该行 label 含 `Favorites` 与 `1.8.7`；`plugins/` 目录内 jar 名与版本一致 | A/B（版本文本靠 AX 读，失败时以目录/日志兜底） |
| INSTALL-04 | P0 | INSTALL-03 通过 | `Alt+2`（或 Find Action `Favorites.ToggleBookmarksToolWindow`）打开工具窗口；`see` 抓窗口树；再 `Alt+2` 关闭，再开 | 左侧出现 `Favorites` 工具窗口；出现四个根节点（项目收藏 / 共享收藏 / 全局收藏 / 规则匹配）；可正常关闭/再开 | `see` JSON 中出现四个根节点文本；窗口隐藏时对应元素消失 | A |
| INSTALL-05 | P0 | INSTALL-02 完成 | 从日志 offset 读取 `idea.log`；grep `com.aogg.favorites` 下的 `ERROR`、`Throwable`、`PluginException`、`NoClassDefFoundError`、`NoSuchMethodError`、`AbstractMethodError`、`IncompatibleClassChangeError`、`is not compatible` | 无上述异常；无插件相关的堆栈；无兼容性告警 | `idea-log-tail.txt`；断言：`grep -c` 命中数为 0（白名单：已知的无关 `ERROR` 需逐条核对并在报告中说明） | A |
| INSTALL-06 | P1 | INSTALL-02 完成 | 观察启动后的通知气泡与对话框：许可证/试用弹窗、「Trust project」、导入设置向导、「检测到 N 条 PhpStorm 原生书签」引导；逐个 `see` + 记录 | 无阻塞流程的模态框残留；引导通知仅在存在原生书签时出现；无重复弹窗 | `see` JSON + `screencapture` 证据；日志中记录处理过的对话框 | A/C |

### 3.3 基础行收藏（BM）—— 6 条（P0 4 / P1 2 / P2 0）

> 键位说明：插件自带「添加/移除收藏」= `Ctrl+Alt+F11`；「添加/移除助记收藏」= `Ctrl+Alt+Shift+F11`；原生 `F11`/`Ctrl+F11` 已被接管（行为等价，但 `F11` 在 macOS 上默认是「显示桌面」，需 `fn+f11` 或改系统设置，见风险 R4）。脚本优先用插件键位，原生键位作为第二条验证路径。

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| BM-01 | P0 | 项目已 Trust；`a.php` 在编辑器打开；光标在第 5 行（L0=4） | ① `see` 记录 `a.php` 编辑器与 gutter 区域；② `peekaboo press ctrl+alt+f11 --app PhpStorm --foreground`（兜底：`fn+f11`）；③ 等 1s；④ 读 `.idea/favorites.xml` | XML 中 `anonymousBookmarks` 新增 1 条：`filePath` 为相对路径、`lineNumber=4`、`mnemonic` 为空、`listName="收藏"`；gutter 出现书签图标 | XML diff（before/after）；`see` 中 gutter 元素或截图；日志无异常 | A（gutter 图标视觉为 B 辅助） |
| BM-02 | P0 | BM-01 完成 | 光标仍在同一行，再次 `ctrl+alt+f11`；等 1s；读 XML | 该条收藏被移除；`anonymousBookmarks` 回到 0 条；gutter 图标消失 | XML diff；日志 | A |
| BM-03 | P0 | 项目作用域存在至少 1 条收藏（BM-01 后重建） | ① 光标第 8 行；② `peekaboo press ctrl+alt+shift+f11 --app PhpStorm --foreground`；③ `see` 抓弹窗（标题应含「选择助记符」/“Select Mnemonic”，文案未知时用 role+按钮网格定位）；④ 点击数字 `3` 按钮；⑤ 在描述输入框 `type "索引入口"`（可留空，另测空描述）；⑥ 点 OK/`Return` | `mnemonicBookmarks` 新增 key `3`，`mnemonic=3`、`description` 为输入值、`lineNumber=7`；gutter 显示数字 3 图标；弹窗中已占用助记符按钮为 disabled | XML diff；`see` JSON 中按钮 `enabled=false`（第二次打开时 `3` 应置灰）；截图 | A（弹窗结构靠 AX；纯图形网格可能需 B） |
| BM-04 | P1 | BM-01/03 完成 | ① 打开 `a.php` 第 1200 行附近（或构造的缩进行，4 空格与 tab 各一行）；② 对缩进行分别加匿名收藏与助记收藏（助记 `B`）；③ `see` gutter + 截图；④ 读日志 | 缩进行同样显示 gutter 图标（1.8.1 修复点）；匿名=书签图标、助记=「书签+字符」图标；无「图标错位/不显示」 | 日志关键字 `Favorites 行收藏图标：file=..., line=..., 助记符=...`（行号 0 基）与 `Favorites 行收藏图标 provider 已激活`；截图 | B（图标视觉）+ A（日志/XML） |
| BM-05 | P0 | 已建立助记符 `0`~`9` 与 `A` 各至少 1 条（可脚本批量建立，见 4.4 的 seed） | ① 切到 `sub/b.php` 并清空光标位置；② `Ctrl+3` 跳转；③ 读状态栏光标位置；④ `Ctrl+Alt+A` 跳转；⑤ 再 `Ctrl+1`（不存在时）验证无崩溃 | ③ 编辑器切到 `a.php` 并定位到助记 `3` 的行；状态栏行号匹配；④ 定位到 `A` 的行；⑤ 不存在助记符时不抛异常、不弹错误堆栈（允许无操作或提示） | 状态栏文本（`see` 中状态栏元素，形如 `5:1` / `行 5, 列 1`）；XML 期望行号；日志无异常 | A |
| BM-06 | P1 | `a.php` 打开，某行未收藏 | ① `see` 取该行 gutter 的 `bounds`；② `peekaboo click --at <x,y> --modifiers cmd --foreground`（macOS 上原生手势为 ⌘+点击）；③ 读 XML；④ 再点一次 | 第一次点击在该行新增**项目作用域**匿名收藏（不弹作用域选择）；第二次点击移除；不弹出任何选择弹窗 | XML diff；`see` 中无弹窗元素；gutter 图标变化 | A（C 兜底：点击未命中时人工校准坐标） |

### 3.4 收藏工具窗口（TREE）—— 8 条（P0 4 / P1 4 / P2 0）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| TREE-01 | P0 | 工具窗口已打开（INSTALL-04）；三作用域各存在数据；1 条正则规则 | `see` 抓树；逐节点读取文本；与 XML 计数交叉核对 | 根节点顺序固定为：项目收藏 → 共享收藏 → 全局收藏 → 规则匹配；项目收藏徽标 `(N)` 与 `favorites.xml` 条数一致；共享节点显示「我的共享（FavoritesE2E） (N)」；规则根显示「规则匹配 (N 规则/M 条)」 | `see` JSON 文本 + Python 计数 XML；断言顺序与计数 | A |
| TREE-02 | P0 | TREE-01 通过 | ① 点搜索框（`see` 定位），`type "a.php"`；② `see` 观察树；③ 清空（`Cmd+A` + `Delete` 或全选删除）；④ 再输入一个分组名过滤；⑤ 清空 | 实时过滤：只保留命中路径/别名的分支；分组名命中时整棵子树放行；清空后完整恢复；过滤不改数据（XML 的 sha256 不变） | `see` JSON 元素数变化；`favorites.xml` sha256 前后一致 | A |
| TREE-03 | P1 | 存在 ≥2 个列表与若干收藏 | ① 点排序下拉（`see` 找 combo）；② 依次选三种排序（按添加顺序/按描述/按位置）；③ 每次读 XML 与树顺序；④ 关闭工具窗口再打开 | 顺序随选项变化；`lists[].sortType` 写入对应枚举（ADDED/DESCRIPTION/POSITION）；重开工具窗口后按列表记忆的排序生效 | `favorites.xml` 的 `sortType`；`see` 中节点顺序 | A |
| TREE-04 | P1 | 存在嵌套分组与可展开的文件夹收藏 | ① 点「全部展开」；② `see` 记录元素数；③ 点「全部折叠」；④ 再展开一个文件夹节点观察懒加载 | 全部展开后可见深层节点；折叠后只剩根/列表；文件夹节点展开时懒加载真实子项（含未收藏文件） | `see` 元素数对比；日志无异常；截图 | A |
| TREE-05 | P1 | 已收藏 `a.php` 第 5 行，树已展开到该文件 | ① 在磁盘上改 `a.php`（`sed -i` 插入一行，改变行内容）；② 点工具栏「刷新」；③ `see` 树中该行节点文本 | 树重建成功；行收藏的灰色说明文本更新为新行内容；展开记忆与过滤词保留 | `see` 文本；XML 不变；截图 | A |
| TREE-06 | P0 | 存在行收藏与文件收藏 | ① 选中行收藏节点；② `Enter`；③ 读状态栏；④ 双击另一条；⑤ 选中文件收藏按 `Enter`；⑥ 数编辑器标签页 | 行收藏 → 打开文件并定位到该行（状态栏行号正确）；已打开的文件不重复开 tab 而是激活；文件收藏 → 打开文件；文件夹收藏 → 在 Project 视图选中 | 状态栏行号；`see` 中 editor tab 数量；日志 | A |
| TREE-07 | P1 | 存在行收藏与文件收藏 | ① 选中节点按 `F2`；② 输入别名 `入口文件`；③ `Return`；④ 读 XML 与树；⑤ 再 `F2` 清空并回车 | 树中主文本立即变为别名（行收藏显示「别名 · 行内容」）；`description` 写入 XML；清空后恢复原名；tooltip 含原名/路径/别名 | XML `description`；`see` 文本 | A |
| TREE-08 | P0 | 存在可删收藏；另有一条外来共享收藏（SHARED 前置未做时跳过该分支） | ① 选中项目收藏按 `Del`；② 若有确认框 `dialog click --button <OK>`；③ 读 XML；④ 选中外来共享只读收藏按 `Del` | ① 该条从 XML 移除，gutter 图标消失；④ 删除被拒绝并提示「共享收藏只读」（或动作禁用），来源项目 XML 不变 | XML diff；`see` 中的提示通知文本；日志 | A |

### 3.5 文件/文件夹收藏（FILE）—— 7 条（P0 1 / P1 4 / P2 2）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| FILE-01 | P0 | Project 工具窗口可见（`Alt+1`）；`a.php` 与 `sub/` 存在 | ① `see` 取项目树中 `a.php` 的 `bounds`；② 右键（`peekaboo click --at <x,y> --button right --foreground`）；③ `see` 抓右键菜单，找「收藏」子菜单（正则 `收藏\|Favorites`）并 hover/click；④ 点「添加收藏」；⑤ `see` 抓「作用域+分组」弹窗；⑥ 选「项目收藏」→「收藏」，`Return` | 文件收藏写入 `favorites.xml`（`type` 为文件、`lineNumber=-1`、`path` 相对）；树中出现该文件节点 | XML diff；`see` 菜单与弹窗元素；截图 | A（菜单项文案用正则匹配，不硬编码） |
| FILE-02 | P1 | FILE-01 通过 | 同上但选「添加助记收藏」→ 选作用域+分组 → 在助记符弹窗选 `C` → 确定 | `mnemonicBookmarks` 中 key `C` 对应文件收藏；树中文件节点带 `[C]` 标记 | XML；`see` 文本 | A |
| FILE-03 | P1 | 项目树可见 | ① 多选 `a.php` + `sub` + `sub/b.php`（`click` 第一项后 `click --modifiers cmd` 追加）；② 右键 → 添加收藏；③ `see` 弹窗出现次数；④ 确认 | 只弹一次「作用域+分组」；三条收藏全部加入同一作用域与同一分组 | 弹窗出现次数（`see` 采样）；XML 新增 3 条 | A |
| FILE-04 | P1 | FILE-01 完成 | ① 第一次添加选「全局收藏」+ 某分组 `G1`；② 第二次添加时 `see` 弹窗初始选中态；③ 改选项目收藏/默认列表；③ 第三次添加观察记忆；④ 删除 `G1` 后再添加 | 每次弹窗默认高亮上次作用域与分组并滚动到位；分组被删后回退默认列表「收藏」 | `see` 中选中项（`selected`/`focused` 属性）；XML | A |
| FILE-05 | P2 | 弹窗可打开 | 在「作用域+分组」弹窗内：右键作用域根 → 新建列表 → 命名；右键分组 → 新建子分组 / 重命名 / 删除；每次操作后 `see` 弹窗是否仍在 | 弹窗**不关闭**，树原地重建并自动选中新分组；`Enter` 可确认；新建/重命名/删除结果落盘 | XML `lists`；`see` 前后弹窗元素仍在 | A |
| FILE-06 | P2 | 有打开的编辑器标签页与导航栏 | ① 编辑器标签页右键 → 找「收藏」子菜单；② 导航栏（面包屑条）右键 → 找「收藏」子菜单；③ 项目视图空白处右键 | ① ② 有「收藏 >」且仅两项（添加收藏/添加助记收藏）；③ 整组隐藏（不出现灰色空菜单） | `see` 菜单树；截图 | B |
| FILE-07 | P1 | 编辑器打开 `a.php`；默认「隐藏原生书签界面」为开 | ① 编辑器正文右键 → `see` 菜单；② 行号区右键 → `see` 菜单 | 两处都**没有**「收藏 >」二级菜单；都有一级「添加收藏」「添加助记收藏」；行号区原生平铺书签组不出现 | `see` 菜单元素文本；截图 | B |

### 3.6 列表与分组（LIST）—— 6 条（P0 2 / P1 4 / P2 0）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| LIST-01 | P0 | 工具窗口打开；项目作用域存在默认列表「收藏」 | ① 右键作用域根节点（或工具栏「新建列表」）；② 选「新建列表」；③ `type "L1"` → `Return` | 顶级列表 `L1` 出现（`parentId=""`、`id` 非空）；徽标计数 0；XML `lists` 新增 1 条 | XML `lists`（name/id/parentId）；`see` 树 | A |
| LIST-02 | P0 | LIST-01 完成 | 右键 `L1` → 「新建子分组」→ 命名 `L1a` → 回车；再在 `L1a` 下建 `L1a1` | 三级嵌套在树中正确缩进显示；`parentId` 链为 `L1 → L1a → L1a1`；可继续嵌套 | XML `parentId`；`see` 树层级 | A |
| LIST-03 | P1 | LIST-02 完成，且 `L1` 内有 1 条收藏与 1 个子分组 | 右键 `L1` → 「重命名列表」→ 改名 `L1x` → 回车 | `name` 更新；`L1` 内收藏的 `listName` 跟随；子分组的完整路径（父名）随之更新；树中立即可见 | XML `lists[].name` 与 `anonymousBookmarks[].listName`；`see` | A |
| LIST-04 | P1 | `L1x` 下有 2 个子分组、3 条收藏 | 右键 `L1x` → 「删除列表」→ `see` 确认框文案 → 确认 | 确认框列出「连删子分组数」与「并入收藏数」；删除后 2 个子分组消失，3 条收藏 `listName` 变为「收藏」；收藏总数不变（不丢数据） | XML：`lists` 减少、`anonymousBookmarks` 条数不变且 `listName="收藏"`；`see` 确认框文案 | A |
| LIST-05 | P1 | 存在项目收藏、全局收藏、共享自己的集合，各含列表 | ① 右键项目收藏 → 「移动到列表」→ 选另一个项目列表；② 再移到「全局收藏」下某列表；③ 全局收藏移回项目列表（项目内路径）；④ 全局收藏（项目外路径）移回项目；⑤ 目标作用域已占同一助记符时移动 | ①② 移动成功，`listName`/存储位置更新；③ 路径换算为相对且成功；④ 提示失败（项目外无法加入项目收藏）；⑤ 助记符冲突自动降级为匿名 | XML 各文件 diff；`see` 失败提示 | A |
| LIST-06 | P1 | 默认列表存在 | ① 右键默认列表「收藏」；② 观察菜单项；③ 尝试拖动/重命名/删除 | 「重命名列表」「删除列表」不提供或执行被拒；默认列表始终排在第一位 | `see` 菜单项；XML 顺序（首项为默认列表）；日志 | A |

### 3.7 拖动排序（DRAG，1.8.6 核心）—— 10 条（P0 7 / P1 2 / P2 1）

> 实现要点（写脚本必须遵守）：树为 `JTree` + `DropMode.INSERT`。**拖到目标节点上半区 = 插到它之前；下半区 = 插到它之后**。元素中点投放无法表达「上半/下半」，因此必须从 `see` 的 `bounds` 计算坐标：
> `y_top = bounds.y + bounds.height * 0.25`，`y_bottom = bounds.y + bounds.height * 0.75`，x 取 `bounds.x + bounds.width/2`。
> Peekaboo 后台拖拽必须带 `--snapshot <ps1_...>`（与 `see` 同一快照的全局逻辑坐标，且两端点都在该窗口内）；跨窗口/需要修饰键时用 `--foreground`。后台拖拽结果**不可验证**，每次拖完必须重新 `see` 并以 XML 顺序为唯一断言依据。

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| DRAG-01 | P0 | 项目作用域顶级列表顺序为 `收藏, A, B, C`（脚本 seed） | ① `see` 取列表 A、B 的 `bounds`；② `peekaboo drag --from <A中心> --to <B上半区坐标> --snapshot <snap> --json`；③ 等树刷新（≤2s）；④ 读 XML `lists` 顺序；⑤ 读日志 | A 移到 B 之前：XML 顺序变为 `收藏, A, B, C`（若 A 原在 C 后则变为 `收藏, A, B, C` 的前移）；日志出现「已调整同级顺序 … before=[...] after=[...]」；刷新后 A 仍被选中 | `favorites.xml` 的 `lists` 数组顺序（即持久化顺序）；日志关键字 `FavoritesTree[列表拖动排序] 已调整同级顺序` | A |
| DRAG-02 | P0 | 同 DRAG-01 | 拖 A 到 C 的**下半区**（末尾位置） | A 移动到 C 之后（末尾）；XML 顺序 `收藏, B, C, A`；日志 before/after 可见 | XML 顺序；日志 | A |
| DRAG-03 | P0 | `L1` 下有两个子分组 `G1, G2` | 拖 `G2` 到 `G1` 上半区 | 子分组顺序变为 `G2, G1`；二者 `parentId` 仍为 `L1`（不改变层级）；`G2` 内部收藏与子分组跟随移动 | XML `lists` 中同 `parentId` 段的顺序；`parentId` 未变 | A |
| DRAG-04 | P0 | 存在不同父级/不同作用域 | 分别尝试：① 拖顶级列表到某分组节点**正中**（想变子分组）；② 拖到「规则匹配」根；③ 拖到另一作用域根；④ 拖到共享集合节点 | 全部被拒：出现禁止光标，投放无效；XML 完全不变；日志**无**「已调整同级顺序」（最多出现「顺序未变化」） | XML sha256 前后一致；日志无调整记录；截图（禁止光标） | A（光标视觉 B 辅助） |
| DRAG-05 | P0 | 默认列表「收藏」存在且排第一 | ① 尝试拖动默认列表；② 尝试把 A 拖到「收藏」的上半区 | ① 默认列表不可拖（无载荷，无拖动光标）；② 该落点被拒，不得出现在默认列表之前；XML 首项恒为默认列表 | XML 首项名；日志；截图 | A |
| DRAG-06 | P1 | 已配置来源项目 SharedSrc（SHARED-01 完成） | ① 尝试拖来源项目只读集合内的列表；② 尝试把可拖列表拖到该只读集合节点上；③ 比对 `SharedSrc/.idea/favorites.xml` 的 sha256 与 mtime | ①② 均拒绝；来源项目文件**一个字节都不变**（sha256 一致）；本地 XML 不变 | 两侧 XML sha256；日志无调整记录 | A |
| DRAG-07 | P0 | DRAG-01 的初始顺序已恢复 | ① 在搜索框输入过滤词（树只剩部分节点）；② 尝试拖动一个仍在显示的列表 | 拖动被禁用（无载荷/无拖动光标），顺序不变；清空过滤后顺序仍为原顺序 | XML 顺序不变；日志无调整；截图 | A（禁拖视觉 B） |
| DRAG-08 | P0 | DRAG-01/02 已产生新顺序 | ① 记录 XML `lists` 顺序；② `Cmd+Q` 退出（必要时 `dialog click --button <退出/不保存>`）；③ 重新 `open -na`；④ 等 IDE 就绪 + 工具窗口打开；⑤ 比对顺序与 `see` 树顺序 | 重启后顺序与重启前完全一致（持久化生效，不回退） | 重启前后 XML sha256/顺序对比；`see` 树顺序 | A |
| DRAG-09 | P2 | 任意可拖列表 | 拖该列表到自身当前位置（落点即当前位置） | 不弹窗、不报错；日志出现「顺序未变化（落点即当前位置或被内核校验拒绝）」；XML 不变 | 日志关键字 `顺序未变化`；XML sha256 | A |
| DRAG-10 | P1 | 共享自己的集合与全局收藏各含 ≥3 个列表 | 分别在共享（自己集合）与全局作用域做一次同级拖动 | 两个作用域均支持同级拖动；顺序分别落到 `favorites.shared.xml` 与 `favorites.global.xml`；不串作用域 | 两个 XML 的顺序；日志 `scope=SHARED/GLOBAL` | A |

### 3.8 共享收藏（SHARED）—— 6 条（P0 0 / P1 4 / P2 2）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| SHARED-01 | P1 | FavoritesE2E 已打开；SharedSrc 已在 IDE 中打开过一次（进过 Recent Projects） | ① 工具窗口工具栏点「配置共享项目」（`see` 按图标/label 定位）；② `see` 抓对话框（列：勾选/项目名/路径/状态/收藏条数）；③ 勾选 SharedSrc；④ 点「保存」 | 对话框列出全部已知项目（含已关闭），当前项目自身不可勾选；SharedSrc 显示状态「已关闭」与条数 `3`；保存后共享根下出现「共享自：SharedSrc」节点；`favorites.shared.refs.xml` 的 `sourceProjects` 含 SharedSrc 路径 | `favorites.shared.refs.xml`；`see` 对话框与树；截图 | A |
| SHARED-02 | P1 | SHARED-01 完成 | ① 展开「共享自：SharedSrc」节点，确认 3 条收藏；② 尝试右键删除/重命名别名/设置助记符/移动到列表；③ 比对 `SharedSrc/.idea/favorites.xml` 的 sha256 | 镜像只读：删除/改名/助记/移动被拒或提示「共享收藏只读」；来源文件 sha256 不变；树节点显示来源项目路径 tooltip | 提示文本（`see`）；两侧 sha256 | A |
| SHARED-03 | P1 | 存在自己集合 | ① 在 `a.php` 第 10 行用菜单入口添加收藏 → 弹窗选「共享收藏」→ 自己的集合/默认列表；② 读 `favorites.shared.xml`；③ 检查树节点文案 | 写入 `favorites.shared.xml` 自己集合（绝对路径）；节点显示「我的共享（FavoritesE2E）」；该收藏可删除/改名/移动/参与拖动排序 | `favorites.shared.xml`；`see` | A |
| SHARED-04 | P1 | SHARED-01/03 完成 | ① 右键外来镜像（SharedSrc 的）收藏 → 「移动到列表」→ 选项目收藏的某列表；② 读三个 XML | 复制语义：目标作用域新增一条，来源节点**仍在**（不删除）；SharedSrc 文件未改；助记符冲突时降级匿名 | 项目/共享/来源三处 XML diff；`SharedSrc` sha256 | A |
| SHARED-05 | P2 | SHARED-01 完成 | ① 右键来源节点「移除共享项目」→ 确认；② 右键自己的集合「取消共享…」→ 读确认框 → 确认 | 移除后树中来源节点消失、`sourceProjects` 清空；取消共享弹出警示（会删除共享数据）并在确认后删除自己集合 | `favorites.shared.refs.xml`；`favorites.shared.xml`；`see` 确认框 | A |
| SHARED-06 | P2 | SHARED-03 完成；可开第二个项目窗口 | ① 在同一 IDE 内 `File > Open` 打开 SharedSrc 作为第二窗口；② 在窗口 1 增删共享收藏；③ 观察窗口 2 的树；④（若可起第二个 IDE 进程）起第二进程重复观察 | 同进程：另一个窗口即时刷新；跨进程：≤ 约 2s（mtime 轮询）后刷新；无重复条目 | 两个窗口的 `see` 快照 + 时间戳；日志轮询记录 | A/B |

### 3.9 规则匹配（RULE）—— 9 条（P0 0 / P1 6 / P2 3）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| RULE-01 | P1 | 工具窗口打开；FavoritesE2E 含 3 个 `*Service.php` | ① 工具栏「新建规则」；② `see` 抓规则对话框；③ 类型选「正则」；匹配目录留空；正则填 `.*Service\.php$`；目标「仅文件」；④ 确定；⑤ 等刷新；⑥ 读 XML 与树 | 规则节点出现在「规则匹配」下；结果 3 条（a.php 无 Service，实际命中 `sub/b.php`、`lib/c_service.php` 等按实际文件名核对）；`favorites.rules.xml` 写入规则（类型/参数/启用态） | `favorites.rules.xml`；`see` 中规则节点与子项 | A |
| RULE-02 | P1 | RULE-01 完成 | ① 观察成功态徽标；② 新建一条慢规则（如匹配根目录 `.*`，上限内）观察执行中；③ 新建一条非法正则（如 `[a-`）观察失败态与 tooltip | 徽标：成功 `✅ N`；执行中 `⏳`；失败 `❌` 且 tooltip 显示失败原因 | `see` 节点文本与 tooltip 属性；截图 | A/B |
| RULE-03 | P1 | RULE-01 完成 | ① 右键规则 → 「禁用」；② 点「刷新规则」；③ 观察结果与徽标；④ 再「启用」 | 禁用规则不参与刷新（结果清空/保持禁用态）；重新启用后自动执行一次并出现结果；`enabled` 字段落盘 | `favorites.rules.xml` 的 enabled；`see` | A |
| RULE-04 | P1 | 规则对话框可打开 | ① 打开规则编辑对话框；② 修改正则为一个能命中的新值；③ 点底部「测试」；④ `see` 结果预览；⑤ 取消对话框；⑥ 检查树与 XML | 测试按钮用当前表单值试跑并弹预览；**不**写入树结果、不修改 XML（取消后无变化） | `favorites.rules.xml` sha256；`see` 预览内容 | A |
| RULE-05 | P1 | RULE-01 有文件结果；再加一条仅文件夹规则 | ① 双击文件结果；② `Enter` 另一条；③ 双击文件夹结果 | 文件 → 编辑器打开；文件夹 → Project 视图选中该目录；状态栏/项目视图可验证 | 状态栏；`see` 中 Project 选中态 | A |
| RULE-06 | P2 | 2 条规则 | ① 工具栏「刷新规则」（全刷新）；② 右键单条「刷新此规则」；③ 关闭再打开工具窗口 | 全刷新刷新全部；单刷新只刷一条；打开工具窗口自动后台全刷新 | 日志时间戳与规则 id；`see` 状态变化 | A |
| RULE-07 | P2 | 需要已配置 Database 数据源与驱动 | 新建 SQL 规则：选 IDE 数据源或填手动 JDBC；执行 `SELECT`；可选「路径列」；确定并刷新；双击结果 | 结果按行列展示；路径列可跳转；密码经 PasswordSafe 不落盘 | `favorites.rules.xml`（不含明文密码）；`see` | D（环境不满足则跳过并记录探测结果） |
| RULE-08 | P2 | 需要 `~/.ssh/config` 中可用密钥主机 | 新建 SSH 规则：选主机、填命令（如 `ls`）；确定并刷新 | 命令输出按行展示为结果；不可跳转；双击可看详情；仅密钥认证 | `favorites.rules.xml`；`see` | D（无可用主机则跳过） |
| RULE-09 | P1 | RULE-01/03 完成 | 重启 IDE，打开项目，打开工具窗口，比对规则与结果 | 规则、启用状态、参数全部保持；规则节点自动后台刷新并出结果 | `favorites.rules.xml` sha256；`see` | A |

### 3.10 原生书签导入（IMPORT）—— 4 条（P0 0 / P1 2 / P2 2）

> 前置数据准备：脚本在 IDE 关闭时写入 `FavoritesE2E/.idea/bookmarks.xml`（含 2 条行书签 + 1 条文件书签 + 一个助记符）与 `.idea/workspace.xml` 的 `BookmarksManager` 组件（至少一条），用于验证双通道读取。

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| IMPORT-01 | P1 | 原生书签数据已就绪；插件收藏为初始态 | ① 启动 IDE 打开项目；② 处理首次引导通知（或直接走工具栏）；③ 工具栏点「导入原生书签」（或 Find Action `Favorites.ImportNativeBookmarks`）；④ `see` 抓通知；⑤ 读 XML | 通知 `已导入 N 条原生书签（新建 M 个列表，跳过重复 K 条）`；行书签→行收藏、文件书签→文件收藏；助记符随迁；列表按原生列表名创建 | `see` 通知文本；`favorites.xml` diff；日志 | A |
| IMPORT-02 | P1 | IMPORT-01 完成 | 再次执行导入 | 全部被判为重复：`跳过重复 K = 首次导入条数`，`已导入 0`；XML 条数不变、无重复项 | `favorites.xml` 条数/sha256；`see` 通知 | A |
| IMPORT-03 | P2 | 预置一条含 `$APPLICATION_CONFIG_DIR$` 宏的历史路径收藏 | ① 打开该收藏（树中双击 / 助记符跳转 / 快速访问）；② 若路径不可解析 | 宏展开候选能解析则正常打开；解析失败时发非模态 WARNING 通知（含收藏名/原始路径/已尝试候选，候选≤3、单条≤120 字符）并记日志，不静默 | `see` 通知；`idea.log` 关键字「无法打开收藏」 | A/B |
| IMPORT-04 | P2 | 干净项目（无导入标记） | ① 启动后观察首次引导通知；② 点「不再提示」；③ 重启确认不再出现；④ 设置页点「重置导入提示」；⑤ 重启观察 | 引导通知按「有原生书签且未导入过」条件出现；「不再提示」持久化；重置后重新触发 | 通知出现/消失；设置状态；日志 | A |

### 3.11 原生书签界面隐藏开关（HIDE）—— 5 条（P0 0 / P1 5 / P2 0）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| HIDE-01 | P1 | 设置中「隐藏原生书签界面」为开（默认） | ① 项目视图右键；② 编辑器行号区右键；③ 编辑器标签页右键；④ 导航栏右键；逐个 `see` 抓菜单 | 插件项为**短名**：`收藏 >`、`添加收藏`、`添加助记收藏`（无后缀）；行号区/正文右键无「收藏 >」二级；原生「书签」组不出现 | `see` 菜单元素文本（正则匹配）；截图 | B |
| HIDE-02 | P1 | 同上 | ① `Cmd+,` → Tools → Favorites；② 取消勾选「隐藏 PhpStorm 原生书签界面」；③ `Apply`；④ **不重启**，重复 HIDE-01 的四处右键 | 插件项立即变长名：`收藏（Favorites） >`、`添加收藏（Favorites）`；原生「书签」弹出组同屏出现；切换无需重启 | `see` 菜单文本；设置项状态 | B |
| HIDE-03 | P1 | HIDE-02 已关闭隐藏 | ① `menu click --path "View > Tool Windows > Bookmarks"`（或 Find Action 原生 action id）；② 观察是否出现原生 Bookmarks 工具窗口；③ 重新开启隐藏并 Apply；④ 再看原生窗口 | 关闭隐藏时原生 Bookmarks 工具窗口可显示；开启隐藏后原生窗口不可见/被发现即隐藏 | `see`/`window list`；截图 | A/B |
| HIDE-04 | P1 | 两种设置状态 | 分别在「开/关」两种设置下执行：`F11`、`Ctrl+F11`、`Shift+F11`、`Alt+2`、`Ctrl+0`、`Ctrl+Alt+A`；每次读 XML/弹窗/状态栏 | 两种状态下行为**完全一致**（始终由插件接管，加入当前项目收藏）；开关只影响原生界面显隐 | XML diff；`see` 弹窗；状态栏 | A |
| HIDE-05 | P1 | 两种设置状态 | 分别 `Cmd+Shift+A` 打开 Find Action，依次输入：`添加收藏`/`Add Bookmark`、`导入原生书签`、`显示收藏列表`、`切换书签 0` | 隐藏开：插件动作以短名可搜到；被接管的原生 id 显示为插件短名；残余原生动作（`ToggleBookmark0-9`/`ShowTypeBookmarks`）搜不到。隐藏关：插件项带「（Favorites）」后缀；残余原生动作恢复原生名并可搜到 | `see` 搜索结果列表文本 | A/B |

### 3.12 快速访问与设置（QUICK / SET）—— 4 条（P0 0 / P1 3 / P2 1）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| QUICK-01 | P1 | 存在项目收藏与全局收藏 | ① `peekaboo press shift+f11 --app PhpStorm --foreground`；② `see` 抓弹出列表；③ `type` 过滤；④ 方向键选择；⑤ `Enter` | 弹出「收藏列表」/快速访问窗口，按「项目收藏」「全局收藏」分组；输入即过滤；Enter 跳转到对应位置（状态栏行号匹配） | `see` 弹窗结构；状态栏 | A |
| QUICK-02 | P1 | 收藏分布在父组/子组 | ① `Ctrl+Alt+Shift+B`；② `see` 抓列表文本；③ 过滤一个子组名；④ `Enter` | 弹窗内分组条目按「父组/子组 (N)」完整路径平铺展示；过滤与跳转正常 | `see` 文本；状态栏 | A |
| SET-01 | P1 | IDE 已启动，插件已加载 | ① `Cmd+,` → 左侧 `Tools` → `Favorites`；② `see` 抓设置页；③ 确认控件 | 存在 `Favorites` 设置页：一个复选框（隐藏原生书签界面，默认勾选）+ 分隔线 + 「重置导入提示」按钮与说明 | `see` JSON 元素（checkbox 状态、按钮 label）；截图 | A |
| SET-02 | P2 | SET-01 通过 | ① 点「重置导入提示」；② 读对话框/提示；③ 关闭设置页；④ 重启 IDE 观察引导 | 清空已导入/不再提示标记；下次检测到原生书签时重新出现首次引导 | 通知出现；日志；设置状态 | A |

### 3.13 持久化与稳定性（PERSIST）—— 4 条（P0 2 / P1 0 / P2 2）

| ID | 优先级 | 前置条件 | 操作步骤 | 预期结果 | 证据 / 断言 | 自动化可行性 |
|---|---|---|---|---|---|---|
| PERSIST-01 | P0 | 已由前面用例构造丰富状态：三作用域收藏、助记符、别名、多级分组、自定义排序、1.8.6 拖动后的顺序 | ① 记录三份 XML（项目/全局/共享）的 sha256 与关键结构；② `Cmd+Q` 退出；③ 重新启动；④ 打开工具窗口，`see` 树；⑤ 再次重启重复一次 | 收藏条数、助记符、别名、分组层级、列表顺序、排序方式全部保持；XML 结构稳定（除 `createdTime`/mtime 与序列化顺序差异，需在断言里做归一化比较） | 前后 XML 归一化对比（解析后比较语义，不比较字节）；`see` 顺序 | A |
| PERSIST-02 | P0 | 每轮回放 | 扫描本轮 `idea.log`：ERROR / WARN 中与 `com.aogg.favorites` 相关的条目、异常堆栈、`PluginException`、XML 解析失败、EDT 卡顿告警 | 无插件相关异常堆栈；允许的 WARN 需逐条在报告中说明（如只读保护提示、拖拽无变化） | `idea-log-full.txt` + grep 汇总表 | A |
| PERSIST-03 | P2 | BigPerf 项目：`big.php`（2000+ 行 / ~1MB）+ 400+ 条收藏 + 60 个列表 | ① 打开项目；② 打开工具窗口并计时（到树渲染完成）；③ 滚动/过滤/展开折叠；④ 编辑器打开 `big.php` 与 gutter 渲染；⑤ 读日志 | 工具窗口打开 < 3s；过滤/滚动无明显卡顿；无 OOM/无 `Slow operations` 级 EDT 卡顿告警；gutter 图标渲染正常 | 计时记录（`date +%s%N` 差值）；日志 | B（计时 A，卡顿主观判定 B） |
| PERSIST-04 | P2 | FavoritesE2E 与 SharedSrc 均可打开 | 在两个项目间切换，各自查看树与 gutter | 项目收藏相互隔离；全局收藏两项目都可见；共享自己的集合按项目分集合；列表顺序互不干扰 | 两个项目的 `favorites.xml`；`see` | A |

### 3.14 用例统计

| 域 | 用例数 | P0 | P1 | P2 |
|---|---|---|---|---|
| ENV（环境与兼容） | 4 | 3 | 1 | 0 |
| INSTALL（安装与启动） | 6 | 5 | 1 | 0 |
| BM（基础行收藏） | 6 | 4 | 2 | 0 |
| TREE（工具窗口） | 8 | 4 | 4 | 0 |
| FILE（文件/文件夹收藏） | 7 | 1 | 4 | 2 |
| LIST（列表与分组） | 6 | 2 | 4 | 0 |
| DRAG（拖动排序 1.8.6） | 10 | 7 | 2 | 1 |
| SHARED（共享收藏） | 6 | 0 | 4 | 2 |
| RULE（规则匹配） | 9 | 0 | 6 | 3 |
| IMPORT（原生书签导入） | 4 | 0 | 2 | 2 |
| HIDE（隐藏开关） | 5 | 0 | 5 | 0 |
| QUICK / SET（快速访问与设置） | 4 | 0 | 3 | 1 |
| PERSIST（持久化与稳定性） | 4 | 2 | 0 | 2 |
| **合计** | **79** | **28** | **38** | **13** |

---

## 4. 自动化脚本架构建议（给 code 角色照做）

### 4.1 目录结构

```
tests/Peekaboo/
├── PLAN.md                     # 本文件（唯一已存在的规划产物）
├── README.md                   # 用法、环境要求、如何只跑某条用例、如何诊断
├── run_all.sh                  # 全量入口：环境检查 → P0 → P1 → P2 → 汇总报告
├── env_check.sh                # 环境自检（见 2.7），退出码 0/1/2
├── install_plugin.sh           # 打包产物上传 + IDE 安装 + 重启 + 基线断言（INSTALL-01/02）
├── lib/
│   ├── env.sh                  # 常量：PATH、远程用户、IDE 路径、配置文件路径、超时值
│   ├── pk.sh                   # peekaboo 包装：pk_see / pk_click / pk_press / pk_type / pk_drag / pk_menu / pk_dialog / pk_window / pk_app
│   ├── ax.sh                   # see JSON 解析：找元素、取 bounds、算上/下半区坐标、断言元素存在/不存在
│   ├── wait.sh                 # wait_for_window / wait_for_element / wait_for_xml / wait_for_log / retry
│   ├── assert.sh               # assert_eq / assert_xml_has / assert_xml_order / assert_log_absent / 失败累计
│   ├── evidence.sh             # evidence_begin / snap / shot / save_json / save_xml / note / evidence_end
│   └── ide.sh                  # ide_start / ide_quit / ide_restart / wait_ide_ready / open_tool_window / open_settings
├── tests/
│   ├── 00_env.sh               # ENV-01 ~ ENV-04
│   ├── 10_install.sh           # INSTALL-01 ~ INSTALL-06
│   ├── 20_bookmarks.sh         # BM-01 ~ BM-06
│   ├── 30_tree.sh              # TREE-01 ~ TREE-08
│   ├── 40_files.sh             # FILE-01 ~ FILE-07
│   ├── 50_lists.sh             # LIST-01 ~ LIST-06
│   ├── 60_drag.sh              # DRAG-01 ~ DRAG-10（重点）
│   ├── 70_shared.sh            # SHARED-01 ~ SHARED-06
│   ├── 80_rules.sh             # RULE-01 ~ RULE-09
│   ├── 85_import.sh            # IMPORT-01 ~ IMPORT-04
│   ├── 88_hide.sh              # HIDE-01 ~ HIDE-05
│   ├── 90_quick_settings.sh    # QUICK-* / SET-*
│   └── 99_persist.sh           # PERSIST-01 ~ PERSIST-04
├── artifacts/                  # 构建/传输缓存（zip 副本、sha256、测试项目种子脚本）
└── evidence/<run-id>/          # 每次运行一个目录，run-id = UTC 时间戳
    ├── 00-env/
    ├── DRAG-01/ …
    └── report.md
```

### 4.2 lib 模块职责与约定

通用约定（写进 `lib/env.sh`）：

```bash
set -Eeuo pipefail
export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export LANG=${LANG:-en_US.UTF-8}
TARGET_HOST=gs-mac            # 仅当脚本在构建机跑、通过 ssh 调用远程时才用；若整套在 gs-mac 上跑则不需要
IDE_APP=/Applications/PhpStorm.app
IDE_CFG="$HOME/Library/Application Support/JetBrains/PhpStorm2026.3"
IDE_LOG="$HOME/Library/Logs/JetBrains/PhpStorm2026.3/idea.log"
PROJ="$HOME/PhpstormProjects/FavoritesE2E"
SRC_PROJ="$HOME/PhpstormProjects/SharedSrc"
```

- `pk.sh`：每个函数固定做三件事——执行 `peekaboo ... --json`、把原始 JSON 落盘到当前用例的 evidence 目录、返回 0/非 0。统一带 `--app PhpStorm`（除 `see` 之外不要用 `--foreground`，只有需要键鼠合成时才显式 `--foreground`，因为前台会把焦点抢给 IDE，影响并发与用户）。所有 `peekaboo` 调用都要有超时（`timeout 60`）与重试（最多 3 次，间隔 1s）。
- `ax.sh`：用 `python3`（3.9.6 可用）解析 `see --json` 的 `data.ui_elements`：
  - 查找：`ax_find --label-regex '收藏|Favorites' --role AXMenuItem`，返回元素 id；
  - 取框：`ax_bounds <id>` → `x,y,w,h`；
  - 半区坐标：`ax_top_quarter <id>`、`ax_bottom_quarter <id>`、`ax_center <id>`；
  - 断言：`ax_has --text '项目收藏'`、`ax_absent --text 'Restart IDE'`。
  - **注意**：元素 ID 只在同一次快照内有效；每次动作后必须重新 `see`，否则命中旧快照会被拒绝。
- `wait.sh`：轮询式等待（IDE 启动、窗口出现、XML 出现某字段、日志出现某行、元素消失）。默认超时：IDE 启动 180s、树刷新 10s、XML 落盘 10s、通知出现 15s。禁止裸 `sleep` 作为等待手段（只允许 0.2~1s 的稳定间隔）。
- `assert.sh`：失败不立即退出，累计 `FAILED_CASES` 与细节；每条断言写一行 `PASS/FAIL <case> <assert> <detail>` 到 `results.tsv`。XML 断言通过 `python3 -c` 解析，禁止用 grep 解析 XML（属性顺序、转义会误判）。
- `evidence.sh`：每例一个目录，固定布局：
  ```
  evidence/<run-id>/<CASE-ID>/
    steps.log          # 每步的 shell 命令 + stdout 摘要
    see-before.json    # 动作前快照
    see-after.json     # 动作后快照
    before/favorites.xml, favorites.global.xml, favorites.shared.xml, favorites.rules.xml
    after/ 同名
    idea-log-slice.txt # 从 offset 起的日志片段
    shot-before.png / shot-after.png   # screencapture 兜底截图
    result.txt         # PASS / FAIL / SKIP + 原因
  ```
- `ide.sh`：
  - `ide_start`：`open -na "$IDE_APP" --args "$PROJ"`；轮询 `peekaboo window list --app PhpStorm --json` 直到有非空窗口（超时 180s）；再轮询 `see` 直到出现主窗口内容（超时 120s）。
  - `ide_quit`：优先菜单 `PhpStorm > Quit`（`menu click --app PhpStorm --path "<App> > Quit"`，App 名从 `app list` 取），失败再 `pkill -TERM`；等 pid 消失。
  - `ide_restart`：`ide_quit` + `ide_start` + `wait_ide_ready`。
  - `open_tool_window`：`Alt+2` 后 `wait_for_element '项目收藏|Favorites'`。
  - `open_settings`：`Cmd+,` 后 `wait_for_element 'Plugins|插件|Tools|工具'`。

### 4.3 脚本清单与调用约定

| 脚本 | 覆盖 | 关键约束 |
|---|---|---|
| `env_check.sh` | ENV-* | 只读，不改状态；输出 6 个文件；退出码 0/1/2 |
| `install_plugin.sh` | INSTALL-01/02 + 基线 | 幂等：若已装同版本则跳过安装仅做校验；安装前先 `ide_quit` |
| `tests/10_install.sh` | INSTALL-03~06 | 只做断言，不重复安装 |
| `tests/20_bookmarks.sh` 等 | 各域 | 每个脚本内部按用例编号顺序执行；支持 `--case DRAG-03` 只跑单条；支持 `--dry-run` 只打印步骤 |
| `run_all.sh` | 全部 | `flock` 串行锁；按 P0 → P1 → P2 顺序；生成 `evidence/<run-id>/report.md`；退出码 = 失败用例数（上限 1） |

执行入口示例（构建机 → gs-mac）：

```bash
# 在 gs-mac 上直接跑（推荐，避免 ssh 嵌套导致 TCC/焦点问题）
ssh gs-mac 'cd ~/favorites-e2e && bash tests/Peekaboo/run_all.sh'

# 只跑拖动排序域
ssh gs-mac 'cd ~/favorites-e2e && bash tests/Peekaboo/tests/60_drag.sh'

# 只跑一条
ssh gs-mac 'cd ~/favorites-e2e && bash tests/Peekaboo/tests/60_drag.sh --case DRAG-04'
```

> 建议：把 `tests/Peekaboo` 同步到 gs-mac 的 `~/favorites-e2e/tests/Peekaboo`（或用 rsync/scp 一次性推送），在远程直接执行，避免每次调用都走 ssh 嵌套（嵌套会让 `peekaboo daemon` 的归属进程更混乱，且 `dialog file` 的前台要求更容易失败）。

### 4.4 幂等、状态管理与重启策略

每个用例的固定前后动作（写进 `lib/evidence.sh` 的 `case_begin` / `case_end`）：

1. **case_begin**
   - 记录 `idea.log` 当前字节数作为 offset（后续只读增量）。
   - 导出 before 快照：`see --json` + 四份 XML（存在则复制）+ `screencapture`。
   - 若用例需要「干净数据」：`ide_quit` → 删除 `$PROJ/.idea/favorites.xml`、`favorites.rules.xml` → 备份并重置 `favorites.global.xml` / `favorites.shared.xml` / `favorites.shared.refs.xml` → `ide_start`。**必须在 IDE 关闭时改 XML**，否则会被 IDE 内存状态覆盖。
   - seed 数据（`artifacts/seed_*.sh`）：直接写 XML（IDE 关闭时）比用 GUI 造数据快且稳定；但**至少每个域保留 1 条纯 GUI 造数据的用例**（如 BM-01、LIST-01、DRAG-01），以保证不是「只测 XML 反序列化」。
2. **case_end**
   - 导出 after 快照 + 日志增量 + `result.txt`。
   - 恢复全局 XML 备份（除非该用例的后续用例依赖它——用「域内共享状态」显式声明）。
   - 若用例改过设置项（HIDE-02/03、SET-*），必须恢复默认（隐藏开关=开），否则会污染后续用例。
3. **重启策略**：只在需要的地方重启（INSTALL-02、DRAG-08、PERSIST-01、IMPORT-04、RULE-09）。重启前必须 `ide_quit` 等 pid 消失，否则新实例会弹「已有实例」对话框。
4. **焦点与并发**：全程 `flock /tmp/favorites-e2e.lock`；每个动作前 `see` 一次确认前台窗口是 PhpStorm（`data.application_name` 匹配），不是则 `window focus --app PhpStorm`。
5. **失败隔离**：用例失败后不自动重启 IDE，先抓日志与快照；连续 2 条用例在同一操作失败（例如 `see` 一直拿不到窗口）则判定环境故障，中止整轮并输出诊断。

### 4.5 断言层级（从强到弱）

1. **持久化 XML（最强）**：`FavoritesBookmarks`（项目）、`FavoritesGlobalBookmarks`、`FavoritesSharedBookmarks`、`FavoritesSharedRefs`、`FavoritesMatchRules`。用 `python3 -c 'import xml.etree.ElementTree ...'` 解析后按语义比较（条数、顺序、字段值），不要比字节（`createdTime` 会变）。
2. **日志断言**：`idea.log` 增量中的插件日志（关键字见附录 A）。
3. **AX 断言**：`see --json` 中的元素文本/角色/enabled/selected；用于「界面是否显示某控件」「弹窗是否存在」。
4. **窗口断言**：`window list` / `app list`（IDE 是否启动、是否有对话框窗口）。
5. **截图（最弱，仅证据）**：`screencapture -x` 或（SR 授权后）`peekaboo see --path`；**任何用例的 PASS 判定都不得只依赖截图**。

### 4.6 中文/英文 UI 兜底顺序（脚本实现）

```
快捷键（首选） → Find Action（Cmd+Shift+A + 动作 id/英文 base 名） → 菜单动态发现（menu list + 正则） → AX 文本正则（收藏|Favorites|书签|Bookmark） → 坐标点击（see bounds 相对位置）
```

实现约束：

- 所有匹配用「正则集合」而不是单一字面量：`'收藏'|'Favorites'`、`'设置'|'Settings'`、`'插件'|'Plugins'`、`'确定'|'OK'`、`'取消'|'Cancel'`、`'重启'|'Restart'`。
- 动作类操作优先用 Find Action + action id（`Favorites.AddAnonymousBookmark` 等），因为 id 与语言无关。
- 若某步骤在 3 次重试后仍找不到元素：判定为 `UI_LANG_UNSUPPORTED`，该用例记 SKIP（附 `see` 快照），并在报告中列为「需人工补脚本」——不允许无限重试。

### 4.7 失败取证规范（不可省略）

| 类型 | 必须落盘的内容 |
|---|---|
| 元素找不到 | 动作前的 `see` 完整 JSON + 标注后的元素列表（文本/role/id 前 50 条）+ 截图 |
| 断言失败 | before/after XML、期望值与实际值、`result.txt` 里写明断言名 |
| Peekaboo 报错 | 原始 JSON（含 `error.code`/`error.message`/`debug_logs`）+ 重试次数 |
| IDE 崩溃/卡死 | `idea.log` 尾部 500 行 + `pgrep` 输出 + 最后一次成功步骤 |
| 超时 | 起止时间、轮询次数、每次轮询的采样值（至少 3 条） |

---

## 5. 风险与回退

| # | 风险 | 影响 | 概率 | 应对 / 回退 |
|---|---|---|---|---|
| R1 | **Screen Recording 未授予 Peekaboo daemon**（当前实测 SR=N） | 无法用 `peekaboo see --path` 产出带标注截图；B 类视觉用例降级 | 已发生（确定） | 默认走 AX-only + `screencapture -x`；B 类用例标「像素证据暂缺，判定待人工复核」；若需补：在 GUI 会话给 daemon 宿主授权 SR → `peekaboo permissions status --json` 复核 → 重跑 B 类。**不要试图用 root 或 CLI 参数绕过 TCC** |
| R2 | **TCC 授权对象在 SSH 的 Background 域**（`launchctl managername=Background`） | 权限弹窗可能不出现在可见会话里，导致「请求了但没人点」 | 中 | 一次只在 GUI 会话里授权；脚本检测到 `isGranted=false` 时立即停下来通知人工（走 2.3 的 SHELL-BLOCKED 分支），不要死循环重试 |
| R3 | **Peekaboo 不可用 / 命令缺失 / daemon 起不来** | 全套 GUI 操作不可执行 | 低（已实测可用） | 一级兜底：`osascript` + System Events（已实测可用）做「按 AX 描述查找 + 点击/按键」；二级兜底：纯文件级验证（XML/日志）+ 人工操作清单；三级兜底：`peekaboo --no-remote` 本地运行时 |
| R4 | **macOS 上 F11 被系统占用**（显示桌面/调度中心） | BM-01/02、HIDE-04 的原生键位路径失效 | 中 | 首选插件键位 `Ctrl+Alt+F11`；需要原生路径时用 `peekaboo press fn+f11`（fn 修饰）或在测试机系统设置里把 F11 设为「标准功能键」；这条写进 `env_check.sh` 的提示项 |
| R5 | **阻塞对话框**：许可证/试用到期、Trust project、首次设置向导、更新提示 | 流程卡在对话框上，后续元素全部找不到 | 高（首次启动几乎必现） | `install_plugin.sh` 内置「对话框清理」子流程：`peekaboo dialog list --app PhpStorm` → 按正则匹配按钮（`试用\|Evaluate\|Trust\|信任\|继续\|Continue\|OK\|确定`）→ 点击 → 再 `see` 复核；每次最多处理 5 个对话框，超过则中止并留证 |
| R6 | **263 上插件 API 不兼容**（编译期/运行期 API 变化，例如 `patchPluginXml` 之外的行为差异） | 插件加载失败、动作不存在、日志抛 `NoSuchMethodError` | 中（只改 untilBuild 不改 API，风险中等） | INSTALL-05 专门抓这类异常；若出现，先判定是「版本声明问题」还是「真实 API 破坏」：前者改 `untilBuild`/`sinceBuild`；后者记 BLOCKED 并输出堆栈给开发，不在测试阶段硬改功能代码 |
| R7 | **自动化抢焦点影响用户**（前台点击/按键会切走用户正在用的窗口） | 用户被打断，或误操作到别的应用 | 中 | 默认用后台投递（`click --on <id> --snapshot`、`press --window-id`）；只有必须前台时（`dialog file`、修饰键拖拽）才 `--foreground`，且集中在无人值守时段执行；`run_all.sh` 启动时打印「即将接管鼠标键盘」并可用 `--no-foreground` 跳过 C 类用例 |
| R8 | **IDE 重启丢失未落盘状态** | 断言误判为「持久化失败」 | 中 | 每次重启前显式触发保存/等待：等 2s 让 `PersistentStateComponent` 落盘（或调用 `File > Save All`），再 `ide_quit`；断言前 `stat` 确认 XML mtime 已更新 |
| R9 | **拖拽本身不可验证**（Peekaboo 后台 drag 明确标注 unverified，鼠标松开不代表 drop 成功） | DRAG 用例可能「看起来拖了但没生效」 | 高 | 唯一判定依据 = XML 顺序 + 日志 `已调整同级顺序`；拖完必须重新 `see`；失败重试最多 2 次，第 3 次改用 `--foreground` 坐标拖；仍失败则记 BLOCKED（附截图与坐标） |
| R10 | **坐标漂移**（窗口缩放、字体/主题变化、工具窗口宽度变化导致树行高变化） | 点击/拖拽命中错行 | 中 | 每次动作前重新 `see` 取 `bounds`；不要缓存坐标；工具窗口宽度在 `env_check.sh` 里固定（`window resize`）并在每轮开始时校验 |
| R11 | **多个 IDE 实例 / 旧实例残留** | `window list` 出现多个窗口，动作命中错误实例 | 中 | `ide_quit` 后必须等 pid 消失；启动前 `pgrep -fl PhpStorm` 为空才继续；`run_all.sh` 启动时做一次「清场」 |
| R12 | **测试污染真实配置**（全局/共享 XML 被测试数据覆盖） | 用户真实收藏丢失 | 低（测试机） | 全程备份 → 恢复；恢复失败时在报告中显式告警并保留备份路径 |

---

## 6. 产出物清单与每轮验收标准

### 6.1 产出物

| 产出 | 路径 | 说明 |
|---|---|---|
| 测试计划 | `tests/Peekaboo/PLAN.md` | 本文件（已产出） |
| 使用说明 | `tests/Peekaboo/README.md` | 环境要求、如何跑全量/单例、如何看 evidence、常见故障 |
| 脚本 | `tests/Peekaboo/*.sh`、`lib/*.sh`、`tests/*.sh` | 见 4.1 |
| 证据 | `tests/Peekaboo/evidence/<run-id>/` | 每例一目录，见 4.2 |
| 测试报告 | `tests/Peekaboo/evidence/<run-id>/report.md` | 汇总表 + 失败详情 + 跳过理由 |
| 构建产物 | `distributions/jetbrains-plugin-favorites-1.8.7.zip` | 被测版本（ENV-02 产出） |

报告必须包含的字段：run-id、执行开始/结束时间、环境基线快照路径、用例总数、PASS/FAIL/SKIP 分项统计（按域与优先级）、每条失败用例的 ID + 失败步骤 + 断言名 + 证据路径、每条 SKIP 的 ID + 跳过原因 + 探测命令输出。

### 6.2 每轮验收标准

| 轮次 | 通过标准 |
|---|---|
| 轮次 1（P0 冒烟） | ENV-01/02/03 + INSTALL-01~05 + BM-01/02/03/05 + TREE-01/02/06/08 + DRAG-01~05/07/08 + PERSIST-01/02 全绿；任何 FAIL 必须附带完整证据；SKIP 仅允许 C/D 类且有理由 |
| 轮次 2（P1 核心） | 28 条 P0 保持全绿；P1 38 条中「安装、行收藏、工具窗口、拖动允许路径、列表分组 CRUD、共享来源配置与只读、正则规则、隐藏开关默认/关闭两态」这些关键路径全绿；其余 P1 失败需有明确原因与证据 |
| 轮次 3（P2 边界） | 能执行的 P2 全部执行完；D 类（SQL/SSH）有探测输出并记 SKIP；性能用例给出计时数据；无「未知原因失败」 |
| 每轮通用 | `idea.log` 无插件相关异常堆栈；三份 XML 在每轮结束时均为可解析的合法 XML；evidence 目录完整（每例至少 4 个文件）；报告可直接定位到失败步骤 |

### 6.3 停止与升级规则

- 出现「环境级故障」（peekaboo 不可用、IDE 无法启动、TCC 权限缺失且无法补、磁盘/网络异常）→ 立即停止整轮，输出诊断，升级给 manage 安排人工处理，**不要**继续跑剩余用例制造噪声。
- 出现「功能级失败」（某用例断言失败）→ 继续跑完同域剩余用例（避免一个功能坏点掩盖其它问题），最后统一汇总。
- 同一用例连续 3 轮失败且失败点相同 → 标记 `BLOCKED`，在报告中写明阻塞条件与已尝试手段，不在测试阶段修改功能代码。

---

## 附录 A：断言字典（脚本可直接引用）

### A.1 文件与组件名

| 文件 | 位置 | 组件名（XML root 的 `<component name="...">`） |
|---|---|---|
| `favorites.xml` | `<project>/.idea/` | `FavoritesBookmarks` |
| `favorites.rules.xml` | `<project>/.idea/` | `FavoritesMatchRules` |
| `favorites.global.xml` | `$IDE_CFG/options/` | `FavoritesGlobalBookmarks` |
| `favorites.shared.xml` | `$IDE_CFG/options/` | `FavoritesSharedBookmarks` |
| `favorites.shared.refs.xml` | `$IDE_CFG/options/` | `FavoritesSharedRefs`（`sourceProjects`） |

`favorites.xml` 结构要点（断言时用）：

- `anonymousBookmarks`：`id / type / filePath / lineNumber（0 基，-1 表示文件或文件夹）/ mnemonic / description / createdTime / listName`
- `mnemonicBookmarks`：`map`，key 为助记符（`0`~`9`、`A`~`Z`），value 为 BookmarkData
- `lists`：`name / sortType（ADDED | DESCRIPTION | POSITION）/ id / parentId`，**数组顺序即持久化顺序**（拖动排序断言的核心）

### A.2 日志关键字（`idea.log`）

| 用途 | 关键字（grep -F 即可） |
|---|---|
| 拖动排序已安装 | `FavoritesTree[列表拖动排序] 已安装` |
| 拖动被接受 | `FavoritesTree[列表拖动排序] 已调整同级顺序` |
| 拖动无变化/被拒 | `FavoritesTree[列表拖动排序] 顺序未变化` |
| 拖动失败（异常） | `FavoritesTree[列表拖动排序] 同级重排失败` |
| gutter provider 激活 | `Favorites 行收藏图标 provider 已激活` |
| gutter 图标命中行 | `Favorites 行收藏图标：file=` |
| 打开收藏失败 | `无法打开收藏` |
| 异常关键字（必须为 0） | `PluginException`、`NoSuchMethodError`、`AbstractMethodError`、`NoClassDefFoundError`、`IncompatibleClassChangeError`、`is not compatible` |

### A.3 稳定动作 id（语言无关，Find Action 可直接用）

`Favorites.AddAnonymousBookmark`、`Favorites.AddMnemonicBookmark`、`Favorites.ImportNativeBookmarks`、`Favorites.ShowBookmarksPopup`、`Favorites.ToggleBookmarksToolWindow`、`Favorites.JumpToMnemonic.0`~`9` 与 `A`~`Z`；被接管的原生 id：`ToggleBookmark`、`ToggleBookmarkWithMnemonic`、`ShowBookmarks`、`ActivateBookmarksToolWindow`、`GotoBookmark0-9`、`GotoBookmarkA-Z`。

### A.4 常用键位（macOS 上 `Ctrl` = Control 键）

`Ctrl+Alt+F11`（添加/移除收藏）、`Ctrl+Alt+Shift+F11`（添加/移除助记收藏）、`Alt+2`（工具窗口）、`Shift+F11`（快速访问）、`Ctrl+Alt+Shift+B`（快速访问弹窗）、`Ctrl+0-9`（原生助记符跳转）、`Ctrl+Alt+0-9`/`Ctrl+Alt+A-Z`（插件助记符跳转）、`Alt+1`（项目视图）、`Cmd+Shift+A`（查找操作）、`Cmd+,`（设置）、`F2`（重命名别名）、`Del`（删除）、`Enter`（跳转/确认）。
