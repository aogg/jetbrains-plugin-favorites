#!/usr/bin/env bash
# ============================================================================
# capture_menus.sh —— Favorites 插件「右键菜单 / 添加收藏弹窗」截图器
#
# 目标：在 gs-mac 上把插件的各处右键菜单、添加收藏的两个弹窗、设置页、工具窗口
#       逐个动作 + 截图，落成一组固定文件名的 PNG，供人回看界面长什么样。
#
# 为什么必须在 GUI 会话的 Terminal 里跑（2026-12-02 实测）：
#   SSH 进程拿不到 Screen Recording（TCC 只授权给 GUI 登录会话里的进程），
#   `screencapture -x` 只会得到壁纸；同一份命令放进 Terminal 后
#   `peekaboo permissions status --no-remote` 是 SR/AX/ES 全 Granted，截图才是真实画面。
#   因此本脚本默认「自我投递」：生成 .command 启动器 → `open -a Terminal` → 轮询 done 文件。
#
# 用法（SSH 侧）：
#   bash capture_menus.sh                       # 投递到 GUI 会话 Terminal 并等待跑完
#   bash capture_menus.sh --only 01,03,07       # 只跑指定步骤（便于单点重试）
#   bash capture_menus.sh --no-wait             # 投递后立即返回
#   bash capture_menus.sh --here                # 已在 GUI 会话 Terminal 内，直接执行
#   bash capture_menus.sh --close-terminal      # 关掉本脚本开过的 Terminal 窗口
#
# 产物（固定路径，便于 SSH 侧轮询 / 下载）：
#   ~/favorites-e2e/screenshots/menus-<ts>/*.png      截图
#   ~/favorites-e2e/screenshots/menus-<ts>/steps.tsv  每步结果（id / 文件 / ok|fail / 备注）
#   ~/favorites-e2e/capture-menus-<ts>.log            完整日志
#   ~/favorites-e2e/capture-menus-<ts>.rc             退出码
#   ~/favorites-e2e/capture-menus-<ts>.done           完成标记
#
# 步骤（编号 = 截图文件名前缀）：
#   01 编辑器正文右键        02 行号区(gutter)右键     03 编辑器标签页右键(+03b 收藏子菜单)
#   04 项目视图右键(+04b 子菜单)  05 底部导航栏右键    06 收藏树节点右键
#   07 添加收藏「作用域+分组」弹窗  08 添加助记收藏「选择助记符」弹窗
#   09 设置 → 工具 → Favorites     10 工具窗口整体
#
# 注意：
#   - 每个动作后先截图再 Esc 关闭菜单（Esc 两次），保证截图里菜单/弹窗还在画面上；
#   - 截图前后各抓一张用于「画面是否真的变了」的粗校验（菜单没弹出来时两张会一模一样）；
#   - 步骤间会确认没有残留模态框，避免动作打进错误窗口；
#   - 全程不改产品代码、不真的添加收藏（弹窗截完 Esc 取消）。
# ============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/capture_menus.sh"

# shellcheck source=lib/env.sh
source "$SCRIPT_DIR/lib/env.sh"
# shellcheck source=lib/os.sh
source "$SCRIPT_DIR/lib/os.sh"
# shellcheck source=lib/pk.sh
source "$SCRIPT_DIR/lib/pk.sh"
# shellcheck source=lib/ax.sh
source "$SCRIPT_DIR/lib/ax.sh"

# ////////////////  参数  start  //////////////////

HERE=0
WAIT=1
CLOSE_ONLY=0
ONLY=""
WAIT_TIMEOUT="${MENU_WAIT_TIMEOUT:-900}"

while [ $# -gt 0 ]; do
    case "$1" in
        --here) HERE=1; shift ;;
        --no-wait) WAIT=0; shift ;;
        --close-terminal) CLOSE_ONLY=1; shift ;;
        --only) ONLY="$(printf '%s' "${2:-}" | tr ',' ' ')"; shift 2 ;;
        --timeout) WAIT_TIMEOUT="$2"; shift 2 ;;
        -h|--help) sed -n '2,45p' "$0"; exit 0 ;;
        *) pk_err "未知参数: $1"; exit 2 ;;
    esac
done

# ////////////////  参数  end  //////////////////

# ////////////////  路径与常量  start  //////////////////

TS="${PK_MENUS_TS:-$(date -u +%Y%m%dT%H%M%SZ)}"
OUT_DIR="${PK_MENUS_DIR:-$HOME/favorites-e2e/screenshots/menus-$TS}"
RUN_LOG="${PK_MENUS_LOG:-$HOME/favorites-e2e/capture-menus-$TS.log}"
RC_FILE="${PK_MENUS_RC:-$HOME/favorites-e2e/capture-menus-$TS.rc}"
DONE_FILE="${PK_MENUS_DONE:-$HOME/favorites-e2e/capture-menus-$TS.done}"
LAUNCHER="$HOME/favorites-e2e/capture-menus-$TS.command"
WINDOW_TAG="capture-menus"
TMP="${TMPDIR:-/tmp/}menus-tmp-$TS"
TMP="${TMP%/}"

SNAP_DELAY="${PK_SNAP_DELAY:-2.0}"      # 右键后到截图之间的等待（macOS 菜单开启动画要画完；0.9s 会截到动画中间态，行位置偏高）
MENU_SETTLE="${PK_MENU_SETTLE:-0.6}"    # 子菜单 hover 后的等待（展开动画）

# 右键锚点兜底坐标（AX 查不到时用；数值来自 2026-12-02 实测的 1920x1080 现场）
FB_EDITOR="1120,420"
FB_GUTTER="800,420"
FB_TAB="812,108"
FB_NAVBAR="409,958"
FB_FAVTREE="400,349"
FB_PROJTREE="380,193"
FB_PROJECT_BTN="278,106"
FB_FAV_BTN="278,186"

# 右键菜单里「收藏 >」父项的 hover 落点 = 右键锚点 + 偏移（像素，实测定值；见 README 第 12 节）
# 说明：右键菜单是独立的 NSMenu 窗口，菜单项文字不进 AX 树（读不到标题、也读不到 bounds），
#       只能用「先截图看清位置 → 回填这里的偏移」的方式把子菜单展开后补一张。
# 实测（2026-12-02，锚点标签页 (812,108) / 项目视图节点 (380,193)）：
#   标签页菜单锚点 (812,108) → 「收藏 >」行在 (870,668) → 偏移 58,560
#   项目视图菜单锚点 (380,193) → 「收藏 >」行在 (496,970) → 偏移 116,777
HOVER_TAB="${PK_HOVER_TAB:-58,560}"     # 编辑器标签页右键菜单里「收藏 >」（相对标签锚点）
HOVER_PROJ="${PK_HOVER_PROJ:-116,777}"  # 项目视图右键菜单里「收藏 >」（相对文件节点锚点）

EXEC_ORDER="01 02 03 05 06 10 04 07 08 09"

# ////////////////  路径与常量  end  //////////////////

# ////////////////  日志  start  //////////////////
# 日志规范：时间 + 等级 + 场景标签 + 模块标签 + 步骤号
mlog() {
    local level="$1" tag="$2"
    shift 2
    printf '[%s] [%-5s] [scene=menus] [module=%s] %s\n' "$(date -u +%H:%M:%SZ)" "$level" "$tag" "$*"
}
minfo() { mlog INFO "$1" "${@:2}"; }
mwarn() { mlog WARN "$1" "${@:2}"; }
merr()  { mlog ERROR "$1" "${@:2}"; }
# ////////////////  日志  end  //////////////////

# ////////////////  基础工具  start  //////////////////

# AX 快照（不截图）：see_now <输出json>
see_now() {
    local out="$1"
    shift || true
    pk_see "$out" "$@" >/dev/null 2>&1
}

# 从 see JSON 里按 label 正则找元素，输出 "x y w h"（取最靠上的匹配）
# 用法：elem_box <json> <label正则> [min_y=..] [max_y=..] [min_x=..] [max_x=..]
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
    if x <= 0 and y <= 0:          # 0,0 是「不在屏幕上」的占位元素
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

# 全屏截图（含独立菜单窗口）；成功返回 0
snap() {
    local png="$1"
    ensure_dir "$(dirname "$png")"
    sleep_s "$SNAP_DELAY"
    screencapture -x "$png" >/dev/null 2>&1
    [ -s "$png" ]
}

# 两张截图是否不同（不同=画面变了，粗判菜单/弹窗真的出现了）
snap_changed() {
    cmp -s "$1" "$2" && return 1
    return 0
}

# 右键 / 左键 / 鼠标移动
rc_at() { pk_click_at "$1" "$2" --right >/dev/null 2>&1; }
lc_at() { pk_click_at "$1" "$2" >/dev/null 2>&1; }

# 鼠标移到坐标（hover 展开子菜单；peekaboo move 不按任何键，安全）
hover_at() {
    pk_exec move --at "$1,$2" --foreground --json >/dev/null 2>&1
}



# 抓「设置」窗口的 AX（peekaboo see 默认窗口有时是主窗口，需要按窗口标题逐个试）
# 用法：see_settings_window <输出json>；命中返回 0
see_settings_window() {
    local out="$1" i title
    i=0
    while [ "$i" -le 4 ]; do
        if see_now "$out" --window-index "$i"; then
            title="$(ax_info_get "$out" window_title 2>/dev/null)"
            case "$title" in
                *设置*|*Settings*)
                    minfo win "设置窗口命中 window-index=$i title=$title"
                    return 0
                    ;;
            esac
        fi
        i=$((i + 1))
    done
    mwarn win "未找到「设置」窗口（window-index 0..4）"
    return 1
}

# 工具窗口是否已在显示（按 AX 里的稳定节点文案判断）
window_has() {
    see_now "$TMP/probe.json" || return 1
    ax_has_label "$TMP/probe.json" "$1"
}

# 确保 Favorites 工具窗口可见（左侧按钮是切换语义：已可见时再点会关掉）
ensure_fav_window() {
    if window_has '项目收藏'; then
        minfo win "Favorites 工具窗口已可见，跳过点击"
        return 0
    fi
    lc_at "${FB_FAV_BTN%,*}" "${FB_FAV_BTN#*,}"
    sleep_s 0.9
}

# 确保 Project 工具窗口可见（同上，避免把已开的窗口点关）
ensure_project_window() {
    if window_has '项目结构树'; then
        minfo win "Project 工具窗口已可见，跳过点击"
        return 0
    fi
    lc_at "${FB_PROJECT_BTN%,*}" "${FB_PROJECT_BTN#*,}"
    sleep_s 1.0
}

# 关闭菜单/弹窗：Esc 两次（一级菜单 + 可能的子菜单）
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
        os_dialog_present || return 0
        mwarn "clean" "检测到残留模态框，Esc 关闭（第 $((i + 1)) 次）"
        os_press_esc
        sleep_s 0.5
        i=$((i + 1))
    done
    os_dialog_present && mwarn "clean" "仍有模态框残留，继续下一步（可能影响截图）"
    return 0
}

# 记录步骤结果：id / 文件 / 结果 / 备注
record() {
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$OUT_DIR/steps.tsv"
    minfo "step$1" "record: file=$2 result=$3 note=$4"
}

# 把「锚点 + dx,dy」算成绝对坐标；offset 为空时输出空
offset_pt() {
    local ax="$1" ay="$2" off="${3:-}"
    case "$off" in ''|0,0) return 1 ;; esac
    local dx="${off%,*}" dy="${off#*,}"
    printf '%d,%d\n' "$((ax + dx))" "$((ay + dy))"
}

# 打印一个文件的字节数（日志里好判断是不是空图）
file_size() { [ -f "$1" ] && wc -c <"$1" | tr -d ' ' || echo 0; }

# ////////////////  基础工具  end  //////////////////

# ////////////////  步骤  start  //////////////////

# 01 编辑器正文右键（预期：一级「添加收藏」「添加助记收藏」，没有「收藏 >」二级）
step_01() {
    local png="$OUT_DIR/01-editor-body-context-menu.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    see_now "$TMP/see-01.json"
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-01.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-01.json" 'a\.php 的编辑器')"
    fi
    [ -n "${bx:-}" ] || { bx="${FB_EDITOR%,*}"; by="${FB_EDITOR#*,}"; bw=0; bh=0; }
    local px py
    if [ "${bw:-0}" -gt 0 ] 2>/dev/null; then
        px=$((bx + bw * 35 / 100))
        py=$((by + 210))
    else
        px="$bx"; py="$by"
    fi
    minfo "step01" "editor-body anchor=$px,$py (editor box=${bx},${by} ${bw}x${bh})"
    snap "$TMP/before-01.png"
    rc_at "$px" "$py"
    snap "$png" || { record 01 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="anchor=$px,$py size=$(file_size "$png")"
    snap_changed "$TMP/before-01.png" "$png" && note="$note changed=yes" || note="$note changed=NO(与动作前完全相同)"
    menu_close
    record 01 "$(basename "$png")" ok "$note"
}

# 02 行号区（gutter）右键
step_02() {
    local png="$OUT_DIR/02-editor-gutter-context-menu.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    see_now "$TMP/see-02.json"
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-02.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-02.json" 'a\.php 的编辑器')"
    fi
    local px py
    if [ -n "${bx:-}" ] && [ "${bw:-0}" -gt 0 ] 2>/dev/null; then
        px=$((bx - 45))                # 编辑器左边界往左 45px = 行号区
        py=$((by + 250))
    else
        px="${FB_GUTTER%,*}"; py="${FB_GUTTER#*,}"
    fi
    minfo "step02" "gutter anchor=$px,$py"
    snap "$TMP/before-02.png"
    rc_at "$px" "$py"
    snap "$png" || { record 02 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="anchor=$px,$py size=$(file_size "$png")"
    snap_changed "$TMP/before-02.png" "$png" && note="$note changed=yes" || note="$note changed=NO"
    menu_close
    record 02 "$(basename "$png")" ok "$note"
}

# 03 编辑器标签页右键 + 03b 展开「收藏 >」子菜单
step_03() {
    local png="$OUT_DIR/03-editor-tab-context-menu.png"
    local png_b="$OUT_DIR/03b-editor-tab-favorites-submenu.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    see_now "$TMP/see-03.json"
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-03.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-03.json" '^a\.php$' max_y=128 max_h=60 max_w=200)"
    fi
    local px py
    if [ -n "${bx:-}" ]; then
        px=$((bx + bw / 2)); py=$((by + bh / 2))
    else
        px="${FB_TAB%,*}"; py="${FB_TAB#*,}"
    fi
    minfo "step03" "tab anchor=$px,$py"
    snap "$TMP/before-03.png"
    rc_at "$px" "$py"
    snap "$png" || { record 03 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="anchor=$px,$py size=$(file_size "$png")"
    snap_changed "$TMP/before-03.png" "$png" && note="$note changed=yes" || note="$note changed=NO"
    record 03 "$(basename "$png")" ok "$note"

    # 03b：hover「收藏 >」展开子菜单再截一张
    local hpt
    if hpt="$(offset_pt "$px" "$py" "$HOVER_TAB")"; then
        minfo "step03b" "hover 收藏 at $hpt (offset=$HOVER_TAB)"
        hover_at "${hpt%,*}" "${hpt#*,}"
        sleep_s "$MENU_SETTLE"
        snap "$png_b"
        if [ -s "$png_b" ] && snap_changed "$png" "$png_b"; then
            record 03b "$(basename "$png_b")" ok "hover=$hpt size=$(file_size "$png_b")"
        else
            record 03b "$(basename "$png_b")" fail "hover=$hpt 子菜单未展开（与 03 完全相同或空图）"
        fi
    else
        record 03b "$(basename "$png_b")" skip "未配置 HOVER_TAB（需要先量出「收藏 >」的位置）"
    fi
    menu_close
}

# 04 项目视图右键 + 04b 展开「收藏 >」，随后恢复 Favorites 工具窗口
step_04() {
    local png="$OUT_DIR/04-project-view-context-menu.png"
    local png_b="$OUT_DIR/04b-project-view-favorites-submenu.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_project_window            # 左侧「项目」按钮（已可见则不点，避免切换语义关掉）
    see_now "$TMP/see-04.json"
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-04.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-04.json" '^a\.php$' min_x=320 max_x=700 max_y=300)"
    fi
    local px py
    if [ -n "${bx:-}" ]; then px=$((bx + bw / 2)); py=$((by + bh / 2))
    else px="${FB_PROJTREE%,*}"; py="${FB_PROJTREE#*,}"; fi
    minfo "step04" "project-view anchor=$px,$py"
    snap "$TMP/before-04.png"
    rc_at "$px" "$py"
    snap "$png" || { record 04 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="anchor=$px,$py size=$(file_size "$png")"
    snap_changed "$TMP/before-04.png" "$png" && note="$note changed=yes" || note="$note changed=NO"
    record 04 "$(basename "$png")" ok "$note"

    local hpt
    if hpt="$(offset_pt "$px" "$py" "$HOVER_PROJ")"; then
        minfo "step04b" "hover 收藏 at $hpt (offset=$HOVER_PROJ)"
        hover_at "${hpt%,*}" "${hpt#*,}"
        sleep_s "$MENU_SETTLE"
        snap "$png_b"
        if [ -s "$png_b" ] && snap_changed "$png" "$png_b"; then
            record 04b "$(basename "$png_b")" ok "hover=$hpt size=$(file_size "$png_b")"
        else
            record 04b "$(basename "$png_b")" fail "hover=$hpt 子菜单未展开"
        fi
    else
        record 04b "$(basename "$png_b")" skip "未配置 HOVER_PROJ"
    fi
    menu_close
    # 恢复 Favorites 工具窗口（IDE 留在可用状态）
    ensure_fav_window
    sleep_s 0.6
}

# 05 底部导航栏（面包屑）右键
step_05() {
    local png="$OUT_DIR/05-navbar-context-menu.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    see_now "$TMP/see-05.json"
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-05.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-05.json" '^a\.php$' min_y=940)"
    fi
    local px py
    if [ -n "${bx:-}" ]; then px=$((bx + bw / 2)); py=$((by + bh / 2))
    else px="${FB_NAVBAR%,*}"; py="${FB_NAVBAR#*,}"; fi
    minfo "step05" "navbar anchor=$px,$py"
    snap "$TMP/before-05.png"
    rc_at "$px" "$py"
    snap "$png" || { record 05 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="anchor=$px,$py size=$(file_size "$png")"
    snap_changed "$TMP/before-05.png" "$png" && note="$note changed=yes" || note="$note changed=NO"
    menu_close
    record 05 "$(basename "$png")" ok "$note"
}

# 06 收藏工具窗口树节点右键
# 说明（2026-12-02 实测）：树里 a.php 是「文件节点」，真正的收藏是它下面展开出来的行条目
#   （label 形如「1:  <?php」）。右键文件节点走的是「未收藏真实节点」分支，只有
#   添加收藏/跳转/新建列表/项目视图操作；要看到 跳转/重命名别名/设置助记符/移动到列表/删除收藏，
#   必须先展开文件节点，再右键行条目。
step_06() {
    local png="$OUT_DIR/06-favorites-tree-context-menu.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_fav_window
    see_now "$TMP/see-06.json"
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-06.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-06.json" '^a\.php$' min_x=330 min_y=300 max_y=400 max_h=40)"
    fi
    [ -n "${bx:-}" ] || { bx=371; by=337; bw=59; bh=24; }
    minfo "step06" "a.php 文件节点 at ${bx},${by} ${bw}x${bh}"

    # 行条目是否已展开（label「数字:  ...」）
    local expanded=0
    if [ -f "$TMP/see-06.json" ] && ax_has_label "$TMP/see-06.json" '^[0-9]+: '; then
        expanded=1
        minfo "step06" "行条目已展开，跳过展开操作"
    fi
    if [ "$expanded" -eq 0 ]; then
        # 点文件节点左侧的展开三角（chevron），把行条目展开出来
        lc_at "$((bx - 13))" "$((by + bh / 2))"
        sleep_s 0.9
        see_now "$TMP/see-06b.json"
    fi
    local lx="" ly="" lw="" lh=""
    if [ -f "$TMP/see-06b.json" ]; then
        read -r lx ly lw lh <<<"$(elem_box "$TMP/see-06b.json" '^[0-9]+: ' min_x=380 min_y=340 max_y=420 max_h=40)"
    elif [ -f "$TMP/see-06.json" ]; then
        read -r lx ly lw lh <<<"$(elem_box "$TMP/see-06.json" '^[0-9]+: ' min_x=380 min_y=340 max_y=420 max_h=40)"
    fi
    local px py
    if [ -n "${lx:-}" ]; then
        px=$((lx + lw / 2)); py=$((ly + lh / 2))
        minfo "step06" "行条目锚点 $px,$py"
    else
        # 兜底：文件节点下方一行
        px=$((bx + bw / 2)); py=$((by + bh + 12))
        mwarn "step06" "未找到行条目元素，用文件节点下方一行兜底: $px,$py"
    fi
    snap "$TMP/before-06.png"
    rc_at "$px" "$py"
    snap "$png" || { record 06 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="anchor=$px,$py size=$(file_size "$png")"
    snap_changed "$TMP/before-06.png" "$png" && note="$note changed=yes" || note="$note changed=NO"
    menu_close
    # 恢复树形态：本次展开的再收起来
    if [ "$expanded" -eq 0 ]; then
        lc_at "$((bx - 13))" "$((by + bh / 2))"
        sleep_s 0.5
    fi
    record 06 "$(basename "$png")" ok "$note"
}

# 07 添加收藏 →「作用域 + 分组」弹窗（截完 Esc 取消，不真的添加）
step_07() {
    local png="$OUT_DIR/07-add-scope-group-dialog.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    minfo "step07" "查找操作 → 添加收藏"
    if ! os_find_action "添加收藏" --no-enter; then
        record 07 "$(basename "$png")" fail "查找操作弹窗未打开"
        menu_close
        return 1
    fi
    os_keycode 36 ""       # Enter 执行高亮项
    sleep_s 1.4
    see_now "$TMP/see-07.json"
    if [ -f "$TMP/see-07.json" ]; then
        ax_dump "$TMP/see-07.json" "$OUT_DIR/07-ax.txt" >/dev/null 2>&1 || true
    fi
    snap "$png" || { record 07 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="size=$(file_size "$png")"
    if [ -f "$TMP/see-07.json" ] && ax_has_label "$TMP/see-07.json" '项目收藏|共享收藏|全局收藏'; then
        note="$note ax=命中作用域节点"
    else
        note="$note ax=未见作用域节点"
    fi
    menu_close
    record 07 "$(basename "$png")" ok "$note"
}

# 08 添加助记收藏 →「选择助记符（项目收藏）」弹窗（截完 Esc 取消）
step_08() {
    local png="$OUT_DIR/08-add-mnemonic-dialog.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    minfo "step08" "查找操作 → 添加助记收藏"
    if ! os_find_action "添加助记收藏" --no-enter; then
        record 08 "$(basename "$png")" fail "查找操作弹窗未打开"
        menu_close
        return 1
    fi
    # 第 1 个 Enter 执行「添加助记收藏」→ 先弹「作用域+分组」（与 07 同一个弹窗）
    os_keycode 36 ""
    sleep_s 1.6
    # 第 2 个 Enter 选中当前高亮的「收藏（默认）」→ 才弹出「选择助记符（项目收藏）」对话框
    os_keycode 36 ""
    sleep_s 1.6
    see_now "$TMP/see-08.json"
    if [ -f "$TMP/see-08.json" ]; then
        ax_dump "$TMP/see-08.json" "$OUT_DIR/08-ax.txt" >/dev/null 2>&1 || true
    fi
    snap "$png" || { record 08 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="size=$(file_size "$png")"
    if [ -f "$TMP/see-08.json" ] && ax_has_label "$TMP/see-08.json" '选择助记符'; then
        note="$note ax=命中「选择助记符」"
    else
        note="$note ax=未见「选择助记符」"
    fi
    menu_close
    record 08 "$(basename "$png")" ok "$note"
}

# 09 设置 → 工具 → Favorites 设置页
# 说明（2026-12-02 实测两个坑）：
#   ① `peekaboo see --app PhpStorm` 有时返回主窗口而不是设置窗口 → 用 see_settings_window 按标题挑窗口；
#   ② 设置类别树会因上次展开/滚动位置不定（「工具」出现在 788 / 488 / 433 都见过），
#      用固定坐标会点到「任务 / 共享索引」。这里优先用设置搜索框过滤定位，再不行才按 AX 点类别树。
step_09() {
    local png="$OUT_DIR/09-settings-favorites-page.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    # Cmd+, 打开设置：键注入偶发丢失（实测整轮跑时命中过一次），这里最多补发 2 次
    local open_try=0 settings_up=0
    while [ "$open_try" -lt 3 ]; do
        open_try=$((open_try + 1))
        os_activate_ide >/dev/null 2>&1 || true
        os_keycode 43 "cmd"
        sleep_s 1.8
        if see_settings_window "$TMP/see-09-open-$open_try.json"; then
            settings_up=1
            break
        fi
        mwarn "step09" "Cmd+, 没打开设置窗口（第 $open_try 次），补发一次"
        sleep_s 0.8
    done
    if [ "$settings_up" -ne 1 ]; then
        mwarn "step09" "设置窗口始终没打开，09 记未捕获"
        record 09 "$(basename "$png")" fail "Cmd+, 未打开设置窗口（3 次）"
        return 1
    fi

    local on_page=0 attempt=0
    while [ "$attempt" -lt 2 ] && [ "$on_page" -eq 0 ]; do
        attempt=$((attempt + 1))
        if ! cp "$TMP/see-09-open-$open_try.json" "$TMP/see-09-$attempt.json" 2>/dev/null; then
            continue
        fi
        if ax_has_label "$TMP/see-09-$attempt.json" '隐藏 PhpStorm 原生书签界面'; then
            on_page=1
            break
        fi
        # 路径一：设置搜索框过滤出 Favorites 再点结果
        local sx="" sy="" sw="" sh=""
        read -r sx sy sw sh <<<"$(elem_box "$TMP/see-09-$attempt.json" '^搜索$' min_x=480 min_y=150 max_y=280)"
        if [ -n "${sx:-}" ]; then
            minfo "step09" "设置搜索框 at $((sx + sw / 2)),$((sy + sh / 2))"
            lc_at "$((sx + sw / 2))" "$((sy + sh / 2))"
            sleep_s 0.4
            os_copy_text "Favorites"
            os_keycode 9 "cmd"
            sleep_s 1.2
            if see_settings_window "$TMP/see-09s.json"; then
                local fx="" fy="" fw="" fh=""
                read -r fx fy fw fh <<<"$(elem_box "$TMP/see-09s.json" '^Favorites$' min_x=495 max_x=700 min_y=200)"
                if [ -n "${fx:-}" ]; then
                    minfo "step09" "搜索结果节点 Favorites at $((fx + fw / 2)),$((fy + fh / 2))"
                    lc_at "$((fx + fw / 2))" "$((fy + fh / 2))"
                    sleep_s 1.4
                    if see_settings_window "$TMP/see-09f.json" && ax_has_label "$TMP/see-09f.json" '隐藏 PhpStorm 原生书签界面'; then
                        on_page=1
                        cp "$TMP/see-09f.json" "$TMP/see-09c.json" 2>/dev/null || true
                        break
                    fi
                fi
            fi
            # 清掉搜索词，回到完整类别树再试路径二
            os_keycode 0 "cmd"; sleep_s 0.2; os_keycode 51 ""; sleep_s 0.6
        fi
        # 路径二：按 AX 点类别树「工具」→ 工具页里的 Favorites 链接/节点
        local tx="" ty="" tw="" th=""
        read -r tx ty tw th <<<"$(elem_box "$TMP/see-09-$attempt.json" '^工具$' min_x=500 max_x=560 min_y=150 max_y=930)"
        if [ -n "${tx:-}" ]; then
            minfo "step09" "类别树「工具」at $((tx + tw / 2)),$((ty + th / 2))"
            lc_at "$((tx + tw / 2))" "$((ty + th / 2))"
            sleep_s 1.3
            if see_settings_window "$TMP/see-09t.json"; then
                local lx="" ly="" lw="" lh=""
                read -r lx ly lw lh <<<"$(elem_box "$TMP/see-09t.json" '^Favorites$' min_y=200)"
                if [ -n "${lx:-}" ]; then
                    minfo "step09" "Favorites 入口 at $((lx + lw / 2)),$((ly + lh / 2))"
                    lc_at "$((lx + lw / 2))" "$((ly + lh / 2))"
                    sleep_s 1.4
                    if see_settings_window "$TMP/see-09f.json" && ax_has_label "$TMP/see-09f.json" '隐藏 PhpStorm 原生书签界面'; then
                        on_page=1
                        cp "$TMP/see-09f.json" "$TMP/see-09c.json" 2>/dev/null || true
                        break
                    fi
                fi
            fi
        fi
    done

    snap "$png" || { record 09 "$(basename "$png")" fail "screencapture 失败"; menu_close; return 1; }
    local note="size=$(file_size "$png") attempts=$attempt"
    if [ "$on_page" -eq 1 ]; then note="$note ax=命中 Favorites 设置页"; else note="$note ax=未命中 Favorites 设置页"; fi
    [ -f "$TMP/see-09c.json" ] && ax_dump "$TMP/see-09c.json" "$OUT_DIR/09-ax.txt" >/dev/null 2>&1
    # 收尾：清空搜索词再关设置，别把用户的设置页留成过滤态
    os_keycode 0 "cmd"
    sleep_s 0.15
    os_keycode 51 ""
    sleep_s 0.3
    menu_close
    record 09 "$(basename "$png")" ok "$note"
}

# 10 Favorites 工具窗口整体（无菜单）
step_10() {
    local png="$OUT_DIR/10-toolwindow-overview.png"
    ensure_clean
    os_activate_ide >/dev/null 2>&1 || true
    ensure_fav_window
    see_now "$TMP/see-10.json"
    snap "$png" || { record 10 "$(basename "$png")" fail "screencapture 失败"; return 1; }
    local note="size=$(file_size "$png")"
    if [ -f "$TMP/see-10.json" ] && ax_has_label "$TMP/see-10.json" '项目收藏'; then
        note="$note ax=命中「项目收藏」根节点"
    else
        note="$note ax=未见「项目收藏」"
    fi
    record 10 "$(basename "$png")" ok "$note"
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

run_steps() {
    ensure_dir "$OUT_DIR"
    ensure_dir "$TMP"
    : >"$OUT_DIR/steps.tsv"
    # 预检：GUI 会话里 SR/AX/ES 应当全 Granted；否则截图只会是壁纸（记进日志便于定位）
    {
        echo "== peekaboo permissions status --no-remote =="
        with_timeout 25 "$PEEKABOO_BIN" permissions status --no-remote 2>&1
    } | tee "$OUT_DIR/00-permissions.txt" >&2 || true
    minfo "run" "输出目录: $OUT_DIR"
    minfo "run" "步骤顺序: $EXEC_ORDER  过滤: ${ONLY:-<全部>}"
    local id fn
    for id in $EXEC_ORDER; do
        step_enabled "$id" || continue
        fn="step_$id"
        minfo "run" "==================== STEP $id START ===================="
        "$fn" || mwarn "run" "STEP $id 返回非 0"
        sleep_s 0.3
    done
    # 收尾：确保没有残留菜单/弹窗，IDE 回到可用状态
    menu_close
    os_activate_ide >/dev/null 2>&1 || true
    minfo "run" "全部步骤结束，steps.tsv:"
    cat "$OUT_DIR/steps.tsv" 2>/dev/null | while IFS= read -r line; do minfo "run" "$line"; done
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
            if nm contains "capture-menus" then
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
    cat >"$LAUNCHER" <<LAUNCHER_EOF
#!/bin/zsh
# 由 capture_menus.sh 自动生成：在 GUI 会话的本地运行时里截图（Screen Recording 可用）
export PATH=/usr/local/node-v22.21.1/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export PYTHONIOENCODING=utf-8
export PK_GUI_SESSION=1
export PK_LOCAL_RUNTIME=1
export PK_SR=1
export PK_MENUS_TS='$TS'
export PK_MENUS_DIR='$OUT_DIR'
export PK_MENUS_LOG='$RUN_LOG'
export PK_MENUS_RC='$RC_FILE'
export PK_MENUS_DONE='$DONE_FILE'
export PK_SNAP_DELAY='${PK_SNAP_DELAY:-2.0}'
export PK_HOVER_TAB='${HOVER_TAB}'
export PK_HOVER_PROJ='${HOVER_PROJ}'
export PK_MENU_SETTLE='${MENU_SETTLE}'
cd '$SCRIPT_DIR' || exit 97
{
    echo "===== GUI 会话截图开始 ====="
    echo "ts: $TS"
    echo "out: $OUT_DIR"
    echo "launcher: $LAUNCHER"
    echo "start: \$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "-----------------------------"
} >'$RUN_LOG' 2>&1
bash '$SCRIPT' --here $PASS_ONLY >>'$RUN_LOG' 2>&1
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
            printf '%s\n' '----- log tail (60) -----'
            tail -n 60 "$RUN_LOG" 2>/dev/null
            exit "$(cat "$RC_FILE" 2>/dev/null || echo 1)"
        fi
        sleep 5
        i=$((i + 5))
    done
    pk_err "TIMEOUT: ${WAIT_TIMEOUT}s 内未出现 done 文件（$DONE_FILE）"
    exit 3
fi

# --here：已在 GUI 会话里，直接执行
run_steps
