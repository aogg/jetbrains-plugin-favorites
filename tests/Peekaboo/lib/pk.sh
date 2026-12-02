#!/usr/bin/env bash
# lib/pk.sh —— peekaboo CLI 封装
# 约定：
#   1) 每次调用都带超时（PK_TIMEOUT）与 --json，原始 JSON 落盘到当前用例 evidence 目录；
#   2) 观察一律 `see --tree --no-screenshot --json`（Screen Recording 未授予，像素截图不可用）；
#   3) 点击/拖拽一律坐标 + `--global --foreground`（后台坐标点击需要 fresh snapshot，当前不可靠）；
#   4) 不用元素 ID 点击（ID 只在同一快照内有效，且元素级点击依赖 SR）。

# 执行 peekaboo 并把 stdout 原样返回（stderr 保留给日志）
pk_exec() {
    with_timeout "$PK_TIMEOUT" "$PEEKABOO_BIN" "$@"
}

# 校验 peekaboo 二进制可用（返回 0/1，并打印路径）；缺失时给出明确修复提示
pk_bin() {
    if [ ! -x "$PEEKABOO_BIN" ]; then
        pk_err "peekaboo 不可执行: $PEEKABOO_BIN"
        pk_err "请确认 PATH 含 /usr/local/node-v22.21.1/bin，或设置 PEEKABOO_BIN 指向正确二进制"
        return 1
    fi
    printf '%s\n' "$PEEKABOO_BIN"
    return 0
}

# 校验 peekaboo 二进制可用，返回版本串
pk_version() {
    [ -x "$PEEKABOO_BIN" ] || return 1
    with_timeout 20 "$PEEKABOO_BIN" --version 2>/dev/null | head -n 1
}

# 校验 JSON 文件是合法 peekaboo 输出且 success=true
# 用法：pk_json_ok <file>
pk_json_ok() {
    local f="$1"
    [ -f "$f" ] || return 1
    python3 - "$f" <<'PY' >/dev/null 2>&1
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
sys.exit(0 if d.get('success') is True else 1)
PY
}

# 把本次 peekaboo 输出落证据（CASE_DIR 未设置时静默跳过）
# 用法：pk_save_evidence <文件名> <内容文件>
pk_save_evidence() {
    local name="$1"
    local src="$2"
    [ -n "${CASE_DIR:-}" ] || return 0
    [ -d "${CASE_DIR:-}" ] || return 0
    [ -f "$src" ] || return 0
    cp "$src" "$CASE_DIR/$name" 2>/dev/null || true
}

# 抓取 AX 树（不截图）
# 用法：pk_see <输出json> [额外的 see 参数...]
# 注意：额外参数里若已含 --app（如冒烟用 Finder），不再追加默认的 PhpStorm，避免重复参数报错
pk_see() {
    local out="$1"
    shift || true
    local rc a has_app
    has_app=0
    for a in "$@"; do
        case "$a" in
            --app|--pid|--window-id) has_app=1 ;;
        esac
    done
    ensure_dir "$(dirname "$out")"
    if [ "$has_app" -eq 1 ]; then
        pk_exec see --tree --no-screenshot --json "$@" >"$out" 2>/dev/null
    else
        pk_exec see --app "$IDE_NAME" --tree --no-screenshot --json "$@" >"$out" 2>/dev/null
    fi
    rc=$?
    [ "$rc" -eq 0 ] || return "$rc"
    pk_json_ok "$out" || {
        pk_warn "see 输出非合法 JSON 或 success=false: $out"
        return 3
    }
    return 0
}

# 按窗口索引抓 AX 树（多窗口场景：主窗口 / 对话框）
# 用法：pk_see_window <输出json> <window-index>
pk_see_window() {
    local out="$1"
    local idx="$2"
    pk_see "$out" --window-index "$idx"
}

# 列出 IDE 窗口（JSON）
pk_windows_json() {
    local out="$1"
    ensure_dir "$(dirname "$out")"
    pk_exec window list --app "$IDE_NAME" --json >"$out" 2>/dev/null
    pk_json_ok "$out"
}

# 列出全部应用（JSON，用于确认 IDE 是否注册到 GUI 会话）
pk_app_list_json() {
    local out="$1"
    ensure_dir "$(dirname "$out")"
    pk_exec app list --json >"$out" 2>/dev/null
    pk_json_ok "$out"
}

# 权限状态（JSON）
pk_permissions_json() {
    local out="$1"
    ensure_dir "$(dirname "$out")"
    pk_exec permissions status --json >"$out" 2>/dev/null
    pk_json_ok "$out"
}

# bridge 状态（文本）
pk_bridge_status() {
    local out="$1"
    ensure_dir "$(dirname "$out")"
    pk_exec bridge status >"$out" 2>/dev/null
}

# 坐标点击：全局坐标 + 前台投递
# 用法：pk_click_at <x> <y> [--double] [--right] [--modifiers cmd]
pk_click_at() {
    local x="$1"
    local y="$2"
    shift 2
    local out
    out="$(mktemp /tmp/pk-click.XXXXXX)"
    # shellcheck disable=SC2068
    pk_exec click --at "$x,$y" --global --foreground --json "$@" >"$out" 2>/dev/null
    local rc=$?
    pk_save_evidence "click-$(date +%H%M%S).json" "$out"
    if [ "$rc" -ne 0 ]; then
        pk_warn "坐标点击失败 at=$x,$y rc=$rc"
    fi
    rm -f "$out"
    return "$rc"
}

# 双击坐标
pk_double_click_at() {
    pk_click_at "$1" "$2" --double
}

# 右键坐标
pk_right_click_at() {
    pk_click_at "$1" "$2" --right
}

# 拖拽（前台坐标；不依赖 --snapshot，因为后台拖拽需要 fresh snapshot 且结果不可验证）
# 用法：pk_drag <from_x> <from_y> <to_x> <to_y> [duration] [--modifiers m]
pk_drag() {
    local fx="$1"
    local fy="$2"
    local tx="$3"
    local ty="$4"
    local duration="${5:-0.6s}"
    shift 4
    # 丢弃已消费的 duration 参数，剩余参数（如 --modifiers）原样透传
    if [ $# -gt 0 ]; then
        shift
    fi
    local out rc
    out="$(mktemp /tmp/pk-drag.XXXXXX)"
    local args=(drag --from "$fx,$fy" --to "$tx,$ty" --foreground --duration "$duration" --json)
    if [ $# -gt 0 ]; then
        args+=("$@")
    fi
    pk_exec "${args[@]}" >"$out" 2>/dev/null
    rc=$?
    pk_save_evidence "drag-$(date +%H%M%S).json" "$out"
    if [ "$rc" -ne 0 ]; then
        pk_warn "拖拽失败 from=$fx,$fy to=$tx,$ty rc=$rc"
    fi
    rm -f "$out"
    return "$rc"
}

# 发送按键和弦（前台；需要 Event Synthesizing 权限，已授予）
# 用法：pk_press "ctrl+alt+f11"
pk_press() {
    local chord="$1"
    local out rc
    out="$(mktemp /tmp/pk-press.XXXXXX)"
    pk_exec press "$chord" --app "$IDE_NAME" --foreground --json >"$out" 2>/dev/null
    rc=$?
    pk_save_evidence "press-$(echo "$chord" | tr '+' '_').json" "$out"
    [ "$rc" -ne 0 ] && pk_warn "按键失败 chord=$chord rc=$rc"
    rm -f "$out"
    return "$rc"
}

# 输入 ASCII 文本（中文必须走 os_paste_text）
pk_type_text() {
    local text="$1"
    local out rc
    out="$(mktemp /tmp/pk-type.XXXXXX)"
    pk_exec type "$text" --app "$IDE_NAME" --foreground --json >"$out" 2>/dev/null
    rc=$?
    pk_save_evidence "type.json" "$out"
    rm -f "$out"
    return "$rc"
}

# 点击菜单栏路径（peekaboo 实现；比 AppleScript 更能处理原生菜单）
# 用法：pk_menu_click "PhpStorm > Settings…"
pk_menu_click() {
    local path="$1"
    local out rc
    out="$(mktemp /tmp/pk-menu.XXXXXX)"
    pk_exec menu click --app "$IDE_NAME" --path "$path" --json >"$out" 2>/dev/null
    rc=$?
    pk_save_evidence "menu-click.json" "$out"
    rm -f "$out"
    return "$rc"
}

# 导出菜单树（JSON），用于动态发现菜单文案（不硬编码中英文）
pk_menu_list() {
    local out="$1"
    ensure_dir "$(dirname "$out")"
    pk_exec menu list --app "$IDE_NAME" --json >"$out" 2>/dev/null
    pk_json_ok "$out"
}

# 列出当前对话框元素（JSON）
pk_dialog_list_json() {
    local out="$1"
    ensure_dir "$(dirname "$out")"
    pk_exec dialog list --app "$IDE_NAME" --json >"$out" 2>/dev/null
    [ -s "$out" ]
}

# 点击对话框按钮（按文案；调用方先用正则从 AX 里确定按钮文本）
# 用法：pk_dialog_click "OK"
pk_dialog_click() {
    local button="$1"
    local out rc
    out="$(mktemp /tmp/pk-dialog.XXXXXX)"
    pk_exec dialog click --button "$button" --app "$IDE_NAME" --json >"$out" 2>/dev/null
    rc=$?
    pk_save_evidence "dialog-click.json" "$out"
    rm -f "$out"
    return "$rc"
}

# 处理文件选择对话框：输入路径并点「打开」
# 用法：pk_dialog_file <zip绝对路径> [按钮文案]
# peekaboo 的 --path 是「要导航到的完整文件路径」，--name 是文件名输入框，两者都传以适配不同 IDE 版本
pk_dialog_file() {
    local path="$1"
    local select="${2:-default}"
    local dirname_v basename_v out rc
    dirname_v="$(dirname "$path")"
    basename_v="$(basename "$path")"
    out="$(mktemp /tmp/pk-dialogfile.XXXXXX)"
    pk_exec dialog file --app "$IDE_NAME" --path "$path" --name "$basename_v" --select "$select" --foreground --json >"$out" 2>/dev/null
    rc=$?
    pk_save_evidence "dialog-file.json" "$out"
    if [ "$rc" -ne 0 ]; then
        pk_warn "文件对话框处理失败 path=$path (dir=$dirname_v) rc=$rc"
    fi
    rm -f "$out"
    return "$rc"
}

# 聚焦 IDE 窗口（多实例/多窗口时先聚焦再操作）
pk_window_focus() {
    local out rc
    out="$(mktemp /tmp/pk-focus.XXXXXX)"
    if [ $# -gt 0 ]; then
        pk_exec window focus --app "$IDE_NAME" "$@" --json >"$out" 2>/dev/null
    else
        pk_exec window focus --app "$IDE_NAME" --json >"$out" 2>/dev/null
    fi
    rc=$?
    pk_save_evidence "window-focus.json" "$out"
    rm -f "$out"
    return "$rc"
}

# 检查能力：AX 可用 + 截图能力（SR）标记
# 输出：AX_GRANTED=Y/N SR_GRANTED=Y/N
pk_permissions_summary() {
    local json="$1"
    [ -f "$json" ] || return 1
    python3 - "$json" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
perms = (d.get('data') or {}).get('permissions') or []
ax = 'N'
sr = 'N'
for p in perms:
    name = (p.get('name') or '').strip()
    granted = p.get('isGranted') is True
    if name == 'Accessibility':
        ax = 'Y' if granted else 'N'
    elif name == 'Screen Recording':
        sr = 'Y' if granted else 'N'
print('AX_GRANTED=%s SR_GRANTED=%s' % (ax, sr))
PY
}
