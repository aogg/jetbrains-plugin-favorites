#!/usr/bin/env bash
# run_in_terminal.sh —— 在「GUI 会话的终端(Terminal)」里执行测试套件
#
# 为什么必须这么做（2026-12-02 实测）：
#   SSH 进程启动的 Peekaboo 运行时拿不到 Screen Recording（TCC 授权只对 GUI 登录会话里的进程生效），
#   于是截图为空、元素级点击失败、部分合成按键不生效。把命令放进 Terminal（GUI 会话）后：
#     peekaboo permissions status --no-remote
#       → Screen Recording: Granted / Accessibility: Granted / Event Synthesizing: Granted
#   因此本脚本的做法是：生成一个 .command 启动器 → `open -a Terminal <启动器>` → 由 Terminal 执行
#   `bash run_all.sh <参数>`，并把 stdout/stderr、退出码、完成标记写到 ~/favorites-e2e/ 下，
#   SSH 侧只负责「触发 + 轮询 + 读日志 + 下载证据」。
#
# 用法（SSH 侧）：
#   bash run_in_terminal.sh --only smoke --wait
#   bash run_in_terminal.sh --case BM-01 --wait
#   bash run_in_terminal.sh                      # 全量（后台，不等）
#   bash run_in_terminal.sh --wait --timeout 3600
#   bash run_in_terminal.sh --close-all          # 关掉本脚本开过的 Terminal 窗口
#
# 产物（固定路径，便于 SSH 轮询）：
#   ~/favorites-e2e/last-run.log    套件完整 stdout/stderr
#   ~/favorites-e2e/last-run.rc     套件退出码（0=无 FAIL）
#   ~/favorites-e2e/last-run.done   完成标记（含 run-id / 起止时间 / 退出码）
#
# 说明：
#   - 启动器里显式 export PATH / LANG（SSH 与 Terminal 的默认环境都不可靠）；
#   - 启动器名带固定前缀 favorites-e2e-run，便于 --close-all 按窗口名精确匹配（不碰用户的其它窗口）；
#   - 轮询用 5s 间隔（SSH 侧调用方也可自行轮询 done 文件）。

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PK_ROOT="$SCRIPT_DIR"

# 与 lib/env.sh 保持一致：PATH 必须补齐（peekaboo 在 node 目录下）
export PATH="/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

OUT_DIR="${PK_RUNS_DIR:-$HOME/favorites-e2e}"
LOG_FILE="$OUT_DIR/last-run.log"
RC_FILE="$OUT_DIR/last-run.rc"
DONE_FILE="$OUT_DIR/last-run.done"
LAUNCHER="$OUT_DIR/favorites-e2e-run.command"
WINDOW_TAG="favorites-e2e-run"

WAIT=0
TIMEOUT=3600
CLOSE_ALL=0
REINSTALL=0
RUN_ID_ARG=""
EVIDENCE_ARG=""
ARGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --wait) WAIT=1; shift ;;
        --timeout) TIMEOUT="$2"; shift 2 ;;
        --close-all) CLOSE_ALL=1; shift ;;
        --reinstall) REINSTALL=1; shift ;;
        --run-id) RUN_ID_ARG="$2"; shift 2 ;;
        --evidence-dir) EVIDENCE_ARG="$2"; shift 2 ;;
        -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
        *) ARGS+=("$1"); shift ;;
    esac
done

ensure_dir() { [ -d "$1" ] || mkdir -p "$1"; }

# ////////////////  关闭本脚本开过的 Terminal 窗口  start  //////////////////
# 按窗口名匹配（Terminal 窗口名 = 执行中的命令路径），只匹配本套件的启动器名
close_run_windows() {
    osascript <<'APPLESCRIPT' 2>/dev/null
tell application "Terminal"
    set closedCount to 0
    repeat with w in (every window)
        try
            set nm to name of w
            if nm contains "favorites-e2e-run" then
                close w saving no
                set closedCount to closedCount + 1
            end if
        end try
    end repeat
    return closedCount
end tell
APPLESCRIPT
}

if [ "$CLOSE_ALL" -eq 1 ]; then
    n="$(close_run_windows || echo 0)"
    printf 'closed_windows=%s\n' "${n:-0}"
    exit 0
fi
# ////////////////  关闭窗口  end  //////////////////

ensure_dir "$OUT_DIR"

# ////////////////  参数透传  start  //////////////////
# run_all.sh 只接受 --only / --case / --no-lock / --restore-global；这里原样透传，
# 但把每个参数做 zsh/bash 通用单引号转义，避免空格与中文被拆开。
quote_arg() {
    printf "'%s'" "$(printf '%s' "$1" | sed -e "s/'/'\\\\''/g")"
}
PASS_ARGS=""
for a in ${ARGS+"${ARGS[@]}"}; do
    PASS_ARGS="$PASS_ARGS $(quote_arg "$a")"
done
if [ -z "${PASS_ARGS// /}" ]; then
    PASS_ARGS=""
fi

RUN_TAG="$(date -u +%Y%m%dT%H%M%SZ)"
if [ -z "$RUN_ID_ARG" ]; then
    RUN_ID_ARG="${PK_RUN_ID:-$RUN_TAG}"
fi
if [ -z "$EVIDENCE_ARG" ]; then
    EVIDENCE_ARG="$PK_ROOT/evidence/$RUN_ID_ARG"
fi
# ////////////////  参数透传  end  //////////////////

# ////////////////  生成启动器  start  //////////////////
# 启动器严格用 zsh（macOS 默认 shell），并自带 PATH/LANG 与「写 rc / done」的收尾逻辑。
cat >"$LAUNCHER" <<LAUNCHER_EOF
#!/bin/zsh
# 由 run_in_terminal.sh 自动生成：在 GUI 会话的本地运行时里跑测试套件（Screen Recording 可用）
export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export PYTHONIOENCODING=utf-8
# GUI 会话标记：lib/pk.sh 据此启用本地运行时（--no-remote）与截图
export PK_GUI_SESSION=1
export PK_LOCAL_RUNTIME=1
export PK_SR=1
export PK_RUN_TAG='$RUN_TAG'
export PK_RUN_ID='$RUN_ID_ARG'
export PK_EVIDENCE_DIR='$EVIDENCE_ARG'
export PK_FORCE_REINSTALL='$REINSTALL'
cd '$PK_ROOT' || exit 97
{
    echo "===== GUI 会话执行开始 ====="
    echo "run_tag: $RUN_TAG"
    echo "launcher: $LAUNCHER"
    echo "cwd: \$(pwd)"
    echo "tty: \$(tty)"
    echo "term_program: \${TERM_PROGRAM:-}"
    echo "start: \$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "args:$PASS_ARGS"
    echo "-----------------------------"
} >'$LOG_FILE' 2>&1
bash './run_all.sh'$PASS_ARGS >>'$LOG_FILE' 2>&1
rc=\$?
{
    echo "-----------------------------"
    echo "end: \$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "exit_code: \$rc"
} >>'$LOG_FILE' 2>&1
echo "\$rc" >'$RC_FILE'
{
    echo "run_tag: $RUN_TAG"
    echo "exit_code: \$rc"
    echo "start: $RUN_TAG"
    echo "end: \$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "log: $LOG_FILE"
} >'$DONE_FILE'
exit \$rc
LAUNCHER_EOF
chmod +x "$LAUNCHER"
# ////////////////  生成启动器  end  //////////////////

# ////////////////  触发  start  //////////////////
rm -f "$DONE_FILE" "$RC_FILE"
printf 'launcher=%s\n' "$LAUNCHER"
open -a Terminal "$LAUNCHER" || {
    printf 'ERROR: open -a Terminal 失败（GUI 会话是否已登录？）\n' >&2
    exit 2
}
printf 'triggered: run_tag=%s log=%s\n' "$RUN_TAG" "$LOG_FILE"
# ////////////////  触发  end  //////////////////

# ////////////////  轮询  start  //////////////////
if [ "$WAIT" -ne 1 ]; then
    exit 0
fi

i=0
while [ "$i" -lt "$TIMEOUT" ]; do
    if [ -f "$DONE_FILE" ]; then
        printf 'done: %s\n' "$DONE_FILE"
        printf 'rc=%s\n' "$(cat "$RC_FILE" 2>/dev/null || echo '?')"
        printf '----- last-run.log (tail 80) -----\n'
        tail -n 80 "$LOG_FILE" 2>/dev/null
        exit "$(cat "$RC_FILE" 2>/dev/null || echo 1)"
    fi
    sleep 5
    i=$((i + 5))
done
printf 'TIMEOUT: %ss 内未出现 done 文件（%s）\n' "$TIMEOUT" "$DONE_FILE" >&2
exit 3
# ////////////////  轮询  end  //////////////////
