#!/usr/bin/env bash
# lib/ax.sh —— 解析 `peekaboo see --json` 的 AX 树（UTF-8，python3）
# 说明：
#   - AX 元素的 bounds 是「全局屏幕坐标」（实测：AXWindow 的 bounds 与 window list 完全一致），
#     因此点击坐标 = bounds 中心点，直接配 `click --at x,y --global --foreground`；
#   - 元素 ID 只在同一快照内有效：每次动作前必须重新 see；
#   - 多窗口用 `--window-index` / `--window-title` 选窗口（pk_see 支持透传）。

# ////////////////  python 解析器  start  //////////////////
# 子命令：find / center / quarter / has / count / info / labels / dump / elements
ax_py() {
    python3 - "$@" <<'PY'
import json
import re
import sys

CMD = sys.argv[1] if len(sys.argv) > 1 else 'help'


def load(path):
    """读取 see 的 JSON，返回 data 段"""
    with open(path, encoding='utf-8') as fh:
        d = json.load(fh)
    if isinstance(d, dict) and 'data' in d:
        return d['data']
    return d


def elements(path):
    data = load(path)
    return data.get('ui_elements') or [], data


def texts(e):
    """元素可匹配的文本集合：label/title/description/value"""
    out = []
    for k in ('label', 'title', 'description', 'value'):
        v = e.get(k)
        if isinstance(v, str) and v.strip():
            out.append(v)
    return out


def label_of(e):
    for k in ('label', 'title', 'description', 'value'):
        v = e.get(k)
        if isinstance(v, str) and v.strip():
            return v
    return ''


def bounds(e):
    b = e.get('bounds') or {}
    return b.get('x', 0), b.get('y', 0), b.get('width', 0), b.get('height', 0)


def opt(name, default=None):
    """取 --name value 形式的参数"""
    if name in sys.argv:
        i = sys.argv.index(name)
        if i + 1 < len(sys.argv):
            return sys.argv[i + 1]
    return default


def flag(name):
    return name in sys.argv


def select(path):
    """按 --label-regex / --role / --actionable / --enabled 过滤元素"""
    els, _ = elements(path)
    rx = opt('--label-regex')
    role = opt('--role')
    pat = re.compile(rx) if rx else None
    out = []
    for e in els:
        if role:
            r = ((e.get('role') or '') + ' ' + (e.get('ax_role') or '')).lower()
            if role.lower() not in r:
                continue
        if flag('--actionable') and not e.get('is_actionable'):
            continue
        if flag('--enabled') and e.get('is_enabled') is not True:
            continue
        if pat is not None and not any(pat.search(t) for t in texts(e)):
            continue
        out.append(e)
    return out


def one(path, rx):
    """取第一个匹配 --label-regex 的元素；找不到返回 None"""
    els, _ = elements(path)
    pat = re.compile(rx)
    for e in els:
        if any(pat.search(t) for t in texts(e)):
            return e
    return None


if CMD == 'find':
    path = sys.argv[2]
    limit = int(opt('--limit', '50'))
    sel = select(path)[:limit]
    for e in sel:
        x, y, w, h = bounds(e)
        print('%s\t%s\t%s\t%s\t%s\t%s\t%s' % (
            e.get('id'), e.get('role') or e.get('ax_role') or '', label_of(e).replace('\t', ' '), x, y, w, h))
    sys.exit(0 if sel else 1)

if CMD == 'center':
    e = one(sys.argv[2], sys.argv[3])
    if not e:
        print('NOT_FOUND', file=sys.stderr)
        sys.exit(1)
    x, y, w, h = bounds(e)
    print('%d,%d' % (int(x + w / 2), int(y + h / 2)))
    sys.exit(0)

if CMD == 'quarter':
    # quarter <json> <rx> <top|bottom>：上半区=插入到目标之前，下半区=插入到目标之后
    e = one(sys.argv[2], sys.argv[3])
    mode = sys.argv[4] if len(sys.argv) > 4 else 'top'
    if not e:
        print('NOT_FOUND', file=sys.stderr)
        sys.exit(1)
    x, y, w, h = bounds(e)
    ratio = 0.25 if mode == 'top' else 0.75
    print('%d,%d' % (int(x + w / 2), int(y + h * ratio)))
    sys.exit(0)

if CMD == 'has':
    e = one(sys.argv[2], sys.argv[3])
    if e:
        print(label_of(e))
        sys.exit(0)
    sys.exit(1)

if CMD == 'count':
    els, _ = elements(sys.argv[2])
    print(len(els))
    sys.exit(0)

if CMD == 'info':
    _, data = elements(sys.argv[2])
    for k in ('application_name', 'window_title', 'snapshot_id', 'element_count', 'is_dialog', 'capture_mode'):
        if k in data:
            print('%s=%s' % (k, data[k]))
    sys.exit(0)

if CMD == 'labels':
    els, _ = elements(sys.argv[2])
    seen = []
    for e in els:
        t = label_of(e)
        if t and t not in seen:
            seen.append(t)
    for t in seen:
        print(t.replace('\t', ' '))
    sys.exit(0)

if CMD == 'dump':
    els, data = elements(sys.argv[2])
    limit = int(opt('--limit', '200'))
    print('# app=%s window=%s elements=%s' % (data.get('application_name'), data.get('window_title'), len(els)))
    for e in els[:limit]:
        x, y, w, h = bounds(e)
        print('%s | %-14s | %-30s | %s,%s %sx%s | actionable=%s enabled=%s' % (
            e.get('id'), (e.get('role') or '')[:14], label_of(e)[:30], x, y, w, h,
            e.get('is_actionable'), e.get('is_enabled')))
    sys.exit(0)

if CMD == 'elements':
    # 输出归一化元素列表（落证据用）
    els, data = elements(sys.argv[2])
    rows = []
    for e in els:
        x, y, w, h = bounds(e)
        rows.append({
            'id': e.get('id'), 'role': e.get('role'), 'ax_role': e.get('ax_role'),
            'label': label_of(e), 'x': x, 'y': y, 'w': w, 'h': h,
            'actionable': e.get('is_actionable'), 'enabled': e.get('is_enabled'),
        })
    json.dump({'window': data.get('window_title'), 'elements': rows},
              sys.stdout, ensure_ascii=False, indent=1)
    print()
    sys.exit(0)

print('unknown ax_py command: %s' % CMD, file=sys.stderr)
sys.exit(2)
PY
}
# ////////////////  python 解析器  end  //////////////////


# ////////////////  查询  start  //////////////////

# 查找元素：输出 `id role label x y w h`（每行一个）；无匹配返回 1
# 用法：ax_find <see.json> [--label-regex RX] [--role ROLE] [--actionable] [--enabled] [--limit N]
ax_find() {
    ax_py find "$@"
}

# 是否存在匹配标签的元素（0=存在，1=不存在）
ax_has_label() {
    local json="$1"
    local rx="$2"
    ax_py has "$json" "$rx" >/dev/null 2>&1
}

# 元素数量
ax_count() {
    ax_py count "$1"
}

# 读取快照信息（application_name / window_title / snapshot_id / element_count / is_dialog）
ax_info() {
    ax_py info "$1"
}

# 读取单个 info 字段
ax_info_get() {
    local json="$1"
    local key="$2"
    ax_info "$json" | sed -n "s/^${key}=//p"
}

# 打印全部标签（诊断用）
ax_labels() {
    ax_py labels "$1"
}

# 导出可读元素表（证据用）
ax_dump() {
    local json="$1"
    local out="${2:-}"
    if [ -n "$out" ]; then
        ax_py dump "$json" >"$out" 2>&1
    else
        ax_py dump "$json"
    fi
}

# 导出归一化元素 JSON（证据用）
ax_elements_json() {
    local json="$1"
    local out="$2"
    ax_py elements "$json" >"$out" 2>&1
}

# 取元素中心坐标 "x,y"
ax_center() {
    ax_py center "$1" "$2"
}

# 取元素上半区坐标 "x,y"（拖拽插入到目标之前）
ax_top_quarter() {
    ax_py quarter "$1" "$2" top
}

# 取元素下半区坐标 "x,y"（拖拽插入到目标之后/末尾）
ax_bottom_quarter() {
    ax_py quarter "$1" "$2" bottom
}

# ////////////////  查询  end  //////////////////


# ////////////////  动作  start  //////////////////

# 取第一个匹配元素的 element id（元素 id 只在同一快照内有效）
# 用法：ax_find_id <see.json> <label正则>
ax_find_id() {
    local json="$1"
    local rx="$2"
    ax_py find "$json" --label-regex "$rx" --limit 1 2>/dev/null | head -n 1 | cut -f1
}

# 当前快照里 focused_element 的 role（无焦点元素时输出空）
# 用法：ax_focused_role <see.json>
ax_focused_role() {
    local json="$1"
    [ -f "$json" ] || return 1
    python3 - "$json" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
fe = (d.get('data') or {}).get('focused_element') or {}
print(fe.get('role') or '')
PY
}

# 元素级点击（GUI 会话可用）：优先 `click --on <id>`，失败再退回坐标点击
# 用法：ax_click_element <see.json> <label正则> [--double|--right]
ax_click_element() {
    local json="$1"
    local rx="$2"
    shift 2
    local eid
    eid="$(ax_find_id "$json" "$rx")"
    if [ -n "$eid" ]; then
        if pk_click_on "$eid" "$@"; then
            return 0
        fi
        pk_warn "元素点击失败($eid)，退回坐标点击: $rx"
    fi
    ax_click_label "$json" "$rx" "$@"
}

# 按标签点击：<see.json> <label正则> [--double|--right|--modifiers m]
# 实测修订（2026-12-02）：GUI 会话里元素级点击可用，优先 `click --on`（不受窗口位移/AX bounds 误差影响）；
# 不可用（SSH 无 SR）时自动退回坐标点击（bounds 中心）。
ax_click_label() {
    local json="$1"
    local rx="$2"
    shift 2
    if [ "${PK_SR:-0}" = "1" ]; then
        local eid
        eid="$(ax_find_id "$json" "$rx")"
        if [ -n "$eid" ] && pk_click_on "$eid" "$@"; then
            return 0
        fi
        [ -n "$eid" ] && pk_warn "元素点击失败($eid)，退回坐标点击: $rx"
    fi
    local coord
    coord="$(ax_center "$json" "$rx" 2>/dev/null)" || {
        pk_warn "AX 中未找到可点击元素: $rx"
        return 1
    }
    local x="${coord%,*}"
    local y="${coord#*,}"
    if ! os_assert_frontmost "$IDE_NAME" >/dev/null 2>&1; then
        pk_warn "点击前前台不是 ${IDE_NAME}（继续，坐标点击为全局坐标）"
    fi
    pk_click_at "$x" "$y" "$@"
}

# 按标签双击
ax_double_click_label() {
    local json="$1"
    local rx="$2"
    ax_click_label "$json" "$rx" --double
}

# 按标签右键
ax_right_click_label() {
    local json="$1"
    local rx="$2"
    ax_click_label "$json" "$rx" --right
}

# 轮询等待标签出现：<label正则> [超时秒] [window-index]
# 成功后把最后一次快照写给调用方（全局 AX_LAST_SEE 与可选的 $3 输出文件）
AX_LAST_SEE=""
ax_wait_label() {
    local rx="$1"
    local tmo="${2:-$T_UI}"
    local win_idx="${3:-}"
    local tmp i
    tmp="$(mktemp /tmp/pk-axwait.XXXXXX)"
    i=0
    while true; do
        if [ -n "$win_idx" ]; then
            pk_see "$tmp" --window-index "$win_idx" >/dev/null 2>&1
        else
            pk_see "$tmp" >/dev/null 2>&1
        fi
        if ax_has_label "$tmp" "$rx"; then
            AX_LAST_SEE="$tmp"
            local match
            match="$(ax_py has "$tmp" "$rx" 2>/dev/null || true)"
            pk_log "等待命中: $rx -> $match"
            return 0
        fi
        i=$((i + 1))
        if [ "$i" -ge $((tmo * 2)) ]; then
            pk_warn "等待超时(${tmo}s): ${rx}（轮询 ${i} 次）"
            AX_LAST_SEE="$tmp"
            ax_dump "$tmp" >&2
            return 1
        fi
        sleep_s "$T_POLL"
    done
}

# 轮询等待标签消失（用于确认弹窗已关闭）
ax_wait_absent() {
    local rx="$1"
    local tmo="${2:-$T_UI}"
    local win_idx="${3:-}"
    local tmp i
    tmp="$(mktemp /tmp/pk-axwait.XXXXXX)"
    i=0
    while true; do
        if [ -n "$win_idx" ]; then
            pk_see "$tmp" --window-index "$win_idx" >/dev/null 2>&1
        else
            pk_see "$tmp" >/dev/null 2>&1
        fi
        if ! ax_has_label "$tmp" "$rx"; then
            return 0
        fi
        i=$((i + 1))
        if [ "$i" -ge $((tmo * 2)) ]; then
            pk_warn "等待消失超时(${tmo}s): $rx"
            return 1
        fi
        sleep_s "$T_POLL"
    done
}

# 点击文本输入框并（可选）粘贴文本：<see.json> <label正则或role:textfield> [文本]
ax_click_text_field() {
    local json="$1"
    local rx="${2:-.*}"
    local text="${3:-}"
    local coord
    # 优先按 role=textfield 定位；找不到再按标签正则
    coord="$(ax_py center "$json" "$rx" 2>/dev/null)" || {
        local tf
        tf="$(ax_py find "$json" --role textfield --limit 1 2>/dev/null | head -n 1)"
        [ -n "$tf" ] || { pk_warn "AX 中未找到文本输入框"; return 1; }
        local x y w h
        x="$(printf '%s' "$tf" | cut -f4)"
        y="$(printf '%s' "$tf" | cut -f5)"
        w="$(printf '%s' "$tf" | cut -f6)"
        h="$(printf '%s' "$tf" | cut -f7)"
        coord="$((x + w / 2)),$((y + h / 2))"
    }
    local x="${coord%,*}"
    local y="${coord#*,}"
    pk_click_at "$x" "$y" >/dev/null 2>&1 || true
    sleep_s 0.3
    os_clear_field
    if [ -n "$text" ]; then
        os_paste_text "$text"
    fi
    return 0
}

# ////////////////  动作  end  //////////////////


# ////////////////  断言  start  //////////////////

# 断言快照中存在标签：<see.json> <label正则> <断言名>
ax_assert_label() {
    local json="$1"
    local rx="$2"
    local name="$3"
    local hit
    if hit="$(ax_py has "$json" "$rx" 2>/dev/null)"; then
        assert_pass "$name" "命中: $hit"
        return 0
    fi
    assert_fail "$name" "AX 中未找到 /$rx/"
    return 1
}

# 断言快照中不存在标签
ax_assert_absent() {
    local json="$1"
    local rx="$2"
    local name="$3"
    if ax_has_label "$json" "$rx"; then
        assert_fail "$name" "AX 中仍存在 /$rx/"
        return 1
    fi
    assert_pass "$name" "已消失: /$rx/"
    return 0
}

# ////////////////  断言  end  //////////////////
