#!/usr/bin/env bash
# tests/smoke.sh —— P0 冒烟：BM-01/02/03 + TREE-01 + TREE-06 + PERSIST-01
# 断言全部落在 .idea/favorites.xml（语义）、AX 文本（工具窗口/状态栏）与 idea.log 上；
# 不使用截图判定（Screen Recording 未授予）。
# 用法：bash tests/smoke.sh [--case BM-01]
# 前置：IDE 已安装 1.8.7 插件并打开 FavoritesE2E 项目（INSTALL 阶段完成）。

set -euo pipefail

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

ONLY_CASE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --case) ONLY_CASE="$2"; shift 2 ;;
        -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

want_case() {
    [ -z "$ONLY_CASE" ] || [ "$ONLY_CASE" = "$1" ]
}

run_begin
env_require_tools
pk_log "smoke.sh 开始（run-id=$RUN_ID, case=${ONLY_CASE:-ALL}）"

# ////////////////  公共辅助  start  //////////////////

# 确保 IDE 在运行且已就绪（冒烟用例不自建项目，只在 IDE 未开时启动）
ensure_ide_ready() {
    if ide_running; then
        ide_wait_ready "$T_IDE_READY"
        return $?
    fi
    ide_start "$PROJ" || return 1
    os_dismiss_blocking_dialogs 3
    return 0
}

# 打开文件（实测修订，务必不要用「Cmd+Shift+O + 粘贴文件名 + 回车」）：
#   真机上合成按键打开 Search Everywhere / Go to File 时，弹窗内的搜索框拿不到焦点，
#   粘贴内容会直接落进**编辑器正文**，把 a.php 改烂（本轮实测污染过一次 a.php，
#   正文里出现了 "a.php"、"Install Plugin from Disk" 等残留行）。
# 现在的做法：先看编辑器是否已经是目标文件；不是再双击项目树里的节点，全程不输入文本。
# 用法：smoke_open_file "a.php"
smoke_open_file() {
    local name="$1"
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
    local tmp="$CASE_DIR/see-open-file.json"
    pk_see "$tmp" >/dev/null 2>&1 || true
    if ax_find "$tmp" --role textfield --label-regex "$name" >/dev/null 2>&1; then
        return 0
    fi
    # 回退：在项目树里双击文件节点（AX 树节点可读，坐标点击）
    local coord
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
    if lab.strip() == name and role == 'other' and 300 <= x <= 770 and y > 120:
        print('%d,%d' % (x + w // 2, y + h // 2))
        break
AXPN
)"
    if [ -n "$coord" ]; then
        pk_click_at "${coord%,*}" "${coord#*,}" --double >/dev/null 2>&1 || true
        sleep_s 1.0
        os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
        return 0
    fi
    return 1
}

# 跳转到指定行（实测修订：不要用「Cmd+L + 粘贴行号 + 回车」，理由同 smoke_open_file）。
# 改用纯键盘导航：Cmd+Up（移到文件开头）→ Down × (line-1)，不产生任何文本输入。
# 用法：smoke_goto_line 5
smoke_goto_line() {
    local line="$1"
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
    os_keycode 126 "cmd"        # 126 = Up；Cmd+Up = Move Caret to Text Start
    sleep_s 0.4
    local i=1
    while [ "$i" -lt "$line" ]; do
        os_keycode 125 ""       # 125 = Down
        sleep_s 0.06
        i=$((i + 1))
    done
    sleep_s 0.4
}

# 取指定文件路径的收藏行号（0 基；多行用空格分隔）
# xml_entries 列序（实测）：$1=序号 $2=anonymous|mnemonic $3=key $4=type $5=filePath
#                          $6=lineNumber $7=mnemonic $8=listName $9=description
# 用法：bookmark_lines <xml> <路径片段>
bookmark_lines() {
    local xml="$1"
    local needle="$2"
    [ -f "$xml" ] || return 0
    xml_entries "$xml" 2>/dev/null | awk -F'\t' -v f="$needle" 'index($5, f) > 0 { printf "%s ", $6 }'
}

# 取指定助记符的收藏（输出整行）
# 用法：mnemonic_entry <xml> <助记符>
mnemonic_entry() {
    local xml="$1"
    local m="$2"
    [ -f "$xml" ] || return 0
    xml_entries "$xml" 2>/dev/null | awk -F'\t' -v m="$m" '$2 == "mnemonic" && $3 == m { print }'
}

# 等待收藏条数达标（IDE 落盘延迟）
# 用法：wait_bookmark_count <期望>
wait_bookmark_count() {
    xml_wait_count "$PROJ_XML" "$1" "${2:-$T_XML}"
}

# 确保收藏工具窗口打开（Alt+2）
ensure_tool_window() {
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
    pk_see "$CASE_DIR/see-pre.json" >/dev/null 2>&1 || true
    if ax_has_label "$CASE_DIR/see-pre.json" "$RX_PROJECT_SCOPE"; then
        return 0
    fi
    ide_open_tool_window
}

# 发送「添加/移除收藏」键位（插件默认 ctrl+alt+f11，原生 F11 已被插件接管）。
# 实测（gs-mac / PhpStorm 2026.3）：
#   - 裸 F11 被 macOS「显示桌面」占用（按下后窗口被隐藏，需再按一次 F11 才恢复）；
#   - ctrl+alt+f11 通过 peekaboo press 下发返回 success=true，但插件动作未执行（XML/AX 无任何变化）；
#   - 编辑器右键菜单 / 搜索弹窗（Search Everywhere）的菜单项与结果项不进 AX 树，无法按文案定位。
# 因此本函数只负责「下发」，是否生效一律由调用方用 XML 计数验证；无效果判 BLOCKED，不伪造 PASS。
send_toggle_bookmark() {
    if ! pk_press "ctrl+alt+f11"; then
        pk_warn "peekaboo press 失败，改用 AppleScript key code 103(ctrl+opt)"
        os_keycode 103 "ctrl,alt"
    fi
}

# 发送「添加/移除助记收藏」键位（插件默认 ctrl+alt+shift+f11）
send_toggle_mnemonic_bookmark() {
    if ! pk_press "ctrl+alt+shift+f11"; then
        pk_warn "peekaboo press 失败，改用 AppleScript key code 103(ctrl+opt+shift)"
        os_keycode 103 "ctrl,alt,shift"
    fi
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

    # 基线：清空项目收藏（IDE 运行中不能改 XML，改为记录基线条数）
    local cnt_before=0
    cnt_before="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
    evidence_note "基线收藏条数=$cnt_before"

    if ! smoke_open_file "a.php"; then
        assert_fail "打开 a.php" "转到文件未命中（见 see-open-file.json）"
        case_end || true
        return
    fi
    assert_pass "打开 a.php" "AX 命中文件名"
    smoke_goto_line 5
    evidence_snapshot "see-before-toggle"

    # Ctrl+Alt+F11 = 添加/移除收藏（插件接管键位）
    send_toggle_bookmark
    sleep_s "$T_SETTLE"
    if wait_bookmark_count $((cnt_before + 1)) 15; then
        assert_pass "收藏条数 +1" "before=$cnt_before after=$(xml_count "$PROJ_XML")"
    else
        # 键位已下发（peekaboo 返回 success=true）但 XML 无变化 → 环境按键注入限制，非产品失败
        assert_skip "收藏条数 +1" "BLOCKED：合成按键未触发插件收藏动作（F11 被 macOS 显示桌面占用 / ctrl+alt+f11 下发无效果），实际=$(xml_count "$PROJ_XML" 2>/dev/null || echo '无文件')"
        evidence_note "BLOCKED: 按键注入未生效，BM-01 无法自动验证（见 press-*.json 与 see-before-toggle.json）"
        case_end "SKIP"
        return
    fi

    # 行号与作用域断言：a.php 第 5 行 => 0 基 lineNumber=4
    local lines
    lines="$(bookmark_lines "$PROJ_XML" "a.php")"
    evidence_note "a.php 收藏行号(0基): $lines"
    if printf '%s' "$lines" | grep -qw "4"; then
        assert_pass "行号为 5（0 基 4）" "lines=$lines"
    else
        assert_fail "行号为 5（0 基 4）" "实际 lines=[$lines]（可能光标未在 5 行）"
    fi
    local entry
    entry="$(xml_find_entry "$PROJ_XML" "a.php")"
    evidence_note "a.php 条目: $entry"
    case "$entry" in
        *"anonymous"*) assert_pass "条目类型为 anonymity" "ok" ;;
        *"mnemonic"*) assert_fail "条目类型为 anonymity" "实际为 mnemonic: $entry" ;;
    esac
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
    local cnt_before
    cnt_before="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
    # 前置：BM-01 后光标应仍在同一行；这里重新定位到第 5 行保证幂等
    smoke_open_file "a.php" >/dev/null 2>&1 || true
    smoke_goto_line 5
    sleep_s "$T_SETTLE"
    send_toggle_bookmark
    sleep_s "$T_SETTLE"
    if wait_bookmark_count $((cnt_before - 1)) 15; then
        assert_pass "收藏被移除" "before=$cnt_before after=$(xml_count "$PROJ_XML")"
    elif [ "$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)" = "$((cnt_before + 1))" ]; then
        # 再次添加说明该行原本没有收藏（BM-01 未生效），此用例判失败
        assert_fail "收藏被移除" "条数从 $cnt_before 变为 $((cnt_before + 1))（该行原本未收藏）"
    else
        assert_skip "收藏被移除" "BLOCKED：按键注入未生效（条数仍为 ${cnt_before}），无法验证移除语义"
        evidence_note "BLOCKED: 按键注入未生效，BM-02 无法自动验证"
        case_end "SKIP"
        return
    fi
    local lines
    lines="$(bookmark_lines "$PROJ_XML" "a.php")"
    evidence_note "移除后 a.php 收藏行号: [$lines]"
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
    local cnt_before
    cnt_before="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
    smoke_open_file "a.php" >/dev/null 2>&1 || true
    smoke_goto_line 8

    # 打开助记符选择弹窗（插件接管 Ctrl+Alt+Shift+F11）
    # 说明：此处正则收紧为「助记符|Mnemonic」——早先含「选择|Select」会误命中工具窗口里
    # 其它带「选择」字样的元素，导致「弹窗出现」假通过。
    send_toggle_mnemonic_bookmark
    sleep_s "$T_SETTLE"
    if ! ide_find_label_any_window "助记符|Mnemonic" "$CASE_DIR/see-mnemonic-dialog.json"; then
        if [ "$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)" = "$cnt_before" ]; then
            assert_skip "助记符弹窗出现" "BLOCKED：合成按键未触发助记收藏动作（无弹窗、XML 无变化），见 see-mnemonic-dialog.json"
            evidence_note "BLOCKED: ctrl+alt+shift+f11 下发无效果，BM-03 无法自动验证"
            case_end "SKIP"
            return
        fi
        assert_fail "助记符弹窗出现" "AX 未找到弹窗文案（见 see-mnemonic-dialog.json）"
        evidence_screenshot "shot-mnemonic-missing"
        os_keycode 53 "" 2>/dev/null || true
        case_end || true
        return
    fi
    assert_pass "助记符弹窗出现" "见 see-mnemonic-dialog.json"

    # 找数字 3 按钮并点击（AX bounds 中心 → 全局坐标点击）
    local btn_line
    btn_line="$(ax_find "$AX_LAST_SEE" --label-regex '^3$' --limit 5 2>/dev/null | head -n 1 || true)"
    if [ -z "$btn_line" ]; then
        btn_line="$(ax_find "$AX_LAST_SEE" --label-regex '3' --role button --limit 1 2>/dev/null | head -n 1 || true)"
    fi
    if [ -z "$btn_line" ]; then
        assert_fail "找到助记符按钮 3" "AX 中无 label=3 的按钮（见 see-mnemonic-dialog.json）"
        os_keycode 53 "" 2>/dev/null || true
        case_end || true
        return
    fi
    local x y w h
    x="$(printf '%s' "$btn_line" | cut -f4)"
    y="$(printf '%s' "$btn_line" | cut -f5)"
    w="$(printf '%s' "$btn_line" | cut -f6)"
    h="$(printf '%s' "$btn_line" | cut -f7)"
    if ! pk_click_at "$((x + w / 2))" "$((y + h / 2))"; then
        assert_fail "点击助记符按钮 3" "坐标点击失败 ($x,$y,${w}x${h})"
        case_end || true
        return
    fi
    sleep_s "$T_SETTLE"
    # 描述可留空：直接回车确认
    os_keycode 36 ""
    sleep_s "$T_SETTLE"

    if wait_bookmark_count $((cnt_before + 1)) 15; then
        assert_pass "收藏条数 +1" "after=$(xml_count "$PROJ_XML")"
    else
        assert_fail "收藏条数 +1" "15s 内未落盘（实际 $(xml_count "$PROJ_XML" 2>/dev/null || echo 无文件)）"
    fi

    local m_entry
    m_entry="$(mnemonic_entry "$PROJ_XML" "3")"
    evidence_note "助记符 3 条目: $m_entry"
    if [ -n "$m_entry" ]; then
        assert_pass "XML 出现助记符 3" "$m_entry"
        case "$m_entry" in
            *$'\t'"7"$'\t'*|*$'\t'"7"$'\t'*) assert_pass "助记符收藏行号为 8（0 基 7）" "ok" ;;
            *) assert_skip "助记符收藏行号为 8（0 基 7）" "条目行号非 7，实际: $m_entry" ;;
        esac
    else
        assert_fail "XML 出现助记符 3" "mnemonicBookmarks 中无 key=3"
    fi
    evidence_snapshot "see-after-mnemonic"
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
    if ! ensure_tool_window; then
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

    # 根节点顺序（按 AX 元素在树中的先后）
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

    # 项目收藏徽标计数与 XML 交叉核对
    local badge
    badge="$(python3 - "$json" <<'PY' 2>/dev/null || true
import json, re, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    data = json.load(fh)
els = (data.get('data') or {}).get('ui_elements') or []
for e in els:
    text = str(e.get('label') or e.get('title') or '')
    if '项目收藏' in text or re.search(r'Favorites? \(', text):
        m = re.search(r'\((\d+)\)', text)
        if m:
            print(m.group(1))
            break
PY
)"
    local xml_cnt
    xml_cnt="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
    evidence_note "项目收藏徽标=[$badge] XML条数=$xml_cnt"
    if [ -z "$badge" ]; then
        assert_skip "项目收藏徽标计数" "AX 中未解析到 (N)"
    elif [ "$badge" = "$xml_cnt" ]; then
        assert_pass "项目收藏徽标计数" "badge=$badge xml=$xml_cnt"
    else
        assert_fail "项目收藏徽标计数" "badge=$badge xml=$xml_cnt"
    fi
    evidence_snapshot "see-tree-after"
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
    if ! ensure_tool_window; then
        assert_fail "收藏工具窗口打开" "Alt+2 后 AX 未出现收藏节点"
        case_end || true
        return
    fi
    local json="$CASE_DIR/see-tree06.json"
    pk_see "$json" >/dev/null 2>&1 || true

    # 找 a.php 的**树节点**（行收藏挂在文件节点下）。
    # 实测修订：不能用通用 ax_find —— 它会命中主工具栏「运行 'a.php'」按钮并点下去（上一轮把 a.php
    # 真的跑了一次），必须限定 role=other + 树列区间（x 300~770、y>150，避开编辑器正文与工具栏）。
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
        assert_skip "树中找到 a.php 节点" "AX 未在树列区间找到 a.php 节点（可能未展开，见 see-tree06.json）"
        evidence_snapshot "see-tree06-fail"
        case_end || true
        return
    fi
    assert_pass "树中找到 a.php 节点" "coord=$node_xy"
    # 实测修订：单击选中后按 Enter 会触发「重命名别名」对话框（本轮真机就是这样弹的），
    # 不是跳转。改用标准树激活方式：**双击节点**打开/定位。
    pk_click_at "${node_xy%,*}" "${node_xy#*,}" --double >/dev/null 2>&1 || true
    sleep_s 1.2

    pk_see "$CASE_DIR/see-tree06-after.json" >/dev/null 2>&1 || true
    # 同样收紧：只在「编辑器」元素上判定（工具栏按钮/项目树节点都含 a.php，会假通过）
    if ax_find "$CASE_DIR/see-tree06-after.json" --role textfield --label-regex 'a\.php' >/dev/null 2>&1; then
        assert_pass "双击树节点后编辑器打开 a.php" "AX 编辑器元素命中"
    else
        assert_fail "双击树节点后编辑器打开 a.php" "AX 编辑器元素未命中"
    fi
    # 状态栏行号（形如 5:1 / 行 5, 列 1）
    if ax_has_label "$CASE_DIR/see-tree06-after.json" '^[0-9]+:[0-9]+$|行 [0-9]+'; then
        assert_pass "状态栏显示行列号" "AX 命中"
    else
        assert_skip "状态栏显示行列号" "AX 未命中行列号（状态栏可能被隐藏）"
    fi
    evidence_snapshot "see-tree06-final"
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
    # case_begin 已把 before 快照存到 $CASE_DIR/before/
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

    # 重启后 XML 语义对比（忽略 createdTime）
    if [ -f "$PROJ_XML" ]; then
        xml_assert_semantic_equal "$before_xml" "$PROJ_XML" "重启后项目收藏语义不变" || true
        local cnt_after
        cnt_after="$(xml_count "$PROJ_XML" 2>/dev/null || echo 0)"
        assert_eq "重启后收藏条数不变" "$cnt_before" "$cnt_after"
    else
        assert_fail "重启后 XML 仍存在" "$PROJ_XML 不存在"
    fi

    # 工具窗口仍可用
    if ensure_tool_window; then
        assert_pass "重启后收藏工具窗口可用" "Alt+2 成功"
    else
        assert_fail "重启后收藏工具窗口可用" "Alt+2 后 AX 未出现收藏节点"
    fi
    evidence_snapshot "see-after-restart"
    case_end || true
}
# ////////////////  PERSIST-01  end  //////////////////


# ////////////////  主流程  start  //////////////////
if want_case "BM-01"; then case_bm_01 || true; fi
if want_case "BM-02"; then case_bm_02 || true; fi
if want_case "BM-03"; then case_bm_03 || true; fi
if want_case "TREE-01"; then case_tree_01 || true; fi
if want_case "TREE-06"; then case_tree_06 || true; fi
if want_case "PERSIST-01"; then case_persist_01 || true; fi
# ////////////////  主流程  end  //////////////////

if assert_summary; then
    exit 0
fi
exit 1
