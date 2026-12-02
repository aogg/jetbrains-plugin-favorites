#!/usr/bin/env bash
# lib/ide.sh —— IDE 级交互封装（依赖 lib/os.sh / lib/pk.sh / lib/ax.sh，必须最后 source）
#
# 为什么单独一层：2026-12-02 真机实测发现「界面动作」有两条完全不同的可用路径，
# 需要集中实现并带验证/兜底，避免每个用例各写一遍：
#   ① 元素级点击（`peekaboo click --on`）—— 仅在 GUI 会话（Screen Recording 可用）有效；
#   ② 查找操作（菜单 帮助 > 查找操作…）—— 合成 Cmd+Shift+A 在本机会被当成普通字符打进编辑器，
#      必须走菜单栏；查找操作是轻量弹窗，不进 AX 树，只能靠 System Events 的窗口数判断存在性。
#
# 约定：所有「等待」都用 AX / 窗口数做条件；Enter 只在确认有弹窗时才按，避免把回车写进代码。

# ////////////////  窗口与弹窗  start  //////////////////

# System Events 视角下 IDE 的窗口数（主窗口 + 弹窗/对话框；轻量弹窗为无名窗口）
os_ide_window_count() {
    local n
    n="$(osascript -e "tell application \"System Events\" to tell process \"${IDE_PROC_NAME:-phpstorm}\" to return count of windows" 2>/dev/null)"
    case "$n" in
        ''|*[!0-9]*) n=1 ;;
    esac
    printf '%s' "$n"
}

# 是否存在弹窗（窗口数 > 1，即除主窗口外还有查找操作/对话框）
os_popup_present() {
    [ "$(os_ide_window_count)" -gt 1 ]
}

# 等待弹窗出现/消失；用法：os_wait_popup <tmo秒> | os_wait_popup_gone <tmo秒>
os_wait_popup() {
    local tmo="${1:-8}" i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        os_popup_present && return 0
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

os_wait_popup_gone() {
    local tmo="${1:-8}" i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        os_popup_present || return 0
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 在「确认有弹窗」的前提下按 Enter，直到弹窗消失（最多 n 次）
# 关键安全点：每次按 Enter 前都复核 os_popup_present，避免无弹窗时把回车插进编辑器正文。
os_confirm_popup_enter() {
    local tries="${1:-4}" i=0
    while [ "$i" -lt "$tries" ]; do
        if ! os_popup_present; then
            return 0
        fi
        os_keycode 36 ""
        sleep_s 0.7
        i=$((i + 1))
    done
    ! os_popup_present
}

# 关闭残留弹窗（Esc，最多 n 次）
os_close_popups() {
    local tries="${1:-5}" i=0
    while [ "$i" -lt "$tries" ]; do
        if ! os_popup_present; then
            return 0
        fi
        os_keycode 53 ""
        sleep_s 0.35
        i=$((i + 1))
    done
    ! os_popup_present
}

# ////////////////  窗口与弹窗  end  //////////////////


# ////////////////  编辑器焦点与定位  start  //////////////////

# 从 AX 快照里取编辑器元素 id（role=textField 且 label 含「编辑器」；可传文件名收紧）
# 用法：ide_editor_element_id <see.json> [文件名片段]
ide_editor_element_id() {
    local json="$1"
    local name="${2:-}"
    python3 - "$json" "$name" <<'PY'
import json, sys
path, name = sys.argv[1], sys.argv[2]
with open(path, encoding='utf-8') as fh:
    d = json.load(fh)
els = (d.get('data') or {}).get('ui_elements') or []
fallback = ''
for e in els:
    role = str(e.get('role') or '')
    lab = str(e.get('label') or '')
    if role != 'textField':
        continue
    if '编辑器' in lab and (not name or name in lab):
        print(e.get('id'))
        sys.exit(0)
    if '编辑器' in lab and not fallback:
        fallback = str(e.get('id') or '')
print(fallback)
PY
}

# 编辑器元素截图（gutter 证据用）：返回是否成功
# 用法：ide_editor_frame <see.json> → 输出 "x y w h"
ide_editor_frame() {
    local json="$1"
    python3 - "$json" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
for e in (d.get('data') or {}).get('ui_elements') or []:
    if str(e.get('role') or '') == 'textField' and '编辑器' in str(e.get('label') or ''):
        b = e.get('bounds') or {}
        print('%d %d %d %d' % (b.get('x', 0), b.get('y', 0), b.get('width', 0), b.get('height', 0)))
        break
PY
}

# 聚焦编辑器：元素级点击 → 校验 focused_element.role ∈ {AXTextArea, AXTextField}
# 失败再退回坐标点击（编辑器元素 bounds 中心）并再次校验。
# 用法：ide_focus_editor [文件名片段]
ide_focus_editor() {
    local name="${1:-}"
    local tmp role eid coord
    tmp="$(mktemp /tmp/pk-focus-editor.XXXXXX)"
    if ! pk_see "$tmp" >/dev/null 2>&1; then
        rm -f "$tmp"
        pk_warn "ide_focus_editor: 抓 AX 失败"
        return 1
    fi
    eid="$(ide_editor_element_id "$tmp" "$name")"
    if [ -n "$eid" ]; then
        pk_click_on "$eid" >/dev/null 2>&1 || pk_warn "编辑器元素点击失败: $eid"
    fi
    sleep_s 0.35
    pk_see "$tmp" >/dev/null 2>&1
    role="$(ax_focused_role "$tmp")"
    case "$role" in
        AXTextArea|AXTextField)
            rm -f "$tmp"
            return 0
            ;;
    esac
    pk_warn "元素点击后焦点角色=[$role]，退回坐标点击编辑器中心"
    local frame
    frame="$(ide_editor_frame "$tmp")"
    rm -f "$tmp"
    if [ -z "$frame" ]; then
        pk_warn "ide_focus_editor: AX 中没有编辑器元素"
        return 1
    fi
    coord="$(python3 -c "
import sys
x,y,w,h=[int(v) for v in '${frame}'.split()]
print('%d,%d'%(x+min(w//2, 400), y+min(h//2, 300)))" 2>/dev/null)"
    if [ -n "$coord" ]; then
        pk_click_at "${coord%,*}" "${coord#*,}" >/dev/null 2>&1 || true
        sleep_s 0.35
    fi
    tmp="$(mktemp /tmp/pk-focus-editor.XXXXXX)"
    pk_see "$tmp" >/dev/null 2>&1
    role="$(ax_focused_role "$tmp")"
    rm -f "$tmp"
    case "$role" in
        AXTextArea|AXTextField) return 0 ;;
        *) pk_warn "聚焦编辑器失败，焦点角色=[$role]"; return 1 ;;
    esac
}

# 读状态栏光标位置（"行:列"），输出如 "5:1"；读不到输出空
# 用法：ide_status_line <see.json>
ide_status_line() {
    local json="$1"
    [ -f "$json" ] || return 0
    python3 - "$json" <<'PY'
import json, re, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
els = (d.get('data') or {}).get('ui_elements') or []
pat_lc = re.compile(r'^\s*(\d+):(\d+)\s*$')
pat_cn = re.compile(r'行\s*(\d+)[,，]\s*列\s*(\d+)')
for e in els:
    lab = str(e.get('label') or '')
    m = pat_lc.match(lab)
    if m:
        print('%s:%s' % (m.group(1), m.group(2)))
        sys.exit(0)
    m = pat_cn.search(lab)
    if m:
        print('%s:%s' % (m.group(1), m.group(2)))
        sys.exit(0)
print('')
PY
}

# 读状态栏行号（只取行）
ide_status_row() {
    local s
    s="$(ide_status_line "$1")"
    printf '%s' "${s%%:*}"
}

# 把光标定位到指定行（多策略 + 每次验证）
# 策略 A：Cmd+Home 到文件头，再 Down×(N-1)
# 策略 B：查找操作「转到行/列…」→ 粘贴行号 → Enter
# 用法：ide_goto_line <行号> [文件名片段]
ide_goto_line() {
    local line="$1"
    local name="${2:-}"
    local tmp row tries
    ide_focus_editor "$name" >/dev/null 2>&1 || pk_warn "ide_goto_line: 编辑器聚焦失败，继续尝试定位"

    # --- 策略 A：Cmd+Home + Down ---
    os_keycode 115 "cmd"      # 115 = Home
    sleep_s 0.3
    local i=1
    while [ "$i" -lt "$line" ]; do
        os_keycode 125 ""     # 125 = Down
        sleep_s 0.05
        i=$((i + 1))
    done
    sleep_s 0.3
    tmp="$(mktemp /tmp/pk-goto.XXXXXX)"
    pk_see "$tmp" >/dev/null 2>&1
    row="$(ide_status_row "$tmp")"
    if [ "$row" = "$line" ]; then
        rm -f "$tmp"
        pk_log "定位到第 $line 行（策略 A：Cmd+Home + Down）"
        return 0
    fi
    pk_warn "策略 A 失败（期望 ${line}，实际 ${row:-未知}），改用查找操作「转到行」"

    # --- 策略 B：查找操作「转到行/列…」 ---
    tries=0
    while [ "$tries" -lt 2 ]; do
        tries=$((tries + 1))
        os_find_action "转到行" --no-enter
        os_keycode 36 ""
        sleep_s 0.6
        # 转到行对话框：直接粘贴行号
        os_paste_text "$line" >/dev/null 2>&1 || true
        sleep_s 0.3
        os_keycode 36 ""
        sleep_s 0.5
        pk_see "$tmp" >/dev/null 2>&1
        row="$(ide_status_row "$tmp")"
        if [ "$row" = "$line" ]; then
            rm -f "$tmp"
            pk_log "定位到第 $line 行（策略 B：查找操作 转到行）"
            return 0
        fi
        os_close_popups 2 >/dev/null 2>&1 || true
    done
    rm -f "$tmp"
    pk_warn "ide_goto_line 未能定位到第 $line 行"
    return 1
}

# ////////////////  编辑器焦点与定位  end  //////////////////


# ////////////////  收藏树徽标  start  //////////////////

# 读「项目收藏 (N)」徽标数字；读不到输出空
# 用法：ide_badge_count <see.json> [正则]
ide_badge_count() {
    local json="$1"
    local rx="${2:-项目收藏}"
    [ -f "$json" ] || return 0
    python3 - "$json" "$rx" <<'PY'
import json, re, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
rx = re.compile(sys.argv[2])
for e in (d.get('data') or {}).get('ui_elements') or []:
    lab = str(e.get('label') or '')
    if rx.search(lab):
        m = re.search(r'\((\d+)\)', lab)
        if m:
            print(m.group(1))
            sys.exit(0)
print('')
PY
}

# 等待徽标数字变化到满足条件（轮询 AX，不用裸 sleep 当判定）
# 用法：ide_wait_badge <期望数字> [超时秒] [正则]
ide_wait_badge() {
    local want="$1"
    local tmo="${2:-$T_TREE_REFRESH}"
    local rx="${3:-项目收藏}"
    local tmp i=0
    tmp="$(mktemp /tmp/pk-badge.XXXXXX)"
    while [ "$i" -lt $((tmo * 2)) ]; do
        if pk_see "$tmp" >/dev/null 2>&1; then
            if [ "$(ide_badge_count "$tmp" "$rx")" = "$want" ]; then
                rm -f "$tmp"
                return 0
            fi
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    rm -f "$tmp"
    return 1
}

# ////////////////  收藏树徽标  end  //////////////////


# ////////////////  收藏动作（添加/移除）  start  //////////////////

# 通过「查找操作」执行收藏动作（本机唯一稳定的动作入口）
#   实测：Ctrl+Alt+F11（AppleScript key code 103 / peekaboo press）都不产生动作；
#   工具栏「添加收藏」按钮点击后也没有变化；只有「查找操作」能稳定触发。
# 查询文本会命中多条（如「西文」排第一），用 down 次数选目标项。
# 用法：ide_run_action_find <查询文本> [down次数] [动作后确认次数]
ide_run_action_find() {
    local query="$1"
    local down="${2:-1}"
    local confirms="${3:-3}"
    os_close_popups 2 >/dev/null 2>&1 || true
    os_find_action "$query" --down "$down" --no-enter || return 1
    os_keycode 36 ""
    sleep_s 0.8
    # 作用域选择弹窗 / 成功提示都靠「有弹窗才回车」逐层确认
    os_confirm_popup_enter "$confirms"
}

# 读当前徽标（内部抓一次 AX）
ide_badge_from_see() {
    local tmp
    tmp="$(mktemp /tmp/pk-badge-now.XXXXXX)"
    if pk_see "$tmp" >/dev/null 2>&1; then
        ide_badge_count "$tmp" "${1:-$RX_PROJECT_SCOPE}"
    fi
    rm -f "$tmp"
}

# IDE 的窗口标题列表（System Events）
os_window_titles() {
    osascript -e "tell application \"System Events\" to tell process \"${IDE_PROC_NAME:-phpstorm}\" to return name of every window" 2>/dev/null
}

# 是否存在标题包含指定文本的窗口（用于区分「选择助记符」对话框与普通弹窗）
os_window_title_contains() {
    os_window_titles | tr ',' '\n' | grep -q -- "$1"
}

# 添加/移除匿名行收藏（切换语义），带「结果验证」的重试：
#   查找操作的结果列表按相关度/最近使用排序，Down 次数不稳定（实测 BM-01 之后「添加收藏」被顶到第一，
#   再按 Down 1 就落到「添加助记收藏」并弹出助记符对话框）。这里改成：
#   依次尝试 Down=0,1,2,3；每次执行后检查「是否弹出助记符对话框」（弹了说明选错 → Esc 放弃），
#   否则确认作用域选择弹窗，最后用徽标变化判断是否真的生效。
# 返回 0=徽标已变化；1=多次尝试均未生效
ide_toggle_bookmark_findaction() {
    local before now d
    before="$(ide_badge_from_see)"
    [ -z "$before" ] && return 1
    for d in 0 1 2; do
        os_close_popups 4 >/dev/null 2>&1 || true
        if ! os_find_action "添加收藏" --down "$d" --no-enter; then
            return 1
        fi
        os_keycode 36 ""
        # 0.6s 内先看窗口标题（便宜）：若弹的是「选择助记符」说明选错了动作，立刻 Esc 退出
        sleep_s 0.6
        if os_window_title_contains "助记符"; then
            pk_warn "查找操作命中「添加助记收藏」（down=${d}），取消后换下一个位置"
            os_keycode 53 ""
            sleep_s 0.5
            os_close_popups 2 >/dev/null 2>&1 || true
            continue
        fi
        os_confirm_popup_enter 4 >/dev/null 2>&1 || true
        now="$(ide_badge_from_see)"
        if [ -n "$now" ] && [ "$now" != "$before" ]; then
            pk_log "收藏切换生效：down=${d} badge ${before} -> ${now}"
            return 0
        fi
        os_close_popups 2 >/dev/null 2>&1 || true
    done
    return 1
}

# 添加助记收藏：查找操作「添加助记收藏」→ 作用域选择 → 助记符对话框选指定助记符
# 用法：ide_add_mnemonic_findaction <助记符>
ide_add_mnemonic_findaction() {
    local mnemonic="${1:-3}"
    local before now d tmp eid
    before="$(ide_badge_from_see)"
    [ -z "$before" ] && return 1
    for d in 0 1 2; do
        os_close_popups 4 >/dev/null 2>&1 || true
        if ! os_find_action "添加助记收藏" --down "$d" --no-enter; then
            return 1
        fi
        os_keycode 36 ""
        sleep_s 0.9
        # 作用域选择弹窗（无名窗口）：先回车确认
        if ! os_window_title_contains "助记符"; then
            if os_popup_present; then
                os_keycode 36 ""
                sleep_s 0.9
            fi
        fi
        if ! os_window_title_contains "助记符"; then
            pk_warn "查找操作未命中「添加助记收藏」（down=${d}）"
            os_close_popups 3 >/dev/null 2>&1 || true
            continue
        fi
        # 助记符对话框：优先点数字按钮，其次直接敲数字
        tmp="$(mktemp /tmp/pk-mnemonic.XXXXXX)"
        pk_see "$tmp" >/dev/null 2>&1 || true
        eid="$(ax_find_id "$tmp" "^${mnemonic}$")"
        if [ -n "$eid" ]; then
            pk_click_on "$eid" >/dev/null 2>&1 || true
            sleep_s 0.4
        else
            os_type_ascii "$mnemonic"
            sleep_s 0.4
        fi
        rm -f "$tmp"
        os_confirm_popup_enter 2 >/dev/null 2>&1 || true
        now="$(ide_badge_from_see)"
        if [ -n "$now" ] && [ "$now" != "$before" ]; then
            pk_log "助记收藏生效：down=${d} badge ${before} -> ${now}"
            return 0
        fi
        os_close_popups 2 >/dev/null 2>&1 || true
    done
    return 1
}

# ////////////////  收藏动作 end  //////////////////


# ////////////////  工具窗口  start  //////////////////

# 确保收藏工具窗口打开（Alt+2 是切换语义，已打开则直接返回）
ide_ensure_tool_window() {
    local tmp
    tmp="$(mktemp /tmp/pk-toolwin.XXXXXX)"
    if pk_see "$tmp" >/dev/null 2>&1 && ax_has_label "$tmp" "$RX_PROJECT_SCOPE"; then
        rm -f "$tmp"
        return 0
    fi
    rm -f "$tmp"
    os_keycode 19 "option"   # Alt+2
    sleep_s "$T_SETTLE"
    ax_wait_label "$RX_PROJECT_SCOPE" "$T_TREE_REFRESH"
}

# ////////////////  工具窗口  end  //////////////////
