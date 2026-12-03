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
# --hide-off 模式（2026-12-03 新增：关闭「隐藏 PhpStorm 原生书签界面」后的右键菜单）：
#   bash capture_menus.sh --hide-off                 # H0 → H1 → 11 → 12/12b → 13 → H2
#   bash capture_menus.sh --hide-off --only H1,11    # 单步重试（注意跳过 H0 时以现场状态为准）
#   步骤：H0 归一成「勾选」并截图（09a）→ H1 切到「关闭隐藏」并截图（09b）
#         11 行号区右键 / 12 项目视图右键(+12b 收藏子菜单) / 13 标签页右键(+13b 收藏子菜单)
#         H2 把设置恢复成「勾选（默认）」并截图（14-settings-restored-on.png）
#   产物目录带 -hideoff 后缀：~/favorites-e2e/screenshots/menus-hideoff-<ts>/
#
# --gutter189 模式（1.8.9 行号区验收，见 README 12.6）：
#   bash capture_menus.sh --gutter189                 # G0 → 40/40b → G1 → 41/41b → G2 → 50 → 51
#   bash capture_menus.sh --gutter189 --hover 40,20    # 子菜单 hover 偏移（相对右键锚点；不配则用键盘 Down→Right）
#   bash capture_menus.sh --gutter189 --only 40,40b    # 单步重试
#   bash capture_menus.sh --gutter189 --close-terminal # 关掉窗口名含 capture-gutter189 的 Terminal
#   产物目录：~/favorites-e2e/screenshots/gutter-189-<ts>/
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
#   15 主菜单「编辑」（2026-12-03 新增：检验编辑菜单里的原生「书签」组是否按开关隐藏/恢复）
#
# hide-off 模式额外步骤（--hide-off）：
#   H0 归一成勾选(截 09a)  H1 关掉「隐藏原生书签界面」(截 09b)  11 行号区右键(+11b 子菜单)
#   12 项目视图右键(+12b 收藏子菜单)  13 标签页右键(+13b 收藏子菜单)  15 主菜单「编辑」
#   H2 恢复勾选(截 14)
#
# 注意：
#   - 每个动作后先截图再 Esc 关闭菜单（Esc 两次），保证截图里菜单/弹窗还在画面上；
#   - 菜单项文字不进 AX 树，02/03/04/11/12/13/15 会额外跑 macOS Vision OCR，把截图文字落到
#     <png>.ocr.txt，并在 steps.tsv 里记 ocr=has书签 / ocr=no书签（判「书签」组出现/消失的机读证据）；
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
# shellcheck source=lib/ide.sh
source "$SCRIPT_DIR/lib/ide.sh"

# ////////////////  参数  start  //////////////////

HERE=0
WAIT=1
CLOSE_ONLY=0
ONLY=""
HIDEOFF=0
GUTTER189=0
HOVER_G189="${PK_HOVER_G189:-}"
WAIT_TIMEOUT="${MENU_WAIT_TIMEOUT:-900}"

while [ $# -gt 0 ]; do
    case "$1" in
        --here) HERE=1; shift ;;
        --no-wait) WAIT=0; shift ;;
        --close-terminal) CLOSE_ONLY=1; shift ;;
        --hide-off) HIDEOFF=1; shift ;;
        --gutter189) GUTTER189=1; shift ;;
        --hover) HOVER_G189="${2:-}"; shift 2 ;;
        --only) ONLY="$(printf '%s' "${2:-}" | tr ',' ' ')"; shift 2 ;;
        --timeout) WAIT_TIMEOUT="$2"; shift 2 ;;
        -h|--help) sed -n '2,56p' "$0"; exit 0 ;;
        *) pk_err "未知参数: $1"; exit 2 ;;
    esac
done

# ////////////////  参数  end  //////////////////

# ////////////////  路径与常量  start  //////////////////

TS="${PK_MENUS_TS:-$(date -u +%Y%m%dT%H%M%SZ)}"
# hide-off 模式的产物统一带 -hideoff 后缀；gutter189 模式独立成 gutter-189-<ts> 目录
SUFFIX=""
[ "$HIDEOFF" -eq 1 ] && SUFFIX="-hideoff"
[ "$GUTTER189" -eq 1 ] && SUFFIX="-gutter189"
if [ "$GUTTER189" -eq 1 ]; then
    OUT_DIR="${PK_MENUS_DIR:-$HOME/favorites-e2e/screenshots/gutter-189-$TS}"
else
    OUT_DIR="${PK_MENUS_DIR:-$HOME/favorites-e2e/screenshots/menus$SUFFIX-$TS}"
fi
RUN_LOG="${PK_MENUS_LOG:-$HOME/favorites-e2e/capture-menus$SUFFIX-$TS.log}"
RC_FILE="${PK_MENUS_RC:-$HOME/favorites-e2e/capture-menus$SUFFIX-$TS.rc}"
DONE_FILE="${PK_MENUS_DONE:-$HOME/favorites-e2e/capture-menus$SUFFIX-$TS.done}"
LAUNCHER="$HOME/favorites-e2e/capture-menus$SUFFIX-$TS.command"
if [ "$GUTTER189" -eq 1 ]; then
    WINDOW_TAG="capture-menus-gutter189"
else
    WINDOW_TAG="capture-menus"
fi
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
HOVER_PROJ="${PK_HOVER_PROJ:-116,766}"  # 项目视图右键菜单里「收藏 >」（相对文件节点锚点；1.8.8 起原生书签组被隐藏，整列上移一行）

# --hide-off 模式专用 hover 偏移（2026-12-03 实测：关闭隐藏后菜单项数量与隐藏=开 时一致，
# 差别只在文案多「（Favorites）」后缀，所以「收藏（Favorites） >」的行位置与默认值相同）
#   行号区菜单没有「收藏」子菜单（插件两项是一级项）→ 留空，不展开
#   标签页锚点 (812,108) → 「收藏（Favorites） >」行在 (870,667) → 偏移 58,560
#   项目视图锚点 (380,193) → 「收藏（Favorites） >」行在 (496,968) → 偏移 116,775
HOVER_GUTTER_OFF="${PK_HOVER_GUTTER:-}"                     # 行号区：无子菜单，留空
HOVER_TAB_OFF="${PK_HOVER_TAB_OFF:-58,560}"                # 关闭隐藏时菜单多一行原生「书签」组，收藏回到原位置
HOVER_PROJ_OFF="${PK_HOVER_PROJ_OFF:-116,777}"             # 关闭隐藏时菜单多一行原生「书签」组，收藏回到原位置

if [ "$GUTTER189" -eq 1 ]; then
    EXEC_ORDER="G0 40 40b G1 41 41b G2 50 51 52"
elif [ "$HIDEOFF" -eq 1 ]; then
    EXEC_ORDER="H0 H1 11 12 13 15 H2"
else
    EXEC_ORDER="01 02 03 05 06 10 04 07 08 09 15"
fi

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
    # 两段移动：先到目标左侧再进目标，Swing 菜单才会收到足够 mouseMoved 事件展开子菜单
    # （单次 warp 到目标点时实测经常只移动光标、子菜单不弹出，2026-12-03 修）
    pk_exec move --at "$(($1 - 40)),$2" --foreground --json >/dev/null 2>&1 || true
    sleep_s 0.25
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

# ////////////////  hide-off 模式：设置页「隐藏 PhpStorm 原生书签界面」开关  start  //////////////////
# 说明（2026-12-03 实测）：该开关是 JCheckBox，AX 里 role=checkbox、value='1'(勾选)/'0'(未勾选)，
#   bounds 覆盖整行文字（约 487px 宽），因此点「左边 12px」才落在方框本体上。
#   勾选/取消后必须点「应用(A)」才会触发 FavoritesConfigurable.apply() →
#   FavoritesNativeIntegration.applyOrRestore()（运行期立即隐藏/恢复原生书签界面，不用重启）。

SETTINGS_SEE=""   # 最近一次「设置」窗口的 AX 快照路径

# 点一下编辑器标签页，把真实键盘焦点交回 IDE
# 为什么需要（2026-12-03 实测）：脚本自身的 Terminal 窗口是最前台时，光靠 AppleScript
#   `set frontmost to true` 经常只把 IDE 抬到「前台应用」却不给键盘焦点，Cmd+, 连续 3 次打空；
#   而 `click --foreground` 真正激活 IDE 后再发 Cmd+, 就能稳定打开设置。
ide_focus_click() {
    local bx="" by="" bw="" bh=""
    see_now "$TMP/focus-tab.json" || return 1
    read -r bx by bw bh <<<"$(elem_box "$TMP/focus-tab.json" '^a\.php$' max_y=128 max_h=60 max_w=200)" || true
    if [ -n "${bx:-}" ]; then
        lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
    else
        lc_at "${FB_TAB%,*}" "${FB_TAB#*,}"
    fi
    sleep_s 0.5
}

# 通过 System Events 按窗口名拿「设置」窗口的几何（x y w h）；不存在返回 1
# 为什么不用 AX 找窗口（2026-12-03 实测）：Java/Swing 的 AX 只暴露「当前有焦点的那个窗口」，
#   设置窗弹出来但没拿到焦点时 `peekaboo see --window-index 0..4` 根本看不到它
#   （表现为「设置明明开着，脚本却报没打开」，右键还会打在设置窗上）。System Events 能稳定列出它。
settings_geom() {
    local out
    out="$(os_applescript "tell application \"System Events\"
tell process \"phpstorm\"
try
set w to (first window whose name contains \"设置\")
set p to position of w
set sz to size of w
return ((item 1 of p) as string) & \" \" & ((item 2 of p) as string) & \" \" & ((item 1 of sz) as string) & \" \" & ((item 2 of sz) as string)
end try
return \"none\"
end tell
end tell" 2>/dev/null)"
    case "$out" in
        ''|*none*) return 1 ;;
    esac
    printf '%s\n' "$out"
}

# 把「设置」窗口点一下标题栏给它焦点（不落在任何控件上）
# 三步：① System Events 拿几何 → ② 点标题栏正中（x+w/2, y+12）→ ③ 等焦点生效
settings_focus() {
    local geom x="" y="" w="" h=""
    geom="$(settings_geom)" || return 1
    read -r x y w h <<<"$geom" || return 1
    [ -n "${x:-}" ] || return 1
    lc_at "$((x + w / 2))" "$((y + 12))"
    sleep_s 0.9
    return 0
}

# 用菜单栏打开设置（真实鼠标点击，比 Cmd+, 稳：不受键盘焦点/键注入丢失影响）
# 实测：必须「先点开 PhpStorm 菜单 → 等菜单展开 → 再点菜单项」，一条 AppleScript 直接点菜单项会失败
settings_menu_open() {
    os_activate_ide >/dev/null 2>&1 || true
    os_applescript "tell application \"System Events\" to tell process \"phpstorm\" to click menu bar item \"PhpStorm\" of menu bar 1" >/dev/null 2>&1 || return 1
    sleep_s 0.9
    os_applescript "tell application \"System Events\" to tell process \"phpstorm\" to click menu item \"设置…\" of menu 1 of menu bar item \"PhpStorm\" of menu bar 1" >/dev/null 2>&1 || return 1
    sleep_s 1.8
    return 0
}

# 关闭挡在前面的「设置」窗口：右键锚点落在设置窗口上时，截图会拍成设置页而不是菜单
# （2026-12-03 实测事故：设置窗其实已经开着但没焦点，11/12/13 的右键全打在设置窗上，
#   三张图都拍成了设置页）
ensure_no_settings() {
    local win n i
    win="$(os_ui_windows 2>/dev/null)"
    # ① 设置窗口：会盖住右键锚点，必须先给它焦点再关（不给焦点时 Esc 只落到主窗口，关不掉）
    case "$win" in
        *设置*|*Settings*)
            mwarn clean "检测到「设置」窗口挡在前面，先给它焦点再关掉"
            settings_focus >/dev/null 2>&1 || true
            os_press_esc
            sleep_s 1.0
            win="$(os_ui_windows 2>/dev/null)"
            case "$win" in
                *设置*|*Settings*)
                    mwarn clean "设置窗口仍在，点「取消」兜底"
                    settings_focus >/dev/null 2>&1 || true
                    if see_settings_window "$TMP/clean-settings.json"; then
                        click_ax_label "$TMP/clean-settings.json" '^取消$' || os_press_esc
                        sleep_s 1.0
                    fi
                    ;;
            esac
            ;;
    esac
    # ② 其它多余窗口（查找操作弹窗/转到行/助记符对话框…）：窗口数 > 1 就先 Esc 清两轮
    n="$(os_applescript "tell application \"System Events\" to tell process \"phpstorm\" to return (count of windows)" 2>/dev/null)"
    case "${n:-0}" in
        ''|*[!0-9]*) n=0 ;;
    esac
    if [ "$n" -gt 1 ]; then
        mwarn clean "IDE 有 $n 个窗口（多了非主窗口），Esc 清场：$(os_ui_windows 2>/dev/null | tr '\n' ' ')"
        i=0
        while [ "$i" -lt 3 ]; do
            i=$((i + 1))
            os_press_esc
            sleep_s 0.8
            n="$(os_applescript "tell application \"System Events\" to tell process \"phpstorm\" to return (count of windows)" 2>/dev/null)"
            case "${n:-0}" in
                ''|*[!0-9]*) n=0 ;;
            esac
            [ "$n" -le 1 ] && break
        done
    fi
    os_activate_ide >/dev/null 2>&1 || true
    return 0
}

# 打开设置窗口并让 AX 能看到它；成功时把快照写进 SETTINGS_SEE
# 方法顺序：① 已开着→点标题栏给焦点；② 菜单栏 PhpStorm > 设置…；③ Cmd+,
open_settings_window() {
    local i=0 out
    while [ "$i" -lt 4 ]; do
        i=$((i + 1))
        # ① 已经开着（可能没有焦点）
        if settings_focus; then
            out="$TMP/settings-open-$i.json"
            if see_settings_window "$out"; then
                SETTINGS_SEE="$out"
                minfo settings "设置窗口已就绪（method=已开+点标题栏 attempt=${i}）"
                return 0
            fi
        fi
        os_activate_ide >/dev/null 2>&1 || true
        ide_focus_click >/dev/null 2>&1 || true
        if [ "$i" -le 2 ]; then
            settings_menu_open >/dev/null 2>&1 || mwarn settings "菜单栏 PhpStorm > 设置… 点击失败（第 $i 次）"
            sleep_s 0.8
        else
            os_keycode 43 "cmd"          # Cmd+, 兜底
            sleep_s 1.5
        fi
        settings_focus >/dev/null 2>&1 || true
        sleep_s 0.4
        out="$TMP/settings-open-$i.json"
        if see_settings_window "$out"; then
            SETTINGS_SEE="$out"
            minfo settings "设置窗口已打开（method=菜单/Cmd+, attempt=${i}）"
            return 0
        fi
        mwarn settings "第 $i 次没能打开设置窗口"
        sleep_s 0.8
    done
    return 1
}

# 按 AX 标签点击（元素级 click 可用时优先，失败退回 bounds 中心坐标）
# 用法：click_ax_label <see.json> <label正则>
click_ax_label() {
    local json="$1" rx="$2" x="" y="" w="" h=""
    [ -f "$json" ] || return 1
    # GUI 会话优先元素级点击：设置窗口位置会被别的会话带偏，按快照坐标点会点歪
    # （实测把「应用(A)」点成「取消」，设置被回滚 → 假成功）
    if [ "${PK_SR:-0}" = "1" ]; then
        ax_click_label "$json" "$rx" && return 0
    fi
    read -r x y w h <<<"$(elem_box "$json" "$rx")" || true
    [ -n "${x:-}" ] || return 1
    lc_at "$((x + w / 2))" "$((y + h / 2))"
}

# 读「隐藏 PhpStorm 原生书签界面」复选框：输出 "x y w h value"；找不到返回 3
cb_state() {
    local json="$1"
    [ -f "$json" ] || return 3
    python3 - "$json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding='utf-8') as fh:
    d = json.load(fh)
d = d.get('data') or d
KEY = '隐藏 PhpStorm 原生书签界面'
for e in d.get('ui_elements') or []:
    role = (e.get('role') or '') + (e.get('ax_role') or '')
    if 'check' not in role.lower():
        continue
    label = ' '.join(str(e.get(k) or '') for k in ('label', 'title', 'description'))
    if KEY not in label:
        continue
    b = e.get('bounds') or {}
    x, y = int(b.get('x', 0)), int(b.get('y', 0))
    w, h = int(b.get('width', 0)), int(b.get('height', 0))
    if w <= 0 or h <= 0:
        continue
    print('%d %d %d %d %s' % (x, y, w, h, str(e.get('value'))))
    sys.exit(0)
sys.exit(3)
PY
}

# 进「设置 → 工具 → Favorites」页：先看当前快照；不在就「搜索框输入 Favorites → 点结果节点」
# 成功后 SETTINGS_SEE 指向命中设置页的快照；返回 0/1
settings_goto_favorites() {
    local attempt=0 json sx sy sw sh fx fy fw fh
    json="$SETTINGS_SEE"
    if [ -n "$json" ] && [ -f "$json" ] && ax_has_label "$json" '隐藏 PhpStorm 原生书签界面'; then
        minfo settings "已在 Favorites 设置页"
        return 0
    fi
    while [ "$attempt" -lt 2 ]; do
        attempt=$((attempt + 1))
        sx=""; sy=""; sw=""; sh=""
        read -r sx sy sw sh <<<"$(elem_box "$json" '^搜索$' min_x=480 min_y=150 max_y=320)" || true
        if [ -z "${sx:-}" ]; then
            mwarn settings "未找到设置搜索框（attempt=${attempt}）"
            return 1
        fi
        minfo settings "设置搜索框 at $((sx + sw / 2)),$((sy + sh / 2))"
        lc_at "$((sx + sw / 2))" "$((sy + sh / 2))"
        sleep_s 0.4
        os_keycode 0 "cmd"             # Cmd+A 选中旧词
        sleep_s 0.15
        os_keycode 51 ""               # Backspace 清空
        sleep_s 0.2
        os_copy_text "Favorites"
        os_keycode 9 "cmd"             # Cmd+V 粘贴
        sleep_s 1.3
        if ! see_settings_window "$TMP/settings-search.json"; then
            mwarn settings "搜索后抓不到设置窗口（attempt=${attempt}）"
            continue
        fi
        SETTINGS_SEE="$TMP/settings-search.json"
        fx=""; fy=""; fw=""; fh=""
        read -r fx fy fw fh <<<"$(elem_box "$SETTINGS_SEE" '^Favorites$' min_x=495 max_x=730 min_y=200)" || true
        if [ -z "${fx:-}" ]; then
            mwarn settings "搜索结果里没找到 Favorites 节点（attempt=${attempt}）"
            continue
        fi
        minfo settings "搜索结果节点 Favorites at $((fx + fw / 2)),$((fy + fh / 2))"
        lc_at "$((fx + fw / 2))" "$((fy + fh / 2))"
        sleep_s 1.5
        if see_settings_window "$TMP/settings-fav.json"; then
            SETTINGS_SEE="$TMP/settings-fav.json"
            if ax_has_label "$SETTINGS_SEE" '隐藏 PhpStorm 原生书签界面'; then
                minfo settings "已进入 Favorites 设置页（attempt=${attempt}）"
                return 0
            fi
        fi
    done
    return 1
}

# 关闭设置窗口（已应用后点「确定」，保证落盘）；关掉后校验窗口消失
# 实测坑：设置窗没焦点时第一次点击只起「激活窗口」作用，所以按「确定 → 取消 → Esc」逐级重试
close_settings_window() {
    local i=0
    while [ "$i" -lt 3 ]; do
        i=$((i + 1))
        settings_focus >/dev/null 2>&1 || true
        if see_settings_window "$TMP/settings-close-$i.json"; then
            SETTINGS_SEE="$TMP/settings-close-$i.json"
            if [ "$i" -le 2 ]; then
                click_ax_label "$SETTINGS_SEE" '^确定$' || click_ax_label "$SETTINGS_SEE" '^取消$' || os_press_esc
            else
                os_press_esc
            fi
        else
            minfo settings "设置窗口已关闭"
            return 0
        fi
        sleep_s 1.2
        if ! see_settings_window "$TMP/settings-closed.json"; then
            minfo settings "设置窗口已关闭（第 $i 次动作）"
            return 0
        fi
        mwarn settings "设置窗口仍在（第 $i 次动作）"
    done
    return 1
}

# 读持久化设置文件里「隐藏 PhpStorm 原生书签界面」的真实值（true/false）
# 为什么需要（2026-12-03 实测事故）：只回读 AX 复选框的 value 会「假成功」——
#   ① 复选框 value=1 只代表界面勾上了，没点成「应用(A)」时设置并未生效；
#   ② 复核用的 see_settings_window 失败时 SETTINGS_SEE 仍指向旧快照，读到的还是旧值。
#   设置文件才是「已应用并落盘」的地面真相：勾选(默认 true) 时 IDEA 会把该 option 删掉。
hide_native_xml() {
    local f="$IDE_CFG/options/favorites.settings.xml"
    # 输出与 AX 复选框同一套口径：1=勾选（默认，IDEA 不写该 option）/ 0=未勾选（写 value="false"）
    if [ ! -f "$f" ]; then
        printf '1\n'
        return 0
    fi
    if grep -q 'hideNativeBookmarks" value="false"' "$f"; then
        printf '0\n'
    else
        printf '1\n'
    fi
}

# 等设置文件变成期望值（IDEA 落盘有 1~3s 延迟），最多等 8s；成功返回 0
wait_hide_native_xml() {
    local want="$1" i=0 got=""
    while [ "$i" -lt 8 ]; do
        i=$((i + 1))
        got="$(hide_native_xml)"
        [ "$got" = "$want" ] && return 0
        sleep_s 1.0
    done
    mwarn hide "设置文件里仍是 hideNativeBookmarks=${got}（期望 ${want}）"
    return 1
}

# 用最新快照点复选框，直到 AX value 变成 want（最多 2 次）
click_checkbox_to() {
    local want="$1" x="" y="" w="" h="" cur="" i=0
    while [ "$i" -lt 2 ]; do
        i=$((i + 1))
        settings_focus >/dev/null 2>&1 || true
        see_settings_window "$TMP/cb-fresh-$i.json" || return 1
        SETTINGS_SEE="$TMP/cb-fresh-$i.json"
        read -r x y w h cur <<<"$(cb_state "$SETTINGS_SEE")" || return 1
        [ "$cur" = "$want" ] && return 0
        minfo hide "第 $i 次点复选框（现值=${cur} 目标=${want}）at $((x + 12)),$((y + h / 2))"
        lc_at "$((x + 12))" "$((y + h / 2))"
        sleep_s 0.8
        see_settings_window "$TMP/cb-after-$i.json" || continue
        SETTINGS_SEE="$TMP/cb-after-$i.json"
        read -r x y w h cur <<<"$(cb_state "$SETTINGS_SEE")" || continue
        minfo hide "点击后复选框 value=${cur}"
        [ "$cur" = "$want" ] && return 0
    done
    return 1
}

# 点「应用(A)」（元素级点击，坐标随最新快照走）；失败退回「确定」
apply_settings() {
    local i=0
    while [ "$i" -lt 2 ]; do
        i=$((i + 1))
        if click_ax_label "$SETTINGS_SEE" '^应用'; then
            sleep_s 1.6
            return 0
        fi
        mwarn hide "第 $i 次没点到「应用(A)」，重新抓快照"
        settings_focus >/dev/null 2>&1 || true
        see_settings_window "$TMP/cb-apply-$i.json" && SETTINGS_SEE="$TMP/cb-apply-$i.json"
    done
    mwarn hide "找不到「应用(A)」，改用「确定」"
    click_ax_label "$SETTINGS_SEE" '^确定$'
}

# 把开关切到目标值（want=0 关闭 / 1 勾选），应用并**以设置文件为准**验证，再截图
# 用法：set_hide_native <want> <截图png> <步骤id> <切换前截图png|空>
set_hide_native() {
    local want="$1" png="$2" sid="$3" before_png="${4:-}"
    local x="" y="" w="" h="" cur="" xmlcur="" ok=0
    SETTINGS_SEE=""
    if ! open_settings_window; then
        merr hide "设置窗口始终打不开，无法切换「隐藏 PhpStorm 原生书签界面」（${sid} 记未捕获）"
        return 1
    fi
    if ! settings_goto_favorites; then
        merr hide "未进入 Favorites 设置页（${sid} 记未捕获）"
        return 1
    fi
    if ! read -r x y w h cur <<<"$(cb_state "$SETTINGS_SEE")"; then
        merr hide "AX 里读不到「隐藏 PhpStorm 原生书签界面」复选框"
        return 1
    fi
    xmlcur="$(hide_native_xml)"
    minfo hide "切换前：AX value=${cur} / 设置文件=${xmlcur}（目标 value=${want}）bounds=${x},${y} ${w}x${h}"
    if [ -n "$before_png" ]; then
        if snap "$before_png"; then
            record "${sid}-before" "$(basename "$before_png")" ok "AX=${cur} xml=${xmlcur}（切换前）"
        fi
    fi
    if [ "$cur" = "$want" ] && [ "$xmlcur" = "$want" ]; then
        minfo hide "已是目标状态（AX=${cur} xml=${xmlcur}），无需切换"
        if snap "$png"; then
            record "$sid" "$(basename "$png")" ok "AX=${cur} xml=${xmlcur} 已是目标状态，未切换 size=$(file_size "$png")"
        else
            record "$sid" "$(basename "$png")" fail "screencapture 失败"
        fi
        close_settings_window
        return 0
    fi
    # ① 界面先切到目标态
    if ! click_checkbox_to "$want"; then
        merr hide "点复选框后 AX 仍不是 ${want}"
        close_settings_window
        return 1
    fi
    # ② 应用(A)
    apply_settings
    # ③ 以设置文件为准验证「真的生效了」，窗口还要在（窗口没了=点歪了）
    if wait_hide_native_xml "$want"; then
        ok=1
    fi
    if see_settings_window "$TMP/cb-applied.json"; then
        SETTINGS_SEE="$TMP/cb-applied.json"
    else
        mwarn hide "应用后设置窗口不见了（点击可能落在别处）"
        ok=0
    fi
    # ④ 截图（此时复选框已是目标态）
    if snap "$png"; then
        if [ "$ok" -eq 1 ]; then
            record "$sid" "$(basename "$png")" ok "应用后 AX=${want} xml=$(hide_native_xml) size=$(file_size "$png")"
        else
            record "$sid" "$(basename "$png")" fail "应用后未落到设置文件（xml=$(hide_native_xml)）size=$(file_size "$png")"
        fi
    else
        record "$sid" "$(basename "$png")" fail "screencapture 失败"
    fi
    close_settings_window
    [ "$ok" -eq 1 ]
}

# 确认开关当前状态（只读，不修改）；成功时打印 value 并返回 0
probe_hide_native() {
    local x="" y="" w="" h="" cur=""
    SETTINGS_SEE=""
    open_settings_window || return 1
    settings_goto_favorites || return 1
    read -r x y w h cur <<<"$(cb_state "$SETTINGS_SEE")" || return 1
    printf '%s\n' "$cur"
    return 0
}
# ////////////////  hide-off 模式：设置开关  end  //////////////////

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

# ////////////////  OCR（Vision）：把截图里的文字提出来 start  //////////////////
# 为什么需要：macOS 的右键菜单是独立 NSMenu 窗口，菜单项文字不进 peekaboo/AX 树（见 README 12.2），
# 所以「菜单里到底有没有出现『书签』组」只能靠截图；用 Vision OCR 把截图文字落盘，判定就有可机读的文本证据。
# 输出：<png>.ocr.txt（每行一段识别文本）；ocr_verdict 打印 "ocr=has书签"/"ocr=no书签"/"ocr=unavailable"。
ocr_text() {
    local png="$1"
    local bin="$TMP/favorites-ocr"
    if [ ! -x "$bin" ]; then
        xcrun swiftc -O "$SCRIPT_DIR/lib/ocr.swift" -o "$bin" >/dev/null 2>&1 || return 1
    fi
    "$bin" "$png" 2>/dev/null
}

ocr_verdict() {
    local png="$1" txt
    if ! txt="$(ocr_text "$png")"; then
        echo "ocr=unavailable"
        return 0
    fi
    printf '%s\n' "$txt" > "$png.ocr.txt"
    if printf '%s' "$txt" | grep -q '书签'; then
        echo "ocr=has书签"
    else
        echo "ocr=no书签"
    fi
}
# ////////////////  OCR end  ///////////////////////////////////////////////////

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
    note="$note $(ocr_verdict "$png")"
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
    note="$note $(ocr_verdict "$png")"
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
    note="$note $(ocr_verdict "$png")"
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

# ////////////////  hide-off 模式步骤（H0/H1/11/12/13/H2）  start  //////////////////

# 锚点小区域截图：用来证明「菜单真的在锚点弹出来了」
# 说明：右键菜单是独立 NSMenu 窗口，AX 看不到；如果右键打在别的东西上（例如挡在前面的设置窗口），
#   全屏图的字节也会变（设置页被点了一下），原来的 snap_changed 挡不住这种假成功。
#   所以取锚点周围一小块，右键前后各截一次：菜单弹出时这块画面必然变化。
region_snap() {
    local out="$1" x="$2" y="$3" w="${4:-280}" h="${5:-180}"
    [ "$x" -lt 0 ] && x=0
    [ "$y" -lt 0 ] && y=0
    [ "$((x + w))" -gt 1920 ] && w=$((1920 - x))
    [ "$((y + h))" -gt 1080 ] && h=$((1080 - y))
    screencapture -x -R"${x},${y},${w},${h}" "$out" >/dev/null 2>&1
    [ -s "$out" ]
}

# 统一的「右键 → 校验菜单真的弹出 → 截图」流程（最多 2 次尝试）
# 用法：menu_capture <步骤id> <png> <x> <y> [备注前缀]
# 成功（锚点区域在右键后发生变化）返回 0，并把注释放进 MENU_NOTE
MENU_NOTE=""
menu_capture() {
    local sid="$1" png="$2" px="$3" py="$4" prefix="${5:-anchor=$3,$4}"
    local attempt=1 ok=0
    while [ "$attempt" -le 2 ]; do
        ensure_no_settings
        os_activate_ide >/dev/null 2>&1 || true
        snap "$TMP/before-$sid.png"
        region_snap "$TMP/reg-before-$sid.png" "$((px - 6))" "$((py - 6))"
        rc_at "$px" "$py"
        region_snap "$TMP/reg-after-$sid.png" "$((px - 6))" "$((py - 6))"
        if snap "$png" && snap_changed "$TMP/reg-before-$sid.png" "$TMP/reg-after-$sid.png"; then
            ok=1
            break
        fi
        mwarn "step$sid" "第 $attempt 次右键后锚点区域没变化（菜单没弹出）→ Esc 后重试"
        menu_close
        sleep_s 1.0
        os_activate_ide >/dev/null 2>&1 || true
        attempt=$((attempt + 1))
    done
    if [ "$ok" -eq 1 ]; then
        MENU_NOTE="$prefix size=$(file_size "$png") attempts=$attempt menu=yes"
        return 0
    fi
    MENU_NOTE="$prefix size=$(file_size "$png") attempts=$attempt menu=NO（锚点区域右键前后完全一致）"
    return 1
}

# H0 先把开关归一成「勾选（默认，value=1）」并截图 —— 这是「隐藏原生书签界面=开」的基线
# 说明（2026-12-03 实测）：每次跑 --hide-off 都从「勾选」出发、到「勾选」收尾，
#   这样 H1 那一步的「取消勾选 + 应用」一定会真正触发 applyOrRestore()（运行期恢复原生动作），
#   不依赖机器上残留的开关状态。
step_H0() {
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    if set_hide_native 1 "$OUT_DIR/09a-settings-hide-on.png" H0 ""; then
        minfo H0 "「隐藏 PhpStorm 原生书签界面」= 勾选（value=1）已确认（基线）"
        return 0
    fi
    merr H0 "归一成「勾选」失败，后续结论可能不可信"
    return 1
}

# H1 把「隐藏 PhpStorm 原生书签界面」切到「关闭」（value=0）
# 预期：切之前是勾选（value=1）；取消勾选 + 应用后 value=0，运行期原生书签动作恢复显示
step_H1() {
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    if set_hide_native 0 "$OUT_DIR/09b-settings-hide-off.png" H1 ""; then
        minfo H1 "「隐藏 PhpStorm 原生书签界面」= 关闭（value=0）已确认"
        return 0
    fi
    merr H1 "切到「关闭」失败，后续 11/12/13 拍到的可能仍是隐藏=开 的状态"
    return 1
}

# 11 行号区（gutter）右键 —— 关闭「隐藏原生书签界面」后
# 预期：原生书签组（添加书签/编辑书签/切换书签/删除助记符/按助记符切换…）
#       与插件的「添加收藏（Favorites）」「添加助记收藏（Favorites）」同时出现
step_11() {
    local png="$OUT_DIR/11-gutter-menu-hide-off.png"
    local png_b="$OUT_DIR/11b-gutter-submenu-hide-off.png"
    local bx="" by="" bw="" bh="" px py hpt
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    see_now "$TMP/see-11.json"
    if [ -f "$TMP/see-11.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-11.json" 'a\.php 的编辑器')" || true
    fi
    if [ -n "${bx:-}" ] && [ "${bw:-0}" -gt 0 ] 2>/dev/null; then
        px=$((bx - 45))                # 编辑器左边界往左 45px = 行号区
        py=$((by + 250))
    else
        px="${FB_GUTTER%,*}"; py="${FB_GUTTER#*,}"
    fi
    minfo step11 "gutter anchor=$px,$py (editor box=${bx:-?},${by:-?} ${bw:-?}x${bh:-?})"
    if menu_capture 11 "$png" "$px" "$py"; then
        record 11 "$(basename "$png")" ok "$MENU_NOTE $(ocr_verdict "$png")"
    else
        record 11 "$(basename "$png")" fail "$MENU_NOTE"
        menu_close
        return 1
    fi

    # 11b（可选）：原生「书签 >」/「收藏 >」是子菜单时，hover 展开再补一张
    if hpt="$(offset_pt "$px" "$py" "$HOVER_GUTTER_OFF")"; then
        minfo step11b "hover 子菜单 at $hpt (offset=$HOVER_GUTTER_OFF)"
        hover_at "${hpt%,*}" "${hpt#*,}"
        sleep_s "$MENU_SETTLE"
        if snap "$png_b" && snap_changed "$png" "$png_b"; then
            record 11b "$(basename "$png_b")" ok "hover=$hpt size=$(file_size "$png_b")"
        else
            record 11b "$(basename "$png_b")" fail "hover=$hpt 子菜单未展开（与 11 相同或空图）"
        fi
    else
        record 11b "$(basename "$png_b")" skip "未配置 HOVER_GUTTER_OFF（行号区菜单没有需要展开的子菜单）"
    fi
    menu_close
}

# 12 项目视图 a.php 右键 + 12b 展开「收藏 >」—— 关闭「隐藏原生书签界面」后
# 预期：原生「书签 >」与插件「收藏（Favorites） >」同屏，且 12b 子菜单仍只有两项（带（Favorites）后缀）
step_12() {
    local png="$OUT_DIR/12-project-view-menu-hide-off.png"
    local png_b="$OUT_DIR/12b-project-view-favorites-submenu-hide-off.png"
    local bx="" by="" bw="" bh="" px py hpt
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    ensure_project_window
    see_now "$TMP/see-12.json"
    if [ -f "$TMP/see-12.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-12.json" '^a\.php$' min_x=320 max_x=700 max_y=300)" || true
    fi
    if [ -n "${bx:-}" ]; then px=$((bx + bw / 2)); py=$((by + bh / 2))
    else px="${FB_PROJTREE%,*}"; py="${FB_PROJTREE#*,}"; fi
    minfo step12 "project-view anchor=$px,$py"
    if menu_capture 12 "$png" "$px" "$py"; then
        record 12 "$(basename "$png")" ok "$MENU_NOTE $(ocr_verdict "$png")"
    else
        record 12 "$(basename "$png")" fail "$MENU_NOTE"
        menu_close
        return 1
    fi

    if hpt="$(offset_pt "$px" "$py" "$HOVER_PROJ_OFF")"; then
        minfo step12b "hover 收藏 at $hpt (offset=$HOVER_PROJ_OFF)"
        hover_at "${hpt%,*}" "${hpt#*,}"
        sleep_s "$MENU_SETTLE"
        if snap "$png_b" && snap_changed "$png" "$png_b"; then
            record 12b "$(basename "$png_b")" ok "hover=$hpt size=$(file_size "$png_b")"
        else
            record 12b "$(basename "$png_b")" fail "hover=$hpt 子菜单未展开（与 12 相同或空图）"
        fi
    else
        record 12b "$(basename "$png_b")" skip "未配置 HOVER_PROJ_OFF"
    fi
    menu_close
    ensure_fav_window
    sleep_s 0.6
}

# 13 编辑器标签页右键 + 13b 展开「收藏 >」—— 关闭「隐藏原生书签界面」后
# 预期：原生「书签 >」与插件「收藏（Favorites） >」同屏
step_13() {
    local png="$OUT_DIR/13-tab-menu-hide-off.png"
    local png_b="$OUT_DIR/13b-tab-favorites-submenu-hide-off.png"
    local bx="" by="" bw="" bh="" px py hpt
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    see_now "$TMP/see-13.json"
    if [ -f "$TMP/see-13.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-13.json" '^a\.php$' max_y=128 max_h=60 max_w=200)" || true
    fi
    if [ -n "${bx:-}" ]; then px=$((bx + bw / 2)); py=$((by + bh / 2))
    else px="${FB_TAB%,*}"; py="${FB_TAB#*,}"; fi
    minfo step13 "tab anchor=$px,$py"
    if menu_capture 13 "$png" "$px" "$py"; then
        record 13 "$(basename "$png")" ok "$MENU_NOTE $(ocr_verdict "$png")"
    else
        record 13 "$(basename "$png")" fail "$MENU_NOTE"
        menu_close
        return 1
    fi

    if hpt="$(offset_pt "$px" "$py" "$HOVER_TAB_OFF")"; then
        minfo step13b "hover 收藏 at $hpt (offset=$HOVER_TAB_OFF)"
        hover_at "${hpt%,*}" "${hpt#*,}"
        sleep_s "$MENU_SETTLE"
        if snap "$png_b" && snap_changed "$png" "$png_b"; then
            record 13b "$(basename "$png_b")" ok "hover=$hpt size=$(file_size "$png_b")"
        else
            record 13b "$(basename "$png_b")" fail "hover=$hpt 子菜单未展开（与 13 相同或空图）"
        fi
    else
        record 13b "$(basename "$png_b")" skip "未配置 HOVER_TAB_OFF"
    fi
    menu_close
}

# H2 把开关恢复成「勾选（默认，value=1）」并截图
step_H2() {
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    if set_hide_native 1 "$OUT_DIR/14-settings-restored-on.png" H2 ""; then
        minfo H2 "「隐藏 PhpStorm 原生书签界面」已恢复为勾选（默认）"
        return 0
    fi
    merr H2 "恢复勾选失败：设置可能仍停在「关闭」，必须人工确认！"
    return 1
}

# 15 主菜单「编辑」菜单（检验 EditBookmarksGroup 是否按开关隐藏/恢复）
#   - 隐藏=开：编辑菜单里不应出现「书签」子菜单（组内 添加书签/编辑书签/切换书签/上一个/下一个/显示书签列表 一并不可见）
#   - 隐藏=关：应出现原生「书签 ▸」
# 说明：主菜单项文字同样不进 AX 树，用截图 + OCR 判定；菜单栏文案中文「编辑」，英文环境回退 "Edit"。
step_15() {
    local png="$OUT_DIR/15-edit-menu.png"
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    local clicked=0
    if os_applescript "tell application \"System Events\" to tell process \"phpstorm\" to click menu bar item \"编辑\" of menu bar 1" >/dev/null 2>&1; then
        clicked=1
    elif os_applescript "tell application \"System Events\" to tell process \"phpstorm\" to click menu bar item \"Edit\" of menu bar 1" >/dev/null 2>&1; then
        clicked=1
    fi
    if [ "$clicked" -ne 1 ]; then
        record 15 "$(basename "$png")" fail "点不开菜单栏「编辑」"
        return 1
    fi
    sleep_s "$SNAP_DELAY"
    if ! snap "$png"; then
        record 15 "$(basename "$png")" fail "screencapture 失败"
        menu_close
        return 1
    fi
    local note="size=$(file_size "$png") $(ocr_verdict "$png")"
    menu_close
    record 15 "$(basename "$png")" ok "$note"
}

# ////////////////  hide-off 模式步骤  end  //////////////////

# ////////////////  gutter189 模式（1.8.9 行号区验收）  start  //////////////////
# 背景（1.8.9）：去掉对原生 ToggleBookmark / ToggleBookmarkWithMnemonic 的接管，
#   行号区恢复原生「切换书签 / 添加助记书签…」；插件收藏改为行号区子菜单「收藏（收藏插件） ▸」。
# 本模式产出（固定文件名，便于人工回看与机读）：
#   G0    开关归一成「勾选（默认）」（截图 09a-settings-hide-on.png）
#   40    隐藏=开：行号区右键          → gutter-189-hide-on.png（+ .ocr.txt）
#   40b   隐藏=开：展开插件子菜单      → gutter-189-submenu-hide-on.png
#   G1    开关切到「关闭」（截图 09b-settings-hide-off.png）
#   41    隐藏=关：行号区右键          → gutter-189-hide-off.png
#   41b   隐藏=关：展开插件子菜单      → gutter-189-submenu-hide-off.png
#   G2    开关恢复「勾选」              → gutter-189-settings-restored.png
#   50    功能回归：查找操作「添加收藏」→ 作用域弹窗 → 确定 → 徽标/通知 + 行号区竖条截图
# 子菜单展开：优先鼠标 hover（--hover dx,dy，相对右键锚点）；hover 未生效时回退键盘 Down→Right。

GUTTER_X=""
GUTTER_Y=""

# 行号区右键锚点（编辑器左边界往左 45px；取不到编辑器就用实测兜底坐标）
gutter_anchor() {
    local bx="" by="" bw="" bh=""
    see_now "$TMP/see-gutter.json" || true
    if [ -f "$TMP/see-gutter.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-gutter.json" 'a\.php 的编辑器')" || true
    fi
    if [ -n "${bx:-}" ] && [ "${bw:-0}" -gt 0 ] 2>/dev/null; then
        GUTTER_X=$((bx - 45))
        GUTTER_Y=$((by + 250))
    else
        GUTTER_X="${FB_GUTTER%,*}"; GUTTER_Y="${FB_GUTTER#*,}"
        mwarn anchor "AX 里没找到 a.php 编辑器，用兜底锚点 $GUTTER_X,$GUTTER_Y"
    fi
    minfo anchor "gutter anchor=$GUTTER_X,$GUTTER_Y (editor box=${bx:-?},${by:-?} ${bw:-?}x${bh:-?})"
}

# 确保 a.php 在编辑器里（已打开直接用；没打开就双击项目视图节点）
ensure_a_php_editor() {
    see_now "$TMP/see-editor.json" || true
    if [ -f "$TMP/see-editor.json" ] && ax_has_label "$TMP/see-editor.json" 'a\.php 的编辑器'; then
        return 0
    fi
    mwarn editor "AX 里没看到 a.php 编辑器标签，尝试在项目视图双击 a.php"
    ensure_project_window
    see_now "$TMP/see-proj.json" || true
    local bx="" by="" bw="" bh=""
    if [ -f "$TMP/see-proj.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-proj.json" '^a\.php$' min_x=320 max_x=700 max_y=300)" || true
    fi
    if [ -n "${bx:-}" ]; then
        lc_at "$((bx + bw / 2))" "$((by + bh / 2))"
        sleep_s 1.2
    else
        lc_at "${FB_PROJTREE%,*}" "${FB_PROJTREE#*,}"
        sleep_s 1.2
    fi
}

# 220x600 的左侧竖条（行号区 + 图标列），用来证明 gutter 书签图标
gutter_band_snap() {
    local out="$1" bx="" by="" bw="" bh=""
    see_now "$TMP/see-band.json" || true
    if [ -f "$TMP/see-band.json" ]; then
        read -r bx by bw bh <<<"$(elem_box "$TMP/see-band.json" 'a\.php 的编辑器')" || true
    fi
    [ -n "${bx:-}" ] || { bx=760; by=180; }
    local x=$((bx - 100)) y=$((by + 40)) w=220 h=600
    [ "$x" -lt 0 ] && x=0
    [ "$y" -lt 0 ] && y=0
    [ "$((x + w))" -gt 1920 ] && w=$((1920 - x))
    [ "$((y + h))" -gt 1080 ] && h=$((1080 - y))
    screencapture -x -R"${x},${y},${w},${h}" "$out" >/dev/null 2>&1
    [ -s "$out" ]
}

# OCR 判定行号区菜单：原生书签项 / 插件子菜单是否出现
# 输出 "native=has|no|? plugin=has|no|?"，同时把识别文本落到 <png>.ocr.txt
ocr_gutter_detail() {
    local png="$1" txt norm native="no" plugin="no" submenu="no"
    if ! txt="$(ocr_text "$png")"; then
        echo "native=? plugin=? submenu=? ocr=unavailable"
        return 0
    fi
    printf '%s\n' "$txt" >"$png.ocr.txt"
    norm="$(printf '%s' "$txt" | tr -d ' ')"
    printf '%s' "$norm" | grep -Eq '切换书签|添加书签|添加助记书签|编辑书签|删除助记符|按助记符' && native="has"
    printf '%s' "$norm" | grep -Eq '收藏.*插件' && plugin="has"
    # 子菜单展开判定：子菜单里两个动作名同时出现（顶层菜单只有组标题「收藏（收藏插件）」）
    printf '%s' "$norm" | grep -q '添加收藏' && printf '%s' "$norm" | grep -q '添加助记收藏' && submenu="has"
    echo "native=$native plugin=$plugin submenu=$submenu"
}

# 行号区右键 + 子菜单展开（hover 优先，失败回退键盘 Down→Right）
# 用法：submenu_capture <步骤id> <png> <备注前缀>
submenu_capture() {
    local sid="$1" png="$2" prefix="${3:-}"
    local attempt ok=0 mode="" hpt="" base="$TMP/submenu-base-$sid.png" detail
    for attempt in 1 2 3; do
        ensure_clean
        ensure_no_settings
        os_activate_ide >/dev/null 2>&1 || true
        ensure_a_php_editor
        gutter_anchor
        rc_at "$GUTTER_X" "$GUTTER_Y"
        sleep_s "$SNAP_DELAY"
        snap "$base" >/dev/null 2>&1 || true
        # 子菜单会出现在菜单右侧：右键后先截一块「菜单右侧区域」，展开后再截一次做像素判定
        region_snap "$TMP/sub-right-before-$sid.png" "$((GUTTER_X + 245))" "$((GUTTER_Y - 40))" 300 150 || true
        # 第 1 次优先 hover（配了 --hover 时），其后一律键盘：菜单焦点下 Down=选中第一项、Right=展开子菜单
        if [ "$attempt" -eq 1 ] && [ -n "${HOVER_G189:-}" ]; then
            if hpt="$(offset_pt "$GUTTER_X" "$GUTTER_Y" "$HOVER_G189")"; then
                minfo "step$sid" "hover 收藏（收藏插件） at $hpt (offset=$HOVER_G189)"
                hover_at "${hpt%,*}" "${hpt#*,}"
                mode="hover=$hpt"
                sleep_s "$MENU_SETTLE"
            fi
        fi
        if [ -z "$mode" ]; then
            minfo "step$sid" "键盘展开子菜单：Down → Right（attempt=${attempt}）"
            os_keycode 125 ""
            sleep_s 0.35
            os_keycode 124 ""
            sleep_s "$MENU_SETTLE"
            mode="keyboard=Down,Right"
        fi
        if ! snap "$png"; then
            mwarn "step$sid" "第 $attempt 次截图失败，Esc 后重试"
            mode=""
            menu_close
            continue
        fi
        detail="$(ocr_gutter_detail "$png")"
        region_snap "$TMP/sub-right-after-$sid.png" "$((GUTTER_X + 245))" "$((GUTTER_Y - 40))" 300 150 || true
        # 判定优先级：① OCR 看到两个子菜单项（最可靠）；② 菜单右侧区域画面确实变了（OCR 偶发漏字时兜底）
        if printf '%s' "$detail" | grep -q 'submenu=has'; then
            mode="$mode verify=ocr"
            ok=1
            break
        fi
        if [ -s "$TMP/sub-right-before-$sid.png" ] && [ -s "$TMP/sub-right-after-$sid.png" ] \
            && snap_changed "$TMP/sub-right-before-$sid.png" "$TMP/sub-right-after-$sid.png"; then
            mode="$mode verify=region"
            ok=1
            break
        fi
        mwarn "step$sid" "第 $attempt 次子菜单未展开/未识别（${detail}）→ Esc 后重试"
        mode=""
        menu_close
        sleep_s 0.8
    done
    menu_close
    if [ "$ok" -eq 1 ]; then
        MENU_NOTE="$prefix $detail expand=$mode size=$(file_size "$png")"
        return 0
    fi
    MENU_NOTE="$prefix $(ocr_gutter_detail "$png" 2>/dev/null || echo 'native=? plugin=? submenu=?') expand=失败 size=$(file_size "$png")"
    return 1
}

# G0 归一「隐藏 PhpStorm 原生书签界面」= 勾选（默认基线）
step_G0() {
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    if set_hide_native 1 "$OUT_DIR/09a-settings-hide-on.png" G0 ""; then
        minfo G0 "「隐藏 PhpStorm 原生书签界面」= 勾选（基线，截 09a-settings-hide-on.png）"
        return 0
    fi
    merr G0 "归一成「勾选」失败，后续结论可能不可信"
    return 1
}

# 40 隐藏=开：行号区右键 → 预期只有「收藏（收藏插件） ▸」+ 自动换行/外观，无原生书签项
step_40() {
    local png="$OUT_DIR/gutter-189-hide-on.png" detail
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php_editor
    gutter_anchor
    if menu_capture 40 "$png" "$GUTTER_X" "$GUTTER_Y"; then
        detail="$(ocr_gutter_detail "$png")"
        record 40 "$(basename "$png")" ok "$MENU_NOTE $detail"
        return 0
    fi
    record 40 "$(basename "$png")" fail "$MENU_NOTE"
    menu_close
    return 1
}

# 40b 隐藏=开：展开「收藏（收藏插件） ▸」→ 预期 添加收藏 / 添加助记收藏
step_40b() {
    local png="$OUT_DIR/gutter-189-submenu-hide-on.png" rc
    submenu_capture 40b "$png" "hide=on"
    rc=$?
    case "$rc" in
        0) record 40b "$(basename "$png")" ok "$MENU_NOTE" ;;
        *) record 40b "$(basename "$png")" fail "$MENU_NOTE" ;;
    esac
    return $rc
}

# G1 切到「隐藏原生书签界面 = 关闭」
step_G1() {
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    if set_hide_native 0 "$OUT_DIR/09b-settings-hide-off.png" G1 ""; then
        minfo G1 "「隐藏 PhpStorm 原生书签界面」= 关闭（已应用）"
        return 0
    fi
    merr G1 "切到「关闭」失败"
    return 1
}

# 41 隐藏=关：行号区右键 → 预期原生书签项与「收藏（收藏插件） ▸」同屏
step_41() {
    local png="$OUT_DIR/gutter-189-hide-off.png" detail
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php_editor
    gutter_anchor
    if menu_capture 41 "$png" "$GUTTER_X" "$GUTTER_Y"; then
        detail="$(ocr_gutter_detail "$png")"
        record 41 "$(basename "$png")" ok "$MENU_NOTE $detail"
        return 0
    fi
    record 41 "$(basename "$png")" fail "$MENU_NOTE"
    menu_close
    return 1
}

# 41b 隐藏=关：展开插件子菜单（子项带（Favorites）后缀）
step_41b() {
    local png="$OUT_DIR/gutter-189-submenu-hide-off.png" rc
    submenu_capture 41b "$png" "hide=off"
    rc=$?
    case "$rc" in
        0) record 41b "$(basename "$png")" ok "$MENU_NOTE" ;;
        *) record 41b "$(basename "$png")" fail "$MENU_NOTE" ;;
    esac
    return $rc
}

# G2 恢复「勾选（默认）」并截图
step_G2() {
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    if set_hide_native 1 "$OUT_DIR/gutter-189-settings-restored.png" G2 ""; then
        minfo G2 "「隐藏 PhpStorm 原生书签界面」已恢复为勾选（截 gutter-189-settings-restored.png）"
        return 0
    fi
    merr G2 "恢复勾选失败：设置可能仍停在「关闭」，必须人工确认！"
    return 1
}

# 50 功能回归：查找操作「添加收藏」→ 作用域弹窗 → 确定 → 徽标变化 + 行号区竖条截图
step_50() {
    local png="$OUT_DIR/50-add-anonymous-notification.png"
    local png2="$OUT_DIR/50b-add-anonymous-gutter-icon.png"
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    ensure_fav_window
    ensure_a_php_editor
    # 默认放第 22 行（代码行；空白行没有 PSI 叶子、无法出 gutter 图标）；PK_STEP50_LINE 可覆盖
    local target_line="${PK_STEP50_LINE:-22}"
    minfo step50 "光标定位到第 ${target_line} 行（避开既有收藏行 1 / 12）"
    ide_goto_line "$target_line" a.php || mwarn step50 "定位第 ${target_line} 行失败，用当前光标继续"
    if ide_toggle_bookmark_findaction; then
        snap "$png" && record 50 "$(basename "$png")" ok "查找操作「添加收藏」→ 作用域弹窗确认 → 徽标变化 size=$(file_size "$png")" \
            || record 50 "$(basename "$png")" fail "screencapture 失败"
    else
        snap "$png" >/dev/null 2>&1 || true
        record 50 "$(basename "$png")" fail "「添加收藏」未生效（徽标未变化）size=$(file_size "$png")"
    fi
    sleep_s 1.5
    if gutter_band_snap "$png2"; then
        record 50b "$(basename "$png2")" ok "行号区竖条截图（含第 20 行书签图标）size=$(file_size "$png2")"
    else
        record 50b "$(basename "$png2")" fail "区域截图失败"
    fi
    see_now "$TMP/see-50.json" || true
    [ -f "$TMP/see-50.json" ] && ax_dump "$TMP/see-50.json" "$OUT_DIR/50-ax.txt" >/dev/null 2>&1
    menu_close
    return 0
}

# 51 只拍行号区竖条（不动任何数据）：用于重启 IDE 后复核「匿名收藏的行号区书签图标」
step_51() {
    local png="$OUT_DIR/51-gutter-band.png"
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    ensure_a_php_editor
    gutter_anchor
    if gutter_band_snap "$png"; then
        record 51 "$(basename "$png")" ok "行号区竖条（含既有收藏图标）size=$(file_size "$png")"
        return 0
    fi
    record 51 "$(basename "$png")" fail "区域截图失败"
    return 1
}

# 52 功能回归（带「添加收藏成功」对话框）：查找操作「添加收藏」→ 作用域弹窗确认 → **先截图**再关提示
#   与 50 的区别：50 走 lib/ide.sh 的整链确认（会立刻回车关掉提示框），只能证明徽标变化；
#   52 把「添加收藏成功」的信息框留在画面上，截图后回车关闭，再补一张行号区竖条（含新书签图标）。
step_52() {
    local png="$OUT_DIR/52-add-anonymous-success-dialog.png"
    local png2="$OUT_DIR/52b-add-anonymous-gutter-icon.png"
    local target_line="${PK_STEP50_LINE:-22}"
    ensure_clean
    ensure_no_settings
    os_activate_ide >/dev/null 2>&1 || true
    ensure_fav_window
    ensure_a_php_editor
    minfo step52 "光标定位到第 ${target_line} 行（代码行，避免空白行没有 PSI 叶子）"
    ide_goto_line "$target_line" a.php || mwarn step52 "定位第 ${target_line} 行失败，用当前光标继续"
    if ! os_find_action "添加收藏" --down 0 --no-enter; then
        record 52 "$(basename "$png")" fail "查找操作弹窗未打开"
        menu_close
        return 1
    fi
    os_keycode 36 ""      # 执行「添加收藏」
    sleep_s 1.4
    os_keycode 36 ""      # 确认「作用域+分组」弹窗（默认高亮上次分组）
    sleep_s 1.6
    if snap "$png"; then
        local note="size=$(file_size "$png")"
        if [ -f "$TMP/see-52.json" ]; then :; fi
        see_now "$TMP/see-52.json" || true
        if [ -f "$TMP/see-52.json" ] && ax_has_label "$TMP/see-52.json" '添加收藏成功|已添加收藏'; then
            note="$note ax=命中「添加收藏成功」"
        else
            note="$note ax=未见成功提示文案（可能已被自动关闭，看截图）"
        fi
        record 52 "$(basename "$png")" ok "$note"
    else
        record 52 "$(basename "$png")" fail "screencapture 失败"
    fi
    os_keycode 36 ""      # 关闭信息框
    sleep_s 1.2
    if gutter_band_snap "$png2"; then
        record 52b "$(basename "$png2")" ok "行号区竖条（含第 ${target_line} 行新书签图标）size=$(file_size "$png2")"
    else
        record 52b "$(basename "$png2")" fail "区域截图失败"
    fi
    menu_close
    return 0
}

# ////////////////  gutter189 模式  end  //////////////////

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
            if nm contains (system attribute "PK_CLOSE_TAG") then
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
    export PK_CLOSE_TAG="$WINDOW_TAG"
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
    if [ "$HIDEOFF" -eq 1 ]; then
        PASS_MODE="--hide-off"
    fi
    if [ "$GUTTER189" -eq 1 ]; then
        PASS_MODE="--gutter189"
    fi
    PASS_HOVER=""
    if [ -n "${HOVER_G189:-}" ]; then
        PASS_HOVER="--hover '${HOVER_G189}'"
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
export PK_HOVER_GUTTER='${HOVER_GUTTER_OFF}'
export PK_HOVER_TAB_OFF='${HOVER_TAB_OFF}'
export PK_HOVER_PROJ_OFF='${HOVER_PROJ_OFF}'
export PK_HOVER_G189='${HOVER_G189:-}'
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
bash '$SCRIPT' --here $PASS_MODE $PASS_HOVER $PASS_ONLY >>'$RUN_LOG' 2>&1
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
    pk_err "TIMEOUT: ${WAIT_TIMEOUT}s 内未出现 done 文件（${DONE_FILE}）"
    exit 3
fi

# --here：已在 GUI 会话里，直接执行
run_steps
