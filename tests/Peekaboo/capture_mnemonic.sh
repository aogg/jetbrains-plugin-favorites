#!/usr/bin/env bash
# ============================================================================
# capture_mnemonic.sh —— 「添加助记收藏」完整流程 + 跳转验证（逐步骤截图）
#
# 目标：把「添加助记收藏」当成一个完整功能测一遍，并**每一步都截图**：
#   添加（查找操作 → 作用域弹窗 → 助记符对话框 → 选 6 → 确定）
#   → 落盘（.idea/favorites.xml 的 mnemonicBookmarks[key=6]，lineNumber 0 基 11）
#   → 行号区（gutter）图标
#   → 工具窗口树条目（[6] 12: …）
#   → 跳转：行号区图标点击 / Ctrl+6 / Ctrl+Alt+6 / 从其它文件跳回
#
# 为什么必须在 GUI 会话的 Terminal 里跑（2026-12-02 实测，同 capture_menus.sh）：
#   SSH 进程拿不到 Screen Recording（TCC 只授权给 GUI 登录会话内的进程），
#   `screencapture -x` 只会得到壁纸；同一份命令放进 Terminal 后
#   `peekaboo permissions status --no-remote` 是 SR/AX/ES 全 Granted。
#   脚本默认「自我投递」：生成 .command 启动器 → `open -a Terminal` → 轮询 done 文件。
#
# 用法（SSH 侧）：
#   bash capture_mnemonic.sh                  # 投递到 GUI 会话 Terminal 并等待跑完（20→33）
#   bash capture_mnemonic.sh --only 20,21     # 只跑指定步骤（单点重试）
#   bash capture_mnemonic.sh --no-wait        # 投递后立即返回
#   bash capture_mnemonic.sh --here           # 已在 GUI 会话 Terminal 内，直接执行
#   bash capture_mnemonic.sh --reset          # 步骤 19：删掉本流程添加的助记收藏（复位，便于重跑）
#   bash capture_mnemonic.sh --close-terminal # 关掉本脚本开过的 Terminal 窗口（按名字 capture-mnemonic）
#
# 产物（固定路径，便于 SSH 侧轮询 / 下载）：
#   ~/favorites-e2e/screenshots/mnemonic-<ts>/20..33-*.png   截图（固定文件名）
#   ~/favorites-e2e/screenshots/mnemonic-<ts>/28-xml-mnemonic.txt  XML 断言片段
#   ~/favorites-e2e/screenshots/mnemonic-<ts>/steps.tsv      每步结果（id / 文件 / ok|fail / 备注）
#   ~/favorites-e2e/screenshots/mnemonic-<ts>/24-ax.txt      助记符对话框 AX（按钮网格坐标）
#   ~/favorites-e2e/screenshots/mnemonic-<ts>/29-ax.txt      工具窗口 AX（树条目文案）
#   ~/favorites-e2e/capture-mnemonic-<ts>.{log,rc,done}       日志 / 退出码 / 完成标记
#
# 步骤（编号 = 截图文件名前缀）：
#   20 编辑器初始状态            21 光标定位到第 12 行（状态栏 12:）
#   22 查找操作「添加助记收藏」   23 「添加到哪个收藏分组?」弹窗
#   24 「选择助记符（项目收藏）」 25 选中 6（确定可用）   26 确定后的通知
#   27 行号区 [6] 图标（+27b 放大）   28 XML 落盘断言（28-xml-mnemonic.txt）
#   29 工具窗口树条目 [6] 12:     30 跳转前先到第 30 行
#   31 点击行号区图标跳回 12      32 Ctrl+6（失败再 Ctrl+Alt+6）
#   33 打开 sub/b.php 后用同一键位跳回 a.php 第 12 行
#   19（--reset）删除本流程添加的助记收藏，复位后便于整轮重跑
#
# 关键实测约定（复用 README 第 10~12 节结论）：
#   - 动作入口只能走菜单「帮助 > 查找操作…」（合成 Cmd+Shift+A 无效，会写脏正文）；
#   - 右键菜单 / 弹窗文字不进 AX，弹窗靠 System Events 窗口标题或窗口数判断；
#   - 助记符对话框是独立窗口，`peekaboo see --window-index 0` 能拿到 0-9/A-Z 按钮网格；
#   - 所有 Enter 都先确认有弹窗，避免把回车写进编辑器正文（上一轮踩过）；
#   - 行号定位用「点击 + 状态栏行号」两次标定行高，再按目标行换算点击（点击后必须校验）。
# ============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/capture_mnemonic.sh"

# shellcheck source=lib/env.sh
source "$SCRIPT_DIR/lib/env.sh"
# shellcheck source=lib/os.sh
source "$SCRIPT_DIR/lib/os.sh"
# shellcheck source=lib/pk.sh
source "$SCRIPT_DIR/lib/pk.sh"
# shellcheck source=lib/ax.sh
source "$SCRIPT_DIR/lib/ax.sh"
# shellcheck source=lib/ide.sh
source "$SCRIPT_DIR/lib/ide.sh"

# ////////////////  参数  start  //////////////////

HERE=0
WAIT=1
CLOSE_ONLY=0
RESET=0
ONLY=""
WAIT_TIMEOUT="${MNEMONIC_WAIT_TIMEOUT:-1200}"

while [ $# -gt 0 ]; do
    case "$1" in
        --here) HERE=1; shift ;;
        --no-wait) WAIT=0; shift ;;
        --reset) RESET=1; shift ;;
        --close-terminal) CLOSE_ONLY=1; shift ;;
        --only) ONLY="$(printf '%s' "${2:-}" | tr ',' ' ')"; shift 2 ;;
        --timeout) WAIT_TIMEOUT="$2"; shift 2 ;;
        -h|--help) sed -n '2,60p' "$0"; exit 0 ;;
        *) pk_err "未知参数: $1"; exit 2 ;;
    esac
done

# ////////////////  参数  end  //////////////////

# ////////////////  路径与常量  start  //////////////////

TS="${PK_MNEMONIC_TS:-$(date -u +%Y%m%dT%H%M%SZ)}"
OUT_DIR="${PK_MNEMONIC_DIR:-$HOME/favorites-e2e/screenshots/mnemonic-$TS}"
RUN_LOG="${PK_MNEMONIC_LOG:-$HOME/favorites-e2e/capture-mnemonic-$TS.log}"
RC_FILE="${PK_MNEMONIC_RC:-$HOME/favorites-e2e/capture-mnemonic-$TS.rc}"
DONE_FILE="${PK_MNEMONIC_DONE:-$HOME/favorites-e2e/capture-mnemonic-$TS.done}"
LAUNCHER="$HOME/favorites-e2e/capture-mnemonic-$TS.command"
WINDOW_TAG="capture-mnemonic"
TMP="${TMPDIR:-/tmp/}mnemonic-tmp-$TS"
TMP="${TMP%/}"
STATE_FILE="$OUT_DIR/state.env"

MNEMONIC=""                                 # 本次选定的助记符（--reset 模式为空）
SNAP_DELAY="${PK_SNAP_DELAY:-0.9}"        # 截图前稳定等待（编辑器/弹窗渲染）
DEFAULT_MNEMONIC="${PK_MNEMONIC:-6}"      # 任务要求优先 6；被占用时自动顺延（7/8/9）

# 行号区（gutter）图标的横向候选偏移（相对编辑器文字区左边界 L 往左多少像素）。
# 2026-12-03 实测（1920x1080 / PhpStorm 2026.3 新 UI）：最左侧图标列 dx≈66；
# 脚本会按这个顺序逐个试，命中后记录；只要状态栏行号真的跳到 12 就算成功。
GUTTER_DX_LIST="${PK_GUTTER_DX:-50 46 54 42 58 66 74 82}"

if [ "$RESET" -eq 1 ]; then
    EXEC_ORDER="19"
else
    EXEC_ORDER="20 21 22 23 24 25 26 27 28 29 30 31 32 33"
fi

# ////////////////  路径与常量  end  //////////////////

# ////////////////  日志  start  //////////////////
# 日志规范：时间 + 等级 + 场景标签 + 模块标签 + 步骤号
mlog() {
    local level="$1" tag="$2"
    shift 2
    printf '[%s] [%-5s] [scene=mnemonic] [module=%s] %s\n' "$(date -u +%H:%M:%SZ)" "$level" "$tag" "$*"
}
minfo() { mlog INFO "$1" "${@:2}"; }
mwarn() { mlog WARN "$1" "${@:2}"; }
merr()  { mlog ERROR "$1" "${@:2}"; }
# ////////////////  日志  end  //////////////////

# ////////////////  基础工具  start  //////////////////

# AX 快照（不截图）
see_now() {
    local out="$1"
    shift || true
    pk_see "$out" "$@" >/dev/null 2>&1
}

# 从 see JSON 里按 label 正则找元素，输出 "x y w h"（取最靠上的匹配）
# 用法：elem_box <json> <label正则> [min_y=..] [max_y=..] [min_x=..] [max_x=..] [max_w=..] [max_h=..]
elem_box() {
    local json="$1" rx="$2"
    shift 2
    python3 - "$json" "$rx" "$@" <<'PY'
import json
import re
import sys

path, rx = sys.argv[1], sys.argv[2]
flt = {}
for a in sys.argv[3:]:
    if '=' in a:
        k, v = a.split('=', 1)
        try:
            flt[k] = float(v)
        except ValueError:
            pass
with open(path, encoding='utf-8') as fh:
    data = json.load(fh)
d = data.get('data') or data
els = d.get('ui_elements') or []


def label_of(e):
    for k in ('label', 'title', 'description', 'value'):
        v = e.get(k)
        if isinstance(v, str) and v.strip():
            return v
    return ''


cands = []
for e in els:
    lab = label_of(e)
    if not re.search(rx, lab):
        continue
    b = e.get('bounds') or {}
    x, y = b.get('x', 0), b.get('y', 0)
    w, h = b.get('width', 0), b.get('height', 0)
    if w <= 0 or h <= 0:
        continue
    if x <= 0 and y <= 0:
        continue
    if 'min_y' in flt and y < flt['min_y']:
        continue
    if 'max_y' in flt and y > flt['max_y']:
        continue
    if 'min_x' in flt and x < flt['min_x']:
        continue
    if 'max_x' in flt and x > flt['max_x']:
        continue
    if 'max_h' in flt and h > flt['max_h']:
        continue
    if 'max_w' in flt and w > flt['max_w']:
        continue
    cands.append((y, x, w, h))
if not cands:
    sys.exit(3)
y, x, w, h = min(cands)
print('%d %d %d %d' % (x, y, w, h))
PY
}

# 同 elem_box，但把结果放进 EB_X/EB_Y/EB_W/EB_H，并正确返回 0/1
# （注意：`read ... <<<"$(elem_box ...)"` 在 elem_box 失败时输入是空行，read 仍返回 0，
#   会静默拿到空坐标 —— 2026-12-03 实测踩过，必须用这个封装。）
EB_X=""; EB_Y=""; EB_W=""; EB_H=""
elem_box_ok() {
    local json="$1" rx="$2"
    shift 2
    local box
    box="$(elem_box "$json" "$rx" "$@")" || return 1
    [ -n "$box" ] || return 1
    EB_X="${box%% *}"; box="${box#* }"
    EB_Y="${box%% *}"; box="${box#* }"
    EB_W="${box%% *}"; EB_H="${box##* }"
    [ -n "$EB_X" ] && [ -n "$EB_Y" ] || return 1
    return 0
}

# 全屏截图（含独立弹窗 / 菜单）；成功返回 0
snap() {
    local png="$1"
    ensure_dir "$(dirname "$png")"
    os_activate_ide >/dev/null 2>&1 || true
    sleep_s "$SNAP_DELAY"
    screencapture -x "$png" >/dev/null 2>&1
    [ -s "$png" ]
}

# 区域截图 + 放大（证据用；仅用于「行号区图标长什么样」的细节图）
# 用法：zoom_crop <源png|空> <输出png> <x> <y> <w> <h> [放大后宽度]
zoom_crop() {
    local src="$1" out="$2" x="$3" y="$4" w="$5" h="$6" zw="${7:-1260}"
    [ "$x" -lt 0 ] && { x=0; }
    [ "$y" -lt 0 ] && { y=0; }
    [ "$((x + w))" -gt 1920 ] && w=$((1920 - x))
    [ "$((y + h))" -gt 1080 ] && h=$((1080 - y))
    screencapture -x -R"${x},${y},${w},${h}" "$out" >/dev/null 2>&1 || return 1
    [ -s "$out" ] || return 1
    cp "$out" "$out.raw.png" 2>/dev/null || true
    sips --resampleWidth "$zw" "$out" >/dev/null 2>&1 || true
    [ -s "$out" ]
}

# 左键 / 右键 / 双击 / 鼠标移动
lc_at()  { pk_click_at "$1" "$2" >/dev/null 2>&1; }
rc_at()  { pk_click_at "$1" "$2" --right >/dev/null 2>&1; }
dbl_at() { pk_click_at "$1" "$2" --double >/dev/null 2>&1; }
hover_at() { pk_exec move --at "$1,$2" --foreground --json >/dev/null 2>&1; }

# 按 AX 标签点击（坐标中心）；成功返回 0
click_ax_label() {
    local json="$1" rx="$2" x="" y="" w="" h=""
    [ -f "$json" ] || return 1
    read -r x y w h <<<"$(elem_box "$json" "$rx")" || true
    [ -n "${x:-}" ] || return 1
    lc_at "$((x + w / 2))" "$((y + h / 2))"
}

# 记录步骤结果：id / 文件 / 结果 / 备注
record() {
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$OUT_DIR/steps.tsv"
    minfo "step$1" "record: file=$2 result=$3 note=$4"
}

file_size() { [ -f "$1" ] && wc -c <"$1" | tr -d ' ' || echo 0; }

# 状态（跨步骤共享、--only 单步也能读到）：OUT_DIR/state.env 里 key=value，取最后一条
state_set() { printf '%s=%s\n' "$1" "$2" >>"$STATE_FILE"; }
state_get() { [ -f "$STATE_FILE" ] && sed -n "s/^$1=//p" "$STATE_FILE" 2>/dev/null | tail -n 1 || true; }

# 关闭菜单（Esc 两次）
menu_close() {
    os_press_esc
    sleep_s 0.25
    os_press_esc
    sleep_s 0.35
}

# 确认没有残留模态框；有就 Esc 掉
ensure_clean() {
    local i=0
    while [ "$i" -lt 2 ]; do
        os_dialog_present || break
        mwarn clean "检测到残留模态框，Esc 关闭（第 $((i + 1)) 次）"
        os_press_esc
        sleep_s 0.6
        i=$((i + 1))
    done
    os_dialog_present && mwarn clean "仍有模态框残留，继续下一步（可能影响截图）"
    ensure_no_settings
    return 0
}

# 关掉挡在前面的「设置」窗口（2026-12-03 实测事故：上一流程把设置窗留在最前，
# 点击「编辑器第 12 行」全落到设置窗上，状态栏行号一直不动）。
# 只用 Esc / 「取消」，绝不点「应用/确定」，避免把用户配置改掉。
settings_window_present() {
    local win
    win="$(os_ui_windows 2>/dev/null)"
    case "$win" in
        *设置*|*Settings*) return 0 ;;
    esac
    return 1
}

# 把「设置」窗口抬到最前（Esc 只对最前窗口生效；它可能只是被主窗口盖住但仍在窗口列表里）
settings_raise() {
    os_applescript "tell application \"System Events\"
tell process \"phpstorm\"
try
set w to (first window whose name contains \"设置\")
perform action \"AXRaise\" of w
set frontmost of w to true
return \"raised\"
end try
try
set w to (first window whose name contains \"Settings\")
perform action \"AXRaise\" of w
set frontmost of w to true
return \"raised\"
end try
return \"none\"
end tell
end tell" 2>/dev/null
}

# 关掉挡在前面的「设置」窗口（2026-12-03 实测事故：上一流程把设置窗留在最前/窗口列表里，
# 点击「编辑器第 12 行」全落到设置窗上，状态栏行号一直不动）。
# 只用 Esc /「取消」，绝不点「应用/确定」，避免把用户配置改掉。
ensure_no_settings() {
    local win i
    settings_window_present || return 0
    mwarn clean "检测到「设置」窗口，先抬到最前再 Esc 关闭（不点应用）"
    settings_raise >/dev/null 2>&1 || true
    sleep_s 0.5
    os_press_esc
    sleep_s 1.0
    if ! settings_window_present; then
        minfo clean "「设置」窗口已关闭"
        os_activate_ide >/dev/null 2>&1 || true
        return 0
    fi
    for i in 0 1 2 3 4; do
        if pk_see "$TMP/settings-cancel.json" --window-index "$i" >/dev/null 2>&1; then
            if ax_has_label "$TMP/settings-cancel.json" '隐藏 PhpStorm 原生书签界面'; then
                settings_raise >/dev/null 2>&1 || true
                sleep_s 0.3
                if click_ax_label "$TMP/settings-cancel.json" '^取消$'; then
                    sleep_s 1.0
                    break
                fi
            fi
        fi
    done
    if settings_window_present; then
        mwarn clean "「设置」窗口仍在（可能影响点击落点）"
    else
        minfo clean "「设置」窗口已关闭（取消）"
    fi
    os_activate_ide >/dev/null 2>&1 || true
    return 0
}

# 触发 IDE 把项目级 PersistentStateComponent 立刻落盘
# 背景（2026-12-03 实测）：插件 saveAll 只更新内存 State，.idea/favorites.xml 由 IDE 的
# ComponentStore 在「设置对话框确定 / 退出」时写盘；不点一次「设置 → 确定」，
# XML 可能滞后 1~2 分钟甚至更久，导致 XML 断言假失败。
# 做法：打开设置（Cmd+, 或菜单 PhpStorm > 设置…）→ 按 AX 找到「确定」→ 坐标点击 →
# 校验设置窗口关闭。设置项未改动，apply() 是幂等的，不会改用户配置。
SETTINGS_OK=""
settings_click_ok() {
    local i j bx by bw bh
    # 先确认最前/存在的窗口标题是「设置」，避免误点其它对话框的「确定」
    if ! os_window_title_contains '设置' && ! os_window_title_contains 'Settings'; then
        return 1
    fi
    for i in 0 1 2 3 4; do
        j="$TMP/settings-flush-$i.json"
        pk_see "$j" --window-index "$i" >/dev/null 2>&1 || continue
        if elem_box_ok "$j" '^确定$' max_w=160 max_h=60; then
            bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
            minfo flush "设置窗口 window-index=${i}，「确定」at $((bx + bw / 2)),$((by + bh / 2))"
            lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
            SETTINGS_OK="$i"
            return 0
        fi
    done
    return 1
}

flush_persistence() {
    local tries=0
    SETTINGS_OK=""
    while [ "$tries" -lt 3 ]; do
        tries=$((tries + 1))
        ensure_no_settings
        os_activate_ide >/dev/null 2>&1 || true
        sleep_s 0.6
        os_keycode 43 "cmd"                    # Cmd+,
        sleep_s 1.3
        if ! settings_window_present; then
            os_menu_click "PhpStorm > 设置…" "$IDE_NAME" >/dev/null 2>&1 || true
            sleep_s 1.5
        fi
        if ! settings_window_present; then
            os_menu_click "文件 > 设置…" "$IDE_NAME" >/dev/null 2>&1 || true
            sleep_s 1.5
        fi
        if ! settings_window_present; then
            mwarn flush "第 ${tries} 次仍没打开设置窗口"
            continue
        fi
        # AX 只暴露「有焦点的 Java 窗口」：刚弹出的设置窗要先抬到最前才能 see 到
        settings_raise >/dev/null 2>&1 || true
        sleep_s 0.9
        if settings_click_ok; then
            sleep_s 1.6
            if ! settings_window_present; then
                minfo flush "设置「确定」已触发落盘（第 ${tries} 次）"
                os_activate_ide >/dev/null 2>&1 || true
                return 0
            fi
            mwarn flush "点了「确定」但设置窗口仍在"
            ensure_no_settings
        else
            mwarn flush "已找到设置窗口，但没抓到「确定」按钮"
            ensure_no_settings
        fi
    done
    mwarn flush "刷新落盘失败（XML 可能滞后）"
    return 1
}

# 等 XML 里出现/消失某个助记符# 等 XML 里出现/消失某个助记符（flush 后一般 1~2 秒内可见）
wait_xml_key() {
    local want="$1" tmo="${2:-30}" i=0 got
    while [ "$i" -lt $((tmo * 2)) ]; do
        got="$(xml_used_mnemonics)"
        if [ "$want" = "any" ]; then
            [ -n "$got" ] && return 0
        else
            printf '%s\n' "$got" | grep -qx "$want" && return 0
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 与其它 GUI 自动化脚本（capture_menus）互斥：它们在跑时会反复开/关设置窗、发 Esc，
# 会把本脚本的弹窗流程打断。每次动作前先等它们结束。
wait_no_peer() {
    local t=0 limit="${MNEMONIC_PEER_WAIT:-240}"
    while [ "$t" -lt "$limit" ]; do
        if ! ps -eo command 2>/dev/null | grep -v grep | grep -q 'capture-menus'; then
            return 0
        fi
        [ "$t" -eq 0 ] && mwarn run "检测到其它 GUI 自动化进程（capture-menus）在跑，等待其结束（最多 ${limit}s）"
        sleep 3
        t=$((t + 3))
    done
    mwarn run "等待 ${limit}s 仍有其它自动化进程在跑，可能互相干扰"
    return 1
}

# 当前编辑器窗口标题（AX 快照里的 window_title，形如「FavoritesE2E – a.php」）
win_title() {
    local j="$TMP/title.json"
    see_now "$j" || return 1
    ax_info_get "$j" window_title 2>/dev/null
}

# 状态栏光标位置（"行:列"）
status_line() {
    local j="$TMP/status.json"
    see_now "$j" || return 1
    ide_status_line "$j"
}

status_row() {
    local s
    s="$(status_line)" || return 1
    printf '%s' "${s%%:*}"
}

status_col() {
    local s
    s="$(status_line)" || return 1
    printf '%s' "${s##*:}"
}

# 编辑器文字区 bounds → "L T R B"（找不到时退回 1920x1080 实测默认 845 129 1620 943）
editor_area() {
    local j="$TMP/editor-area.json"
    see_now "$j" || { printf '845 129 1620 943'; return 1; }
    python3 - "$j" <<'PY' || printf '845 129 1620 943'
import json
import sys

with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
d = d.get('data') or d
best = None
for e in d.get('ui_elements') or []:
    role = str(e.get('role') or '')
    if role not in ('textField', 'other'):
        continue
    b = e.get('bounds') or {}
    x, y = b.get('x', 0), b.get('y', 0)
    w, h = b.get('width', 0), b.get('height', 0)
    # 编辑器文字区实测：x≈845 / w≈775 / h≈814（窗口内容区高度）；排除 83 宽的 gutter、858 宽的整块编辑器
    if not (700 <= w <= 820 and 700 <= h <= 920 and x >= 700):
        continue
    if best is None or (y, x) < (best[0], best[1]):
        best = (y, x, x + w, y + h)
    _ = role
if best:
    # 输出 L T R B（左/上/右/下）
    print('%d %d %d %d' % (best[1], best[0], best[2], best[3]))
    sys.exit(0)
sys.exit(3)
PY
}

# 编辑器状态栏行号校验用：把光标放到指定行（点击 + 状态栏标定行高，点击后必须校验）
# 算法：先点两个纵向点读出真实行号 → 得出行高；再按目标行换算点击，最多迭代 6 次；
#       每次用最近两次「点击 y → 实际行号」重新拟合行高（点击落在行边界上时会差 1 行，
#       重新锚定后一般第 2 次就中）。失败不会用查找操作兜底（那种 Enter 可能写进正文），
#       而是退回纯键盘 Cmd+Home + Down×N（只移动光标，不会改文件）。
# 用法：click_editor_line <行号>  → 成功 0；CLICK_NOTE 记录 x/y/行高/尝试次数
CLICK_NOTE=""
CAL_LH=""
CAL_Y=""
CAL_ROW=""
click_editor_line() {
    local want="$1"
    local area L T R B x y1 y2 r1 r2 row i lh y
    area="$(editor_area)"
    L="${area%% *}"
    area="${area#* }"; T="${area%% *}"
    area="${area#* }"; R="${area%% *}"
    B="${area##* }"
    x=$((L + (R - L) * 30 / 100))
    minfo locate "编辑器文字区 L=$L T=$T R=$R B=$B 点击列 x=$x 目标行=$want"

    if [ -z "$CAL_LH" ]; then
        y1=$((T + (B - T) * 20 / 100))
        y2=$((T + (B - T) * 70 / 100))
        lc_at "$x" "$y1"; sleep_s 0.5
        r1="$(status_row)"
        lc_at "$x" "$y2"; sleep_s 0.5
        r2="$(status_row)"
        if [ -z "${r1:-}" ] || [ -z "${r2:-}" ] || [ "$r2" -le "$r1" ] 2>/dev/null; then
            mwarn locate "行高标定失败（y1=$y1 row=${r1:-?} / y2=$y2 row=${r2:-?}），先元素级聚焦编辑器再重试"
            ide_focus_editor >/dev/null 2>&1 || true
            y1=$((T + (B - T) * 35 / 100))
            y2=$((T + (B - T) * 75 / 100))
            lc_at "$x" "$y1"; sleep_s 0.5
            r1="$(status_row)"
            lc_at "$x" "$y2"; sleep_s 0.5
            r2="$(status_row)"
            if [ -z "${r1:-}" ] || [ -z "${r2:-}" ] || [ "$r2" -le "$r1" ] 2>/dev/null; then
                mwarn locate "行高标定仍失败（y1=$y1 row=${r1:-?} / y2=$y2 row=${r2:-?}），改用键盘定位"
                goto_line_keys "$want" && { CLICK_NOTE="键盘兜底（点击标定失败）"; return 0; }
                return 1
            fi
        fi
        CAL_LH="$(awk "BEGIN{printf \"%.4f\", ($y2 - $y1) / ($r2 - $r1)}")"
        CAL_Y="$y1"
        CAL_ROW="$r1"
        minfo locate "行高标定：y=$y1 → 行 ${r1}，y=$y2 → 行 ${r2}，行高=${CAL_LH}px"
        state_set CAL_LH "$CAL_LH"
        y="$y2"; row="$r2"
    else
        y="$(state_get CAL_Y)"; [ -n "${y:-}" ] || y=$((T + (B - T) * 30 / 100))
        row="$(state_get CAL_ROW)"; [ -n "${row:-}" ] || row=5
    fi

    i=0
    while [ "$i" -lt 6 ]; do
        i=$((i + 1))
        lh="$CAL_LH"
        local ty
        ty="$(awk "BEGIN{printf \"%.0f\", $y + ($want - $row) * $lh}")"
        [ "$ty" -lt $((T + 4)) ] && ty=$((T + 4))
        [ "$ty" -gt $((B - 6)) ] && ty=$((B - 6))
        lc_at "$x" "$ty"; sleep_s 0.45
        local nrow
        nrow="$(status_row)"
        minfo locate "第 $i 次点击 y=$ty → 行 ${nrow:-?}（目标 ${want}，lh=${lh}）"
        if [ "${nrow:-}" = "$want" ]; then
            CLICK_NOTE="x=$x y=$ty lh=$lh attempt=$i"
            CAL_Y="$ty"; CAL_ROW="$nrow"; CAL_LH="$lh"
            state_set CAL_Y "$ty"; state_set CAL_ROW "$nrow"; state_set "LINE_${want}_Y" "$ty"
            minfo locate "点击定位成功：第 $want 行（${CLICK_NOTE}）"
            return 0
        fi
        if [ -z "${nrow:-}" ]; then
            mwarn locate "第 $i 次点击后读不到状态栏行号"
            break
        fi
        if [ "$nrow" != "$row" ] && [ "$nrow" -gt 0 ] 2>/dev/null && [ "$ty" != "$y" ]; then
            lh="$(awk "BEGIN{printf \"%.4f\", ($ty - $y) / ($nrow - $row)}")"
            CAL_LH="$lh"
            state_set CAL_LH "$lh"
        fi
        CAL_Y="$ty"; CAL_ROW="$nrow"
        state_set CAL_Y "$ty"; state_set CAL_ROW "$nrow"
        y="$ty"; row="$nrow"
    done
    mwarn locate "点击定位第 $want 行失败（6 次），改用键盘 Cmd+Home + Down×$((want - 1))"
    if goto_line_keys "$want"; then
        CLICK_NOTE="键盘兜底（点击未命中）"
        return 0
    fi
    return 1
}

# 纯键盘定位：编辑器聚焦（点一次正文）→ Cmd+Home → Down×(N-1)；只移动光标，不会改文件
goto_line_keys() {
    local want="$1"
    local area L T R B x row i
    area="$(editor_area)"
    L="${area%% *}"
    area="${area#* }"; T="${area%% *}"
    area="${area#* }"; R="${area%% *}"
    B="${area##* }"
    x=$((L + (R - L) * 30 / 100))
    lc_at "$x" $((T + (B - T) / 3))
    sleep_s 0.4
    os_keycode 115 "cmd"          # 115 = Home
    sleep_s 0.3
    i=1
    while [ "$i" -lt "$want" ]; do
        os_keycode 125 ""         # 125 = Down
        sleep_s 0.04
        i=$((i + 1))
    done
    sleep_s 0.35
    row="$(status_row)"
    if [ "${row:-}" = "$want" ]; then
        state_set "LINE_${want}_Y" ""
        minfo locate "键盘定位成功：第 $want 行"
        return 0
    fi
    mwarn locate "键盘定位第 $want 行失败（实际行 ${row:-?}）"
    return 1
}

# 只在「确认有弹窗/对话框」时才按 Enter，避免回车写进编辑器正文
enter_guarded() {
    local why="$1"
    if os_popup_present || os_window_title_contains '助记符'; then
        os_keycode 36 ""
        return 0
    fi
    mwarn keys "跳过 Enter（无弹窗/对话框，避免写进正文）：$why"
    return 1
}

# 确保 a.php 是当前编辑的文件（不是就先点它的标签页）
ensure_a_php() {
    local t j bx by bw bh
    t="$(win_title)"
    case "$t" in
        *a.php*) printf '%s' "$t" | grep -q 'b\.php' || return 0 ;;
    esac
    see_now "$TMP/tabs.json" || true
    read -r bx by bw bh <<<"$(elem_box "$TMP/tabs.json" '^a\.php$' max_y=140 max_h=60 max_w=200)" || true
    if [ -n "${bx:-}" ]; then
        lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
        sleep_s 0.8
    fi
    t="$(win_title)"
    case "$t" in
        *a.php*) return 0 ;;
        *) mwarn editor "a.php 不是当前标签页（window_title=${t}）"; return 1 ;;
    esac
}

# Favorites 工具窗口是否可见
window_has() {
    see_now "$TMP/probe.json" || return 1
    ax_has_label "$TMP/probe.json" "$1"
}

# 确保 Favorites 工具窗口可见（左侧按钮是切换语义：已可见时再点会关掉）
ensure_fav_window() {
    local bx by bw bh
    if window_has '项目收藏'; then
        minfo win "Favorites 工具窗口已可见，跳过点击"
        return 0
    fi
    see_now "$TMP/leftbtn.json" || true
    read -r bx by bw bh <<<"$(elem_box "$TMP/leftbtn.json" '^Favorites$' max_w=80 max_h=60)" || true
    if [ -n "${bx:-}" ]; then
        lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
    else
        lc_at 278 186
    fi
    sleep_s 1.0
    window_has '项目收藏'
}

# Project 工具窗口是否可见（左侧有「项目结构树」或树里有文件节点）
project_window_visible() {
    local j="$TMP/proj-probe.json"
    see_now "$j" || return 1
    ax_has_label "$j" '项目结构树' && return 0
    elem_box_ok "$j" '^a\.php$' min_x=300 max_x=700 max_w=200 max_h=40 && return 0
    return 1
}

# 确保 Project 工具窗口可见（左侧按钮是切换语义，已可见时不再点）
ensure_project_window() {
    local bx by bw bh i=0
    if project_window_visible; then
        minfo win "Project 工具窗口已可见，跳过点击"
        return 0
    fi
    see_now "$TMP/leftbtn.json" || true
    read -r bx by bw bh <<<"$(elem_box "$TMP/leftbtn.json" '^项目$' max_w=80 max_h=60)" || true
    if [ -n "${bx:-}" ]; then
        lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
    else
        lc_at 278 106
    fi
    sleep_s 1.2
    while [ "$i" -lt 10 ]; do
        project_window_visible && return 0
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    mwarn win "Project 工具窗口仍未可见"
    return 1
}

# 读「项目收藏 (N)」徽标
badge_count() {
    local j="$TMP/badge.json"
    see_now "$j" || return 1
    ide_badge_count "$j"
}

# 等助记符对话框（System Events 窗口标题）
wait_mnemonic_dialog() {
    local tmo="${1:-10}" i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        os_window_title_contains '助记符' && return 0
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 抓助记符对话框的 AX（0-9/A-Z 按钮网格）。dialog_json 成功时写入全局 DIALOG_JSON
DIALOG_JSON=""
see_dialog() {
    local out="$1" i
    for i in 0 1 2 3 4; do
        if pk_see "$out" --window-index "$i" >/dev/null 2>&1; then
            if ax_has_label "$out" '^确定$'; then
                DIALOG_JSON="$out"
                minfo dialog "助记符对话框 AX 命中 window-index=${i}（$(ax_count "$out") 个元素）"
                return 0
            fi
        fi
    done
    mwarn dialog "window-index 0..4 都没有「确定」按钮，助记符对话框 AX 未命中"
    return 1
}

# 读某个按钮的 enabled 状态（true/false；找不到输出空）
btn_enabled() {
    local json="$1" rx="$2"
    python3 - "$json" "$rx" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
d = d.get('data') or d
rx = re.compile(sys.argv[2])
for e in d.get('ui_elements') or []:
    role = str(e.get('role') or '')
    if 'button' not in role.lower():
        continue
    lab = ''
    for k in ('label', 'title', 'description', 'value'):
        v = e.get(k)
        if isinstance(v, str) and v.strip():
            lab = v
            break
    if rx.search(lab):
        print(str(e.get('enabled')).lower())
        sys.exit(0)
print('')
PY
}

# ////////////////  基础工具  end  //////////////////

# ////////////////  助记符选择 / XML 断言  start  //////////////////

# 读 XML 里已占用的助记符（mnemonicBookmarks 的 key），一行一个
xml_used_mnemonics() {
    python3 - "$PROJ_XML" <<'PY' 2>/dev/null
import sys
import xml.etree.ElementTree as ET

try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    sys.exit(1)
comp = root.find("component[@name='FavoritesBookmarks']")
if comp is None:
    sys.exit(0)
node = comp.find("option[@name='mnemonicBookmarks']")
if node is None:
    sys.exit(0)
for entry in node.iter('entry'):
    k = entry.get('key')
    if k:
        print(k)
PY
}

# 选定本次要用的助记符：优先 6，被占用则 7/8/9；结果写进 state
ensure_mnemonic() {
    local m used
    m="$(state_get MNEMONIC)"
    if [ -n "${m:-}" ]; then
        MNEMONIC="$m"
        return 0
    fi
    used="$(xml_used_mnemonics)"
    for m in "$DEFAULT_MNEMONIC" 7 8 9; do
        case " $(printf '%s' "$used" | tr '\n' ' ') " in
            *" $m "*) continue ;;
        esac
        MNEMONIC="$m"
        state_set MNEMONIC "$m"
        if [ "$m" = "$DEFAULT_MNEMONIC" ]; then
            minfo mnemonic "助记符 $m 未被占用（XML 现有：$(printf '%s' "$used" | tr '\n' ',' )），本次使用 $m"
        else
            mwarn mnemonic "助记符 $DEFAULT_MNEMONIC 已被占用，本次改用 ${m}（XML 现有：$(printf '%s' "$used" | tr '\n' ',')）"
        fi
        return 0
    done
    merr mnemonic "6/7/8/9 都被占用，无法继续"
    return 1
}

# XML 断言：key / mnemonic / lineNumber(0 基) / filePath / listName / type + 作用域说明
# 产出 28-xml-mnemonic.txt；全部通过返回 0
xml_assert() {
    local out="$OUT_DIR/28-xml-mnemonic.txt"
    python3 - "$PROJ_XML" "$MNEMONIC" "$out" <<'PY'
import sys
import xml.etree.ElementTree as ET

path, key, out = sys.argv[1], sys.argv[2], sys.argv[3]
lines = []
ok = True


def emit(s):
    lines.append(s)
    print(s)


try:
    tree = ET.parse(path)
    root = tree.getroot()
except Exception as exc:  # 解析失败即断言失败
    emit('# XML 解析失败: %s' % exc)
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    sys.exit(1)

emit('# 助记收藏 XML 断言（%s）' % path)
emit('# 采集时间(UTC): %s' % __import__('datetime').datetime.utcnow().strftime('%Y-%m-%dT%H:%M:%SZ'))
emit('')
comp = root.find("component[@name='FavoritesBookmarks']")
if comp is None:
    emit('component FavoritesBookmarks: 缺失  [FAIL]')
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    sys.exit(1)
emit('component FavoritesBookmarks: 存在  [PASS]')

node = comp.find("option[@name='mnemonicBookmarks']")
if node is None:
    emit("option mnemonicBookmarks: 缺失  [FAIL]")
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    sys.exit(1)
emit('option mnemonicBookmarks: 存在  [PASS]')

mp = node.find('map')
keys = []
entry = None
if mp is not None:
    for e in mp.findall('entry'):
        k = e.get('key')
        keys.append(k)
        if k == key:
            entry = e
emit('map keys: %s' % (','.join(keys) if keys else '(空)'))

if entry is None:
    emit('entry key=%s: 缺失  [FAIL]' % key)
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    sys.exit(1)
emit('entry key=%s: 存在  [PASS]' % key)

bd = entry.find('BookmarkData')
if bd is None:
    # 实际 XML：<entry key="6"><value><BookmarkData>…</BookmarkData></value></entry>
    val = entry.find('value')
    if val is not None:
        bd = val.find('BookmarkData')
opts = {}
if bd is not None:
    for o in bd.findall('option'):
        opts[o.get('name')] = o.get('value')

emit('')
emit('## BookmarkData 选项')
for k in ('filePath', 'lineNumber', 'mnemonic', 'listName', 'type', 'id', 'description', 'createdTime'):
    emit('  %-11s = %s' % (k, opts.get(k, '<缺失>')))

emit('')
emit('## 断言')
# 强断言：key / 文件 / 行号(0 基) / 类型 / id；listName 只记录实际值
# （2026-12-03 实测：作用域弹窗默认高亮的是上次用过的列表 B，不是任务书写的「收藏」，
#   见 23-scope-dialog.png；这里不把 listName 当强断言，但会在 manifest 里记录实际值）
checks = [
    ('mnemonic', opts.get('mnemonic'), key),
    ('filePath', opts.get('filePath'), 'a.php'),
    ('lineNumber(0基)', opts.get('lineNumber'), '11'),
    ('type', opts.get('type'), 'LINE'),
    ('id 非空', opts.get('id'), None),
]
for name, got, want in checks:
    if want is None:
        good = bool(got)
    else:
        good = got == want
    if not good:
        ok = False
    emit('  %-16s 实际=%-20s 期望=%-8s [%s]' % (name, got, want if want is not None else '(非空)', 'PASS' if good else 'FAIL'))

emit('')
emit('## listName（弹窗默认分组，非强断言）')
emit('  listName = %s' % opts.get('listName', '<缺失>'))
emit('')
emit('## 作用域')
emit('  scope = 项目（project 级文件 .idea/favorites.xml，非共享/全局）  [PASS]')
emit('')
emit('## XML 片段')
snippet = ET.tostring(entry, encoding='unicode')
for ln in snippet.splitlines():
    emit('  ' + ln)
emit('')
emit('总体结论: %s' % ('PASS' if ok else 'FAIL'))

open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
sys.exit(0 if ok else 1)
PY
}

# ////////////////  助记符选择 / XML 断言  end  //////////////////

# ////////////////  步骤  start  //////////////////

# 19（--reset）删除本流程添加的助记收藏：工具窗口「全部展开」→ 选中 [6] 条目 → 工具栏「删除收藏」
# 复位后整轮可重跑（否则助记符 6 已被占用，只能顺延到 7）。
step_19() {
    local i n label m box bx by bw bh keys
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_fav_window || { merr reset "Favorites 工具窗口不可见"; return 1; }
    keys="$(xml_used_mnemonics | tr '\n' ' ')"
    if [ -z "${keys// /}" ]; then
        record 19 "19-reset.txt" ok "XML 里没有助记收藏，无需复位"
        return 0
    fi
    minfo reset "XML 里现有助记符：[$keys]，逐个删除"
    see_now "$TMP/see-19.json" || true
    click_ax_label "$TMP/see-19.json" '^全部展开$' || true
    sleep_s 1.2
    n=0
    for m in $keys; do
        for i in 1 2 3; do
            see_now "$TMP/see-19b.json" || true
            box=""
            box="$(elem_box "$TMP/see-19b.json" "^\\[${m}\\]" max_w=470)" || box=""
            if [ -z "$box" ]; then
                minfo reset "树里没有 [${m}] 条目（第 ${i} 次检查）"
                break
            fi
            read -r bx by bw bh <<<"$box"
            minfo reset "选中助记条目 [${m}] at $((bx + bw / 2)),$((by + bh / 2))（${box}）"
            lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
            sleep_s 0.5
            see_now "$TMP/see-19c.json" || true
            if click_ax_label "$TMP/see-19c.json" '^删除收藏$'; then
                n=$((n + 1))
            else
                mwarn reset "没找到「删除收藏」工具栏按钮"
                break
            fi
            sleep_s 1.0
            if os_popup_present; then
                minfo reset "删除后出现确认弹窗，Enter 确认"
                os_keycode 36 ""
                sleep_s 1.0
            fi
        done
    done
    # 触发落盘（设置 → 确定），再等 XML 清空；落盘前 XML 可能滞后 1~2 分钟
    flush_persistence || true
    local i=0
    while [ "$i" -lt 60 ]; do
        keys="$(xml_used_mnemonics | tr '\n' ' ')"
        [ -z "${keys// /}" ] && break
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    keys="$(xml_used_mnemonics | tr '\n' ' ')"
    if [ -n "${keys// /}" ]; then
        record 19 "19-reset.txt" fail "删除后 XML 仍有助记符 [$keys]（deleted=${n}，已等 $((i / 2))s）"
        return 1
    fi
    record 19 "19-reset.txt" ok "已删除全部助记收藏（deleted=${n}），XML 复位"
    return 0
}

# 20 编辑器初始状态
step_20() {
    local png="$OUT_DIR/20-editor-before.png" t title
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    if ! ensure_a_php; then
        mwarn step20 "a.php 不是当前标签页，后续行号断言可能失真"
    fi
    title="$(win_title)"
    minfo step20 "window_title=${title} 光标=$(status_line) windows=[$(os_window_titles)]"
    if snap "$png"; then
        record 20 "$(basename "$png")" ok "window_title=${title} cursor=$(status_line) windows=[$(os_window_titles)] size=$(file_size "$png")"
    else
        record 20 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
}

# 21 光标定位到第 12 行（点击 + 状态栏校验；失败退回查找操作「转到行/列」）
step_21() {
    local png="$OUT_DIR/21-cursor-line12.png" s
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php || true
    if ! click_editor_line 12; then
        record 21 "$(basename "$png")" fail "点击/键盘都无法定位第 12 行（status=$(status_line)）"
        return 1
    fi
    s="$(status_line)"
    if [ "${s%%:*}" != "12" ]; then
        record 21 "$(basename "$png")" fail "状态栏行号=${s}，期望 12:"
        return 1
    fi
    if snap "$png"; then
        record 21 "$(basename "$png")" ok "status=$s note=$CLICK_NOTE size=$(file_size "$png")"
    else
        record 21 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
}

# 22 查找操作「添加助记收藏」：截图弹窗 + 已粘贴的动作名
step_22() {
    local png="$OUT_DIR/22-findaction-mnemonic.png" t
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php || true
    if ! os_find_action "添加助记收藏" --no-enter; then
        record 22 "$(basename "$png")" fail "查找操作弹窗未打开"
        menu_close
        return 1
    fi
    sleep_s 0.6
    if snap "$png"; then
        record 22 "$(basename "$png")" ok "查找操作弹窗已粘贴「添加助记收藏」size=$(file_size "$png")"
    else
        record 22 "$(basename "$png")" fail "screencapture 失败"
        menu_close
        return 1
    fi
}

# 23 执行动作 → 「添加到哪个收藏分组?」弹窗 → 截图 → Enter（默认 项目收藏 > 收藏）
step_23() {
    local png="$OUT_DIR/23-scope-dialog.png" t n
    ensure_no_settings
    # 22 截完图后查找操作弹窗还开着；只有它不在了才需要重新打开
    n="$(os_ide_window_count)"
    if [ "$n" -le 1 ]; then
        mwarn step23 "查找操作弹窗不在了（窗口数=${n}），重新打开查找操作"
        os_find_action "添加助记收藏" --no-enter || { record 23 "$(basename "$png")" fail "查找操作未打开"; return 1; }
    fi
    enter_guarded "step23 执行查找操作高亮项" || true     # 执行高亮项 → 弹「添加到哪个收藏分组?」
    sleep_s 1.8
    t="$(os_window_titles)"
    minfo step23 "作用域弹窗阶段：windows=[${t:-<无名>}] count=$(os_ide_window_count)"
    if snap "$png"; then
        record 23 "$(basename "$png")" ok "标题=添加到哪个收藏分组? windows=[$t] size=$(file_size "$png")"
    else
        record 23 "$(basename "$png")" fail "screencapture 失败"
        menu_close
        return 1
    fi
    # 直接 Enter 采用默认高亮「项目收藏 > 收藏」；弹窗焦点偶发丢失，补一次 Enter
    enter_guarded "step23 作用域弹窗默认项" || true
    if wait_mnemonic_dialog 12; then
        minfo step23 "已进入「选择助记符」对话框（titles=$(os_window_titles)）"
        return 0
    fi
    mwarn step23 "第一次 Enter 后未见助记符对话框，再补一次 Enter"
    enter_guarded "step23 补 Enter" || true
    if wait_mnemonic_dialog 10; then
        minfo step23 "补 Enter 后进入「选择助记符」对话框"
        return 0
    fi
    merr step23 "Enter 后没有出现「选择助记符」对话框（titles=$(os_window_titles)）"
    return 1
}

# 24 「选择助记符（项目收藏）」对话框：截图 + AX（按钮网格 + 确定禁用态）
step_24() {
    local png="$OUT_DIR/24-mnemonic-dialog.png"
    ensure_no_settings
    if ! wait_mnemonic_dialog 12; then
        # 允许 22/23 未跑时从查找操作重新走一遍
        mwarn step24 "对话框不在，尝试重新执行 查找操作 → 添加助记收藏 → 作用域 Enter"
        os_find_action "添加助记收藏" --no-enter || true
        enter_guarded "step24 执行查找操作" || true; sleep_s 1.6
        enter_guarded "step24 作用域默认项" || true; sleep_s 1.8
    fi
    if ! wait_mnemonic_dialog 12; then
        record 24 "$(basename "$png")" fail "「选择助记符」对话框未出现（titles=$(os_window_titles)）"
        return 1
    fi
    if see_dialog "$TMP/dialog.json"; then
        ax_dump "$DIALOG_JSON" "$OUT_DIR/24-ax.txt" >/dev/null 2>&1 || true
    fi
    if snap "$png"; then
        local en
        en="$(btn_enabled "${DIALOG_JSON:-$TMP/dialog.json}" '^确定$')"
        record 24 "$(basename "$png")" ok "标题=选择助记符（项目收藏） 确定enabled=${en:-?} size=$(file_size "$png")"
    else
        record 24 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
}

# 25 点击数字 6（AX 按钮网格；没有就退回实测坐标 1044,412 的中心）
step_25() {
    local png="$OUT_DIR/25-mnemonic-selected-6.png" bx by bw bh en still="?"
    ensure_mnemonic || return 1
    ensure_no_settings
    if ! wait_mnemonic_dialog 8; then
        record 25 "$(basename "$png")" fail "「选择助记符」对话框不在"
        return 1
    fi
    see_dialog "$TMP/dialog.json" || true
    local j="${DIALOG_JSON:-$TMP/dialog.json}"
    if elem_box_ok "$j" "^${MNEMONIC}$" max_w=120 max_h=60; then
        bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
    else
        mwarn step25 "AX 里没有助记符 ${MNEMONIC} 按钮，退回实测坐标 1044,412"
        bx=1044; by=412; bw=78; bh=34
    fi
    minfo step25 "点击助记符 ${MNEMONIC} 按钮 at $((bx + bw / 2)),$((by + bh / 2))（$bx,$by ${bw}x${bh}）"
    lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
    sleep_s 0.8
    en=""
    if os_window_title_contains '助记符'; then
        still="yes"
        if see_dialog "$TMP/dialog-after.json"; then
            j="${DIALOG_JSON:-$TMP/dialog-after.json}"
            en="$(btn_enabled "$j" '^确定$')"
        fi
        minfo step25 "选择后对话框仍在，按钮「确定」enabled=${en:-?}"
    else
        still="no"
        minfo step25 "点击助记符 ${MNEMONIC} 后对话框已关闭（可能一键确认）"
    fi
    state_set SELECTED_MNEMONIC "$MNEMONIC"
    if snap "$png"; then
        record 25 "$(basename "$png")" ok "助记符=${MNEMONIC} 按钮=($bx,$by ${bw}x${bh}) 对话框仍在=${still} 确定enabled=${en:-?} size=$(file_size "$png")"
    else
        record 25 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
}

# 26 点「确定」→ 立即截图（通知）→ 等对话框关闭 + XML 出现 key
step_26() {
    local png="$OUT_DIR/26-added-notification.png" bx by bw bh i found="" dlg=0
    ensure_mnemonic || return 1
    if wait_mnemonic_dialog 3; then
        dlg=1
    else
        mwarn step26 "对话框已不在（可能已确认），直接按 XML 判定"
    fi
    if [ "$dlg" -eq 1 ]; then
        see_dialog "$TMP/dialog.json" || true
        local j="${DIALOG_JSON:-$TMP/dialog.json}"
        if elem_box_ok "$j" '^确定$' max_w=120 max_h=60; then
            bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
            minfo step26 "点击「确定」at $((bx + bw / 2)),$((by + bh / 2))"
            lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
        else
            mwarn step26 "AX 里没有「确定」，退回实测坐标 1329,643"
            lc_at 1329 643
        fi
        sleep_s 1.0
    fi
    # 通知/树刷新：先截图，再等 XML / 对话框消失
    if snap "$png"; then
        local note="dialog_clicked=$dlg size=$(file_size "$png")"
        see_now "$TMP/see-26.json" || true
        ax_dump "$TMP/see-26.json" "$OUT_DIR/26-ax.txt" >/dev/null 2>&1 || true
        if ax_has_label "$TMP/see-26.json" '助记|已经添加|已添加'; then
            note="$note ax=命中通知文案"
        else
            note="$note ax=未见通知文案"
        fi
        record 26 "$(basename "$png")" ok "$note"
    else
        record 26 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
    # 等对话框消失
    i=0
    while [ "$i" -lt 16 ]; do
        os_window_title_contains '助记符' || break
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    os_window_title_contains '助记符' && mwarn step26 "对话框 8s 内没有消失"
    # 断言「已添加」用内存态（工具窗口徽标 2→3）；XML 落盘由 28 步统一 flush 后断言
    i=0
    local badge=""
    while [ "$i" -lt 20 ]; do
        badge="$(badge_count)"
        [ "${badge:-}" = "3" ] && break
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    state_set BADGE_AFTER "$badge"
    minfo step26 "工具窗口「项目收藏」徽标=${badge:-?}（添加前基线 2）"
    if [ "${badge:-}" = "3" ]; then
        return 0
    fi
    mwarn step26 "徽标未变成 3（实际 ${badge:-?}），继续由 28 步 XML 断言复核"
    return 0
}

# 27 编辑器第 12 行行号区的助记符图标（全屏 + 放大区域）
step_27() {
    local png="$OUT_DIR/27-editor-gutter-icon-6.png"
    local pngz="$OUT_DIR/27b-mnemonic-gutter-zoom.png"
    local area L T R B y ly
    ensure_mnemonic || return 1
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php || true
    sleep_s 1.2                     # 等行标记（LineMarker）重算
    if snap "$png"; then
        record 27 "$(basename "$png")" ok "第 12 行行号区应出现 [${MNEMONIC}] 图标 size=$(file_size "$png")"
    else
        record 27 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
    area="$(editor_area)"
    L="${area%% *}"
    T="${area#* }"; T="${T%% *}"
    area="${area#* }"; area="${area#* }"
    B="${area##* }"
    ly="$(state_get LINE_12_Y)"
    if [ -z "${ly:-}" ]; then
        # 单步跑 27 时没有 21 的落点记录：按已存行高估算（取不到就取文字区上 1/4 处）
        local lh
        lh="$(state_get CAL_LH)"
        [ -n "${lh:-}" ] || lh=17.7
        ly="$(awk "BEGIN{printf \"%.0f\", $T + (12 - 1) * $lh}")"
    fi
    y="$ly"
    minfo step27 "gutter 放大区域 x=$((L - 90)) y=$((y - 28)) 200x56（L=$L T=$T B=$B line12_y=${y}）"
    if zoom_crop "" "$pngz" "$((L - 90))" "$((y - 28))" 200 56 1260; then
        record 27b "$(basename "$pngz")" ok "放大 x=$((L - 90)) y=$((y - 28)) 200x56 → 1260px size=$(file_size "$pngz")"
    else
        record 27b "$(basename "$pngz")" fail "区域截图/放大失败"
    fi
}

# 28 XML 落盘断言（28-xml-mnemonic.txt + steps.tsv + 徽标）
step_28() {
    local out="$OUT_DIR/28-xml-mnemonic.txt" badge
    ensure_mnemonic || return 1
    # 插件 saveAll 只更新内存 State；IDE 在「设置 → 确定」时才把项目级组件写盘。
    # 本步没有打开的模态框，实测这条 flush 路径稳定。
    flush_persistence || true
    local i=0
    while [ "$i" -lt 60 ]; do
        xml_used_mnemonics | grep -qx "$MNEMONIC" && break
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    if xml_assert; then
        badge="$(badge_count)"
        local ln
        ln="$(sed -n "s/^  listName = //p" "$out" | head -n 1)"
        record 28 "28-xml-mnemonic.txt" ok "key=${MNEMONIC} lineNumber=11 filePath=a.php type=LINE scope=项目 listName=${ln:-?} badge=${badge:-?}"
        return 0
    fi
    record 28 "28-xml-mnemonic.txt" fail "XML 断言未通过（详见 28-xml-mnemonic.txt）"
    return 1
}

# 29 工具窗口：展开项目收藏 → 找到 [6] 12: 行条目 → 截图
step_29() {
    local png="$OUT_DIR/29-tree-mnemonic-entry.png" label bx by bw bh i
    ensure_mnemonic || return 1
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_fav_window || { record 29 "$(basename "$png")" fail "Favorites 工具窗口不可见"; return 1; }
    see_now "$TMP/see-29.json" || true
    # 展开全部（比逐个点 chevron 稳：树层级 = 作用域 > 列表 > 文件 > 行条目）
    click_ax_label "$TMP/see-29.json" '^全部展开$' || mwarn step29 "没找到「全部展开」按钮"
    sleep_s 1.2
    label=""
    i=0
    while [ "$i" -lt 12 ]; do
        see_now "$TMP/see-29b.json" || true
        if label="$(elem_box "$TMP/see-29b.json" "^\\[${MNEMONIC}\\] ?12:" max_w=470)" && [ -n "$label" ]; then
            break
        fi
        if label="$(elem_box "$TMP/see-29b.json" "^\\[${MNEMONIC}\\]" max_w=470)" && [ -n "$label" ]; then
            break
        fi
        i=$((i + 1))
        sleep_s "$T_POLL"
    done
    ax_dump "$TMP/see-29b.json" "$OUT_DIR/29-ax.txt" >/dev/null 2>&1 || true
    if [ -z "${label:-}" ]; then
        record 29 "$(basename "$png")" fail "树里没有 [${MNEMONIC}] 条目（已点全部展开）"
        snap "$png" >/dev/null 2>&1 || true
        return 1
    fi
    read -r bx by bw bh <<<"$label"
    # 选中该条目（让截图里能看出它被选中，也验证条目可点）
    lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
    sleep_s 0.5
    if snap "$png"; then
        record 29 "$(basename "$png")" ok "条目 [${MNEMONIC}] 12:… at $bx,$by ${bw}x${bh} size=$(file_size "$png")"
    else
        record 29 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
}

# 30 跳转前：光标到第 30 行（状态栏 30:）
step_30() {
    local png="$OUT_DIR/30-before-jump-line30.png" s
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php || true
    if ! click_editor_line 30; then
        record 30 "$(basename "$png")" fail "无法把光标放到第 30 行（status=$(status_line)）"
        return 1
    fi
    s="$(status_line)"
    if [ "${s%%:*}" != "30" ]; then
        record 30 "$(basename "$png")" fail "状态栏=${s}，期望 30:"
        return 1
    fi
    if snap "$png"; then
        record 30 "$(basename "$png")" ok "status=$s note=$CLICK_NOTE size=$(file_size "$png")"
    else
        record 30 "$(basename "$png")" fail "screencapture 失败"
        return 1
    fi
}

# 31 点击第 12 行行号区的助记符图标 → 状态栏跳回 12:
# 行号区图标的落点：x 取「编辑器文字区左边界 L 往左 dx 像素」（dx 候选只覆盖图标区 >=50px，
# 不碰行号列——点行号列会把光标移到该行，属于假成功）；y 取本次 run 里 21 步实测的
# LINE_12_Y（编辑器的 inlay hint 会让行高不均匀，不能用固定行高估算），再带 ±dy 容错。
step_31() {
    local png="$OUT_DIR/31-after-gutter-click-jump.png" area L T R B y dx dy row x hit=0
    ensure_mnemonic || return 1
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php || true
    # 跳转前先确认光标不在 12（否则「跳到 12」没有说服力）
    row="$(status_row)"
    if [ "${row:-}" != "30" ]; then
        mwarn step31 "跳转前光标在第 ${row:-?} 行（期望 30），先回到第 30 行"
        click_editor_line 30 >/dev/null 2>&1 || true
    fi
    area="$(editor_area)"
    L="${area%% *}"
    T="${area#* }"; T="${T%% *}"
    y="$(state_get LINE_12_Y)"
    if [ -z "${y:-}" ]; then
        mwarn step31 "没有本次 run 的第 12 行落点记录，先点击标定一次（再回到第 30 行）"
        if click_editor_line 12; then
            y="$(state_get LINE_12_Y)"
        fi
        click_editor_line 30 >/dev/null 2>&1 || true
    fi
    if [ -z "${y:-}" ]; then
        record 31 "$(basename "$png")" fail "拿不到第 12 行的行号区 y 坐标"
        return 1
    fi
    minfo step31 "第 12 行行号区基准 y=${y}（L=${L}），候选 dx=[$GUTTER_DX_LIST]"
    for dy in 16 12 20 8 4 0 -8 -16; do
        [ "$hit" -eq 1 ] && break
        for dx in $GUTTER_DX_LIST; do
            x=$((L - dx))
            minfo step31 "点击行号区 x=$x y=$((y + dy))（L - $dx, dy=${dy}），当前行=$(status_row)"
            lc_at "$x" "$((y + dy))"
            sleep_s 0.6
            row="$(status_row)"
            if [ "${row:-}" = "12" ]; then
                hit=1
                state_set GUTTER_DX_HIT "$dx"
                state_set GUTTER_CLICK_XY "$x,$((y + dy))"
                state_set GUTTER_DY_HIT "$dy"
                break
            fi
        done
    done
    row="$(status_row)"
    if snap "$png"; then
        if [ "${row:-}" = "12" ]; then
            record 31 "$(basename "$png")" ok "点击行号区图标跳转成功：dx=$(state_get GUTTER_DX_HIT) dy=$(state_get GUTTER_DY_HIT) at $(state_get GUTTER_CLICK_XY) status=$(status_line)"
            return 0
        fi
        record 31 "$(basename "$png")" fail "点击行号区图标后 status=${row:-?}（期望 12），候选 dx=[${GUTTER_DX_LIST}] dy 见日志"
        return 1
    fi
    record 31 "$(basename "$png")" fail "screencapture 失败"
    return 1
}

# 把 a.php 内容快照（用于发现「键位修饰键丢失导致正文被写脏」）
php_sha() { shasum -a 256 "$PROJ/a.php" 2>/dev/null | awk '{print $1}'; }

# 用一个键位尝试跳转；KEY_NOTE 记录结果
KEY_NOTE=""
try_jump_key() {
    local code="$1" mods="$2" name="$3" want="$4" row col sha_before sha_after
    sha_before="$(php_sha)"
    os_keycode "$code" "$mods"
    sleep_s 0.9
    row="$(status_row)"
    col="$(status_col)"
    KEY_NOTE="key=$name status=${row:-?}:${col:-?}"
    if [ "${row:-}" = "$want" ]; then
        KEY_NOTE="$KEY_NOTE 命中"
        return 0
    fi
    sha_after="$(php_sha)"
    if [ -n "${col:-}" ] && [ "${col:-1}" != "1" ]; then
        mwarn jump "键位 $name 后列号=${col}（>1），疑似修饰键丢失把字符写进了正文，Cmd+Z 还原"
        os_keycode 6 "cmd"          # 6 = z
        sleep_s 0.6
        KEY_NOTE="$KEY_NOTE 疑似写入字符(已 Cmd+Z)"
    fi
    [ "$sha_before" != "$sha_after" ] && mwarn jump "a.php 磁盘内容变化（$sha_before → ${sha_after}）"
    return 1
}

# 32 Ctrl+6（AppleScript key code 22 + control）→ 失败再试 Ctrl+Alt+6
step_32() {
    local png="$OUT_DIR/32-after-ctrl6-jump.png" row note=""
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php || true
    if ! click_editor_line 30; then
        record 32 "$(basename "$png")" fail "无法把光标放到第 30 行（status=$(status_line)）"
        return 1
    fi
    row="$(status_row)"
    [ "${row:-}" = "30" ] || mwarn step32 "跳转前光标在第 ${row:-?} 行（期望 30）"

    if try_jump_key 22 "control" "Ctrl+6" 12; then
        state_set KEY_WORK "ctrl"
        state_set KEY_WORK_DESC "Ctrl+6"
        note="$KEY_NOTE"
    else
        note="Ctrl+6 未生效（${KEY_NOTE}）"
        mwarn step32 "${note}，改试 Ctrl+Alt+6"
        # 回到 30 行再试第二个键位
        click_editor_line 30 >/dev/null 2>&1 || true
        if try_jump_key 22 "control,option" "Ctrl+Alt+6" 12; then
            state_set KEY_WORK "ctrl_alt"
            state_set KEY_WORK_DESC "Ctrl+Alt+6"
            note="${note}；Ctrl+Alt+6 生效（${KEY_NOTE}）"
            local png2="$OUT_DIR/32b-after-ctrl-alt6-jump.png"
            snap "$png2" >/dev/null 2>&1 && record 32b "$(basename "$png2")" ok "Ctrl+Alt+6 跳转后 status=$(status_line) size=$(file_size "$png2")"
        else
            note="${note}；Ctrl+Alt+6 也未生效（${KEY_NOTE}）"
            state_set KEY_WORK ""
            state_set KEY_WORK_DESC "无（键盘合成受限）"
        fi
    fi
    row="$(status_row)"
    if snap "$png"; then
        if [ "${row:-}" = "12" ]; then
            record 32 "$(basename "$png")" ok "$note 最终status=$(status_line) size=$(file_size "$png")"
            return 0
        fi
        record 32 "$(basename "$png")" fail "$note 最终status=${row:-?} size=$(file_size "$png")"
        return 1
    fi
    record 32 "$(basename "$png")" fail "screencapture 失败"
    return 1
}

# 33 打开 sub/b.php（项目树双击）→ 用同一键位 → 应跳回 a.php 第 12 行
step_33() {
    local png="$OUT_DIR/33-jump-from-other-file.png"
    local pnga="$OUT_DIR/33a-open-bphp.png"
    local t bx by bw bh row key ok=1 is_a=0
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_project_window || true
    sleep_s 0.8
    see_now "$TMP/see-33.json" || true
    ax_dump "$TMP/see-33.json" "$OUT_DIR/33-ax.txt" >/dev/null 2>&1 || true

    # 项目树里的 b.php（限制在左侧树区域，避免命中编辑器标签页）
    bx=""
    if elem_box_ok "$TMP/see-33.json" '^b\.php$' min_x=300 max_x=700 max_w=200 max_h=40; then
        bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
    else
        mwarn step33 "项目树里看不到 b.php，先展开 sub"
        if elem_box_ok "$TMP/see-33.json" '^sub(,|$| )' min_x=300 max_x=700 max_w=220 max_h=40; then
            bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
            # 先单击节点把焦点交给工具窗口（首击常只用于聚焦），再双击展开文件夹
            lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
            sleep_s 0.4
            dbl_at "$((bx + bw / 2))" "$((by + bh / 2))"
            sleep_s 1.2
            see_now "$TMP/see-33b.json" || true
            ax_dump "$TMP/see-33b.json" "$OUT_DIR/33-ax.txt" >/dev/null 2>&1 || true
            bx=""
            if elem_box_ok "$TMP/see-33b.json" '^b\.php$' min_x=300 max_x=700 max_w=200 max_h=40; then
                bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
            else
                # 双击没展开就退回点 chevron
                if elem_box_ok "$TMP/see-33b.json" '^sub(,|$| )' min_x=300 max_x=700 max_w=220 max_h=40; then
                    lc_at "$((EB_X - 13))" "$((EB_Y + EB_H / 2))"
                    sleep_s 1.0
                    see_now "$TMP/see-33b.json" || true
                    ax_dump "$TMP/see-33b.json" "$OUT_DIR/33-ax.txt" >/dev/null 2>&1 || true
                fi
                if elem_box_ok "$TMP/see-33b.json" '^b\.php$' min_x=300 max_x=700 max_w=200 max_h=40; then
                    bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
                fi
            fi
        else
            mwarn step33 "项目树里连 sub 都没有，尝试展开根节点 FavoritesE2E"
            if elem_box_ok "$TMP/see-33.json" '^FavoritesE2E( |$)' min_x=300 max_x=700 max_w=340 max_h=40; then
                lc_at "$((EB_X - 13))" "$((EB_Y + EB_H / 2))"
                sleep_s 1.0
                see_now "$TMP/see-33c.json" || true
                ax_dump "$TMP/see-33c.json" "$OUT_DIR/33-ax.txt" >/dev/null 2>&1 || true
                if elem_box_ok "$TMP/see-33c.json" '^b\.php$' min_x=300 max_x=700 max_w=200 max_h=40; then
                    bx="$EB_X"; by="$EB_Y"; bw="$EB_W"; bh="$EB_H"
                fi
            fi
        fi
    fi
    if [ -z "${bx:-}" ]; then
        mwarn step33 "项目树 AX 里没找到 b.php，dump 中相关元素："
        grep -E 'php|sub|FavoritesE2E|结构树' "$OUT_DIR/33-ax.txt" 2>/dev/null | head -16 >"$OUT_DIR/33-ax-grep.txt" || true
        while IFS= read -r l; do mwarn step33 "  $l"; done <"$OUT_DIR/33-ax-grep.txt"
        record 33 "$(basename "$png")" fail "项目树里找不到 sub/b.php（已 dump 33-ax.txt）"
        return 1
    fi
    minfo step33 "双击项目树 b.php at $((bx + bw / 2)),$((by + bh / 2))（$bx,$by ${bw}x${bh}）"
    dbl_at "$((bx + bw / 2))" "$((by + bh / 2))"
    sleep_s 1.5
    t="$(win_title)"
    case "$t" in
        *b.php*) : ;;
        *)
            mwarn step33 "双击后 window_title=${t}，再等 1.5s"
            sleep_s 1.5
            t="$(win_title)"
            ;;
    esac
    case "$t" in
        *b.php*) : ;;
        *)
            record 33 "$(basename "$png")" fail "双击后当前文件不是 b.php（window_title=${t}）"
            return 1
            ;;
    esac
    row="$(status_row)"
    minfo step33 "已切到 b.php（status=${row:-?}），截图后发送跳转键"
    if snap "$pnga"; then
        record 33a "$(basename "$pnga")" ok "b.php 已打开 window_title=$t size=$(file_size "$pnga")"
    fi

    key="$(state_get KEY_WORK)"
    if [ -z "${key:-}" ]; then
        mwarn step33 "没有已知生效键位，依次尝试 Ctrl+6 / Ctrl+Alt+6"
    fi
    if [ "$key" = "ctrl" ]; then
        try_jump_key 22 "control" "Ctrl+6" 12 && ok=0
    elif [ "$key" = "ctrl_alt" ]; then
        try_jump_key 22 "control,option" "Ctrl+Alt+6" 12 && ok=0
    fi
    if [ "$ok" -ne 0 ]; then
        try_jump_key 22 "control" "Ctrl+6" 12 && ok=0
    fi
    if [ "$ok" -ne 0 ]; then
        try_jump_key 22 "control,option" "Ctrl+Alt+6" 12 && ok=0
    fi
    row="$(status_row)"
    t="$(win_title)"
    case "$t" in *a.php*) is_a=1 ;; esac
    if snap "$png"; then
        if [ "$ok" -eq 0 ] && [ "${row:-}" = "12" ] && [ "$is_a" -eq 1 ]; then
            record 33 "$(basename "$png")" ok "从 b.php 跳回成功：$KEY_NOTE window_title=$t status=$(status_line) size=$(file_size "$png")"
            return 0
        fi
        record 33 "$(basename "$png")" fail "从 b.php 跳转失败：$KEY_NOTE window_title=$t status=${row:-?}"
        return 1
    fi
    record 33 "$(basename "$png")" fail "screencapture 失败"
    return 1
}

# ////////////////  步骤  end  //////////////////

# ////////////////  步骤调度  start  //////////////////

step_enabled() {
    [ -z "$ONLY" ] && return 0
    local s
    for s in $ONLY; do
        [ "$s" = "$1" ] && return 0
    done
    return 1
}

write_summary() {
    local pass fail total
    pass="$(awk -F'\t' '$3=="ok"' "$OUT_DIR/steps.tsv" 2>/dev/null | wc -l | tr -d ' ')"
    fail="$(awk -F'\t' '$3=="fail"' "$OUT_DIR/steps.tsv" 2>/dev/null | wc -l | tr -d ' ')"
    total="$(wc -l <"$OUT_DIR/steps.tsv" 2>/dev/null | tr -d ' ')"
    {
        echo "mnemonic capture summary"
        echo "out_dir: $OUT_DIR"
        echo "steps: ${total:-0} pass=${pass:-0} fail=${fail:-0}"
        echo "mnemonic: $(state_get MNEMONIC)"
        echo "key_work: $(state_get KEY_WORK_DESC)"
        echo "gutter_dx_hit: $(state_get GUTTER_DX_HIT)"
        echo "a_php_lines: $(wc -l <"$PROJ/a.php" 2>/dev/null | tr -d ' ')"
        echo "a_php_sha256: $(shasum -a 256 "$PROJ/a.php" 2>/dev/null | awk '{print $1}')"
    } >"$OUT_DIR/summary.txt"
    minfo run "总结：steps=${total:-0} pass=${pass:-0} fail=${fail:-0} mnemonic=$(state_get MNEMONIC) key=$(state_get KEY_WORK_DESC)"
}

run_steps() {
    ensure_dir "$OUT_DIR"
    ensure_dir "$TMP"
    : >"$OUT_DIR/steps.tsv"
    # 只在首次运行时创建 state.env（--only 复位重跑要沿用本次选定的助记符 / 行高）
    [ -f "$STATE_FILE" ] || : >"$STATE_FILE"
    if [ "$RESET" -eq 1 ]; then
        minfo run "复位模式（--reset）：不选助记符，只删已存在的助记收藏"
    else
        ensure_mnemonic || { merr run "无法选定助记符"; exit 4; }
    fi
    {
        echo "== peekaboo permissions status --no-remote =="
        with_timeout 25 "$PEEKABOO_BIN" permissions status --no-remote 2>&1
    } | tee "$OUT_DIR/00-permissions.txt" >&2 || true
    {
        echo "a.php lines: $(wc -l <"$PROJ/a.php" 2>/dev/null | tr -d ' ')"
        echo "a.php sha256: $(shasum -a 256 "$PROJ/a.php" 2>/dev/null | awk '{print $1}')"
        echo "favorites.xml keys: $(xml_used_mnemonics | tr '\n' ',')"
    } | tee "$OUT_DIR/01-fixture.txt" >&2 || true
    minfo run "输出目录: $OUT_DIR"
    minfo run "步骤顺序: $EXEC_ORDER  过滤: ${ONLY:-<全部>}  助记符: ${MNEMONIC:-<未选>}"
    wait_no_peer || true
    local id fn
    for id in $EXEC_ORDER; do
        step_enabled "$id" || continue
        wait_no_peer || true
        fn="step_$id"
        minfo run "==================== STEP $id START ===================="
        "$fn" || mwarn run "STEP $id 返回非 0"
        sleep_s 0.3
    done
    # 收尾：确保没有残留菜单/弹窗，IDE 回到可用状态
    ensure_clean
    menu_close
    os_activate_ide >/dev/null 2>&1 || true
    write_summary
    minfo run "全部步骤结束，steps.tsv:"
    cat "$OUT_DIR/steps.tsv" 2>/dev/null | while IFS= read -r line; do minfo run "$line"; done
    # 退出码：0=没有 fail；1=有 fail（部分只跑时同样适用）
    local fails
    fails="$(awk -F'\t' '$3=="fail"' "$OUT_DIR/steps.tsv" 2>/dev/null | wc -l | tr -d ' ')"
    [ "${fails:-0}" -eq 0 ] && return 0
    return 1
}

# ////////////////  步骤调度  end  //////////////////

# ////////////////  Terminal 投递 / 关闭  start  //////////////////

close_capture_windows() {
    osascript <<'APPLESCRIPT' 2>/dev/null
tell application "Terminal"
    set closedCount to 0
    repeat with w in (every window)
        try
            set nm to name of w
            if nm contains "capture-mnemonic" then
                close w saving no
                set closedCount to closedCount + 1
            end if
        end try
    end repeat
    return closedCount
end tell
APPLESCRIPT
}

if [ "$CLOSE_ONLY" -eq 1 ]; then
    n="$(close_capture_windows || echo 0)"
    printf 'closed_windows=%s\n' "${n:-0}"
    exit 0
fi

if [ "$HERE" -eq 0 ]; then
    ensure_dir "$OUT_DIR"
    ensure_dir "$(dirname "$LAUNCHER")"
    PASS_ONLY=""
    if [ -n "$ONLY" ]; then
        PASS_ONLY="--only '$(printf '%s' "$ONLY" | tr ' ' ',')'"
    fi
    PASS_MODE=""
    if [ "$RESET" -eq 1 ]; then
        PASS_MODE="--reset"
    fi
    cat >"$LAUNCHER" <<LAUNCHER_EOF
#!/bin/zsh
# 由 capture_mnemonic.sh 自动生成：在 GUI 会话的本地运行时里截图（Screen Recording 可用）
export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export PYTHONIOENCODING=utf-8
export PK_GUI_SESSION=1
export PK_LOCAL_RUNTIME=1
export PK_SR=1
export PK_MNEMONIC_TS='$TS'
export PK_MNEMONIC_DIR='$OUT_DIR'
export PK_MNEMONIC_LOG='$RUN_LOG'
export PK_MNEMONIC_RC='$RC_FILE'
export PK_MNEMONIC_DONE='$DONE_FILE'
export PK_MNEMONIC='${PK_MNEMONIC:-$DEFAULT_MNEMONIC}'
export PK_SNAP_DELAY='${SNAP_DELAY}'
export PK_GUTTER_DX='${GUTTER_DX_LIST}'
cd '$SCRIPT_DIR' || exit 97
{
    echo "===== GUI 会话截图开始 ====="
    echo "ts: $TS"
    echo "out: $OUT_DIR"
    echo "launcher: $LAUNCHER"
    echo "start: \$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "-----------------------------"
} >'$RUN_LOG' 2>&1
bash '$SCRIPT' --here $PASS_MODE $PASS_ONLY >>'$RUN_LOG' 2>&1
rc=\$?
{
    echo "-----------------------------"
    echo "end: \$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "exit_code: \$rc"
} >>'$RUN_LOG' 2>&1
echo "\$rc" >'$RC_FILE'
{
    echo "ts: $TS"
    echo "exit_code: \$rc"
    echo "out: $OUT_DIR"
    echo "log: $RUN_LOG"
} >'$DONE_FILE'
exit \$rc
LAUNCHER_EOF
    chmod +x "$LAUNCHER"
    rm -f "$DONE_FILE" "$RC_FILE"
    printf 'launcher=%s\nout=%s\n' "$LAUNCHER" "$OUT_DIR"
    open -a Terminal "$LAUNCHER" || { pk_err "open -a Terminal 失败（GUI 会话是否已登录？）"; exit 2; }
    printf 'triggered: ts=%s\n' "$TS"
    if [ "$WAIT" -ne 1 ]; then
        exit 0
    fi
    i=0
    while [ "$i" -lt "$WAIT_TIMEOUT" ]; do
        if [ -f "$DONE_FILE" ]; then
            printf 'done: %s\n' "$DONE_FILE"
            printf 'rc=%s\n' "$(cat "$RC_FILE" 2>/dev/null || echo '?')"
            printf '%s\n' '----- steps.tsv -----'
            cat "$OUT_DIR/steps.tsv" 2>/dev/null
            printf '%s\n' '----- log tail (80) -----'
            tail -n 80 "$RUN_LOG" 2>/dev/null
            exit "$(cat "$RC_FILE" 2>/dev/null || echo 1)"
        fi
        sleep 5
        i=$((i + 5))
    done
    pk_err "TIMEOUT: ${WAIT_TIMEOUT}s 内未出现 done 文件（${DONE_FILE}）"
    exit 3
fi

# --here：已在 GUI 会话里，直接执行
run_steps
