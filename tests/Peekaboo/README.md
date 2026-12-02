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
