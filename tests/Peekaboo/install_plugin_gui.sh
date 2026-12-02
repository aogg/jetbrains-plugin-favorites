#!/usr/bin/env bash
# install_plugin_gui.sh —— GUI 主路径安装（一条命令走两条路径，任一成功即可）
# 路径 A：查找操作（Cmd+Shift+A）输入 Install Plugin from Disk / 从磁盘安装插件 → 文件对话框选 zip
# 路径 B：设置（Cmd+,）→ 插件（Plugins）→ 齿轮 → 从磁盘安装插件 → 文件对话框选 zip
# 约束：每条路径失败重试 ≤2 次（共 3 次尝试），全程保留 AX 证据；不成功即返回 1，由调用方决定是否走文件系统兜底。
# 用法：
#   bash install_plugin_gui.sh [--zip <zip路径>] [--retries 2] [--evidence-dir <目录>]
# 退出码：0=安装成功（含已安装跳过）；1=失败
# 前置：IDE 已启动且打开测试项目（本脚本不负责启动 IDE）。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
. "$SCRIPT_DIR/lib/os.sh"
. "$SCRIPT_DIR/lib/pk.sh"
. "$SCRIPT_DIR/lib/ax.sh"
. "$SCRIPT_DIR/lib/xml.sh"
. "$SCRIPT_DIR/lib/assert.sh"
. "$SCRIPT_DIR/lib/evidence.sh"

RETRIES=2
AUX_DIR="$EVIDENCE_DIR/INSTALL-01-gui-aux"

# 解析参数
while [ $# -gt 0 ]; do
    case "$1" in
        --zip) PLUGIN_ZIP="$2"; shift 2 ;;
        --retries) RETRIES="$2"; shift 2 ;;
        --evidence-dir) AUX_DIR="$2"; shift 2 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) pk_warn "忽略未知参数: $1"; shift ;;
    esac
done

ensure_dir "$AUX_DIR"
LATEST_SEE="$AUX_DIR/latest-see.json"

pk_log "===== GUI 安装开始（retries=${RETRIES}） ====="

# 已安装且版本一致 → 幂等跳过
if [ -d "$IDE_PLUGINS_DIR/$PLUGIN_NAME/lib" ]; then
    INSTALLED_JAR="$(ls "$IDE_PLUGINS_DIR/$PLUGIN_NAME"/lib/instrumented-*.jar 2>/dev/null | head -n 1 || true)"
    if [ -n "$INSTALLED_JAR" ] && printf '%s' "$(basename "$INSTALLED_JAR")" | grep -q "$PLUGIN_VERSION"; then
        pk_log "已安装 ${PLUGIN_VERSION}：$INSTALLED_JAR"
        echo "STATUS=ALREADY_INSTALLED"
        exit 0
    fi
fi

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

# 等文件选择对话框出现（AXSheet / AXDialog）
# 用法：wait_file_dialog [超时秒]
wait_file_dialog() {
    local tmo="${1:-$T_UI}"
    local i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        if os_dialog_present; then
            return 0
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 等待安装生效：plugins 目录出现 favorites 或界面出现「重启 / Restart」
# 用法：wait_install_effective [超时秒]
# 返回：0=成功；1=超时；2=IDE 明确报不兼容
wait_install_effective() {
    local tmo="${1:-45}"
    local i=0
    while [ "$i" -lt $((tmo * 2)) ]; do
        # 落盘判定：plugins/favorites 下出现 instrumented jar
        if ls "$IDE_PLUGINS_DIR/$PLUGIN_NAME"/lib/instrumented-*.jar >/dev/null 2>&1; then
            pk_log "检测到插件已落盘: $IDE_PLUGINS_DIR/$PLUGIN_NAME"
            return 0
        fi
        # 界面判定：出现重启提示（说明安装成功、等待重启生效）
        if pk_see "$LATEST_SEE" >/dev/null 2>&1; then
            if ax_has_label "$LATEST_SEE" "$RX_RESTART"; then
                pk_log "检测到界面「重启」提示，安装已受理"
                return 0
            fi
            # 兼容性错误提示：明确失败，不重试到底
            if ax_has_label "$LATEST_SEE" "不兼容|not compatible|incompatible"; then
                pk_err "IDE 报插件不兼容，见 $LATEST_SEE"
                return 2
            fi
        fi
        sleep_s "$T_POLL"
        i=$((i + 1))
    done
    return 1
}

# 走「查找操作」路径安装
# 返回：0=成功；1=失败（可换路径）
install_via_find_action() {
    pk_log "路径 A：查找操作 → Install Plugin from Disk"
    os_assert_frontmost "$IDE_NAME" || { pk_warn "IDE 不在前台"; return 1; }
    # 打开查找操作并输入动作名（英文优先，中文兜底）
    os_keycode 0 "cmd,shift"
    sleep_s 0.5
    os_clear_field
    os_paste_text "Install Plugin from Disk"
    sleep_s 0.8
    pk_see "$LATEST_SEE" >/dev/null 2>&1 || true
    if ! ax_has_label "$LATEST_SEE" "Install Plugin from Disk|从磁盘安装|Install from Disk"; then
        pk_warn "查找操作未命中「Install Plugin from Disk」，尝试中文动作名"
        os_clear_field
        os_paste_text "从磁盘安装插件"
        sleep_s 0.8
        pk_see "$LATEST_SEE" >/dev/null 2>&1 || true
        if ! ax_has_label "$LATEST_SEE" "从磁盘安装|Install Plugin from Disk"; then
            pk_warn "查找操作两种语言均未命中"
            os_keycode 53 ""   # Esc 关闭查找操作
            return 1
        fi
    fi
    os_keycode 36 ""       # Return 执行动作
    if ! wait_file_dialog "$T_UI"; then
        pk_err "选择文件对话框未出现"
        os_keycode 53 ""   # Esc 兜底关闭
        return 1
    fi
    if ! pk_dialog_file "$PLUGIN_ZIP" default; then
        pk_warn "文件对话框填写失败，重试一次（按钮文案 Open/打开）"
        pk_dialog_file "$PLUGIN_ZIP" "Open" || pk_dialog_file "$PLUGIN_ZIP" "打开" || return 1
    fi
    sleep_s 1
    wait_install_effective 45
    local rc=$?
    [ "$rc" -eq 0 ] && return 0
    [ "$rc" -eq 2 ] && return 2
    return 1
}

# 走「设置 → 插件」路径安装
install_via_settings() {
    pk_log "路径 B：设置 → 插件 → 齿轮 → 从磁盘安装插件"
    os_assert_frontmost "$IDE_NAME" || { pk_warn "IDE 不在前台"; return 1; }
    os_keycode 43 "cmd"    # Cmd+, 打开设置
    sleep_s 1.0
    # 等设置窗口出现：出现「插件/Plugins」树项即可
    if ! ax_wait_label "$RX_PLUGINS" "$T_UI"; then
        pk_err "设置窗口未出现（未找到 插件/Plugins）"
        os_keycode 53 ""
        return 1
    fi
    # 点左侧 Plugins
    ax_click_label "$AX_LAST_SEE" "$RX_PLUGINS" >/dev/null 2>&1 || pk_warn "点击 Plugins 失败，继续尝试齿轮"
    sleep_s 0.8
    pk_see "$LATEST_SEE" >/dev/null 2>&1 || true
    # 齿轮按钮（不同版本 label 可能是「设置」「齿轮」「Options」）
    ax_click_label "$LATEST_SEE" "齿轮|Gear|🔧|选项|Options" >/dev/null 2>&1 || {
        pk_warn "未找到齿轮按钮"
        os_keycode 53 ""
        return 1
    }
    sleep_s 0.6
    pk_see "$LATEST_SEE" >/dev/null 2>&1 || true
    if ! ax_has_label "$LATEST_SEE" "$RX_INSTALL_DISK"; then
        pk_warn "齿轮菜单未出现「从磁盘安装插件」"
        os_keycode 53 ""
        os_keycode 53 ""
        return 1
    fi
    ax_click_label "$LATEST_SEE" "$RX_INSTALL_DISK" >/dev/null 2>&1 || { os_keycode 53 ""; return 1; }
    if ! wait_file_dialog "$T_UI"; then
        pk_err "选择文件对话框未出现"
        os_keycode 53 ""
        os_keycode 53 ""
        return 1
    fi
    if ! pk_dialog_file "$PLUGIN_ZIP" default; then
        pk_warn "文件对话框填写失败，按钮文案兜底"
        pk_dialog_file "$PLUGIN_ZIP" "Open" || pk_dialog_file "$PLUGIN_ZIP" "打开" || { os_keycode 53 ""; return 1; }
    fi
    sleep_s 1
    wait_install_effective 45
    local rc=$?
    if [ "$rc" -eq 0 ]; then
        return 0
    fi
    return 1
}

# ////////////////  工具函数  end  //////////////////


# ////////////////  主流程  start  //////////////////
ATTEMPT=0
RESULT=1
while [ "$ATTEMPT" -le "$RETRIES" ]; do
    ATTEMPT=$((ATTEMPT + 1))
    pk_log "GUI 安装尝试 #$ATTEMPT / $((RETRIES + 1))"
    if install_via_find_action; then
        RESULT=0
        break
    fi
    # 清理可能残留的对话框/查找框，再试下一条路径
    os_keycode 53 "" 2>/dev/null || true
    sleep_s 0.5
    if install_via_settings; then
        RESULT=0
        break
    fi
    os_keycode 53 "" 2>/dev/null || true
    sleep_s 0.8
done
# ////////////////  主流程  end  //////////////////


# ////////////////  结果  start  //////////////////
pk_see "$AUX_DIR/final-see.json" >/dev/null 2>&1 || true
{
    echo "attempts=$ATTEMPT"
    echo "result=$RESULT"
    echo "zip=$PLUGIN_ZIP"
    echo "plugins_dir=$IDE_PLUGINS_DIR"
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
