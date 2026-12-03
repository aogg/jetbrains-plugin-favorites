# 1.8.9 「添加助记收藏」功能回归证据（run-id `20261203T133235Z`）

- 机器/IDE/插件：gs-mac + PhpStorm 2026.3（中文 UI）+ Favorites **1.8.9**；项目 `~/PhpstormProjects/FavoritesE2E`
- 执行：`bash capture_mnemonic.sh`（GUI 会话 Terminal；脚本先 `--reset` 清掉上一轮的助记收藏，再整轮跑）
- 结果：**16/16 steps PASS，退出码 0**（`steps.tsv` / `summary.txt`），`MNEMONIC=6`

## 关键文件

| 文件 | 内容 | 结论 |
|---|---|---|
| `26-added-notification.png` | 助记符对话框点「确定」后的通知 | AX 命中成功通知文案（`26-ax.txt`） |
| `27-editor-gutter-icon-6.png` | 编辑器行号区 | 第 12 行出现 `[6]` 助记符图标 |
| `29-tree-mnemonic-entry.png` | Favorites 工具窗口 | 项目收藏下出现 `[6] 12: …` 行条目 |
| `28-xml-mnemonic.txt` | `.idea/favorites.xml` 断言 | `key=6 / lineNumber=11（0 基）/ filePath=a.php / type=LINE / listName=B` |
| `steps.tsv` | 16 步明细 | 20~33 全 ok（含 `Ctrl+6` 跳转与行号区图标点击跳转） |
| `24-ax.txt` / `29-ax.txt` | 对话框与树的 AX 快照 | 助记符对话框标题、树条目可读证据 |

> 完整 20~33 截图（16 张）留在机器上 `~/favorites-e2e/screenshots/mnemonic-20261203T133235Z/`，
> 本目录只放与本次验收结论直接相关的 4 张 + 断言/步骤文件。
