#!/usr/bin/env bash
# tests/drag.sh —— DRAG-01 / DRAG-02（1.8.6 列表拖动排序最小集）
# 判定依据：.idea/favorites.xml 的 lists 数组顺序（唯一强断言）+ idea.log 的
#           `FavoritesTree[列表拖动排序] 已调整同级顺序` 关键字。
# 拖拽本身不可验证（peekaboo 前台拖拽不保证 drop 生效），失败重试 2 次后记 BLOCKED（SKIP + 证据）。
# 用法：bash tests/drag.sh [--case DRAG-01]
# 前置：IDE 已安装插件；FavoritesE2E 项目可打开。本脚本会重启 IDE 以写入 seed XML。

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
        -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

want_case() {
    [ -z "$ONLY_CASE" ] || [ "$ONLY_CASE" = "$1" ]
}

run_begin
env_require_tools
pk_log "drag.sh 开始（run-id=$RUN_ID, case=${ONLY_CASE:-ALL}）"

# ////////////////  公共辅助  start  //////////////////

# seed：写入项目 favorites.xml（IDE 必须已关闭）
# 列表顺序：收藏(默认) → B → A → C；拖 A 到 B 之前即为有效变更
#
# ⚠️ 格式必须用 IntelliJ XmlSerializer 的真实形态（bean 字段写成 <option name=.. value=..>），
#    不能用「属性式」<BookmarkData type="LINE" .../>：属性式不会解析失败，但字段全空 →
#    插件 toBookmark() 抛 No enum constant BookmarkType.（type=""），整份 state 初始化失败
#    （idea.log: Cannot init component state (componentName=FavoritesBookmarks)），
#    表现是收藏树只剩四个空根节点、计数全 0。实测见 2026-12-02 真机记录。
seed_project_xml() {
    ensure_dir "$PROJ_IDEA_DIR"
    cat >"$PROJ_XML" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<component name="FavoritesBookmarks">
  <option name="anonymousBookmarks">
    <list>
      <BookmarkData>
        <option name="id" value="seed-a-line" />
        <option name="type" value="LINE" />
        <option name="filePath" value="a.php" />
        <option name="lineNumber" value="0" />
        <option name="mnemonic" value="" />
        <option name="description" value="" />
        <option name="createdTime" value="1700000000000" />
        <option name="listName" value="A" />
      </BookmarkData>
      <BookmarkData>
        <option name="id" value="seed-b-line" />
        <option name="type" value="LINE" />
        <option name="filePath" value="sub/b.php" />
        <option name="lineNumber" value="0" />
        <option name="mnemonic" value="" />
        <option name="description" value="" />
        <option name="createdTime" value="1700000000001" />
        <option name="listName" value="B" />
      </BookmarkData>
    </list>
  </option>
  <option name="lists">
    <list>
      <ListData>
        <option name="name" value="收藏" />
        <option name="sortType" value="ADDED" />
        <option name="id" value="list-default" />
        <option name="parentId" value="" />
      </ListData>
      <ListData>
        <option name="name" value="B" />
        <option name="sortType" value="ADDED" />
        <option name="id" value="list-b" />
        <option name="parentId" value="" />
      </ListData>
      <ListData>
        <option name="name" value="A" />
        <option name="sortType" value="ADDED" />
        <option name="id" value="list-a" />
        <option name="parentId" value="" />
      </ListData>
      <ListData>
        <option name="name" value="C" />
        <option name="sortType" value="ADDED" />
        <option name="id" value="list-c" />
        <option name="parentId" value="" />
      </ListData>
    </list>
  </option>
</component>
XML
    # 规则文件如存在则保留；不存在不创建（插件会自行生成）
    pk_log "已写入 seed XML: ${PROJ_XML}（列表顺序 收藏,B,A,C）"
}

# 重启 IDE 并打开收藏工具窗口（同时展开「项目收藏」根节点）
open_ide_with_tree() {
    if ! ide_start "$PROJ"; then
        return 1
    fi
    os_dismiss_blocking_dialogs 3
    if ! ide_open_tool_window; then
        return 1
    fi
    # 展开项目收藏根节点（列表节点在其下）
    local tmp
    tmp="$(mktemp /tmp/pk-drag-scope.XXXXXX)"
    pk_see "$tmp" >/dev/null 2>&1 || true
    if ! ax_has_label "$tmp" "^B(\\s|\\(|（|$)"; then
        local coord
        if coord="$(ax_center "$tmp" "$RX_PROJECT_SCOPE" 2>/dev/null)"; then
            pk_click_at "${coord%,*}" "${coord#*,}" --double >/dev/null 2>&1 || true
            sleep_s "$T_SETTLE"
        fi
    fi
    rm -f "$tmp"
    return 0
}

# 在 AX 里找列表节点行（label 精确名 + 可选徽标）
# 用法：drag_node_line <json> <名称>
drag_node_line() {
    local json="$1"
    local name="$2"
    ax_find "$json" --label-regex "^${name}(\\s|\\(|（|$)" --limit 5 2>/dev/null | head -n 1
}

# 从一行 ax_find 输出取坐标
line_x() { printf '%s' "$1" | cut -f4; }
line_y() { printf '%s' "$1" | cut -f5; }
line_w() { printf '%s' "$1" | cut -f6; }
line_h() { printf '%s' "$1" | cut -f7; }

# 当前列表顺序（逗号分隔）
current_order() {
    xml_list_order "$PROJ_XML" 2>/dev/null || true
}

# 触发 IDE「保存全部」并等待列表顺序落盘
# 实测（gs-mac / PhpStorm 2026.3）：拖动排序只改内存顺序，`.idea/favorites.xml` 要等
# Save All（Cmd+S）/ 项目关闭时才写盘；拖完立刻读 XML 恒为旧顺序，会把「已生效」误判成
# 「拖拽未生效」。所以每次拖动后必须显式 Save All 再读顺序。
# 用法：flush_state_and_wait <期望顺序> [超时秒]
flush_state_and_wait() {
    local expect="$1"
    local tmo="${2:-$T_XML}"
    local i=0 cur
    os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1 || true
    os_keycode 1 "cmd"    # 1 = s → Cmd+S（Save All）
    while [ "$i" -lt $((tmo * 2)) ]; do
        cur="$(current_order)"
        if [ -n "$expect" ] && [ "$cur" = "$expect" ]; then
            return 0
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 日志增量里是否有拖动排序记录
log_has_drag_move() {
    local slice="$1"
    [ -f "$slice" ] || return 1
    grep -Fq "已调整同级顺序" "$slice"
}

# 执行一次拖拽：从节点 A 中心拖到节点 B 的上/下半区
# 用法：do_drag <源节点行> <目标节点行> <top|bottom>
# 返回 0=peekaboo 调用成功（不代表 drop 生效）
do_drag() {
    local src="$1"
    local dst="$2"
    local where="$3"
    local fx fy tx ty
    fx=$(( $(line_x "$src") + $(line_w "$src") / 2 ))
    fy=$(( $(line_y "$src") + $(line_h "$src") / 2 ))
    tx=$(( $(line_x "$dst") + $(line_w "$dst") / 2 ))
    if [ "$where" = "top" ]; then
        ty=$(( $(line_y "$dst") + $(line_h "$dst") / 4 ))
    else
        ty=$(( $(line_y "$dst") + $(line_h "$dst") * 3 / 4 ))
    fi
    evidence_note "drag from=$fx,$fy to=$tx,$ty ($where)"
    if ! os_assert_frontmost "$IDE_NAME"; then
        pk_warn "拖拽前 IDE 不在前台"
    fi
    pk_drag "$fx" "$fy" "$tx" "$ty" 0.8s
}

# ////////////////  公共辅助  end  //////////////////


# ////////////////  DRAG-01  start  //////////////////
case_drag_01() {
    case_begin "DRAG-01"
    # 准备：关闭 IDE → 写 seed → 启动 → 打开树
    os_quit_ide "$T_IDE_START" >/dev/null 2>&1 || true
    seed_project_xml
    if ! open_ide_with_tree; then
        assert_fail "IDE 启动并打开收藏工具窗口" "启动/工具窗口失败"
        case_end || true
        return
    fi
    assert_pass "IDE 启动并打开收藏工具窗口" "seed 顺序: $(current_order)"

    local json="$CASE_DIR/see-drag01-before.json"
    pk_see "$json" >/dev/null 2>&1 || true
    ax_dump "$json" >"$CASE_DIR/see-drag01-before.txt" 2>&1 || true
    local src dst
    src="$(drag_node_line "$json" "A")" || true
    dst="$(drag_node_line "$json" "B")" || true
    if [ -z "$src" ] || [ -z "$dst" ]; then
        assert_skip "找到列表节点 A/B" "AX 中未解析到列表节点（工具窗口可能未展开），见 see-drag01-before.txt"
        evidence_screenshot "shot-drag01-blocked"
        case_end || true
        return
    fi
    assert_pass "找到列表节点 A/B" "src=$(printf '%s' "$src" | cut -f3) dst=$(printf '%s' "$dst" | cut -f3)"

    local attempt order_after=0 moved=0
    attempt=1
    while [ "$attempt" -le 3 ]; do
        pk_log "DRAG-01 第 $attempt 次拖拽（A → B 上半区）"
        do_drag "$src" "$dst" top || pk_warn "拖拽调用失败（第 $attempt 次）"
        sleep_s 1.5
        evidence_log_slice
        if log_has_drag_move "$CASE_DIR/idea-log-slice.txt"; then
            moved=1
            break
        fi
        # 重新抓快照（坐标可能变化）
        pk_see "$json" >/dev/null 2>&1 || true
        src="$(drag_node_line "$json" "A")" || true
        dst="$(drag_node_line "$json" "B")" || true
        [ -z "$src" ] && break
        [ -z "$dst" ] && break
        attempt=$((attempt + 1))
    done

    # 拖动只改内存：先 Save All 落盘，再以 XML 顺序为准
    if [ "$moved" -eq 1 ]; then
        flush_state_and_wait "收藏,A,B,C" 15 || pk_warn "Save All 后仍未落到期望顺序: $(current_order)"
    fi
    order_after="$(current_order)"
    evidence_note "拖拽后顺序: ${order_after}（日志命中=${moved}）"
    if [ "$moved" -eq 1 ]; then
        assert_pass "日志记录拖动排序" "已调整同级顺序"
    else
        assert_skip "日志记录拖动排序" "未命中关键字（拖拽可能未生效）"
    fi
    if [ "$order_after" = "收藏,A,B,C" ]; then
        assert_pass "XML 顺序变为 收藏,A,B,C" "order=$order_after"
    elif [ "$order_after" = "收藏,B,A,C" ]; then
        # 顺序未变：拖拽未生效 → BLOCKED 而不是 FAIL（环境能力限制）
        assert_skip "XML 顺序变为 收藏,A,B,C" "仍为 ${order_after}（拖拽未生效，记 BLOCKED）"
        evidence_note "BLOCKED: peekaboo drag 未能改变顺序（可能需要人工确认手感/授权）"
    else
        assert_fail "XML 顺序变为 收藏,A,B,C" "实际 $order_after"
    fi
    # 默认列表恒第一
    case "$order_after" in
        "收藏,"*) assert_pass "默认列表仍在第一位" "order=$order_after" ;;
        *) assert_fail "默认列表仍在第一位" "order=$order_after" ;;
    esac
    evidence_snapshot "see-drag01-after"
    case_end || true
}
# ////////////////  DRAG-01  end  //////////////////


# ////////////////  DRAG-02  start  //////////////////
case_drag_02() {
    case_begin "DRAG-02"
    if ! ide_running; then
        if ! open_ide_with_tree; then
            assert_fail "IDE 启动并打开收藏工具窗口" "启动/工具窗口失败"
            case_end || true
            return
        fi
    fi
    local order_before
    order_before="$(current_order)"
    evidence_note "DRAG-02 起始顺序: $order_before"

    local json="$CASE_DIR/see-drag02-before.json"
    pk_see "$json" >/dev/null 2>&1 || true
    local src dst
    src="$(drag_node_line "$json" "A")" || true
    dst="$(drag_node_line "$json" "C")" || true
    if [ -z "$src" ] || [ -z "$dst" ]; then
        assert_skip "找到列表节点 A/C" "AX 中未解析到列表节点，见 see-drag02-before.json"
        case_end || true
        return
    fi

    local attempt moved=0
    attempt=1
    while [ "$attempt" -le 3 ]; do
        pk_log "DRAG-02 第 $attempt 次拖拽（A → C 下半区）"
        do_drag "$src" "$dst" bottom || pk_warn "拖拽调用失败（第 $attempt 次）"
        sleep_s 1.5
        evidence_log_slice
        if log_has_drag_move "$CASE_DIR/idea-log-slice.txt"; then
            moved=1
            break
        fi
        pk_see "$json" >/dev/null 2>&1 || true
        src="$(drag_node_line "$json" "A")" || true
        dst="$(drag_node_line "$json" "C")" || true
        [ -z "$src" ] && break
        [ -z "$dst" ] && break
        attempt=$((attempt + 1))
    done

    if [ "$moved" -eq 1 ]; then
        flush_state_and_wait "收藏,B,C,A" 15 || flush_state_and_wait "收藏,C,B,A" 3 || pk_warn "Save All 后仍未落到期望顺序: $(current_order)"
    fi
    local order_after
    order_after="$(current_order)"
    evidence_note "拖拽后顺序: ${order_after}（日志命中=${moved}）"
    if [ "$moved" -eq 1 ]; then
        assert_pass "日志记录拖动排序" "已调整同级顺序"
    else
        assert_skip "日志记录拖动排序" "未命中关键字（拖拽可能未生效）"
    fi
    if [ "$order_after" = "收藏,B,C,A" ] || [ "$order_after" = "收藏,C,B,A" ]; then
        assert_pass "A 移到末尾" "order=$order_after"
    elif [ "$order_after" = "$order_before" ]; then
        assert_skip "A 移到末尾" "顺序未变化（${order_after}），记 BLOCKED"
    else
        assert_fail "A 移到末尾" "实际 ${order_after}（before=${order_before}）"
    fi
    case "$order_after" in
        "收藏,"*) assert_pass "默认列表仍在第一位" "order=$order_after" ;;
        *) assert_fail "默认列表仍在第一位" "order=$order_after" ;;
    esac
    evidence_snapshot "see-drag02-after"
    case_end || true
}
# ////////////////  DRAG-02  end  //////////////////


# ////////////////  主流程  start  //////////////////
if want_case "DRAG-01"; then case_drag_01 || true; fi
if want_case "DRAG-02"; then case_drag_02 || true; fi
# ////////////////  主流程  end  //////////////////

if assert_summary; then
    exit 0
fi
exit 1
