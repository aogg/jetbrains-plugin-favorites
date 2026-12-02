#!/usr/bin/env bash
# install_plugin_gui.sh —— GUI 主路径安装（两条路径，任一成功即可）
#
# 2026-12-02 重大修订（GUI 会话执行后重写）：
#   上一轮全部失败的两个卡点，本轮都找到了可自动化的替代入口：
#     ① 「查找操作」打不开：合成 Cmd+Shift+A 在本机会被当成普通字符打进编辑器（曾把 a.php 写脏）。
#        改为菜单栏「帮助 > 查找操作…」（System Events 菜单点击，稳定）。
#     ② 查找结果列表不进 AX 树：不再用 AX 判断命中，而是「粘贴查询 → 截图留证 → Enter」，
#        并用「窗口数 > 1」「插件目录出现 instrumented jar」「出现重启提示」等可观测信号判断进展。
#   文件对话框：Cmd+Shift+G 前往文件夹 → 粘贴 zip 绝对路径 → Enter → Enter(打开)。
#
# 路径 A：帮助 > 查找操作… → 粘贴「从磁盘安装插件」→ Enter → 文件对话框选 zip
# 路径 B：PhpStorm > 设置… → 插件 → 齿轮 → 从磁盘安装插件 → 文件对话框选 zip
# 退出码：0=安装成功（含已安装跳过）；1=失败
#
# 用法：
#   bash install_plugin_gui.sh [--zip <zip路径>] [--retries 1] [--evidence-dir <目录>] [--path a|b|both]
# 前置：IDE 已启动并打开测试项目（本脚本不负责启动 IDE）。

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
. "$SCRIPT_DIR/lib/os.sh"
. "$SCRIPT_DIR/lib/pk.sh"
. "$SCRIPT_DIR/lib/ax.sh"
. "$SCRIPT_DIR/lib/xml.sh"
. "$SCRIPT_DIR/lib/assert.sh"
. "$SCRIPT_DIR/lib/evidence.sh"
. "$SCRIPT_DIR/lib/ide.sh"

RETRIES=1
AUX_DIR="$EVIDENCE_DIR/INSTALL-01-gui-aux"
WHICH="both"

while [ $# -gt 0 ]; do
    case "$1" in
        --zip) PLUGIN_ZIP="$2"; shift 2 ;;
        --retries) RETRIES="$2"; shift 2 ;;
        --evidence-dir) AUX_DIR="$2"; shift 2 ;;
        --path) WHICH="$2"; shift 2 ;;
        -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

ensure_dir "$AUX_DIR"
LATEST="$AUX_DIR/latest-see.json"
STEP=0

# 每步截图（便于人工/视觉复核；GUI 会话下为 IDE 窗口截图）
shot() {
    STEP=$((STEP + 1))
    local name
    name="$(printf 'step-%02d-%s' "$STEP" "$1")"
    if [ "${PK_SR:-0}" = "1" ]; then
        pk_shot "$AUX_DIR/$name.png" >/dev/null 2>&1 || screencapture -x "$AUX_DIR/$name.png" 2>/dev/null || true
    else
        screencapture -x "$AUX_DIR/$name.png" 2>/dev/null || true
    fi
}

pk_log "===== GUI 安装开始（path=${WHICH}, retries=${RETRIES}, GUI_SESSION=${PK_GUI_SESSION}, SR=${PK_SR}） ====="

# ////////////////  前置校验  start  //////////////////
if [ -z "${PLUGIN_ZIP:-}" ] || [ ! -f "$PLUGIN_ZIP" ]; then
    if ! env_resolve_zip; then
        pk_err "未找到插件 zip（可用 --zip 指定）"
        exit 1
    fi
fi
[ -f "$PLUGIN_ZIP" ] || { pk_err "zip 不存在: $PLUGIN_ZIP"; exit 1; }
if ! ide_running; then
    pk_err "IDE 未运行，GUI 安装需要先启动 IDE 并打开项目（本轮由 INSTALL-01 负责启动）"
    exit 1
fi
pk_log "待安装 zip: $PLUGIN_ZIP"
# ////////////////  前置校验  end  //////////////////


# ////////////////  工具函数  start  //////////////////

# 插件是否已落盘（instrumented jar 出现即视为安装受理）
plugin_installed() {
    local d
    d="$(ide_plugin_dir)"
    ls "$d"/lib/instrumented-*.jar >/dev/null 2>&1
}

# 等文件对话框出现：System Events 窗口数 > 1（原生打开面板是独立窗口/表单）
wait_file_dialog() {
    os_wait_popup "${1:-$T_UI}"
}

# 在文件对话框里选择 zip：Cmd+Shift+G（前往文件夹）→ 粘贴绝对路径 → Enter → Enter(打开)
choose_zip_in_dialog() {
    local zip="$1"
    if ! wait_file_dialog "$T_UI"; then
        pk_err "选择文件对话框未出现"
        return 1
    fi
    sleep_s 0.6
    shot "file-dialog"
    os_keycode 5 "cmd,shift"     # 5 = g
    sleep_s 0.8
    shot "goto-folder"
    os_paste_text "$zip" || return 1
    sleep_s 0.6
    shot "path-pasted"
    os_keycode 36 ""
    sleep_s 1.0
    shot "path-entered"
    os_keycode 36 ""
    sleep_s 1.5
    shot "open-confirmed"
    return 0
}

# 等安装生效：插件目录出现 jar，或界面出现「重启」提示
wait_install_effective() {
    local tmo="${1:-60}" i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        if plugin_installed; then
            pk_log "检测到插件已落盘: $IDE_PLUGINS_DIR/$PLUGIN_NAME"
            return 0
        fi
        # 「第三方插件声明」对话框：默认按钮=接受（实测 Enter 即可），必须处理否则流程卡死
        if os_window_title_contains "第三方插件声明" || os_window_title_contains "Third-party"; then
            pk_log "接受「第三方插件声明」"
            os_keycode 36 ""
            sleep_s 1.2
        fi
        # 「PhpStorm 和插件更新」重启提示：安装已受理
        if os_window_title_contains "插件更新" || os_window_title_contains "Plugin Update"; then
            pk_log "出现重启提示：安装已受理"
            os_keycode 36 ""
            sleep_s 1.5
            return 0
        fi
        if pk_see "$LATEST" >/dev/null 2>&1; then
            if ax_has_label "$LATEST" "$RX_RESTART"; then
                pk_log "检测到界面「重启」提示，安装已受理"
                return 0
            fi
            if ax_has_label "$LATEST" "不兼容|not compatible|incompatible"; then
                pk_err "IDE 报插件不兼容，见 $LATEST"
                return 2
            fi
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 处理「重启 IDE」对话框（Restart / 重启）
accept_restart_if_present() {
    local tmp i=0
    tmp="$(mktemp /tmp/pk-restart.XXXXXX)"
    while [ "$i" -lt 6 ]; do
        if pk_see "$tmp" >/dev/null 2>&1 && ax_has_label "$tmp" "$RX_RESTART"; then
            pk_log "点击「重启」按钮"
            ax_click_label "$tmp" "$RX_RESTART" >/dev/null 2>&1 || os_confirm_popup_enter 2
            rm -f "$tmp"
            sleep_s 2
            return 0
        fi
        sleep_s 0.5
        i=$((i + 1))
    done
    rm -f "$tmp"
    return 1
}

# 路径 A：查找操作 → 从磁盘安装插件
install_via_find_action() {
    pk_log "路径 A：帮助 > 查找操作… → 从磁盘安装插件"
    os_close_popups 3 >/dev/null 2>&1 || true
    if ! os_open_find_action; then
        pk_warn "路径 A：打不开查找操作"
        shot "findaction-missing"
        return 1
    fi
    sleep_s 0.7
    shot "findaction-open"
    os_clear_field 2>/dev/null || true
    os_paste_text "从磁盘安装插件" || return 1
    sleep_s 0.9
    shot "findaction-typed"
    os_keycode 36 ""
    sleep_s 1.2
    shot "findaction-executed"
    if ! wait_file_dialog 12; then
        pk_warn "路径 A：没有出现文件对话框（查询可能未命中动作）"
        shot "findaction-no-dialog"
        os_close_popups 3 >/dev/null 2>&1 || true
        return 1
    fi
    choose_zip_in_dialog "$PLUGIN_ZIP" || return 1
    if wait_install_effective 60; then
        accept_restart_if_present >/dev/null 2>&1 || true
        return 0
    fi
    pk_warn "路径 A：提交后未见安装生效"
    shot "findaction-not-effective"
    return 1
}

# 路径 B：设置 → 插件 → 齿轮 → 从磁盘安装插件（齿轮无 AX label，按截图坐标兜底）
install_via_settings() {
    pk_log "路径 B：PhpStorm > 设置… → 插件 → 齿轮 → 从磁盘安装插件"
    os_close_popups 3 >/dev/null 2>&1 || true
    os_activate_ide >/dev/null 2>&1 || true
    if ! os_menu_click "PhpStorm > 设置…" "$IDE_NAME"; then
        if ! os_menu_click "PhpStorm > Preferences..." "$IDE_NAME"; then
            pk_warn "路径 B：打不开设置（菜单项不存在）"
            shot "settings-missing"
            return 1
        fi
    fi
    sleep_s 1.5
    shot "settings-open"
    if ! ax_wait_label "$RX_PLUGINS" "$T_UI"; then
        pk_warn "路径 B：设置窗口里找不到「插件」节点"
        shot "settings-no-plugins"
        os_close_popups 2 >/dev/null 2>&1 || true
        return 1
    fi
    ax_click_label "$AX_LAST_SEE" "$RX_PLUGINS" >/dev/null 2>&1 || pk_warn "点击「插件」失败"
    sleep_s 1.2
    shot "plugins-page"
    pk_see "$LATEST" >/dev/null 2>&1 || true
    if ! ax_click_label "$LATEST" "齿轮|Gear|Options|选项" >/dev/null 2>&1; then
        pk_warn "路径 B：齿轮不在 AX 树里，按设置窗口坐标点击"
        local wx wy ww wh gx gy
        read -r wx wy ww wh <<<"$(python3 - "$LATEST" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding='utf-8'))
except Exception:
    print('0 0 0 0')
    raise SystemExit
els = (d.get('data') or {}).get('ui_elements') or []
for e in els:
    b = e.get('bounds') or {}
    if b.get('width', 0) > 600 and b.get('height', 0) > 400:
        print('%d %d %d %d' % (b.get('x', 0), b.get('y', 0), b.get('width', 0), b.get('height', 0)))
        raise SystemExit
print('0 0 0 0')
PY
)"
        if [ "${ww:-0}" -gt 0 ]; then
            gx=$((wx + ww - 120))
            gy=$((wy + 150))
            pk_click_at "$gx" "$gy" >/dev/null 2>&1 || true
            sleep_s 0.8
            shot "gear-clicked"
        fi
    fi
    sleep_s 0.6
    pk_see "$LATEST" >/dev/null 2>&1 || true
    if ax_has_label "$LATEST" "$RX_INSTALL_DISK"; then
        ax_click_label "$LATEST" "$RX_INSTALL_DISK" >/dev/null 2>&1 || return 1
    else
        pk_warn "路径 B：齿轮菜单未进 AX，尝试键盘选择"
        os_keycode 125 ""
        sleep_s 0.2
        os_keycode 36 ""
    fi
    if ! wait_file_dialog 12; then
        pk_warn "路径 B：文件对话框未出现"
        shot "settings-no-dialog"
        os_close_popups 3 >/dev/null 2>&1 || true
        return 1
    fi
    choose_zip_in_dialog "$PLUGIN_ZIP" || return 1
    if wait_install_effective 60; then
        accept_restart_if_present >/dev/null 2>&1 || true
        return 0
    fi
    shot "settings-not-effective"
    return 1
}

# ////////////////  工具函数  end  //////////////////


# ////////////////  主流程  start  //////////////////
ATTEMPT=0
RESULT=1
while [ "$ATTEMPT" -le "$RETRIES" ]; do
    ATTEMPT=$((ATTEMPT + 1))
    pk_log "GUI 安装尝试 #$ATTEMPT / $((RETRIES + 1))"
    if [ "$WHICH" = "a" ] || [ "$WHICH" = "both" ]; then
        if install_via_find_action; then
            RESULT=0
            break
        fi
        os_close_popups 3 >/dev/null 2>&1 || true
    fi
    if [ "$WHICH" = "b" ] || [ "$WHICH" = "both" ]; then
        if install_via_settings; then
            RESULT=0
            break
        fi
        os_close_popups 3 >/dev/null 2>&1 || true
    fi
done
# ////////////////  主流程  end  //////////////////


# ////////////////  结果  start  //////////////////
pk_see "$AUX_DIR/final-see.json" >/dev/null 2>&1 || true
shot "final"
{
    echo "attempts=$ATTEMPT"
    echo "result=$RESULT"
    echo "zip=$PLUGIN_ZIP"
    echo "plugins_dir=$IDE_PLUGINS_DIR"
    echo "installed=$(plugin_installed && echo yes || echo no)"
    ls -la "$IDE_PLUGINS_DIR" 2>/dev/null || true
} >"$AUX_DIR/gui-install-summary.txt" 2>&1

if [ "$RESULT" -eq 0 ]; then
    echo "STATUS=INSTALLED"
    pk_log "GUI 安装成功（尝试 ${ATTEMPT} 次）"
    exit 0
fi
echo "STATUS=FAILED"
pk_err "GUI 安装失败（已尝试 ${ATTEMPT} 次，两条路径均未成功），证据: $AUX_DIR"
exit 1
