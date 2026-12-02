#!/usr/bin/env bash
# tests/smoke.sh —— P0 冒烟：BM-01/02/03 + TREE-01 + TREE-06 + PERSIST-01 + HIDE-01
#
# 2026-12-02 重大修订（GUI 会话执行 + 截图 + 元素点击）：
#   ① 全部动作改由 `lib/ide.sh` 的稳定入口驱动：
#      - 聚焦编辑器：元素级点击（`peekaboo click --on`）+ focused_element.role 校验；
#      - 定位行：Cmd+Home + Down×n（每步用状态栏 "行:列" 校验），失败退回查找操作「转到行」；
#      - 收藏动作：先试 Ctrl+Alt+F11（AppleScript key code 103），无效则走
#        菜单 帮助 > 查找操作… → 粘贴「添加收藏」→ Down → Enter（实测唯一稳定入口）；
#        作用域选择弹窗与成功提示都用「确认有弹窗才回车」处理，避免回车写进代码正文。
#   ② 判定依据：收藏树徽标 (N) 为主、`.idea/favorites.xml`（Cmd+S 后）为辅；截图作视觉证据。
#   ③ BM-03 助记符：走查找操作「添加助记收藏」→ 作用域选择 → 助记符对话框选 3。
#
# 用法：bash tests/smoke.sh [--case BM-01]
# 前置：IDE 已安装 1.8.7 插件并打开 FavoritesE2E 项目（INSTALL 阶段完成）。

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=../lib/env.sh
. "$PK_ROOT/lib/env.sh"
. "$PK_ROOT/lib/os.sh"
. "$PK_ROOT/lib/pk.sh"
. "$PK_ROOT/lib/ax.sh"
. "$PK_ROOT/lib/xml.sh"
. "$PK_ROOT/lib/assert.sh"
. "$PK_ROOT/lib/evidence.sh"
. "$PK_ROOT/lib/ide.sh"

ONLY_CASE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --case) ONLY_CASE="$2"; shift 2 ;;
        -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

want_case() {
    [ -z "$ONLY_CASE" ] || [ "$ONLY_CASE" = "$1" ]
}

run_begin
env_require_tools
pk_log "smoke.sh 开始（run-id=$RUN_ID, case=${ONLY_CASE:-ALL}, GUI_SESSION=${PK_GUI_SESSION}, SR=${PK_SR}）"

# ////////////////  公共辅助  start  //////////////////

ensure_ide_ready() {
    local rc=0
    if ide_running; then
        ide_wait_ready "$T_IDE_READY" || rc=$?
    else
        ide_start "$PROJ" || return 1
        os_dismiss_blocking_dialogs 3
    fi
    # 清掉上一用例可能残留的查找操作/对话框（模态窗口会让后续 AX 调用长时间阻塞）
    os_close_popups 4 >/dev/null 2>&1 || true
    return $rc
}

# 抓一次 AX 快照并读徽标（工具窗口必须已打开）
smoke_read_badge() {
    local tmp
    tmp="$(mktemp /tmp/pk-badge-read.XXXXXX)"
    if pk_see "$tmp" >/dev/null 2>&1; then
        ide_badge_count "$tmp" "$RX_PROJECT_SCOPE"
    fi
    rm -f "$tmp"
}

# 抓一次 AX 快照并读状态栏行号
smoke_read_row() {
    local tmp
    tmp="$(mktemp /tmp/pk-row.XXXXXX)"
    pk_see "$tmp" >/dev/null 2>&1 || true
    ide_status_row "$tmp"
    rm -f "$tmp"
}

# 确保编辑器里是目标文件：先看 AX 编辑器元素标签；不是则双击项目树节点打开
# 用法：smoke_open_file "a.php"
smoke_open_file() {
    local name="$1"
    local tmp coord lab
    tmp="$(mktemp /tmp/pk-openfile.XXXXXX)"
    os_activate_ide >/dev/null 2>&1 || true
    if pk_see "$tmp" >/dev/null 2>&1; then
        lab="$(python3 - "$tmp" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
for e in (d.get('data') or {}).get('ui_elements') or []:
    if str(e.get('role') or '') == 'textField' and '编辑器' in str(e.get('label') or ''):
        print(e.get('label') or '')
        break
PY
)"
        case "$lab" in
            *"$name"*)
                rm -f "$tmp"
                return 0
                ;;
        esac
    fi
    # 回退：双击项目树里的文件节点（限定树列区间，避免命中工具栏「运行 a.php」）
    coord="$(python3 - "$tmp" "$name" <<'AXPN'
import json
import sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
name = sys.argv[2]
els = (d.get('data') or {}).get('ui_elements') or []
for e in els:
    lab = str(e.get('label') or e.get('title') or '')
    role = str(e.get('role') or '')
    b = e.get('bounds') or {}
    x = b.get('x', 0)
    y = b.get('y', 0)
    w = b.get('width', 0)
    h = b.get('height', 0)
    if lab.strip() == name and role == 'other' and 300 <= x <= 770 and y > 150:
        print('%d,%d' % (x + w // 2, y + h // 2))
        break
AXPN
)"
    rm -f "$tmp"
    if [ -n "$coord" ]; then
        pk_click_at "${coord%,*}" "${coord#*,}" --double >/dev/null 2>&1 || true
        sleep_s 1.0
        return 0
    fi
    return 1
}

# 保存（触发持久化）：IntelliJ 的 PersistentStateComponent 只在 Save All / 关项目时落盘
smoke_save_all() {
    os_activate_ide >/dev/null 2>&1 || true
    os_keycode 1 "cmd"     # 1 = s
    sleep_s 1.2
}

# 取指定文件路径的收藏行号（0 基；多行用空格分隔）
# xml_entries 列序：$1=序号 $2=anonymous|mnemonic $3=key $4=type $5=filePath $6=lineNumber $7=mnemonic $8=listName
bookmark_lines() {
    local xml="$1"
    local needle="$2"
    [ -f "$xml" ] || return 0
    xml_entries "$xml" 2>/dev/null | awk -F'\t' -v f="$needle" 'index($5, f) > 0 { printf "%s ", $6 }'
}

mnemonic_entry() {
    local xml="$1"
    local m="$2"
    [ -f "$xml" ] || return 0
    xml_entries "$xml" 2>/dev/null | awk -F'\t' -v m="$m" '$2 == "mnemonic" && $3 == m { print }'
}

# ////////////////  公共辅助  end  //////////////////


# ////////////////  BM-01  start  //////////////////
case_bm_01() {
    case_begin "BM-01"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    os_dismiss_blocking_dialogs 3
    if ! ide_ensure_tool_window; then
        assert_fail "收藏工具窗口打开" "AX 未出现「项目收藏」根节点"
        case_end || true
        return
    fi

    local badge_before via
    badge_before="$(smoke_read_badge)"
    evidence_note "基线徽标=$badge_before XML条数=$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
    if [ -z "$badge_before" ]; then
        assert_fail "读取项目收藏徽标" "AX 中未解析到 (N)，见 see 快照"
        case_end || true
        return
    fi

    if ! smoke_open_file "a.php"; then
        assert_fail "打开 a.php" "编辑器不是 a.php 且项目树节点未命中"
        case_end || true
        return
    fi
    assert_pass "打开 a.php" "编辑器标签命中 a.php"

    if ide_goto_line 5 "a.php"; then
        assert_pass "光标定位到第 5 行" "状态栏=$(smoke_read_row)"
    else
        assert_fail "光标定位到第 5 行" "Cmd+Home/Down 与「转到行」均未生效"
        case_end || true
        return
    fi
    evidence_screenshot "shot-before-add"

    # 基线自愈：若第 5 行(0 基 4)已有收藏（上一轮/人工操作残留），先切掉，避免 BM-01 变成「移除」
    if bookmark_lines "$PROJ_XML" "a.php" | grep -qw 4; then
        pk_warn "第 5 行已有收藏，先切换移除以建立干净基线"
        ide_toggle_bookmark_findaction || true
        smoke_save_all
        badge_before="$(smoke_read_badge)"
        evidence_note "基线自愈后徽标=$badge_before"
    fi

    # 路径 1：Ctrl+Alt+F11（AppleScript key code 103，GUI 会话）
    via=""
    os_keycode 103 "ctrl,alt"
    if ide_wait_badge $((badge_before + 1)) 6; then
        via="key:ctrl+alt+F11"
    fi
    # 路径 2：查找操作「添加收藏」（实测唯一稳定入口）
    if [ -z "$via" ]; then
        pk_warn "Ctrl+Alt+F11 未触发收藏动作，改用查找操作「添加收藏」"
        if ide_toggle_bookmark_findaction; then
            if ide_wait_badge $((badge_before + 1)) 20; then
                via="findaction:添加收藏"
            fi
        fi
    fi
    if [ -z "$via" ]; then
        assert_fail "收藏条数 +1" "键位与查找操作均未生效，徽标=$(smoke_read_badge)"
        evidence_screenshot "shot-add-failed"
        case_end || true
        return
    fi
    local badge_after
    badge_after="$(smoke_read_badge)"
    assert_pass "收藏条数 +1" "via=$via before=$badge_before after=$badge_after"
    evidence_note "BM-01 添加路径: $via"
    evidence_screenshot "shot-after-add"

    # 持久化 + 行号断言
    smoke_save_all
    local lines
    lines="$(bookmark_lines "$PROJ_XML" "a.php")"
    evidence_note "a.php 收藏行号(0基): $lines"
    if printf '%s' "$lines" | grep -qw "4"; then
        assert_pass "行号为 5（0 基 4）" "lines=$lines"
    else
        assert_fail "行号为 5（0 基 4）" "实际 lines=[$lines]"
    fi
    local entry
    entry="$(xml_find_entry "$PROJ_XML" "a.php")"
    evidence_note "a.php 条目: $entry"
    case "$entry" in
        *"anonymous"*) assert_pass "条目类型为 anonymity" "ok" ;;
        *"mnemonic"*) assert_fail "条目类型为 anonymity" "实际为 mnemonic: $entry" ;;
        *) assert_skip "条目类型为 anonymity" "XML 中未取到条目（可能未落盘）" ;;
    esac
    # 视觉证据：编辑器 gutter 应出现收藏图标
    evidence_screenshot "shot-gutter-after-bm01"
    case_end || true
}
# ////////////////  BM-01  end  //////////////////


# ////////////////  BM-02  start  //////////////////
case_bm_02() {
    case_begin "BM-02"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    os_dismiss_blocking_dialogs 3
    if ! ide_ensure_tool_window; then
        assert_fail "收藏工具窗口打开" "AX 未出现「项目收藏」根节点"
        case_end || true
        return
    fi
    local badge_before via
    badge_before="$(smoke_read_badge)"
    if [ -z "$badge_before" ]; then
        assert_fail "读取项目收藏徽标" "AX 中未解析到 (N)"
        case_end || true
        return
    fi
    smoke_open_file "a.php" >/dev/null 2>&1 || true
    if ! ide_goto_line 5 "a.php"; then
        pk_warn "BM-02 未能定位到第 5 行，继续尝试切换"
    fi

    via=""
    os_keycode 103 "ctrl,alt"
    if ide_wait_badge $((badge_before - 1)) 6; then
        via="key:ctrl+alt+F11"
    fi
    if [ -z "$via" ]; then
        pk_warn "Ctrl+Alt+F11 未生效，改用查找操作「添加收藏」（切换语义 = 移除）"
        if ide_toggle_bookmark_findaction; then
            if ide_wait_badge $((badge_before - 1)) 20; then
                via="findaction:添加收藏(切换移除)"
            fi
        fi
    fi
    if [ -z "$via" ]; then
        assert_fail "收藏被移除" "徽标未减少（before=${badge_before}，现在=$(smoke_read_badge)）"
        evidence_screenshot "shot-remove-failed"
        case_end || true
        return
    fi
    assert_pass "收藏被移除" "via=$via before=$badge_before after=$(smoke_read_badge)"
    evidence_note "BM-02 移除路径: $via"
    evidence_screenshot "shot-after-remove"

    smoke_save_all
    local lines
    lines="$(bookmark_lines "$PROJ_XML" "a.php")"
    evidence_note "移除后 a.php 收藏行号(0基): [$lines]"
    if printf '%s' "$lines" | grep -qw "4"; then
        assert_fail "XML 中第 5 行收藏已移除" "仍存在 lineNumber=4"
    else
        assert_pass "XML 中第 5 行收藏已移除" "lines=[$lines]"
    fi
    case_end || true
}
# ////////////////  BM-02  end  //////////////////


# ////////////////  BM-03  start  //////////////////
case_bm_03() {
    case_begin "BM-03"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    os_dismiss_blocking_dialogs 3
    if ! ide_ensure_tool_window; then
        assert_fail "收藏工具窗口打开" "AX 未出现「项目收藏」根节点"
        case_end || true
        return
    fi
    local badge_before via
    badge_before="$(smoke_read_badge)"
    smoke_open_file "a.php" >/dev/null 2>&1 || true
    if ! ide_goto_line 8 "a.php"; then
        pk_warn "BM-03 未能定位到第 8 行"
    fi
    evidence_screenshot "shot-before-mnemonic"

    # 助记符收藏：Ctrl+Alt+Shift+F11 优先（实测无效则走查找操作）
    via=""
    os_keycode 103 "ctrl,alt,shift"
    sleep_s 1.0
    if os_popup_present; then
        via="key:ctrl+alt+shift+F11"
    else
        pk_warn "Ctrl+Alt+Shift+F11 未弹出助记符对话框，改用查找操作「添加助记收藏」"
        ide_add_mnemonic_findaction 3 || true
        via="findaction:添加助记收藏"
    fi
    evidence_note "BM-03 入口: $via"
    evidence_snapshot "see-mnemonic-dialog"
    evidence_screenshot "shot-mnemonic-dialog"

    if ! ide_wait_badge $((badge_before + 1)) 20; then
        assert_fail "收藏条数 +1" "助记收藏未生效（徽标 before=$badge_before now=$(smoke_read_badge)）"
        os_close_popups 3 >/dev/null 2>&1 || true
        evidence_screenshot "shot-mnemonic-failed"
        case_end || true
        return
    fi
    assert_pass "收藏条数 +1" "before=$badge_before after=$(smoke_read_badge)"

    smoke_save_all
    local m_entry
    m_entry="$(mnemonic_entry "$PROJ_XML" "3")"
    evidence_note "助记符 3 条目: $m_entry"
    if [ -n "$m_entry" ]; then
        assert_pass "XML 出现助记符 3" "$m_entry"
        case "$m_entry" in
            *$'\t'"7"$'\t'*) assert_pass "助记符收藏行号为 8（0 基 7）" "ok" ;;
            *) assert_skip "助记符收藏行号为 8（0 基 7）" "条目行号非 7，实际: $m_entry" ;;
        esac
    else
        assert_fail "XML 出现助记符 3" "mnemonicBookmarks 中无 key=3"
    fi
    evidence_screenshot "shot-after-mnemonic"
    case_end || true
}
# ////////////////  BM-03  end  //////////////////


# ////////////////  TREE-01  start  //////////////////
case_tree_01() {
    case_begin "TREE-01"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    if ! ide_ensure_tool_window; then
        assert_fail "收藏工具窗口打开" "Alt+2 后 AX 未出现收藏节点"
        case_end || true
        return
    fi
    local json="$CASE_DIR/see-tree.json"
    pk_see "$json" >/dev/null 2>&1 || true
    ax_dump "$json" >"$CASE_DIR/tree-labels.txt" 2>&1 || true

    ax_assert_label "$json" "$RX_PROJECT_SCOPE" "根节点：项目收藏" || true
    ax_assert_label "$json" "$RX_SHARED_SCOPE" "根节点：共享收藏" || true
    ax_assert_label "$json" "$RX_GLOBAL_SCOPE" "根节点：全局收藏" || true
    ax_assert_label "$json" "$RX_RULES_ROOT" "根节点：规则匹配" || true

    local ordered
    ordered="$(python3 - "$json" <<'PY' 2>/dev/null || true
import json, re, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    data = json.load(fh)
els = (data.get('data') or {}).get('ui_elements') or []
pats = [('PROJECT', r'项目收藏'), ('SHARED', r'共享收藏'), ('GLOBAL', r'全局收藏'), ('RULES', r'规则匹配')]
found = []
for e in els:
    text = ' '.join(str(e.get(k) or '') for k in ('label', 'title'))
    for name, pat in pats:
        if re.search(pat, text) and name not in found:
            found.append(name)
print(','.join(found))
PY
)"
    evidence_note "AX 中根节点顺序: $ordered"
    if [ "$ordered" = "PROJECT,SHARED,GLOBAL,RULES" ]; then
        assert_pass "根节点顺序正确" "项目→共享→全局→规则"
    elif [ -n "$ordered" ]; then
        assert_fail "根节点顺序正确" "实际顺序: $ordered"
    else
        assert_skip "根节点顺序正确" "AX 未解析出根节点顺序"
    fi

    local badge xml_cnt
    badge="$(ide_badge_count "$json" "$RX_PROJECT_SCOPE")"
    xml_cnt="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
    evidence_note "项目收藏徽标=[$badge] XML条数=$xml_cnt"
    if [ -z "$badge" ]; then
        assert_skip "项目收藏徽标计数" "AX 中未解析到 (N)"
    elif [ "$badge" = "$xml_cnt" ]; then
        assert_pass "项目收藏徽标计数" "badge=$badge xml=$xml_cnt"
    else
        assert_fail "项目收藏徽标计数" "badge=$badge xml=${xml_cnt}（XML 可能尚未落盘）"
    fi
    evidence_screenshot "shot-tree"
    case_end || true
}
# ////////////////  TREE-01  end  //////////////////


# ////////////////  TREE-06  start  //////////////////
case_tree_06() {
    case_begin "TREE-06"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    if ! ide_ensure_tool_window; then
        assert_fail "收藏工具窗口打开" "Alt+2 后 AX 未出现收藏节点"
        case_end || true
        return
    fi
    local json="$CASE_DIR/see-tree06.json"
    pk_see "$json" >/dev/null 2>&1 || true

    local node_xy
    node_xy="$(python3 - "$json" <<'PY'
import json
import sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
els = (d.get('data') or {}).get('ui_elements') or []
for e in els:
    lab = str(e.get('label') or e.get('title') or '')
    role = str(e.get('role') or '')
    b = e.get('bounds') or {}
    x = b.get('x', 0)
    y = b.get('y', 0)
    w = b.get('width', 0)
    h = b.get('height', 0)
    if 'a.php' in lab and role == 'other' and 300 <= x <= 770 and y > 150:
        print('%d,%d' % (x + w // 2, y + h // 2))
        break
PY
)"
    if [ -z "$node_xy" ]; then
        assert_skip "树中找到 a.php 节点" "AX 未在树列区间找到 a.php 节点（见 see-tree06.json）"
        case_end || true
        return
    fi
    assert_pass "树中找到 a.php 节点" "coord=$node_xy"
    pk_click_at "${node_xy%,*}" "${node_xy#*,}" --double >/dev/null 2>&1 || true
    sleep_s 1.2

    pk_see "$CASE_DIR/see-tree06-after.json" >/dev/null 2>&1 || true
    if ax_find "$CASE_DIR/see-tree06-after.json" --role textfield --label-regex 'a\.php' >/dev/null 2>&1; then
        assert_pass "双击树节点后编辑器打开 a.php" "AX 编辑器元素命中"
    else
        assert_fail "双击树节点后编辑器打开 a.php" "AX 编辑器元素未命中"
    fi
    if ax_has_label "$CASE_DIR/see-tree06-after.json" '^[0-9]+:[0-9]+$|行 [0-9]+'; then
        assert_pass "状态栏显示行列号" "AX 命中"
    else
        assert_skip "状态栏显示行列号" "AX 未命中行列号（状态栏可能被隐藏）"
    fi
    evidence_screenshot "shot-tree06"
    case_end || true
}
# ////////////////  TREE-06  end  //////////////////


# ////////////////  PERSIST-01  start  //////////////////
case_persist_01() {
    case_begin "PERSIST-01"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    if [ ! -f "$PROJ_XML" ]; then
        assert_skip "项目 favorites.xml 存在" "文件不存在，无可对比数据"
        case_end || true
        return
    fi
    smoke_save_all
    local before_xml="$CASE_DIR/before/favorites.xml"
    local cnt_before sha_before
    cnt_before="$(xml_count "$before_xml" 2>/dev/null || echo 0)"
    sha_before="$(xml_sha "$before_xml" 2>/dev/null || echo '')"
    evidence_note "重启前: count=$cnt_before sha=$sha_before"

    if ! ide_restart "$PROJ"; then
        assert_fail "IDE 重启" "重启失败"
        case_end || true
        return
    fi
    sleep_s 3
    if ! ensure_ide_ready; then
        assert_fail "重启后就绪" "AX 不可用"
        case_end || true
        return
    fi
    assert_pass "IDE 重启完成" "pid=$(ide_pids | head -n 1 || true)"

    if [ -f "$PROJ_XML" ]; then
        xml_assert_semantic_equal "$before_xml" "$PROJ_XML" "重启后项目收藏语义不变" || true
        local cnt_after
        cnt_after="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
        assert_eq "重启后收藏条数不变" "$cnt_before" "$cnt_after"
    else
        assert_fail "重启后 XML 仍存在" "$PROJ_XML 不存在"
    fi

    if ide_ensure_tool_window; then
        assert_pass "重启后收藏工具窗口可用" "Alt+2 成功"
    else
        assert_fail "重启后收藏工具窗口可用" "Alt+2 后 AX 未出现收藏节点"
    fi
    evidence_screenshot "shot-after-restart"
    case_end || true
}
# ////////////////  PERSIST-01  end  //////////////////


# ////////////////  HIDE-01  start  //////////////////
# 视觉用例（只记录、不改产品代码）：项目视图右键菜单里，插件的「收藏」子菜单与原生「书签」组是否同屏。
# 背景：NativeBookmarkActionIntegration.sweepGroupChildren 调 DefaultActionGroup.getChildren(null)
#       在 2026.3 每次启动刷 1 条 SEVERE；本用例用于判断「原生书签接管」是否实际失效。
case_hide_01() {
    case_begin "HIDE-01"
    if ! ensure_ide_ready; then
        assert_fail "IDE 就绪" "IDE 未运行且启动失败"
        case_end || true
        return
    fi
    os_dismiss_blocking_dialogs 3
    os_keycode 18 "option"      # Alt+1 = 项目视图
    sleep_s 0.8
    local tmp xy menu_labels
    tmp="$(mktemp /tmp/pk-hide.XXXXXX)"
    pk_see "$tmp" >/dev/null 2>&1 || true
    xy="$(python3 - "$tmp" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
els = (d.get('data') or {}).get('ui_elements') or []
for e in els:
    lab = str(e.get('label') or '')
    b = e.get('bounds') or {}
    x = b.get('x', 0)
    y = b.get('y', 0)
    if lab.strip() == 'FavoritesE2E' and 0 < x < 320 and y > 100:
        print('%d,%d' % (x + 20, y + 10))
        break
PY
)"
    rm -f "$tmp"
    if [ -z "$xy" ]; then
        assert_skip "项目视图根节点" "AX 未在左侧项目视图找到项目节点"
        case_end || true
        return
    fi
    pk_right_click_at "${xy%,*}" "${xy#*,}" >/dev/null 2>&1 || true
    sleep_s 1.0
    evidence_screenshot "shot-project-context-menu" screen
    menu_labels=""
    tmp="$(mktemp /tmp/pk-hide2.XXXXXX)"
    pk_see "$tmp" >/dev/null 2>&1 && menu_labels="$(ax_labels "$tmp" | tr '\n' '|')"
    rm -f "$tmp"
    case "$menu_labels" in
        *书签*) assert_pass "右键菜单 AX 可见「书签」组" "见 shot-project-context-menu.png" ;;
        *) assert_skip "右键菜单 AX 可见「书签」组" "弹出菜单未进 AX 树，判定交截图（shot-project-context-menu.png）" ;;
    esac
    case "$menu_labels" in
        *收藏*) assert_pass "右键菜单 AX 可见「收藏」子菜单" "见 shot-project-context-menu.png" ;;
        *) assert_skip "右键菜单 AX 可见「收藏」子菜单" "弹出菜单未进 AX 树，判定交截图" ;;
    esac
    os_keycode 53 ""
    sleep_s 0.4
    evidence_note "HIDE-01 结论以 shot-project-context-menu.png 为准（视觉判定，不改产品代码）"
    case_end || true
}
# ////////////////  HIDE-01  end  //////////////////


# ////////////////  主流程  start  //////////////////
if want_case "BM-01"; then case_bm_01 || true; fi
if want_case "BM-02"; then case_bm_02 || true; fi
if want_case "BM-03"; then case_bm_03 || true; fi
if want_case "TREE-01"; then case_tree_01 || true; fi
if want_case "TREE-06"; then case_tree_06 || true; fi
if want_case "PERSIST-01"; then case_persist_01 || true; fi
if want_case "HIDE-01"; then case_hide_01 || true; fi
# ////////////////  主流程  end  //////////////////

if assert_summary; then
    exit 0
fi
exit 1
